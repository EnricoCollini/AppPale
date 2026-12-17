"""Generazione del piano: split, slot, volume, scelta esercizi, progressione.

Pipeline [MET 6]:
 1. normalizza il profilo            (profile.py)
 2. sceglie split e modello           (templates.py)
 3. crea gli slot di ogni seduta       (template + sport + zone prioritarie)
 4. sceglie gli esercizi               (selection.py, pesato per popolarità + random)
 5. bilancia le serie sui target       (conteggio frazionario 1 / 0,5)
 6. ordina, controlla durata e limiti
 7. proietta la progressione settimana per settimana (serie, ripetizioni, RIR, kg)
 8. calcola l'analisi del volume       (analysis.py)
"""

from __future__ import annotations

import copy
import math
import random
import uuid
from datetime import datetime, timezone

from . import analysis, preparazione
from .config import (
    DISTRETTI_RIP_ALTE,
    SCHEMI_CORE,
    ESERCIZI_MAX_SEDUTA,
    GIORNI_SETTIMANA,
    GRUPPI_INFERIORI,
    GRUPPI_MEV_RIDOTTO,
    GRUPPI_PRINCIPALI,
    GRUPPI_SUPERIORI,
    GRUPPO_A_DISTRETTO,
    LIVELLI,
    MODELLI_PROGRESSIONE,
    OBIETTIVI,
    RANGE_RIP,
    RANGE_RIP_ALTE,
    RANGE_RIP_MIN_PRINCIPIANTE,
    RECUPERO_SEC,
    RIR_PRINCIPIANTE,
    RIR_SCARICO,
    RIR_SETTIMANE,
    RISCALDAMENTO_MIN,
    SECONDI_PER_SERIE,
    SERIE_DEFAULT,
    SERIE_MAX_SEDUTA,
    SERIE_MAX_SLOT,
    SERIE_MIN_SLOT,
    SPLIT,
    INFORTUNI,
    SPORT,
    SPORT_BOOST_MAX,
    profilo_sport,
    TETTO_PER_SEDUTA,
    VOLUME,
    VOLUME_ADDOME,
    VOLUME_PRIORITARIO,
    ZONE,
)
from .db import attrezzo_principale, get_db, scheda_piano
from .loads import (
    area_corpo,
    arrotonda,
    calibrazione_personale,
    carico_da_e1rm,
    crescita_settimanale,
    nota_carico,
    scheda_alternativa,
    stima_e1rm_iniziale,
    testo_progressione,
)
from .profile import normalizza_profilo
from .selection import SelectionContext, alternative, scegli
from .templates import TEMPLATES, scegli_split

VERSIONE_SCHEMA = "1.3"
RANGO_RUOLO = {"principale": 0, "prioritario": 1, "secondario": 2, "accessorio": 3, "isolamento": 4, "core": 5}
TIPI_CORE = ["anti_extension", "anti_rotation", "anti_lateral_flexion"]


# ---------------------------------------------------------------------------
# Target di volume
# ---------------------------------------------------------------------------
def calcola_target(profilo: dict, delta_volume: dict | None = None) -> dict:
    """Target settimanali per gruppo [GEN 2.4, ENF 2.1, 3.1]."""
    d = profilo["derivati"]
    L = d["livello"]
    V = VOLUME[L]
    zone = d["zone_attive"]
    n_zone = len(zone)
    intensita = d["intensita_enfasi"]

    prio: dict[str, int] = {}
    for z in zone:
        for g, delta in ZONE[z].items():
            t = VOLUME_PRIORITARIO[L][intensita] + delta - 2 * (n_zone - 1)
            prio[g] = max(prio.get(g, 0), t)

    boost: dict[str, int] = {}
    for s in profilo["sport"]:
        for g, b in profilo_sport(s, profilo.get("focus_sport", "bilanciato"))["boost"].items():
            boost[g] = boost.get(g, 0) + b
    boost = {g: max(-SPORT_BOOST_MAX, min(SPORT_BOOST_MAX, b)) for g, b in boost.items()}

    aree_prio = {("upper" if g in GRUPPI_SUPERIORI else "lower") for g in prio if g != "addome"}
    target = {}
    for g in GRUPPI_PRINCIPALI:
        if g == "addome":
            base = VOLUME_ADDOME[L]
            tetto = base + 4
            mrv = base + 6
        else:
            base = V["mev"] - (2 if g in GRUPPI_MEV_RIDOTTO else 0)
            if g == "polpacci":
                base = max(4, base - 2)
            tetto = V["mav"][1]
            mrv = V["mrv"]
        if profilo["stile_vita"] == "sedentario":
            base -= 1
        if profilo["obiettivo"] == "salute":
            base -= 2
            tetto -= 2
        base = base + boost.get(g, 0) + (delta_volume or {}).get(g, 0)
        tier = "sport" if boost.get(g, 0) > 0 else "standard"
        inc = V["inc"]
        if g in prio:
            tier = "prioritario"
            t = min(prio[g], VOLUME_PRIORITARIO[L]["tetto"], mrv)
            base = max(base, t - 2)
            tetto = t
            inc = 1
        elif prio and g != "addome":
            area = "upper" if g in GRUPPI_SUPERIORI else "lower"
            if area in aree_prio:
                # le serie in più della zona si recuperano dai muscoli che ne condividono il recupero [ENF 2.1]
                pavimento = max(math.ceil(base / 3), min(base, 4))
                base = max(pavimento, base - 2)
                tier = "ridotto"
        base = max(2, min(base, mrv - 2))
        tetto = max(base, min(tetto, mrv))
        target[g] = {"tier": tier, "inizio": base, "tetto": tetto, "mrv": mrv, "inc": inc, "sport": boost.get(g, 0)}
    return target


def target_settimana(target: dict, blocco_idx: int, k: int) -> dict[str, int]:
    """Target della settimana di carico k (0-based) del blocco [GEN 7.3, ENF 2.1 rampa]."""
    out = {}
    for g, t in target.items():
        start = min(t["inizio"] + t["inc"] * blocco_idx, t["tetto"])
        out[g] = min(start + t["inc"] * k, t["tetto"])
    return out


