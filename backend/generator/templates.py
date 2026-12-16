"""Template di seduta per schema motorio [MET 2, 6.3] e scelta dello split [MET 6.2]."""

from __future__ import annotations

from .config import SPLIT

P, S, A, I, C = "principale", "secondario", "accessorio", "isolamento", "core"


def _s(schema, ruolo, distretto=None, pref=None, opz=False):
    return {"schema": schema, "ruolo": ruolo, "distretto": distretto, "pref": pref, "opz": opz}


# Ogni template: nome visualizzato, area (upper/lower) per gli slot aggiunti,
# focus di ripetizioni (PHUL), lista di slot.
TEMPLATES: dict[str, dict] = {
    "FB2_A": {
        "nome": "Full body A",
        "area": {"upper", "lower"},
        "slots": [
            _s("squat", P),
            _s("push_orizzontale", P, pref="piana"),
            _s("pull_verticale", S),
            _s("hinge", A, pref="leggero"),
            _s("isolamento", I, "spalle_laterali", opz=True),
            _s("core", C),
        ],
    },
    "FB2_B": {
        "nome": "Full body B",
        "area": {"upper", "lower"},
        "slots": [
            _s("hinge", P, pref="pesante"),
            _s("push_verticale", P),
            _s("pull_orizzontale", S),
            _s("lunge", A),
            _s("isolamento", I, "bicipiti", opz=True),
            _s("core", C),
        ],
    },
    "FB_A": {
        "nome": "Full body A",
        "area": {"upper", "lower"},
        "slots": [
            _s("squat", P),
            _s("push_orizzontale", P, pref="piana"),
            _s("pull_orizzontale", S),
            _s("hinge", A, pref="leggero"),
            _s("isolamento", I, "spalle_laterali", opz=True),
            _s("core", C),
        ],
    },
    "FB_B": {
        "nome": "Full body B",
        "area": {"upper", "lower"},
        "slots": [
            _s("hinge", P, pref="pesante"),
            _s("push_verticale", P),
            _s("pull_verticale", S),
            _s("lunge", A),
            _s("isolamento", I, "bicipiti", opz=True),
            _s("core", C),
        ],
    },
    "FB_C": {
        "nome": "Full body C",
        "area": {"upper", "lower"},
        "slots": [
            _s("squat", S, pref="macchina"),
            _s("push_orizzontale", S, pref="inclinata"),
            _s("pull_verticale", S),
            _s("hinge", A, pref="leggero"),
            _s("isolamento", I, "tricipiti", opz=True),
            _s("core", C),
        ],
    },
    "UPPER_A": {
        "nome": "Upper A",
        "area": {"upper"},
        "slots": [
            _s("push_orizzontale", P, pref="piana"),
            _s("pull_orizzontale", P),
            _s("push_verticale", S),
            _s("pull_verticale", S),
            _s("isolamento", I, "bicipiti", opz=True),
            _s("isolamento", I, "tricipiti", opz=True),
        ],
    },
    "UPPER_B": {
        "nome": "Upper B",
        "area": {"upper"},
        "slots": [
            _s("push_verticale", P),
            _s("pull_verticale", P),
            _s("push_orizzontale", S, pref="inclinata"),
            _s("pull_orizzontale", S, pref="cavi_macchina"),
            _s("isolamento", I, "spalle_laterali"),
            _s("isolamento", I, "spalle_posteriori", opz=True),
            _s("isolamento", I, "tricipiti", opz=True),
            _s("isolamento", I, "bicipiti", opz=True),
        ],
    },
    "LOWER_A": {
        "nome": "Lower A",
        "area": {"lower"},
        "slots": [
            _s("squat", P),
            _s("hinge", S),
            _s("isolamento", I, "femorali"),
            _s("isolamento", I, "polpacci"),
            _s("isolamento", I, "quadricipiti", opz=True),
            _s("core", C),
        ],
    },
    "LOWER_B": {
        "nome": "Lower B",
        "area": {"lower"},
        "slots": [
            _s("hinge", P, pref="pesante"),
            _s("squat", S, pref="macchina"),
            _s("lunge", A),
            _s("isolamento", I, "quadricipiti"),
            _s("isolamento", I, "polpacci"),
            _s("core", C),
        ],
    },
    "UPPER_POWER": {
        "nome": "Upper Power",
        "area": {"upper"},
        "focus": "forza",
        "slots": [
            _s("push_orizzontale", P, pref="piana"),
            _s("pull_orizzontale", P),
            _s("push_verticale", S),
            _s("pull_verticale", S),
            _s("isolamento", I, "bicipiti", opz=True),
            _s("isolamento", I, "tricipiti", opz=True),
        ],
    },
    "LOWER_POWER": {
        "nome": "Lower Power",
        "area": {"lower"},
        "focus": "forza",
        "slots": [
            _s("squat", P),
            _s("hinge", P, pref="pesante"),
            _s("squat", A, pref="macchina"),
            _s("isolamento", I, "femorali"),
            _s("isolamento", I, "polpacci"),
        ],
    },
    "UPPER_HYP": {
        "nome": "Upper Hypertrophy",
        "area": {"upper"},
        "focus": "ipertrofia",
        "slots": [
            _s("push_orizzontale", S, pref="inclinata"),
            _s("pull_orizzontale", S, pref="cavi_macchina"),
            _s("pull_verticale", S),
            _s("isolamento", I, "pettorali"),
            _s("isolamento", I, "spalle_laterali"),
            _s("isolamento", I, "bicipiti", opz=True),
            _s("isolamento", I, "tricipiti", opz=True),
        ],
    },
    "LOWER_HYP": {
        "nome": "Lower Hypertrophy",
        "area": {"lower"},
        "focus": "ipertrofia",
        "slots": [
            _s("squat", S, pref="macchina"),
            _s("lunge", A),
            _s("isolamento", I, "quadricipiti"),
            _s("isolamento", I, "femorali"),
            _s("isolamento", I, "polpacci"),
            _s("core", C),
        ],
    },
    "PUSH": {
        "nome": "Push",
        "area": {"upper"},
        # nel giorno di spinta niente lavoro diretto di trazione [MET 6.2]
        "escludi": {"dorsali", "spalle_posteriori", "bicipiti", "trapezio", "avambracci"},
        "slots": [
            _s("push_orizzontale", P, pref="piana"),
            _s("push_verticale", S),
            _s("push_orizzontale", A, pref="inclinata"),
            _s("isolamento", I, "spalle_laterali"),
            _s("isolamento", I, "tricipiti"),
            _s("isolamento", I, "pettorali", opz=True),
        ],
    },
    "PULL": {
        "nome": "Pull",
        "area": {"upper"},
        "escludi": {"pettorali", "spalle_anteriori", "tricipiti"},
        "slots": [
            _s("pull_verticale", P),
            _s("pull_orizzontale", S),
            _s("pull_orizzontale", A, pref="cavi_macchina"),
            _s("isolamento", I, "spalle_posteriori"),
            _s("isolamento", I, "bicipiti"),
        ],
    },
    "LEGS": {
        "nome": "Legs",
        "area": {"lower"},
        "slots": [
            _s("squat", P),
            _s("hinge", S, pref="leggero"),
            _s("lunge", A),
            _s("isolamento", I, "femorali"),
            _s("isolamento", I, "polpacci"),
            _s("isolamento", I, "quadricipiti", opz=True),
            _s("core", C),
        ],
    },
    "LEGS_B": {
        "nome": "Legs B",
        "area": {"lower"},
        "slots": [
            _s("hinge", P, pref="pesante"),
            _s("squat", S, pref="macchina"),
            _s("lunge", A),
            _s("isolamento", I, "quadricipiti"),
            _s("isolamento", I, "polpacci"),
            _s("core", C),
        ],
    },
    # split per distretto: ogni giorno accetta solo i suoi muscoli (+ core)
    "PETTO": {
        "nome": "Petto",
        "area": {"upper"},
        "solo": {"pettorali", "tricipiti", "spalle_anteriori", "addome"},
        "slots": [
            _s("push_orizzontale", P, pref="piana"),
            _s("push_orizzontale", S, pref="inclinata"),
            _s("isolamento", I, "pettorali"),
            _s("isolamento", I, "pettorali", opz=True),
            _s("isolamento", I, "tricipiti"),
            _s("core", C),
        ],
    },
    "DORSO": {
        "nome": "Dorso",
        "area": {"upper"},
        "solo": {"dorsali", "spalle_posteriori", "bicipiti", "trapezio", "avambracci", "addome"},
        "slots": [
            _s("pull_verticale", P),
            _s("pull_orizzontale", S),
            _s("pull_orizzontale", A, pref="cavi_macchina"),
            _s("isolamento", I, "dorsali"),
            _s("isolamento", I, "spalle_posteriori"),
            _s("isolamento", I, "bicipiti", opz=True),
        ],
    },
    "SPALLE": {
        "nome": "Spalle",
        "area": {"upper"},
        "solo": {"spalle_laterali", "spalle_posteriori", "spalle_anteriori", "trapezio", "addome"},
        "slots": [
            _s("push_verticale", P),
            _s("isolamento", I, "spalle_laterali"),
            _s("isolamento", I, "spalle_posteriori"),
            _s("isolamento", I, "spalle_laterali", opz=True),
            _s("isolamento", I, "trapezio", opz=True),
            _s("core", C),
        ],
    },
    "GAMBE": {
        "nome": "Gambe",
        "area": {"lower"},
        "slots": [
            _s("squat", P),
            _s("hinge", S),
            _s("squat", A, pref="macchina"),
            _s("isolamento", I, "quadricipiti"),
            _s("isolamento", I, "femorali"),
            _s("isolamento", I, "polpacci"),
        ],
    },
    "BRACCIA": {
        "nome": "Braccia",
        "area": {"upper"},
        "solo": {"bicipiti", "tricipiti", "avambracci", "addome"},
        "slots": [
            _s("isolamento", I, "bicipiti"),
            _s("isolamento", I, "tricipiti"),
            _s("isolamento", I, "bicipiti"),
            _s("isolamento", I, "tricipiti"),
            _s("core", C),
        ],
    },
}

