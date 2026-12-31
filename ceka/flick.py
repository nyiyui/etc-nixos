#! /nix/store/ra49w2fxwfvfji6ywy2b1yf1ln5fqamx-python3-3.14.10-env/bin/python3.14
import ctypes
import signal
import subprocess
import sys

import evdev
from evdev import ecodes as e, ff

KEY = 300

# tap, left, up, right, down
GRID = [
    ["あいうえお", "かきくけこ", "さしすせそ", "BS"],
    ["たちつてと", "なにぬねの", "はひふへほ", "SPACE"],
    ["まみむめも", "や（ゆ）よ", "らりるれろ", "ENTER"],
    ["MOD", "わをんー", "、。？！", "EXIT"],
]

ROMAJI = {}
for kana, cons in zip(
    ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ", "まみむめも", "らりるれろ",
     "がぎぐげご", "ざじずぜぞ", "だぢづでど", "ばびぶべぼ", "ぱぴぷぺぽ", "ぁぃぅぇぉ"],
    ["", "k", "s", "t", "n", "h", "m", "r", "g", "z", "d", "b", "p", "x"],
):
    ROMAJI.update({k: cons + v for k, v in zip(kana, "aiueo")})
ROMAJI.update({
    "や": "ya", "ゆ": "yu", "よ": "yo", "ゃ": "xya", "ゅ": "xyu", "ょ": "xyo",
    "わ": "wa", "ゎ": "xwa", "を": "wo", "ん": "nn", "っ": "xtu", "ゔ": "vu",
    "ー": "-", "、": ",", "。": ".", "？": "?", "！": "!", "（": "(", "）": ")",
})

