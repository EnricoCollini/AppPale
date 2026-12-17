"""Grafica per la scheda di Google Play: icona 512 × 512 e feature graphic 1024 × 500.

    python app/tool/grafica_play.py [cartella]   (predefinita: app/play)
"""

import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parent))
from icona_pale import BORDO, SFONDO, centra, pale  # noqa: E402

APP = Path(__file__).resolve().parents[1]
BG = (18, 15, 31, 255)
GIALLO = (255, 206, 64, 255)
ROSSO = (232, 72, 58, 255)
CIANO = (79, 216, 232, 255)
TESTO = (241, 238, 255, 255)
MUTED = (164, 156, 200, 255)
PIXEL = APP / "assets/fonts/PressStart2P-Regular.ttf"
CORPO = APP / "assets/fonts/PixelifySans.ttf"


def sprite(nome: str, frame: int, lato: int) -> Image.Image:
    s = Image.open(APP / f"assets/animazioni/sprite/{nome}.png").convert("RGBA")
    f = s.crop((frame * 64, 0, frame * 64 + 64, 64))
    return f.resize((lato, lato), Image.NEAREST)


def icona(cartella: Path) -> None:
    tela = Image.new("RGBA", (512, 512), SFONDO)  # Play arrotonda gli angoli da solo
    centra(tela, pale(352), alza=0.0)
    tela.convert("RGB").save(cartella / "icona-512.png")


def testo_ombra(d: ImageDraw.ImageDraw, xy, s, font, colore, ombra=None, passo=6):
    if ombra:
        d.text((xy[0] + passo, xy[1] + passo), s, font=font, fill=ombra)
    d.text(xy, s, font=font, fill=colore)


def feature(cartella: Path) -> None:
    w, h = 1024, 500
    tela = Image.new("RGBA", (w, h), BG)
    d = ImageDraw.Draw(tela)
    rnd = random.Random(7)
    for _ in range(70):  # stelline a pixel
        x, y = rnd.randrange(0, w, 4), rnd.randrange(0, h, 4)
        c = rnd.choice([BORDO, MUTED, (61, 52, 104, 255)])
        d.rectangle([x, y, x + 3, y + 3], fill=c)
    # pavimento
    d.rectangle([0, h - 70, w, h], fill=(24, 20, 42, 255))
    d.rectangle([0, h - 74, w, h - 70], fill=BORDO)

    titolo = ImageFont.truetype(str(PIXEL), 64)
    sotto = ImageFont.truetype(str(PIXEL), 26)
    corpo = ImageFont.truetype(str(CORPO), 34)
    testo_ombra(d, (56, 70), "APPPALE", titolo, GIALLO, ROSSO)
    testo_ombra(d, (60, 160), "ARCADE", sotto, CIANO)
    d.text((58, 220), "Il tuo piano di palestra,", font=corpo, fill=TESTO)
    d.text((58, 262), "adattato settimana dopo settimana.", font=corpo, fill=TESTO)
    # "PREMI START"
    d.rectangle([58, 330, 338, 384], fill=GIALLO)
    d.rectangle([58, 384, 342, 388], fill=(7, 5, 13, 255))
    d.rectangle([338, 334, 342, 388], fill=(7, 5, 13, 255))
    d.text((80, 346), "START \u25b6", font=ImageFont.truetype(str(PIXEL), 22), fill=(26, 19, 0, 255))

    # a destra: squat e Pale che tifa
    s = sprite("squat_bilanciere", 8, 256)
    tela.alpha_composite(s, (676, h - 74 - 256 + 16))
    p = pale(176)
    tela.alpha_composite(p, (w - p.width - 24, h - 74 - p.height + 6))
    # fumetto
    fum = ImageFont.truetype(str(CORPO), 30)
    bx, by = 810, 150
    d.rectangle([bx, by, bx + 190, by + 74], fill=TESTO, outline=(7, 5, 13, 255), width=4)
    d.polygon([(bx + 120, by + 74), (bx + 150, by + 74), (bx + 140, by + 104)], fill=TESTO)
    d.text((bx + 16, by + 18), "Dai che ce la fai!", font=ImageFont.truetype(str(CORPO), 22), fill=(26, 19, 0, 255))
    del fum
    tela.convert("RGB").save(cartella / "feature-graphic-1024x500.png")


def main() -> None:
    cartella = Path(sys.argv[1]) if len(sys.argv) > 1 else APP / "play"
    cartella.mkdir(parents=True, exist_ok=True)
    icona(cartella)
    feature(cartella)


if __name__ == "__main__":
    main()
