"""Modifiche al piano dopo la generazione: l'utente segnala un esercizio che non
gli piace (il motore lo rigenera), sceglie lui un'alternativa, aggiunge o toglie
un esercizio. Dopo ogni modifica l'analisi del volume viene ricalcolata
[ENF 5.3: esercizi non graditi]."""

from __future__ import annotations

import copy
import math
import random

from . import analysis
from .config import SCHEMI_CORE
from .db import get_db, scheda_breve
from .planner import Generatore, durata_seduta
from .profile import normalizza_profilo
from .selection import alternative, scegli


class EditError(ValueError):
    pass


def _generatore(piano: dict, seed: int | None) -> Generatore:
    raw = {k: v for k, v in piano["profilo"].items() if k != "derivati"}
    profilo, _ = normalizza_profilo(raw)
    if seed is None:
        seed = random.SystemRandom().randint(1, 10**9)
    return Generatore(profilo, piano["parametri"]["settimane"], seed)


def _trova_slot(piano: dict, slot_id: str):
    for b_idx, b in enumerate(piano["blocchi"]):
        for s in b["sedute"]:
            for i, ex in enumerate(s["esercizi"]):
                if ex["slot_id"] == slot_id:
                    return b_idx, b, s, i, ex
    raise EditError(f"slot_id non trovato: {slot_id}")


def _settimane_carico_precedenti(piano: dict, b_idx: int) -> int:
    return sum(1 for b in piano["blocchi"][:b_idx] for w in b["settimane"] if w["tipo"] == "carico")


def _slot_interno(ex: dict, e: dict) -> dict:
    return {
        "schema": ex["schema"],
        "ruolo": ex["ruolo"],
        "distretto": ex.get("distretto"),
        "pref": ex.get("pref"),
        "prioritario": ex.get("prioritario", False),
        "chiave": ex.get("chiave_slot"),
        "esercizio": e,
        "serie_sett": [w["serie"] for w in ex["settimane"]],
        "rr_override": ex.get("ripetizioni") if ex.get("modificato_da_utente") else None,
    }


def _ricostruisci(g: Generatore, piano: dict, b_idx: int, seduta: dict, ex: dict, e: dict) -> dict:
    blocco = piano["blocchi"][b_idx]
    sl = _slot_interno(ex, e)
    n_carico = sum(1 for w in blocco["settimane"] if w["tipo"] == "carico")
    pres = g.prescrizione(sl, {"focus": seduta.get("focus")}, blocco, n_carico, _settimane_carico_precedenti(piano, b_idx))
    nuovo = {
        **ex,
        "esercizio": {**scheda_breve(e), "cue_tecnici": e.get("cue_tecnici", []), "controindicazioni": e.get("controindicazioni", [])},
        "alternative": alternative(e, sl, g.sel),
        **pres,
        "log": [],
        "gradimento": None,
    }
    if ex.get("modificato_da_utente"):
        nuovo["modificato_da_utente"] = True
    return nuovo


def _aggiorna(piano: dict) -> dict:
    for b in piano["blocchi"]:
        for s in b["sedute"]:
            for i, ex in enumerate(s["esercizi"]):
                ex["ordine"] = i + 1
            s["durata_stimata_min"] = round(
                durata_seduta({"slots": [{"serie": ex["settimane"][0]["serie"], "ruolo": ex["ruolo"]} for ex in s["esercizi"]]})
            )
    piano["analisi"] = analysis.analizza(piano)
    return piano


