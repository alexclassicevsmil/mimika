"""Звук для лица в GMod: громкость и гласные в data/mimika/mic.txt, WAV по кнопкам записи OBS или оператора."""
import argparse
import ctypes as C
import json
import os
import re
import sys
import threading
import time
import wave
import winreg
from ctypes import wintypes as W

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:  # с ключом -I Python сам не ищет рядом
    sys.path.append(HERE)
from desktop import Desktop

VERSION = "1.1"
DESKTOP = "Звук рабочего стола"
DEFAULT = "Микрофон по умолчанию"
SETTINGS = os.path.join(HERE, "mic.json")
RATE = 48000
CHUNK = 480  # 10 мс

winmm = C.WinDLL("winmm")
kernel32 = C.WinDLL("kernel32", use_last_error=True)
user32 = C.WinDLL("user32")


# ---------------------------------------------------------------- захват (winmm)
class WAVEFORMATEX(C.Structure):
    _pack_ = 1
    _fields_ = [("wFormatTag", W.WORD), ("nChannels", W.WORD), ("nSamplesPerSec", W.DWORD),
                ("nAvgBytesPerSec", W.DWORD), ("nBlockAlign", W.WORD), ("wBitsPerSample", W.WORD),
                ("cbSize", W.WORD)]


class WAVEHDR(C.Structure):
    _fields_ = [("lpData", C.c_void_p), ("dwBufferLength", W.DWORD), ("dwBytesRecorded", W.DWORD),
                ("dwUser", C.c_size_t), ("dwFlags", W.DWORD), ("dwLoops", W.DWORD),
                ("lpNext", C.c_void_p), ("reserved", C.c_size_t)]


class WAVEINCAPS(C.Structure):
    _fields_ = [("wMid", W.WORD), ("wPid", W.WORD), ("vDriverVersion", W.UINT), ("szPname", W.WCHAR * 32),
                ("dwFormats", W.DWORD), ("wChannels", W.WORD), ("wReserved1", W.WORD)]


H = C.c_void_p
winmm.waveInOpen.argtypes = [C.POINTER(H), W.UINT, C.POINTER(WAVEFORMATEX), C.c_void_p, C.c_void_p, W.DWORD]
for _name in ("waveInPrepareHeader", "waveInUnprepareHeader", "waveInAddBuffer"):
    getattr(winmm, _name).argtypes = [H, C.POINTER(WAVEHDR), W.UINT]
for _name in ("waveInStart", "waveInReset", "waveInClose"):
    getattr(winmm, _name).argtypes = [H]
kernel32.CreateEventW.restype = H
kernel32.CreateEventW.argtypes = [C.c_void_p, W.BOOL, W.BOOL, W.LPCWSTR]
kernel32.WaitForSingleObject.argtypes = [H, W.DWORD]
kernel32.CloseHandle.argtypes = [H]
kernel32.CreateToolhelp32Snapshot.restype = H
kernel32.CreateToolhelp32Snapshot.argtypes = [W.DWORD, W.DWORD]
kernel32.OpenProcess.restype = H
kernel32.OpenProcess.argtypes = [W.DWORD, W.BOOL, W.DWORD]
kernel32.QueryFullProcessImageNameW.argtypes = [H, W.DWORD, W.LPWSTR, C.POINTER(W.DWORD)]


def devices():
    out = []
    for i in range(winmm.waveInGetNumDevs()):
        caps = WAVEINCAPS()
        if winmm.waveInGetDevCapsW(i, C.byref(caps), C.sizeof(caps)) == 0:
            # имена обрезаются до 31 знака: у звуковых карт входы могут совпасть
            name, n = caps.szPname, 2
            while name in out:
                name, n = f"{caps.szPname} #{n}", n + 1
            out.append(name)
    return out


