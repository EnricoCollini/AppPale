"""Modifiche al piano dopo la generazione: l'utente segnala un esercizio che non
gli piace (il motore lo rigenera), sceglie lui un'alternativa, aggiunge o toglie
un esercizio. Dopo ogni modifica l'analisi del volume viene ricalcolata
[ENF 5.3: esercizi non graditi]."""

from __future__ import annotations

import copy
import math
import random

from . import analysis, preparazione
from .db import get_db, scheda_piano
from .diario import memoria_esercizi
from .loads import arrotonda, carico_da_e1rm, e1rm, scheda_alternativa
from .planner import Generatore, durata_seduta, ruolo_aggiunta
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


def _log_con_esercizio(ex: dict) -> list[dict]:
    log = copy.deepcopy(ex.get("log") or [])
    for voce in log:
        voce.setdefault("esercizio_id", (ex.get("esercizio") or {}).get("id"))
    return log


def _ricostruisci(g: Generatore, piano: dict, b_idx: int, seduta: dict, ex: dict, e: dict) -> dict:
    blocco = piano["blocchi"][b_idx]
    sl = _slot_interno(ex, e)
    n_carico = sum(1 for w in blocco["settimane"] if w["tipo"] == "carico")
    pres = g.prescrizione(sl, {"focus": seduta.get("focus")}, blocco, n_carico, _settimane_carico_precedenti(piano, b_idx))
    e1rm_noti = {k: v["e1rm_kg"] for k, v in memoria_esercizi(piano).items() if v.get("e1rm_kg")}
    stesso = (ex.get("esercizio") or {}).get("id") == e["id"]
    nuovo = {
        **ex,
        "esercizio": scheda_piano(e),
        "alternative": [scheda_alternativa(get_db().get(a["id"]), g.p, e1rm_noti) for a in alternative(e, sl, g.sel)],
        **pres,
        # il diario non si perde: se l'esercizio cambia, le voci già scritte
        # restano attribuite all'esercizio fatto davvero (esercizio_id)
        "log": copy.deepcopy(ex.get("log") or []) if stesso else _log_con_esercizio(ex),
        "gradimento": ex.get("gradimento") if stesso else None,
    }
    nuovo.pop("sostituzione", None)
    if ex.get("modificato_da_utente"):
        nuovo["modificato_da_utente"] = True
    # le modifiche dell'utente su singole settimane restano (con i kg riadattati)
    for w_old, w in zip(ex["settimane"], nuovo["settimane"]):
        if not w_old.get("modificata_da_utente"):
            continue
        w["modificata_da_utente"] = True
        for k in ("ripetizioni", "schema_ripetizioni"):
            if k in w_old:
                w[k] = w_old[k]
        rr = w.get("ripetizioni")
        if rr and w.get("carico_kg") and rr["unita"] == "ripetizioni" and nuovo["ripetizioni"]["unita"] == "ripetizioni":
            e1 = e1rm(w["carico_kg"], nuovo["ripetizioni"]["min"], w["rir"])
            w["carico_kg"] = arrotonda(e, carico_da_e1rm(e1, rr["min"], w["rir"]))
    return nuovo


def _aggiorna(piano: dict) -> dict:
    for b in piano["blocchi"]:
        for s in b["sedute"]:
            for i, ex in enumerate(s["esercizi"]):
                ex["ordine"] = i + 1
            s["durata_stimata_min"] = round(
                durata_seduta({"slots": [{"serie": ex["settimane"][0]["serie"], "ruolo": ex["ruolo"]} for ex in s["esercizi"]]})
            )
    preparazione.aggiungi(piano)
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
        if e_scelto["id"] in g.esclusi_infortuni:
            raise EditError("l'esercizio scelto è sconsigliato per l'infortunio indicato nel profilo")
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