def sostituisci(
    piano: dict,
    slot_id: str,
    esercizio_id: str | None = None,
    motivo: str = "rigenera",
    tutti_i_blocchi: bool = True,
    seed: int | None = None,
) -> dict:
    """Sostituisce l'esercizio di uno slot.

    - esercizio_id indicato: l'utente ha scelto lui (deve essere dello stesso schema/distretto o compatibile).
    - esercizio_id assente: il motore sceglie un'altra opzione (pesata per popolarità).
    - motivo "non_mi_piace": l'esercizio va negli esclusi del profilo e viene tolto da tutto il piano.
    """
    piano = copy.deepcopy(piano)
    db = get_db()
    g = _generatore(piano, seed)
    _, _, _, _, ex0 = _trova_slot(piano, slot_id)
    vecchio_id = ex0["esercizio"]["id"]

    if motivo == "non_mi_piace":
        esclusi = set(piano["profilo"].get("esercizi_esclusi") or [])
        esclusi.add(vecchio_id)
        piano["profilo"]["esercizi_esclusi"] = sorted(esclusi)
        g.sel.esclusi.add(vecchio_id)

    if esercizio_id:
        e_scelto = db.get(esercizio_id)
        if not e_scelto:
            raise EditError(f"esercizio non trovato: {esercizio_id}")
        if e_scelto["id"] in g.sel.esclusi:
            raise EditError("l'esercizio scelto è tra quelli esclusi dal profilo")
    else:
        e_scelto = None

    # quali occorrenze cambiare
    bersagli = []
    for b_idx, b in enumerate(piano["blocchi"]):
        for s in b["sedute"]:
            for i, ex in enumerate(s["esercizi"]):
                stesso_slot = ex["slot_id"] == slot_id
                stesso_es = ex["esercizio"]["id"] == vecchio_id
                stessa_chiave = tutti_i_blocchi and ex.get("chiave_slot") and ex.get("chiave_slot") == ex0.get("chiave_slot") and stesso_es
                if stesso_slot or stessa_chiave or (motivo == "non_mi_piace" and stesso_es):
                    bersagli.append((b_idx, s, i, ex))

    usati = {ex["esercizio"]["id"] for b in piano["blocchi"] for s in b["sedute"] for ex in s["esercizi"]}
    scelta_comune = None
    for b_idx, s, i, ex in bersagli:
        e = e_scelto
        if e is None:
            if scelta_comune and ex.get("chiave_slot") == ex0.get("chiave_slot"):
                e = scelta_comune  # stessa scelta per lo stesso slot in tutti i blocchi
            else:
                altri = [db.get(x["esercizio"]["id"]) for x in s["esercizi"] if x is not ex]
                sl = _slot_interno(ex, None)
                e = scegli(sl, g.sel, [a for a in altri if a], usati, escludi={vecchio_id})
                if e is None:
                    raise EditError("nessuna alternativa disponibile per questo slot")
                if ex.get("chiave_slot") == ex0.get("chiave_slot"):
                    scelta_comune = e
        s["esercizi"][i] = _ricostruisci(g, piano, b_idx, s, ex, e)
    return _aggiorna(piano)


def _ruolo_per(e: dict) -> str:
    if e["schema"] in SCHEMI_CORE or e.get("distretto") == "addome":
        return "core"
    if e["schema"] == "isolamento":
        return "isolamento"
    return "accessorio"


def aggiungi(piano: dict, seduta_id: str, esercizio_id: str, serie: int = 3, tutti_i_blocchi: bool = True, seed: int | None = None) -> dict:
    """Aggiunge un esercizio scelto dall'utente a una seduta (e alla stessa seduta degli altri blocchi)."""
    piano = copy.deepcopy(piano)
    e = get_db().get(esercizio_id)
    if not e:
        raise EditError(f"esercizio non trovato: {esercizio_id}")
    serie = max(1, min(int(serie), 6))
    g = _generatore(piano, seed)
    indice = None
    for b in piano["blocchi"]:
        for s in b["sedute"]:
            if s["seduta_id"] == seduta_id:
                indice = s["indice"]
    if indice is None:
        raise EditError(f"seduta_id non trovata: {seduta_id}")
    for b_idx, b in enumerate(piano["blocchi"]):
        if not tutti_i_blocchi and not seduta_id.startswith(f"b{b_idx + 1}-"):
            continue
        s = next(x for x in b["sedute"] if x["indice"] == indice)
        if any(x["esercizio"]["id"] == esercizio_id for x in s["esercizi"]):
            continue
        n_max = max([int(x["slot_id"].rsplit("e", 1)[1]) for x in s["esercizi"]] + [0])
        ruolo = _ruolo_per(e)
        base = {
            "slot_id": f"{s['seduta_id']}-e{n_max + 1}",
            "chiave_slot": f"{s['template']}:utente-{esercizio_id}",
            "ordine": 0,
            "schema": e["schema"],
            "ruolo": ruolo,
            "distretto": e.get("distretto"),
            "pref": None,
            "prioritario": False,
            "aggiunto_da_utente": True,
            "settimane": [{"serie": serie if w["tipo"] == "carico" else max(1, math.ceil(serie / 2))} for w in b["settimane"]],
        }
        nuovo = _ricostruisci(g, piano, b_idx, s, base, e)
        # prima del core, in fondo agli altri esercizi
        pos = next((i for i, x in enumerate(s["esercizi"]) if x["ruolo"] == "core"), len(s["esercizi"]))
        s["esercizi"].insert(pos, nuovo)
    return _aggiorna(piano)


