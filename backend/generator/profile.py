"""Validazione e normalizzazione del profilo utente (fase di onboarding)."""

from __future__ import annotations

from .config import (
    GIORNI_MAX_PER_LIVELLO,
    LIVELLI,
    LIVELLO_DA_NOME,
    MODELLI_PROGRESSIONE,
    OBIETTIVI,
    SPLIT,
    FOCUS_SPORT,
    INFORTUNI,
    SPORT,
    ZONE,
    ZONE_GRANDI,
)


class ProfileError(ValueError):
    def __init__(self, errori: list[str]):
        super().__init__("; ".join(errori))
        self.errori = errori


DEFAULT = {
    "sesso": "M",
    "eta": 30,
    "stile_vita": "attivo",
    "altezza_cm": 175,
    "peso_kg": 75,
    "sport": [],
    "focus_sport": "bilanciato",
    "infortuni": [],
    "giorni": 3,
    "durata_seduta_min": 60,
    "metodologia": "auto",
    "obiettivo": "ibrido",
    "esperienza": "principiante",
    "zone_prioritarie": [],
    "intensita_enfasi": "moderata",
    "modello_progressione": "auto",
    "esercizi_esclusi": [],
}


def _num(val, nome, lo, hi, errori, intero=False):
    try:
        v = int(val) if intero else float(val)
    except (TypeError, ValueError):
        errori.append(f"{nome}: valore non numerico")
        return None
    if not lo <= v <= hi:
        errori.append(f"{nome}: deve essere tra {lo} e {hi}")
        return None
    return v


