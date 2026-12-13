"""Modalità "continuazione": l'utente rimanda il piano concluso, con i log delle
serie eseguite, e il motore genera il ciclo successivo con continuità e varietà.

Regole principali [GEN 7]:
- gli esercizi principali (ancore) si tengono, salvo stallo per 2 cicli o rifiuto;
- gli accessori che progrediscono si tengono, ma dopo 2 cicli si propone una rotazione;
- gli esercizi in stallo si ruotano con l'alternativa più simile;
- il volume iniziale per muscolo si aggiorna dalla risposta del ciclo [GEN 7.3];
- i carichi ripartono dall'e1RM registrato [GEN 7.4];
- il livello sale quando i criteri minimi sono soddisfatti [GEN 7.5];
- una zona prioritaria resta tale per al massimo 16 settimane di fila [ENF 3.2].
"""

from __future__ import annotations

import copy
import random

from .config import GRUPPI_PRINCIPALI, LIVELLI, VOLUME
from .db import get_db
from .loads import e1rm
from .planner import genera_piano

SETTIMANE_MAX_ZONA = 16


# Il RIR non si chiede all'utente: per stimare l'e1RM dal diario si assume un
# margine costante di 1 ripetizione (serie allenante vicina al cedimento).
# Essendo costante tra le settimane, il confronto progresso/stallo resta
# coerente; le stime dei carichi risultano leggermente prudenti [GEN 8.3] [P].
RIR_ASSUNTO = 1


def _serie_log(voce: dict) -> list[dict]:
    """Normalizza una voce del diario in una lista di serie {kg, ripetizioni}.

    Formati accettati:
    - {"settimana": 1, "serie": [{"kg": 40, "ripetizioni": 6}, {"kg": 45, "ripetizioni": 8}]}
    - {"settimana": 1, "kg": [40, 45, 50], "ripetizioni": [6, 8, 10]}   (piramide)
    - {"settimana": 1, "kg": 60, "ripetizioni": [8, 8, 7]}              (stesso peso)
    Un eventuale "rir" presente nel JSON viene usato, ma non è richiesto.
    """
    if isinstance(voce.get("serie"), list):
        return [s for s in voce["serie"] if s and s.get("ripetizioni") not in (None, "")]
    rip = voce.get("ripetizioni")
    if rip is None:
        return []
    rip_list = rip if isinstance(rip, list) else [rip]
    kg = voce.get("kg")
    kg_list = kg if isinstance(kg, list) else [kg] * len(rip_list)
    if len(kg_list) < len(rip_list):  # meno pesi che serie: l'ultimo peso vale per le restanti
        kg_list = kg_list + [kg_list[-1] if kg_list else None] * (len(rip_list) - len(kg_list))
    return [{"kg": k, "ripetizioni": r, "rir": voce.get("rir")} for k, r in zip(kg_list, rip_list)]


def _misura(serie: list[dict]) -> tuple[float | None, int]:
    """(miglior e1RM tra le serie della seduta, ripetizioni totali)."""
    best = None
    tot = 0
    for s in serie:
        r = int(s.get("ripetizioni") or 0)
        tot += r
        kg = s.get("kg")
        if kg and r > 0:
            rir = s.get("rir")
            rir = RIR_ASSUNTO if rir is None else int(rir)
            if r + rir <= 15:
                v = e1rm(float(kg), r, rir)
                best = v if best is None else max(best, v)
    return best, tot


