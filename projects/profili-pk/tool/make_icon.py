"""Генерация assets/icon/app_icon.ico (16-256). Запуск: python3 tool/make_icon.py"""
import os
from PIL import Image, ImageDraw

S = 1024  # рисуем крупно, потом уменьшаем


def gradient_tile(box, c1, c2, radius):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    g = Image.new("RGBA", (w, h))
    px = g.load()
    for y in range(h):
        t = y / (h - 1)
        col = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3)) + (255,)
        for x in range(w):
            px[x, y] = col
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)
    return g, mask


def draw_master() -> Image.Image:
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # тёмный фон
    d.rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * 0.22), fill="#101014")
    # градиентная плитка-обложка
    m = int(S * 0.15)
    tile, mask = gradient_tile((m, m, S - m, S - m), (255, 106, 0), (176, 38, 255), int(S * 0.12))
    img.paste(tile, (m, m), mask)
    # геймпад: тело + два «рога» + крестовина + кнопки
    white = "#FFFFFF"
    cx, cy = S // 2, int(S * 0.52)
    d.rounded_rectangle((cx - int(S * 0.25), cy - int(S * 0.11), cx + int(S * 0.25), cy + int(S * 0.11)),
                        radius=int(S * 0.11), fill=white)
    for sx in (-1, 1):
        d.ellipse((cx + sx * int(S * 0.19) - int(S * 0.08), cy - int(S * 0.02),
                   cx + sx * int(S * 0.19) + int(S * 0.08), cy + int(S * 0.20)), fill=white)
    dark = "#2A1740"
    px, py, a, t = cx - int(S * 0.13), cy - int(S * 0.005), int(S * 0.055), int(S * 0.02)
    d.rectangle((px - a, py - t, px + a, py + t), fill=dark)
    d.rectangle((px - t, py - a, px + t, py + a), fill=dark)
    bx, by, r = cx + int(S * 0.13), cy - int(S * 0.005), int(S * 0.02)
    for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
        x, y = bx + dx * int(S * 0.04), by + dy * int(S * 0.04)
        d.ellipse((x - r, y - r, x + r, y + r), fill=dark)
    return img


def main() -> None:
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "icon")
    os.makedirs(out, exist_ok=True)
    master = draw_master()
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    master.save(os.path.join(out, "app_icon.ico"), format="ICO", sizes=sizes)
    master.resize((256, 256), Image.LANCZOS).save(os.path.join(out, "app_icon.png"))
    print("готово")


if __name__ == "__main__":
    main()
