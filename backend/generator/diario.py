"""Diario di allenamento: formato condiviso tra webapp e app da palestra.

Il piano JSON è l'unica fonte di verità; queste funzioni ne leggono il diario
nello stesso modo in cui lo fa l'app (``frontend/comune/diario.js``), così i
due lati danno sempre gli stessi numeri.

Formato (tutti i campi nuovi sono facoltativi, i piani vecchi restano validi):

- su ogni esercizio, una voce di diario per settimana::

    "log": [{"settimana": 1, "data": "2026-12-13",
             "serie": [{"kg": 60, "ripetizioni": 8}, {"kg": 60, "ripetizioni": 7}]}]

  Si registrano le serie davvero fatte: 2 voci se ne hai fatte 2 su 3.

  Se quel giorno hai fatto un'alternativa (macchina occupata, esercizio
  sostituito), la voce porta ``"esercizio_id"``: le serie contano per
  l'esercizio fatto davvero, non per quello dello slot.

- su un esercizio sostituito dall'app per tutto il piano::

    "sostituzione": {"da": "<id vecchio>", "da_nome": "...", "motivo": "non_mi_piace", "data": "..."}

  e con motivo ``non_mi_piace`` l'id vecchio entra in ``profilo.esercizi_esclusi``
  (come fa ``/api/piani/sostituisci``), così la continuazione non lo ripropone;

- su ogni alternativa (``alternative[]``): gruppi, tecnica, ``e1rm_kg`` di
  partenza e ``passo_kg``, per fare lo swap offline con i kg ricalcolati;

- su ogni seduta, l'esito per settimana::

    "esiti": [{"settimana": 1, "stato": "completata", "data": "2026-12-13"},
              {"settimana": 2, "stato": "saltata"}]

- su ogni esercizio del piano, ``esercizio.gruppi``: contributo ai gruppi
  muscolari (1 primario, 0,5 secondario), per contare le serie per muscolo;

- in ``storico.esercizi[<id>]`` la memoria portata dai cicli precedenti::

    {"ultime_serie": [{"kg": 60, "ripetizioni": 8, "data": "...", "settimana": 3}],
     "e1rm_kg": 76.0, "data": "2026-12-10"}

  ``ultime_serie`` sono le ultime 3 serie registrate per quell'esercizio (la più
  recente per ultima), ``e1rm_kg`` è il miglior e1RM della sua ultima seduta.
  Nel piano lo storico fotografa la situazione *all'inizio* del ciclo: la
  memoria aggiornata si ottiene unendo storico e diario (``memoria_esercizi``)
  e viene riscritta nello storico del ciclo successivo dalla continuazione.
"""

from __future__ import annotations

import math

from .loads import e1rm

# Il RIR non si chiede all'utente: per stimare l'e1RM dal diario si assume un
# margine costante di 1 ripetizione (serie allenante vicina al cedimento).
# Essendo costante tra le settimane, il confronto progresso/stallo resta
# coerente; le stime dei carichi risultano leggermente prudenti [GEN 8.3] [P].
RIR_ASSUNTO = 1
SERIE_MEMORIA = 3
STATI_SEDUTA = ("completata", "saltata")


def ripetizioni_indicative(ex: dict, settimana: int, indice: int = 0) -> int | None:
    """Ripetizioni da proporre per la serie ``indice``: quelle dello schema
    serie per serie se c'è (piramide), altrimenti il valore centrale del range
    arrotondato per eccesso (6-8 -> 7, 8-12 -> 10, 10-15 -> 13)."""
    pres = next((w for w in ex.get("settimane", []) if w.get("settimana") == settimana), {})
    schema = pres.get("schema_ripetizioni") or ex.get("schema_ripetizioni")
    if schema:
        return schema[min(indice, len(schema) - 1)]
    rr = pres.get("ripetizioni") or ex.get("ripetizioni") or {}
    lo, hi = rr.get("min"), rr.get("max")
    if lo is None:
        return None
    return (int(lo) + int(hi if hi is not None else lo) + 1) // 2


def serie_voce(voce: dict) -> list[dict]:
    """Normalizza una voce del diario in una lista di serie {kg, ripetizioni}.

    Formati accettati:
    - {"settimana": 1, "serie": [{"kg": 40, "ripetizioni": 6}, {"kg": 45, "ripetizioni": 8}]}
    - {"settimana": 1, "kg": [40, 45, 50], "ripetizioni": [6, 8, 10]}   (piramide)
    - {"settimana": 1, "kg": 60, "ripetizioni": [8, 8, 7]}              (stesso peso)
    Un eventuale "rir" presente nel JSON viene usato, ma non è richiesto.
    """
    if isinstance(voce.get("serie"), list):
        return [s for s in voce["serie"] if s and s.get("ripetizioni") not in (None, "")]
    rip = voce.get("ripetizioni")
    if rip is None:
        return []
    rip_list = rip if isinstance(rip, list) else [rip]
    kg = voce.get("kg")
    kg_list = kg if isinstance(kg, list) else [kg] * len(rip_list)
    if len(kg_list) < len(rip_list):  # meno pesi che serie: l'ultimo peso vale per le restanti
        kg_list = kg_list + [kg_list[-1] if kg_list else None] * (len(rip_list) - len(kg_list))
    return [{"kg": k, "ripetizioni": r, "rir": voce.get("rir")} for k, r in zip(kg_list, rip_list)]