SEQUENZE = {
    ("full_body", 2): ["FB2_A", "FB2_B"],
    ("full_body", 3): ["FB_A", "FB_B", "FB_C"],
    ("full_body", 4): ["FB_A", "FB_B", "FB_C", "FB_B"],
    ("upper_lower", 2): ["UPPER_A", "LOWER_A"],
    ("upper_lower", 4): ["UPPER_A", "LOWER_A", "UPPER_B", "LOWER_B"],
    ("push_pull_legs", 3): ["PUSH", "PULL", "LEGS"],
    ("push_pull_legs", 6): ["PUSH", "PULL", "LEGS", "PUSH", "PULL", "LEGS_B"],
    ("phul", 4): ["UPPER_POWER", "LOWER_POWER", "UPPER_HYP", "LOWER_HYP"],
    ("ulppl", 5): ["UPPER_A", "LOWER_A", "PUSH", "PULL", "LEGS"],
    ("bro_split", 5): ["PETTO", "DORSO", "GAMBE", "SPALLE", "BRACCIA"],
}


def default_split(giorni: int, livello: int, obiettivo: str, durata: int) -> str:
    """Albero decisionale semplificato [MET 6.2]."""
    if giorni == 2:
        if livello >= 4 and obiettivo == "ipertrofia" and durata >= 75:
            return "upper_lower"
        return "full_body"
    if giorni == 3:
        return "full_body"
    if giorni == 4:
        if livello >= 3 and obiettivo in ("ibrido", "forza"):
            return "phul"
        return "upper_lower"
    if giorni == 5:
        return "ulppl"
    return "push_pull_legs"


def scegli_split(profilo: dict) -> tuple[str, list[str], list[str]]:
    d = profilo["derivati"]
    giorni = d["giorni_pesi"]
    livello = d["livello"]
    avvisi: list[str] = []
    pref = profilo["metodologia"]
    split = None
    if pref != "auto":
        if giorni in SPLIT[pref]["giorni"]:
            split = pref
            if pref == "bro_split":
                avvisi.append(
                    "Bro split: frequenza 1 volta a settimana per muscolo, meno efficiente di 2 [MET 2.8]. "
                    "Lo usiamo perché richiesto, con massimo 10 serie per muscolo per seduta."
                )
            if pref == "push_pull_legs" and giorni == 3:
                avvisi.append("PPL su 3 giorni allena ogni muscolo 1 volta a settimana: va bene, ma 2 volte rende di più [MET 2.5].")
        else:
            ok = ", ".join(str(g) for g in SPLIT[pref]["giorni"])
            avvisi.append(
                f"{SPLIT[pref]['nome']} richiede {ok} giorni: con {giorni} giorni uso lo split consigliato."
            )
    if split is None:
        split = default_split(giorni, livello, profilo["obiettivo"], profilo["durata_seduta_min"])
    return split, SEQUENZE[(split, giorni)], avvisi
