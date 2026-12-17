"""Genera le animazioni pixel art degli esercizi a partire dalle pose.

Sorgenti:  shared/animazioni/sorgenti/*.json   (pose a keyframe, scritte a mano)
Uscita:    shared/animazioni/sprite/<id>.png   (sprite sheet: frame 64x64 in fila)
           shared/animazioni/indice.json       (esercizio -> animazione, frame, fps)

L'indice e gli sprite sono gli unici file che leggono la webapp e l'app: il
formato delle pose serve solo a questo script.

Uso:
    python backend/scripts/build_animazioni.py            # tutte
    python backend/scripts/build_animazioni.py panca      # solo i file che contengono "panca"
    python backend/scripts/build_animazioni.py --gif      # anche le GIF di anteprima (non versionate)
    python backend/scripts/build_animazioni.py --pose     # tavola con i keyframe, per controllare le pose

Formato di un file sorgente (una famiglia di movimento):

{
  "id": "panca_piana",              # id dell'animazione (se non ci sono varianti)
  "esercizi": ["barbell_bench_press"],
  "vista": "lato",                  # "lato" (guarda a destra) o "fronte"
  "ancora": {"tipo": "anca", "xy": [30, 40]},
  "fps": 10,
  "attrezzi": [ ... ],              # vedi PRIMITIVE più sotto
  "keyframes": [
    {"pose": {"busto": -90, "braccio": 180, ...}, "passi": 8, "pausa": 3},
    ...
  ],
  "varianti": [                     # opzionale: stessa famiglia, attrezzi o pose diverse
    {"id": "panca_piana_manubri", "esercizi": [...], "attrezzi": [...], "delta": {"busto": 20}}
  ]
}

Angoli in gradi, direzione assoluta del segmento dal giunto prossimale a
quello distale: 0 = giù, 90 = avanti (destra), 180 = su, -90 = indietro.
Giunti: busto (anca->spalla), braccio (spalla->gomito), avambraccio
(gomito->mano), coscia (anca->ginocchio), tibia (ginocchio->caviglia),
piede (caviglia->punta, 90 = piatto). Il suffisso 2 indica l'arto lontano;
se manca copia quello vicino (nella vista "fronte" lo specchia).
dx, dy spostano tutto il personaggio (interpolati come gli angoli).
Una "pausa" ripete il keyframe per quel numero di frame. "spalle" alza le
spalle lungo il busto (scrollate).

Ancore: caviglia, punta, ginocchio, anca, mano (il giunto vicino resta fermo in xy).
Con "braccia_solidali": true gli angoli di braccio e avambraccio sono relativi al
busto (0 = lungo il busto verso le anche).

Il riquadro è 64x64, il pavimento parte da y=60 (una caviglia in piedi sta a y=58).

PRIMITIVE degli attrezzi ("su" = giunto a cui sono attaccati: mano, mano2,
gomito, spalla, anca, ginocchio, caviglia, punta...; senza "su" sono fissi e
stanno dietro il personaggio; "davanti"/"dietro" forzano l'ordine):
  panca       {"x": [x0, x1], "y": y}                 panca con le gambe
  segmento    {"da": [x,y], "a": [x,y], "colore", "spessore", "gambe"}  (relativo a "su" se c'è)
  rett        {"xy": [x0,y0,x1,y1], "colore"}         blocchi, colonne, schienali
  leva        {"perno": [x,y], "su"}                  braccio di una macchina
  cavo        {"da": [x,y], "su", "colore"}           cavo dalla carrucola al giunto (o elastico)
  bilanciere  {"su", "off", "raggio"}                 disco visto di lato
  manubrio    {"su", "off", "raggio"}
  kettlebell  {"su"}
  disco       {"su", "off", "raggio", "colore"}       cuscinetti, zavorre
  sbarra      {"xy": [x,y], "supporto"}
  asta        {"da": "mano2", "a": "mano", "colore", "sporgenza", "dischi"}  bilanciere visto di fronte
                                                      (o elastico tra due giunti: sporgenza 0, dischi false)
  barra       {"su", "raggio"}                        impugnatura vista di lato
Colori: chiavi di PAL o [r, g, b].
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
DIR = ROOT / "shared" / "animazioni"
SORGENTI = DIR / "sorgenti"
SPRITE = DIR / "sprite"
INDICE = DIR / "indice.json"
ESERCIZI = ROOT / "backend" / "data" / "esercizi.json"
MOBILITA = ROOT / "backend" / "data" / "mobilita.json"  # riscaldamento, mobilità e defaticamento

W = H = 64
PAVIMENTO = 60  # prima riga del pavimento

PAL = {
    "pavimento": (52, 56, 86),
    "pavimento2": (70, 76, 114),
    "metallo": (196, 206, 222),
    "metallo2": (120, 130, 152),
    "disco": (40, 40, 52),
    "legno": (150, 96, 62),
    "imbottitura": (60, 62, 82),
    "telaio": (98, 108, 130),
    "cavo": (220, 220, 220),
    "contorno": (22, 14, 28),
    "occhio": (28, 20, 32),
}

# tinte del personaggio: (ombra, base, luce)
TINTE = {
    "pelle": ((206, 132, 100), (247, 192, 146), (255, 224, 186)),
    "maglia": ((160, 40, 52), (226, 72, 58), (255, 132, 88)),
    "pantaloncini": ((30, 38, 82), (46, 62, 122), (74, 98, 172)),
    "capelli": ((48, 28, 30), (84, 50, 42), (132, 82, 56)),
    "fascia": ((210, 150, 30), (255, 206, 64), (255, 238, 150)),
    "scarpa": ((150, 150, 166), (236, 236, 230), (255, 255, 255)),
    "suola": ((30, 30, 40), (60, 60, 72), (90, 90, 100)),
}
LUCE = (-0.55, -0.83)  # luce in alto a sinistra, fissa sullo schermo

L = {"busto": 12, "collo": 1, "testa": 6.5, "braccio": 7, "avambraccio": 7, "coscia": 9, "tibia": 9, "piede": 4}
GIUNTI = ["busto", "braccio", "avambraccio", "coscia", "tibia", "piede"]
DEFAULT = {"busto": 180, "braccio": 0, "avambraccio": 0, "coscia": 0, "tibia": 0, "piede": 90, "dx": 0, "dy": 0, "spalle": 0}


# ---------------------------------------------------------------------------
# Cinematica
# ---------------------------------------------------------------------------
def vers(a: float) -> tuple[float, float]:
    r = math.radians(a)
    return math.sin(r), math.cos(r)


def piu(p, a, l):
    s, c = vers(a)
    return (p[0] + s * l, p[1] + c * l)


def meno(p, a, l):
    return piu(p, a, -l)


def completa(pose: dict, vista: str) -> dict:
    """Valori mancanti: default per il lato vicino, copia (o specchio) per il lontano."""
    p = {**DEFAULT, **pose}
    for g in GIUNTI:
        if g + "2" not in p:
            if vista == "fronte" and g != "busto":
                p[g + "2"] = 2 * (p["busto"] - 180) - p[g]
            else:
                p[g + "2"] = p[g]
    return p


def cinematica(pose: dict, ancora: dict, vista: str, solidali: bool = False) -> dict:
    """Posizioni dei giunti. In vista laterale i due arti partono dallo stesso
    punto; di fronte spalle e anche sono distanziate. Con solidali=True gli
    angoli delle braccia sono relativi al busto (seguono il busto quando si piega)."""
    p = dict(pose)
    if solidali:
        for g in ("braccio", "avambraccio", "braccio2", "avambraccio2"):
            p[g] += p["busto"] - 180
    tipo, xy = ancora["tipo"], (ancora["xy"][0] + p["dx"], ancora["xy"][1] + p["dy"])
    perp = vers(p["busto"] - 90)  # verso destra rispetto al busto, di fronte: lato vicino = destra di chi guarda
    off_anca = 3 if vista == "fronte" else 0
    off_spalla = 5 if vista == "fronte" else 0

    def lato(punto, off, segno):
        return (punto[0] + perp[0] * off * segno, punto[1] + perp[1] * off * segno)

    j: dict = {}
    if tipo in ("caviglia", "punta", "ginocchio"):
        if tipo == "punta":
            j["punta"] = xy
            j["caviglia"] = meno(xy, p["piede"], L["piede"])
        elif tipo == "caviglia":
            j["caviglia"] = xy
        if tipo == "ginocchio":
            j["ginocchio"] = xy
        else:
            j["ginocchio"] = meno(j["caviglia"], p["tibia"], L["tibia"])
        anca_v = meno(j["ginocchio"], p["coscia"], L["coscia"])
        j["anca"] = lato(anca_v, off_anca, -1)
    elif tipo == "anca":
        j["anca"] = xy
    elif tipo == "mano":
        gomito = meno(xy, p["avambraccio"], L["avambraccio"])
        spalla_v = meno(gomito, p["braccio"], L["braccio"])
        spalla = lato(spalla_v, off_spalla, -1)
        j["anca"] = meno(spalla, p["busto"], L["busto"])
    else:
        raise ValueError(f"ancora sconosciuta: {tipo}")

    j["spalla"] = piu(j["anca"], p["busto"], L["busto"])
    j["testa"] = piu(j["spalla"], p["busto"], L["collo"] + L["testa"])
    for suf, segno in (("", 1), ("2", -1)):
        anca = lato(j["anca"], off_anca, segno)
        spalla = lato(piu(j["spalla"], p["busto"], p["spalle"]), off_spalla, segno)
        j["anca" + suf + "_l"] = anca
        j["spalla" + suf + "_l"] = spalla
        j["ginocchio" + suf] = piu(anca, p["coscia" + suf], L["coscia"])
        j["caviglia" + suf] = piu(j["ginocchio" + suf], p["tibia" + suf], L["tibia"])
        j["punta" + suf] = piu(j["caviglia" + suf], p["piede" + suf], L["piede"])
        j["gomito" + suf] = piu(spalla, p["braccio" + suf], L["braccio"])
        j["mano" + suf] = piu(j["gomito" + suf], p["avambraccio" + suf], L["avambraccio"])
    return j


# ---------------------------------------------------------------------------
# Disegno
# ---------------------------------------------------------------------------
def R(p):
    return (int(round(p[0])), int(round(p[1])))


def segmento(dr, a, b, col, w):
    a, b = R(a), R(b)
    dr.line([a, b], fill=col, width=w)
    if w >= 3:  # estremi arrotondati
        r = (w - 1) / 2
        for q in (a, b):
            dr.ellipse([q[0] - r, q[1] - r, q[0] + r, q[1] + r], fill=col)


def cerchio(dr, c, r, col, bordo=None):
    c = (round(c[0] * 2) / 2, round(c[1] * 2) / 2)
    dr.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], fill=col, outline=bordo)


def colore(nome):
    return PAL[nome] if isinstance(nome, str) else tuple(nome)


def disegna_attrezzo(dr, a: dict, j: dict):
    t = a["tipo"]
    base = j.get(a["su"]) if a.get("su") else (0, 0)
    rel = lambda p: (base[0] + p[0], base[1] + p[1])  # noqa: E731
    if t == "panca":
        x0, x1, y = a["x"][0], a["x"][1], a["y"]
        segmento(dr, (x0, y), (x1, y), PAL["imbottitura"], 3)
        for x in (x0 + 2, x1 - 2):
            dr.line([(x, y + 2), (x, PAVIMENTO - 1)], fill=PAL["metallo2"], width=1)
    elif t == "segmento":
        segmento(dr, rel(a["da"]), rel(a["a"]), colore(a.get("colore", "telaio")), a.get("spessore", 2))
        if a.get("gambe"):
            for q in (rel(a["da"]), rel(a["a"])):
                dr.line([R((q[0], q[1] + 1)), (R(q)[0], PAVIMENTO - 1)], fill=PAL["metallo2"], width=1)
    elif t == "rett":
        x0, y0, x1, y1 = a["xy"]
        p0, p1 = rel((x0, y0)), rel((x1, y1))
        dr.rectangle([R(p0), R(p1)], fill=colore(a.get("colore", "telaio")))
    elif t == "leva":  # asta da un perno fisso a un giunto (macchine)
        segmento(dr, tuple(a["perno"]), j[a["su"]], colore(a.get("colore", "metallo2")), a.get("spessore", 2))
        cerchio(dr, tuple(a["perno"]), 1.5, PAL["metallo"])
    elif t == "cavo":
        da = tuple(a["da"])
        dr.line([R(da), R(j[a["su"]])], fill=colore(a.get("colore", "cavo")), width=1)
        cerchio(dr, da, 1.5, PAL["metallo"], PAL["metallo2"])
        cerchio(dr, j[a["su"]], 1.2, PAL["disco"])
    elif t == "bilanciere":
        c = rel(a.get("off", (0, 0)))
        cerchio(dr, c, a.get("raggio", 6), PAL["disco"], PAL["metallo2"])
        dr.point(R(c), fill=PAL["metallo"])
    elif t == "manubrio":
        cerchio(dr, rel(a.get("off", (0, 0))), a.get("raggio", 3), PAL["disco"], PAL["metallo2"])
    elif t == "kettlebell":
        c = (base[0], base[1] + 3)
        cerchio(dr, c, 3, PAL["disco"])
        dr.arc([R((base[0] - 2, base[1] - 1)), R((base[0] + 2, base[1] + 2))], 180, 360, fill=PAL["metallo2"])
    elif t == "disco":
        cerchio(dr, rel(a.get("off", (0, 0))), a.get("raggio", 2.5), colore(a.get("colore", "imbottitura")))
    elif t == "sbarra":
        x, y = a["xy"]
        if a.get("supporto", True):
            dr.line([(x, 0), (x, y)], fill=PAL["telaio"], width=1)
        cerchio(dr, (x, y), 1.5, PAL["metallo"], PAL["metallo2"])
    elif t == "asta":  # bilanciere visto di fronte, da una mano all'altra
        a0, a1 = j[a.get("da", "mano2")], j[a.get("a", "mano")]
        vx, vy = a1[0] - a0[0], a1[1] - a0[1]
        n = math.hypot(vx, vy) or 1
        ux, uy = vx / n, vy / n
        e = a.get("sporgenza", 6)
        p0, p1 = (a0[0] - ux * e, a0[1] - uy * e), (a1[0] + ux * e, a1[1] + uy * e)
        segmento(dr, p0, p1, colore(a.get("colore", "metallo")), 1)
        if a.get("dischi", True):
            for q, sg in ((p0, 1), (p1, -1)):
                c = (q[0] + ux * 2 * sg, q[1] + uy * 2 * sg)
                segmento(dr, (c[0] - uy * 5, c[1] + ux * 5), (c[0] + uy * 5, c[1] - ux * 5), PAL["disco"], 3)
    elif t == "barra":  # barra vista di lato attaccata a un giunto (trap bar, lat machine...)
        cerchio(dr, base, a.get("raggio", 1.5), PAL["metallo"], PAL["metallo2"])
    else:
        raise ValueError(f"attrezzo sconosciuto: {t}")


def scuro(tinta):
    return tuple(tuple(int(c * 0.72) for c in col) for col in tinta)


def colora(px, x, y, tinta, s):
    """s = quanto il punto guarda la luce (-1..1): ombra, base o luce."""
    if 0 <= x < W and 0 <= y < H:
        px[x, y] = (tinta[2] if s > 0.45 else tinta[0] if s < -0.3 else tinta[1]) + (255,)


def capsula(px, a, b, r0, r1, tinte):
    """Arto pieno con ombreggiatura. tinte: [(t_fine, tinta), ...] lungo il segmento."""
    ax, ay = a
    vx, vy = b[0] - ax, b[1] - ay
    l2 = vx * vx + vy * vy or 1e-6
    r = max(r0, r1)
    for y in range(int(min(ay, b[1]) - r - 1), int(max(ay, b[1]) + r + 2)):
        for x in range(int(min(ax, b[0]) - r - 1), int(max(ax, b[0]) + r + 2)):
            px_, py_ = x + 0.5, y + 0.5
            t = max(0.0, min(1.0, ((px_ - ax) * vx + (py_ - ay) * vy) / l2))
            qx, qy = ax + vx * t, ay + vy * t
            dx, dy = px_ - qx, py_ - qy
            d = math.hypot(dx, dy)
            rr = r0 + (r1 - r0) * t
            if d > rr:
                continue
            tinta = next(ti for tf, ti in tinte if t <= tf)
            sh = (dx * LUCE[0] + dy * LUCE[1]) / d * (d / rr) if d > 0 else 0
            colora(px, x, y, tinta, sh)


def palla(px, c, r, tinta):
    capsula(px, c, (c[0] + 0.01, c[1]), r, r, [(1, tinta)])


def testa(px, c, su, avanti, fronte, scura=False):
    r = L["testa"]
    pelle, capelli, fascia = TINTE["pelle"], TINTE["capelli"], TINTE["fascia"]
    for y in range(int(c[1] - r - 3), int(c[1] + r + 4)):
        for x in range(int(c[0] - r - 3), int(c[0] + r + 4)):
            dx, dy = x + 0.5 - c[0], y + 0.5 - c[1]
            d = math.hypot(dx, dy)
            u = dx * su[0] + dy * su[1]  # verso la cima della testa
            f = dx * avanti[0] + dy * avanti[1]  # verso la faccia
            ang = math.atan2(u, f)
            if fronte:
                zona_capelli = u > 1.2 or (abs(f) > 5.2 and u > -2.5)
            else:
                zona_capelli = (u > 0.8 and not (f > 4.2 and u < 2.2)) or f < -1.8
            r_capelli = r + 1.1 + 0.7 * math.sin(ang * 6)
            sh = (dx * LUCE[0] + dy * LUCE[1]) / max(d, 1e-6) * min(1, d / r)
            if d <= r and not zona_capelli:
                colora(px, x, y, pelle, sh)
            elif (d <= r or d <= r_capelli and (u > 0 or f < -2)) and zona_capelli:
                colora(px, x, y, fascia if 1.6 <= u <= 3.2 and d <= r + 0.6 else capelli, sh)

    def punto(du, df, col):
        q = (c[0] + su[0] * du + avanti[0] * df, c[1] + su[1] * du + avanti[1] * df)
        x, y = int(math.floor(q[0])), int(math.floor(q[1]))
        if 0 <= x < W and 0 <= y < H:
            px[x, y] = col + (255,)

    if fronte:
        for df in (-2.5, 2.5):
            punto(-0.2, df, PAL["occhio"])
            punto(-1.2, df, PAL["occhio"])
        punto(-3.6, 0, pelle[0])
    else:
        punto(-0.2, 3.6, PAL["occhio"])
        punto(-1.2, 3.6, PAL["occhio"])
        punto(-3.6, 4.6, pelle[0])
        punto(-0.8, -0.6, pelle[0])  # orecchio


def disegna_personaggio(img, j: dict, vista: str, pose: dict):
    fronte = vista == "fronte"
    px = img.load()

    def gamba(suf, scura):
        t = {k: scuro(v) if scura else v for k, v in TINTE.items()}
        capsula(px, j["anca" + suf + "_l"], j["ginocchio" + suf], 3.4, 2.9, [(0.75, t["pantaloncini"]), (1, t["pelle"])])
        capsula(px, j["ginocchio" + suf], j["caviglia" + suf], 2.7, 2.2, [(0.8, t["pelle"]), (1, t["scarpa"])])
        capsula(px, j["caviglia" + suf], j["punta" + suf], 2.3, 2.0, [(1, t["scarpa"])])

    def braccio(suf, scura):
        t = {k: scuro(v) if scura else v for k, v in TINTE.items()}
        capsula(px, j["spalla" + suf + "_l"], j["gomito" + suf], 2.8, 2.3, [(0.5, t["maglia"]), (1, t["pelle"])])
        capsula(px, j["gomito" + suf], j["mano" + suf], 2.2, 2.0, [(1, t["pelle"])])
        palla(px, j["mano" + suf], 2.3, t["pelle"])

    if not fronte:
        braccio("2", True)
        gamba("2", True)
    else:
        gamba("2", False)
        gamba("", False)
    r_anca, r_spalla = (5.5, 6.5) if fronte else (4.2, 5.0)
    capsula(px, j["anca"], j["spalla"], r_anca, r_spalla, [(0.22, TINTE["pantaloncini"]), (1, TINTE["maglia"])])
    su = vers(pose["busto"])
    testa(px, j["testa"], su, vers(pose["busto"] - 90), fronte)
    if not fronte:
        gamba("", False)
    braccio("", False)
    if fronte:
        braccio("2", False)


def frame(anim: dict, pose: dict) -> Image.Image:
    vista = anim.get("vista", "lato")
    j = cinematica(pose, anim["ancora"], vista, anim.get("braccia_solidali", False))
    sfondo = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ds = ImageDraw.Draw(sfondo)
    ds.rectangle([0, PAVIMENTO, W, H], fill=PAL["pavimento"])
    ds.line([(0, PAVIMENTO), (W, PAVIMENTO)], fill=PAL["pavimento2"])

    figura = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    df = ImageDraw.Draw(figura)
    attrezzi = anim.get("attrezzi", [])
    lontani = lambda a: (a.get("su") or "").endswith("2")  # noqa: E731
    fissi = [a for a in attrezzi if not a.get("su") and not a.get("davanti") and a["tipo"] not in ("leva", "cavo")]
    for a in fissi:
        disegna_attrezzo(df, a, j)
    for a in attrezzi:
        if a.get("dietro") or (lontani(a) and a not in fissi):
            disegna_attrezzo(df, a, j)
    disegna_personaggio(figura, j, vista, pose)
    for a in attrezzi:
        if a in fissi or a.get("dietro") or lontani(a):
            continue
        disegna_attrezzo(df, a, j)

    # contorno scuro di 1 px attorno a personaggio e attrezzi (stile arcade)
    alfa = figura.getchannel("A")
    bordo = alfa.filter(ImageFilter.MaxFilter(3))
    contorno = Image.new("RGBA", (W, H), PAL["contorno"] + (255,))
    sfondo.paste(contorno, (0, 0), bordo)
    sfondo.alpha_composite(figura)
    return sfondo


def ease(t: float) -> float:
    return t * t * (3 - 2 * t)


def interpola(a: dict, b: dict, t: float) -> dict:
    return {k: a[k] + (b[k] - a[k]) * t for k in a}


def pose_frame(anim: dict) -> list[dict]:
    vista = anim.get("vista", "lato")
    delta = anim.get("delta", {})
    kf = []
    for k in anim["keyframes"]:
        p = completa(k["pose"], vista)
        for g, d in delta.items():
            p[g] += d
            if g + "2" in p and g + "2" not in k["pose"] and g not in ("dx", "dy"):
                p[g + "2"] += d if vista != "fronte" else -d
        kf.append((p, k.get("passi", 6), k.get("pausa", 0)))
    out = []
    for i, (p, passi, pausa) in enumerate(kf):
        q = kf[(i + 1) % len(kf)][0]
        out += [p] * pausa
        for s in range(passi):
            out.append(interpola(p, q, ease(s / passi)))
    return out


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
def animazioni(sorgente: dict) -> list[dict]:
    base = {k: v for k, v in sorgente.items() if k != "varianti"}
    if not sorgente.get("varianti"):
        return [base]
    return [{**base, **v} for v in sorgente["varianti"]]


def main(argv: list[str]) -> None:
    filtro = [a for a in argv if not a.startswith("--")]
    gif, tavola = "--gif" in argv, "--pose" in argv
    SPRITE.mkdir(parents=True, exist_ok=True)
    catalogo = {e["id"] for e in json.loads(ESERCIZI.read_text(encoding="utf-8"))["esercizi"]}
    # anche i movimenti di riscaldamento e mobilità: stesso indice, stessi id del piano
    catalogo |= {m["id"] for m in json.loads(MOBILITA.read_text(encoding="utf-8"))["mobilita"]}
    indice = {"versione": 1, "frame": [W, H], "animazioni": {}, "esercizi": {}}
    anteprime = []
    for f in sorted(SORGENTI.glob("*.json")):
        sorgente = json.loads(f.read_text(encoding="utf-8"))
        for anim in animazioni(sorgente):
            aid = anim["id"]
            if aid in indice["animazioni"]:
                raise SystemExit(f"{f.name}: animazione {aid} definita due volte")
            for eid in anim.get("esercizi", []):
                if eid not in catalogo:
                    raise SystemExit(f"{f.name}: esercizio {eid} non è nel catalogo")
                if eid in indice["esercizi"]:
                    raise SystemExit(f"{f.name}: {eid} ha già l'animazione {indice['esercizi'][eid]}")
                indice["esercizi"][eid] = aid
            pose = pose_frame(anim)
            indice["animazioni"][aid] = {
                "file": f"sprite/{aid}.png",
                "n_frame": len(pose),
                "fps": anim.get("fps", 10),
                "vista": anim.get("vista", "lato"),
            }
            if filtro and not any(x in f.stem or x in aid for x in filtro):
                if (SPRITE / f"{aid}.png").exists():
                    continue
            frames = [frame(anim, p) for p in pose]
            sheet = Image.new("RGBA", (W * len(frames), H), (0, 0, 0, 0))
            for i, im in enumerate(frames):
                sheet.paste(im, (i * W, 0))
            sheet.save(SPRITE / f"{aid}.png")
            if gif:
                big = [im.resize((W * 3, H * 3), Image.NEAREST) for im in frames]
                bg = [Image.alpha_composite(Image.new("RGBA", im.size, (24, 20, 37, 255)), im).convert("RGB") for im in big]
                (DIR / "anteprime").mkdir(exist_ok=True)
                bg[0].save(DIR / "anteprime" / f"{aid}.gif", save_all=True, append_images=bg[1:],
                           duration=1000 // anim.get("fps", 10), loop=0)
            if tavola:
                kp = [completa(k["pose"], anim.get("vista", "lato")) for k in anim["keyframes"]]
                for g, d in anim.get("delta", {}).items():
                    for p in kp:
                        p[g] += d
                anteprime.append((aid, [frame(anim, p) for p in kp]))
            print(f"{aid:34s} {len(frames):3d} frame  {(SPRITE / f'{aid}.png').stat().st_size / 1024:5.1f} KB")
    indice["esercizi"] = dict(sorted(indice["esercizi"].items()))
    INDICE.write_text(json.dumps(indice, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    mancanti = sorted(catalogo - set(indice["esercizi"]))
    print(f"\n{len(indice['animazioni'])} animazioni, {len(indice['esercizi'])}/{len(catalogo)} esercizi coperti")
    if mancanti:
        print("senza animazione:", ", ".join(mancanti))
    if tavola and anteprime:
        cols = max(len(fr) for _, fr in anteprime)
        img = Image.new("RGBA", (cols * (W + 2), len(anteprime) * (H + 2)), (24, 20, 37, 255))
        for r, (_, fr) in enumerate(anteprime):
            for c, im in enumerate(fr):
                img.alpha_composite(im, (c * (W + 2), r * (H + 2)))
        out = DIR / "anteprime"
        out.mkdir(exist_ok=True)
        img.resize((img.width * 3, img.height * 3), Image.NEAREST).save(out / "pose.png")
        print("tavola dei keyframe:", out / "pose.png")


if __name__ == "__main__":
    main(sys.argv[1:])