def e1rm_serie(s: dict) -> float | None:
    """e1RM (Epley con RIR) di una serie; None se a corpo libero o oltre 15 ripetizioni."""
    try:
        kg = float(s.get("kg") or 0)
        r = int(s.get("ripetizioni") or 0)
    except (TypeError, ValueError):
        return None
    if kg <= 0 or r <= 0:
        return None
    rir = s.get("rir")
    rir = RIR_ASSUNTO if rir is None else int(rir)
    if r + rir > 15:
        return None
    return e1rm(kg, r, rir)


def arrotonda_1(v: float) -> float:
    """Arrotonda a un decimale con la mezza in su (identico all'app: (v*10+0.5).floor()/10)."""
    return math.floor(v * 10 + 0.5) / 10


def miglior_e1rm(serie: list[dict]) -> float | None:
    valori = [v for v in (e1rm_serie(s) for s in serie) if v]
    return max(valori) if valori else None


def cronologia(piano: dict) -> list[dict]:
    """Tutte le voci del diario in ordine cronologico.

    Ordine: settimana, poi data (se c'è), poi ordine della seduta nella
    settimana e dell'esercizio nella seduta. Le serie restano nell'ordine
    in cui sono state fatte.
    """
    voci = []
    for blocco in piano.get("blocchi", []):
        for s in blocco.get("sedute", []):
            for ex in s.get("esercizi", []):
                for voce in ex.get("log") or []:
                    serie = serie_voce(voce)
                    if not serie:
                        continue
                    voci.append(
                        {
                            "id": voce.get("esercizio_id") or ex["esercizio"]["id"],
                            "nome": ex["esercizio"]["nome"],
                            "settimana": voce.get("settimana") or 0,
                            "data": voce.get("data") or "",
                            "seduta": s.get("indice", 0),
                            "ordine": ex.get("ordine", 0),
                            "serie": serie,
                        }
                    )
    voci.sort(key=lambda v: (v["settimana"], v["data"], v["seduta"], v["ordine"]))
    return voci


def memoria_esercizi(piano: dict, n: int = SERIE_MEMORIA) -> dict[str, dict]:
    """Per ogni esercizio: ultime ``n`` serie (dallo storico e dal diario) ed e1RM.

    Restituisce {id: {"ultime_serie": [...], "e1rm_kg": float|None, "data": str|None}}.
    """
    out: dict[str, dict] = {}
    for eid, h in ((piano.get("storico") or {}).get("esercizi") or {}).items():
        if h.get("ultime_serie"):
            out[eid] = {
                "ultime_serie": [dict(x) for x in h["ultime_serie"]][-n:],
                "e1rm_kg": h.get("e1rm_kg"),
                "data": h.get("data"),
            }
    for voce in cronologia(piano):
        m = out.setdefault(voce["id"], {"ultime_serie": [], "e1rm_kg": None, "data": None})
        for s in voce["serie"]:
            x = {"kg": s.get("kg"), "ripetizioni": s.get("ripetizioni"), "settimana": voce["settimana"]}
            if voce["data"]:
                x["data"] = voce["data"]
            m["ultime_serie"].append(x)
        m["ultime_serie"] = m["ultime_serie"][-n:]
        best = miglior_e1rm(voce["serie"])
        if best:
            m["e1rm_kg"] = arrotonda_1(best)
        m["data"] = voce["data"] or m["data"]
    return out


def esito_seduta(seduta: dict, settimana: int) -> str | None:
    """'completata', 'saltata' o None (da fare). Senza esito esplicito, una seduta
    con almeno un esercizio registrato conta come completata (piani vecchi)."""
    for e in seduta.get("esiti") or []:
        if e.get("settimana") == settimana and e.get("stato") in STATI_SEDUTA:
            return e["stato"]
    if any(any(v.get("settimana") == settimana and serie_voce(v) for v in ex.get("log") or []) for ex in seduta.get("esercizi", [])):
        return "completata"
    return None


def stato_sedute(piano: dict) -> dict:
    """Conteggio delle sedute del piano per esito."""
    tot = {"pianificate": 0, "completate": 0, "saltate": 0, "da_fare": 0}
    for blocco in piano.get("blocchi", []):
        for w in blocco["settimane"]:
            for s in blocco["sedute"]:
                tot["pianificate"] += 1
                stato = esito_seduta(s, w["settimana"])
                tot[{"completata": "completate", "saltata": "saltate"}.get(stato, "da_fare")] += 1
    tot["concluso"] = tot["pianificate"] > 0 and tot["da_fare"] == 0
    return tot
