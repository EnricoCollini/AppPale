"""Analisi del piano: volume per gruppo muscolare, frequenza, rapporti tra schemi,
durata e carico, settimana per settimana [GEN 2, MET 6.9]."""

from __future__ import annotations

from .config import (
    ETICHETTE_GRUPPI,
    GRUPPI_INFO,
    GRUPPI_PRINCIPALI,
    RECUPERO_SEC,
    RISCALDAMENTO_MIN,
    SCHEMI_PRINCIPALI,
    SECONDI_PER_SERIE,
    TETTO_PER_SEDUTA,
)
from .db import contributi_gruppi, get_db


def _contributi(ex: dict) -> dict[str, float]:
    e = get_db().get(ex["esercizio"]["id"])
    if e:
        return e["contributi"]
    return contributi_gruppi({**ex["esercizio"], "muscoli_primari": [], "muscoli_secondari": []})


def _target_sett(t: dict, blocco_idx: int, k: int) -> int:
    start = min(t["inizio"] + t["inc"] * blocco_idx, t["tetto"])
    return min(start + t["inc"] * k, t["tetto"])


NOMI_SCHEMI = {
    "squat": "squat",
    "hinge": "stacco/hinge",
    "push_orizzontale": "spinta orizzontale",
    "push_verticale": "spinta verticale",
    "pull_orizzontale": "trazione orizzontale",
    "pull_verticale": "trazione verticale",
}