def rimuovi(piano: dict, slot_id: str, tutti_i_blocchi: bool = True) -> dict:
    piano = copy.deepcopy(piano)
    _, _, _, _, ex0 = _trova_slot(piano, slot_id)
    for b in piano["blocchi"]:
        for s in b["sedute"]:
            s["esercizi"] = [
                x
                for x in s["esercizi"]
                if not (
                    x["slot_id"] == slot_id
                    or (tutti_i_blocchi and x.get("chiave_slot") == ex0.get("chiave_slot") and x["esercizio"]["id"] == ex0["esercizio"]["id"])
                )
            ]
    return _aggiorna(piano)


def modifica_prescrizione(
    piano: dict,
    slot_id: str,
    serie: int | None = None,
    ripetizioni_min: int | None = None,
    ripetizioni_max: int | None = None,
    schema_ripetizioni: list[int] | None = None,
    tutti_i_blocchi: bool = True,
    seed: int | None = None,
) -> dict:
    """L'utente cambia numero di serie e/o ripetizioni di un esercizio.

    - serie: vale per tutte le settimane di carico; nello scarico si dimezza [GEN 6.2].
    - ripetizioni_min / ripetizioni_max: nuovo range.
    - schema_ripetizioni: ripetizioni serie per serie (es. piramide [10, 8, 6]);
      fissa anche il numero di serie e il range (min-max dello schema).
    I kg si ricalcolano sul nuovo range; il diario già compilato resta.
    """
    piano = copy.deepcopy(piano)
    g = _generatore(piano, seed)
    db = get_db()
    _, _, _, _, ex0 = _trova_slot(piano, slot_id)
    if schema_ripetizioni is not None:
        try:
            schema_ripetizioni = [int(x) for x in schema_ripetizioni]
        except (TypeError, ValueError):
            raise EditError("schema_ripetizioni: lista di interi, es. [10, 8, 6]")
        if not 1 <= len(schema_ripetizioni) <= 8 or any(not 1 <= x <= 50 for x in schema_ripetizioni):
            raise EditError("schema_ripetizioni: da 1 a 8 serie, ripetizioni tra 1 e 50")
        serie = len(schema_ripetizioni)
        ripetizioni_min, ripetizioni_max = min(schema_ripetizioni), max(schema_ripetizioni)
    if serie is not None:
        try:
            serie = int(serie)
        except (TypeError, ValueError):
            raise EditError("serie: deve essere un intero")
        if not 1 <= serie <= 10:
            raise EditError("serie: tra 1 e 10")
    for nome, v in (("ripetizioni_min", ripetizioni_min), ("ripetizioni_max", ripetizioni_max)):
        if v is not None and not (isinstance(v, int) or str(v).isdigit()) :
            raise EditError(f"{nome}: deve essere un intero")
    if serie is None and ripetizioni_min is None and ripetizioni_max is None:
        raise EditError("indica almeno serie, ripetizioni o schema_ripetizioni")

    for b_idx, b in enumerate(piano["blocchi"]):
        for s in b["sedute"]:
            for i, ex in enumerate(s["esercizi"]):
                stesso = ex["slot_id"] == slot_id or (
                    tutti_i_blocchi and ex.get("chiave_slot") == ex0.get("chiave_slot") and ex["esercizio"]["id"] == ex0["esercizio"]["id"]
                )
                if not stesso:
                    continue
                rr = dict(ex["ripetizioni"])
                if ripetizioni_min is not None:
                    rr["min"] = int(ripetizioni_min)
                if ripetizioni_max is not None:
                    rr["max"] = int(ripetizioni_max)
                if not 1 <= rr["min"] <= rr["max"] <= 100:
                    raise EditError("ripetizioni: serve 1 ≤ minimo ≤ massimo")
                mod = {**ex, "ripetizioni": rr, "modificato_da_utente": True}
                if serie is not None:
                    mod["settimane"] = [
                        {**w, "serie": serie if w["tipo"] == "carico" else max(1, math.ceil(serie / 2))} for w in ex["settimane"]
                    ]
                e = db.get(ex["esercizio"]["id"])
                nuovo = _ricostruisci(g, piano, b_idx, s, mod, e)
                nuovo["log"] = ex.get("log") or []
                nuovo["gradimento"] = ex.get("gradimento")
                if schema_ripetizioni is not None:
                    nuovo["schema_ripetizioni"] = schema_ripetizioni
                else:
                    nuovo.pop("schema_ripetizioni", None)
                s["esercizi"][i] = nuovo
    return _aggiorna(piano)
