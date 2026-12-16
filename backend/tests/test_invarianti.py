"""Controllo a tappeto su profili casuali: regole che devono valere per qualsiasi piano."""

import json
import random

import pytest

from generator import genera_piano
from generator.config import INFORTUNI, OBIETTIVI, SPLIT, SPORT, ZONE
from generator.continuation import continua_piano
from generator.db import get_db
from generator.planner import esclusi_per_infortuni
from generator.simulate import simula_log


def profilo_casuale(R, ids):
    return {
        "sesso": R.choice("MF"), "eta": R.choice([16, 22, 35, 48, 58, 67, 75]), "stile_vita": R.choice(["sedentario", "attivo"]),
        "altezza_cm": R.randint(150, 200), "peso_kg": R.choice([48, 60, 75, 90, 115, 140]),
        "sport": R.sample(sorted(SPORT), R.choice([0, 1, 2, 3])), "focus_sport": R.choice(["bilanciato", "potenziamento", "prevenzione"]),
        "infortuni": R.sample(sorted(INFORTUNI), R.choice([0, 1, 2])), "giorni": R.randint(2, 6),
        "durata_seduta_min": R.choice([30, 45, 60, 75, 90, 120]), "metodologia": R.choice(["auto", "auto", *sorted(SPLIT)]),
        "obiettivo": R.choice(sorted(OBIETTIVI)), "esperienza": R.choice(["principiante", "novizio", "intermedio", "avanzato"]),
        "zone_prioritarie": R.sample(sorted(ZONE), R.choice([0, 1, 2])), "intensita_enfasi": R.choice(["moderata", "forte"]),
        "esercizi_esclusi": R.sample(ids, R.choice([0, 3, 10])),
    }


def verifica(p, prof):
    vietati = set(prof["esercizi_esclusi"]) | esclusi_per_infortuni(prof["infortuni"], get_db())
    limite = p["profilo"]["durata_seduta_min"] * 1.1 + 0.5
    for b in p["blocchi"]:
        for s in b["sedute"]:
            assert s["durata_stimata_min"] <= limite or any("durata stimata" in a and s["nome"] in a for a in p["avvisi"])
            for ex in s["esercizi"]:
                assert ex["esercizio"]["id"] not in vietati
                assert all(a["id"] not in vietati for a in ex.get("alternative") or [])
                kg = [w["carico_kg"] for w in ex["settimane"] if w["tipo"] == "carico" and w.get("carico_kg")]
                assert kg == sorted(kg), (ex["esercizio"]["nome"], kg)
    for w in p["analisi"]["settimane"]:
        for g in w["gruppi"]:
            assert not g.get("mrv") or g["serie"] <= g["mrv"] + 1, (g["gruppo"], g["serie"], g["mrv"])


@pytest.mark.parametrize("seme", range(4))
def test_invarianti_profili_casuali(seme):
    R = random.Random(seme)
    ids = sorted(e["id"] for e in get_db().esercizi)
    for i in range(20):
        prof = profilo_casuale(R, ids)
        p = genera_piano(prof, R.choice([4, 8, 12]), seed=i)
        verifica(p, prof)
        if i % 5 == 0:  # tre cicli di fila, con modifiche e ripianificazione a metà
            for ciclo in range(3):
                fatto = json.loads(json.dumps(simula_log(p, seed=i + ciclo, non_graditi=1)))
                tot = sum(len(b["settimane"]) for b in fatto["blocchi"])
                mod = R.choice([{}, {"giorni": R.randint(2, 6)}, {"infortuni": R.sample(sorted(INFORTUNI), 1)}, {"metodologia": R.choice(sorted(SPLIT))}])
                p = continua_piano(fatto, R.choice([4, 8]), seed=ciclo, modifiche_profilo=mod, fino_a_settimana=R.choice([None, max(1, tot // 2)]))
                prof = {**prof, **mod, "esercizi_esclusi": p["profilo"]["esercizi_esclusi"]}
                verifica(p, prof)
