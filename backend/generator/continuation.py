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
from .diario import RIR_ASSUNTO, esito_seduta, memoria_esercizi, miglior_e1rm, serie_voce
from .loads import e1rm
from .planner import genera_piano

SETTIMANE_MAX_ZONA = 16


def _misura(serie: list[dict]) -> tuple[float | None, int]:
    """(miglior e1RM tra le serie della seduta, ripetizioni totali)."""
    tot = sum(int(x.get("ripetizioni") or 0) for x in serie)
    return miglior_e1rm(serie), tot


def _e1rm_alte_rip(serie: list[dict]) -> float | None:
    """e1RM approssimato anche oltre 15 ripetizioni (isolamenti, polpacci...):
    meno preciso, ma per ripartire coi carichi è meglio della stima da profilo."""
    valori = []
    for x in serie:
        try:
            kg, r = float(x.get("kg") or 0), int(x.get("ripetizioni") or 0)
            rir = int(x["rir"]) if x.get("rir") is not None else RIR_ASSUNTO
        except (TypeError, ValueError):
            continue
        if kg > 0 and r > 0:
            valori.append(e1rm(kg, r, rir))
    return max(valori) if valori else None


def settimana_raggiunta(piano: dict) -> int:
    """Ultima settimana con almeno una seduta registrata (completata o saltata); 0 se nessuna."""
    ultima = 0
    for blocco in piano["blocchi"]:
        for w in blocco["settimane"]:
            if any(esito_seduta(s, w["settimana"]) for s in blocco["sedute"]):
                ultima = max(ultima, w["settimana"])
    return ultima


def analizza_log(piano: dict, fino_a_settimana: int | None = None) -> dict:
    """Esito del diario. Con fino_a_settimana (piano interrotto a metà) contano
    solo le settimane fino a quella: le successive non sono "saltate"."""
    esercizi: dict[str, dict] = {}
    pianificate = eseguite = 0
    for blocco in piano["blocchi"]:
        for s in blocco["sedute"]:
            for w in blocco["settimane"]:
                if fino_a_settimana and w["settimana"] > fino_a_settimana:
                    continue
                pianificate += 1
                if esito_seduta(s, w["settimana"]) == "completata":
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
                    best, tot = _misura(serie_voce(voce))
                    dest = info
                    fatto = voce.get("esercizio_id")
                    if fatto and fatto != eid:  # quel giorno ha fatto un'alternativa
                        e_fatto = get_db().get(fatto) or {}
                        dest = esercizi.setdefault(
                            fatto,
                            {"id": fatto, "nome": e_fatto.get("nome", fatto), "ruolo": ex["ruolo"], "misure": [], "gradimento": None, "e1rm_piano": None},
                        )
                    dest["misure"].append({"settimana": voce.get("settimana"), "e1rm": best, "rip_totali": tot, "e1rm_alte": _e1rm_alte_rip(serie_voce(voce))})

    for info in esercizi.values():
        m = sorted(info.pop("misure"), key=lambda x: x["settimana"] or 0)
        info["sedute_registrate"] = len(m)
        alte = [x["e1rm_alte"] for x in m if x["e1rm_alte"]]
        info["e1rm_alte_rip"] = round(alte[-1], 1) if alte else None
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


def continua_piano(
    piano_prec: dict,
    settimane: int = 4,
    seed: int | None = None,
    modifiche_profilo: dict | None = None,
    fino_a_settimana: int | None = None,
) -> dict:
    """Ciclo successivo. fino_a_settimana: il piano precedente è stato interrotto
    a quella settimana (ripianificazione a metà ciclo, es. cambio dei giorni)."""
    if seed is None:
        seed = random.SystemRandom().randint(1, 10**9)
    rng = random.Random(seed)
    db = get_db()
    tot_sett = piano_prec["parametri"]["settimane"]
    if fino_a_settimana is not None:
        fino_a_settimana = int(fino_a_settimana)
        if not 1 <= fino_a_settimana <= tot_sett:
            raise ValueError(f"fino_a_settimana: usa un numero tra 1 e {tot_sett}")
        if fino_a_settimana == tot_sett:
            fino_a_settimana = None
    esito = analizza_log(piano_prec, fino_a_settimana)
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

    sett_prec = fino_a_settimana or tot_sett  # settimane davvero percorse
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
    # memoria per esercizio (ultime serie ed e1RM) da mostrare nel ciclo nuovo
    for eid, m in memoria_esercizi(piano_prec).items():
        storico["esercizi"].setdefault(eid, {"cicli": 0, "stalli_consecutivi": 0}).update(m)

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
    # il blocco in cui si era arrivati (l'ultimo se il ciclo è concluso)
    ultimo_blocco = piano_prec["blocchi"][-1]
    if fino_a_settimana:
        ultimo_blocco = next(b for b in piano_prec["blocchi"] if any(w["settimana"] == fino_a_settimana for w in b["settimane"]))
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
        elif v.get("e1rm_alte_rip"):
            e1rm_map[eid] = v["e1rm_alte_rip"]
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
        "interrotto_alla_settimana": fino_a_settimana,
        "settimane_piano_precedente": tot_sett,
    }
    if fino_a_settimana:
        piano["avvisi"].insert(
            0,
            f"Ripianificato alla settimana {fino_a_settimana} di {tot_sett}: il nuovo piano parte dai carichi e dagli esercizi registrati fin qui.",
        )
    return piano
