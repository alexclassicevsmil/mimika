"""Звук рабочего стола (WASAPI loopback) в том же виде, что и микрофон: куски по 10 мс, моно 48 кГц, 16 бит."""
import ctypes as C
import time
import uuid
from ctypes import wintypes as W

ole32 = C.OleDLL("ole32")


class GUID(C.Structure):
    _fields_ = [("data", C.c_ubyte * 16)]

    def __init__(self, text):
        super().__init__()
        self.data[:] = uuid.UUID(text).bytes_le


class FORMAT(C.Structure):
    _pack_ = 1
    _fields_ = [("tag", W.WORD), ("channels", W.WORD), ("rate", W.DWORD), ("bytes_sec", W.DWORD),
                ("align", W.WORD), ("bits", W.WORD), ("extra", W.WORD)]


def call(obj, index, types, *args):
    """Метод COM-объекта по номеру в таблице; HRESULT с ошибкой превращается в OSError."""
    table = C.cast(obj, C.POINTER(C.POINTER(C.c_void_p))).contents
    return C.WINFUNCTYPE(C.HRESULT, C.c_void_p, *types)(table[index])(obj, *args)


def release(obj):
    if obj:
        table = C.cast(obj, C.POINTER(C.POINTER(C.c_void_p))).contents
        C.WINFUNCTYPE(W.ULONG, C.c_void_p)(table[2])(obj)


class Desktop:
    def __init__(self, rate=48000, chunk=480):
        self.rate, self.size = rate, chunk * 2
        try:
            ole32.CoInitializeEx(None, 0)
        except OSError:
            pass  # поток уже настроен иначе, этого достаточно
        PP = C.POINTER(C.c_void_p)
        self.enum, self.device = C.c_void_p(), C.c_void_p()
        self.client, self.capture = C.c_void_p(), C.c_void_p()
        ole32.CoCreateInstance(C.byref(GUID("BCDE0395-E52F-467C-8E3D-C4579291692E")), None, 23,
                               C.byref(GUID("A95664D2-9614-4F35-A746-DE8DB63617E6")), C.byref(self.enum))
        call(self.enum, 4, (C.c_int, C.c_int, PP), 0, 0, C.byref(self.device))  # устройство вывода по умолчанию
        call(self.device, 3, (C.POINTER(GUID), W.DWORD, C.c_void_p, PP),
             C.byref(GUID("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2")), 23, None, C.byref(self.client))
        fmt = FORMAT(1, 1, rate, rate * 2, 2, 16, 0)
        flags = 0x00020000 | 0x80000000 | 0x08000000  # loopback + Windows сам переводит в наш формат
        call(self.client, 3, (C.c_int, W.DWORD, C.c_longlong, C.c_longlong, C.POINTER(FORMAT), C.c_void_p),
             0, flags, 2_000_000, 0, C.byref(fmt), None)
        call(self.client, 14, (C.POINTER(GUID), PP),
             C.byref(GUID("C8ADBD64-E71E-48A0-A4DE-185C395CD317")), C.byref(self.capture))
        call(self.client, 10, ())
        self.pending = bytearray()
        self.start, self.frames = time.perf_counter(), 0

    def read(self):
        time.sleep(0.01)
        packet = C.c_uint32()
        call(self.capture, 5, (C.POINTER(C.c_uint32),), C.byref(packet))
        while packet.value:
            data, count, flags = C.c_void_p(), C.c_uint32(), W.DWORD()
            call(self.capture, 3, (C.POINTER(C.c_void_p), C.POINTER(C.c_uint32), C.POINTER(W.DWORD),
                                   C.c_void_p, C.c_void_p),
                 C.byref(data), C.byref(count), C.byref(flags), None, None)
            self.pending += b"\0" * (count.value * 2) if flags.value & 2 else C.string_at(data, count.value * 2)
            self.frames += count.value
            call(self.capture, 4, (C.c_uint32,), count.value)
            call(self.capture, 5, (C.POINTER(C.c_uint32),), C.byref(packet))

        # пока на компе тихо, Windows ничего не присылает: добиваем тишиной, чтобы WAV не укорачивался
        missing = int((time.perf_counter() - self.start) * self.rate) - self.frames
        if missing > self.rate // 5:
            missing -= self.rate // 20
            self.pending += b"\0" * (missing * 2)
            self.frames += missing

        out = []
        while len(self.pending) >= self.size:
            out.append(bytes(self.pending[:self.size]))
            del self.pending[:self.size]
        return out

    def close(self):
        try:
            call(self.client, 11, ())
        except OSError:
            pass
        for obj in (self.capture, self.client, self.device, self.enum):
            release(obj)
