"""Costanti e tabelle del generatore.

Ogni tabella riporta la sezione dei documenti di specifica da cui deriva:
- [MET]  Metodologie di allenamento in palestra (base di conoscenza)
- [GEN]  Specifica tecnica - Generatore di programmi di allenamento
- [ENF]  Specifica tecnica - enfasi su zone muscolari prioritarie
I numeri marcati [P] sono scelte progettuali da tarare sui dati reali.
"""

from __future__ import annotations

# ---------------------------------------------------------------------------
# Livelli [GEN 0.2]
# ---------------------------------------------------------------------------
LIVELLI = {
    1: "principiante",  # < 6 mesi
    2: "novizio",  # 6-18 mesi
    3: "intermedio",  # 1,5-4 anni
    4: "avanzato",  # > 4 anni
}
LIVELLO_DA_NOME = {v: k for k, v in LIVELLI.items()}

# Giorni massimi di pesi per livello [MET 6.1.4]; i giorni in eccesso diventano
# condizionamento/mobilità/sport.
GIORNI_MAX_PER_LIVELLO = {1: 4, 2: 5, 3: 6, 4: 6}

# ---------------------------------------------------------------------------
# Gruppi muscolari per il conteggio del volume
# ---------------------------------------------------------------------------
# Gruppi "principali": hanno un target settimanale e vengono bilanciati.
GRUPPI_PRINCIPALI = [
    "pettorali",
    "dorsali",
    "deltoidi_laterali",
    "deltoidi_posteriori",
    "bicipiti",
    "tricipiti",
    "quadricipiti",
    "glutei",
    "femorali",
    "polpacci",
    "addome",
]
# Gruppi informativi: mostrati nell'analisi ma senza target.
GRUPPI_INFO = ["deltoidi_anteriori", "trapezio", "erettori", "adduttori", "avambracci"]

ETICHETTE_GRUPPI = {
    "pettorali": "Pettorali",
    "dorsali": "Dorsali / schiena",
    "deltoidi_laterali": "Deltoidi laterali",
    "deltoidi_posteriori": "Deltoidi posteriori",
    "deltoidi_anteriori": "Deltoidi anteriori",
    "bicipiti": "Bicipiti",
    "tricipiti": "Tricipiti",
    "quadricipiti": "Quadricipiti",
    "glutei": "Glutei",
    "femorali": "Femorali",
    "polpacci": "Polpacci",
    "addome": "Addome / core",
    "trapezio": "Trapezio",
    "erettori": "Erettori spinali",
    "adduttori": "Adduttori",
    "avambracci": "Avambracci",
}

# muscolo del database -> gruppo di analisi
MUSCOLO_A_GRUPPO = {
    "pettorali": "pettorali",
    "pettorale_alto": "pettorali",
    "gran_dorsale": "dorsali",
    "romboidi": "dorsali",
    "trapezio_medio_inferiore": "dorsali",
    "trapezio": "trapezio",
    "deltoide_anteriore": "deltoidi_anteriori",
    "deltoide_laterale": "deltoidi_laterali",
    "deltoide_posteriore": "deltoidi_posteriori",
    "bicipiti": "bicipiti",
    "brachiale": "bicipiti",
    "brachioradiale": "avambracci",
    "avambracci": "avambracci",
    "tricipiti": "tricipiti",
    "quadricipiti": "quadricipiti",
    "grande_gluteo": "glutei",
    "medio_gluteo": "glutei",
    "abduttori": "glutei",
    "ischiocrurali": "femorali",
    "polpacci": "polpacci",
    "adduttori": "adduttori",
    "erettori_spinali": "erettori",
    "retto_addome": "addome",
    "obliqui": "addome",
    "trasverso_addome": "addome",
    "quadrato_lombi": "addome",
    "core": "addome",
}
# Muscoli piccoli che nei multiarticolari contano 0,5 anche se il database li
# segna come primari, a meno che non siano il primo muscolo elencato [P].
# Motivo: [GEN 2.4] e [ENF 4.4 Braccia] - push e pull danno già molto volume
# indiretto a braccia e deltoide anteriore.
MUSCOLI_SINERGICI = {"bicipiti", "tricipiti", "deltoidi_anteriori"}

SCHEMI_CORE = {"anti_extension", "anti_rotation", "anti_lateral_flexion", "rotation", "carry"}
SCHEMI_PRINCIPALI = [
    "squat",
    "hinge",
    "push_orizzontale",
    "push_verticale",
    "pull_orizzontale",
    "pull_verticale",
]

