"""Caricamento del database esercizi curato e funzioni di supporto."""

from __future__ import annotations

import json
import math
from functools import lru_cache
from pathlib import Path

from .config import MUSCOLI_SINERGICI, MUSCOLO_A_GRUPPO, SCHEMI_CORE

DB_PATH = Path(__file__).resolve().parents[1] / "data" / "esercizi.json"
# animazioni pixel art: esercizio -> animazione (generato da scripts/build_animazioni.py)
ANIMAZIONI_PATH = Path(__file__).resolve().parents[2] / "shared" / "animazioni" / "indice.json"


class ExerciseDB:
    def __init__(self, esercizi: list[dict]):
        self.esercizi = esercizi
        self.by_id = {e["id"]: e for e in esercizi}
        for e in esercizi:
            e["contributi"] = contributi_gruppi(e)

    def get(self, eid: str) -> dict | None:
        return self.by_id.get(eid)

    def candidati(self, schema: str, distretto: str | None = None) -> list[dict]:
        out = [e for e in self.esercizi if e["schema"] == schema]
        if schema == "isolamento" and distretto:
            out = [e for e in out if e.get("distretto") == distretto]
        return out

    def cerca(self, q: str = "", schema: str | None = None, distretto: str | None = None) -> list[dict]:
        q = (q or "").strip().lower()
        out = []
        for e in self.esercizi:
            if schema and e["schema"] != schema:
                continue
            if distretto and e.get("distretto") != distretto:
                continue
            if q and q not in e["nome"].lower() and q not in e["id"]:
                continue
            out.append(e)
        return out


@lru_cache(maxsize=1)
def get_db() -> ExerciseDB:
    data = json.loads(DB_PATH.read_text(encoding="utf-8"))
    db = ExerciseDB(data["esercizi"])
    animazioni = indice_animazioni()["esercizi"]
    for e in db.esercizi:
        e["animazione"] = animazioni.get(e["id"])
    return db


@lru_cache(maxsize=1)
def indice_animazioni() -> dict:
    """Indice condiviso con l'app: per ogni esercizio l'id della sua animazione,
    per ogni animazione file dello sprite sheet, numero di frame e fps."""
    if not ANIMAZIONI_PATH.exists():
        return {"animazioni": {}, "esercizi": {}}
    return json.loads(ANIMAZIONI_PATH.read_text(encoding="utf-8"))


def contributi_gruppi(e: dict) -> dict[str, float]:
    """Contributo dell'esercizio a ogni gruppo: 1 primario, 0,5 secondario.

    Regole [GEN 2.2] [P]:
    - un gruppo prende il valore massimo tra i muscoli che lo compongono;
    - "deltoidi" generico (spinte sopra la testa) = anteriori 1 e laterali 0,5;
    - il core/addome conta solo negli esercizi di core o di isolamento addome
      (negli altri è uno stabilizzatore isometrico: 0);
    - nei multiarticolari braccia e deltoide anteriore valgono 0,5 se non
      sono il primo muscolo elencato (lavoro sinergico).
    """
    out: dict[str, float] = {}
    is_core = e["schema"] in SCHEMI_CORE or e.get("distretto") == "addome"
    solo_core = e["schema"] in SCHEMI_CORE - {"carry"}  # anti-movimento: gli altri muscoli sono stabilizzatori
    multi = e.get("tipo") == "multiarticolare"

    def put(gruppo: str, val: float) -> None:
        if gruppo == "addome" and not is_core:
            return
        if solo_core and gruppo != "addome":
            return
        out[gruppo] = max(out.get(gruppo, 0.0), val)

    for i, m in enumerate(e.get("muscoli_primari", [])):
        if m == "deltoidi":
            put("deltoidi_anteriori", 1.0)
            put("deltoidi_laterali", 0.5)
            continue
        g = MUSCOLO_A_GRUPPO.get(m)
        if not g:
            continue
        val = 1.0
        if multi and i > 0 and g in MUSCOLI_SINERGICI:
            val = 0.5
        # negli squat (ginocchio dominante) i glutei, se non sono il primo muscolo, contano 0,5 [P]
        if e["schema"] == "squat" and i > 0 and g == "glutei":
            val = 0.5
        put(g, val)
    for m in e.get("muscoli_secondari", []):
        if m == "deltoidi":
            continue  # stabilizzatore
        g = MUSCOLO_A_GRUPPO.get(m)
        if g:
            put(g, 0.5)
    return out


def similarita(a: dict, b: dict) -> float:
    """Coseno tra i vettori dei contributi muscolari [ENF 5.3]."""
    va, vb = a["contributi"], b["contributi"]
    keys = set(va) | set(vb)
    dot = sum(va.get(k, 0) * vb.get(k, 0) for k in keys)
    na = math.sqrt(sum(v * v for v in va.values()))
    nb = math.sqrt(sum(v * v for v in vb.values()))
    if not na or not nb:
        return 0.0
    return dot / (na * nb)


def attrezzo_principale(e: dict) -> str:
    return (e.get("attrezzatura") or ["altro"])[0]


def scheda_breve(e: dict) -> dict:
    return {
        "id": e["id"],
        "nome": e["nome"],
        "attrezzatura": e.get("attrezzatura", []),
        "schema": e["schema"],
        "distretto": e.get("distretto"),
    }


def scheda_piano(e: dict) -> dict:
    """Esercizio come appare nel piano: scheda breve, indicazioni tecniche e
    contributo ai gruppi muscolari (per contare le serie per muscolo dal diario)."""
    return {
        **scheda_breve(e),
        "cue_tecnici": e.get("cue_tecnici", []),
        "controindicazioni": e.get("controindicazioni", []),
        "gruppi": {g: c for g, c in e.get("contributi", {}).items() if c > 0},
    }