_ruolo_per = ruolo_aggiunta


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
    if esercizio_id in g.esclusi_infortuni:
        # scelta esplicita dell'utente: si rispetta, ma resta un avviso nel piano
        avviso = f"{e['nome']} è stato aggiunto da te anche se è sconsigliato per l'infortunio indicato: usalo solo se non dà dolore."
        if avviso not in piano.get("avvisi", []):
            piano.setdefault("avvisi", []).append(avviso)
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
    settimane: list[int] | None = None,
) -> dict:
    """L'utente cambia numero di serie e/o ripetizioni di un esercizio.

    - settimane: numeri delle settimane da modificare (es. [2]). Se assente,
      la modifica vale per tutte le settimane dell'esercizio.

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

    if settimane:
        try:
            settimane = sorted({int(x) for x in settimane})
        except (TypeError, ValueError):
            raise EditError("settimane: lista di numeri di settimana")
        tutte = {w["settimana"] for b in piano["blocchi"] for w in b["settimane"]}
        if not set(settimane) <= tutte:
            raise EditError(f"settimane non presenti nel piano: {sorted(set(settimane) - tutte)}")
        return _modifica_settimane(piano, ex0, slot_id, settimane, serie, ripetizioni_min, ripetizioni_max, schema_ripetizioni, tutti_i_blocchi)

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
                # modifica su tutte le settimane: si azzerano le modifiche per singola settimana
                base = [{k: v for k, v in w.items() if k not in ("ripetizioni", "schema_ripetizioni", "modificata_da_utente")} for w in ex["settimane"]]
                mod["settimane"] = base
                if serie is not None:
                    mod["settimane"] = [
                        {**w, "serie": serie if w["tipo"] == "carico" else max(1, math.ceil(serie / 2))} for w in base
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


def _modifica_settimane(piano, ex0, slot_id, settimane, serie, rmin, rmax, schema, tutti_i_blocchi):
    """Modifica solo alcune settimane: serie, ripetizioni e kg della singola settimana.

    I kg si ricalcolano con lo stesso e1RM implicito nel carico già pianificato
    per quella settimana, così cambiano solo per effetto delle nuove ripetizioni."""
    db = get_db()
    for b in piano["blocchi"]:
        for s in b["sedute"]:
            for ex in s["esercizi"]:
                stesso = ex["slot_id"] == slot_id or (
                    tutti_i_blocchi and ex.get("chiave_slot") == ex0.get("chiave_slot") and ex["esercizio"]["id"] == ex0["esercizio"]["id"]
                )
                if not stesso:
                    continue
                e = db.get(ex["esercizio"]["id"])
                for w in ex["settimane"]:
                    if w["settimana"] not in settimane:
                        continue
                    vecchio = w.get("ripetizioni") or ex["ripetizioni"]
                    rr = dict(vecchio)
                    if rmin is not None:
                        rr["min"] = int(rmin)
                    if rmax is not None:
                        rr["max"] = int(rmax)
                    if not 1 <= rr["min"] <= rr["max"] <= 100:
                        raise EditError("ripetizioni: serve 1 ≤ minimo ≤ massimo")
                    if serie is not None:
                        # su più settimane insieme lo scarico resta a metà serie
                        w["serie"] = max(1, math.ceil(serie / 2)) if (w["tipo"] == "scarico" and len(settimane) > 1) else serie
                    if rr != ex["ripetizioni"]:
                        w["ripetizioni"] = rr
                    else:
                        w.pop("ripetizioni", None)
                    if schema is not None:
                        w["schema_ripetizioni"] = schema
                    else:
                        w.pop("schema_ripetizioni", None)
                    if w.get("carico_kg") and rr["unita"] == "ripetizioni" and e and rr["min"] != vecchio["min"]:
                        e1 = e1rm(w["carico_kg"], vecchio["min"], w["rir"])
                        w["carico_kg"] = arrotonda(e, carico_da_e1rm(e1, rr["min"], w["rir"]))
                    w["modificata_da_utente"] = True
                ex["modificato_da_utente"] = True
    return _aggiorna(piano)