# gruppo -> distretto di isolamento del database
GRUPPO_A_DISTRETTO = {
    "pettorali": "pettorali",
    "dorsali": "dorsali",
    "deltoidi_laterali": "spalle_laterali",
    "deltoidi_posteriori": "spalle_posteriori",
    "deltoidi_anteriori": "spalle_anteriori",
    "bicipiti": "bicipiti",
    "tricipiti": "tricipiti",
    "quadricipiti": "quadricipiti",
    "glutei": "glutei",
    "femorali": "femorali",
    "polpacci": "polpacci",
    "addome": "addome",
    "trapezio": "trapezio",
    "adduttori": "adduttori",
}
GRUPPI_SUPERIORI = {
    "pettorali",
    "dorsali",
    "deltoidi_laterali",
    "deltoidi_posteriori",
    "deltoidi_anteriori",
    "bicipiti",
    "tricipiti",
    "trapezio",
}
GRUPPI_INFERIORI = {"quadricipiti", "glutei", "femorali", "polpacci", "adduttori"}

# ---------------------------------------------------------------------------
# Volume settimanale in serie frazionarie [GEN 2.4]
# ---------------------------------------------------------------------------
VOLUME = {
    1: {"mev": 6, "mav": (8, 10), "mrv": 12, "inc": 0},
    2: {"mev": 8, "mav": (10, 14), "mrv": 16, "inc": 1},
    3: {"mev": 10, "mav": (12, 18), "mrv": 20, "inc": 1},
    4: {"mev": 10, "mav": (14, 20), "mrv": 22, "inc": 1},
}
# Muscoli che ricevono molto volume indiretto: MEV ridotto di 2 [GEN 2.4]
GRUPPI_MEV_RIDOTTO = {"bicipiti", "tricipiti", "deltoidi_posteriori"}
# Addome: il core si allena con schemi anti-movimento, target più basso [GEN 2.4, ENF 4.4]
VOLUME_ADDOME = {1: 4, 2: 5, 3: 6, 4: 6}

# Target prioritari [ENF 2.1]: (moderata, forte, tetto). Il novizio sta a metà
# tra principiante e intermedio [P].
VOLUME_PRIORITARIO = {
    1: {"moderata": 12, "forte": 12, "tetto": 14},
    2: {"moderata": 14, "forte": 16, "tetto": 16},
    3: {"moderata": 16, "forte": 18, "tetto": 20},
    4: {"moderata": 18, "forte": 20, "tetto": 22},
}
TETTO_PER_SEDUTA = 10  # serie frazionarie per muscolo per seduta [GEN 2.3]

# Zone prioritarie [ENF 0.3, 4.2]: zona -> {gruppo: delta rispetto al target prioritario}
ZONE = {
    "glutei": {"glutei": 0},
    "braccia": {"bicipiti": 0, "tricipiti": 0},
    "spalle": {"deltoidi_laterali": 0, "deltoidi_posteriori": -2},
    "schiena": {"dorsali": 0, "deltoidi_laterali": -2},
    "petto": {"pettorali": 0},
    "quadricipiti": {"quadricipiti": 0},
    "polpacci": {"polpacci": 0},
    "core": {"addome": -4},
}
ZONE_GRANDI = {"glutei", "quadricipiti", "schiena", "petto"}
ETICHETTE_ZONE = {
    "glutei": "Glutei",
    "braccia": "Braccia",
    "spalle": "Spalle",
    "schiena": "Schiena / V-shape",
    "petto": "Petto",
    "quadricipiti": "Quadricipiti",
    "polpacci": "Polpacci",
    "core": "Core",
}

# ---------------------------------------------------------------------------
# Serie per slot [MET 6.4] e limiti
# ---------------------------------------------------------------------------
SERIE_DEFAULT = {
    "principale": {1: 3, 2: 3, 3: 4, 4: 4},
    "secondario": {1: 2, 2: 3, 3: 3, 4: 3},
    "accessorio": {1: 2, 2: 2, 3: 3, 4: 3},
    "isolamento": {1: 2, 2: 2, 3: 3, 4: 3},
    "core": {1: 2, 2: 3, 3: 3, 4: 3},
}
SERIE_MAX_SLOT = {"principale": 5, "secondario": 4, "accessorio": 4, "isolamento": 4, "core": 3}
SERIE_MIN_SLOT = 2
SERIE_MAX_SEDUTA = {1: 18, 2: 22, 3: 25, 4: 28}  # [MET V14] con margine prudente [P]
ESERCIZI_MAX_SEDUTA = {1: 6, 2: 7, 3: 8, 4: 9}  # [MET V11] per il livello 1 [P] per gli altri