# ---------------------------------------------------------------------------
# Struttura di blocchi e settimane
# ---------------------------------------------------------------------------
def struttura_blocchi(settimane: int, livello: int, obiettivo: str) -> list[dict]:
    """Blocchi da 4 settimane. Scarico [GEN 6.2]: livello 1 solo dopo ≥10 settimane,
    livello 2 ogni ~8, livelli 3-4 ogni blocco (3 + 1)."""
    n = settimane // 4
    blocchi = []
    for b in range(n):
        ultima = (b + 1) * 4
        if livello >= 3:
            scarico = True
        elif livello == 2:
            scarico = ultima == 8
        else:
            scarico = ultima == 12
        fase = "accumulo"
        if obiettivo in ("ibrido", "forza") and b % 2 == 1:
            fase = "intensificazione"
        tipi = ["carico"] * 4
        if scarico:
            tipi[3] = "scarico"
        blocchi.append(
            {
                "indice": b + 1,
                "fase": fase,
                "settimane": [{"settimana": b * 4 + i + 1, "tipo": tipi[i]} for i in range(4)],
            }
        )
    return blocchi


def rir_settimana(k: int, n_carico: int, livello: int, slot: dict, profilo: dict) -> int:
    if livello == 1:
        rir = RIR_PRINCIPIANTE[min(k, 3)]
    else:
        rir = RIR_SETTIMANE[n_carico][k]
        if slot["ruolo"] in ("isolamento", "core") and k >= 2 and livello >= 3:
            rir = max(0, rir - 1)
    e = slot["esercizio"]
    if e.get("tipo") == "multiarticolare" and attrezzo_principale(e) in ("bilanciere", "trap_bar"):
        rir = max(1, rir)
    if profilo["eta"] >= 60:
        rir = max(2, rir)
    if profilo["stile_vita"] == "sedentario" and k == 0:
        rir = min(4, rir + 1)
    return rir


def range_ripetizioni(slot: dict, profilo: dict, focus: str | None, fase: str) -> dict:
    e = slot["esercizio"]
    rr = e.get("range_ripetizioni_consigliato") or {"min": 8, "max": 12, "unita": "ripetizioni"}
    if rr["unita"] != "ripetizioni" or slot["ruolo"] == "core":
        return {"min": rr["min"], "max": rr["max"], "unita": rr["unita"]}
    ruolo = slot["ruolo"]
    obiettivo = profilo["obiettivo"]
    lo, hi = RANGE_RIP[obiettivo][ruolo]
    if e.get("distretto") in DISTRETTI_RIP_ALTE:
        lo, hi = RANGE_RIP_ALTE
    if focus == "forza" and ruolo in ("principale", "secondario"):
        lo, hi = (3, 5) if ruolo == "principale" else (6, 10)
    elif focus == "ipertrofia" and ruolo in ("principale", "secondario"):
        lo, hi = (8, 12)
    if fase == "intensificazione" and ruolo in ("principale", "secondario"):
        lo, hi = max(3, lo - 2), max(5, hi - 2)
    if profilo["derivati"]["livello"] == 1 and ruolo in ("principale", "secondario"):
        if lo < RANGE_RIP_MIN_PRINCIPIANTE:
            lo, hi = RANGE_RIP_MIN_PRINCIPIANTE, max(hi, 10)
    # serie molto pesanti solo con bilanciere: con manubri, macchine e cavi almeno 6 ripetizioni [P]
    if lo < 6 and attrezzo_principale(e) not in ("bilanciere", "trap_bar", "multipower"):
        lo, hi = 6, max(hi, 10)
    # coerenza con il range tipico dell'esercizio (es. stacco da terra)
    if lo > rr["max"]:
        lo, hi = max(rr["min"], rr["max"] - 3), rr["max"] + 2
    return {"min": lo, "max": hi, "unita": "ripetizioni"}


# ---------------------------------------------------------------------------
# Volume e vincoli sulle sedute
# ---------------------------------------------------------------------------
def volume_sedute(sedute: list[dict]) -> tuple[dict[str, float], list[dict[str, float]]]:
    tot: dict[str, float] = {}
    per: list[dict[str, float]] = []
    for s in sedute:
        v: dict[str, float] = {}
        for sl in s["slots"]:
            for g, c in sl["esercizio"]["contributi"].items():
                v[g] = v.get(g, 0) + c * sl["serie"]
        per.append(v)
        for g, x in v.items():
            tot[g] = tot.get(g, 0) + x
    return tot, per


def durata_seduta(seduta: dict) -> float:
    sec = sum(sl["serie"] * (SECONDI_PER_SERIE + RECUPERO_SEC[sl["ruolo"]]) for sl in seduta["slots"])
    return RISCALDAMENTO_MIN + sec / 60


def puo_aggiungere(seduta: dict, sl: dict, vol_seduta: dict[str, float], profilo: dict) -> bool:
    L = profilo["derivati"]["livello"]
    if sl["serie"] >= SERIE_MAX_SLOT[sl["ruolo"]]:
        return False
    if sum(x["serie"] for x in seduta["slots"]) >= SERIE_MAX_SEDUTA[L]:
        return False
    for g, c in sl["esercizio"]["contributi"].items():
        if c >= 1 and vol_seduta.get(g, 0) + c > TETTO_PER_SEDUTA:
            return False
    extra = (SECONDI_PER_SERIE + RECUPERO_SEC[sl["ruolo"]]) / 60
    return durata_seduta(seduta) + extra <= profilo["durata_seduta_min"] * 1.1


DISTRETTO_A_GRUPPO = {v: k for k, v in GRUPPO_A_DISTRETTO.items()}


def esclusi_per_infortuni(infortuni: list[str], db) -> set[str]:
    """Esercizi da togliere per gli infortuni del profilo: elenco esplicito più
    le caratteristiche indicate in evita_se (es. carico assiale alto)."""
    out: set[str] = set()
    for i in infortuni:
        regole = INFORTUNI[i]
        out |= set(regole["evita"])
        for campo, valori in regole.get("evita_se", {}).items():
            out |= {e["id"] for e in db.esercizi if e.get(campo) in valori}
    return out


def ammesso(seduta: dict, distretto: str) -> bool:
    """Il distretto è coerente col giorno? (niente gambe nel Pull, niente bicipiti nel Push...)"""
    if distretto in seduta.get("escludi", ()):
        return False
    if seduta.get("solo") and distretto not in seduta["solo"]:
        return False
    if distretto == "avambracci":
        return "upper" in seduta["area"]
    area = _area_gruppo(DISTRETTO_A_GRUPPO.get(distretto, distretto))
    return area is None or area in seduta["area"]


