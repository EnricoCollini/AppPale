"""Test della modalità 2: ciclo successivo a partire da un piano concluso."""

import copy
import json

from generator import genera_piano
from generator.continuation import analizza_log, continua_piano
from generator.simulate import simula_log

BASE = {"sesso": "M", "eta": 30, "altezza_cm": 178, "peso_kg": 75, "giorni": 4, "esperienza": "novizio"}


def ids(piano, blocco=-1):
    return {ex["esercizio"]["id"] for s in piano["blocchi"][blocco]["sedute"] for ex in s["esercizi"]}


def principali(piano, blocco=-1):
    return {ex["chiave_slot"]: ex["esercizio"]["id"] for s in piano["blocchi"][blocco]["sedute"] for ex in s["esercizi"] if ex["ruolo"] == "principale"}


def roundtrip(p):
    return json.loads(json.dumps(p))  # come se passasse dal client


def test_continuazione_con_diario():
    p1 = genera_piano(BASE, 4, seed=3)
    fatto = roundtrip(simula_log(p1, seed=1, prob_stallo=0.0, non_graditi=1))
    rifiutato = next(ex["esercizio"]["id"] for b in fatto["blocchi"] for s in b["sedute"] for ex in s["esercizi"] if ex["gradimento"])
    p2 = continua_piano(fatto, 8, seed=4)

    assert p2["generazione"]["modalita"] == "continuazione"
    assert p2["generazione"]["piano_precedente_id"] == p1["id"]
    assert p2["storico"]["cicli_completati"] == 1
    assert len(p2["blocchi"]) == 2
    # il non gradito sparisce ed entra negli esclusi
    assert rifiutato in p2["profilo"]["esercizi_esclusi"]
    assert all(rifiutato not in ids(p2, b) for b in range(2))
    # continuità: le ancore senza stallo restano nello stesso slot
    prec = principali(p1)
    nuovo = principali(p2, 0)
    tenuti = [k for k, v in prec.items() if nuovo.get(k) == v]
    assert len(tenuti) >= len(prec) - 1
    # varietà: almeno qualche esercizio diverso
    assert ids(p2, 0) != ids(p1)
    # i carichi ripartono dal diario
    fonti = [ex["fonte_carico"] for s in p2["blocchi"][0]["sedute"] for ex in s["esercizi"] if ex["fonte_carico"]]
    assert "storico" in fonti
    assert p2["continuita"]["aderenza"] > 0.8
    assert p2["continuita"]["decisioni"]


def test_esercizio_in_stallo_viene_ruotato_se_non_principale():
    p1 = genera_piano(BASE, 4, seed=8)
    fatto = roundtrip(simula_log(p1, seed=2, prob_stallo=1.0, non_graditi=0))
    p2 = continua_piano(fatto, 4, seed=1)
    for d in p2["continuita"]["decisioni"]:
        if d["stato"] in ("stallo", "regressione") and d["motivo"] != "esercizio principale (ancora)":
            assert d["decisione"] == "sostituito"
    # stallo diffuso: il volume non sale
    assert all(v <= 1 for v in p2["continuita"]["variazioni_volume"].values())


def test_stallo_due_cicli_cambia_anche_il_principale():
    p1 = genera_piano(BASE, 4, seed=8)
    p2 = continua_piano(roundtrip(simula_log(p1, seed=2, prob_stallo=1.0, non_graditi=0)), 4, seed=1)
    p3 = continua_piano(roundtrip(simula_log(p2, seed=3, prob_stallo=1.0, non_graditi=0)), 4, seed=1)
    cambiati = [d for d in p3["continuita"]["decisioni"] if d["motivo"] == "stallo da 2 cicli"]
    assert cambiati
    assert p3["storico"]["cicli_completati"] == 2


def test_continuazione_senza_diario():
    p1 = genera_piano(BASE, 4, seed=5)
    p2 = continua_piano(roundtrip(p1), 4, seed=6)
    assert any("Nessun log" in a for a in p2["avvisi"])
    assert p2["continuita"]["aderenza"] == 1.0


