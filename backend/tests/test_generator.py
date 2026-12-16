"""Test del motore: modalità "nuova" e invarianti del piano."""

import itertools
from collections import Counter

import pytest

from generator import genera_piano
from generator.config import SCHEMI_PRINCIPALI
from generator.db import get_db
from generator.profile import ProfileError

BASE = {"sesso": "M", "eta": 30, "altezza_cm": 178, "peso_kg": 75, "stile_vita": "attivo"}


def esercizi(piano, blocco=None):
    blocchi = piano["blocchi"] if blocco is None else [piano["blocchi"][blocco]]
    return [ex for b in blocchi for s in b["sedute"] for ex in s["esercizi"]]


def senza_id(piano):
    p = dict(piano)
    p.pop("id")
    p.pop("creato_il")
    return p


MATRICE = list(
    itertools.product(
        [2, 3, 4, 5, 6],
        ["principiante", "novizio", "intermedio", "avanzato"],
        ["ipertrofia", "ibrido", "forza", "salute"],
    )
)


@pytest.mark.parametrize("giorni,esperienza,obiettivo", MATRICE)
def test_invarianti_matrice(giorni, esperienza, obiettivo):
    piano = genera_piano({**BASE, "giorni": giorni, "esperienza": esperienza, "obiettivo": obiettivo}, 8, seed=giorni * 7)
    assert len(piano["blocchi"]) == 2
    livello = piano["parametri"]["livello"]
    for b in piano["blocchi"]:
        assert len(b["settimane"]) == 4
        schemi = {ex["schema"] for s in b["sedute"] for ex in s["esercizi"]}
        # V8: tutti gli schemi principali presenti ogni settimana
        assert set(SCHEMI_PRINCIPALI) <= schemi, set(SCHEMI_PRINCIPALI) - schemi
        for s in b["sedute"]:
            assert s["esercizi"], "seduta vuota"
            ids = [ex["esercizio"]["id"] for ex in s["esercizi"]]
            assert len(ids) == len(set(ids)), "esercizio ripetuto nella stessa seduta"
            if livello == 1:
                assert len(s["esercizi"]) <= 6  # V11
            for ex in s["esercizi"]:
                assert len(ex["settimane"]) == 4
                assert all(w["serie"] >= 1 for w in ex["settimane"])
                e = get_db().get(ex["esercizio"]["id"])
                assert e["livello"] <= livello + 1
    # nessun gruppo oltre 10 serie frazionarie per seduta nella prima settimana [GEN 2.3]
    for s in piano["analisi"]["settimane"][0]["sedute"]:
        assert not s["gruppi_oltre_tetto"], s


def test_stesso_seed_stesso_piano():
    prof = {**BASE, "giorni": 4, "esperienza": "intermedio"}
    a = genera_piano(prof, 12, seed=42)
    b = genera_piano(prof, 12, seed=42)
    assert senza_id(a) == senza_id(b)


def test_seed_diversi_danno_varieta():
    prof = {**BASE, "giorni": 4, "esperienza": "intermedio"}
    insiemi = [frozenset(ex["esercizio"]["id"] for ex in esercizi(genera_piano(prof, 4, seed=s))) for s in range(6)]
    assert len(set(insiemi)) >= 5


def test_esercizi_popolari_piu_frequenti():
    """La lat machine (popolarità 10) esce più spesso del pulldown alla macchina (5)."""
    c = Counter()
    for s in range(60):
        piano = genera_piano({**BASE, "giorni": 3, "esperienza": "novizio"}, 4, seed=s)
        c.update(ex["esercizio"]["id"] for ex in esercizi(piano) if ex["schema"] == "pull_verticale")
    assert c["lat_pulldown"] > c["machine_pulldown"]