def _area_gruppo(g: str) -> str | None:
    if g in GRUPPI_SUPERIORI:
        return "upper"
    if g in GRUPPI_INFERIORI:
        return "lower"
    return None


def _nuovo_slot(schema, ruolo, distretto=None, pref=None, chiave=None, prioritario=False):
    return {
        "schema": schema,
        "ruolo": ruolo,
        "distretto": distretto,
        "pref": pref,
        "opz": False,
        "prioritario": prioritario,
        "chiave": chiave,
        "esercizio": None,
        "serie": 0,
    }


class Generatore:
    def __init__(self, profilo: dict, settimane: int, seed: int, contesto: dict | None = None):
        self.p = profilo
        self.d = profilo["derivati"]
        self.L = self.d["livello"]
        self.settimane = settimane
        self.seed = seed
        self.rng = random.Random(seed)
        self.ctx_cont = contesto or {}
        self.db = get_db()
        self.calibrazione = calibrazione_personale(self.ctx_cont.get("e1rm") or {}, self.p, self.db) if self.ctx_cont.get("e1rm") else {}
        self.avvisi: list[str] = []
        gruppi_prio = {g for z in self.d["zone_attive"] for g in ZONE[z]}
        focus = profilo.get("focus_sport", "bilanciato")
        self.regole_sport = {s: profilo_sport(s, focus) for s in profilo["sport"]}
        self.esclusi_infortuni = esclusi_per_infortuni(profilo.get("infortuni", []), self.db)
        bonus = {eid for r in self.regole_sport.values() for eid in r["esercizi_bonus"]}
        bonus |= {eid for i in profilo.get("infortuni", []) for eid in INFORTUNI[i]["bonus"]}
        penalita: dict[str, float] = {}
        for regole in [*self.regole_sport.values(), *(INFORTUNI[i] for i in profilo.get("infortuni", []))]:
            for eid, k in regole.get("penalizza", {}).items():
                penalita[eid] = penalita.get(eid, 1.0) * k
        self.sel = SelectionContext(
            db=self.db,
            rng=self.rng,
            livello=self.L,
            eta=profilo["eta"],
            bmi=self.d["bmi"],
            obiettivo=profilo["obiettivo"],
            esclusi=set(profilo["esercizi_esclusi"]) | self.esclusi_infortuni,
            gruppi_prioritari=gruppi_prio,
            esercizi_bonus=bonus,
            bonus_unilaterale=any(r.get("bonus_unilaterale") for r in self.regole_sport.values()),
            penalita=penalita,
            bonus_forte={eid for r in self.regole_sport.values() for eid in r["esercizi_bonus"]} if focus == "prevenzione" else set(),
            da_ruotare=set(self.ctx_cont.get("da_ruotare", [])),
        )
        self.gruppi_prio = gruppi_prio
        self.target = calcola_target(profilo, self.ctx_cont.get("delta_volume"))

    # ------------------------------------------------------------------ slot
    def crea_sedute(self, sequenza: list[str]) -> list[dict]:
        giorni = GIORNI_SETTIMANA[len(sequenza)]
        occorrenze: dict[str, int] = {}
        sedute = []
        core_i = 0
        nomi_visti: dict[str, int] = {}
        for i, tname in enumerate(sequenza):
            t = TEMPLATES[tname]
            occ = occorrenze.get(tname, 0) + 1
            occorrenze[tname] = occ
            nomi_visti[t["nome"]] = nomi_visti.get(t["nome"], 0) + 1
            slots = []
            for j, s in enumerate(t["slots"]):
                schema, distretto = s["schema"], s["distretto"]
                if schema == "core":
                    schema = TIPI_CORE[core_i % 3]
                    core_i += 1
                sl = _nuovo_slot(schema, s["ruolo"], distretto, s["pref"], chiave=f"{tname}#{occ}:{j}")
                sl["opz"] = s["opz"]
                slots.append(sl)
            sedute.append(
                {
                    "template": tname,
                    "nome": t["nome"],
                    "area": set(t["area"]),
                    "escludi": set(t.get("escludi", ())),
                    "solo": set(t.get("solo", ())),
                    "focus": t.get("focus"),
                    "giorno": giorni[i],
                    "slots": slots,
                }
            )
        # nomi univoci (Push 1 / Push 2)
        for nome, n in nomi_visti.items():
            if n > 1:
                k = 0
                for s in sedute:
                    if s["nome"] == nome:
                        k += 1
                        s["nome"] = f"{nome} {k}"
        self._slot_opzionali(sedute)
        self._slot_sport(sedute)
        self._slot_prioritari(sedute)
        return sedute

    def _slot_opzionali(self, sedute):
        """Livello 1 o sedute corte: niente slot opzionali oltre il massimo [MET V11]."""
        cap = ESERCIZI_MAX_SEDUTA[self.L]
        if self.p["durata_seduta_min"] <= 45:
            cap = min(cap, 5)
        for s in sedute:
            while len(s["slots"]) > cap and any(x["opz"] for x in s["slots"]):
                idx = max(i for i, x in enumerate(s["slots"]) if x["opz"])
                s["slots"].pop(idx)

    def _slot_sport(self, sedute):
        extra = [x for r in self.regole_sport.values() for x in r["slot_extra"]]
        extra += [x for i in self.p.get("infortuni", []) for x in INFORTUNI[i].get("slot_extra", [])]
        for schema, distretto in dict.fromkeys(extra):
            if schema == "rotation":
                # sostituisce uno slot core nella seduta che ne ha uno
                for s in sedute:
                    core = [x for x in s["slots"] if x["ruolo"] == "core" and x["schema"] != "rotation"]
                    if core and not any(x["schema"] == "rotation" for x in s["slots"]):
                        core[0]["schema"] = "rotation"
                        core[0]["chiave"] = (core[0]["chiave"] or "") + ":rot"
                        break
            else:
                cand = [s for s in sedute if ammesso(s, distretto) and not any(x.get("distretto") == distretto for x in s["slots"])]
                if not cand:
                    # ogni seduta ha già quel distretto: il lavoro di prevenzione va comunque aggiunto
                    cand = [s for s in sedute if ammesso(s, distretto) and len(s["slots"]) < ESERCIZI_MAX_SEDUTA[self.L]]
                if cand:
                    s = min(cand, key=lambda s: len(s["slots"]))
                    sl = _nuovo_slot(schema, "isolamento", distretto, chiave=f"{s['template']}:sport-{distretto}")
                    sl["protetto"] = True  # lavoro di prevenzione voluto: il bilanciamento non lo toglie
                    s["slots"].append(sl)

    def _slot_prioritari(self, sedute):
        """Enfasi: lavoro diretto della zona in almeno 2 sedute (3 per i polpacci),
        messo presto nella seduta [MET 6.3.6, ENF 2.2-2.3]."""
        for g in sorted(self.gruppi_prio):
            distretto = GRUPPO_A_DISTRETTO.get(g)
            if not distretto:
                continue
            fmin = 3 if g == "polpacci" else 2
            fmin = max(fmin, math.ceil(self.target[g]["tetto"] / TETTO_PER_SEDUTA))
            def ha_diretto(s):
                return any(x.get("distretto") == distretto for x in s["slots"])

            presenti = sum(1 for s in sedute if ha_diretto(s))
            # solo nei giorni coerenti: con un PPL a 3 giorni i polpacci restano nel giorno gambe
            cand = [s for s in sedute if not ha_diretto(s) and ammesso(s, distretto)]
            if presenti + len(cand) < min(fmin, 2):
                self.avvisi.append(
                    f"Zona prioritaria {g.replace('_', ' ')}: con questo split ha lavoro diretto "
                    f"{'1 volta' if presenti + len(cand) == 1 else f'{presenti + len(cand)} volte'} a settimana. "
                    "Per allenarla più spesso scegli upper/lower o full body."
                )
            cand.sort(key=lambda s: len(s["slots"]))
            for s in cand[: max(0, fmin - presenti)]:
                s["slots"].append(_nuovo_slot("isolamento", "isolamento", distretto, chiave=f"{s['template']}:prio-{g}", prioritario=True))
            for s in sedute:
                for x in s["slots"]:
                    if x.get("distretto") == distretto:
                        x["prioritario"] = True

    # ------------------------------------------------------------- esercizi
    def scegli_esercizi(self, sedute, mantieni: dict[str, str] | None = None, usati: set[str] | None = None):
        mantieni = mantieni or {}
        usati = usati if usati is not None else set()
        tutti = [(s, sl) for s in sedute for sl in s["slots"] if sl["esercizio"] is None]
        tutti.sort(key=lambda x: RANGO_RUOLO[x[1]["ruolo"]])
        for s, sl in tutti:
            scelte_seduta = [x["esercizio"] for x in s["slots"] if x["esercizio"]]
            eid = mantieni.get(sl["chiave"])
            e = self.db.get(eid) if eid else None
            if e and (e["id"] in self.sel.esclusi or e["id"] in {x["id"] for x in scelte_seduta}):
                e = None
            if e is None:
                e = scegli(sl, self.sel, scelte_seduta, usati)
            if e is None and sl["schema"] == "isolamento":
                sl["_vuoto"] = True
                continue
            if e is None:
                # nessun candidato: si allarga allo schema vicino [MET 6.8]
                vicino = {"lunge": "squat", "squat": "lunge", "push_verticale": "push_orizzontale"}.get(sl["schema"])
                if vicino:
                    sl["schema"] = vicino
                    e = scegli(sl, self.sel, scelte_seduta, usati)
            if e is None:
                sl["_vuoto"] = True
                continue
            sl["esercizio"] = e
            usati.add(e["id"])
        for s in sedute:
            s["slots"] = [x for x in s["slots"] if not x.get("_vuoto")]
        return usati

    # --------------------------------------------------------------- volume
    def serie_iniziali(self, sedute):
        for s in sedute:
            for sl in s["slots"]:
                if sl["serie"] == 0:
                    sl["serie"] = SERIE_DEFAULT[sl["ruolo"]][self.L]

    def bilancia(self, sedute, obiettivi: dict[str, int], solo_aumenti=False, nuovi_slot=True, usati=None):
        """Porta il volume frazionario di ogni gruppo entro [target-1, target+2] [MET 6.4].

        Ordine: prima si tolgono le serie in eccesso (libera spazio nelle sedute),
        poi si aggiungono quelle mancanti, poi si ricontrolla l'eccesso."""
        usati = usati if usati is not None else set()
        if not solo_aumenti:
            self._riduci_eccessi(sedute, obiettivi)
        for _ in range(300):
            tot, per = volume_sedute(sedute)
            deficit = sorted(
                ((obiettivi[g] - tot.get(g, 0), g) for g in GRUPPI_PRINCIPALI if tot.get(g, 0) < obiettivi[g] - 0.5),
                reverse=True,
            )
            fatto = False
            for _, g in deficit:
                if self._aggiungi_serie(sedute, per, g):
                    fatto = True
                    break
                if nuovi_slot and self._aggiungi_slot(sedute, g, usati):
                    fatto = True
                    break
            if not fatto:
                break
        if not solo_aumenti:
            self._riduci_eccessi(sedute, obiettivi)
        # a metà blocco (solo_aumenti) gli slot hanno già le serie delle settimane precedenti: non si tolgono
        self._rientra_mrv(sedute, obiettivi, togli_slot=not solo_aumenti)

    def _rientra_mrv(self, sedute, obiettivi, togli_slot=False):
        """Nessun gruppo oltre l'MRV settimanale (rotazioni e volume indiretto possono sforare).
        Se togliere serie non basta (slot già al minimo), toglie un esercizio complementare
        intero: prima l'enfasi della zona, poi gli accessori."""
        for _ in range(60):
            tot, _ = volume_sedute(sedute)
            oltre = sorted(((tot.get(g, 0) - t["mrv"], g) for g, t in self.target.items() if tot.get(g, 0) > t["mrv"]), reverse=True)
            if not oltre:
                return
            g = oltre[0][1]
            if self._togli_serie(sedute, g, tot, self.target[g]["mrv"], obiettivi):
                continue
            if not togli_slot or not self._togli_slot(sedute, g, tot, obiettivi):
                return

    def _togli_slot(self, sedute, g, tot, obiettivi) -> bool:
        cand = []
        for s in sedute:
            if len(s["slots"]) <= 3:
                continue
            for sl in s["slots"]:
                contr = sl["esercizio"]["contributi"]
                if contr.get(g, 0) < 1 or sl["ruolo"] in ("principale", "core") or sl.get("protetto"):
                    continue
                # gli altri muscoli dell'esercizio non devono finire sotto il loro target
                if any(h != g and tot.get(h, 0) - c * sl["serie"] < obiettivi.get(h, 0) - 1 for h, c in contr.items() if c >= 1):
                    continue
                rango = 0 if "prio-" in (sl.get("chiave") or "") else (1 if sl["ruolo"] in ("accessorio", "isolamento") else 2)
                cand.append((rango, -sl["serie"], s, sl))
        if not cand:
            return False
        cand.sort(key=lambda x: x[:2])
        _, _, s, sl = cand[0]
        s["slots"].remove(sl)
        return True

    def _riduci_eccessi(self, sedute, obiettivi):
        for _ in range(300):
            tot, per = volume_sedute(sedute)
            eccesso = sorted(
                ((tot.get(g, 0) - obiettivi[g], g) for g in GRUPPI_PRINCIPALI if tot.get(g, 0) > obiettivi[g] + 2),
                reverse=True,
            )
            fatto = False
            for _, g in eccesso:
                if self._togli_serie(sedute, g, tot, obiettivi[g], obiettivi):
                    fatto = True
                    break
            if not fatto:
                break

    def _sfora_mrv(self, sl, tot) -> bool:
        """Una serie in più di questo esercizio porterebbe un gruppo oltre l'MRV settimanale?"""
        return any(h in self.target and tot.get(h, 0) + c > self.target[h]["mrv"] for h, c in sl["esercizio"]["contributi"].items() if c > 0)

    def _aggiungi_serie(self, sedute, per, g) -> bool:
        distretto = GRUPPO_A_DISTRETTO.get(g)
        cand = []
        tot: dict[str, float] = {}
        for v in per:
            for h, x in v.items():
                tot[h] = tot.get(h, 0) + x
        for i, s in enumerate(sedute):
            for sl in s["slots"]:
                c = sl["esercizio"]["contributi"].get(g, 0)
                if c < 1:
                    continue
                if not puo_aggiungere(s, sl, per[i], self.p) or self._sfora_mrv(sl, tot):
                    continue
                diretto = sl.get("distretto") == distretto or (g == "addome" and sl["ruolo"] == "core")
                pri = 0 if diretto else (1 if sl["ruolo"] in ("secondario", "accessorio") else 2)
                if sl["ruolo"] == "principale":
                    pri = 3
                cand.append((pri, sl["serie"], -per[i].get(g, 0), i, sl))
        if not cand:
            return False
        cand.sort(key=lambda x: x[:3])
        cand[0][4]["serie"] += 1
        return True

    def _aggiungi_slot(self, sedute, g, usati) -> bool:
        distretto = GRUPPO_A_DISTRETTO.get(g)
        if not distretto:
            return False
        area = _area_gruppo(g)
        cap = ESERCIZI_MAX_SEDUTA[self.L]
        _, per = volume_sedute(sedute)
        cand = []
        for i, s in enumerate(sedute):
            if not ammesso(s, distretto):
                continue
            if len(s["slots"]) >= cap:
                continue
            if any(x.get("distretto") == distretto for x in s["slots"]):
                continue
            if per[i].get(g, 0) + SERIE_MIN_SLOT > TETTO_PER_SEDUTA:
                continue
            prova = {"slots": s["slots"] + [{"serie": SERIE_MIN_SLOT, "ruolo": "isolamento"}]}
            if durata_seduta(prova) > self.p["durata_seduta_min"] * 1.1:
                continue
            cand.append((sum(x["serie"] for x in s["slots"]), i, s))
        if not cand:
            return False
        cand.sort(key=lambda x: x[:2])
        s = cand[0][2]
        schema = "isolamento"
        sl = _nuovo_slot(schema, "isolamento", distretto, chiave=f"{s['template']}:extra-{distretto}", prioritario=g in self.gruppi_prio)
        if g == "addome":
            sl = _nuovo_slot(schema, "core", distretto, chiave=f"{s['template']}:extra-addome")
        e = scegli(sl, self.sel, [x["esercizio"] for x in s["slots"]], usati)
        if e is None:
            return False
        sl["esercizio"] = e
        sl["serie"] = SERIE_MIN_SLOT
        usati.add(e["id"])
        s["slots"].append(sl)
        return True

    def _togli_serie(self, sedute, g, tot, obiettivo, obiettivi=None) -> bool:
        distretto = GRUPPO_A_DISTRETTO.get(g)
        cand = []
        # multiarticolari non principali: si toglie una serie solo se nessun altro
        # muscolo primario dell'esercizio scende sotto il suo target
        if obiettivi is not None and tot.get(g, 0) > obiettivo + 3:
            for s in sedute:
                for sl in s["slots"]:
                    contr = sl["esercizio"]["contributi"]
                    if sl["ruolo"] in ("principale", "isolamento", "core") or contr.get(g, 0) < 1 or sl["serie"] <= SERIE_MIN_SLOT:
                        continue
                    if all(tot.get(h, 0) - c >= obiettivi.get(h, 0) - 1 for h, c in contr.items() if c >= 1 and h in obiettivi):
                        cand.append((2, -sl["serie"], s, sl))
        for s in sedute:
            for sl in s["slots"]:
                if sl.get("distretto") != distretto:
                    continue
                c = sl["esercizio"]["contributi"].get(g, 0)
                if sl["serie"] > SERIE_MIN_SLOT:
                    cand.append((0, -sl["serie"], s, sl))
                elif tot.get(g, 0) - c * sl["serie"] >= obiettivo - 1 and not sl["prioritario"] and not sl.get("protetto"):
                    cand.append((1, 0, s, sl))
            # infine i principali, mai sotto 3 serie
            for s in sedute:
                for sl in s["slots"]:
                    contr = sl["esercizio"]["contributi"]
                    if sl["ruolo"] == "principale" and contr.get(g, 0) >= 1 and sl["serie"] > 3:
                        if all(tot.get(h, 0) - c >= obiettivi.get(h, 0) - 1 for h, c in contr.items() if c >= 1 and h in obiettivi):
                            cand.append((3, -sl["serie"], s, sl))
        if not cand:
            return False
        cand.sort(key=lambda x: x[:2])
        tipo, _, s, sl = cand[0]
        if tipo in (0, 2, 3):
            sl["serie"] -= 1
        else:
            s["slots"].remove(sl)
        return True

    def bilancia_push_pull(self, sedute):
        """Vincolo V5 [MET 6.9]: serie di trazione ≥ serie di spinta."""
        push_s = ("push_orizzontale", "push_verticale")
        pull_s = ("pull_orizzontale", "pull_verticale")
        for _ in range(20):
            push = sum(sl["serie"] for s in sedute for sl in s["slots"] if sl["schema"] in push_s)
            pull = sum(sl["serie"] for s in sedute for sl in s["slots"] if sl["schema"] in pull_s)
            if pull >= push:
                return
            tot, per = volume_sedute(sedute)
            cand = [
                (sl["serie"], i, sl)
                for i, s in enumerate(sedute)
                for sl in s["slots"]
                if sl["schema"] in pull_s and puo_aggiungere(s, sl, per[i], self.p) and not self._sfora_mrv(sl, tot)
            ]
            if cand:
                min(cand, key=lambda x: x[:2])[2]["serie"] += 1
                continue
            rid = [sl for s in sedute for sl in s["slots"] if sl["schema"] in push_s and sl["ruolo"] != "principale" and sl["serie"] > SERIE_MIN_SLOT]
            if not rid:
                return
            max(rid, key=lambda x: x["serie"])["serie"] -= 1

    def riempi_tempo(self, sedute, usati):
        """Più giorni o sedute più lunghe = più volume, non sedute più corte.

        Il target base (MEV) con tante sedute finisce prima del tempo indicato:
        finché le sedute restano sotto il 90% della durata, alza di una serie il
        volume di partenza dei gruppi, fino al MAV e lasciando 2 serie di margine
        sotto l'MRV per la rampa del ciclo [GEN 2.4, ENF 2.1]."""
        soglia = self.p["durata_seduta_min"] * 0.9
        originali = {g: (t["inizio"], t["tetto"]) for g, t in self.target.items()}
        alzati = 0
        for _ in range(8):
            if sum(durata_seduta(s) for s in sedute) / len(sedute) >= soglia:
                break
            prima = sum(sl["serie"] for s in sedute for sl in s["slots"])
            foto = copy.deepcopy(sedute), {g: dict(t) for g, t in self.target.items()}, set(usati)
            mossi = False
            for g, t in self.target.items():
                if t["tier"] == "ridotto":
                    continue
                limite = min(t.setdefault("tetto_base", t["tetto"]), t["mrv"] - 2)
                if t["inizio"] < limite:
                    t["inizio"] += 1
                    t["tetto"] = min(t["mrv"], max(t["tetto"], t["inizio"] + t["inc"] * 2))
                    mossi = True
            if not mossi:
                break
            self.bilancia(sedute, target_settimana(self.target, 0, 0), usati=usati)
            tot, _ = volume_sedute(sedute)
            # niente gruppi oltre il massimo recuperabile (MRV): il volume indiretto
            # dei multiarticolari conta. Se succede, si torna al giro precedente.
            sforano = any(tot.get(g, 0) > t["mrv"] for g, t in self.target.items())
            if sforano or sum(sl["serie"] for s in sedute for sl in s["slots"]) <= prima:
                sedute[:] = foto[0]
                self.target = foto[1]
                usati.clear()
                usati.update(foto[2])
                break
            alzati += 1
        # il target di partenza diventa quello davvero raggiunto (mai sotto quello base)
        tot, _ = volume_sedute(sedute)
        for g, t in self.target.items():
            base, tetto = originali[g]
            t["inizio"] = max(base, min(t["inizio"], math.floor(tot.get(g, 0))))
            t["tetto"] = max(tetto, min(t["tetto"], t["inizio"] + t["inc"] * 2))
            t.pop("tetto_base", None)
        if alzati:
            self.avvisi.append(
                f"Hai tempo per più lavoro: volume di partenza alzato per riempire le sedute da {self.p['durata_seduta_min']} min "
                "(entro il range ottimale per il tuo livello e sotto il massimo recuperabile)."
            )

    def controlla_durata(self, sedute):
        limite = self.p["durata_seduta_min"] * 1.1
        for s in sedute:
            for _ in range(40):
                if durata_seduta(s) <= limite:
                    break
                cand = [x for x in s["slots"] if x["serie"] > SERIE_MIN_SLOT and x["ruolo"] != "principale" and not x["prioritario"]]
                if not cand:
                    cand = [x for x in s["slots"] if x["serie"] > SERIE_MIN_SLOT]
                if not cand:
                    break
                max(cand, key=lambda x: (RANGO_RUOLO[x["ruolo"]], x["serie"]))["serie"] -= 1
            if durata_seduta(s) > limite:
                self.avvisi.append(
                    f"{s['nome']}: durata stimata {round(durata_seduta(s))} min oltre i {self.p['durata_seduta_min']} disponibili; "
                    "usa superserie tra isolamenti antagonisti (es. curl + pushdown) per rientrare."
                )

    @staticmethod
    def ordina(sedute):
        def key(x):
            r = x[1]["ruolo"]
            rank = RANGO_RUOLO[r]
            if r == "isolamento" and x[1]["prioritario"]:
                rank = RANGO_RUOLO["prioritario"]
            return (rank, x[0])

        for s in sedute:
            s["slots"] = [sl for _, sl in sorted(enumerate(s["slots"]), key=key)]

    # ---------------------------------------------------------- progressione
    def progressione_serie(self, sedute, blocco: dict, blocco_idx: int, usati):
        """Serie per ogni settimana del blocco: rampa di volume, poi scarico [GEN 6.2, 7.3]."""
        tipi = [w["tipo"] for w in blocco["settimane"]]
        n_carico = sum(1 for t in tipi if t == "carico")
        for s in sedute:
            for sl in s["slots"]:
                sl["serie_sett"] = []
        k = 0
        for t in tipi:
            if t == "carico":
                if k > 0:
                    obiettivi = target_settimana(self.target, blocco_idx, k)
                    self.bilancia(sedute, obiettivi, solo_aumenti=True, nuovi_slot=False, usati=usati)
                for s in sedute:
                    for sl in s["slots"]:
                        sl["serie_sett"].append(sl["serie"])
                k += 1
            else:
                for s in sedute:
                    for sl in s["slots"]:
                        ultimo = sl["serie_sett"][-1] if sl["serie_sett"] else sl["serie"]
                        sl["serie_sett"].append(max(1, math.ceil(ultimo / 2)))
        # riporta le serie al valore della prima settimana (base per il blocco successivo)
        for s in sedute:
            for sl in s["slots"]:
                sl["serie"] = sl["serie_sett"][0]
        return n_carico

    def prescrizione(self, sl, seduta, blocco, n_carico, settimane_carico_precedenti):
        e = sl["esercizio"]
        rr = sl.get("rr_override") or range_ripetizioni(sl, self.p, seduta.get("focus"), blocco["fase"])
        modello = self.d["modello_progressione"]
        if sl["ruolo"] in ("isolamento", "accessorio", "core") and modello != "lineare":
            modello_sl = "doppia"
        elif sl["ruolo"] in ("isolamento", "accessorio", "core"):
            modello_sl = "doppia"
        else:
            modello_sl = modello
        e1 = (self.ctx_cont.get("e1rm") or {}).get(e["id"])
        fonte = "storico" if e1 else "stima"
        if e1 is None and rr["unita"] == "ripetizioni":
            e1 = stima_e1rm_iniziale(e, self.p)
            fattore = self.calibrazione.get(area_corpo(e))
            if e1 and fattore and fattore != 1:
                e1 = round(e1 * fattore, 1)
                fonte = "stima_calibrata"
        g = crescita_settimanale(self.L)
        sett = []
        k = 0
        ultimo_kg = None
        for i, w in enumerate(blocco["settimane"]):
            serie = sl["serie_sett"][i]
            if w["tipo"] == "carico":
                rir = rir_settimana(k, n_carico, self.L, sl, self.p)
                kg = None
                if e1:
                    e1_k = e1 * (1 + g) ** (settimane_carico_precedenti + k)
                    kg = arrotonda(e, carico_da_e1rm(e1_k, rr["min"], rir))
                    ultimo_kg = kg
                sett.append({"settimana": w["settimana"], "tipo": "carico", "serie": serie, "rir": rir, "carico_kg": kg})
                k += 1
            else:
                kg = None
                if ultimo_kg is not None:
                    kg = arrotonda(e, ultimo_kg * 0.9) if e.get("tipo") == "multiarticolare" else ultimo_kg
                sett.append({"settimana": w["settimana"], "tipo": "scarico", "serie": serie, "rir": RIR_SCARICO, "carico_kg": kg})
        rec = e.get("recupero_consigliato") or {}
        recupero = RECUPERO_SEC[sl["ruolo"]]
        if rec:
            recupero = int(min(max(recupero, rec.get("min_sec", recupero)), rec.get("max_sec", recupero)))
        return {
            "ripetizioni": rr,
            "recupero_sec": recupero,
            "modello": modello_sl,
            "progressione": testo_progressione(modello_sl, sl["ruolo"], e, self.L),
            "e1rm_kg": round(e1, 1) if e1 else None,
            "fonte_carico": fonte if e1 else None,
            "nota_carico": nota_carico(e),
            "settimane": sett,
        }

    # -------------------------------------------------------------- blocchi
    def ruota(self, sedute, storico: set[str], quota: float = 0.5):
        """Nuovo blocco: tiene i principali, ruota circa metà di accessori e isolamenti
        [GEN 7.2, Kassiano 2022: variare poco e con criterio].

        Ruota prima gli slot rimasti uguali nel blocco precedente e preferisce
        esercizi mai usati nei blocchi precedenti (storico), così nei piani da
        8-12 settimane il blocco 3 non torna uguale al blocco 1."""
        ruotabili = [(s, sl) for s in sedute for sl in s["slots"] if sl["ruolo"] != "principale"]
        n = max(1, round(len(ruotabili) * quota)) if ruotabili else 0
        prec = getattr(self, "_ruotati_prec", set())
        fermi = [x for x in ruotabili if id(x[1]) not in prec]
        appena = [x for x in ruotabili if id(x[1]) in prec]
        self.rng.shuffle(fermi)
        self.rng.shuffle(appena)
        scelti = (fermi + appena)[:n]
        usati = {sl["esercizio"]["id"] for s in sedute for sl in s["slots"]}
        cambiati = 0
        ruotati = set()
        for s, sl in scelti:
            vecchio = sl["esercizio"]
            seduta_altri = [x["esercizio"] for x in s["slots"] if x is not sl]
            nuovo = scegli(sl, self.sel, seduta_altri, usati - {vecchio["id"]}, escludi=storico | usati) or scegli(
                sl, self.sel, seduta_altri, usati - {vecchio["id"]}, escludi={vecchio["id"]}
            )
            if nuovo:
                sl["esercizio"] = nuovo
                usati.add(nuovo["id"])
                storico.add(nuovo["id"])
                ruotati.add(id(sl))
                cambiati += 1
        self._ruotati_prec = ruotati
        return cambiati

    def esporta_blocco(self, sedute, blocco, n_carico, settimane_carico_prec, b_idx) -> dict:
        out_sedute = []
        for si, s in enumerate(sedute):
            esercizi = []
            for ei, sl in enumerate(s["slots"]):
                e = sl["esercizio"]
                pres = self.prescrizione(sl, s, blocco, n_carico, settimane_carico_prec)
                esercizi.append(
                    {
                        "slot_id": f"b{b_idx + 1}-s{si + 1}-e{ei + 1}",
                        "chiave_slot": sl["chiave"],
                        "ordine": ei + 1,
                        "schema": sl["schema"],
                        "ruolo": sl["ruolo"],
                        "distretto": sl.get("distretto"),
                        "pref": sl.get("pref"),
                        "prioritario": bool(sl["prioritario"]),
                        "esercizio": scheda_piano(e),
                        "alternative": [scheda_alternativa(get_db().get(a["id"]), self.p, self.ctx_cont.get("e1rm")) for a in alternative(e, sl, self.sel)],
                        **pres,
                        "log": [],
                        "gradimento": None,
                    }
                )
            out_sedute.append(
                {
                    "seduta_id": f"b{b_idx + 1}-s{si + 1}",
                    "indice": si + 1,
                    "nome": s["nome"],
                    "template": s["template"],
                    "giorno": s["giorno"],
                    "focus": s.get("focus"),
                    "area": sorted(s["area"]),
                    "durata_stimata_min": round(durata_seduta({"slots": [{"serie": x["serie_sett"][0], "ruolo": x["ruolo"]} for x in s["slots"]]})),
                    "esercizi": esercizi,
                }
            )
        return {**blocco, "sedute": out_sedute}

    # ---------------------------------------------------------------- main
    def genera(self) -> dict:
        split, sequenza, avv_split = scegli_split(self.p)
        self.avvisi.extend(avv_split)
        sedute = self.crea_sedute(sequenza)
        usati = self.scegli_esercizi(sedute, self.ctx_cont.get("mantieni"))
        self.serie_iniziali(sedute)
        self.bilancia(sedute, target_settimana(self.target, 0, 0), usati=usati)
        self.riempi_tempo(sedute, usati)
        self.bilancia_push_pull(sedute)
        self.controlla_durata(sedute)
        self.ordina(sedute)

        blocchi_def = struttura_blocchi(self.settimane, self.L, self.p["obiettivo"])
        blocchi = []
        settimane_carico = 0
        storico = {sl["esercizio"]["id"] for s in sedute for sl in s["slots"]}
        for b_idx, blocco in enumerate(blocchi_def):
            if b_idx > 0:
                self.ruota(sedute, storico)
                self.bilancia(sedute, target_settimana(self.target, b_idx, 0), usati=usati)
                self.bilancia_push_pull(sedute)
                self.controlla_durata(sedute)
                self.ordina(sedute)
            n_carico = self.progressione_serie(sedute, blocco, b_idx, usati)
            blocchi.append(self.esporta_blocco(sedute, blocco, n_carico, settimane_carico, b_idx))
            settimane_carico += n_carico
            # le settimane di scarico non fanno crescere l'e1RM
        piano = self._assembla(split, blocchi)
        return piano

    def _assembla(self, split, blocchi) -> dict:
        p = copy.deepcopy(self.p)
        d = p["derivati"]
        piano = {
            "id": str(uuid.uuid4()),
            "versione_schema": VERSIONE_SCHEMA,
            "creato_il": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "generazione": {
                "modalita": self.ctx_cont.get("modalita", "nuova"),
                "seed": self.seed,
                "piano_precedente_id": self.ctx_cont.get("piano_precedente_id"),
            },
            "profilo": p,
            "parametri": {
                "settimane": self.settimane,
                "livello": self.L,
                "livello_nome": LIVELLI[self.L],
                "obiettivo": p["obiettivo"],
                "obiettivo_nome": OBIETTIVI[p["obiettivo"]],
                "split": split,
                "split_nome": SPLIT[split]["nome"],
                "giorni_pesi": d["giorni_pesi"],
                "modello_progressione": d["modello_progressione"],
                "modello_progressione_nome": MODELLI_PROGRESSIONE[d["modello_progressione"]],
                "zone_prioritarie": d["zone_attive"],
                "intensita_enfasi": d["intensita_enfasi"],
                "sport": p["sport"],
                "target_volume": self.target,
                "focus_sport": p.get("focus_sport", "bilanciato"),
                "note_sport": [r["nota"] for r in self.regole_sport.values()],
                "infortuni": [{"id": i, "nome": INFORTUNI[i]["nome"], "nota": INFORTUNI[i]["nota"]} for i in p.get("infortuni", [])],
                "esercizi_evitati_per_infortuni": sorted(self.esclusi_infortuni),
                # per l'app, offline: e1RM di partenza stimati per tutto il catalogo,
                # range di ripetizioni con cui la webapp prescrive un esercizio
                # aggiunto a una seduta, crescita settimanale dell'e1RM per i kg
                "stime_e1rm": stime_e1rm(p, self.ctx_cont.get("e1rm"), self.calibrazione),
                "ripetizioni_aggiunta": ripetizioni_aggiunta(p),
                "crescita_e1rm_settimanale": crescita_settimanale(self.L),
            },
            "blocchi": blocchi,
            "storico": self.ctx_cont.get("storico") or {"cicli_completati": 0, "esercizi": {}, "zone": {}},
            "avvisi": self.ctx_cont.get("avvisi", []) + self.avvisi,
        }
        preparazione.aggiungi(piano)
        piano["analisi"] = analysis.analizza(piano)
        return piano


