"""Formato condiviso del diario (webapp <-> app Android): memoria delle ultime
serie, e1RM, esiti delle sedute. Il file ``shared/diario_esempio.json`` è letto
anche dai test dell'app (mobile/test), così i due lati restano coerenti."""

import json
from pathlib import Path

from generator import genera_piano
from generator.continuation import analizza_log, continua_piano
from generator.diario import e1rm_serie, esito_seduta, memoria_esercizi, ripetizioni_indicative, stato_sedute
from generator.edits import modifica_prescrizione, sostituisci

BASE = {"sesso": "M", "eta": 30, "altezza_cm": 178, "peso_kg": 75, "giorni": 3, "esperienza": "novizio"}
ESEMPIO = Path(__file__).resolve().parents[2] / "shared" / "diario_esempio.json"


def _primo(piano, blocco=0, seduta=0, ordine=0):
    return piano["blocchi"][blocco]["sedute"][seduta]["esercizi"][ordine]


def test_esercizio_ha_gruppi_muscolari():
    p = genera_piano(BASE, 4, seed=1)
    for s in p["blocchi"][0]["sedute"]:
        for ex in s["esercizi"]:
            assert ex["esercizio"]["gruppi"], ex["esercizio"]["id"]
            assert all(0 < c <= 1 for c in ex["esercizio"]["gruppi"].values())
    assert p["versione_schema"] == "1.3"


def test_e1rm_con_rir_assunto():
    # Epley con 1 ripetizione di margine: 100 x 5 -> 100 * (1 + 6/30) = 120
    assert e1rm_serie({"kg": 100, "ripetizioni": 5}) == 120
    assert e1rm_serie({"kg": 0, "ripetizioni": 10}) is None  # corpo libero
    assert e1rm_serie({"kg": 20, "ripetizioni": 15}) is None  # oltre 15+1: stima inaffidabile


def test_memoria_ultime_tre_serie_anche_con_serie_in_meno():
    p = genera_piano(BASE, 4, seed=2)
    ex = _primo(p)
    ex["log"] = [
        {"settimana": 1, "data": "2026-12-01", "serie": [{"kg": 60, "ripetizioni": 8}, {"kg": 60, "ripetizioni": 8}, {"kg": 60, "ripetizioni": 7}]},
        {"settimana": 2, "data": "2026-12-08", "serie": [{"kg": 62.5, "ripetizioni": 8}, {"kg": 62.5, "ripetizioni": 6}]},  # 2 serie su 3
    ]
    m = memoria_esercizi(p)[ex["esercizio"]["id"]]
    assert [(s["kg"], s["ripetizioni"]) for s in m["ultime_serie"]] == [(60, 7), (62.5, 8), (62.5, 6)]
    assert m["e1rm_kg"] == 81.3  # 62.5 x 8 (+1 RIR) = 81.25
    assert m["data"] == "2026-12-08"


def test_esiti_sedute_e_aderenza():
    p = genera_piano(BASE, 4, seed=3)
    s1, s2 = p["blocchi"][0]["sedute"][:2]
    s1["esiti"] = [{"settimana": 1, "stato": "completata", "data": "2026-12-01"}]
    s2["esiti"] = [{"settimana": 1, "stato": "saltata"}]
    s2["esercizi"][0]["log"] = [{"settimana": 1, "serie": [{"kg": 40, "ripetizioni": 10}]}]
    assert esito_seduta(s1, 1) == "completata"
    assert esito_seduta(s2, 1) == "saltata"  # l'esito esplicito vince sul log
    assert esito_seduta(s1, 2) is None
    st = stato_sedute(p)
    assert (st["completate"], st["saltate"], st["concluso"]) == (1, 1, False)
    assert analizza_log(p)["sedute_eseguite"] == 1


def test_piano_concluso_quando_tutte_le_sedute_hanno_un_esito():
    p = genera_piano(BASE, 4, seed=4)
    for b in p["blocchi"]:
        for s in b["sedute"]:
            s["esiti"] = [{"settimana": w["settimana"], "stato": "saltata"} for w in b["settimane"]]
    assert stato_sedute(p)["concluso"]


