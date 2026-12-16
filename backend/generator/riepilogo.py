"""Riepilogo di un ciclo (concluso o interrotto) prima di generare il successivo.

Serve alla schermata in cui l'utente rivede com'è andata e riconferma i
parametri (peso, giorni, metodologia, sport e focus, infortuni...).
"""

from __future__ import annotations

from .continuation import analizza_log, settimana_raggiunta
from .db import get_db
from .diario import esito_seduta, serie_voce

STATI_ORDINE = {"progresso": 0, "stallo": 1, "regressione": 2, "dati_insufficienti": 3, "non_eseguito": 4}


def riepilogo_ciclo(piano: dict) -> dict:
    tot_sett = piano["parametri"]["settimane"]
    raggiunta = settimana_raggiunta(piano)
    completo = raggiunta >= tot_sett
    limite = None if completo or raggiunta == 0 else raggiunta
    esito = analizza_log(piano, limite)

    per_settimana = []
    sostituzioni: dict[tuple[str, str], int] = {}
    tonnellaggio_tot = 0.0
    for blocco in piano["blocchi"]:
        for w in blocco["settimane"]:
            n = w["settimana"]
            fatte = saltate = 0
            tonn = 0.0
            for s in blocco["sedute"]:
                stato = esito_seduta(s, n)
                fatte += stato == "completata"
                saltate += stato == "saltata"
                for ex in s["esercizi"]:
                    for voce in ex.get("log") or []:
                        if voce.get("settimana") != n:
                            continue
                        for x in serie_voce(voce):
                            try:
                                tonn += float(x.get("kg") or 0) * int(x.get("ripetizioni") or 0)
                            except (TypeError, ValueError):
                                pass
                        fatto = voce.get("esercizio_id")
                        if fatto and fatto != ex["esercizio"]["id"]:
                            k = (ex["esercizio"]["nome"], (get_db().get(fatto) or {}).get("nome", fatto))
                            sostituzioni[k] = sostituzioni.get(k, 0) + 1
            tonnellaggio_tot += tonn
            per_settimana.append(
                {
                    "settimana": n,
                    "tipo": w["tipo"],
                    "pianificate": len(blocco["sedute"]),
                    "completate": fatte,
                    "saltate": saltate,
                    "tonnellaggio_kg": round(tonn),
                    "percorsa": n <= raggiunta,
                }
            )

    percorse = [w for w in per_settimana if w["percorsa"]]
    giorni = piano["parametri"].get("giorni_pesi") or (percorse[0]["pianificate"] if percorse else None)
    media = round(sum(w["completate"] for w in percorse) / len(percorse), 1) if percorse else None

    suggerimenti = []
    giorni_suggeriti = None
    if media is not None and giorni and media <= giorni - 1:
        giorni_suggeriti = max(2, round(media))
        suggerimenti.append(
            f"Hai fatto in media {media:g} sedute a settimana su {giorni} programmate: "
            f"con {giorni_suggeriti} giorni il piano ti starà più comodo e il volume per seduta si adatta."
        )
    if raggiunta == 0:
        suggerimenti.append("Il diario è vuoto: il ciclo successivo assume che sia andato come pianificato.")
    elif not completo:
        suggerimenti.append(
            f"Sei arrivato alla settimana {raggiunta} di {tot_sett}: il nuovo piano parte da qui, con i carichi e gli esercizi registrati."
        )

    esercizi = sorted(
        (v for v in esito["esercizi"].values() if v["stato"] != "non_eseguito"),
        key=lambda v: (STATI_ORDINE.get(v["stato"], 9), -(v.get("variazione_pct") or 0)),
    )
    profilo = {k: v for k, v in (piano.get("profilo") or {}).items() if k != "derivati"}
    return {
        "settimane_piano": tot_sett,
        "settimana_raggiunta": raggiunta,
        "completo": completo,
        "fino_a_settimana": limite,
        "giorni_programmati": giorni,
        "media_sedute_settimana": media,
        "giorni_suggeriti": giorni_suggeriti,
        "sedute_completate": esito["sedute_eseguite"],
        "sedute_pianificate": esito["sedute_pianificate"],
        "aderenza": esito["aderenza"],
        "tonnellaggio_kg": round(tonnellaggio_tot),
        "per_settimana": per_settimana,
        "esercizi": [
            {k: v.get(k) for k in ("id", "nome", "ruolo", "stato", "variazione_pct", "e1rm_finale", "sedute_registrate")} for v in esercizi
        ],
        "non_graditi": sorted(v["nome"] for v in esito["esercizi"].values() if v.get("gradimento") == "non_mi_piace"),
        "sostituzioni": [{"pianificato": a, "fatto": b, "volte": n} for (a, b), n in sorted(sostituzioni.items(), key=lambda x: -x[1])],
        "suggerimenti": suggerimenti,
        "profilo": profilo,
        "livello": piano["parametri"].get("livello_nome"),
    }
