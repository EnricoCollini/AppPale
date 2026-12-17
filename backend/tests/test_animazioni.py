"""Indice delle animazioni pixel art: è il contratto con la webapp e l'app."""

import json
import struct
from pathlib import Path

from generator.db import get_db, indice_animazioni

DIR = Path(__file__).resolve().parents[2] / "shared" / "animazioni"


def _dimensioni_png(path: Path) -> tuple[int, int]:
    with path.open("rb") as f:
        testa = f.read(24)
    assert testa[:8] == b"\x89PNG\r\n\x1a\n"
    return struct.unpack(">II", testa[16:24])


def test_ogni_esercizio_ha_la_sua_animazione():
    indice = indice_animazioni()
    for e in get_db().esercizi:
        assert e["animazione"], f"{e['id']} senza animazione"
        assert e["animazione"] in indice["animazioni"]


def test_sprite_sheet_coerenti_con_indice():
    indice = json.loads((DIR / "indice.json").read_text(encoding="utf-8"))
    w, h = indice["frame"]
    usate = set(indice["esercizi"].values())
    assert usate == set(indice["animazioni"]), "animazioni definite ma non usate (o viceversa)"
    for aid, a in indice["animazioni"].items():
        assert a["file"] == f"sprite/{aid}.png"
        assert a["fps"] > 0 and a["n_frame"] > 1
        assert _dimensioni_png(DIR / a["file"]) == (w * a["n_frame"], h), aid


def test_api_espone_animazioni():
    from app import app

    client = app.test_client()
    r = client.get("/api/esercizi?q=panca")
    assert all(e["animazione"] for e in r.json["esercizi"])
    idx = client.get("/animazioni/indice.json")
    assert idx.status_code == 200 and idx.json["esercizi"]["barbell_bench_press"] == "panca_piana_bilanciere"
    png = client.get("/animazioni/sprite/panca_piana_bilanciere.png")
    assert png.status_code == 200 and png.data[:4] == b"\x89PNG"
    assert client.get("/animazioni.html").status_code == 200