def test_continuazione_porta_la_memoria_nel_ciclo_nuovo():
    p1 = genera_piano(BASE, 4, seed=5)
    ex = _primo(p1)
    eid = ex["esercizio"]["id"]
    ex["log"] = [{"settimana": 3, "data": "2026-12-10", "serie": [{"kg": 70, "ripetizioni": 5}, {"kg": 70, "ripetizioni": 5}]}]
    p2 = json.loads(json.dumps(continua_piano(p1, 4, seed=1)))
    h = p2["storico"]["esercizi"][eid]
    assert [s["kg"] for s in h["ultime_serie"]] == [70, 70]
    assert h["e1rm_kg"] == 84.0
    # nel ciclo nuovo, senza diario, la memoria viene dallo storico
    assert memoria_esercizi(p2)[eid]["ultime_serie"] == h["ultime_serie"]
    # e il diario nuovo si accoda alla memoria
    for b in p2["blocchi"]:
        for s in b["sedute"]:
            for x in s["esercizi"]:
                if x["esercizio"]["id"] == eid:
                    x["log"] = [{"settimana": 1, "serie": [{"kg": 72.5, "ripetizioni": 5}, {"kg": 72.5, "ripetizioni": 4}]}]
                    break
            else:
                continue
            break
        break
    assert [s["kg"] for s in memoria_esercizi(p2)[eid]["ultime_serie"]] == [70, 72.5, 72.5]


def test_esempio_condiviso_con_app():
    """Stesso file e stessi numeri attesi nel test Dart dell'app."""
    d = json.loads(ESEMPIO.read_text(encoding="utf-8"))
    m = memoria_esercizi(d["piano"])
    for eid, atteso in d["atteso"]["memoria"].items():
        assert m[eid]["ultime_serie"] == atteso["ultime_serie"], eid
        assert m[eid]["e1rm_kg"] == atteso["e1rm_kg"], eid
    st = stato_sedute(d["piano"])
    assert {k: st[k] for k in d["atteso"]["sedute"]} == d["atteso"]["sedute"]
    for b in d["piano"]["blocchi"]:
        for s in b["sedute"]:
            for ex in s["esercizi"]:
                assert ripetizioni_indicative(ex, 1) == d["atteso"]["ripetizioni_indicative"][ex["esercizio"]["id"]]


def test_alternative_complete_per_lo_swap_offline():
    p = genera_piano(BASE, 4, seed=6)
    con_kg = 0
    for s in p["blocchi"][0]["sedute"]:
        for ex in s["esercizi"]:
            assert 1 <= len(ex["alternative"]) <= 4
            for a in ex["alternative"]:
                assert a["gruppi"] and "cue_tecnici" in a and a["passo_kg"] > 0
                con_kg += bool(a["e1rm_kg"])
    assert con_kg > 0


def test_ripetizioni_indicative():
    ex = {"ripetizioni": {"min": 6, "max": 8, "unita": "ripetizioni"}, "settimane": [{"settimana": 1}, {"settimana": 2, "schema_ripetizioni": [12, 10, 8]}]}
    assert ripetizioni_indicative(ex, 1) == 7
    assert [ripetizioni_indicative(ex, 2, i) for i in range(3)] == [12, 10, 8]
    ex["ripetizioni"] = {"min": 10, "max": 15, "unita": "ripetizioni"}
    assert ripetizioni_indicative(ex, 1) == 13


def test_swap_dal_telefono_conta_per_l_esercizio_fatto():
    p = genera_piano(BASE, 4, seed=7)
    ex = _primo(p)
    alt = ex["alternative"][0]["id"]
    ex["log"] = [
        {"settimana": 1, "serie": [{"kg": 60, "ripetizioni": 8}]},
        {"settimana": 2, "esercizio_id": alt, "serie": [{"kg": 24, "ripetizioni": 10}]},  # macchina occupata
        {"settimana": 3, "esercizio_id": alt, "serie": [{"kg": 26, "ripetizioni": 10}]},
    ]
    m = memoria_esercizi(p)
    assert [s["kg"] for s in m[ex["esercizio"]["id"]]["ultime_serie"]] == [60]
    assert [s["kg"] for s in m[alt]["ultime_serie"]] == [24, 26]
    es = analizza_log(p)["esercizi"]
    assert es[alt]["sedute_registrate"] == 2 and es[alt]["stato"] == "progresso"
    assert es[ex["esercizio"]["id"]]["sedute_registrate"] == 1


