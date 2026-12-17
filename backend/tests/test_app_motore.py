"""L'app completa (app/) porta il motore del builder in Dart: i dati che usa
devono essere allineati al backend. Se fallisce, rilancia:

    python app/tool/esporta_motore.py
    python app/tool/genera_golden.py
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "app" / "tool"))

import esporta_motore  # noqa: E402


def test_dati_motore_app_allineati():
    nel_app = json.loads(esporta_motore.DESTINAZIONE.read_text(encoding="utf-8"))
    attesi = json.loads(json.dumps(esporta_motore.dati(), ensure_ascii=False))
    assert nel_app == attesi, "app/assets/motore/motore.json non è allineato: rilancia app/tool/esporta_motore.py"