# Recupero e tempo per il modello di durata [MET 4.9, ENF 3.4] [P]
RECUPERO_SEC = {"principale": 150, "secondario": 120, "accessorio": 90, "isolamento": 75, "core": 60}
SECONDI_PER_SERIE = 40
RISCALDAMENTO_MIN = 8

# ---------------------------------------------------------------------------
# Range di ripetizioni [GEN 5.1] per obiettivo e ruolo
# ---------------------------------------------------------------------------
OBIETTIVI = {
    "ipertrofia": "Ipertrofia",
    "ibrido": "Forza e ipertrofia",
    "forza": "Forza",
    "ricomposizione": "Dimagrimento / ricomposizione",
    "salute": "Salute e benessere",
}
RANGE_RIP = {
    "ipertrofia": {"principale": (6, 10), "secondario": (8, 12), "accessorio": (10, 15), "isolamento": (10, 15)},
    "ibrido": {"principale": (4, 8), "secondario": (6, 10), "accessorio": (8, 12), "isolamento": (10, 15)},
    "forza": {"principale": (3, 6), "secondario": (5, 8), "accessorio": (8, 12), "isolamento": (8, 12)},
    "ricomposizione": {"principale": (6, 10), "secondario": (8, 12), "accessorio": (10, 15), "isolamento": (12, 15)},
    "salute": {"principale": (8, 12), "secondario": (10, 12), "accessorio": (10, 15), "isolamento": (12, 15)},
}
# Muscoli piccoli: range più alto [GEN 5.1]
DISTRETTI_RIP_ALTE = {"spalle_laterali", "spalle_posteriori", "polpacci", "avambracci", "trapezio"}
RANGE_RIP_ALTE = (12, 20)
# Principiante: niente range troppo bassi sui principali (tecnica) [P]
RANGE_RIP_MIN_PRINCIPIANTE = 6

# RIR target per settimana di carico [GEN 5.4] in funzione delle settimane di carico del blocco
RIR_SETTIMANE = {
    3: [3, 2, 1],
    4: [3, 2, 2, 1],
}
RIR_PRINCIPIANTE = [3, 3, 2, 2]
RIR_SCARICO = 4

# Crescita settimanale stimata dell'e1RM per livello [P] (serve a proiettare i carichi)
CRESCITA_E1RM_SETTIMANALE = {1: 0.025, 2: 0.015, 3: 0.0075, 4: 0.004}

# ---------------------------------------------------------------------------
# Split [MET 2, 6.2, 6.3]
# ---------------------------------------------------------------------------
SPLIT = {
    "full_body": {"nome": "Full body", "giorni": [2, 3, 4]},
    "upper_lower": {"nome": "Upper / Lower", "giorni": [2, 4]},
    "push_pull_legs": {"nome": "Push / Pull / Legs", "giorni": [3, 6]},
    "phul": {"nome": "PHUL (Power Hypertrophy Upper Lower)", "giorni": [4]},
    "ulppl": {"nome": "Upper / Lower + Push / Pull / Legs", "giorni": [5]},
    "bro_split": {"nome": "Split per gruppi muscolari (bro split)", "giorni": [5]},
}
GIORNI_SETTIMANA = {
    2: ["Lunedì", "Giovedì"],
    3: ["Lunedì", "Mercoledì", "Venerdì"],
    4: ["Lunedì", "Martedì", "Giovedì", "Venerdì"],
    5: ["Lunedì", "Martedì", "Mercoledì", "Venerdì", "Sabato"],
    6: ["Lunedì", "Martedì", "Mercoledì", "Giovedì", "Venerdì", "Sabato"],
}

MODELLI_PROGRESSIONE = {
    "lineare": "Progressione lineare",
    "doppia": "Doppia progressione",
    "rir": "Carico autoregolato sul RIR",
}