def test_esercizio_non_gradito_sostituito_dal_telefono_esce_dalla_continuazione():
    p = genera_piano(BASE, 4, seed=8)
    ex = _primo(p)
    vecchio, nuovo = ex["esercizio"]["id"], ex["alternative"][0]
    # quello che fa l'app: swap per tutto il piano + esclusi nel profilo
    for b in p["blocchi"]:
        for s in b["sedute"]:
            for x in s["esercizi"]:
                if x["esercizio"]["id"] == vecchio:
                    x["sostituzione"] = {"da": vecchio, "motivo": "non_mi_piace"}
                    x["esercizio"] = {k: v for k, v in nuovo.items() if k not in ("e1rm_kg", "passo_kg")}
    p["profilo"]["esercizi_esclusi"] = [vecchio]
    p2 = continua_piano(json.loads(json.dumps(p)), 4, seed=2)
    assert vecchio in p2["profilo"]["esercizi_esclusi"]
    assert all(x["esercizio"]["id"] != vecchio for b in p2["blocchi"] for s in b["sedute"] for x in s["esercizi"])


def test_modifiche_dalla_webapp_non_perdono_il_diario():
    p = genera_piano(BASE, 4, seed=9)
    ex = _primo(p)
    vecchio = ex["esercizio"]["id"]
    ex["log"] = [{"settimana": 1, "data": "2026-12-01", "serie": [{"kg": 50, "ripetizioni": 8}]}]
    p = modifica_prescrizione(p, ex["slot_id"], serie=5)
    assert _primo(p)["log"] == ex["log"]
    p = sostituisci(p, ex["slot_id"], ex["alternative"][0]["id"], "scelta", seed=1)
    voce = _primo(p)["log"][0]
    assert voce["esercizio_id"] == vecchio and voce["serie"] == [{"kg": 50, "ripetizioni": 8}]
    assert memoria_esercizi(p)[vecchio]["ultime_serie"][0]["kg"] == 50


def _script_esporta():
    import importlib.util

    script = Path(__file__).resolve().parents[1] / "scripts" / "esporta_catalogo.py"
    spec = importlib.util.spec_from_file_location("esporta_catalogo", script)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_catalogo_app_allineato():
    """mobile/assets/catalogo.json deve corrispondere al database (rigenera con
    python backend/scripts/esporta_catalogo.py)."""
    mod = _script_esporta()
    assert mod.DESTINAZIONE.read_text(encoding="utf-8") == mod.testo()


def test_animazioni_app_allineate():
    """mobile/assets/animazioni deve essere la copia di shared/animazioni (stesso comando)."""
    mod = _script_esporta()
    attesi = mod.file_animazioni()
    presenti = sorted(p.relative_to(mod.ANIMAZIONI_APP) for p in mod.ANIMAZIONI_APP.rglob("*") if p.is_file())
    assert presenti == sorted(attesi)
    for rel in attesi:
        assert (mod.ANIMAZIONI_APP / rel).read_bytes() == (mod.ANIMAZIONI / rel).read_bytes(), rel


def test_stime_e1rm_nel_piano():
    p = genera_piano(BASE, 4, seed=10)
    stime = p["parametri"]["stime_e1rm"]
    assert len(stime) > 20 and all(v > 0 for v in stime.values())
    # le alternative usano le stesse stime
    for s in p["blocchi"][0]["sedute"]:
        for ex in s["esercizi"]:
            for a in ex["alternative"]:
                if a["e1rm_kg"]:
                    assert a["e1rm_kg"] == stime[a["id"]]