class Mic:
    def __init__(self, device_name=None, buffers=16):
        names = devices()
        dev = names.index(device_name) if device_name in names else 0xFFFFFFFF  # WAVE_MAPPER
        fmt = WAVEFORMATEX(1, 1, RATE, RATE * 2, 2, 16, 0)
        self.event = kernel32.CreateEventW(None, False, False, None)
        self.h = H()
        err = winmm.waveInOpen(C.byref(self.h), dev, C.byref(fmt), self.event, None, 0x50000)
        if err:
            raise OSError(f"Микрофон не открылся (waveInOpen {err})")
        self.data = [C.create_string_buffer(CHUNK * 2) for _ in range(buffers)]
        self.hdrs = [WAVEHDR(C.cast(b, C.c_void_p), CHUNK * 2) for b in self.data]
        for hdr in self.hdrs:
            winmm.waveInPrepareHeader(self.h, C.byref(hdr), C.sizeof(hdr))
            winmm.waveInAddBuffer(self.h, C.byref(hdr), C.sizeof(hdr))
        self.next = 0
        winmm.waveInStart(self.h)

    def read(self):
        """Готовые куски по порядку (может быть пустой список)."""
        kernel32.WaitForSingleObject(self.event, 20)
        out = []
        while self.hdrs[self.next].dwFlags & 1 and len(out) < len(self.hdrs):
            hdr = self.hdrs[self.next]
            out.append(self.data[self.next].raw[:hdr.dwBytesRecorded])
            hdr.dwFlags &= ~1
            winmm.waveInAddBuffer(self.h, C.byref(hdr), C.sizeof(hdr))
            self.next = (self.next + 1) % len(self.hdrs)
        return out

    def close(self):
        winmm.waveInReset(self.h)
        for hdr in self.hdrs:
            winmm.waveInUnprepareHeader(self.h, C.byref(hdr), C.sizeof(hdr))
        winmm.waveInClose(self.h)
        kernel32.CloseHandle(self.event)


def open_source(name):
    return Desktop(RATE, CHUNK) if name == DESKTOP else Mic(name)


# ---------------------------------------------------------------- анализ речи
SR = RATE // 4
ORDER = 14
FORMANTS = {  # F1, F2, F3 русских гласных, Гц
    "A": (700, 1150, 2500), "O": (500, 880, 2400), "U": (320, 700, 2300),
    "I": (280, 2200, 2900), "E": (520, 1750, 2500), "Y": (340, 1500, 2400),
}


def _mel(f):
    return 2595 * np.log10(1 + f / 700)


POINTS = 700 * (10 ** (np.linspace(_mel(150), _mel(4000), 28) / 2595) - 1)
FREQS = np.fft.rfftfreq(512, 1 / SR)


def _shape(a):
    """Форма огибающей спектра по коэффициентам LPC: без наклона, единичный разброс."""
    env = -20 * np.log10(np.abs(np.fft.rfft(a, 512)) + 1e-9)
    y = np.interp(POINTS, FREQS, env)
    x = np.linspace(-1, 1, len(y))
    y = y - np.polyval(np.polyfit(x, y, 1), x)
    return y / (y.std() + 1e-9)


def _template(formants):
    a = np.array([1.0])
    for f, bw in zip((*formants, 3500), (90, 110, 170, 250)):
        r = np.exp(-np.pi * bw / SR)
        a = np.convolve(a, [1, -2 * r * np.cos(2 * np.pi * f / SR), r * r])
    return _shape(a)


TEMPLATES = np.array([_template(f) for f in FORMANTS.values()])
_n = np.arange(-31, 32)
LOWPASS = np.sinc(2 * 5400 / RATE * _n) * np.hamming(len(_n))
LOWPASS /= LOWPASS.sum()


def _lpc(x):
    r = np.array([np.dot(x[:len(x) - k], x[k:]) for k in range(ORDER + 1)])
    r[0] *= 1 + 1e-6
    a = np.zeros(ORDER + 1)
    a[0], err = 1.0, r[0]
    for i in range(1, ORDER + 1):
        k = -np.dot(a[:i], r[i:0:-1]) / (err + 1e-12)
        a[1:i + 1] += k * a[i - 1::-1][:i]
        err *= 1 - k * k
    return a