# ---------------------------------------------------------------------------
# Sport complementari [P] (derivati da [MET 5.6] e [ENF 5.1 atletico])
# ---------------------------------------------------------------------------
# boost: serie in più rispetto al target standard; esercizi_bonus: peso x2 in scelta;
# slot_extra: slot aggiunti alla settimana.
SPORT = {
    "nuoto": {
        "nome": "Nuoto",
        "boost": {"dorsali": 2, "deltoidi_posteriori": 2, "addome": 2},
        "esercizi_bonus": ["face_pull", "reverse_pec_deck", "lat_pulldown", "pull_up", "front_plank", "dead_bug"],
        "slot_extra": [],
        "nota": "Nuoto: più lavoro su dorsali, deltoidi posteriori e core; i deltoidi posteriori e il face pull bilanciano la rotazione interna della bracciata.",
    },
    "corsa": {
        "nome": "Corsa",
        "boost": {"glutei": 2, "femorali": 2, "polpacci": 2, "addome": 2},
        "esercizi_bonus": [
            "bulgarian_split_squat_dumbbell",
            "dumbbell_reverse_lunge",
            "dumbbell_step_up",
            "dumbbell_romanian_deadlift",
            "standing_calf_raise_machine",
            "side_plank",
            "cable_pallof_press",
        ],
        "slot_extra": [],
        "bonus_unilaterale": True,
        "nota": "Corsa: più glutei, femorali, polpacci e core, con preferenza per gli esercizi monopodalici. Evita le sedute gambe pesanti il giorno prima dei lavori di qualità.",
    },
    "ciclismo": {
        "nome": "Ciclismo",
        "boost": {"glutei": 2, "femorali": 2, "dorsali": 1, "addome": 2},
        "esercizi_bonus": ["barbell_hip_thrust", "barbell_romanian_deadlift", "back_extension_45", "seated_cable_row", "bird_dog"],
        "slot_extra": [],
        "nota": "Ciclismo: la pedalata è dominante sui quadricipiti, quindi più catena posteriore, schiena e core.",
    },
    "calcio": {
        "nome": "Calcio / calcetto",
        "boost": {"femorali": 2, "glutei": 2, "addome": 2},
        "esercizi_bonus": ["nordic_curl", "seated_leg_curl", "short_lever_copenhagen_plank", "hip_adduction_machine", "bulgarian_split_squat_dumbbell"],
        "slot_extra": [("isolamento", "adduttori")],
        "bonus_unilaterale": True,
        "nota": "Calcio: femorali (leg curl, nordic) e adduttori per la prevenzione degli infortuni, più glutei e core.",
    },
    "tennis_padel": {
        "nome": "Tennis / padel",
        "boost": {"deltoidi_posteriori": 2, "addome": 2, "dorsali": 1},
        "esercizi_bonus": ["face_pull", "cable_pallof_press", "cable_woodchop", "one_arm_dumbbell_row"],
        "slot_extra": [("rotation", None)],
        "nota": "Tennis/padel: core rotazionale e anti-rotazione, deltoidi posteriori e cuffia per la spalla che colpisce.",
    },
    "arti_marziali": {
        "nome": "Arti marziali / sport da combattimento",
        "boost": {"addome": 2, "dorsali": 1, "glutei": 1},
        "esercizi_bonus": ["cable_woodchop", "cable_pallof_press", "farmer_carry_dumbbell", "trap_bar_deadlift"],
        "slot_extra": [("rotation", None)],
        "nota": "Arti marziali: core rotazionale, presa e catena posteriore.",
    },
    "basket_pallavolo": {
        "nome": "Basket / pallavolo",
        "boost": {"quadricipiti": 1, "glutei": 2, "polpacci": 2, "addome": 1},
        "esercizi_bonus": ["bulgarian_split_squat_dumbbell", "dumbbell_step_up", "standing_calf_raise_machine", "trap_bar_deadlift"],
        "slot_extra": [],
        "bonus_unilaterale": True,
        "nota": "Basket/pallavolo: gambe e polpacci per salti e atterraggi, con lavoro monopodalico.",
    },
    "arrampicata": {
        "nome": "Arrampicata",
        "boost": {"pettorali": 2, "tricipiti": 2, "deltoidi_posteriori": 1, "addome": 2, "dorsali": -2, "bicipiti": -2},
        "esercizi_bonus": ["dumbbell_bench_press", "seated_dumbbell_shoulder_press", "cable_pushdown", "face_pull", "front_plank"],
        "slot_extra": [],
        "nota": "Arrampicata: trazione e presa le alleni già in parete, quindi più spinta (antagonisti) e core, meno trazione in palestra.",
    },
}
SPORT_BOOST_MAX = 3  # serie extra massime per gruppo sommando più sport [P]

