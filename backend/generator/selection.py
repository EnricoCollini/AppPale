"""Scelta pesata e casuale degli esercizi, e proposta di alternative.

La probabilità di scegliere un esercizio è proporzionale a un peso che parte
dalla popolarità (quanto è comune in palestra) e viene corretto da livello,
ruolo dello slot, enfasi, sport, varietà e sicurezza [MET 6.5].
"""

from __future__ import annotations

import random
from dataclasses import dataclass, field

from .db import ExerciseDB, attrezzo_principale, scheda_breve, similarita

ESPONENTE_POPOLARITA = 1.4


@dataclass
class SelectionContext:
    db: ExerciseDB
    rng: random.Random
    livello: int
    eta: int
    bmi: float
    obiettivo: str
    esclusi: set[str] = field(default_factory=set)
    gruppi_prioritari: set[str] = field(default_factory=set)
    esercizi_bonus: set[str] = field(default_factory=set)
    bonus_unilaterale: bool = False
    da_ruotare: set[str] = field(default_factory=set)  # esercizi del ciclo precedente da cambiare
    penalita: dict[str, float] = field(default_factory=dict)  # infortuni e focus sport: peso x k
    bonus_forte: set[str] = field(default_factory=set)  # focus "prevenzione": esercizi di prevenzione x3


def ammesso(e: dict, ctx: SelectionContext) -> bool:
    if e["id"] in ctx.esclusi:
        return False
    liv = e["livello"]
    if liv > ctx.livello + 1:
        return False
    if liv == ctx.livello + 1 and e["complessita_tecnica"] == "alta":
        return False
    if ctx.eta >= 60 and e["complessita_tecnica"] == "alta":
        return False
    return True


def peso(e: dict, slot: dict, ctx: SelectionContext, seduta: list[dict], usati_settimana: set[str]) -> float:
    w = float(e["popolarita"]) ** ESPONENTE_POPOLARITA
    ruolo = slot["ruolo"]
    pref = slot.get("pref")
    attr = attrezzo_principale(e)

    # livello
    if e["livello"] > ctx.livello:
        w *= 0.35
    if ctx.livello == 1:
        w *= {"bassa": 1.5, "media": 1.0, "alta": 0.3}[e["complessita_tecnica"]]

    # ruolo dello slot
    if ruolo == "principale":
        if e.get("tipo") == "multiarticolare" and not e.get("unilaterale"):
            w *= 1.5
        if ctx.livello >= 3 and attr == "bilanciere":
            w *= 1.6
        if ctx.obiettivo == "forza" and attr == "bilanciere":
            w *= 2.0
        if e.get("unilaterale"):
            w *= 0.4
    if ctx.livello >= 2 and attr == "corpo_libero" and e["schema"] in ("squat", "hinge", "lunge", "push_orizzontale"):
        # dal livello 2 gli esercizi di gambe a corpo libero sono troppo leggeri per uno slot di forza
        w *= 0.1 if ruolo in ("principale", "secondario") else 0.3
    if ruolo in ("accessorio", "isolamento"):
        if attr in ("macchina", "cavi"):
            w *= 1.2

    # suggerimenti del template
    if pref == "macchina":
        w *= 3.0 if attr in ("macchina", "multipower") else 0.4
    elif pref == "inclinata":
        w *= 4.0 if "pettorale_alto" in e.get("muscoli_primari", []) else 0.15
    elif pref == "piana":
        w *= 0.15 if "pettorale_alto" in e.get("muscoli_primari", []) else 1.5
    elif pref == "leggero":
        w *= {"basso": 3.0, "medio": 1.0, "alto": 0.15}[e["carico_assiale_colonna"]]
    elif pref == "pesante":
        w *= {"basso": 0.6, "medio": 1.0, "alto": 2.0}[e["carico_assiale_colonna"]]
    elif pref == "cavi_macchina":
        w *= 2.0 if attr in ("macchina", "cavi") else 0.6

    # enfasi su muscoli prioritari [MET 6.5]
    if any(e["contributi"].get(g, 0) >= 1 for g in ctx.gruppi_prioritari):
        w *= 1.8

    # sport complementari
    if e["id"] in ctx.bonus_forte:
        w *= 3.5
    elif e["id"] in ctx.esercizi_bonus:
        w *= 2.0
    w *= ctx.penalita.get(e["id"], 1.0)
    if ctx.bonus_unilaterale and e.get("unilaterale") and ruolo != "principale":
        w *= 1.5

    # varietà nella settimana [MET 6.5, V17] e rotazione rispetto al ciclo precedente
    if e["id"] in usati_settimana:
        w *= 0.3 if ruolo == "principale" else 0.08
    if e["id"] in ctx.da_ruotare:
        w *= 0.12

    # sicurezza: niente due esercizi a carico assiale alto nella stessa seduta [MET 6.5]
    # (in uno slot "pesante" voluto dal template, es. Lower Power del PHUL, si accetta [MET V13])
    if e["carico_assiale_colonna"] == "alto" and any(x["carico_assiale_colonna"] == "alto" for x in seduta):
        w *= 0.6 if pref == "pesante" else 0.2

    # profilo fisico
    if ctx.bmi >= 30:
        if attr in ("macchina", "cavi"):
            w *= 1.3
        if attr == "corpo_libero" and e["schema"] in ("push_orizzontale", "pull_verticale", "lunge"):
            w *= 0.4
    if ctx.eta >= 50 and e["carico_assiale_colonna"] == "alto":
        w *= 0.6
    return w


def candidati_slot(slot: dict, ctx: SelectionContext) -> list[dict]:
    return [e for e in ctx.db.candidati(slot["schema"], slot.get("distretto")) if ammesso(e, ctx)]


def scegli(slot: dict, ctx: SelectionContext, seduta: list[dict], usati_settimana: set[str], escludi: set[str] | None = None) -> dict | None:
    cand = [e for e in candidati_slot(slot, ctx) if not escludi or e["id"] not in escludi]
    # nella stessa seduta non si ripete lo stesso esercizio
    ids_seduta = {x["id"] for x in seduta}
    cand = [e for e in cand if e["id"] not in ids_seduta]
    if not cand:
        return None
    pesi = [peso(e, slot, ctx, seduta, usati_settimana) for e in cand]
    return ctx.rng.choices(cand, weights=pesi, k=1)[0]


def alternative(scelto: dict, slot: dict, ctx: SelectionContext, n: int = 4) -> list[dict]:
    """Alternative per lo slot (es. macchina occupata) [MET 6.8, ENF 5.3].

    Ordina per somiglianza muscolare e popolarità, preferendo un attrezzo
    diverso (se la macchina è occupata serve qualcosa di diverso).
    """
    cand = [e for e in candidati_slot(slot, ctx) if e["id"] != scelto["id"]]
    if not cand:
        return []
    attr = attrezzo_principale(scelto)
    db_alt = set(scelto.get("alternative", []))

    def score(e: dict) -> float:
        s = similarita(scelto, e)
        s += 0.25 if attrezzo_principale(e) != attr else 0.0
        s += 0.15 if e["id"] in db_alt else 0.0
        s += e["popolarita"] / 20
        s -= 0.3 if e["livello"] > ctx.livello else 0.0
        return s

    cand.sort(key=score, reverse=True)
    scelti = cand[:n]
    # almeno una alternativa con attrezzo diverso, se esiste
    if scelti and all(attrezzo_principale(e) == attr for e in scelti):
        diverso = next((e for e in cand[n:] if attrezzo_principale(e) != attr), None)
        if diverso:
            scelti[-1] = diverso
    return [scheda_breve(e) for e in scelti]