class Analyzer:
    def __init__(self):
        self.buf = np.zeros(1536)
        self.floor = -55.0
        self.level = -24.0  # обычная громкость твоей речи, дБ
        self.offset = 0.0  # ползунок «Порог», дБ
        self.db = -90.0

    @property
    def gate(self):
        return self.floor + 10 + self.offset

    def feed(self, raw):
        chunk = np.frombuffer(raw, np.int16).astype(np.float64) / 32768
        n = len(chunk)
        self.buf = np.concatenate((self.buf[n:], chunk))
        tail = self.buf[-960:]
        db = 20 * np.log10(np.sqrt(np.mean(tail ** 2)) + 1e-9)
        self.db = db
        if db < self.floor:
            self.floor += (db - self.floor) * 0.15
        else:
            self.floor = min(self.floor + 0.01, -32.0)
        self.floor = max(self.floor, -70.0)
        gate = self.gate
        if db > gate:  # вверх быстро, вниз медленно: держимся у вершин слогов
            self.level += (db - self.level) * (0.04 if db > self.level else 0.004)
        self.level = max(self.level, gate + 10)
        loud = float(np.clip((db - gate) / (self.level + 6 - gate), 0, 1))
        out = {"loud": loud, "A": 0.0, "O": 0.0, "U": 0.0, "I": 0.0, "E": 0.0, "S": 0.0}
        if loud <= 0:
            return out

        spec = np.abs(np.fft.rfft(tail * np.hanning(len(tail)))) ** 2
        f = np.fft.rfftfreq(len(tail), 1 / RATE)
        hiss = spec[(f > 4000) & (f < 12000)].sum() / (spec[(f > 100) & (f < 12000)].sum() + 1e-12)
        out["S"] = float(np.clip((hiss - 0.35) / 0.35, 0, 1))

        x = np.convolve(self.buf, LOWPASS, "valid")[::4]
        x = np.append(x[0], x[1:] - 0.95 * x[:-1]) * np.hamming(len(x))
        dist = ((TEMPLATES - _shape(_lpc(x))) ** 2).mean(axis=1)
        p = np.exp(-(dist - dist.min()) / 0.12)
        p /= p.sum()
        v = dict(zip(FORMANTS, p))
        y = v.pop("Y")
        v["I"] += y * 0.5
        v["E"] += y * 0.3
        v["U"] += y * 0.2
        for k in v:
            out[k] = float(v[k]) * (1 - out["S"])
        return out


# ---------------------------------------------------------------- игра, OBS, запись
class PROCESSENTRY32W(C.Structure):
    _fields_ = [("dwSize", W.DWORD), ("cntUsage", W.DWORD), ("th32ProcessID", W.DWORD),
                ("th32DefaultHeapID", C.c_size_t), ("th32ModuleID", W.DWORD), ("cntThreads", W.DWORD),
                ("th32ParentProcessID", W.DWORD), ("pcPriClassBase", W.LONG), ("dwFlags", W.DWORD),
                ("szExeFile", W.WCHAR * 260)]


kernel32.Process32FirstW.argtypes = kernel32.Process32NextW.argtypes = [H, C.POINTER(PROCESSENTRY32W)]


def game_folder(exe):
    """Папка garrysmod рядом с exe игры (корень, bin или bin\\win64)."""
    path = os.path.dirname(exe)
    for _ in range(3):
        folder = os.path.join(path, "garrysmod")
        if os.path.isfile(os.path.join(folder, "gameinfo.txt")):
            return folder
        path = os.path.dirname(path)
    return None