def analizza_log(piano: dict) -> dict:
    esercizi: dict[str, dict] = {}
    pianificate = eseguite = 0
    for blocco in piano["blocchi"]:
        for s in blocco["sedute"]:
            for w_i, w in enumerate(blocco["settimane"]):
                pianificate += 1
                if any(any(v.get("settimana") == w["settimana"] for v in ex.get("log") or []) for ex in s["esercizi"]):
                    eseguite += 1
            for ex in s["esercizi"]:
                eid = ex["esercizio"]["id"]
                info = esercizi.setdefault(
                    eid,
                    {"id": eid, "nome": ex["esercizio"]["nome"], "ruolo": ex["ruolo"], "misure": [], "gradimento": None, "e1rm_piano": None},
                )
                if ex.get("gradimento"):
                    info["gradimento"] = ex["gradimento"]
                if ex["ruolo"] == "principale":
                    info["ruolo"] = "principale"
                tipi = {x["settimana"]: x["tipo"] for x in ex["settimane"]}
                # e1RM implicito nel piano (se l'utente non ha registrato nulla)
                carico = [x for x in ex["settimane"] if x["tipo"] == "carico" and x.get("carico_kg")]
                if carico and ex["ripetizioni"]["unita"] == "ripetizioni":
                    ult = carico[-1]
                    info["e1rm_piano"] = round(e1rm(ult["carico_kg"], ex["ripetizioni"]["min"], ult["rir"]), 1)
                for voce in ex.get("log") or []:
                    if tipi.get(voce.get("settimana")) == "scarico":
                        continue
                    best, tot = _misura(_serie_log(voce))
                    info["misure"].append({"settimana": voce.get("settimana"), "e1rm": best, "rip_totali": tot})

    for info in esercizi.values():
        m = sorted(info.pop("misure"), key=lambda x: x["settimana"] or 0)
        info["sedute_registrate"] = len(m)
        if len(m) < 2:
            info["stato"] = "dati_insufficienti" if m else "non_eseguito"
            info["e1rm_finale"] = m[-1]["e1rm"] if m else None
            continue
        primo, ultimo = m[0], m[-1]
        if primo["e1rm"] and ultimo["e1rm"]:
            rapporto = ultimo["e1rm"] / primo["e1rm"]
            info["variazione_pct"] = round((rapporto - 1) * 100, 1)
        else:  # corpo libero: ripetizioni totali
            rapporto = (ultimo["rip_totali"] or 0) / max(1, primo["rip_totali"] or 1)
            info["variazione_pct"] = round((rapporto - 1) * 100, 1)
        if rapporto >= 1.02:
            info["stato"] = "progresso"
        elif rapporto <= 0.97:
            info["stato"] = "regressione"
        else:
            info["stato"] = "stallo"
        info["e1rm_finale"] = round(ultimo["e1rm"], 1) if ultimo["e1rm"] else None
    return {
        "esercizi": esercizi,
        "sedute_pianificate": pianificate,
        "sedute_eseguite": eseguite,
        "aderenza": round(eseguite / pianificate, 2) if pianificate else 0,
    }


