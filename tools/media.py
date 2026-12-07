"""Из кадров tools/shots собирает workshop/icon.jpg и скриншоты для страницы мастерской."""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SRC = r"E:\Steam\steamapps\common\GarrysMod\garrysmod\data\mimika\test"
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "workshop")
FONT = r"C:\Windows\Fonts\seguibl.ttf"
EMOTIONS = {1: "Улыбка", 3: "Злой", 6: "Плачет", 18: "Удивлён", 20: "Язык", 31: "ZAMN"}


def load(name):
    return Image.open(os.path.join(SRC, name + ".png")).convert("RGB")


def font(size):
    return ImageFont.truetype(FONT, size)


def label(draw, xy, text, size, anchor="ms", fill="white", stroke=None):
    draw.text(xy, text, font=font(size), fill=fill, anchor=anchor, stroke_width=stroke or max(2, size // 10),
              stroke_fill=(20, 14, 40))


def icon():
    # голова из крупного кадра (круг по жёлтым пикселям) на фиолетовом фоне
    frame = load("talk").resize((1920, 1080), Image.LANCZOS)
    r, g, b = (np.asarray(frame, dtype=int)[..., i] for i in range(3))
    yellow = (r > 110) & (g > r * 0.6) & (b < g * 0.45)
    cols = np.flatnonzero(yellow[200:700].sum(axis=0) > 25)
    left, right = int(cols[0]), int(cols[-1])
    top = int(np.flatnonzero(yellow[:, left:right].sum(axis=1) > 25)[0])
    box = (left + 2, top + 2, right - 1, top + (right - left) + 1)
    mask = Image.new("L", (3840, 2160), 0)
    ImageDraw.Draw(mask).ellipse([v * 2 for v in box], fill=255)
    face = frame.convert("RGBA")
    face.putalpha(mask.resize((1920, 1080), Image.LANCZOS))
    face = face.crop(box).resize((785, 790), Image.LANCZOS)
    y, x = np.mgrid[0:1024, 0:1024]
    d = np.clip(np.hypot(x - 512, y - 400) / 700, 0, 1)[..., None]
    back = np.array([122, 78, 214]) * (1 - d) + np.array([28, 16, 62]) * d
    canvas = Image.fromarray(back.astype(np.uint8), "RGB")
    canvas.paste(face, (512 - face.width // 2, 28), face)
    label(ImageDraw.Draw(canvas), (512, 978), "МИМИКА", 190, fill=(255, 214, 51))
    canvas.resize((512, 512), Image.LANCZOS).save(os.path.join(OUT, "icon.jpg"), quality=92, progressive=False)


def talk():
    im = load("talk").resize((1920, 1080), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    label(d, (960, 1040), "Рот двигается от твоего голоса, без войсчата", 52)
    im.save(os.path.join(OUT, "1_talk.jpg"), quality=90)


def emotions():
    sheet = Image.new("RGB", (1440, 960))
    for i, (n, name) in enumerate(EMOTIONS.items()):
        cell = load(f"emo_{n}").resize((480, 480), Image.LANCZOS)
        label(ImageDraw.Draw(cell), (240, 462), name, 40)
        sheet.paste(cell, (i % 3 * 480, i // 3 * 480))
    sheet.save(os.path.join(OUT, "2_emotions.jpg"), quality=90)


def menu():
    back = load("talk").resize((1920, 1080), Image.LANCZOS).point(lambda v: v // 3)
    window = load("menu")
    scale = 1000 / window.height
    window = window.resize((round(window.width * scale), 1000), Image.LANCZOS)
    back.paste(window, (960 - window.width // 2, 40))
    back.save(os.path.join(OUT, "3_menu.jpg"), quality=90)


os.makedirs(OUT, exist_ok=True)
for make in (icon, talk, emotions, menu):
    make()
print(os.listdir(OUT))