def normalizza_profilo(raw: dict | None) -> tuple[dict, list[str]]:
    """Restituisce (profilo normalizzato, avvisi). Solleva ProfileError se invalido."""
    raw = dict(raw or {})
    p = {**DEFAULT, **{k: v for k, v in raw.items() if v is not None and v != ""}}
    errori: list[str] = []
    avvisi: list[str] = []

    sesso = str(p["sesso"]).upper()[:1]
    if sesso not in ("M", "F"):
        errori.append("sesso: usa M o F")
    p["sesso"] = sesso

    p["eta"] = _num(p["eta"], "eta", 14, 90, errori, intero=True)
    p["altezza_cm"] = _num(p["altezza_cm"], "altezza_cm", 120, 230, errori)
    p["peso_kg"] = _num(p["peso_kg"], "peso_kg", 35, 250, errori)
    p["giorni"] = _num(p["giorni"], "giorni", 2, 6, errori, intero=True)
    p["durata_seduta_min"] = _num(p["durata_seduta_min"], "durata_seduta_min", 30, 150, errori, intero=True)

    if p["stile_vita"] not in ("sedentario", "attivo"):
        errori.append("stile_vita: usa 'sedentario' o 'attivo'")

    esp = p["esperienza"]
    if isinstance(esp, int) or (isinstance(esp, str) and esp.isdigit()):
        livello = int(esp)
    else:
        livello = LIVELLO_DA_NOME.get(str(esp).lower())
    if livello not in LIVELLI:
        errori.append(f"esperienza: usa uno tra {list(LIVELLO_DA_NOME)}")
        livello = 1
    p["esperienza"] = LIVELLI[livello]

    if p["obiettivo"] not in OBIETTIVI:
        errori.append(f"obiettivo: usa uno tra {list(OBIETTIVI)}")
    if p["metodologia"] != "auto" and p["metodologia"] not in SPLIT:
        errori.append(f"metodologia: usa 'auto' o uno tra {list(SPLIT)}")
    if p["modello_progressione"] != "auto" and p["modello_progressione"] not in MODELLI_PROGRESSIONE:
        errori.append(f"modello_progressione: usa 'auto' o uno tra {list(MODELLI_PROGRESSIONE)}")

    sport = p.get("sport") or []
    if isinstance(sport, str):
        sport = [s.strip() for s in sport.split(",") if s.strip()]
    ignoti = [s for s in sport if s not in SPORT]
    if ignoti:
        errori.append(f"sport non riconosciuti: {ignoti}. Valori ammessi: {list(SPORT)}")
    p["sport"] = [s for s in dict.fromkeys(sport) if s in SPORT]
    if p.get("focus_sport") in (None, ""):
        p["focus_sport"] = "bilanciato"
    if p["focus_sport"] not in FOCUS_SPORT:
        errori.append(f"focus_sport: usa uno tra {list(FOCUS_SPORT)}")

    infortuni = p.get("infortuni") or []
    if isinstance(infortuni, str):
        infortuni = [x.strip() for x in infortuni.split(",") if x.strip()]
    ignoti = [x for x in infortuni if x not in INFORTUNI]
    if ignoti:
        errori.append(f"infortuni non riconosciuti: {ignoti}. Valori ammessi: {list(INFORTUNI)}")
    p["infortuni"] = [x for x in dict.fromkeys(infortuni) if x in INFORTUNI]

    zone = p.get("zone_prioritarie") or []
    if isinstance(zone, str):
        zone = [z.strip() for z in zone.split(",") if z.strip()]
    ignote = [z for z in zone if z not in ZONE]
    if ignote:
        errori.append(f"zone_prioritarie non riconosciute: {ignote}. Valori ammessi: {list(ZONE)}")
    p["zone_prioritarie"] = [z for z in dict.fromkeys(zone) if z in ZONE]
    if p["intensita_enfasi"] not in ("moderata", "forte"):
        errori.append("intensita_enfasi: usa 'moderata' o 'forte'")

    esclusi = p.get("esercizi_esclusi") or []
    p["esercizi_esclusi"] = list(dict.fromkeys(esclusi))

    if errori:
        raise ProfileError(errori)

    # ---- derivati -----------------------------------------------------------
    d: dict = {}
    d["livello"] = livello
    bmi = p["peso_kg"] / (p["altezza_cm"] / 100) ** 2
    d["bmi"] = round(bmi, 1)
    if bmi >= 30:
        avvisi.append(
            f"BMI {d['bmi']}: privilegio macchine ed esercizi a basso impatto; affianca attività aerobica e, se serve, un parere medico."
        )
    if p["eta"] < 18:
        avvisi.append("Età sotto i 18 anni: il programma va seguito con un istruttore; enfasi muscolare disattivata [ENF 5.4].")
    if p["eta"] >= 60:
        avvisi.append("Da 60 anni: RIR minimo 2, frequenza ≥ 2 per muscolo e niente esercizi ad alta complessità tecnica [ENF 5.4].")

    # Giorni effettivi di pesi [MET 6.1.4]
    gmax = GIORNI_MAX_PER_LIVELLO[livello]
    d["giorni_pesi"] = min(p["giorni"], gmax)
    if p["giorni"] > gmax:
        avvisi.append(
            f"Con livello {LIVELLI[livello]} si consigliano al massimo {gmax} sedute di pesi: "
            f"i {p['giorni'] - gmax} giorni in più sono per cardio, mobilità o sport."
        )

    # Zone prioritarie: limiti [ENF 3.1]
    zone = p["zone_prioritarie"]
    if p["eta"] < 18:
        zone = []
    if livello == 1:
        zmax, gmax_z = 1, 1
    elif d["giorni_pesi"] <= 2 or p["durata_seduta_min"] <= 45:
        zmax, gmax_z = 1, 1
    elif d["giorni_pesi"] <= 4:
        zmax, gmax_z = 2, 1
    else:
        zmax, gmax_z = 3, 1
    accettate, in_coda, grandi = [], [], 0
    for z in zone:
        if len(accettate) >= zmax or (z in ZONE_GRANDI and grandi >= gmax_z):
            in_coda.append(z)
            continue
        accettate.append(z)
        grandi += z in ZONE_GRANDI
    if in_coda:
        avvisi.append(
            f"Zone prioritarie in coda per il prossimo ciclo: {', '.join(in_coda)} "
            f"(con questo profilo massimo {zmax} zona/e, di cui {gmax_z} grande) [ENF 3.1]."
        )
    d["zone_attive"] = accettate
    d["zone_in_coda"] = in_coda
    intensita = p["intensita_enfasi"]
    if livello == 1 and intensita == "forte":
        intensita = "moderata"
        avvisi.append("Il principiante usa solo l'enfasi moderata [ENF 3.1].")
    if p["obiettivo"] in ("ricomposizione",) and intensita == "forte":
        intensita = "moderata"
    d["intensita_enfasi"] = intensita

    # Modello di progressione [MET 6.2, GEN 5]
    if p["modello_progressione"] != "auto":
        d["modello_progressione"] = p["modello_progressione"]
    elif livello == 1:
        d["modello_progressione"] = "lineare"
    elif livello == 2:
        d["modello_progressione"] = "doppia"
    else:
        d["modello_progressione"] = "rir"

    p["derivati"] = d
    return p, avvisi
