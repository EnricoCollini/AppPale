"""Riscaldamento, mobilità e defaticamento: parte informativa delle sedute."""

from generator import genera_piano
from generator.edits import sostituisci
from generator.preparazione import EVITA, catalogo

BASE = {"sesso": "M", "eta": 30, "giorni": 4, "esperienza": "intermedio"}


def _sedute(p):
    return [s for b in p["blocchi"] for s in b["sedute"]]


def test_ogni_seduta_ha_la_preparazione():
    p = genera_piano(BASE, 8, seed=2)
    cat = catalogo()
    for s in _sedute(p):
        pr = s["preparazione"]
        assert pr["riscaldamento_generale"]["opzioni"]
        assert 3 <= len(pr["riscaldamento_specifico"]) <= 4
        assert all(x["id"] in cat for x in pr["riscaldamento_specifico"])
        # niente stretching statico prima dei pesi
        assert all(cat[x["id"]]["categoria"] != "stretching_statico" for x in pr["riscaldamento_specifico"])
        assert pr["mobilita_finale"]["esercizi"] and pr["defaticamento"]["minuti"]
        a = pr["serie_avvicinamento"]
        assert a and any(ex["slot_id"] == a["slot_id"] for ex in s["esercizi"])
        assert all(x["percentuale"] < 100 for x in a["schema"])


def test_preparazione_segue_gli_esercizi_del_giorno():
    p = genera_piano({**BASE, "metodologia": "upper_lower"}, 4, seed=4)
    cat = catalogo()
    for s in p["blocchi"][0]["sedute"]:
        zone = {cat[x["id"]]["zona"] for x in s["preparazione"]["riscaldamento_specifico"]}
        if s["template"].startswith("LOWER"):
            assert zone & {"anca", "caviglia"}
        if s["template"].startswith("UPPER"):
            assert zone & {"spalla", "colonna_toracica"}


def test_preparazione_rispetta_gli_infortuni():
    for inf, vietati in EVITA.items():
        p = genera_piano({**BASE, "infortuni": [inf]}, 4, seed=1)
        for s in _sedute(p):
            pr = s["preparazione"]
            ids = {x["id"] for x in pr["riscaldamento_specifico"] + pr["mobilita_finale"]["esercizi"]}
            assert not ids & vietati, (inf, ids & vietati)


def test_preparazione_non_entra_nel_volume():
    p = genera_piano(BASE, 4, seed=3)
    q = {**p, "blocchi": [{**b, "sedute": [{k: v for k, v in s.items() if k != "preparazione"} for s in b["sedute"]]} for b in p["blocchi"]]}
    from generator.analysis import analizza

    assert analizza(q)["settimane"] == p["analisi"]["settimane"]


def test_preparazione_aggiornata_dopo_una_modifica():
    p = genera_piano(BASE, 4, seed=5)
    s0 = p["blocchi"][0]["sedute"][0]
    primo = s0["preparazione"]["serie_avvicinamento"]["slot_id"]
    ex = next(x for x in s0["esercizi"] if x["slot_id"] == primo)
    q = sostituisci(p, primo, None, "non_mi_piace")
    nuovo = next(x for x in q["blocchi"][0]["sedute"][0]["esercizi"] if x["slot_id"] == primo)
    assert nuovo["esercizio"]["id"] != ex["esercizio"]["id"]
    assert q["blocchi"][0]["sedute"][0]["preparazione"]["serie_avvicinamento"]["esercizio"] == nuovo["esercizio"]["nome"]


def test_descrizioni_e_animazioni_dei_movimenti():
    """Ogni movimento ha come si esegue (breve) e l'omino animato; il piano li porta."""
    import json
    from pathlib import Path

    indice = json.loads((Path(__file__).resolve().parents[2] / "shared" / "animazioni" / "indice.json").read_text(encoding="utf-8"))
    for m in catalogo().values():
        assert m["descrizione"] and len(m["descrizione"]) <= 300, m["id"]
        assert m["id"] in indice["esercizi"], m["id"]
    p = genera_piano(BASE, 4, seed=3)
    for s in _sedute(p):
        pr = s["preparazione"]
        gen = pr["riscaldamento_generale"]
        assert len(gen["opzioni_id"]) == len(gen["opzioni"])
        for nome, mid in zip(gen["opzioni"], gen["opzioni_id"]):
            assert mid is None or catalogo()[mid]["nome"] == nome
        for v in pr["riscaldamento_specifico"] + pr["mobilita_finale"]["esercizi"]:
            assert v["descrizione"] == catalogo()[v["id"]]["descrizione"]
