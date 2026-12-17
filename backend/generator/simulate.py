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
    a_piramide = {eid for eid in ids if rng.random() < 0.25}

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
                    piramide = ex["esercizio"]["id"] in a_piramide and pres["carico_kg"]
                    serie = []
                    for i in range(pres["serie"]):
                        if stallo:
                            rip = r["min"]
                            kg = ex["settimane"][0]["carico_kg"]
                        else:
                            rip = min(r["max"], r["min"] + k + rng.randint(0, 2) - (1 if i == pres["serie"] - 1 else 0))
                            kg = pres["carico_kg"]
                        if piramide and kg:
                            # piramide: peso che sale e ripetizioni che scendono serie dopo serie
                            passo = 2.5 * (pres["serie"] - 1 - i)
                            kg = max(2.5, kg - passo)
                            rip = rip + (pres["serie"] - 1 - i)
                        serie.append({"kg": kg, "ripetizioni": max(1, rip)})
                    ex.setdefault("log", []).append({"settimana": w["settimana"], "serie": serie})
    for ex in tutti:
        if ex["esercizio"]["id"] in rifiutati:
            ex["gradimento"] = "non_mi_piace"
    p["feedback"] = {"fatica": rng.choice([2, 3, 3]), "nota": "log simulato"}
    return p
