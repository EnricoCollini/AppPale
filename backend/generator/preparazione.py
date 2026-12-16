"""Riscaldamento, mobilità e defaticamento di ogni seduta (parte informativa).

Non entra nel volume, nelle serie né nel tonnellaggio: è una guida opzionale
costruita sugli esercizi del giorno, sugli infortuni e sull'età.

Scelte, con le evidenze di riferimento:
- riscaldamento generale 5-10 minuti a intensità bassa-moderata: alza la
  temperatura muscolare e migliora la prestazione (Fradkin 2010, McGowan 2015);
- riscaldamento specifico: mobilità dinamica e attivazione per i distretti del
  giorno, poi serie di avvicinamento sul primo fondamentale (Ribeiro 2014,
  Barroso 2013). Niente stretching statico lungo prima dei pesi: oltre i 60 s
  per muscolo riduce un po' la forza (Behm 2016);
- mobilità e stretching statico a fine seduta o in sedute a parte: migliorano
  l'ampiezza di movimento nel tempo, non prevengono i DOMS (Afonso 2021);
- defaticamento facoltativo: non accelera il recupero né riduce i DOMS
  (Van Hooren e Peake 2018), serve a tornare calmi.
"""

from __future__ import annotations

import json
import random
from functools import lru_cache
from pathlib import Path

PATH = Path(__file__).resolve().parents[1] / "data" / "mobilita.json"

# zona corporea dei movimenti di mobilità per ogni schema di forza
ZONE_SCHEMA = {
    "squat": ["anca", "caviglia"],
    "lunge": ["anca", "caviglia"],
    "hinge": ["anca", "colonna_lombare"],
    "push_orizzontale": ["spalla", "colonna_toracica"],
    "push_verticale": ["spalla", "colonna_toracica"],
    "pull_orizzontale": ["spalla", "colonna_toracica"],
    "pull_verticale": ["spalla", "colonna_toracica"],
}
DISTRETTO_ZONA = {
    "quadricipiti": "anca",
    "femorali": "anca",
    "glutei": "anca",
    "adduttori": "anca",
    "polpacci": "caviglia",
    "pettorali": "spalla",
    "dorsali": "spalla",
    "spalle_laterali": "spalla",
    "spalle_posteriori": "spalla",
    "spalle_anteriori": "spalla",
    "avambracci": "polso",
}
ZONA_INFORTUNIO = {
    "lombare": "colonna_lombare",
    "spalla": "spalla",
    "ginocchio": "anca",  # per il ginocchio si lavora su glutei e anca
    "polso": "polso",
    "anca": "anca",
    "cervicale": "collo",
    "caviglia": "caviglia",
    "gomito": "spalla",
}
# esclusi per tutti: lo sleeper stretch forzato irrita spesso la spalla
ESCLUSI_SEMPRE = {"sleeper_stretch"}
# movimenti da evitare con un infortunio
EVITA = {
    "lombare": {"banded_good_morning", "jumping_jacks", "high_knees", "rowing_easy"},
    "spalla": {"band_pass_through", "sleeper_stretch", "inchworm"},
    "ginocchio": {"deep_squat_hold", "frog_stretch", "jumping_jacks", "high_knees", "standing_quad_stretch"},
    "polso": {"inchworm", "scapular_push_up", "cat_cow", "thread_the_needle", "wrist_mobility_quadruped"},
    "anca": {"deep_squat_hold", "frog_stretch", "pigeon_stretch", "hip_90_90"},
    "cervicale": {"foam_roller_thoracic_extension"},
    "caviglia": {"jumping_jacks", "high_knees", "banded_ankle_distraction"},
    "gomito": {"scapular_push_up", "inchworm"},
}
# movimenti utili in più con un infortunio (attivazione e controllo)
UTILI = {
    "lombare": ["cat_cow", "dead_bug_activation", "glute_bridge_hold"],
    "spalla": ["band_external_rotation", "wall_slides", "scapular_push_up"],
    "ginocchio": ["glute_bridge_hold", "band_monster_walk", "ankle_wall_rock"],
    "polso": ["wrist_mobility_quadruped"],
    "anca": ["glute_bridge_hold", "band_monster_walk"],
    "cervicale": ["neck_cars", "wall_slides"],
    "caviglia": ["ankle_circles", "ankle_wall_rock"],
    "gomito": ["band_external_rotation"],
}
# percentuale del carico di lavoro e ripetizioni delle serie di avvicinamento
AVVICINAMENTO = {
    1: [(50, 8), (75, 4)],
    2: [(40, 8), (60, 5), (80, 3)],
    3: [(40, 8), (60, 5), (75, 3), (85, 1)],
    4: [(40, 8), (55, 5), (70, 3), (80, 2), (90, 1)],
}


