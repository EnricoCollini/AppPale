"""API Flask del generatore di schede.

Il servizio è stateless: il piano è un JSON che il client conserva e rimanda
(per modificarlo o per generare il ciclo successivo). In futuro lo stesso
JSON potrà essere salvato in un database lato server senza cambiare il motore.

Avvio:
    pip install -r requirements.txt
    python backend/app.py            # http://localhost:5000
"""

from __future__ import annotations

import os
from pathlib import Path

from flask import Flask, jsonify, request, send_from_directory

from generator import genera_piano
from generator import analysis, config
from generator.continuation import continua_piano
from generator.riepilogo import riepilogo_ciclo
from generator.db import get_db, scheda_breve
from generator.edits import EditError, aggiungi, modifica_prescrizione, rimuovi, sostituisci
from generator.profile import DEFAULT, ProfileError
from generator.simulate import simula_log

FRONTEND = Path(__file__).resolve().parents[1] / "frontend"
ANIMAZIONI = Path(__file__).resolve().parents[1] / "shared" / "animazioni"

app = Flask(__name__, static_folder=None)
app.json.ensure_ascii = False
app.json.sort_keys = False


class ApiError(Exception):
    def __init__(self, messaggio: str, status: int = 400, dettagli=None):
        super().__init__(messaggio)
        self.messaggio = messaggio
        self.status = status
        self.dettagli = dettagli


@app.errorhandler(ApiError)
def _api_error(err: ApiError):
    body = {"errore": err.messaggio}
    if err.dettagli:
        body["dettagli"] = err.dettagli
    return jsonify(body), err.status


@app.errorhandler(ProfileError)
def _profile_error(err: ProfileError):
    return jsonify({"errore": "Profilo non valido", "dettagli": err.errori}), 400


@app.errorhandler(EditError)
def _edit_error(err: EditError):
    return jsonify({"errore": str(err)}), 400


def _body() -> dict:
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        raise ApiError("Corpo della richiesta mancante o non JSON")
    return data


def _piano(data: dict) -> dict:
    piano = data.get("piano")
    if not isinstance(piano, dict) or "blocchi" not in piano or "profilo" not in piano:
        raise ApiError("Campo 'piano' mancante o non valido (serve il JSON restituito da /api/piani/genera)")
    return piano


def _settimane(data: dict) -> int:
    try:
        s = int(data.get("settimane", 4))
    except (TypeError, ValueError):
        raise ApiError("settimane: usa 4, 8 o 12")
    if s not in (4, 8, 12):
        raise ApiError("settimane: usa 4, 8 o 12")
    return s


def _seed(data: dict):
    seed = data.get("seed")
    if seed in (None, ""):
        return None
    try:
        return int(seed)
    except (TypeError, ValueError):
        raise ApiError("seed: deve essere un intero")


# ---------------------------------------------------------------------------
# Endpoint
# ---------------------------------------------------------------------------
@app.get("/api/health")
def health():
    return jsonify({"stato": "ok", "esercizi": len(get_db().esercizi)})


@app.get("/api/opzioni")
def opzioni():
    """Valori ammessi per il questionario iniziale."""
    return jsonify(
        {
            "profilo_default": DEFAULT,
            "esperienza": [{"id": v, "livello": k} for k, v in config.LIVELLI.items()],
            "obiettivi": [{"id": k, "nome": v} for k, v in config.OBIETTIVI.items()],
            "metodologie": [{"id": "auto", "nome": "Scegli tu (consigliato)", "giorni": [2, 3, 4, 5, 6]}]
            + [{"id": k, "nome": v["nome"], "giorni": v["giorni"]} for k, v in config.SPLIT.items()],
            "modelli_progressione": [{"id": "auto", "nome": "Automatico in base al livello"}]
            + [{"id": k, "nome": v} for k, v in config.MODELLI_PROGRESSIONE.items()],
            "sport": [{"id": k, "nome": v["nome"]} for k, v in config.SPORT.items()],
            "focus_sport": [{"id": k, "nome": v} for k, v in config.FOCUS_SPORT.items()],
            "infortuni": [{"id": k, "nome": v["nome"], "nota": v["nota"]} for k, v in config.INFORTUNI.items()],
            "zone": [{"id": k, "nome": config.ETICHETTE_ZONE[k], "muscoli": list(v)} for k, v in config.ZONE.items()],
            "settimane": [4, 8, 12],
            "gruppi": config.ETICHETTE_GRUPPI,
        }
    )