def running_games():
    """Папки запущенных GMod: так находится любая установка, где бы ни стояла."""
    out = []
    snap = kernel32.CreateToolhelp32Snapshot(2, 0)
    entry = PROCESSENTRY32W()
    entry.dwSize = C.sizeof(entry)
    ok = kernel32.Process32FirstW(snap, C.byref(entry))
    while ok:
        if entry.szExeFile.lower() in ("gmod.exe", "gmod_win64.exe", "hl2.exe"):
            process = kernel32.OpenProcess(0x1000, False, entry.th32ProcessID)
            if process:
                buf, size = C.create_unicode_buffer(1024), W.DWORD(1024)
                if kernel32.QueryFullProcessImageNameW(process, 0, buf, C.byref(size)):
                    folder = game_folder(buf.value)
                    if folder and folder not in out:
                        out.append(folder)
                kernel32.CloseHandle(process)
        ok = kernel32.Process32NextW(snap, C.byref(entry))
    kernel32.CloseHandle(snap)
    return out


def library_games():
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
            steam = winreg.QueryValueEx(key, "SteamPath")[0]
    except OSError:
        steam = r"C:\Program Files (x86)\Steam"
    libs = [steam]
    try:
        with open(os.path.join(steam, "steamapps", "libraryfolders.vdf"), encoding="utf-8") as fh:
            libs += [p.replace("\\\\", "\\") for p in re.findall(r'"path"\s+"([^"]+)"', fh.read())]
    except OSError:
        pass
    games = [os.path.join(lib, "steamapps", "common", "GarrysMod", "garrysmod") for lib in libs]
    return [g for g in games if os.path.isdir(g)]


OBS_KEYS = {"BRACKETLEFT": 0xDB, "BRACKETRIGHT": 0xDD, "SEMICOLON": 0xBA, "APOSTROPHE": 0xDE, "COMMA": 0xBC,
            "PERIOD": 0xBE, "SLASH": 0xBF, "BACKSLASH": 0xDC, "MINUS": 0xBD, "EQUAL": 0xBB, "ASCIITILDE": 0xC0,
            "QUOTELEFT": 0xC0, "INSERT": 0x2D, "DELETE": 0x2E, "HOME": 0x24, "END": 0x23, "PAGEUP": 0x21,
            "PAGEDOWN": 0x22, "PAUSE": 0x13, "SCROLLLOCK": 0x91, "SPACE": 0x20}
OBS_KEYS.update({f"F{i}": 0x6F + i for i in range(1, 25)})
OBS_KEYS.update({chr(c): c for c in (*range(48, 58), *range(65, 91))})
OBS_KEYS.update({f"NUM{i}": 0x60 + i for i in range(10)})


def obs_config():
    """Кнопки записи и папка видео из активного профиля OBS."""
    cfg = {"start": [(0xDD, ())], "stop": [(0xDB, ())],
           "folder": os.path.join(os.path.expanduser("~"), "Videos")}
    root = os.path.join(os.environ.get("APPDATA", ""), "obs-studio")
    profile = None
    for name in ("user.ini", "global.ini"):
        try:
            with open(os.path.join(root, name), encoding="utf-8-sig") as fh:
                found = re.search(r"^ProfileDir=(.+)$", fh.read(), re.M)
        except OSError:
            continue
        if found:
            profile = found.group(1).strip()
            break
    if not profile:
        return cfg
    try:
        with open(os.path.join(root, "basic", "profiles", profile, "basic.ini"), encoding="utf-8-sig") as fh:
            text = fh.read()
    except OSError:
        return cfg
    for field, action in (("start", "StartRecording"), ("stop", "StopRecording")):
        found = re.search(rf"^OBSBasic\.{action}=(.+)$", text, re.M)
        if not found:
            continue
        keys = []
        for b in json.loads(found.group(1)).get("bindings", []):
            vk = OBS_KEYS.get(b.get("key", "").replace("OBS_KEY_", ""))
            if vk:
                mods = tuple(m for m, flag in ((0x11, "control"), (0x10, "shift"), (0x12, "alt")) if b.get(flag))
                keys.append((vk, mods))
        if keys:
            cfg[field] = keys
    mode = re.search(r"^Mode=(\w+)", text, re.M)
    key = "RecFilePath" if mode and mode.group(1) == "Advanced" else "FilePath"
    found = re.search(rf"^{key}=(.+)$", text, re.M)
    if found:
        folder = found.group(1).strip().replace("\\\\", "\\")
        if os.path.isdir(folder):
            cfg["folder"] = folder
    return cfg