CYCLES = ["かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ",
          "ただ", "ちぢ", "つっづ", "てで", "とど", "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ",
          "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "やゃ", "ゆゅ", "よょ", "わゎ"]
NEXT = {c[i]: c[(i + 1) % len(c)] for c in CYCLES for i in range(len(c))}

TARMAK4 = {"f": "E", "g": "T", "j": "Y", "y": "O", "r": "S", "s": "D", "t": "F", "d": "G",
           "n": "J", "e": "K", "o": "SEMICOLON", "p": "R", "k": "N"}
CHARKEY = {c: (getattr(e, "KEY_" + TARMAK4.get(c, c.upper())), False) for c in "abcdefghijklmnopqrstuvwxyz"}
CHARKEY.update({
    ",": (e.KEY_COMMA, False), ".": (e.KEY_DOT, False), "-": (e.KEY_MINUS, False),
    "?": (e.KEY_SLASH, True), "!": (e.KEY_1, True), "(": (e.KEY_9, True), ")": (e.KEY_0, True),
})
SPECIAL = {"BS": e.KEY_BACKSPACE, "SPACE": e.KEY_SPACE, "ENTER": e.KEY_ENTER}


def find_touchpad():
    for path in evdev.list_devices():
        dev = evdev.InputDevice(path)
        caps = dev.capabilities()
        abs_codes = [c for c, _ in caps.get(e.EV_ABS, [])]
        if (e.ABS_X in abs_codes and e.ABS_Y in abs_codes and e.BTN_TOOL_FINGER in caps.get(e.EV_KEY, [])
                and e.INPUT_PROP_DIRECT not in dev.input_props()):
            return dev
        dev.close()
    sys.exit("no touchpad found")


def direction(dx, dy):
    if max(abs(dx), abs(dy)) < 0.3:
        return 0
    if abs(dx) > abs(dy):
        return 1 if dx < 0 else 3
    return 2 if dy < 0 else 4


class Flick:
    def __init__(self, ui):
        self.ui = ui
        self.last = None
        self.line = []

    def flush(self):
        print("".join(self.line), flush=True)
        self.line = []

    def tap(self, code, shift=False):
        if shift:
            self.ui.write(e.EV_KEY, e.KEY_LEFTSHIFT, 1)
        self.ui.write(e.EV_KEY, code, 1)
        self.ui.write(e.EV_KEY, code, 0)
        if shift:
            self.ui.write(e.EV_KEY, e.KEY_LEFTSHIFT, 0)
        self.ui.syn()

    def kana(self, k):
        for c in ROMAJI[k]:
            self.tap(*CHARKEY[c])
        self.last = k
        self.line.append(k)

    def press(self, row, col, d):
        key = GRID[row][col]
        if key == "EXIT":
            sys.exit(0)
        elif key == "MOD":
            if self.last in NEXT:
                self.tap(e.KEY_BACKSPACE)
                self.line.pop()
                self.kana(NEXT[self.last])
        elif key == "SPACE" and d in (1, 3):
            self.tap(e.KEY_LEFT if d == 1 else e.KEY_RIGHT)
            self.last = None
        elif key in SPECIAL:
            self.tap(SPECIAL[key])
            self.last = None
            if key == "BS" and self.line:
                self.line.pop()
            elif key == "SPACE":
                self.line.append(" ")
            elif key == "ENTER":
                self.flush()
        elif d < len(key):
            self.kana(key[d])


class Haptic(ctypes.Structure):
    _fields_ = [("hid_usage", ctypes.c_uint16), ("vendor_id", ctypes.c_uint16), ("vendor_waveform_page", ctypes.c_uint8),
                ("intensity", ctypes.c_uint16), ("repeat_count", ctypes.c_uint16), ("retrigger_period", ctypes.c_uint16)]


def upload_haptic(pad, usage=0x1003, intensity=100):
    effect = ff.Effect(e.FF_HAPTIC, -1, 0, ff.Trigger(0, 0), ff.Replay(0, 0), ff.EffectType())
    haptic = Haptic(hid_usage=usage, intensity=intensity)
    ctypes.memmove(ctypes.addressof(effect.u), ctypes.addressof(haptic), ctypes.sizeof(haptic))
    return pad.upload_effect(effect)


def main():
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    pad = find_touchpad()
    xi, yi = pad.absinfo(e.ABS_X), pad.absinfo(e.ABS_Y)
    x0, y0 = xi.max - xi.min - 4 * KEY - 100, 60 - KEY / 2
    click = upload_haptic(pad) if e.FF_HAPTIC in pad.capabilities().get(e.EV_FF, []) else None
    keys = [code for code, _ in CHARKEY.values()] + list(SPECIAL.values()) + [e.KEY_LEFTSHIFT, e.KEY_LEFT, e.KEY_RIGHT]
    with evdev.UInput({e.EV_KEY: keys}, name="flick") as ui:
        flick = Flick(ui)
        pad.grab()
        subprocess.run(["fcitx5-remote", "-s", "mozc"])
        subprocess.run(["busctl", "--user", "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                        "org.freedesktop.Notifications", "Notify", "susssasa{sv}i",
                        "flick", "0", "", "Flick keyboard on", "", "0", "0", "2000"], stdout=subprocess.DEVNULL)
        x = y = 0
        touching = False
        start = cell = None
        try:
            for ev in pad.read_loop():
                if ev.type == e.EV_ABS and ev.code == e.ABS_X:
                    x = ev.value - xi.min
                elif ev.type == e.EV_ABS and ev.code == e.ABS_Y:
                    y = ev.value - yi.min
                elif ev.type == e.EV_KEY and ev.code == e.BTN_TOUCH:
                    touching = bool(ev.value)
                elif ev.type == e.EV_SYN and ev.code == e.SYN_REPORT:
                    if touching:
                        now = (int((x - x0) // KEY), int((y - y0) // KEY))
                        if start is None:
                            start = (x, y)
                        elif now != cell and click is not None:
                            pad.write(e.EV_FF, click, 1)
                        cell = now
                    elif start is not None:
                        col, row = int((start[0] - x0) // KEY), int((start[1] - y0) // KEY)
                        if 0 <= row < 4 and 0 <= col < 4:
                            flick.press(row, col, direction((x - start[0]) / KEY, (y - start[1]) / KEY))
                        start = None
        finally:
            if flick.line:
                flick.flush()


if __name__ == "__main__":
    main()
