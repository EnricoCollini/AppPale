"""Esporta per l'app AppPale Arcade i dati del motore del builder
(app/assets/motore/motore.json): database esercizi, catalogo di mobilità,
tabelle di config.py, template di seduta e regole di preparazione.

Il motore in Dart (app/lib/motore/) è un porting di backend/generator e usa
queste stesse tabelle, così webapp e app generano lo stesso piano a parità di
profilo e seed (lo controlla app/test/motore_golden_test.dart con i piani di
riferimento creati da tool/genera_golden.py). Va rilanciato quando cambiano il
database o le regole:

    python app/tool/esporta_motore.py
    python app/tool/genera_golden.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from generator import analysis, config, preparazione  # noqa: E402
from generator.db import get_db  # noqa: E402
from generator.templates import SEQUENZE, TEMPLATES  # noqa: E402

DESTINAZIONE = ROOT / "app" / "assets" / "motore" / "motore.json"


def jsonabile(v):
    """set -> lista ordinata, tuple -> lista, chiavi intere -> stringhe."""
    if isinstance(v, dict):
        return {str(k): jsonabile(x) for k, x in v.items()}
    if isinstance(v, (set, frozenset)):
        return sorted(jsonabile(x) for x in v)
    if isinstance(v, (list, tuple)):
        return [jsonabile(x) for x in v]
    return v


def dati() -> dict:
    tabelle = {}
    for nome in dir(config):
        if nome.isupper():
            tabelle[nome] = jsonabile(getattr(config, nome))
    sport = {
        s: {f: jsonabile(config.profilo_sport(s, f)) for f in config.FOCUS_SPORT} for s in config.SPORT
    }
    # boost in ordine di chiave: in Python viene da un set, l'ordine non conta
    for per_focus in sport.values():
        for r in per_focus.values():
            r["boost"] = dict(sorted(r["boost"].items()))
    prep = {
        nome: jsonabile(getattr(preparazione, nome))
        for nome in ("ZONE_SCHEMA", "DISTRETTO_ZONA", "ZONA_INFORTUNIO", "ESCLUSI_SEMPRE", "EVITA", "UTILI", "AVVICINAMENTO")
    }
    return {
        "versione": 1,
        "nota": "Generato da app/tool/esporta_motore.py: non modificarlo a mano.",
        "esercizi": get_db().esercizi,
        "mobilita": list(preparazione.catalogo().values()),
        "config": tabelle,
        "sport": sport,
        "templates": jsonabile(TEMPLATES),
        "sequenze": {f"{split}|{giorni}": seq for (split, giorni), seq in SEQUENZE.items()},
        "preparazione": prep,
        "nomi_schemi": analysis.NOMI_SCHEMI,
    }


def main() -> None:
    DESTINAZIONE.parent.mkdir(parents=True, exist_ok=True)
    DESTINAZIONE.write_text(json.dumps(dati(), ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"{DESTINAZIONE.relative_to(ROOT)}: {DESTINAZIONE.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