@lru_cache(maxsize=1)
def catalogo() -> dict[str, dict]:
    data = json.loads(PATH.read_text(encoding="utf-8"))
    return {m["id"]: m for m in data["mobilita"]}


def dosaggio_testo(m: dict) -> str:
    d = m["dosaggio"]
    unita = {"ripetizioni": "rip.", "secondi": "s", "minuti": "min", "metri": "m"}.get(d["unita"], d["unita"])
    rng = f"{d['min']}-{d['max']}" if d["max"] != d["min"] else f"{d['min']}"
    per_lato = " per lato" if m["zona"] in ("anca", "caviglia", "spalla") and d["unita"] in ("ripetizioni", "secondi") and m["categoria"] == "stretching_statico" else ""
    return f"{d['serie']}×{rng} {unita}{per_lato}" if d["serie"] > 1 else f"{rng} {unita}{per_lato}"


def _voce(m: dict, motivo: str) -> dict:
    return {
        "id": m["id"],
        "nome": m["nome"],
        "dosaggio": dosaggio_testo(m),
        "zona": m["zona"],
        "cue": (m.get("cue_tecnici") or [None])[0],
        "motivo": motivo,
        "descrizione": m.get("descrizione"),
    }


def _zone_seduta(esercizi: list[dict]) -> dict[str, float]:
    """Peso di ogni zona corporea nella seduta, in base a schemi e serie."""
    zone: dict[str, float] = {}
    for ex in esercizi:
        n = ex["settimane"][0]["serie"] if ex.get("settimane") else 3
        peso = n * (2.0 if ex.get("ruolo") == "principale" else 1.0)
        for z in ZONE_SCHEMA.get(ex["schema"], []):
            zone[z] = zone.get(z, 0) + peso
        z = DISTRETTO_ZONA.get(ex.get("distretto") or "")
        if z:
            zone[z] = zone.get(z, 0) + peso * 0.5
    return zone


def _scegli(cand: list[dict], zone: dict[str, float], schemi: set[str], n: int, rng: random.Random, preferiti: list[str]) -> list[dict]:
    """Scelta golosa: punteggio per zona e schemi, una sola voce per zona finché possibile.
    Le voci per gli infortuni (preferiti) passano davanti, ma al massimo 2."""
    preferiti = preferiti[:2]
    rumore = {m["id"]: rng.random() for m in cand}

    def punteggio(m):
        s = zone.get(m["zona"], 0) + 2 * len(schemi & set(m["schemi_collegati"]))
        if m["id"] in preferiti:
            s += 50
        return s + rumore[m["id"]]

    scelti: list[dict] = []
    zone_usate: set[str] = set()
    restanti = sorted(cand, key=punteggio, reverse=True)
    for m in restanti:
        if len(scelti) >= n:
            break
        if punteggio(m) < 1 and m["id"] not in preferiti:
            continue
        if m["zona"] in zone_usate and m["id"] not in preferiti:
            continue
        scelti.append(m)
        zone_usate.add(m["zona"])
    for m in restanti:  # se le zone diverse non bastano, si completa
        if len(scelti) >= n:
            break
        if m not in scelti and punteggio(m) >= 1:
            scelti.append(m)
    return scelti


