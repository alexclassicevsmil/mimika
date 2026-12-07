"""dist/Mimika-mic.zip: программа микрофона с портативным Python (копия установленного). Идёт в релиз GitHub."""
import glob
import os
import sys
import zipfile

import numpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PY = sys.base_prefix
SITE = os.path.dirname(os.path.dirname(numpy.__file__))
OUT = os.path.join(ROOT, "dist", "Mimika-mic.zip")
SKIP = {"__pycache__", "site-packages", "test", "tests", "idlelib", "ensurepip", "lib2to3", "turtledemo", "venv"}

GUIDE = ("Распакуй, запусти Mimika.bat, выбери микрофон и только потом открывай GMod с аддоном «Мимика»; "
         "чтобы оператор мог включать запись у тебя, поставь галочку «Запись по кнопкам оператора».")
BAT = '@echo off\r\nstart "" "%~dp0mic\\python\\pythonw.exe" -I "%~dp0mic\\mic.py"\r\n'


def tree(z, source, target):
    for folder, dirs, files in os.walk(source):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for name in files:
            if not name.endswith((".pyc", ".pdb", ".lib")):
                path = os.path.join(folder, name)
                z.write(path, os.path.join(target, os.path.relpath(path, source)))


os.makedirs(os.path.dirname(OUT), exist_ok=True)
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    z.writestr("КАК.txt", "﻿" + GUIDE + "\r\n")
    z.writestr("Mimika.bat", BAT.encode("ascii"))
    for name in ("mic.py", "desktop.py"):
        z.write(os.path.join(ROOT, "mic", name), "mic/" + name)
    for name in os.listdir(PY):
        if name.lower().endswith((".dll", ".exe", ".txt")):
            z.write(os.path.join(PY, name), "mic/python/" + name)
    for folder in ("DLLs", "Lib", "tcl"):
        tree(z, os.path.join(PY, folder), "mic/python/" + folder)
    # numpy вместе с его лицензией (она лежит в dist-info)
    for package in ("numpy", "numpy.libs", *map(os.path.basename, glob.glob(os.path.join(SITE, "numpy-*.dist-info")))):
        if os.path.isdir(os.path.join(SITE, package)):
            tree(z, os.path.join(SITE, package), "mic/python/Lib/site-packages/" + package)

sys.stdout.reconfigure(encoding="utf-8")
print(OUT, f"{os.path.getsize(OUT) / 1e6:.1f} MB")
