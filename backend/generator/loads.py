"""Stima dei carichi: e1RM iniziale da peso corporeo e livello, carico di lavoro
per ripetizioni + RIR, arrotondamento per attrezzo [GEN 3.1, 5.5, 7.4, 8.1]."""

from __future__ import annotations

import math

from .config import (
    CRESCITA_E1RM_SETTIMANALE,
    FATTORE_DONNA,
    MOLT_LIVELLO_E1RM,
    RAPPORTO_E1RM_PC,
    SCHEMI_SUPERIORI,
)
from .db import attrezzo_principale, scheda_piano


def e1rm(kg: float, ripetizioni: int, rir: int = 0) -> float:
    """Epley corretto per il RIR [GEN 3.1, ENF 0]."""
    return kg * (1 + (ripetizioni + rir) / 30)


def carico_da_e1rm(e1: float, ripetizioni: int, rir: int) -> float:
    return e1 / (1 + (ripetizioni + rir) / 30)


def passo_attrezzo(e: dict) -> float:
    attr = attrezzo_principale(e)
    return {
        "bilanciere": 2.5,
        "trap_bar": 2.5,
        "multipower": 2.5,
        "manubri": 2.0,
        "kettlebell": 4.0,
        "macchina": 5.0,
        "cavi": 2.5,
    }.get(attr, 2.5)


def arrotonda(e: dict, kg: float) -> float:
    passo = passo_attrezzo(e)
    v = math.floor(kg / passo) * passo
    return max(v, passo)


def stima_e1rm_iniziale(e: dict, profilo: dict) -> float | None:
    rapp = RAPPORTO_E1RM_PC.get(e["id"])
    if rapp is None:
        return None
    d = profilo["derivati"]
    v = rapp * profilo["peso_kg"] * MOLT_LIVELLO_E1RM[d["livello"]]
    if profilo["sesso"] == "F":
        sup = e["schema"] in SCHEMI_SUPERIORI or e.get("distretto") in (
            "pettorali",
            "spalle_laterali",
            "spalle_posteriori",
            "spalle_anteriori",
            "bicipiti",
            "tricipiti",
            "dorsali",
            "trapezio",
        )
        v *= FATTORE_DONNA["superiore" if sup else "inferiore"]
    if profilo["stile_vita"] == "sedentario":
        v *= 0.85
    eta = profilo["eta"]
    if eta >= 60:
        v *= 0.8
    elif eta >= 50:
        v *= 0.9
    # con BMI alto il rapporto sul peso corporeo sovrastima la forza [P]
    if d["bmi"] >= 30:
        v *= 0.85
    return round(v, 1)


def crescita_settimanale(livello: int) -> float:
    return CRESCITA_E1RM_SETTIMANALE[livello]


def nota_carico(e: dict) -> str:
    attr = attrezzo_principale(e)
    if attr == "manubri":
        return "kg per manubrio"
    if attr in ("macchina", "cavi"):
        return "kg indicativi: le macchine variano, regola sul RIR"
    if attr == "corpo_libero":
        return "corpo libero"
    return ""


def testo_progressione(modello: str, ruolo: str, e: dict, livello: int) -> str:
    """Regola di progressione leggibile per l'esercizio [GEN 5.2, 5.3, MET 3]."""
    inferiore = e["schema"] in ("squat", "hinge", "lunge")
    if e.get("range_ripetizioni_consigliato", {}).get("unita") in ("secondi", "metri"):
        return "Aumenta di 5 s (o 5 m) quando completi tutte le serie in cima al range; poi passa a una variante più difficile."
    if attrezzo_principale(e) == "corpo_libero" and e["id"] not in RAPPORTO_E1RM_PC:
        return "Prima aumenta le ripetizioni fino al massimo del range, poi aggiungi zavorra (+1,25-2,5 kg) o passa alla variante più difficile."
    if ruolo in ("principale", "secondario") and modello == "lineare":
        inc = "5 kg" if inferiore else "2,5 kg"
        return (
            f"Progressione lineare: +{inc} ogni seduta finché chiudi tutte le serie con il RIR target. "
            "Primo fallimento: ripeti il carico; secondo di fila: -10% e riparti."
        )
    if ruolo == "principale" and modello == "rir":
        return (
            "Carico autoregolato: regola il carico sul RIR della prima serie "
            "(RIR più alto del target di 2 = +2 salti; +1 = +1 salto; 1 sotto = invariato; 2 sotto = -1 salto)."
        )
    return (
        "Doppia progressione: quando chiudi tutte le serie al massimo del range con il RIR target, "
        "aumenta il carico del salto minimo e riparti dal minimo del range."
    )


def scheda_alternativa(e: dict, profilo: dict, e1rm_noti: dict | None = None) -> dict:
    """Alternativa come appare nel piano: tutto quello che serve all'app per fare
    lo swap offline (gruppi, tecnica, e1RM di partenza e passo dei kg).

    ``e1rm_kg`` viene dal diario se l'esercizio è già stato fatto, altrimenti è
    la stima iniziale (None per gli esercizi a corpo libero o senza stima).
    """
    e1 = (e1rm_noti or {}).get(e["id"])
    if not e1:
        rr = e.get("range_ripetizioni_consigliato") or {}
        e1 = stima_e1rm_iniziale(e, profilo) if rr.get("unita", "ripetizioni") == "ripetizioni" else None
    return {**scheda_piano(e), "e1rm_kg": round(e1, 1) if e1 else None, "passo_kg": passo_attrezzo(e)}
