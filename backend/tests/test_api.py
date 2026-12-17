"""Test delle API Flask, comprese le due modalità di generazione end-to-end."""

import pytest

from app import app

PROFILO = {"sesso": "M", "eta": 30, "altezza_cm": 180, "peso_kg": 80, "giorni": 3, "esperienza": "novizio", "sport": ["nuoto"]}


@pytest.fixture
def client():
    app.config["TESTING"] = True
    return app.test_client()


def test_health_e_opzioni(client):
    assert client.get("/api/health").json["stato"] == "ok"
    o = client.get("/api/opzioni").json
    assert {"sport", "zone", "metodologie", "obiettivi"} <= set(o)


def test_ricerca_esercizi(client):
    r = client.get("/api/esercizi?q=curl&schema=isolamento").json
    assert r["totale"] > 0
    assert all(e["schema"] == "isolamento" for e in r["esercizi"])


def test_flusso_completo(client):
    # modalità 1: nuovo piano
    r = client.post("/api/piani/genera", json={"profilo": PROFILO, "settimane": 4, "seed": 7})
    assert r.status_code == 200
    piano = r.json
    assert piano["generazione"]["modalita"] == "nuova"
    # modifica: esercizio non gradito
    slot = piano["blocchi"][0]["sedute"][0]["esercizi"][2]["slot_id"]
    r = client.post("/api/piani/sostituisci", json={"piano": piano, "slot_id": slot, "motivo": "non_mi_piace"})
    assert r.status_code == 200
    piano = r.json
    # diario simulato, poi modalità 2: continuazione
    piano = client.post("/api/piani/simula-log", json={"piano": piano, "seed": 3}).json
    r = client.post("/api/piani/continua", json={"piano": piano, "settimane": 8, "seed": 9})
    assert r.status_code == 200
    nuovo = r.json
    assert nuovo["generazione"]["modalita"] == "continuazione"
    assert nuovo["generazione"]["piano_precedente_id"] == piano["id"]
    assert len(nuovo["blocchi"]) == 2
    # analisi ricalcolabile
    an = client.post("/api/piani/analizza", json={"piano": nuovo}).json
    assert len(an["settimane"]) == 8


def test_errori_validazione(client):
    r = client.post("/api/piani/genera", json={"profilo": {**PROFILO, "giorni": 10}})
    assert r.status_code == 400
    assert r.json["dettagli"]
    assert client.post("/api/piani/genera", json={"profilo": PROFILO, "settimane": 6}).status_code == 400
    assert client.post("/api/piani/continua", json={}).status_code == 400
    assert client.post("/api/piani/genera", data="non json").status_code == 400


def test_frontend_servito(client):
    r = client.get("/")
    assert r.status_code == 200
    assert b"AppPale" in r.data


def test_modifica_serie_api(client):
    piano = client.post("/api/piani/genera", json={"profilo": PROFILO, "settimane": 4, "seed": 7}).json
    slot = piano["blocchi"][0]["sedute"][0]["esercizi"][0]["slot_id"]
    r = client.post("/api/piani/modifica", json={"piano": piano, "slot_id": slot, "schema_ripetizioni": [10, 8, 6]})
    assert r.status_code == 200
    ex = r.json["blocchi"][0]["sedute"][0]["esercizi"][0]
    assert ex["settimane"][0]["serie"] == 3 and ex["schema_ripetizioni"] == [10, 8, 6]
    assert client.post("/api/piani/modifica", json={"piano": piano, "slot_id": slot, "serie": 99}).status_code == 400
