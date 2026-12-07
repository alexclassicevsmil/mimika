"""Мастерская: python tools/publish_workshop.py "что изменилось" [ссылка на GitHub при первом запуске]

Первый запуск создаёт предмет (открытый), ставит описание, скрины и обязательную модель.
Дальше обновляет файлы и описание. Номер предмета лежит в workshop/id.txt, ссылка в workshop/github.txt.
"""
import ctypes as C
import os
import re
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WS = os.path.join(ROOT, "workshop")
BIN = r"E:\Steam\steamapps\common\GarrysMod\bin"
APP, MODEL_ITEM = 4000, 3852171661
GMA = os.path.join(WS, "mimika.gma")
SHOTS = ["1_talk.jpg", "2_emotions.jpg", "3_menu.jpg"]
sys.stdout.reconfigure(encoding="utf-8")


def read(name, default=""):
    try:
        with open(os.path.join(WS, name), encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return default


def write(name, text):
    with open(os.path.join(WS, name), "w", encoding="utf-8") as fh:
        fh.write(text + "\n")


def run(exe, *args):
    out = subprocess.run([os.path.join(BIN, exe), *args], capture_output=True, text=True, errors="replace", timeout=600)
    print(out.stdout[-1500:], out.stderr[-500:])
    if out.returncode:
        sys.exit(f"{exe}: код {out.returncode}")
    return out.stdout


changes = sys.argv[1] if len(sys.argv) > 1 else "update"
if len(sys.argv) > 2:
    write("github.txt", sys.argv[2].rstrip("/"))
github = read("github.txt") or sys.exit("нет ссылки на GitHub")
item = int(read("id.txt", "0"))
created = not item

run("gmad.exe", "create", "-folder", os.path.join(ROOT, "addon"), "-out", GMA)
if created:
    out = run("gmpublish.exe", "create", "-addon", GMA, "-icon", os.path.join(WS, "icon.jpg"))
    found = re.findall(r"(?<!\d)(\d{9,11})(?!\d)", out)
    if not found:
        sys.exit("не нашёл номер предмета в выводе gmpublish")
    item = int(found[-1])
    write("id.txt", str(item))
else:
    run("gmpublish.exe", "update", "-id", str(item), "-addon", GMA, "-changes", changes)

# ---- описание, видимость, скрины, обязательный предмет через Steam API
os.environ["SteamAppId"] = os.environ["SteamGameId"] = str(APP)
A = C.WinDLL(os.path.join(BIN, "win64", "steam_api64.dll"))


def fn(name, res, *args):
    f = getattr(A, "SteamAPI_" + name)
    f.restype, f.argtypes = res, args
    return f


P, U64, U32, I, B, S = C.c_void_p, C.c_uint64, C.c_uint32, C.c_int, C.c_bool, C.c_char_p
msg = C.create_string_buffer(1024)
if fn("InitFlat", I, P)(msg) != 0:
    sys.exit("Steam init: " + msg.value.decode("utf-8", "replace"))
ugc, utils = fn("SteamUGC_v021", P)(), fn("SteamUtils_v010", P)()


def wait(call, size, callback, timeout=240):
    done = fn("ISteamUtils_IsAPICallCompleted", B, P, U64, P)
    get = fn("ISteamUtils_GetAPICallResult", B, P, U64, P, I, I, P)
    pump, fail, end = fn("RunCallbacks", None), C.c_bool(), time.time() + timeout
    while time.time() < end:
        pump()
        if done(utils, call, C.byref(fail)):
            buf = C.create_string_buffer(size)
            if not get(utils, call, buf, size, callback, C.byref(fail)) or fail.value:
                sys.exit("запрос Steam не прошёл")
            return buf.raw
        time.sleep(0.1)
    sys.exit("Steam не ответил")


handle = fn("ISteamUGC_StartItemUpdate", U64, P, U32, U64)(ugc, APP, item)
text = read("description.txt").replace("{GH}", github)
print("описание", fn("ISteamUGC_SetItemDescription", B, P, U64, S)(ugc, handle, text.encode("utf-8")))
if created:
    print("открытый", fn("ISteamUGC_SetItemVisibility", B, P, U64, I)(ugc, handle, 0))
    for shot in SHOTS:
        ok = fn("ISteamUGC_AddItemPreviewFile", B, P, U64, S, I)(ugc, handle, os.path.join(WS, shot).encode("utf-8"), 0)
        print(shot, ok)
r = wait(fn("ISteamUGC_SubmitItemUpdate", U64, P, U64, S)(ugc, handle, None), 16, 3404)
print("отправка", int.from_bytes(r[:4], "little"), "(1 = ок) | нужно принять соглашение:", bool(r[4]))
if created:
    r = wait(fn("ISteamUGC_AddDependency", U64, P, U64, U64)(ugc, item, MODEL_ITEM), 24, 3412)
    print("обязательная модель", int.from_bytes(r[:4], "little"))
fn("Shutdown", None)()
print(f"https://steamcommunity.com/sharedfiles/filedetails/?id={item}")
