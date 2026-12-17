"""Costruisce il database esercizi "curato" a partire dal database completo.

Il database originale (data/raw/database_esercizi.json) contiene 351 esercizi,
molti dei quali di nicchia (TRX, kettlebell avanzati, calisthenics, olimpici).
Per il generatore teniamo solo gli esercizi che si vedono davvero in una
palestra commerciale, ciascuno con un peso di popolarità 1-10 che il motore usa
come probabilità di occorrenza (più è alto, più spesso viene scelto).

Uso:
    python backend/scripts/build_curated_db.py

Scrive data/esercizi.json. Per aggiungere o togliere un esercizio basta
modificare il dizionario POPOLARITA qui sotto e rilanciare lo script.
"""

from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw" / "database_esercizi.json"
OUT = ROOT / "data" / "esercizi.json"

# id esercizio -> popolarità (1 = raro, 10 = lo fanno quasi tutti).
# Valori assegnati a giudizio, pensando a una palestra commerciale tipica.
POPOLARITA: dict[str, int] = {
    # --- squat ---
    "leg_press": 10,
    "back_squat_high_bar": 10,
    "goblet_squat_dumbbell": 8,
    "hack_squat": 8,
    "smith_machine_squat": 7,
    "front_squat": 5,
    "bodyweight_squat": 4,
    "back_squat_low_bar": 4,
    "pendulum_squat": 4,
    "belt_squat": 3,
    "heels_elevated_goblet_squat": 4,
    # --- hinge ---
    "barbell_romanian_deadlift": 9,
    "conventional_deadlift": 9,
    "barbell_hip_thrust": 9,
    "dumbbell_romanian_deadlift": 8,
    "hip_thrust_machine": 7,
    "back_extension_45": 7,
    "glute_bridge": 5,
    "trap_bar_deadlift": 5,
    "sumo_deadlift": 4,
    "kettlebell_swing": 4,
    "cable_pull_through": 3,
    # --- lunge ---
    "bulgarian_split_squat_dumbbell": 9,
    "dumbbell_walking_lunge": 8,
    "dumbbell_reverse_lunge": 7,
    "dumbbell_step_up": 6,
    "dumbbell_split_squat": 6,
    "reverse_lunge_bodyweight": 5,
    "split_squat_bodyweight": 5,
    "smith_bulgarian_split_squat": 4,
    # --- push orizzontale ---
    "barbell_bench_press": 10,
    "dumbbell_bench_press": 9,
    "incline_dumbbell_press": 9,
    "chest_press_machine": 8,
    "incline_barbell_bench_press": 8,
    "push_up": 7,
    "smith_bench_press": 6,
    "close_grip_bench_press": 4,
    "decline_bench_press": 3,
    "knee_push_up": 3,
    # --- push verticale ---
    "seated_dumbbell_shoulder_press": 9,
    "barbell_overhead_press": 8,
    "shoulder_press_machine": 8,
    "parallel_bar_dip": 6,
    "standing_dumbbell_shoulder_press": 6,
    "arnold_press": 6,
    "smith_shoulder_press": 5,
    "assisted_dip_machine": 4,
    # --- pull orizzontale ---
    "seated_cable_row": 10,
    "one_arm_dumbbell_row": 9,
    "barbell_bent_over_row": 8,
    "machine_row": 8,
    "t_bar_row": 6,
    "chest_supported_dumbbell_row": 6,
    "dumbbell_bent_over_row": 5,
    "single_arm_cable_row": 5,
    "inverted_row": 3,
    # --- pull verticale ---
    "lat_pulldown": 10,
    "pull_up": 8,
    "close_grip_lat_pulldown": 7,
    "assisted_pull_up_machine": 7,
    "chin_up": 7,
    "machine_pulldown": 5,
    "neutral_grip_pull_up": 5,
    "weighted_pull_up": 3,
    # --- carry ---
    "farmer_carry_dumbbell": 6,
    "suitcase_carry_dumbbell": 4,
    # --- rotation ---
    "cable_woodchop": 6,
    "russian_twist_bodyweight": 5,
    # --- anti_rotation ---
    "cable_pallof_press": 7,
    "bird_dog": 5,
    "half_kneeling_pallof_press": 4,
    # --- anti_extension ---
    "front_plank": 9,
    "dead_bug": 7,
    "ab_wheel_rollout_kneeling": 6,
    "hollow_body_hold": 4,
    # --- anti_lateral_flexion ---
    "side_plank": 8,
    "side_plank_knees": 4,
    "dumbbell_suitcase_hold": 4,
    "short_lever_copenhagen_plank": 3,
    # --- isolamento: quadricipiti ---
    "leg_extension": 10,
    "single_leg_extension": 4,
    # --- isolamento: femorali ---
    "lying_leg_curl": 9,
    "seated_leg_curl": 9,
    "nordic_curl": 3,
    # --- isolamento: glutei ---
    "hip_abduction_machine": 8,
    "cable_glute_kickback": 7,
    "glute_kickback_machine": 5,
    "cable_hip_abduction": 4,
    # --- isolamento: adduttori ---
    "hip_adduction_machine": 7,
    # --- isolamento: polpacci ---
    "standing_calf_raise_machine": 9,
    "seated_calf_raise_machine": 8,
    "leg_press_calf_raise": 7,
    # --- isolamento: pettorali ---
    "pec_deck": 9,
    "cable_crossover": 9,
    "dumbbell_fly": 7,
    "low_to_high_cable_fly": 5,
    # --- isolamento: deltoidi laterali ---
    "dumbbell_lateral_raise": 10,
    "cable_lateral_raise": 8,
    "lateral_raise_machine": 7,
    # --- isolamento: deltoidi posteriori ---
    "face_pull": 9,
    "reverse_pec_deck": 9,
    "rear_delt_dumbbell_fly": 7,
    "cable_rear_delt_fly": 5,
    # --- isolamento: deltoidi anteriori ---
    "dumbbell_front_raise": 4,
    # --- isolamento: dorsali ---
    "straight_arm_pulldown": 7,
    "dumbbell_pullover": 5,
    # --- isolamento: trapezio ---
    "dumbbell_shrug": 6,
    "barbell_shrug": 5,
    # --- isolamento: bicipiti ---
    "dumbbell_curl": 10,
    "barbell_curl": 9,
    "hammer_curl": 9,
    "cable_curl": 7,
    "preacher_curl_machine": 7,
    "incline_dumbbell_curl": 6,
    # --- isolamento: tricipiti ---
    "cable_pushdown": 10,
    "overhead_cable_extension": 8,
    "skull_crusher": 7,
    "overhead_dumbbell_extension": 7,
    "tricep_extension_machine": 5,
    # --- isolamento: addome ---
    "crunch": 8,
    "cable_crunch": 7,
    "hanging_knee_raise": 7,
    "ab_crunch_machine": 6,
    "hanging_leg_raise": 5,
    # --- prevenzione e alternative per chi ha un infortunio ---
    # popolarità bassa: escono soprattutto quando un infortunio o il focus
    # "prevenzione" di uno sport li mette tra i bonus.
    "half_kneeling_landmine_press": 3,
    "barbell_box_squat": 3,
    "single_leg_press": 3,
    "single_leg_rdl_dumbbell": 4,
    "single_leg_glute_bridge": 3,
    "side_lying_hip_abduction": 3,
    "dumbbell_single_leg_calf_raise": 3,
    "spanish_squat": 2,
    "prone_y_raise": 2,
    "band_pull_apart": 2,
    "dumbbell_wrist_curl": 3,
    "reverse_wrist_curl_dumbbell": 3,
}

