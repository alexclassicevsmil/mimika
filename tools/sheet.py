"""Склеивает кадры автотеста в один лист: python sheet.py <куда> <префиксы...>"""
import glob
import os
import sys

from PIL import Image, ImageDraw

SRC = r"E:\Steam\steamapps\common\GarrysMod\garrysmod\data\mimika\test"
out, prefixes = sys.argv[1], sys.argv[2:]
files = [f for p in prefixes for f in sorted(glob.glob(os.path.join(SRC, p + "*.jpg")))]
cell, cols = 300, 5
sheet = Image.new("RGB", (cell * cols, cell * ((len(files) + cols - 1) // cols)), (0, 0, 0))
for i, f in enumerate(files):
    im = Image.open(f).convert("RGB").resize((cell, cell))
    ImageDraw.Draw(im).text((6, 4), os.path.basename(f)[:-4], fill=(255, 255, 0))
    sheet.paste(im, (i % cols * cell, i // cols * cell))
sheet.save(out, quality=88)
print(len(files))
