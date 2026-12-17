"""Stampa a terminale un piano generato, utile per provare il motore senza frontend.

Esempi:
    python scripts/demo.py --giorni 4 --esperienza intermedio --settimane 8 --seed 1
    python scripts/demo.py --giorni 3 --zone glutei --sport corsa
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from generator import genera_piano  # noqa: E402


def stampa(piano: dict, solo_primo_blocco: bool = False) -> None:
    par = piano["parametri"]
    print(f"Piano {par['settimane']} settimane · {par['split_nome']} · livello {par['livello_nome']} · {par['obiettivo_nome']}")
    print(f"Progressione: {par['modello_progressione_nome']} · zone prioritarie: {par['zone_prioritarie'] or '-'} · sport: {par['sport'] or '-'}")
    for b in piano["blocchi"]:
        print(f"\n=== Blocco {b['indice']} ({b['fase']}) ===")
        for s in b["sedute"]:
            print(f"  {s['nome']} ({s['giorno']}, ~{s['durata_stimata_min']} min)")
            for e in s["esercizi"]:
                r = e["ripetizioni"]
                sett = " | ".join(
                    f"{w['serie']}x{r['min']}-{r['max']} @RIR{w['rir']}" + (f" {w['carico_kg']}kg" if w["carico_kg"] else "")
                    for w in e["settimane"]
                )
                prio = "*" if e["prioritario"] else " "
                print(f"   {prio} {e['esercizio']['nome'][:38]:38} {e['ruolo'][:4]} {sett}")
        if solo_primo_blocco:
            break
    w = piano["analisi"]["settimane"][0]
    print("\nVolume settimana 1 (serie frazionarie / target):")
    for r in w["gruppi"]:
        if "target" in r:
            print(f"   {r['nome']:22} {r['serie']:5} / {r['target']:3}  freq {r['frequenza']}  {r['stato']}  ({r['tier']})")
    for a in piano["avvisi"] + piano["analisi"]["avvisi"]:
        print(" ! " + a)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--giorni", type=int, default=3)
    ap.add_argument("--esperienza", default="novizio")
    ap.add_argument("--obiettivo", default="ibrido")
    ap.add_argument("--metodologia", default="auto")
    ap.add_argument("--sesso", default="M")
    ap.add_argument("--eta", type=int, default=30)
    ap.add_argument("--peso", type=float, default=75)
    ap.add_argument("--altezza", type=float, default=178)
    ap.add_argument("--stile", default="attivo")
    ap.add_argument("--zone", default="")
    ap.add_argument("--sport", default="")
    ap.add_argument("--durata", type=int, default=60)
    ap.add_argument("--settimane", type=int, default=4)
    ap.add_argument("--seed", type=int, default=None)
    a = ap.parse_args()
    piano = genera_piano(
        {
            "sesso": a.sesso,
            "eta": a.eta,
            "peso_kg": a.peso,
            "altezza_cm": a.altezza,
            "stile_vita": a.stile,
            "giorni": a.giorni,
            "esperienza": a.esperienza,
            "obiettivo": a.obiettivo,
            "metodologia": a.metodologia,
            "zone_prioritarie": [z for z in a.zone.split(",") if z],
            "sport": [s for s in a.sport.split(",") if s],
            "durata_seduta_min": a.durata,
        },
        a.settimane,
        a.seed,
    )
    stampa(piano)
