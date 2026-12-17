"""Icona dell'app AppPale Arcade: Pale, la mascotte pixel art di lib/mascotte.dart.

Scrive le icone Android (classica, adattiva con sfondo e primo piano, monocromatica
per le icone a tema di Android 13+) e l'immagine dello splash.

    python app/tool/icona_pale.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

# stessa griglia di lib/mascotte.dart (_corpo)
CORPO = [
    "....oooooooo....",
    "...oyyyyyyyyo...",
    "...oyo....oyo...",
    "...oyo....oyo...",
    "..oooooooooooo..",
    ".oyyyyyyyyyyyyo.",
    "oyyhyyyyyyyyyyyo",
    "oyhyyyyyyyyyyyyo",
    "oyyyweyyyyweyyyo",
    "oyyyeeyyyyeeyyyo",
    "oyppyyymmyyyppyo",
    "oyyyyyyyyyyyyyyo",
    ".oyyyyyyyyyyyyo.",
    "..oooooooooooo..",
]
COLORI = {
    "o": (7, 5, 13, 255),  # Arcade.ombra
    "y": (255, 206, 64, 255),  # Arcade.giallo
    "h": (255, 243, 196, 255),
    "e": (7, 5, 13, 255),
    "w": (255, 255, 255, 255),
    "p": (255, 143, 163, 255),
    "m": (232, 72, 58, 255),  # Arcade.rosso
}
SFONDO = (40, 33, 72, 255)  # Arcade.card2: il contorno scuro di Pale si stacca
BORDO = (61, 52, 104, 255)  # Arcade.bordo
RES = Path(__file__).resolve().parents[1] / "android/app/src/main/res"
DENSITA = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def pale(lato_px: int, monocromo: bool = False) -> Image.Image:
    """Pale a pixel netti, largo circa lato_px (multiplo intero della griglia)."""
    px = max(1, lato_px // 16)
    img = Image.new("RGBA", (16 * px, 15 * px), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for r, riga in enumerate(CORPO):
        for c, ch in enumerate(riga):
            if ch == ".":
                continue
            colore = (255, 255, 255, 255) if monocromo else COLORI[ch]
            if monocromo and ch in "e":  # gli occhi restano vuoti: si legge come una faccia
                continue
            d.rectangle([c * px, r * px, (c + 1) * px - 1, (r + 1) * px - 1], fill=colore)
    if not monocromo:
        # ombra a terra, come nell'app
        d.rectangle([2 * px, 14 * px + px // 5, 14 * px - 1, 15 * px - 1 - px // 5], fill=(7, 5, 13, 160))
    return img


def centra(tela: Image.Image, figura: Image.Image, alza: float = 0.0) -> Image.Image:
    x = (tela.width - figura.width) // 2
    y = (tela.height - figura.height) // 2 - int(alza * tela.height)
    tela.alpha_composite(figura, (x, y))
    return tela


def scrivi(img: Image.Image, percorso: Path) -> None:
    percorso.parent.mkdir(parents=True, exist_ok=True)
    img.save(percorso)


def main() -> None:
    for nome, f in DENSITA.items():
        # icona classica (Android < 8): riquadro scuro con bordo e Pale grande
        lato = round(48 * f)
        tela = Image.new("RGBA", (lato, lato), (0, 0, 0, 0))
        d = ImageDraw.Draw(tela)
        r = max(2, lato // 8)
        d.rounded_rectangle([0, 0, lato - 1, lato - 1], radius=r, fill=SFONDO, outline=BORDO, width=max(1, lato // 32))
        scrivi(centra(tela, pale(int(lato * 0.72))), RES / f"mipmap-{nome}/ic_launcher.png")

        # adattiva: 108 dp, area sicura 66 dp al centro
        lato = round(108 * f)
        fg = centra(Image.new("RGBA", (lato, lato), (0, 0, 0, 0)), pale(int(lato * 0.56)))
        scrivi(fg, RES / f"mipmap-{nome}/ic_launcher_foreground.png")
        mono = centra(Image.new("RGBA", (lato, lato), (0, 0, 0, 0)), pale(int(lato * 0.56), monocromo=True))
        scrivi(mono, RES / f"mipmap-{nome}/ic_launcher_monochrome.png")

        # splash: Pale al centro dello sfondo scuro
        lato = round(96 * f)
        scrivi(centra(Image.new("RGBA", (lato, lato), (0, 0, 0, 0)), pale(lato)), RES / f"drawable-{nome}/splash_pale.png")

    (RES / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
    (RES / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )
    (RES / "values/colors.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#282148</color>\n'
        '    <color name="sfondo_arcade">#120F1F</color>\n'
        "</resources>\n",
        encoding="utf-8",
    )
    splash = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Splash di avvio: Pale sullo sfondo arcade (generato da app/tool/icona_pale.py) -->\n"
        '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <item android:drawable="@color/sfondo_arcade" />\n'
        "    <item>\n"
        '        <bitmap android:gravity="center" android:src="@drawable/splash_pale" />\n'
        "    </item>\n"
        "</layer-list>\n"
    )
    for cartella in ("drawable", "drawable-v21"):
        (RES / cartella / "launch_background.xml").write_text(splash, encoding="utf-8")
    print("Icone scritte in", RES)


if __name__ == "__main__":
    main()
