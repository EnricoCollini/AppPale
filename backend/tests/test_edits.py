"""Test delle modifiche al piano: esercizi non graditi, scelta, aggiunta, rimozione."""

import pytest

from generator import genera_piano
from generator.edits import EditError, aggiungi, rimuovi, sostituisci

BASE = {"sesso": "F", "eta": 35, "altezza_cm": 165, "peso_kg": 60, "giorni": 4, "esperienza": "novizio"}


def tutti(piano):
    return [ex for b in piano["blocchi"] for s in b["sedute"] for ex in s["esercizi"]]


@pytest.fixture
def piano():
    return genera_piano(BASE, 8, seed=21)


def test_non_mi_piace_toglie_ovunque(piano):
    ex = piano["blocchi"][0]["sedute"][0]["esercizi"][1]
    vecchio = ex["esercizio"]["id"]
    nuovo = sostituisci(piano, ex["slot_id"], motivo="non_mi_piace", seed=1)
    assert vecchio in nuovo["profilo"]["esercizi_esclusi"]
    assert vecchio not in {x["esercizio"]["id"] for x in tutti(nuovo)}
    # stesso numero di esercizi, stesso schema nello slot
    assert len(tutti(nuovo)) == len(tutti(piano))
    sost = next(x for x in tutti(nuovo) if x["slot_id"] == ex["slot_id"])
    assert sost["schema"] == ex["schema"]
    assert [w["serie"] for w in sost["settimane"]] == [w["serie"] for w in ex["settimane"]]


def test_scelta_utente(piano):
    ex = next(x for x in tutti(piano) if x["alternative"])
    alt = ex["alternative"][0]["id"]
    nuovo = sostituisci(piano, ex["slot_id"], esercizio_id=alt, motivo="scelta")
    assert next(x for x in tutti(nuovo) if x["slot_id"] == ex["slot_id"])["esercizio"]["id"] == alt


def test_rigenera_cambia_esercizio(piano):
    ex = piano["blocchi"][0]["sedute"][1]["esercizi"][0]
    nuovo = sostituisci(piano, ex["slot_id"], seed=3)
    assert next(x for x in tutti(nuovo) if x["slot_id"] == ex["slot_id"])["esercizio"]["id"] != ex["esercizio"]["id"]
    assert ex["esercizio"]["id"] not in nuovo["profilo"]["esercizi_esclusi"]


def test_aggiungi_e_rimuovi(piano):
    sid = piano["blocchi"][0]["sedute"][0]["seduta_id"]
    prima = len(tutti(piano))
    con = aggiungi(piano, sid, "hammer_curl", serie=3)
    nuovi = [x for x in tutti(con) if x.get("aggiunto_da_utente")]
    assert len(nuovi) == len(piano["blocchi"])  # aggiunto in ogni blocco
    assert len(tutti(con)) == prima + len(nuovi)
    senza = rimuovi(con, nuovi[0]["slot_id"])
    assert len(tutti(senza)) == prima


def test_analisi_ricalcolata(piano):
    sid = piano["blocchi"][0]["sedute"][0]["seduta_id"]
    def bic(p):
        return next(r["serie"] for r in p["analisi"]["settimane"][0]["gruppi"] if r["gruppo"] == "bicipiti")
    con = aggiungi(piano, sid, "barbell_curl", serie=3)
    assert bic(con) == bic(piano) + 3


def test_errori(piano):
    with pytest.raises(EditError):
        sostituisci(piano, "b9-s9-e9")
    with pytest.raises(EditError):
        aggiungi(piano, piano["blocchi"][0]["sedute"][0]["seduta_id"], "esercizio_inesistente")
