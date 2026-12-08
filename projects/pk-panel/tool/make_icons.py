"""Иконки ПК-панели: телефон (Android) и агент (Windows .ico).
Запуск: python3 tool/make_icons.py (из папки projects/pk-panel). Нужен Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
BG = (0x11, 0x12, 0x13, 255)
TILES = [(0x6F, 0xA8, 0xDC), (0xE0, 0xBF, 0x5F), (0x7F, 0xC8, 0xA6), (0xD9, 0x93, 0x7A)]
SS = 4  # сглаживание: рисуем крупно, потом уменьшаем


def tiles(draw, size, area, alpha=255, mono=None):
    """Раскладка «панели» в квадрате area (доля от size, по центру):
    слева высокая плитка, справа сверху квадрат, снизу две маленькие."""
    side = size * area
    gap = side * 0.10
    t = (side - gap) / 2
    h = (t - gap) / 2
    x0 = y0 = (size - side) / 2
    x1 = x0 + t + gap
    y1 = y0 + t + gap
    rects = [
        (x0, y0, x0 + t, y0 + side, t * 0.26),            # высокая (игры)
        (x1, y0, x1 + t, y0 + t, t * 0.26),               # квадрат (программы)
        (x1, y1, x1 + h, y1 + t, h * 0.40),               # маленькая (сайты)
        (x1 + h + gap, y1, x1 + t, y1 + t, h * 0.40),     # маленькая (папки)
    ]
    for (a, b, c, d_, r), col in zip(rects, TILES):
        fill = mono if mono else (*col, alpha)
        draw.rounded_rectangle([a, b, c, d_], radius=r, fill=fill)


def full_icon(px, area=0.58, corner=0.22, round_=False):
    s = px * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if round_:
        d.ellipse([0, 0, s - 1, s - 1], fill=BG)
    else:
        d.rounded_rectangle([0, 0, s - 1, s - 1], radius=s * corner, fill=BG)
    tiles(d, s, area)
    return img.resize((px, px), Image.LANCZOS)


def layer(px, mono=None):
    s = px * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    tiles(ImageDraw.Draw(img), s, 0.40, mono=mono)  # 40% от 108dp ≈ 43dp — внутри безопасной зоны 66dp
    return img.resize((px, px), Image.LANCZOS)


def android():
    res = ROOT / "android/app/src/main/res"
    for name, k in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
        d = res / f"mipmap-{name}"
        d.mkdir(exist_ok=True)
        full_icon(int(48 * k)).save(d / "ic_launcher.png")
        full_icon(int(48 * k), round_=True).save(d / "ic_launcher_round.png")
        layer(int(108 * k)).save(d / "ic_launcher_foreground.png")
        layer(int(108 * k), mono=(255, 255, 255, 255)).save(d / "ic_launcher_monochrome.png")
    any_ = res / "mipmap-anydpi-v26"
    any_.mkdir(exist_ok=True)
    xml = ('<?xml version="1.0" encoding="utf-8"?>\n'
           '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
           '    <background android:drawable="@color/ic_launcher_background"/>\n'
           '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
           '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
           '</adaptive-icon>\n')
    (any_ / "ic_launcher.xml").write_text(xml)
    (any_ / "ic_launcher_round.xml").write_text(xml)
    (res / "values/ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#111213</color>\n</resources>\n')


def windows():
    big = full_icon(256, area=0.66, corner=0.20)
    out = ROOT / "agent/src/Agent.Win/app.ico"
    big.save(out, sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (40, 40), (48, 48), (64, 64), (128, 128), (256, 256)])
    full_icon(512).save(ROOT / "docs/icon-preview.png")


if __name__ == "__main__":
    android()
    windows()
    print("ok")