def prepara_seduta(seduta: dict, profilo: dict, seed: int) -> dict:
    cat = catalogo()
    rng = random.Random(seed)
    infortuni = profilo.get("infortuni") or []
    evita = set(ESCLUSI_SEMPRE).union(*(EVITA.get(i, set()) for i in infortuni))
    esercizi = seduta["esercizi"]
    zone = _zone_seduta(esercizi)
    # per ogni infortunio: due movimenti se la zona lavora oggi, altrimenti uno
    preferiti = []
    for i in infortuni:
        utili = [x for x in UTILI.get(i, []) if x not in evita]
        quanti = 2 if zone.get(ZONA_INFORTUNIO.get(i, ""), 0) > 0 else 1
        preferiti += utili[:quanti]
    zone_allenate = {z for z, v in zone.items() if v > 0}
    for i in infortuni:
        z = ZONA_INFORTUNIO.get(i)
        if z:
            zone[z] = zone.get(z, 0) + 1
    schemi = {ex["schema"] for ex in esercizi}
    gambe = any(s in schemi for s in ("squat", "lunge", "hinge"))
    eta = profilo.get("eta", 30)
    sedentario = profilo.get("stile_vita") == "sedentario"

    # 1. riscaldamento generale: cardio leggero
    ordine = ["cyclette_easy", "treadmill_incline_walk", "rowing_easy"] if gambe else ["rowing_easy", "cyclette_easy", "treadmill_incline_walk"]
    cardio_id = [c for c in ordine if c in cat and c not in evita]
    cardio = [cat[c]["nome"] for c in cardio_id]
    minuti = "8-10" if eta >= 50 or sedentario else "5-8"
    generale = {
        "minuti": minuti,
        "opzioni": cardio + ["Ellittica"],
        # id dei movimenti (animazione e descrizione), null dove non c'è: stessa lunghezza di opzioni
        "opzioni_id": cardio_id + [None],
        "intensita": "leggera: respiri più forte ma riesci a parlare (RPE 3-4 su 10)",
        "perche": "Alza la temperatura dei muscoli e prepara cuore e articolazioni.",
    }

    # 2. riscaldamento specifico: mobilità dinamica e attivazione per i distretti del giorno
    dinamici = [
        m
        for m in cat.values()
        if "riscaldamento" in m["fase"]
        and m["categoria"] in ("mobilita_dinamica", "attivazione")
        and m["id"] not in evita
    ]
    n_spec = 4 if len(zone) >= 3 else 3
    specifico = [
        _voce(m, "per l'infortunio indicato" if m["id"] in preferiti else f"prepara: {m['zona'].replace('_', ' ')}")
        for m in _scegli(dinamici, zone, schemi, n_spec, rng, preferiti)
    ]

    # 3. serie di avvicinamento sui fondamentali con carico
    livello = int(profilo.get("derivati", {}).get("livello") or 2)
    principali = [ex for ex in esercizi if ex.get("ruolo") == "principale" and any(w.get("carico_kg") for w in ex.get("settimane", []))]
    avvicinamento = None
    if principali:
        primo = principali[0]
        pesante = set(primo["esercizio"].get("attrezzatura", [])) & {"bilanciere", "trap_bar", "multipower"}
        # con bilanciere più serie di avvicinamento; con manubri e macchine ne bastano due
        schema = AVVICINAMENTO.get(livello, AVVICINAMENTO[2]) if pesante else AVVICINAMENTO[1]
        avvicinamento = {
            "slot_id": primo["slot_id"],
            "esercizio": primo["esercizio"]["nome"],
            "schema": [{"percentuale": p, "ripetizioni": r} for p, r in schema],
            "altri_esercizi": [ex["slot_id"] for ex in principali[1:]],
            "nota": "Recupero breve (30-60 s) tra le serie di avvicinamento, senza arrivare alla fatica. "
            "Prima degli altri fondamentali bastano 1-2 serie leggere.",
        }
    elif esercizi:
        # nessun fondamentale con carico (es. trazioni a corpo libero): serie facili del primo esercizio
        primo = next((ex for ex in esercizi if ex.get("ruolo") == "principale"), esercizi[0])
        avvicinamento = {
            "slot_id": primo["slot_id"],
            "esercizio": primo["esercizio"]["nome"],
            "schema": [],
            "altri_esercizi": [],
            "nota": "1-2 serie facili del primo esercizio (versione assistita o con poco carico, 6-8 ripetizioni) prima delle serie allenanti.",
        }

    # 4. mobilità e stretching a fine seduta (facoltativi)
    finali = [
        m
        for m in cat.values()
        if "defaticamento" in m["fase"] and m["categoria"] in ("stretching_statico", "mobilita_dinamica") and m["id"] not in evita
    ]
    finali = [m for m in finali if m["zona"] in zone_allenate or m["zona"] in {ZONA_INFORTUNIO.get(i) for i in infortuni}]
    mobilita = [
        _voce(m, f"{m['zona'].replace('_', ' ')}: lavorata oggi" if m["zona"] in zone_allenate else "per l'infortunio indicato")
        for m in _scegli(finali, zone, schemi, 3, rng, [])
    ]

    return {
        "riscaldamento_generale": generale,
        "riscaldamento_specifico": specifico,
        "serie_avvicinamento": avvicinamento,
        "mobilita_finale": {
            "esercizi": mobilita,
            "nota": "Facoltativa. Lo stretching statico a fine seduta (o in una seduta a parte, 2-3 volte a settimana) "
            "migliora la mobilità nel tempo; non previene i dolori muscolari del giorno dopo. Allunga senza dolore.",
        },
        "defaticamento": {
            "minuti": "5",
            "attivita": "camminata lenta sul tapis roulant o cyclette senza resistenza",
            "nota": "Facoltativo: aiuta a tornare calmi, ma non accelera il recupero né riduce i dolori muscolari.",
        },
    }


def aggiungi(piano: dict) -> None:
    """Aggiunge (o rigenera) la preparazione di ogni seduta del piano."""
    seed = int((piano.get("generazione") or {}).get("seed") or 0)
    profilo = dict(piano.get("profilo") or {})
    for b in piano.get("blocchi", []):
        for i, s in enumerate(b["sedute"]):
            s["preparazione"] = prepara_seduta(s, profilo, seed * 31 + b["indice"] * 7 + i)