def stime_e1rm(profilo: dict, e1rm_noti: dict | None = None, calibrazione: dict | None = None) -> dict[str, float]:
    out = {}
    for e in get_db().esercizi:
        rr = e.get("range_ripetizioni_consigliato") or {}
        if rr.get("unita", "ripetizioni") != "ripetizioni":
            continue
        v = (e1rm_noti or {}).get(e["id"])
        if not v:
            v = stima_e1rm_iniziale(e, profilo)
            if v and calibrazione and calibrazione.get(area_corpo(e)):
                v *= calibrazione[area_corpo(e)]
        if v:
            out[e["id"]] = round(v, 1)
    return out


def ruolo_aggiunta(e: dict) -> str:
    """Ruolo di un esercizio aggiunto dall'utente a una seduta."""
    if e["schema"] in SCHEMI_CORE or e.get("distretto") == "addome":
        return "core"
    if e["schema"] == "isolamento":
        return "isolamento"
    return "accessorio"


def ripetizioni_aggiunta(profilo: dict) -> dict[str, dict]:
    return {
        e["id"]: range_ripetizioni({"esercizio": e, "ruolo": ruolo_aggiunta(e)}, profilo, None, "accumulo")
        for e in get_db().esercizi
    }


def genera_piano(profilo_raw: dict, settimane: int = 4, seed: int | None = None, contesto: dict | None = None) -> dict:
    if settimane not in (4, 8, 12):
        raise ValueError("settimane: usa 4, 8 o 12")
    profilo, avvisi = normalizza_profilo(profilo_raw)
    if seed is None:
        seed = random.SystemRandom().randint(1, 10**9)
    g = Generatore(profilo, settimane, int(seed), contesto)
    g.avvisi.extend(avvisi)
    if profilo.get("infortuni"):
        g.avvisi.append(
            f"Infortuni indicati: {len(g.esclusi_infortuni)} esercizi tolti e alternative più tollerate in evidenza. "
            "Il piano non sostituisce il fisioterapista: se il dolore supera 3/10 o peggiora il giorno dopo, riduci carico o ampiezza."
        )
    return g.genera()
