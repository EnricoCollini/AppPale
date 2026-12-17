"""Piani di riferimento per il test di equivalenza del motore Dart
(app/test/motore_golden_test.dart): per una serie di profili il builder
Python genera il piano, il ciclo successivo con un diario simulato e il
riepilogo; il motore dell'app deve dare esattamente gli stessi JSON.

    python app/tool/genera_golden.py

Per una verifica più ampia (non versionata) con N profili casuali:

    python app/tool/genera_golden.py --casuali 120 --file /tmp/casuali.json.gz
    cd app && GOLDEN=/tmp/casuali.json.gz flutter test test/motore_golden_test.dart
"""

from __future__ import annotations

import argparse
import gzip
import json
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from generator import config  # noqa: E402
from generator.continuation import continua_piano  # noqa: E402
from generator.planner import genera_piano  # noqa: E402
from generator.riepilogo import riepilogo_ciclo  # noqa: E402
from generator.simulate import simula_log  # noqa: E402

DESTINAZIONE = ROOT / "app" / "test" / "golden" / "golden.json.gz"

PROFILI = [
    ({"sesso": "M", "eta": 30, "peso_kg": 80, "altezza_cm": 180, "giorni": 3, "esperienza": "principiante"}, 4, 1),
    ({"sesso": "F", "eta": 26, "peso_kg": 60, "altezza_cm": 165, "giorni": 4, "esperienza": "intermedio", "zone_prioritarie": ["glutei"]}, 8, 7),
    ({"sesso": "M", "eta": 35, "peso_kg": 85, "giorni": 4, "esperienza": "intermedio", "obiettivo": "forza"}, 12, 11),
    ({"sesso": "M", "eta": 41, "peso_kg": 78, "giorni": 6, "esperienza": "avanzato", "obiettivo": "ipertrofia", "durata_seduta_min": 75}, 8, 42),
    ({"sesso": "M", "eta": 28, "peso_kg": 72, "giorni": 5, "esperienza": "novizio", "metodologia": "bro_split"}, 8, 5),
    ({"sesso": "F", "eta": 33, "giorni": 3, "esperienza": "novizio", "metodologia": "push_pull_legs", "sport": ["corsa"], "focus_sport": "prevenzione"}, 4, 99),
    ({"sesso": "M", "eta": 52, "peso_kg": 102, "altezza_cm": 178, "giorni": 2, "stile_vita": "sedentario", "obiettivo": "salute", "infortuni": ["lombare"]}, 4, 3),
    ({"sesso": "M", "eta": 64, "giorni": 3, "esperienza": "intermedio", "infortuni": ["spalla", "ginocchio"], "durata_seduta_min": 45}, 8, 17),
    ({"sesso": "F", "eta": 19, "giorni": 5, "esperienza": "intermedio", "sport": ["nuoto", "basket_pallavolo"], "zone_prioritarie": ["spalle", "braccia", "core"], "intensita_enfasi": "forte"}, 12, 23),
    ({"sesso": "M", "eta": 30, "giorni": 4, "esperienza": "novizio", "metodologia": "upper_lower", "obiettivo": "ricomposizione", "durata_seduta_min": 90, "sport": ["ciclismo", "arrampicata"], "focus_sport": "potenziamento"}, 8, 31),
    ({"sesso": "M", "eta": 24, "giorni": 6, "esperienza": "intermedio", "metodologia": "full_body"}, 4, 8),
    ({"sesso": "F", "eta": 45, "giorni": 2, "esperienza": "avanzato", "obiettivo": "ipertrofia", "durata_seduta_min": 90, "zone_prioritarie": ["polpacci"]}, 4, 123456789),
]

ID = "00000000-0000-4000-8000-{:012d}"
CREATO = "2026-12-17T10:00:00+00:00"


def fissa(piano: dict, n: int) -> dict:
    piano["id"] = ID.format(n)
    piano["creato_il"] = CREATO
    return piano


def casi() -> list[dict]:
    out = []
    for i, (profilo, settimane, seed) in enumerate(PROFILI):
        piano = fissa(genera_piano(profilo, settimane, seed), i * 10)
        caso = {"profilo": profilo, "settimane": settimane, "seed": seed, "id": piano["id"], "creato_il": CREATO, "piano": piano}
        if i % 2 == 0 or i < 4:
            # ciclo successivo dal diario simulato, completo o interrotto a metà
            log = fissa(simula_log(piano, seed=seed + 1, non_graditi=1), i * 10)
            fino = None if i % 3 else max(1, settimane // 2)
            cont = continua_piano(log, 4, seed + 2, fino_a_settimana=fino)
            fissa(cont, i * 10 + 1)
            caso["continuazione"] = {"piano": log, "settimane": 4, "seed": seed + 2, "fino_a_settimana": fino, "id": cont["id"], "risultato": cont}
            caso["riepilogo"] = riepilogo_ciclo(log)
        out.append(caso)
    return out


def profili_casuali(n: int, seed: int = 2026) -> list:
    r = random.Random(seed)
    out = []
    for _ in range(n):
        p = {
            "sesso": r.choice("MF"), "eta": r.randint(15, 75), "peso_kg": r.randint(50, 120), "altezza_cm": r.randint(150, 200),
            "giorni": r.randint(2, 6), "esperienza": r.choice(list(config.LIVELLO_DA_NOME)), "obiettivo": r.choice(list(config.OBIETTIVI)),
            "durata_seduta_min": r.choice([30, 45, 60, 75, 90, 120]), "stile_vita": r.choice(["attivo", "sedentario"]),
            "metodologia": r.choice(["auto"] * 3 + list(config.SPLIT)), "sport": r.sample(list(config.SPORT), r.choice([0, 0, 1, 2])),
            "focus_sport": r.choice(list(config.FOCUS_SPORT)), "infortuni": r.sample(list(config.INFORTUNI), r.choice([0, 0, 0, 1, 2])),
            "zone_prioritarie": r.sample(list(config.ZONE), r.choice([0, 1, 2, 3])), "intensita_enfasi": r.choice(["moderata", "forte"]),
        }
        out.append((p, r.choice([4, 8, 12]), r.randint(1, 10**9)))
    return out


def main() -> None:
    global PROFILI
    ap = argparse.ArgumentParser()
    ap.add_argument("--casuali", type=int, default=0, help="usa N profili casuali invece di quelli fissi")
    ap.add_argument("--file", type=Path, default=DESTINAZIONE)
    args = ap.parse_args()
    if args.casuali:
        PROFILI = profili_casuali(args.casuali)
    dest = args.file.resolve()
    dest.parent.mkdir(parents=True, exist_ok=True)
    dati = json.dumps({"creato_il": CREATO, "casi": casi()}, ensure_ascii=False, separators=(",", ":")).encode()
    dest.write_bytes(gzip.compress(dati, mtime=0))
    print(f"{dest}: {len(dati) // 1024} KB ({dest.stat().st_size // 1024} KB compresso)")


if __name__ == "__main__":
    main()