def analizza(piano: dict) -> dict:
    target = piano["parametri"]["target_volume"]
    infortuni = [i["nome"].split(" (")[0].lower() for i in piano["parametri"].get("infortuni", [])]
    gruppi = GRUPPI_PRINCIPALI + GRUPPI_INFO
    settimane_out = []
    avvisi: list[str] = []
    per_blocco = []

    for b_idx, blocco in enumerate(piano["blocchi"]):
        k_carico = 0
        for w_i, w in enumerate(blocco["settimane"]):
            vol = {g: 0.0 for g in gruppi}
            freq = {g: 0 for g in gruppi}
            serie_tot = 0
            tonnellaggio = 0.0
            rir_pesati = 0.0
            per_seduta = []
            for s in blocco["sedute"]:
                vs = {g: 0.0 for g in gruppi}
                serie_s = 0
                durata_sec = 0
                for ex in s["esercizi"]:
                    pres = ex["settimane"][w_i]
                    n = pres["serie"]
                    serie_s += n
                    durata_sec += n * (SECONDI_PER_SERIE + RECUPERO_SEC.get(ex["ruolo"], 75))
                    rir_pesati += n * pres["rir"]
                    rr = pres.get("ripetizioni") or ex["ripetizioni"]
                    if pres.get("carico_kg") and rr["unita"] == "ripetizioni":
                        tonnellaggio += n * rr["min"] * pres["carico_kg"]
                    for g, c in _contributi(ex).items():
                        if g in vs:
                            vs[g] += c * n
                for g in gruppi:
                    vol[g] += vs[g]
                    if vs[g] >= 2:
                        freq[g] += 1
                serie_tot += serie_s
                per_seduta.append(
                    {
                        "seduta": s["nome"],
                        "serie": serie_s,
                        "esercizi": len(s["esercizi"]),
                        "durata_min": round(RISCALDAMENTO_MIN + durata_sec / 60),
                        "gruppi_oltre_tetto": [g for g in GRUPPI_PRINCIPALI if vs[g] > TETTO_PER_SEDUTA],
                    }
                )
            righe = []
            for g in gruppi:
                riga = {
                    "gruppo": g,
                    "nome": ETICHETTE_GRUPPI[g],
                    "serie": round(vol[g], 1),
                    "frequenza": freq[g],
                }
                if g in target:
                    t = target[g]
                    if w["tipo"] == "carico":
                        tgt = _target_sett(t, b_idx, k_carico)
                    else:
                        tgt = None
                    riga.update({"target": tgt, "tier": t["tier"], "mrv": t["mrv"]})
                    if tgt is not None:
                        if vol[g] < tgt - 1.5:
                            stato = "sotto"
                        elif vol[g] > t["mrv"]:
                            stato = "oltre_mrv"
                        elif vol[g] > tgt + 2.5:
                            stato = "sopra"
                        else:
                            stato = "ok"
                    else:
                        stato = "scarico"
                    riga["stato"] = stato
                righe.append(riga)
            settimane_out.append(
                {
                    "settimana": w["settimana"],
                    "blocco": blocco["indice"],
                    "tipo": w["tipo"],
                    "serie_totali": serie_tot,
                    "rir_medio": round(rir_pesati / serie_tot, 1) if serie_tot else None,
                    "tonnellaggio_stimato_kg": round(tonnellaggio),
                    "gruppi": righe,
                    "sedute": per_seduta,
                }
            )
            if w["tipo"] == "carico":
                k_carico += 1

        # rapporti e copertura sulla prima settimana del blocco [MET V5-V8]
        serie_schema: dict[str, int] = {}
        serie_iso: dict[str, int] = {}
        for s in blocco["sedute"]:
            for ex in s["esercizi"]:
                n = ex["settimane"][0]["serie"]
                serie_schema[ex["schema"]] = serie_schema.get(ex["schema"], 0) + n
                if ex["schema"] == "isolamento":
                    serie_iso[ex.get("distretto")] = serie_iso.get(ex.get("distretto"), 0) + n
        push = serie_schema.get("push_orizzontale", 0) + serie_schema.get("push_verticale", 0)
        pull = serie_schema.get("pull_orizzontale", 0) + serie_schema.get("pull_verticale", 0)
        oriz = serie_schema.get("push_orizzontale", 0) + serie_schema.get("pull_orizzontale", 0)
        vert = serie_schema.get("push_verticale", 0) + serie_schema.get("pull_verticale", 0)
        # ginocchio dominante vs anca dominante, isolamenti inclusi (leg extension / leg curl, glutei)
        knee = serie_schema.get("squat", 0) + serie_schema.get("lunge", 0) + serie_iso.get("quadricipiti", 0)
        hip = serie_schema.get("hinge", 0) + serie_iso.get("femorali", 0) + serie_iso.get("glutei", 0)
        mancanti = [sc for sc in SCHEMI_PRINCIPALI if not serie_schema.get(sc)]
        rapporti = {
            "push_pull": round(pull / push, 2) if push else None,
            "orizzontale_verticale": round(oriz / vert, 2) if vert else None,
            "squat_hinge": round(knee / hip, 2) if hip else None,
            "serie_per_schema": serie_schema,
            "schemi_mancanti": mancanti,
        }
        controlli = []
        if push and pull < push:
            controlli.append(f"Blocco {blocco['indice']}: trazioni ({pull}) meno delle spinte ({push}); consigliato almeno 1:1 [MET V5].")
        if hip and not 0.67 <= knee / hip <= 1.5:
            controlli.append(f"Blocco {blocco['indice']}: rapporto squat/hinge {knee}:{hip} fuori da 0,67-1,5 [MET V7].")
        if mancanti and infortuni:
            controlli.append(
                f"Blocco {blocco['indice']}: per gli infortuni indicati ({', '.join(infortuni)}) mancano gli schemi "
                f"{', '.join(NOMI_SCHEMI.get(m, m) for m in mancanti)}: è voluto, li riprendi quando il fastidio è passato."
            )
        elif mancanti:
            controlli.append(f"Blocco {blocco['indice']}: schemi principali assenti: {', '.join(mancanti)} [MET V8].")
        per_blocco.append({"blocco": blocco["indice"], "fase": blocco["fase"], "rapporti": rapporti, "controlli": controlli})
        avvisi.extend(controlli)

    # gruppi sotto target nella prima settimana di carico
    prima = settimane_out[0] if settimane_out else None
    if prima:
        sotto = [r["nome"] for r in prima["gruppi"] if r.get("stato") == "sotto"]
        if sotto:
            avvisi.append(
                "Settimana 1: volume sotto il target per " + ", ".join(sotto) + " (limiti di tempo o di esercizi per seduta)."
            )

    return {
        "settimane": settimane_out,
        "blocchi": per_blocco,
        "avvisi": avvisi,
        "legenda": {
            "serie": "Serie frazionarie a settimana: 1 per muscolo primario, 0,5 per secondario [GEN 2.2]",
            "target": "Volume obiettivo della settimana (rampa MEV → MAV) [GEN 2.4, ENF 2.1]",
            "frequenza": "Sedute nella settimana con almeno 2 serie frazionarie per il gruppo",
            "tonnellaggio_stimato_kg": "Somma serie × ripetizioni minime × kg suggeriti; utile solo per vedere l'andamento del carico",
        },
    }
