"""Esporta per l'app Android il catalogo esercizi (mobile/assets/catalogo.json)
e le animazioni pixel art (copia di shared/animazioni in mobile/assets/animazioni).

L'app li usa offline: il catalogo per cercare un esercizio nello swap e per
aggiungerne uno a una seduta, le animazioni sulla scheda di ogni esercizio
(Flutter vuole gli asset dentro la cartella del progetto, da qui la copia).
Va rilanciato quando cambia il database o le animazioni:

    python backend/scripts/esporta_catalogo.py

I test test_catalogo_app_allineato e test_animazioni_app_allineate
(backend/tests/test_diario.py) falliscono se l'app non è allineata.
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
ANIMAZIONI = ROOT / "shared" / "animazioni"
ANIMAZIONI_APP = ROOT / "mobile" / "assets" / "animazioni"


def file_animazioni() -> list[Path]:
    """indice.json e sprite sheet, relativi a shared/animazioni."""
    return [Path("indice.json")] + sorted(p.relative_to(ANIMAZIONI) for p in (ANIMAZIONI / "sprite").glob("*.png"))


def copia_animazioni() -> int:
    import shutil

    if ANIMAZIONI_APP.exists():
        shutil.rmtree(ANIMAZIONI_APP)
    for rel in file_animazioni():
        (ANIMAZIONI_APP / rel).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ANIMAZIONI / rel, ANIMAZIONI_APP / rel)
    return len(file_animazioni()) - 1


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
    print(f"{ANIMAZIONI_APP}: {copia_animazioni()} animazioni")
