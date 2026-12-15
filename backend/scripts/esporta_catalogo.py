"""Esporta il catalogo esercizi per l'app Android (mobile/assets/catalogo.json).

L'app lo usa offline per cercare un esercizio nello swap e per aggiungerne uno
a una seduta. Va rigenerato quando cambia il database:

    python backend/scripts/esporta_catalogo.py

Il test backend/tests/test_diario.py::test_catalogo_app_allineato fallisce se
il file dell'app non corrisponde al database.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from generator.db import get_db, scheda_piano  # noqa: E402
from generator.edits import _ruolo_per  # noqa: E402
from generator.loads import nota_carico, passo_attrezzo, testo_progressione  # noqa: E402

DESTINAZIONE = ROOT / "mobile" / "assets" / "catalogo.json"


def catalogo() -> dict:
    esercizi = []
    for e in sorted(get_db().esercizi, key=lambda x: (-x["popolarita"], x["nome"])):
        esercizi.append(
            {
                **scheda_piano(e),
                "tipo": e.get("tipo"),
                "livello": e.get("livello"),
                "popolarita": e.get("popolarita"),
                "range_ripetizioni_consigliato": e.get("range_ripetizioni_consigliato"),
                "recupero_consigliato": e.get("recupero_consigliato"),
                "passo_kg": passo_attrezzo(e),
                # come lo prescrive la webapp quando lo aggiungi a una seduta
                "ruolo": _ruolo_per(e),
                "nota_carico": nota_carico(e),
                "progressione": testo_progressione("doppia", _ruolo_per(e), e, 2),
                "alternative": e.get("alternative", []),
            }
        )
    return {"descrizione": "Generato da backend/scripts/esporta_catalogo.py: non modificare a mano.", "esercizi": esercizi}


def testo() -> str:
    return json.dumps(catalogo(), ensure_ascii=False, indent=1) + "\n"


if __name__ == "__main__":
    DESTINAZIONE.parent.mkdir(parents=True, exist_ok=True)
    DESTINAZIONE.write_text(testo(), encoding="utf-8")
    print(f"{DESTINAZIONE}: {len(catalogo()['esercizi'])} esercizi")