def test_scarico_dimezza_serie_e_alza_rir():
    piano = genera_piano({**BASE, "giorni": 4, "esperienza": "intermedio"}, 4, seed=1)
    for ex in esercizi(piano):
        carico, scarico = ex["settimane"][2], ex["settimane"][3]
        assert scarico["tipo"] == "scarico"
        assert scarico["serie"] <= max(1, -(-carico["serie"] // 2))
        assert scarico["rir"] == 4


def test_principiante_senza_scarico_in_4_settimane_e_rir_alto():
    piano = genera_piano({**BASE, "giorni": 3, "esperienza": "principiante"}, 4, seed=1)
    for ex in esercizi(piano):
        assert all(w["tipo"] == "carico" for w in ex["settimane"])
        assert all(w["rir"] >= 2 for w in ex["settimane"])


def test_carichi_crescono_nel_blocco():
    piano = genera_piano({**BASE, "giorni": 4, "esperienza": "novizio"}, 4, seed=3)
    for ex in esercizi(piano):
        kg = [w["carico_kg"] for w in ex["settimane"] if w["tipo"] == "carico" and w["carico_kg"]]
        assert kg == sorted(kg)


def test_zona_prioritaria_aumenta_volume():
    prof = {**BASE, "giorni": 4, "esperienza": "intermedio"}
    base = genera_piano(prof, 4, seed=5)
    prio = genera_piano({**prof, "zone_prioritarie": ["braccia"]}, 4, seed=5)

    def vol(p, g):
        return next(r["serie"] for r in p["analisi"]["settimane"][0]["gruppi"] if r["gruppo"] == g)

    assert vol(prio, "bicipiti") > vol(base, "bicipiti")
    assert vol(prio, "tricipiti") > vol(base, "tricipiti")
    assert prio["parametri"]["target_volume"]["bicipiti"]["tier"] == "prioritario"


def test_limite_zone_prioritarie_principiante():
    piano = genera_piano({**BASE, "giorni": 3, "esperienza": "principiante", "zone_prioritarie": ["glutei", "braccia"]}, 4, seed=1)
    assert piano["parametri"]["zone_prioritarie"] == ["glutei"]
    assert any("in coda" in a for a in piano["avvisi"])


def test_sport_aggiunge_volume_mirato():
    prof = {**BASE, "giorni": 4, "esperienza": "novizio"}
    corsa = genera_piano({**prof, "sport": ["corsa"]}, 4, seed=2)
    t = corsa["parametri"]["target_volume"]
    assert t["glutei"]["tier"] == "sport" and t["glutei"]["sport"] == 2
    assert t["femorali"]["sport"] >= 1
    assert corsa["parametri"]["note_sport"]


def test_esercizi_esclusi_mai_presenti():
    escl = ["barbell_bench_press", "lat_pulldown", "leg_press", "back_squat_high_bar"]
    for s in range(10):
        piano = genera_piano({**BASE, "giorni": 4, "esperienza": "intermedio", "esercizi_esclusi": escl}, 8, seed=s)
        assert not {ex["esercizio"]["id"] for ex in esercizi(piano)} & set(escl)


def test_alternative_proposte():
    piano = genera_piano({**BASE, "giorni": 3, "esperienza": "novizio"}, 4, seed=9)
    for ex in esercizi(piano):
        if ex["ruolo"] in ("principale", "secondario"):
            assert ex["alternative"], ex["esercizio"]["id"]
            assert ex["esercizio"]["id"] not in {a["id"] for a in ex["alternative"]}


def test_blocchi_successivi_ruotano_accessori_ma_tengono_principali():
    piano = genera_piano({**BASE, "giorni": 4, "esperienza": "intermedio"}, 12, seed=11)
    b1, b2 = piano["blocchi"][0], piano["blocchi"][1]
    princ1 = [ex["esercizio"]["id"] for s in b1["sedute"] for ex in s["esercizi"] if ex["ruolo"] == "principale"]
    princ2 = [ex["esercizio"]["id"] for s in b2["sedute"] for ex in s["esercizi"] if ex["ruolo"] == "principale"]
    assert princ1 == princ2
    tutti1 = {ex["esercizio"]["id"] for ex in esercizi(piano, 0)}
    tutti2 = {ex["esercizio"]["id"] for ex in esercizi(piano, 1)}
    assert tutti1 != tutti2


def test_profilo_invalido():
    with pytest.raises(ProfileError):
        genera_piano({**BASE, "giorni": 9}, 4)
    with pytest.raises(ValueError):
        genera_piano({**BASE, "giorni": 3}, 5)


def test_giorni_oltre_il_massimo_per_livello():
    piano = genera_piano({**BASE, "giorni": 6, "esperienza": "principiante"}, 4, seed=1)
    assert piano["parametri"]["giorni_pesi"] == 4
    assert len(piano["blocchi"][0]["sedute"]) == 4


def test_piano_lungo_ruota_accessori_tra_blocchi():
    from generator.planner import genera_piano

    for seed in (5, 6, 7, 8):
        p = genera_piano({"sesso": "M", "eta": 30, "giorni": 3, "esperienza": "intermedio"}, 12, seed)
        ids = [
            {e["esercizio"]["id"] for s in b["sedute"] for e in s["esercizi"] if e["ruolo"] != "principale"}
            for b in p["blocchi"]
        ]
        # ogni blocco cambia almeno un terzo degli accessori, e il blocco 3 non torna uguale al blocco 1
        assert len(ids[1] - ids[0]) >= len(ids[0]) / 3
        assert len(ids[2] - ids[1]) >= len(ids[1]) / 3
        assert len(ids[2] & ids[0]) <= len(ids[0]) / 2


# ------------------------------------------------------------ focus sport e infortuni


def _ids(piano):
    return {e["esercizio"]["id"] for b in piano["blocchi"] for s in b["sedute"] for e in s["esercizi"]}


def test_focus_sport_cambia_boost_ed_esercizi():
    from generator.config import profilo_sport

    prof = {**BASE, "giorni": 4, "esperienza": "intermedio", "sport": ["calcio"]}
    pot = genera_piano({**prof, "focus_sport": "potenziamento"}, 4, seed=3)
    prev = genera_piano({**prof, "focus_sport": "prevenzione"}, 4, seed=3)
    bil = genera_piano(prof, 4, seed=3)
    assert bil["parametri"]["focus_sport"] == "bilanciato"
    assert prev["parametri"]["target_volume"]["femorali"]["sport"] == 2
    assert pot["parametri"]["target_volume"]["quadricipiti"]["sport"] == 1
    assert "quadricipiti" not in profilo_sport("calcio", "prevenzione")["boost"]
    # in prevenzione arrivano nordic e Copenhagen più spesso che in potenziamento
    prehab = {"nordic_curl", "short_lever_copenhagen_plank", "hip_adduction_machine", "seated_leg_curl"}
    n_prev = sum(len(_ids(genera_piano({**prof, "focus_sport": "prevenzione"}, 4, seed=s)) & prehab) for s in range(8))
    n_pot = sum(len(_ids(genera_piano({**prof, "focus_sport": "potenziamento"}, 4, seed=s)) & prehab) for s in range(8))
    assert n_prev > n_pot


def test_focus_sport_non_valido():
    with pytest.raises(ProfileError):
        genera_piano({**BASE, "sport": ["corsa"], "focus_sport": "boh"}, 4, seed=1)


def test_infortuni_tolgono_gli_esercizi_rischiosi():
    from generator.config import INFORTUNI
    from generator.db import get_db
    from generator.planner import esclusi_per_infortuni

    db = get_db()
    for inf in INFORTUNI:
        evitati = esclusi_per_infortuni([inf], db)
        for giorni in (3, 4, 5):
            for liv in ("novizio", "intermedio", "avanzato"):
                p = genera_piano({**BASE, "giorni": giorni, "esperienza": liv, "infortuni": [inf]}, 8, seed=giorni)
                presenti = _ids(p)
                assert not presenti & evitati, (inf, presenti & evitati)
                # anche le alternative "macchina occupata" rispettano l'infortunio
                alt = {a["id"] for b in p["blocchi"] for s in b["sedute"] for e in s["esercizi"] for a in e["alternative"]}
                assert not alt & evitati
                assert p["parametri"]["infortuni"][0]["id"] == inf


def test_lombare_esclude_carico_assiale_alto():
    p = genera_piano({**BASE, "giorni": 4, "esperienza": "avanzato", "infortuni": ["lombare"]}, 4, seed=5)
    for b in p["blocchi"]:
        for s in b["sedute"]:
            for e in s["esercizi"]:
                assert e["esercizio"].get("carico_assiale_colonna", "basso") != "alto"


def test_spalla_usa_landmine_al_posto_delle_spinte_sopra_la_testa():
    trovati = set()
    for seed in range(6):
        p = genera_piano({**BASE, "giorni": 4, "esperienza": "intermedio", "infortuni": ["spalla"]}, 4, seed=seed)
        trovati |= _ids(p)
    assert "half_kneeling_landmine_press" in trovati
    assert not trovati & {"barbell_overhead_press", "parallel_bar_dip", "shoulder_press_machine"}


def test_infortuni_multipli_e_avviso_pattern():
    p = genera_piano({**BASE, "giorni": 3, "esperienza": "intermedio", "infortuni": ["lombare", "spalla", "ginocchio", "polso"]}, 4, seed=2)
    assert p["blocchi"][0]["sedute"]
    assert any("infortun" in a.lower() for a in p["avvisi"])


def test_infortunio_non_valido():
    with pytest.raises(ProfileError):
        genera_piano({**BASE, "infortuni": ["testa"]}, 4, seed=1)


def test_tutti_gli_sport_e_focus_generano():
    from generator.config import GRUPPI_PRINCIPALI, SPORT

    ids = {e["id"] for e in get_db().esercizi}
    for sport, s in SPORT.items():
        for focus in ("potenziamento", "prevenzione"):
            r = s[focus]
            assert r["nota"] and set(r["esercizi_bonus"]) <= ids, (sport, focus)
            assert set(r["boost"]) <= set(GRUPPI_PRINCIPALI), (sport, focus)
        for focus in ("potenziamento", "prevenzione", "bilanciato"):
            p = genera_piano({**BASE, "giorni": 3, "esperienza": "intermedio", "sport": [sport], "focus_sport": focus}, 4, seed=1)
            assert p["parametri"]["note_sport"] and p["blocchi"][0]["sedute"]


def test_ppl_ogni_giorno_coerente():
    """Push / Pull / Legs: nessun esercizio fuori posto (gambe nel Pull, curl nel Push, tricipiti nel Pull...)."""
    trazione = {"dorsali", "spalle_posteriori", "bicipiti", "trapezio", "avambracci"}
    spinta = {"pettorali", "spalle_anteriori", "tricipiti"}
    gambe = {"quadricipiti", "glutei", "femorali", "polpacci", "adduttori"}
    for giorni in (3, 6):
        for zone in ([], ["braccia"], ["spalle"], ["polpacci"]):
            p = genera_piano(
                {"sesso": "M", "eta": 30, "altezza_cm": 178, "peso_kg": 75, "esperienza": "intermedio", "giorni": giorni,
                 "metodologia": "push_pull_legs", "zone_prioritarie": zone, "sport": ["arrampicata"]},
                8, seed=giorni,
            )
            for b in p["blocchi"]:
                for s in b["sedute"]:
                    tipo = s["nome"].split()[0]
                    for ex in s["esercizi"]:
                        e = ex["esercizio"]
                        if tipo == "Push":
                            assert not e["schema"].startswith("pull") and e.get("distretto") not in trazione | gambe, (s["nome"], e["nome"])
                        elif tipo == "Pull":
                            assert not e["schema"].startswith("push") and e.get("distretto") not in spinta | gambe, (s["nome"], e["nome"])
                        elif tipo == "Legs":
                            assert e["schema"] not in ("push_orizzontale", "push_verticale", "pull_orizzontale", "pull_verticale"), (s["nome"], e["nome"])



@pytest.mark.parametrize("metodologia,giorni", [("full_body", 3), ("upper_lower", 4), ("phul", 4), ("ulppl", 5), ("bro_split", 5)])
def test_ogni_split_giorni_coerenti(metodologia, giorni):
    """Upper senza gambe, Lower senza parte alta, split per distretto con solo i suoi muscoli."""
    sup = {"pettorali", "dorsali", "spalle_laterali", "spalle_posteriori", "spalle_anteriori", "bicipiti", "tricipiti", "trapezio", "avambracci"}
    gambe = {"squat", "hinge", "lunge"}
    solo = {
        "Petto": {"pettorali", "tricipiti", "spalle_anteriori"},
        "Dorso": {"dorsali", "spalle_posteriori", "bicipiti", "trapezio", "avambracci"},
        "Spalle": {"spalle_laterali", "spalle_posteriori", "spalle_anteriori", "trapezio"},
        "Braccia": {"bicipiti", "tricipiti", "avambracci"},
    }
    for zone in ([], ["spalle"], ["braccia"], ["polpacci"]):
        p = genera_piano(
            {"sesso": "M", "eta": 30, "altezza_cm": 178, "peso_kg": 75, "esperienza": "intermedio", "giorni": giorni,
             "metodologia": metodologia, "zone_prioritarie": zone, "sport": ["arrampicata"]},
            8, seed=giorni,
        )
        for b in p["blocchi"]:
            for s in b["sedute"]:
                tipo = s["nome"].split()[0]
                for ex in s["esercizi"]:
                    e, d = ex["esercizio"], ex["esercizio"].get("distretto")
                    if d is None or d == "addome":
                        continue
                    if tipo == "Upper":
                        assert e["schema"] not in gambe and d in sup, (s["nome"], e["nome"])
                    elif tipo in ("Lower", "Gambe"):
                        assert d not in sup, (s["nome"], e["nome"])
                    elif tipo in solo:
                        assert d in solo[tipo] or e["schema"].startswith(("push", "pull")), (s["nome"], e["nome"])
