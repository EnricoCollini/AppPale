"""Test del riepilogo di ciclo e della ripianificazione a metà piano."""

import json

import pytest

from app import app
from generator import genera_piano
from generator.continuation import continua_piano, settimana_raggiunta
from generator.riepilogo import riepilogo_ciclo
from generator.simulate import simula_log

BASE = {"sesso": "M", "eta": 30, "altezza_cm": 178, "peso_kg": 75, "giorni": 4, "esperienza": "novizio"}


def parziale(piano, fino_a=3, sedute_fatte=2):
    """Diario fino alla settimana `fino_a`, con solo le prime `sedute_fatte` sedute a settimana."""
    p = json.loads(json.dumps(simula_log(piano, seed=1, prob_saltata=0.0, non_graditi=0)))
    for b in p["blocchi"]:
        for i, s in enumerate(b["sedute"]):
            tieni = lambda w: w <= fino_a and i < sedute_fatte
            s["esiti"] = [e for e in s.get("esiti") or [] if tieni(e["settimana"])]
            for ex in s["esercizi"]:
                ex["log"] = [v for v in ex.get("log") or [] if tieni(v["settimana"])]
    return p


@pytest.fixture(scope="module")
def piano_parziale():
    return parziale(genera_piano(BASE, 8, seed=5))


def test_riepilogo_piano_parziale(piano_parziale):
    r = riepilogo_ciclo(piano_parziale)
    assert r["settimane_piano"] == 8
    assert r["settimana_raggiunta"] == 3
    assert not r["completo"]
    assert r["fino_a_settimana"] == 3
    assert r["giorni_programmati"] == 4
    assert r["media_sedute_settimana"] == pytest.approx(2.0)
    assert r["giorni_suggeriti"] == 2
    assert r["aderenza"] == pytest.approx(0.5)
    assert [w["percorsa"] for w in r["per_settimana"]][:4] == [True, True, True, False]
    assert r["esercizi"] and r["suggerimenti"]
    assert r["profilo"]["giorni"] == 4


def test_riepilogo_senza_diario():
    r = riepilogo_ciclo(genera_piano(BASE, 4, seed=2))
    assert r["settimana_raggiunta"] == 0
    assert r["fino_a_settimana"] is None
    assert r["sedute_completate"] == 0


def test_ripianifica_a_meta_con_meno_giorni(piano_parziale):
    assert settimana_raggiunta(piano_parziale) == 3
    p2 = continua_piano(piano_parziale, 4, seed=1, modifiche_profilo={"giorni": 2, "metodologia": "full_body"}, fino_a_settimana=3)
    assert p2["parametri"]["giorni_pesi"] == 2
    assert all(len(b["sedute"]) == 2 for b in p2["blocchi"])
    assert p2["continuita"]["interrotto_alla_settimana"] == 3
    assert p2["continuita"]["settimane_piano_precedente"] == 8
    assert "Ripianificato alla settimana 3 di 8" in p2["avvisi"][0]


def test_fino_a_settimana_fuori_range(piano_parziale):
    with pytest.raises(ValueError):
        continua_piano(piano_parziale, 4, seed=1, fino_a_settimana=9)


def test_api_riepilogo_e_continua(piano_parziale):
    app.config["TESTING"] = True
    c = app.test_client()
    r = c.post("/api/piani/riepilogo", json={"piano": piano_parziale})
    assert r.status_code == 200 and r.json["giorni_suggeriti"] == 2
    r = c.post("/api/piani/continua", json={"piano": piano_parziale, "settimane": 4, "seed": 2, "modifiche_profilo": {"giorni": 3}, "fino_a_settimana": 3})
    assert r.status_code == 200, r.json
    r = c.post("/api/piani/continua", json={"piano": piano_parziale, "settimane": 4, "fino_a_settimana": 20})
    assert r.status_code == 400


def test_da_2_a_4_giorni_usa_il_diario():
    """Più giorni: split nuovo, ma i carichi partono dal diario e gli esercizi nuovi
    sono stimati sulla forza misurata, non solo sul profilo."""
    b2 = {**BASE, "giorni": 2}
    p1 = genera_piano(b2, 4, seed=3)
    fatto = json.loads(json.dumps(simula_log(p1, seed=1, non_graditi=1)))
    p2 = continua_piano(fatto, 4, seed=4, modifiche_profilo={"giorni": 4})
    assert len(p2["blocchi"][0]["sedute"]) == 4
    fonti = [ex["fonte_carico"] for s in p2["blocchi"][0]["sedute"] for ex in s["esercizi"] if ex["fonte_carico"]]
    assert "storico" in fonti and "stima_calibrata" in fonti
    assert "stima" not in fonti
    # gli esercizi ad alte ripetizioni (polpacci, alzate) riportano il carico dal diario
    calf = next(ex for s in p2["blocchi"][0]["sedute"] for ex in s["esercizi"] if ex["esercizio"]["id"] == "leg_press_calf_raise")
    assert calf["fonte_carico"] == "storico"


def test_piu_giorni_piu_volume_entro_mrv():
    """Più disponibilità = più volume settimanale, sedute che riempiono il tempo, mai oltre l'MRV."""
    p2 = genera_piano({**BASE, "giorni": 2}, 4, seed=3)
    p4 = genera_piano({**BASE, "giorni": 4}, 4, seed=3)
    s2 = p2["analisi"]["settimane"][0]["serie_totali"]
    s4 = p4["analisi"]["settimane"][0]["serie_totali"]
    assert s4 >= s2 * 1.5
    durate = [s["durata_stimata_min"] for s in p4["blocchi"][0]["sedute"]]
    assert sum(durate) / len(durate) >= 0.8 * 60
    for w in p4["analisi"]["settimane"]:
        for g in w["gruppi"]:
            assert not g.get("mrv") or g["serie"] <= g["mrv"]
