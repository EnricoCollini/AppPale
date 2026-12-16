"""Costanti e tabelle del generatore.

Ogni tabella riporta la sezione dei documenti di specifica da cui deriva:
- [MET]  Metodologie di allenamento in palestra (base di conoscenza)
- [GEN]  Specifica tecnica - Generatore di programmi di allenamento
- [ENF]  Specifica tecnica - enfasi su zone muscolari prioritarie
I numeri marcati [P] sono scelte progettuali da tarare sui dati reali.
"""

from __future__ import annotations

import math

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
# Ogni sport ha due anime, scelte con il focus del profilo:
# - potenziamento: allena i muscoli e le qualità che spingono la prestazione;
# - prevenzione: lavora sulle zone che nello sport si infortunano più spesso.
# "bilanciato" (default) le fonde: media dei boost, unione dei bonus e degli slot.
# boost: serie in più rispetto al target standard; esercizi_bonus: peso x2 in scelta;
# slot_extra: slot aggiunti alla settimana; penalizza: peso di scelta moltiplicato.
FOCUS_SPORT = {
    "potenziamento": "Potenziamento (prestazione)",
    "prevenzione": "Prevenzione infortuni",
    "bilanciato": "Bilanciato (entrambi)",
}

SPORT = {
    "nuoto": {
        "nome": "Nuoto",
        "potenziamento": {
            "boost": {"dorsali": 2, "tricipiti": 1, "deltoidi_posteriori": 1, "addome": 1},
            "esercizi_bonus": ["lat_pulldown", "pull_up", "straight_arm_pulldown", "dumbbell_pullover", "cable_pushdown", "close_grip_lat_pulldown", "front_plank"],
            "slot_extra": [],
            "nota": "Nuoto, potenziamento: dorsali e tricipiti per la fase di spinta della bracciata, core per tenere la posizione in acqua.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 2, "dorsali": 1, "addome": 2},
            "esercizi_bonus": ["cable_external_rotation", "face_pull", "prone_y_raise", "band_pull_apart", "reverse_pec_deck", "push_up", "dead_bug", "side_plank"],
            "slot_extra": [("isolamento", "spalle_posteriori")],
            "penalizza": {"barbell_overhead_press": 0.5, "parallel_bar_dip": 0.5},
            "nota": "Nuoto, prevenzione (spalla del nuotatore): rotatori esterni, trapezio inferiore e dentato per bilanciare la rotazione interna della bracciata; meno spinte pesanti sopra la testa.",
        },
    },
    "corsa": {
        "nome": "Corsa",
        "potenziamento": {
            "boost": {"glutei": 2, "quadricipiti": 1, "femorali": 1, "polpacci": 2},
            "esercizi_bonus": ["trap_bar_deadlift", "bulgarian_split_squat_dumbbell", "dumbbell_step_up", "barbell_hip_thrust", "standing_calf_raise_machine", "dumbbell_single_leg_calf_raise", "single_leg_press"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Corsa, potenziamento: forza di glutei e gambe e polpacci pesanti per l'economia di corsa, con molto lavoro monopodalico.",
        },
        "prevenzione": {
            "boost": {"glutei": 2, "polpacci": 2, "femorali": 1, "addome": 2},
            "esercizi_bonus": ["hip_abduction_machine", "cable_hip_abduction", "side_lying_hip_abduction", "dumbbell_single_leg_calf_raise", "seated_calf_raise_machine", "single_leg_rdl_dumbbell", "dumbbell_reverse_lunge", "side_plank", "cable_pallof_press", "short_lever_copenhagen_plank"],
            "slot_extra": [("isolamento", "glutei")],
            "bonus_unilaterale": True,
            "nota": "Corsa, prevenzione (ginocchio del corridore, tendine d'Achille, bandelletta, periostite): medio gluteo, polpacci e soleo, stabilità su una gamba e core anti-rotazione.",
        },
    },
    "ciclismo": {
        "nome": "Ciclismo",
        "potenziamento": {
            "boost": {"quadricipiti": 2, "glutei": 2, "femorali": 1},
            "esercizi_bonus": ["leg_press", "back_squat_high_bar", "bulgarian_split_squat_dumbbell", "single_leg_press", "barbell_hip_thrust", "trap_bar_deadlift"],
            "slot_extra": [],
            "nota": "Ciclismo, potenziamento: forza massima di quadricipiti e glutei, anche su una gamba, per la potenza sui pedali.",
        },
        "prevenzione": {
            "boost": {"femorali": 1, "glutei": 1, "dorsali": 1, "deltoidi_posteriori": 1, "addome": 2},
            "esercizi_bonus": ["back_extension_45", "cable_pull_through", "bird_dog", "dead_bug", "side_plank", "face_pull", "seated_cable_row", "hip_abduction_machine"],
            "slot_extra": [],
            "nota": "Ciclismo, prevenzione: in sella si sta a lungo flessi, quindi catena posteriore, schiena, core e apertura delle spalle; i carichi in palestra aiutano anche le ossa, poco stimolate dalla bici.",
        },
    },
    "calcio": {
        "nome": "Calcio / calcetto",
        "potenziamento": {
            "boost": {"glutei": 2, "quadricipiti": 1, "femorali": 1, "polpacci": 1},
            "esercizi_bonus": ["trap_bar_deadlift", "barbell_hip_thrust", "bulgarian_split_squat_dumbbell", "back_squat_high_bar", "dumbbell_step_up", "kettlebell_swing"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Calcio, potenziamento: forza di anca e gambe per sprint, salti e cambi di direzione.",
        },
        "prevenzione": {
            "boost": {"femorali": 2, "glutei": 1, "addome": 1},
            "esercizi_bonus": ["nordic_curl", "seated_leg_curl", "short_lever_copenhagen_plank", "hip_adduction_machine", "single_leg_rdl_dumbbell", "dumbbell_single_leg_calf_raise"],
            "slot_extra": [("isolamento", "adduttori")],
            "bonus_unilaterale": True,
            "nota": "Calcio, prevenzione: nordic curl contro gli stiramenti ai femorali, Copenhagen e adduttori contro la pubalgia, lavoro su una gamba per caviglie e ginocchia.",
        },
    },
    "tennis_padel": {
        "nome": "Tennis / padel",
        "potenziamento": {
            "boost": {"addome": 2, "glutei": 1, "quadricipiti": 1, "dorsali": 1},
            "esercizi_bonus": ["cable_woodchop", "cable_pallof_press", "bulgarian_split_squat_dumbbell", "dumbbell_reverse_lunge", "one_arm_dumbbell_row"],
            "slot_extra": [("rotation", None)],
            "nota": "Tennis/padel, potenziamento: potenza rotazionale del core e gambe forti per spostamenti e affondi.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 2, "addome": 1},
            "esercizi_bonus": ["cable_external_rotation", "face_pull", "prone_y_raise", "reverse_wrist_curl_dumbbell", "dumbbell_wrist_curl", "cable_pallof_press", "single_leg_rdl_dumbbell"],
            "slot_extra": [("isolamento", "spalle_posteriori"), ("isolamento", "avambracci")],
            "nota": "Tennis/padel, prevenzione (spalla e gomito del tennista): rotatori esterni, eccentrici degli estensori del polso e core anti-rotazione.",
        },
    },
    "arti_marziali": {
        "nome": "Arti marziali / sport da combattimento",
        "potenziamento": {
            "boost": {"addome": 2, "glutei": 1, "dorsali": 1},
            "esercizi_bonus": ["trap_bar_deadlift", "kettlebell_swing", "cable_woodchop", "farmer_carry_dumbbell", "pull_up", "barbell_hip_thrust"],
            "slot_extra": [("rotation", None)],
            "nota": "Arti marziali, potenziamento: potenza di anca, core rotazionale e presa.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "deltoidi_posteriori": 2},
            "esercizi_bonus": ["face_pull", "cable_external_rotation", "dumbbell_shrug", "side_plank", "bird_dog", "short_lever_copenhagen_plank", "farmer_carry_dumbbell"],
            "slot_extra": [],
            "nota": "Arti marziali, prevenzione: collo e trapezi per prese e cadute, cuffia dei rotatori, adduttori e anca per i calci.",
        },
    },
    "basket_pallavolo": {
        "nome": "Basket / pallavolo",
        "potenziamento": {
            "boost": {"quadricipiti": 2, "glutei": 2, "polpacci": 2},
            "esercizi_bonus": ["trap_bar_deadlift", "back_squat_high_bar", "bulgarian_split_squat_dumbbell", "dumbbell_step_up", "standing_calf_raise_machine", "barbell_hip_thrust"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Basket/pallavolo, potenziamento: forza di gambe e polpacci per salti e atterraggi, con lavoro monopodalico.",
        },
        "prevenzione": {
            "boost": {"quadricipiti": 1, "glutei": 1, "polpacci": 1, "addome": 1, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["spanish_squat", "dumbbell_single_leg_calf_raise", "side_lying_hip_abduction", "hip_abduction_machine", "single_leg_rdl_dumbbell", "nordic_curl", "cable_external_rotation"],
            "slot_extra": [("isolamento", "glutei")],
            "nota": "Basket/pallavolo, prevenzione (ginocchio del saltatore, caviglie, spalla da schiacciata): isometrici e lavoro lento per il tendine rotuleo, polpacci su una gamba, medio gluteo e rotatori esterni.",
        },
    },
    "arrampicata": {
        "nome": "Arrampicata",
        "potenziamento": {
            "boost": {"dorsali": 1, "addome": 2},
            "esercizi_bonus": ["weighted_pull_up", "pull_up", "hanging_leg_raise", "hanging_knee_raise", "one_arm_dumbbell_row", "front_plank"],
            "slot_extra": [],
            "nota": "Arrampicata, potenziamento: trazione massima (anche zavorrata) e core per tenere i piedi in parete.",
        },
        "prevenzione": {
            "boost": {"pettorali": 2, "tricipiti": 2, "deltoidi_posteriori": 1, "addome": 1, "dorsali": -2, "bicipiti": -2},
            "esercizi_bonus": ["dumbbell_bench_press", "seated_dumbbell_shoulder_press", "cable_pushdown", "face_pull", "cable_external_rotation", "reverse_wrist_curl_dumbbell", "front_plank"],
            "slot_extra": [],
            "nota": "Arrampicata, prevenzione: trazione e presa le alleni già in parete, quindi antagonisti di spinta, cuffia dei rotatori ed estensori del polso (gomito del climber).",
        },
    },
    # --- sport aggiunti su richiesta degli utenti ---------------------------
    "sci": {
        "nome": "Sci",
        "potenziamento": {
            "boost": {"quadricipiti": 2, "glutei": 2, "addome": 1},
            "esercizi_bonus": ["back_squat_high_bar", "leg_press", "bulgarian_split_squat_dumbbell", "goblet_squat_dumbbell", "dumbbell_walking_lunge", "barbell_hip_thrust"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Sci, potenziamento: forza eccentrica e tenuta isometrica di quadricipiti e glutei per le curve, core per stare centrati sugli sci.",
        },
        "prevenzione": {
            "boost": {"femorali": 2, "glutei": 1, "addome": 2},
            "esercizi_bonus": ["nordic_curl", "seated_leg_curl", "single_leg_rdl_dumbbell", "hip_abduction_machine", "dumbbell_reverse_lunge", "side_plank", "cable_pallof_press"],
            "slot_extra": [("isolamento", "glutei")],
            "bonus_unilaterale": True,
            "nota": "Sci, prevenzione (crociato anteriore e ginocchio): femorali forti rispetto ai quadricipiti, medio gluteo per non far cedere il ginocchio verso l'interno, core.",
        },
    },
    "snowboard": {
        "nome": "Snowboard",
        "potenziamento": {
            "boost": {"quadricipiti": 2, "glutei": 2, "addome": 2},
            "esercizi_bonus": ["goblet_squat_dumbbell", "back_squat_high_bar", "bulgarian_split_squat_dumbbell", "barbell_hip_thrust", "cable_woodchop", "cable_pallof_press"],
            "slot_extra": [("rotation", None)],
            "nota": "Snowboard, potenziamento: gambe in semi-accosciata a lungo, glutei e core rotazionale per guidare la tavola.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 1, "addome": 2, "polpacci": 1},
            "esercizi_bonus": ["reverse_wrist_curl_dumbbell", "dumbbell_wrist_curl", "cable_external_rotation", "face_pull", "dumbbell_single_leg_calf_raise", "side_plank", "push_up"],
            "slot_extra": [("isolamento", "avambracci")],
            "nota": "Snowboard, prevenzione: le cadute scaricano su polsi e spalle (avambracci e cuffia dei rotatori), caviglie stabili e core.",
        },
    },
    "trekking": {
        "nome": "Trekking / escursionismo",
        "potenziamento": {
            "boost": {"glutei": 2, "quadricipiti": 1, "polpacci": 2, "addome": 1},
            "esercizi_bonus": ["dumbbell_step_up", "dumbbell_walking_lunge", "bulgarian_split_squat_dumbbell", "farmer_carry_dumbbell", "standing_calf_raise_machine", "leg_press"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Trekking, potenziamento: salite con step-up e affondi, polpacci, trasporto di carichi per lo zaino.",
        },
        "prevenzione": {
            "boost": {"quadricipiti": 1, "glutei": 1, "polpacci": 1, "addome": 2},
            "esercizi_bonus": ["dumbbell_reverse_lunge", "spanish_squat", "dumbbell_single_leg_calf_raise", "hip_abduction_machine", "bird_dog", "side_plank", "suitcase_carry_dumbbell", "back_extension_45"],
            "slot_extra": [],
            "nota": "Trekking, prevenzione: ginocchia in discesa (lavoro lento sui quadricipiti), caviglie e polpacci, schiena e core per lo zaino.",
        },
    },
    "pesca": {
        "nome": "Pesca",
        "potenziamento": {
            "boost": {"addome": 2, "dorsali": 1, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["farmer_carry_dumbbell", "cable_woodchop", "hammer_curl", "one_arm_dumbbell_row", "dumbbell_wrist_curl", "cable_pallof_press"],
            "slot_extra": [("rotation", None)],
            "nota": "Pesca, potenziamento: presa e avambracci per canna e recupero, core rotazionale per il lancio, schiena per tirare i pesci grossi.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["bird_dog", "dead_bug", "back_extension_45", "face_pull", "cable_external_rotation", "reverse_wrist_curl_dumbbell"],
            "slot_extra": [("isolamento", "avambracci")],
            "nota": "Pesca, prevenzione: schiena bassa (ore in piedi o seduti in barca), spalla e gomito del lancio.",
        },
    },
    "canoa": {
        "nome": "Canoa / kayak",
        "potenziamento": {
            "boost": {"dorsali": 2, "deltoidi_posteriori": 1, "addome": 2},
            "esercizi_bonus": ["seated_cable_row", "single_arm_cable_row", "lat_pulldown", "pull_up", "one_arm_dumbbell_row", "cable_woodchop"],
            "slot_extra": [("rotation", None)],
            "nota": "Canoa/kayak, potenziamento: trazione (dorsali) e rotazione del busto, che danno la forza alla pagaiata.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 2, "pettorali": 1, "addome": 1},
            "esercizi_bonus": ["cable_external_rotation", "face_pull", "prone_y_raise", "push_up", "reverse_wrist_curl_dumbbell", "bird_dog"],
            "slot_extra": [("isolamento", "spalle_posteriori")],
            "nota": "Canoa/kayak, prevenzione: spalla (cuffia dei rotatori e antagonisti di spinta), polsi e schiena bassa per le ore da seduti.",
        },
    },
    "equitazione": {
        "nome": "Equitazione",
        "potenziamento": {
            "boost": {"addome": 2, "glutei": 1, "dorsali": 1},
            "esercizi_bonus": ["hip_adduction_machine", "short_lever_copenhagen_plank", "dead_bug", "side_plank", "back_extension_45", "seated_cable_row"],
            "slot_extra": [("isolamento", "adduttori")],
            "nota": "Equitazione, potenziamento: adduttori per la presa delle gambe, core e schiena per la postura in sella.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "dorsali": 1, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["bird_dog", "dead_bug", "cable_pallof_press", "back_extension_45", "face_pull", "chest_supported_dumbbell_row"],
            "slot_extra": [],
            "nota": "Equitazione, prevenzione: la schiena bassa assorbe i colpi del trotto, quindi core anti-movimento, estensori e postura delle spalle.",
        },
    },
    "biliardo": {
        "nome": "Biliardo",
        "potenziamento": {
            "boost": {"deltoidi_posteriori": 1, "addome": 1},
            "esercizi_bonus": ["face_pull", "prone_y_raise", "front_plank", "side_plank", "bird_dog", "single_leg_rdl_dumbbell"],
            "slot_extra": [],
            "nota": "Biliardo, potenziamento: poco carico fisico; servono stabilità di spalla e del busto per un colpo fermo, e un buon equilibrio.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["back_extension_45", "bird_dog", "dead_bug", "face_pull", "band_pull_apart", "reverse_wrist_curl_dumbbell"],
            "slot_extra": [],
            "nota": "Biliardo, prevenzione: tanto tempo piegati sul tavolo, quindi schiena bassa, collo e spalle (estensori, trapezio medio) e gomito del braccio che tira.",
        },
    },
    "bocce": {
        "nome": "Bocce",
        "potenziamento": {
            "boost": {"glutei": 1, "quadricipiti": 1, "addome": 1},
            "esercizi_bonus": ["dumbbell_reverse_lunge", "dumbbell_split_squat", "goblet_squat_dumbbell", "cable_woodchop", "glute_bridge"],
            "slot_extra": [],
            "nota": "Bocce, potenziamento: l'affondo del lancio chiede gambe e glutei, il core dà precisione.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "glutei": 1},
            "esercizi_bonus": ["bird_dog", "side_plank", "glute_bridge", "dumbbell_reverse_lunge", "cable_external_rotation", "reverse_wrist_curl_dumbbell"],
            "slot_extra": [],
            "nota": "Bocce, prevenzione: schiena bassa e ginocchio nell'affondo ripetuto, spalla e gomito del braccio che lancia.",
        },
    },
    "speleologia": {
        "nome": "Speleologia",
        "potenziamento": {
            "boost": {"dorsali": 1, "addome": 2, "glutei": 1, "quadricipiti": 1},
            "esercizi_bonus": ["pull_up", "lat_pulldown", "farmer_carry_dumbbell", "dumbbell_step_up", "front_plank", "hanging_knee_raise"],
            "slot_extra": [],
            "nota": "Speleologia, potenziamento: trazione e presa per corde e passaggi, gambe per risalite, core per strisciare e incastrarsi.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 1, "addome": 2, "glutei": 1},
            "esercizi_bonus": ["face_pull", "cable_external_rotation", "bird_dog", "suitcase_carry_dumbbell", "hip_abduction_machine", "dumbbell_reverse_lunge"],
            "slot_extra": [],
            "nota": "Speleologia, prevenzione: spalle (corde e posizioni forzate), ginocchia e schiena per il sacco.",
        },
    },
    "danza": {
        "nome": "Danza",
        "potenziamento": {
            "boost": {"glutei": 2, "polpacci": 2, "addome": 2, "quadricipiti": 1},
            "esercizi_bonus": ["single_leg_rdl_dumbbell", "bulgarian_split_squat_dumbbell", "dumbbell_single_leg_calf_raise", "hip_abduction_machine", "single_leg_glute_bridge", "hollow_body_hold"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Danza, potenziamento: forza su una gamba, polpacci per mezze punte e salti, glutei e core per linee e controllo.",
        },
        "prevenzione": {
            "boost": {"polpacci": 2, "glutei": 1, "addome": 2},
            "esercizi_bonus": ["dumbbell_single_leg_calf_raise", "seated_calf_raise_machine", "side_lying_hip_abduction", "single_leg_glute_bridge", "dead_bug", "bird_dog", "side_plank"],
            "slot_extra": [("isolamento", "glutei")],
            "bonus_unilaterale": True,
            "nota": "Danza, prevenzione: caviglie e tendine d'Achille (polpacci lenti e pesanti), anca e medio gluteo, schiena bassa che lavora spesso in iperestensione.",
        },
    },
    "baseball": {
        "nome": "Baseball / softball",
        "potenziamento": {
            "boost": {"glutei": 2, "addome": 2, "dorsali": 1},
            "esercizi_bonus": ["trap_bar_deadlift", "barbell_hip_thrust", "kettlebell_swing", "cable_woodchop", "one_arm_dumbbell_row", "bulgarian_split_squat_dumbbell"],
            "slot_extra": [("rotation", None)],
            "nota": "Baseball, potenziamento: potenza di anca e core rotazionale per battuta e lancio, sprint tra le basi.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 2, "addome": 1},
            "esercizi_bonus": ["cable_external_rotation", "face_pull", "prone_y_raise", "reverse_wrist_curl_dumbbell", "dumbbell_wrist_curl", "single_leg_rdl_dumbbell"],
            "slot_extra": [("isolamento", "spalle_posteriori"), ("isolamento", "avambracci")],
            "penalizza": {"barbell_overhead_press": 0.5},
            "nota": "Baseball, prevenzione (spalla e gomito del lanciatore): rotatori esterni, trapezio inferiore, flessori ed estensori del polso.",
        },
    },
    "pattinaggio": {
        "nome": "Pattinaggio",
        "potenziamento": {
            "boost": {"glutei": 2, "quadricipiti": 2, "addome": 1},
            "esercizi_bonus": ["bulgarian_split_squat_dumbbell", "dumbbell_reverse_lunge", "single_leg_press", "hip_abduction_machine", "hip_adduction_machine", "back_squat_high_bar"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Pattinaggio, potenziamento: spinta laterale con glutei, abduttori e quadricipiti, molto lavoro su una gamba.",
        },
        "prevenzione": {
            "boost": {"glutei": 1, "addome": 2},
            "esercizi_bonus": ["short_lever_copenhagen_plank", "hip_adduction_machine", "side_lying_hip_abduction", "dumbbell_single_leg_calf_raise", "reverse_wrist_curl_dumbbell", "side_plank"],
            "slot_extra": [("isolamento", "adduttori")],
            "nota": "Pattinaggio, prevenzione: inguine e adduttori (Copenhagen), anca, caviglie e polsi per le cadute.",
        },
    },
    "hockey": {
        "nome": "Hockey",
        "potenziamento": {
            "boost": {"glutei": 2, "quadricipiti": 1, "addome": 2, "dorsali": 1},
            "esercizi_bonus": ["trap_bar_deadlift", "bulgarian_split_squat_dumbbell", "barbell_hip_thrust", "cable_woodchop", "hip_adduction_machine", "one_arm_dumbbell_row"],
            "slot_extra": [("rotation", None)],
            "bonus_unilaterale": True,
            "nota": "Hockey, potenziamento: spinta di gambe e glutei, core rotazionale per tiri e contrasti.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "glutei": 1, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["short_lever_copenhagen_plank", "hip_adduction_machine", "hip_abduction_machine", "cable_external_rotation", "bird_dog", "cable_pallof_press"],
            "slot_extra": [("isolamento", "adduttori")],
            "nota": "Hockey, prevenzione: inguine e adduttori, anca (posizione molto flessa), spalla nei contrasti e schiena bassa.",
        },
    },
    "nordic_walking": {
        "nome": "Nordic walking",
        "potenziamento": {
            "boost": {"dorsali": 1, "tricipiti": 1, "glutei": 1, "polpacci": 1, "addome": 1},
            "esercizi_bonus": ["straight_arm_pulldown", "cable_pushdown", "lat_pulldown", "dumbbell_step_up", "standing_calf_raise_machine", "cable_woodchop"],
            "slot_extra": [],
            "nota": "Nordic walking, potenziamento: dorsali e tricipiti per la spinta dei bastoncini, glutei e polpacci per il passo.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 1, "addome": 2, "glutei": 1},
            "esercizi_bonus": ["face_pull", "cable_external_rotation", "reverse_wrist_curl_dumbbell", "bird_dog", "side_plank", "hip_abduction_machine", "dumbbell_single_leg_calf_raise"],
            "slot_extra": [],
            "nota": "Nordic walking, prevenzione: spalla e gomito che spingono i bastoncini, anche e ginocchia, core.",
        },
    },
    "pallanuoto": {
        "nome": "Pallanuoto",
        "potenziamento": {
            "boost": {"dorsali": 2, "pettorali": 1, "tricipiti": 1, "addome": 2},
            "esercizi_bonus": ["lat_pulldown", "pull_up", "dumbbell_bench_press", "cable_pushdown", "hip_adduction_machine", "cable_woodchop"],
            "slot_extra": [("rotation", None)],
            "nota": "Pallanuoto, potenziamento: bracciata e tiro (dorsali, pettorali, tricipiti), adduttori e glutei per la gambata a eggbeater, core per i contrasti.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 2, "addome": 1},
            "esercizi_bonus": ["cable_external_rotation", "face_pull", "prone_y_raise", "push_up", "short_lever_copenhagen_plank", "hip_adduction_machine"],
            "slot_extra": [("isolamento", "spalle_posteriori")],
            "penalizza": {"barbell_overhead_press": 0.5, "parallel_bar_dip": 0.5},
            "nota": "Pallanuoto, prevenzione: spalla del tiratore (cuffia dei rotatori, scapole) e inguine o anca per la gambata.",
        },
    },
    "pallamano": {
        "nome": "Pallamano",
        "potenziamento": {
            "boost": {"glutei": 2, "quadricipiti": 1, "dorsali": 1, "pettorali": 1, "addome": 1},
            "esercizi_bonus": ["trap_bar_deadlift", "bulgarian_split_squat_dumbbell", "dumbbell_bench_press", "one_arm_dumbbell_row", "cable_woodchop", "dumbbell_step_up"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Pallamano, potenziamento: salto e cambi di direzione, potenza di tiro dalla spalla e dal busto.",
        },
        "prevenzione": {
            "boost": {"deltoidi_posteriori": 2, "femorali": 1, "glutei": 1},
            "esercizi_bonus": ["cable_external_rotation", "face_pull", "nordic_curl", "seated_leg_curl", "single_leg_rdl_dumbbell", "hip_abduction_machine", "dumbbell_single_leg_calf_raise"],
            "slot_extra": [("isolamento", "spalle_posteriori")],
            "nota": "Pallamano, prevenzione: spalla del tiratore, crociato anteriore (femorali e medio gluteo) e caviglie.",
        },
    },
    "scherma": {
        "nome": "Scherma",
        "potenziamento": {
            "boost": {"quadricipiti": 2, "glutei": 2, "addome": 1},
            "esercizi_bonus": ["bulgarian_split_squat_dumbbell", "dumbbell_reverse_lunge", "dumbbell_split_squat", "single_leg_press", "barbell_hip_thrust"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Scherma, potenziamento: affondo esplosivo e ritorno in guardia, quadricipiti e glutei su una gamba.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "glutei": 1, "femorali": 1},
            "esercizi_bonus": ["single_leg_rdl_dumbbell", "short_lever_copenhagen_plank", "side_plank", "cable_pallof_press", "dumbbell_single_leg_calf_raise", "hip_abduction_machine", "spanish_squat"],
            "slot_extra": [],
            "bonus_unilaterale": True,
            "nota": "Scherma, prevenzione: è uno sport asimmetrico, quindi gambe allenate allo stesso modo, ginocchio e caviglia della gamba avanti, adduttori e core.",
        },
    },
    "sub": {
        "nome": "Snorkeling / sub",
        "potenziamento": {
            "boost": {"glutei": 1, "quadricipiti": 1, "femorali": 1, "polpacci": 1, "addome": 1},
            "esercizi_bonus": ["leg_press", "leg_extension", "seated_leg_curl", "standing_calf_raise_machine", "front_plank", "farmer_carry_dumbbell"],
            "slot_extra": [],
            "nota": "Snorkeling/sub, potenziamento: pinneggiata (quadricipiti, femorali, polpacci) e trasporto dell'attrezzatura.",
        },
        "prevenzione": {
            "boost": {"addome": 2, "dorsali": 1, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["bird_dog", "dead_bug", "back_extension_45", "suitcase_carry_dumbbell", "face_pull", "seated_calf_raise_machine", "cable_external_rotation"],
            "slot_extra": [],
            "nota": "Snorkeling/sub, prevenzione: schiena bassa per bombole e zavorra, spalle, polpacci soggetti a crampi.",
        },
    },
    "yoga": {
        "nome": "Yoga",
        "potenziamento": {
            "boost": {"tricipiti": 1, "pettorali": 1, "addome": 2, "glutei": 1},
            "esercizi_bonus": ["push_up", "dumbbell_bench_press", "cable_pushdown", "front_plank", "hollow_body_hold", "goblet_squat_dumbbell", "single_leg_rdl_dumbbell"],
            "slot_extra": [],
            "nota": "Yoga, potenziamento: forza per tenere le posizioni e le transizioni (chaturanga, equilibri sulle braccia), core e gambe su un appoggio.",
        },
        "prevenzione": {
            "boost": {"dorsali": 2, "deltoidi_posteriori": 2, "femorali": 1},
            "esercizi_bonus": ["seated_cable_row", "lat_pulldown", "face_pull", "cable_external_rotation", "reverse_wrist_curl_dumbbell", "dumbbell_wrist_curl", "single_leg_rdl_dumbbell", "seated_leg_curl"],
            "slot_extra": [("isolamento", "spalle_posteriori")],
            "nota": "Yoga, prevenzione: nello yoga si spinge tanto e non si tira quasi mai, quindi trazioni e cuffia dei rotatori per le spalle; polsi che reggono il peso; femorali forti in allungamento (tendine all'attacco).",
        },
    },
    "pilates": {
        "nome": "Pilates",
        "potenziamento": {
            "boost": {"glutei": 2, "femorali": 1, "addome": 1},
            "esercizi_bonus": ["single_leg_glute_bridge", "barbell_hip_thrust", "hip_abduction_machine", "single_leg_rdl_dumbbell", "dead_bug", "side_plank"],
            "slot_extra": [],
            "nota": "Pilates, potenziamento: glutei, catena posteriore e controllo del bacino, gli stessi temi del pilates ma con più carico.",
        },
        "prevenzione": {
            "boost": {"quadricipiti": 1, "glutei": 1, "dorsali": 1, "deltoidi_posteriori": 1},
            "esercizi_bonus": ["goblet_squat_dumbbell", "leg_press", "dumbbell_romanian_deadlift", "seated_cable_row", "face_pull", "farmer_carry_dumbbell", "dumbbell_single_leg_calf_raise"],
            "slot_extra": [],
            "nota": "Pilates, prevenzione: il pilates lavora soprattutto con carichi leggeri, quindi in palestra servono carichi progressivi (squat, stacchi, rematori, camminate con i pesi), utili anche per ossa e tendini.",
        },
    },
}


def profilo_sport(sport: str, focus: str = "bilanciato") -> dict:
    """Regole di uno sport per il focus scelto; "bilanciato" fonde le due anime."""
    s = SPORT[sport]
    if focus in ("potenziamento", "prevenzione"):
        return s[focus]
    pot, prev = s["potenziamento"], s["prevenzione"]
    boost = {}
    for g in set(pot["boost"]) | set(prev["boost"]):
        media = (pot["boost"].get(g, 0) + prev["boost"].get(g, 0)) / 2
        boost[g] = int(math.floor(media + 0.5)) if media >= 0 else -int(math.floor(-media + 0.5))
    slot = list(dict.fromkeys(pot["slot_extra"] + prev["slot_extra"]))
    penalizza = {**pot.get("penalizza", {}), **prev.get("penalizza", {})}
    return {
        "boost": {g: b for g, b in boost.items() if b},
        "esercizi_bonus": list(dict.fromkeys(pot["esercizi_bonus"] + prev["esercizi_bonus"])),
        "slot_extra": slot,
        "bonus_unilaterale": bool(pot.get("bonus_unilaterale") or prev.get("bonus_unilaterale")),
        "penalizza": penalizza,
        "nota": f"{s['nome']}, bilanciato tra potenziamento e prevenzione. " + pot["nota"].split(": ", 1)[1] + " " + prev["nota"].split(": ", 1)[1],
    }


SPORT_BOOST_MAX = 3  # serie extra massime per gruppo sommando più sport [P]

# ---------------------------------------------------------------------------
# Infortuni e fastidi frequenti in palestra [P]
# ---------------------------------------------------------------------------
# Scelte prudenti per chi si allena con un fastidio già noto (non per la fase
# acuta, che va gestita con un professionista):
# - evita: esercizi tolti dal piano;
# - evita_se: esclusi anche per caratteristica (es. carico assiale alto);
# - penalizza: restano possibili ma escono meno (peso di scelta moltiplicato);
# - bonus: alternative più tollerate, scelte più spesso.
# Fonti di riferimento: linee guida su lombalgia (NICE NG59, McGill), spalla
# (Cools 2015, Lewis 2016), dolore femoro-rotuleo (Crossley 2016, Willy 2019),
# epicondilite (Coombes 2015), FAI/tendinopatia glutea (Grimaldi 2015).
INFORTUNI = {
    "lombare": {
        "nome": "Schiena bassa (lombalgia, ernia o protrusione)",
        "evita": [
            "conventional_deadlift", "sumo_deadlift", "barbell_romanian_deadlift", "barbell_bent_over_row",
            "t_bar_row", "dumbbell_bent_over_row", "back_squat_high_bar", "back_squat_low_bar", "front_squat",
            "barbell_overhead_press", "standing_dumbbell_shoulder_press", "kettlebell_swing",
            "russian_twist_bodyweight", "crunch", "ab_crunch_machine", "hanging_leg_raise",
        ],
        "evita_se": {"carico_assiale_colonna": ["alto"]},
        "penalizza": {"leg_press": 0.6, "dumbbell_romanian_deadlift": 0.5, "farmer_carry_dumbbell": 0.6},
        "bonus": [
            "chest_supported_dumbbell_row", "machine_row", "seated_cable_row", "belt_squat", "goblet_squat_dumbbell",
            "hip_thrust_machine", "barbell_hip_thrust", "cable_pull_through", "back_extension_45", "bird_dog",
            "dead_bug", "side_plank", "front_plank", "cable_pallof_press", "shoulder_press_machine", "suitcase_carry_dumbbell",
        ],
        "nota": "Schiena bassa: niente carichi pesanti sulla colonna né flessioni ripetute del busto; righe con appoggio al petto, macchine e core anti-movimento (bird dog, dead bug, plank laterale). In leg press non far staccare il bacino dallo schienale.",
    },
    "spalla": {
        "nome": "Spalla (conflitto, tendinopatia della cuffia)",
        "evita": [
            "barbell_overhead_press", "standing_dumbbell_shoulder_press", "seated_dumbbell_shoulder_press", "arnold_press",
            "smith_shoulder_press", "shoulder_press_machine", "parallel_bar_dip", "assisted_dip_machine",
            "dumbbell_front_raise", "dumbbell_pullover", "weighted_pull_up", "decline_bench_press",
        ],
        "penalizza": {"barbell_bench_press": 0.4, "incline_barbell_bench_press": 0.4, "dumbbell_fly": 0.5, "pull_up": 0.6, "dumbbell_lateral_raise": 0.7},
        "bonus": [
            "cable_external_rotation", "face_pull", "prone_y_raise", "band_pull_apart", "half_kneeling_landmine_press",
            "cable_lateral_raise", "chest_supported_dumbbell_row", "chest_press_machine", "dumbbell_bench_press",
            "push_up", "machine_pulldown", "close_grip_lat_pulldown",
        ],
        "nota": "Spalla: niente spinte sopra la testa (sostituite dalla landmine press), dip e aperture in allungamento; panca con manubri o macchina, presa media, e più lavoro su rotatori esterni e trapezio inferiore.",
    },
    "ginocchio": {
        "nome": "Ginocchio (dolore femoro-rotuleo, tendinopatia rotulea, menisco)",
        "evita": [
            "dumbbell_walking_lunge", "bulgarian_split_squat_dumbbell", "smith_bulgarian_split_squat", "front_squat",
            "back_squat_low_bar", "heels_elevated_goblet_squat", "hack_squat", "pendulum_squat", "split_squat_bodyweight",
            "dumbbell_split_squat",
        ],
        "penalizza": {"leg_extension": 0.4, "single_leg_extension": 0.4, "back_squat_high_bar": 0.6, "smith_machine_squat": 0.7},
        "bonus": [
            "barbell_box_squat", "leg_press", "belt_squat", "goblet_squat_dumbbell", "dumbbell_reverse_lunge", "dumbbell_step_up",
            "spanish_squat", "barbell_hip_thrust", "hip_abduction_machine", "side_lying_hip_abduction",
            "dumbbell_romanian_deadlift", "seated_leg_curl",
        ],
        "nota": "Ginocchio: squat su box e leg press con una profondità senza dolore, affondi indietro invece che in avanti, più glutei e medio gluteo; leg extension solo leggera e nel tratto finale. Un dolore fino a 3/10 che sparisce entro il giorno dopo è accettabile.",
    },
    "gomito": {
        "nome": "Gomito (epicondilite o epitrocleite)",
        "evita": [
            "skull_crusher", "close_grip_bench_press", "barbell_curl", "chin_up", "weighted_pull_up",
            "overhead_dumbbell_extension", "parallel_bar_dip",
        ],
        "penalizza": {"preacher_curl_machine": 0.5, "pull_up": 0.6, "barbell_bench_press": 0.8},
        "bonus": [
            "hammer_curl", "cable_curl", "cable_pushdown", "tricep_extension_machine", "neutral_grip_pull_up",
            "close_grip_lat_pulldown", "machine_row", "reverse_wrist_curl_dumbbell", "dumbbell_wrist_curl",
        ],
        "nota": "Gomito: prese neutre (hammer, presa stretta neutra) e cavi al posto di bilanciere dritto e skull crusher; i wrist curl lenti, soprattutto inversi, aiutano il tendine.",
        "slot_extra": [("isolamento", "avambracci")],
    },
    "polso": {
        "nome": "Polso (dolore o tendinite)",
        "evita": [
            "push_up", "knee_push_up", "front_squat", "barbell_curl", "skull_crusher", "close_grip_bench_press",
            "ab_wheel_rollout_kneeling", "parallel_bar_dip",
        ],
        "penalizza": {"barbell_bench_press": 0.6, "barbell_overhead_press": 0.6},
        "bonus": ["hammer_curl", "cable_curl", "chest_press_machine", "dumbbell_bench_press", "machine_row", "cable_pushdown", "lat_pulldown"],
        "nota": "Polso: niente appoggi a polso piegato (piegamenti, ab wheel) né bilanciere dritto; manubri a presa neutra, macchine e cavi.",
    },
    "anca": {
        "nome": "Anca (conflitto femoro-acetabolare, tendinopatia glutea)",
        "evita": [
            "sumo_deadlift", "back_squat_low_bar", "front_squat", "short_lever_copenhagen_plank", "hanging_leg_raise",
            "hip_adduction_machine",
        ],
        "penalizza": {"leg_press": 0.6, "goblet_squat_dumbbell": 0.8, "side_lying_hip_abduction": 0.3},
        "bonus": [
            "barbell_box_squat", "glute_bridge", "barbell_hip_thrust", "hip_thrust_machine", "hip_abduction_machine",
            "cable_hip_abduction", "dumbbell_romanian_deadlift", "dumbbell_step_up", "belt_squat",
        ],
        "nota": "Anca: squat su box sopra il parallelo, ponte e hip thrust, abduttori in piedi o alla macchina; niente posizioni con anca molto chiusa o gambe incrociate.",
    },
    "cervicale": {
        "nome": "Collo (cervicalgia)",
        "evita": ["barbell_shrug", "dumbbell_shrug", "back_squat_high_bar", "back_squat_low_bar", "barbell_overhead_press", "crunch"],
        "penalizza": {"farmer_carry_dumbbell": 0.5, "smith_machine_squat": 0.6},
        "bonus": ["face_pull", "prone_y_raise", "band_pull_apart", "belt_squat", "goblet_squat_dumbbell", "leg_press", "chest_supported_dumbbell_row", "dead_bug"],
        "nota": "Collo: niente bilanciere appoggiato sul trapezio né scrollate pesanti; squat alla macchina o goblet e lavoro sul trapezio medio e inferiore.",
    },
    "caviglia": {
        "nome": "Caviglia (distorsioni ricorrenti, tendine d'Achille)",
        "evita": ["dumbbell_walking_lunge", "kettlebell_swing"],
        "penalizza": {"dumbbell_step_up": 0.5, "bulgarian_split_squat_dumbbell": 0.6, "farmer_carry_dumbbell": 0.7},
        "bonus": ["dumbbell_single_leg_calf_raise", "seated_calf_raise_machine", "standing_calf_raise_machine", "leg_press", "single_leg_rdl_dumbbell", "seated_leg_curl"],
        "nota": "Caviglia: polpacci pesanti e lenti (ottimi anche per il tendine d'Achille) e stacco su una gamba per la stabilità; pochi affondi in camminata.",
    },
}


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