@app.get("/api/esercizi")
def esercizi():
    q = request.args.get("q", "")
    schema = request.args.get("schema") or None
    distretto = request.args.get("distretto") or None
    out = [
        {**scheda_breve(e), "livello": e["livello"], "popolarita": e["popolarita"], "muscoli_primari": e["muscoli_primari"], "animazione": e.get("animazione")}
        for e in get_db().cerca(q, schema, distretto)
    ]
    out.sort(key=lambda e: -e["popolarita"])
    return jsonify({"totale": len(out), "esercizi": out})


@app.post("/api/piani/genera")
def genera():
    """Modalità 1: nuovo piano da profilo."""
    data = _body()
    profilo = data.get("profilo") or {}
    if not isinstance(profilo, dict):
        raise ApiError("profilo: deve essere un oggetto")
    return jsonify(genera_piano(profilo, _settimane(data), _seed(data)))


@app.post("/api/piani/continua")
def continua():
    """Modalità 2: ciclo successivo a partire dal piano concluso (con i log)."""
    data = _body()
    modifiche = data.get("modifiche_profilo") or {}
    if not isinstance(modifiche, dict):
        raise ApiError("modifiche_profilo: deve essere un oggetto")
    fino = data.get("fino_a_settimana")
    try:
        return jsonify(continua_piano(_piano(data), _settimane(data), _seed(data), modifiche, fino))
    except ValueError as e:
        raise ApiError(str(e)) from e


@app.post("/api/piani/riepilogo")
def riepilogo():
    """Com'è andato il ciclo (anche interrotto a metà), prima di generare il successivo."""
    return jsonify(riepilogo_ciclo(_piano(_body())))


@app.post("/api/piani/sostituisci")
def api_sostituisci():
    data = _body()
    slot_id = data.get("slot_id")
    if not slot_id:
        raise ApiError("slot_id mancante")
    motivo = data.get("motivo", "rigenera")
    if motivo not in ("rigenera", "non_mi_piace", "scelta"):
        raise ApiError("motivo: usa 'rigenera', 'non_mi_piace' o 'scelta'")
    return jsonify(
        sostituisci(
            _piano(data),
            slot_id,
            data.get("esercizio_id"),
            motivo,
            bool(data.get("tutti_i_blocchi", True)),
            _seed(data),
        )
    )


@app.post("/api/piani/aggiungi")
def api_aggiungi():
    data = _body()
    for campo in ("seduta_id", "esercizio_id"):
        if not data.get(campo):
            raise ApiError(f"{campo} mancante")
    return jsonify(
        aggiungi(_piano(data), data["seduta_id"], data["esercizio_id"], data.get("serie", 3), bool(data.get("tutti_i_blocchi", True)), _seed(data))
    )


@app.post("/api/piani/modifica")
def api_modifica():
    """Cambia serie e/o ripetizioni di un esercizio (anche schema serie per serie, es. piramide)."""
    data = _body()
    if not data.get("slot_id"):
        raise ApiError("slot_id mancante")
    return jsonify(
        modifica_prescrizione(
            _piano(data),
            data["slot_id"],
            data.get("serie"),
            data.get("ripetizioni_min"),
            data.get("ripetizioni_max"),
            data.get("schema_ripetizioni"),
            bool(data.get("tutti_i_blocchi", True)),
            _seed(data),
            data.get("settimane"),
        )
    )


@app.post("/api/piani/rimuovi")
def api_rimuovi():
    data = _body()
    if not data.get("slot_id"):
        raise ApiError("slot_id mancante")
    return jsonify(rimuovi(_piano(data), data["slot_id"], bool(data.get("tutti_i_blocchi", True))))


@app.post("/api/piani/analizza")
def api_analizza():
    return jsonify(analysis.analizza(_piano(_body())))


@app.post("/api/piani/simula-log")
def api_simula_log():
    """Solo per prove: riempie il piano con log plausibili per testare la continuazione."""
    data = _body()
    return jsonify(simula_log(_piano(data), seed=_seed(data) or 0))


# ---------------------------------------------------------------------------
# Frontend statico
# ---------------------------------------------------------------------------
@app.get("/")
def index():
    return send_from_directory(FRONTEND, "index.html", max_age=0)


@app.get("/animazioni/indice.json")
def animazioni_indice():
    return send_from_directory(ANIMAZIONI, "indice.json", max_age=0)


@app.get("/animazioni/sprite/<path:nome>")
def animazioni_sprite(nome: str):
    return send_from_directory(ANIMAZIONI / "sprite", nome, max_age=0)


@app.get("/<path:path>")
def statici(path: str):
    # max_age=0: il browser ricontrolla i file a ogni apertura, così dopo un
    # git pull non resta con il vecchio app.js in cache
    return send_from_directory(FRONTEND, path, max_age=0)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "5000"))
    app.run(host="127.0.0.1", port=port, debug=os.environ.get("FLASK_DEBUG") == "1")