def down(vk):
    return user32.GetAsyncKeyState(vk) & 0x8000 != 0


def pressed(binds):
    return any(down(vk) and all(down(m) for m in mods) for vk, mods in binds)


class Link:
    """Пишет во все найденные GMod. Строка фиксированной длины переписывается на месте:
    игра не увидит половину файла."""

    def __init__(self):
        self.files = {}  # data\\mimika каждой игры -> открытый mic.txt
        self.running, self.error = [], None
        self.seq = int(time.time()) % 10_000_000
        self.scan()

    def scan(self):
        running, error = running_games(), None
        for game in running + library_games():
            folder = os.path.normcase(os.path.abspath(os.path.join(game, "data", "mimika")))
            if folder in self.files:
                continue
            try:
                os.makedirs(folder, exist_ok=True)
                self.files[folder] = open(os.path.join(folder, "mic.txt"), "wb", buffering=0)
            except OSError:
                if game in running:
                    error = "Нет доступа: " + folder
        self.running, self.error = running, error

    def send(self, v, rec):
        self.seq = (self.seq + 1) % 100_000_000
        values = " ".join(f"{round(v[k] * 255):03d}" for k in ("loud", "A", "O", "U", "I", "E", "S"))
        line = f"IF {self.seq:08d} {values} {int(rec)} {self.seq:08d}\n".encode()
        for fh in list(self.files.values()):
            fh.seek(0)
            fh.write(line)

    def close(self):
        self.send(dict.fromkeys(("loud", "A", "O", "U", "I", "E", "S"), 0), False)
        for fh in self.files.values():
            fh.close()


class Recorder:
    def __init__(self, folder):
        self.folder, self.wav, self.path, self.since = folder, None, None, 0.0

    def start(self, kind="голос"):
        if self.wav:
            return
        name = time.strftime("%Y-%m-%d %H-%M-%S") + " " + kind
        path = os.path.join(self.folder, name + ".wav")
        n = 2
        while os.path.exists(path):
            path = os.path.join(self.folder, f"{name} ({n}).wav")
            n += 1
        wav = wave.open(path, "wb")
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        self.wav, self.path, self.since = wav, path, time.time()

    def stop(self):
        if self.wav:
            self.wav.close()
            self.wav = None

    def write(self, raw):
        if self.wav:
            self.wav.writeframes(raw)


class Engine(threading.Thread):
    def __init__(self, link, device, offset):
        super().__init__(daemon=True)
        self.link, self.device = link, device
        self.an = Analyzer()
        self.an.offset = offset
        self.obs = obs_config()
        self.rec = Recorder(self.obs["folder"])
        self.values = {"loud": 0, "A": 0, "O": 0, "U": 0, "I": 0, "E": 0, "S": 0}
        self.error = None
        self.alive = True
        self.reopen = False
        self.remote = False  # оператору включать запись можно только после галочки
        self.orders = {}
        self.new_order()

    def new_order(self):
        """Свежий приказ оператора из rec.txt: «номер 1» начать, «номер 0» стоп.
        Что лежало там до запуска, не выполняем."""
        found = None
        for folder in list(self.link.files):
            try:
                with open(os.path.join(folder, "rec.txt"), encoding="ascii") as fh:
                    text = fh.read().strip()
            except (OSError, ValueError):
                text = ""
            if text and folder in self.orders and text != self.orders[folder]:
                found = text
            self.orders[folder] = text
        return found

    def record(self, on):
        if on:
            self.rec.start("звук ПК" if self.device == DESKTOP else "голос")
        else:
            self.rec.stop()

    def run(self):
        mic = None
        held = [False, False]
        last = checked = scanned = time.time()
        while self.alive:
            if time.time() - scanned > 2:
                scanned = time.time()
                self.link.scan()
            try:
                if mic is None or self.reopen:
                    if mic:
                        mic.close()
                        mic = None
                    self.reopen = False
                    mic = open_source(self.device)
                    self.error, last = None, time.time()
                chunks = mic.read()
                for raw in chunks:
                    self.rec.write(raw)
                    self.values = self.an.feed(raw)
                if chunks:
                    last = time.time()
                    self.link.send(self.values, self.rec.wav is not None)
                elif time.time() - last > 2:
                    raise OSError("Микрофон молчит: отключён?")
                for i, field in enumerate(("start", "stop")):
                    now = pressed(self.obs[field])
                    if now and not held[i]:
                        self.record(field == "start")
                    held[i] = now
                if time.time() - checked > 0.05:
                    checked = time.time()
                    order = self.new_order()
                    if order and self.remote:
                        self.record(order.endswith(" 1"))
            except OSError as e:
                self.error = str(e)
                if mic:
                    mic.close()
                    mic = None
                time.sleep(1)
        self.rec.stop()
        if mic:
            mic.close()
        self.link.close()


