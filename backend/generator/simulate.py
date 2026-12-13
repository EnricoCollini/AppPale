"""Simulatore di log: riempie un piano con serie "eseguite" plausibili.

Serve per provare la modalità continuazione senza dover allenarsi davvero
(endpoint demo e test). Non usato dal motore di generazione.
"""

from __future__ import annotations

import copy
import random


def simula_log(piano: dict, seed: int = 0, prob_stallo: float = 0.2, prob_saltata: float = 0.05, non_graditi: int = 1) -> dict:
    rng = random.Random(seed)
    p = copy.deepcopy(piano)
    tutti = [ex for b in p["blocchi"] for s in b["sedute"] for ex in s["esercizi"]]
    ids = sorted({ex["esercizio"]["id"] for ex in tutti})
    in_stallo = {eid for eid in ids if rng.random() < prob_stallo}
    rifiutabili = sorted({ex["esercizio"]["id"] for ex in tutti if ex["ruolo"] != "principale"})
    rifiutati = set(rng.sample(rifiutabili, min(non_graditi, len(rifiutabili))))

    for b in p["blocchi"]:
        for s in b["sedute"]:
            for w in b["settimane"]:
                if rng.random() < prob_saltata:
                    continue  # seduta saltata
                for ex in s["esercizi"]:
                    pres = next(x for x in ex["settimane"] if x["settimana"] == w["settimana"])
                    r = ex["ripetizioni"]
                    stallo = ex["esercizio"]["id"] in in_stallo
                    k = w["settimana"] - b["settimane"][0]["settimana"]
                    serie = []
                    for i in range(pres["serie"]):
                        if stallo:
                            rip = r["min"]
                            kg = ex["settimane"][0]["carico_kg"]
                            rir = max(0, pres["rir"] - 1)
                        else:
                            rip = min(r["max"], r["min"] + k + rng.randint(0, 2) - (1 if i == pres["serie"] - 1 else 0))
                            kg = pres["carico_kg"]
                            rir = pres["rir"] + rng.choice([-1, 0, 0, 1])
                        serie.append({"kg": kg, "ripetizioni": max(1, rip), "rir": max(0, rir)})
                    ex.setdefault("log", []).append({"settimana": w["settimana"], "serie": serie})
    for ex in tutti:
        if ex["esercizio"]["id"] in rifiutati:
            ex["gradimento"] = "non_mi_piace"
    p["feedback"] = {"fatica": rng.choice([2, 3, 3]), "nota": "log simulato"}
    return p