def continua_piano(piano_prec: dict, settimane: int = 4, seed: int | None = None, modifiche_profilo: dict | None = None) -> dict:
    if seed is None:
        seed = random.SystemRandom().randint(1, 10**9)
    rng = random.Random(seed)
    db = get_db()
    esito = analizza_log(piano_prec)
    es = esito["esercizi"]
    avvisi: list[str] = []

    profilo = {k: v for k, v in copy.deepcopy(piano_prec["profilo"]).items() if k != "derivati"}
    profilo.update({k: v for k, v in (modifiche_profilo or {}).items() if v is not None})
    livello = piano_prec["parametri"]["livello"]
    storico = copy.deepcopy(piano_prec.get("storico") or {})
    storico.setdefault("cicli_completati", 0)
    storico.setdefault("esercizi", {})
    storico.setdefault("zone", {})
    storico.setdefault("delta_volume", {})
    storico.setdefault("settimane_totali", 0)
    storico.setdefault("settimane_livello", 0)

    sett_prec = piano_prec["parametri"]["settimane"]
    aderenza = esito["aderenza"]
    registrato = any(v["sedute_registrate"] for v in es.values())
    if not registrato:
        avvisi.append("Nessun log nel piano inviato: assumo che il ciclo sia stato completato come pianificato.")
        aderenza = 1.0
    storico["cicli_completati"] += 1
    storico["settimane_totali"] += round(sett_prec * aderenza)
    storico["settimane_livello"] += round(sett_prec * aderenza)

    # ---- esercizi rifiutati --------------------------------------------------
    esclusi = set(profilo.get("esercizi_esclusi") or [])
    rifiutati = [v["id"] for v in es.values() if v.get("gradimento") == "non_mi_piace"]
    esclusi.update(rifiutati)
    profilo["esercizi_esclusi"] = sorted(esclusi)
    if rifiutati:
        avvisi.append(f"Esercizi esclusi perché non graditi: {', '.join(es[r]['nome'] for r in rifiutati)}.")

    # ---- storico per esercizio ------------------------------------------------
    for eid, v in es.items():
        h = storico["esercizi"].setdefault(eid, {"cicli": 0, "stalli_consecutivi": 0})
        h["cicli"] += 1
        h["ultimo_stato"] = v["stato"]
        if v["stato"] in ("stallo", "regressione"):
            h["stalli_consecutivi"] += 1
        elif v["stato"] == "progresso":
            h["stalli_consecutivi"] = 0

    # ---- livello [GEN 7.5] -----------------------------------------------------
    principali = [v for v in es.values() if v["ruolo"] == "principale" and v["stato"] in ("progresso", "stallo", "regressione")]
    quota_prog = (sum(1 for v in principali if v["stato"] == "progresso") / len(principali)) if principali else (1.0 if not registrato else 0)
    nuovo_livello = livello
    if livello == 1 and storico["settimane_livello"] >= 8 and aderenza >= 0.75:
        nuovo_livello = 2
    elif livello == 2 and storico["settimane_livello"] >= 26 and quota_prog < 0.5:
        nuovo_livello = 3
    elif livello == 3 and storico["settimane_livello"] >= 104 and quota_prog < 0.34:
        nuovo_livello = 4
    if "esperienza" in (modifiche_profilo or {}):
        nuovo_livello = None  # l'utente ha indicato il livello: si rispetta
    elif nuovo_livello != livello:
        profilo["esperienza"] = LIVELLI[nuovo_livello]
        storico["settimane_livello"] = 0
        avvisi.append(f"Passaggio di livello: da {LIVELLI[livello]} a {LIVELLI[nuovo_livello]} [GEN 7.5].")

    # ---- volume iniziale per muscolo [GEN 7.3] -----------------------------------
    fatica = (piano_prec.get("feedback") or {}).get("fatica")
    gruppi_stato: dict[str, list[str]] = {g: [] for g in GRUPPI_PRINCIPALI}
    for eid, v in es.items():
        e = db.get(eid)
        if not e:
            continue
        for g, c in e["contributi"].items():
            if c >= 1 and g in gruppi_stato and v["stato"] in ("progresso", "stallo", "regressione"):
                gruppi_stato[g].append(v["stato"])
    liv_eff = nuovo_livello or livello
    passo = 1 if liv_eff <= 2 else 2
    delta = dict(storico["delta_volume"])
    variazioni = {}
    for g, stati in gruppi_stato.items():
        d0 = delta.get(g, 0)
        if not stati or aderenza < 0.75:
            continue
        if stati.count("regressione") > len(stati) / 2 or (fatica and fatica >= 4):
            d1 = d0 - 2
        elif stati.count("progresso") >= len(stati) / 2:
            d1 = d0 + passo
        else:
            d1 = d0 + 1  # stallo senza fatica: un po' più di stimolo [GEN 5.6 gradino 2]
        # mai oltre MRV - 4 rispetto al MEV del livello
        cap = VOLUME[liv_eff]["mrv"] - 4 - VOLUME[liv_eff]["mev"]
        d1 = max(-2, min(d1, cap))
        if d1 != d0:
            variazioni[g] = d1 - d0
        delta[g] = d1
    if liv_eff != livello:
        delta = {}  # nuovo livello: si riparte dal MEV del livello
    storico["delta_volume"] = delta

    # ---- zone prioritarie [ENF 3.2] -------------------------------------------------
    zone_prec = piano_prec["parametri"].get("zone_prioritarie") or []
    for z in list(storico["zone"]):
        if z not in zone_prec:
            storico["zone"][z] = 0
    for z in zone_prec:
        storico["zone"][z] = storico["zone"].get(z, 0) + sett_prec
    zone_richieste = profilo.get("zone_prioritarie") or []
    zone_ok = []
    for z in zone_richieste:
        if storico["zone"].get(z, 0) >= SETTIMANE_MAX_ZONA:
            avvisi.append(
                f"La zona '{z}' è prioritaria da {storico['zone'][z]} settimane: per questo ciclo torna al volume standard [ENF 3.2]."
            )
            storico["zone"][z] = 0
        else:
            zone_ok.append(z)
    profilo["zone_prioritarie"] = zone_ok

    # ---- cosa tenere e cosa ruotare [GEN 7.2] ---------------------------------------
    ultimo_blocco = piano_prec["blocchi"][-1]
    mantieni: dict[str, str] = {}
    da_ruotare: set[str] = set()
    decisioni = []
    for s in ultimo_blocco["sedute"]:
        for ex in s["esercizi"]:
            eid = ex["esercizio"]["id"]
            v = es.get(eid, {})
            h = storico["esercizi"].get(eid, {})
            stato = v.get("stato", "non_eseguito")
            if eid in esclusi:
                dec, motivo = "sostituito", "non gradito"
            elif ex["ruolo"] == "principale":
                if h.get("stalli_consecutivi", 0) >= 2:
                    dec, motivo = "sostituito", "stallo da 2 cicli"
                else:
                    dec, motivo = "tenuto", "esercizio principale (ancora)"
            elif stato in ("stallo", "regressione"):
                dec, motivo = "sostituito", stato
            elif h.get("cicli", 0) >= 2:
                dec, motivo = ("sostituito", "rotazione dopo 2 cicli") if rng.random() < 0.75 else ("tenuto", "progredisce")
            elif stato == "progresso":
                dec, motivo = ("tenuto", "progredisce") if rng.random() < 0.6 else ("sostituito", "varietà")
            else:
                dec, motivo = ("tenuto", "continuità") if rng.random() < 0.5 else ("sostituito", "varietà")
            if dec == "tenuto" and ex.get("chiave_slot"):
                mantieni[ex["chiave_slot"]] = eid
            else:
                da_ruotare.add(eid)
            decisioni.append({"esercizio": ex["esercizio"]["nome"], "id": eid, "stato": stato, "decisione": dec, "motivo": motivo})

    # ---- carichi di partenza [GEN 7.4] -------------------------------------------------
    e1rm_map = {}
    for eid, v in es.items():
        if v.get("e1rm_finale"):
            e1rm_map[eid] = v["e1rm_finale"]
        elif v.get("e1rm_piano") and (not registrato or v["stato"] == "non_eseguito"):
            e1rm_map[eid] = v["e1rm_piano"]

    contesto = {
        "modalita": "continuazione",
        "piano_precedente_id": piano_prec.get("id"),
        "mantieni": mantieni,
        "da_ruotare": sorted(da_ruotare),
        "e1rm": e1rm_map,
        "delta_volume": delta,
        "storico": storico,
        "avvisi": avvisi,
    }
    piano = genera_piano(profilo, settimane, seed, contesto)
    piano["continuita"] = {
        "piano_precedente_id": piano_prec.get("id"),
        "aderenza": aderenza,
        "sedute_eseguite": esito["sedute_eseguite"],
        "sedute_pianificate": esito["sedute_pianificate"],
        "esercizi": list(es.values()),
        "decisioni": decisioni,
        "variazioni_volume": variazioni,
        "livello_precedente": LIVELLI[livello],
    }
    return piano