# Esercizi che mancano nel database originale ma servono per la prevenzione.
EXTRA: list[dict] = [
    {
        "id": "cable_external_rotation",
        "nome": "Rotazione esterna al cavo",
        "schema": "isolamento",
        "distretto": "spalle_posteriori",
        "tipo": "isolamento",
        "muscoli_primari": ["cuffia_rotatori"],
        "muscoli_secondari": ["deltoide_posteriore"],
        "attrezzatura": ["cavi"],
        "livello": 1,
        "complessita_tecnica": "bassa",
        "carico_assiale_colonna": "basso",
        "unilaterale": True,
        "range_ripetizioni_consigliato": {"min": 12, "max": 20, "unita": "ripetizioni"},
        "recupero_consigliato": {"min_sec": 30, "max_sec": 60},
        "cue_tecnici": [
            "Gomito al fianco a 90°, un asciugamano arrotolato tra gomito e busto",
            "Ruota l'avambraccio verso l'esterno senza staccare il gomito, lento in discesa",
        ],
        "controindicazioni": ["Carico leggero: è un esercizio di controllo, non di forza massima"],
        "popolarita": 3,
        "alternative": ["face_pull", "prone_y_raise", "band_pull_apart"],
    },
]

CAMPI = [
    "id",
    "schema",
    "distretto",
    "tipo",
    "muscoli_primari",
    "muscoli_secondari",
    "attrezzatura",
    "livello",
    "complessita_tecnica",
    "carico_assiale_colonna",
    "unilaterale",
    "range_ripetizioni_consigliato",
    "recupero_consigliato",
    "cue_tecnici",
    "controindicazioni",
]


