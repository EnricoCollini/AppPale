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


def test_modifica_numero_di_serie(piano):
    from generator.edits import modifica_prescrizione

    ex = piano["blocchi"][0]["sedute"][0]["esercizi"][0]
    nuovo = modifica_prescrizione(piano, ex["slot_id"], serie=5)
    for x in tutti(nuovo):
        if x["chiave_slot"] == ex["chiave_slot"] and x["esercizio"]["id"] == ex["esercizio"]["id"]:
            assert x["modificato_da_utente"]
            for w in x["settimane"]:
                assert w["serie"] == (5 if w["tipo"] == "carico" else 3)
    totale = lambda p: p["analisi"]["settimane"][0]["serie_totali"]
    assert totale(nuovo) == totale(piano) - ex["settimane"][0]["serie"] + 5


def test_modifica_ripetizioni_e_piramide(piano):
    from generator.edits import modifica_prescrizione, sostituisci

    ex = next(x for x in tutti(piano) if x["settimane"][0]["carico_kg"])
    r = modifica_prescrizione(piano, ex["slot_id"], ripetizioni_min=12, ripetizioni_max=15, tutti_i_blocchi=False)
    m = next(x for x in tutti(r) if x["slot_id"] == ex["slot_id"])
    assert m["ripetizioni"]["min"] == 12 and m["ripetizioni"]["max"] == 15
    assert m["settimane"][0]["carico_kg"] <= ex["settimane"][0]["carico_kg"]  # più ripetizioni, meno kg

    p = modifica_prescrizione(piano, ex["slot_id"], schema_ripetizioni=[12, 10, 8, 6])
    m = next(x for x in tutti(p) if x["slot_id"] == ex["slot_id"])
    assert m["schema_ripetizioni"] == [12, 10, 8, 6]
    assert m["settimane"][0]["serie"] == 4
    assert (m["ripetizioni"]["min"], m["ripetizioni"]["max"]) == (6, 12)
    # la scelta dell'utente resta anche se poi cambia esercizio nello slot
    s = sostituisci(p, ex["slot_id"], seed=2)
    m2 = next(x for x in tutti(s) if x["slot_id"] == ex["slot_id"])
    assert m2["settimane"][0]["serie"] == 4 and m2["ripetizioni"]["min"] == 6


def test_modifica_valori_non_validi(piano):
    from generator.edits import modifica_prescrizione

    sid = piano["blocchi"][0]["sedute"][0]["esercizi"][0]["slot_id"]
    with pytest.raises(EditError):
        modifica_prescrizione(piano, sid, serie=0)
    with pytest.raises(EditError):
        modifica_prescrizione(piano, sid, ripetizioni_min=12, ripetizioni_max=8)
    with pytest.raises(EditError):
        modifica_prescrizione(piano, sid)