def test_passaggio_di_livello_principiante():
    p1 = genera_piano({**BASE, "esperienza": "principiante", "giorni": 3}, 8, seed=5)
    p2 = continua_piano(roundtrip(simula_log(p1, seed=1, prob_stallo=0.0, prob_saltata=0.0, non_graditi=0)), 4, seed=6)
    assert p2["parametri"]["livello"] == 2
    assert any("Passaggio di livello" in a for a in p2["avvisi"])


def test_zona_prioritaria_scade_dopo_16_settimane():
    prof = {**BASE, "giorni": 4, "esperienza": "intermedio", "zone_prioritarie": ["glutei"]}
    p = genera_piano(prof, 12, seed=1)
    p = continua_piano(roundtrip(p), 8, seed=2)
    assert p["parametri"]["zone_prioritarie"] == ["glutei"]
    p = continua_piano(roundtrip(p), 4, seed=3)
    assert p["parametri"]["zone_prioritarie"] == []
    assert any("torna al volume standard" in a for a in p["avvisi"])


def test_formato_log_semplice():
    p1 = genera_piano(BASE, 4, seed=5)
    ex = p1["blocchi"][0]["sedute"][0]["esercizi"][0]
    ex["log"] = [
        {"settimana": 1, "kg": 50, "ripetizioni": [8, 8, 7], "rir": 2},
        {"settimana": 3, "kg": 55, "ripetizioni": [8, 8, 8], "rir": 2},
    ]
    esito = analizza_log(p1)
    info = esito["esercizi"][ex["esercizio"]["id"]]
    assert info["stato"] == "progresso"
    assert info["variazione_pct"] > 5


def test_modifiche_profilo_in_continuazione():
    p1 = genera_piano(BASE, 4, seed=5)
    p2 = continua_piano(roundtrip(p1), 4, seed=6, modifiche_profilo={"giorni": 3, "zone_prioritarie": ["spalle"]})
    assert p2["parametri"]["giorni_pesi"] == 3
    assert p2["parametri"]["zone_prioritarie"] == ["spalle"]


def test_diario_piramide_senza_rir():
    """Peso e ripetizioni diversi per serie, nessun RIR: la progressione si legge lo stesso."""
    p1 = genera_piano(BASE, 4, seed=5)
    ex = p1["blocchi"][0]["sedute"][0]["esercizi"][0]
    ex["log"] = [
        {"settimana": 1, "serie": [{"kg": 40, "ripetizioni": 10}, {"kg": 45, "ripetizioni": 8}, {"kg": 50, "ripetizioni": 6}]},
        {"settimana": 3, "kg": [42.5, 47.5, 52.5], "ripetizioni": [10, 8, 6]},
    ]
    info = analizza_log(p1)["esercizi"][ex["esercizio"]["id"]]
    assert info["stato"] == "progresso"
    # e1RM dalla serie migliore con RIR assunto 1: 52,5 x (1 + 7/30)
    assert info["e1rm_finale"] == round(52.5 * (1 + 7 / 30), 1)


def test_diario_piramide_stallo():
    p1 = genera_piano(BASE, 4, seed=5)
    ex = p1["blocchi"][0]["sedute"][0]["esercizi"][0]
    serie = [{"kg": 40, "ripetizioni": 10}, {"kg": 45, "ripetizioni": 8}, {"kg": 50, "ripetizioni": 6}]
    ex["log"] = [{"settimana": 1, "serie": serie}, {"settimana": 3, "serie": serie}]
    assert analizza_log(p1)["esercizi"][ex["esercizio"]["id"]]["stato"] == "stallo"


def test_simulazione_senza_rir():
    p = simula_log(genera_piano(BASE, 4, seed=5), seed=1)
    for b in p["blocchi"]:
        for s in b["sedute"]:
            for ex in s["esercizi"]:
                for v in ex["log"]:
                    assert all("rir" not in x for x in v["serie"])