def load_settings():
    try:
        with open(SETTINGS, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return {}


def save_settings(data):
    with open(SETTINGS, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)


# ---------------------------------------------------------------- окно
def key_name(binds):
    vk, mods = binds[0]
    name = next((k for k, v in OBS_KEYS.items() if v == vk), "?")
    name = {"BRACKETLEFT": "[", "BRACKETRIGHT": "]"}.get(name, name)
    return "+".join([{0x11: "Ctrl", 0x10: "Shift", 0x12: "Alt"}[m] for m in mods] + [name])


def gui(engine, settings):
    import tkinter as tk
    from tkinter import ttk

    bg, fg, dim = "#16181d", "#e8e8e8", "#7c828d"
    root = tk.Tk()
    root.title(f"Мимика: микрофон {VERSION}")
    root.configure(bg=bg, padx=14, pady=12)
    root.resizable(False, False)

    def sources():
        return [DEFAULT, *devices(), DESKTOP]

    box = ttk.Combobox(root, state="readonly", width=38, postcommand=lambda: box.config(values=sources()))
    box.config(values=sources())
    box.set(engine.device if engine.device in sources() else DEFAULT)
    box.grid(row=0, column=0, columnspan=2, sticky="we")

    def pick(_=None):
        engine.device = settings["device"] = box.get()
        engine.reopen = True
        save_settings(settings)

    box.bind("<<ComboboxSelected>>", pick)

    meter = tk.Canvas(root, width=270, height=14, bg="#262a32", highlightthickness=0)
    meter.grid(row=1, column=0, pady=(10, 4), sticky="w")
    bar = meter.create_rectangle(0, 0, 0, 14, fill="#4ccb6b", width=0)
    mark = meter.create_line(0, 0, 0, 14, fill="#ffb02e", width=2)
    vowel = tk.Label(root, text="", bg=bg, fg=fg, font=("Segoe UI", 18, "bold"), width=2)
    vowel.grid(row=1, column=1)

    tk.Label(root, text="Порог", bg=bg, fg=dim).grid(row=2, column=0, sticky="w")

    def threshold(value):
        engine.an.offset = settings["offset"] = float(value)

    scale = tk.Scale(root, from_=-8, to=25, orient="horizontal", length=270, bg=bg, fg=fg,
                     highlightthickness=0, troughcolor="#262a32", showvalue=False, command=threshold)
    scale.set(engine.an.offset)
    scale.grid(row=3, column=0, sticky="w")
    scale.bind("<ButtonRelease-1>", lambda _: save_settings(settings))

    allow = tk.BooleanVar(value=engine.remote)

    def toggle():
        engine.remote = settings["remote"] = allow.get()
        save_settings(settings)

    tk.Checkbutton(root, text="Запись по кнопкам оператора", variable=allow, command=toggle, bg=bg, fg=fg,
                   selectcolor="#262a32", activebackground=bg, activeforeground=fg).grid(row=4, column=0, sticky="w")

    status = tk.Label(root, bg=bg, fg=dim, font=("Segoe UI", 11), anchor="w", justify="left", wraplength=320)
    status.grid(row=5, column=0, columnspan=2, sticky="we", pady=(8, 0))
    idle = f"{key_name(engine.obs['start'])} запись   {key_name(engine.obs['stop'])} стоп"
    game = tk.Label(root, bg=bg, fg=dim, anchor="w", justify="left", wraplength=320)
    game.grid(row=6, column=0, columnspan=2, sticky="we", pady=(6, 0))
    letters = {"A": "А", "O": "О", "U": "У", "I": "И", "E": "Э", "S": "С"}

    def x(db):
        return max(0, min(270, (db + 70) / 70 * 270))

    def tick():
        v = engine.values
        meter.coords(bar, 0, 0, x(engine.an.db), 14)
        meter.coords(mark, x(engine.an.gate), 0, x(engine.an.gate), 14)
        vowel.config(text=letters[max(letters, key=v.get)] if v["loud"] > 0.05 else "")
        if engine.error:
            status.config(text=engine.error, fg="#ff5c5c")
        elif engine.rec.wav:
            sec = int(time.time() - engine.rec.since)
            status.config(text=f"● REC {sec // 60:02d}:{sec % 60:02d}", fg="#ff5c5c")
        elif engine.rec.path:
            status.config(text=f"{os.path.basename(engine.rec.path)}\n{idle}", fg=dim)
        else:
            status.config(text=idle, fg=dim)
        link = engine.link
        if link.error:
            game.config(text=link.error, fg="#ff5c5c")
        elif link.running:
            game.config(text="● " + os.path.dirname(link.running[0]), fg="#4ccb6b")
        else:
            game.config(text="GMod не запущен", fg=dim)
        root.after(33, tick)

    tick()
    root.mainloop()


def play(path, link, seconds):
    """Тест без микрофона: прогоняет WAV по кругу в реальном времени."""
    with wave.open(path, "rb") as wav:
        assert wav.getframerate() == RATE and wav.getnchannels() == 1, "нужен моно WAV 48 кГц"
        data = wav.readframes(wav.getnframes())
    an, step, start, i = Analyzer(), CHUNK * 2, time.time(), 0
    while time.time() - start < seconds:
        if i % 200 == 199:
            link.scan()
        offset = i * step % (len(data) - step)
        link.send(an.feed(data[offset:offset + step]), False)
        i += 1
        time.sleep(max(0, start + i * 0.01 - time.time()))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--play", help="WAV вместо микрофона (тест)")
    ap.add_argument("--seconds", type=float, default=60)
    ap.add_argument("--probe", type=float, help="секунды: проверить микрофон, ничего не сохраняя")
    args = ap.parse_args()
    settings = load_settings()

    if args.probe:
        mic, an, got, top, end = Mic(settings.get("device")), Analyzer(), 0, -90.0, time.time() + args.probe
        while time.time() < end:
            for raw in mic.read():
                an.feed(raw)
                got, top = got + 1, max(top, an.db)
        mic.close()
        print(f"кусков {got} за {args.probe} с, максимум {top:.1f} дБ")
        return

    kernel32.CreateMutexW(None, False, "MimikaMic")
    if C.get_last_error() == 183:
        raise RuntimeError("Уже запущено")
    link = Link()
    if args.play:
        play(args.play, link, args.seconds)
        link.close()
        return
    engine = Engine(link, settings.get("device"), settings.get("offset", 0.0))
    engine.remote = settings.get("remote", False)
    engine.start()
    try:
        gui(engine, settings)
    finally:
        engine.alive = False
        engine.join(3)
        save_settings(settings)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        if sys.stderr:
            raise
        user32.MessageBoxW(None, str(e), "Мимика: микрофон", 0x10)  # pythonw без консоли
