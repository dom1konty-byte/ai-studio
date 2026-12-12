"""Рисует иконки PWA в site/icons/. Запуск: python3 tools/make-icons.py (нужен Pillow и жирный TTF-шрифт)."""
import glob, os
from PIL import Image, ImageDraw, ImageFont

OUT = os.path.join(os.path.dirname(__file__), '..', 'site', 'icons')
BG = (0x2A, 0x0F, 0x18)
PINK = (0xE5, 0x8A, 0xA0)
BORDO = (0x8E, 0x2A, 0x45)
AMBER = (0xFF, 0xC5, 0x6B)
S = 1024  # рисуем крупно, потом уменьшаем

def find_font():
    for pat in ('/usr/share/fonts/**/DejaVuSans-Bold.ttf', '/usr/share/fonts/**/*Bold*.ttf', 'C:/Windows/Fonts/arialbd.ttf'):
        hits = glob.glob(pat, recursive=True)
        if hits:
            return hits[0]
    raise SystemExit('Нет жирного шрифта')

def draw(scale, rounded):
    """scale — доля стороны, которую занимает значок (maskable: внутри круга 80%)."""
    img = Image.new('RGB', (S, S), BG)
    if rounded:
        pass  # скругление делает ОС/браузер; apple-touch и maskable — без прозрачности
    # пузырь
    w = S * scale
    cx, cy = S / 2, S / 2 - S * scale * 0.03
    bw, bh = w * 0.80, w * 0.64
    x0, y0 = cx - bw / 2, cy - bh / 2
    mask = Image.new('L', (S, S), 0)
    m = ImageDraw.Draw(mask)
    m.rounded_rectangle((x0, y0, x0 + bw, y0 + bh), radius=bh * 0.30, fill=255)
    # хвостик снизу слева
    m.polygon([(x0 + bw * 0.14, y0 + bh - 6), (x0 + bw * 0.40, y0 + bh - 6), (x0 + bw * 0.08, y0 + bh + w * 0.15)], fill=255)
    # градиент по диагонали
    grad = Image.new('RGB', (S, S))
    gp = grad.load()
    for y in range(S):
        for x in range(S):
            t = min(max(((x - x0) + (y - y0)) / (bw + bh), 0), 1)
            gp[x, y] = tuple(int(PINK[i] + (BORDO[i] - PINK[i]) * t) for i in range(3))
    img.paste(grad, (0, 0), mask)
    # монограмма D
    font = ImageFont.truetype(find_font(), int(bh * 0.66))
    d = ImageDraw.Draw(img)
    d.text((cx, y0 + bh / 2), 'D', font=font, fill=AMBER, anchor='mm')
    return img

def save(img, name, size):
    img.resize((size, size), Image.LANCZOS).save(os.path.join(OUT, name), optimize=True)

os.makedirs(OUT, exist_ok=True)
normal = draw(0.90, True)     # обычная: значок крупно
safe = draw(0.62, False)      # maskable: в круге 80% (диаметр 0.8*S; значок целиком внутри)
save(normal, 'icon-192.png', 192)
save(normal, 'icon-512.png', 512)
save(safe, 'maskable-512.png', 512)
save(normal, 'apple-touch-icon.png', 180)
print('ok')