# ---------------------------------------------------------------------------
# Stima dei carichi iniziali [GEN 7.5, 8.1] [P]
# ---------------------------------------------------------------------------
# e1RM / peso corporeo di un uomo alla soglia "L2" (novizio) dello schema.
# Manubri e cavi monolaterali: valore per singolo manubrio/lato.
RAPPORTO_E1RM_PC = {
    "back_squat_high_bar": 1.0,
    "back_squat_low_bar": 1.05,
    "front_squat": 0.8,
    "smith_machine_squat": 0.95,
    "hack_squat": 1.1,
    "pendulum_squat": 1.0,
    "belt_squat": 1.0,
    "leg_press": 2.0,
    "goblet_squat_dumbbell": 0.35,
    "heels_elevated_goblet_squat": 0.3,
    "conventional_deadlift": 1.25,
    "sumo_deadlift": 1.25,
    "trap_bar_deadlift": 1.35,
    "barbell_romanian_deadlift": 0.9,
    "dumbbell_romanian_deadlift": 0.35,
    "barbell_hip_thrust": 1.3,
    "hip_thrust_machine": 1.0,
    "back_extension_45": 0.2,
    "kettlebell_swing": 0.3,
    "cable_pull_through": 0.4,
    "bulgarian_split_squat_dumbbell": 0.25,
    "dumbbell_walking_lunge": 0.25,
    "dumbbell_reverse_lunge": 0.25,
    "dumbbell_step_up": 0.2,
    "dumbbell_split_squat": 0.25,
    "smith_bulgarian_split_squat": 0.5,
    "barbell_bench_press": 0.75,
    "incline_barbell_bench_press": 0.62,
    "dumbbell_bench_press": 0.28,
    "incline_dumbbell_press": 0.24,
    "chest_press_machine": 0.75,
    "smith_bench_press": 0.7,
    "close_grip_bench_press": 0.65,
    "decline_bench_press": 0.8,
    "barbell_overhead_press": 0.5,
    "seated_dumbbell_shoulder_press": 0.2,
    "standing_dumbbell_shoulder_press": 0.18,
    "arnold_press": 0.17,
    "shoulder_press_machine": 0.5,
    "smith_shoulder_press": 0.48,
    "barbell_bent_over_row": 0.6,
    "one_arm_dumbbell_row": 0.3,
    "t_bar_row": 0.55,
    "machine_row": 0.6,
    "seated_cable_row": 0.65,
    "chest_supported_dumbbell_row": 0.22,
    "dumbbell_bent_over_row": 0.22,
    "single_arm_cable_row": 0.3,
    "lat_pulldown": 0.65,
    "close_grip_lat_pulldown": 0.65,
    "machine_pulldown": 0.65,
    "leg_extension": 0.55,
    "single_leg_extension": 0.25,
    "lying_leg_curl": 0.4,
    "seated_leg_curl": 0.45,
    "hip_abduction_machine": 0.6,
    "hip_adduction_machine": 0.6,
    "glute_kickback_machine": 0.4,
    "cable_glute_kickback": 0.12,
    "cable_hip_abduction": 0.1,
    "standing_calf_raise_machine": 1.0,
    "seated_calf_raise_machine": 0.6,
    "leg_press_calf_raise": 1.5,
    "pec_deck": 0.5,
    "cable_crossover": 0.15,
    "dumbbell_fly": 0.12,
    "low_to_high_cable_fly": 0.1,
    "dumbbell_lateral_raise": 0.08,
    "cable_lateral_raise": 0.06,
    "lateral_raise_machine": 0.3,
    "face_pull": 0.3,
    "reverse_pec_deck": 0.35,
    "rear_delt_dumbbell_fly": 0.07,
    "cable_rear_delt_fly": 0.06,
    "dumbbell_front_raise": 0.08,
    "straight_arm_pulldown": 0.3,
    "dumbbell_pullover": 0.2,
    "dumbbell_shrug": 0.35,
    "barbell_shrug": 0.9,
    "dumbbell_curl": 0.14,
    "barbell_curl": 0.35,
    "hammer_curl": 0.15,
    "cable_curl": 0.3,
    "preacher_curl_machine": 0.3,
    "incline_dumbbell_curl": 0.11,
    "cable_pushdown": 0.35,
    "overhead_cable_extension": 0.3,
    "skull_crusher": 0.3,
    "overhead_dumbbell_extension": 0.25,
    "tricep_extension_machine": 0.35,
    "cable_crunch": 0.5,
    "ab_crunch_machine": 0.5,
    "cable_woodchop": 0.15,
    "cable_pallof_press": 0.12,
    "half_kneeling_pallof_press": 0.1,
    "farmer_carry_dumbbell": 0.35,
    "suitcase_carry_dumbbell": 0.3,
    "dumbbell_suitcase_hold": 0.3,
}
# moltiplicatore della soglia L2 per livello [P]
MOLT_LIVELLO_E1RM = {1: 0.7, 2: 1.15, 3: 1.6, 4: 2.0}
SCHEMI_SUPERIORI = {"push_orizzontale", "push_verticale", "pull_orizzontale", "pull_verticale"}
FATTORE_DONNA = {"superiore": 0.65, "inferiore": 0.75}  # [GEN 7.5]