def build() -> dict:
    raw = json.loads(RAW.read_text(encoding="utf-8"))
    by_id = {e["id"]: e for lista in raw["esercizi"].values() for e in lista}
    mancanti = sorted(set(POPOLARITA) - set(by_id))
    if mancanti:
        raise SystemExit(f"Id non presenti nel database originale: {mancanti}")

    esercizi = []
    for eid, pop in POPOLARITA.items():
        src = by_id[eid]
        e = {k: src.get(k) for k in CAMPI}
        e["nome"] = src["nome_it"]
        e["popolarita"] = pop
        # alternative: solo quelle rimaste nel database curato
        e["alternative"] = [a for a in src.get("alternative", []) if a in POPOLARITA]
        esercizi.append(e)

    ids = set(POPOLARITA)
    for extra in EXTRA:
        e = {k: extra.get(k) for k in CAMPI}
        e["nome"] = extra["nome"]
        e["popolarita"] = extra["popolarita"]
        e["alternative"] = [a for a in extra["alternative"] if a in ids]
        esercizi.append(e)
    extra_ids = {x["id"] for x in EXTRA}
    for e in esercizi:
        # le alternative possono puntare anche agli esercizi extra
        for x in EXTRA:
            if e["id"] in x["alternative"] and x["id"] not in e["alternative"]:
                e["alternative"].append(x["id"])
    assert not (extra_ids & ids), "un esercizio EXTRA è già nel database originale"

    esercizi.sort(key=lambda e: (e["schema"], e.get("distretto") or "", -e["popolarita"]))
    return {
        "meta": {
            "versione": "1.0-curato",
            "origine": "data/raw/database_esercizi.json",
            "totale_originale": len(by_id),
            "totale_esercizi": len(esercizi),
            "nota": "Sottoinsieme degli esercizi più comuni in palestra; popolarita 1-10 = peso di scelta.",
        },
        "esercizi": esercizi,
    }


MOBILITA_OUT = ROOT / "data" / "mobilita.json"
# esercizi di riscaldamento, mobilità e defaticamento che non si usano:
# attrezzi poco diffusi o movimenti che in sala pesi si vedono di rado
MOBILITA_ESCLUSI = {"kettlebell_halo", "bear_crawl"}
# come si esegue ogni movimento (testo curato a mano, al massimo 300 caratteri)
MOBILITA_DESCRIZIONI = ROOT / "data" / "mobilita_descrizioni.json"


def build_mobilita() -> dict:
    """Catalogo per riscaldamento, mobilità e defaticamento (preparazione delle sedute)."""
    raw = json.loads(RAW.read_text(encoding="utf-8"))
    descrizioni = json.loads(MOBILITA_DESCRIZIONI.read_text(encoding="utf-8"))
    out = []
    for m in raw["mobilita_riscaldamento"]:
        if m["id"] in MOBILITA_ESCLUSI:
            continue
        out.append(
            {
                "id": m["id"],
                "nome": m["nome_it"],
                "categoria": m["categoria"],
                "zona": m["zona"],
                "fase": m["fase"],
                "schemi_collegati": m["schemi_collegati"],
                "attrezzatura": m["attrezzatura"],
                "dosaggio": m["dosaggio"],
                "cue_tecnici": m.get("cue_tecnici", []),
                "descrizione": descrizioni[m["id"]],
            }
        )
    return {"meta": {"origine": "data/raw/database_esercizi.json (mobilita_riscaldamento)", "totale": len(out)}, "mobilita": out}


if __name__ == "__main__":
    db = build()
    OUT.write_text(json.dumps(db, ensure_ascii=False, indent=1), encoding="utf-8")
    mob = build_mobilita()
    MOBILITA_OUT.write_text(json.dumps(mob, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"Scritti {mob['meta']['totale']} esercizi di riscaldamento e mobilità in {MOBILITA_OUT}")
    print(f"Scritti {db['meta']['totale_esercizi']} esercizi su {db['meta']['totale_originale']} in {OUT}")
