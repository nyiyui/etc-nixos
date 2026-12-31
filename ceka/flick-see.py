#! /nix/store/ra49w2fxwfvfji6ywy2b1yf1ln5fqamx-python3-3.14.10-env/bin/python3.14
import argparse
import importlib.machinery
import math
import os
import shutil
import unicodedata

from evdev import ecodes as e

flick = importlib.machinery.SourceFileLoader(
    "flick", os.path.join(os.path.dirname(os.path.realpath(shutil.which("flick"))), ".flick-wrapped")
).load_module()

KEY = 300
CW, CH = 16, 5
DIRS = ["tap", "left", "up", "right", "down"]
NAMES = {"BS": "⌫", "SPACE": "空白 ←→", "ENTER": "改行", "ESC": "Esc", "EXIT": "終了", "MOD": "小゛゜"}


def width(s):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in s)


def put(canvas, r, c, s):
    for ch in s:
        w = width(ch)
        if 0 <= r < len(canvas) and 0 <= c and c + w <= len(canvas[0]):
            for i in range(w):
                old = canvas[r][c + i]
                if old == "":
                    canvas[r][c + i - 1] = " "
                elif width(old) == 2:
                    canvas[r][c + i + 1] = " "
            canvas[r][c] = ch
            for i in range(1, w):
                canvas[r][c + i] = ""
        c += w


def layout(pw, ph, x0, y0):
    canvas = [["."] * (int(pw / KEY * CW) + 1) for _ in range(int(ph / KEY * CH) + 1)]
    gx, gy = round(x0 / KEY * CW), round(y0 / KEY * CH)
    for r in range(CH * 4 + 1):
        for c in range(CW * 4 + 1):
            if r % CH == 0 and c % CW == 0:
                s = "+"
            elif r % CH == 0:
                s = "-"
            elif c % CW == 0:
                s = "|"
            else:
                s = " "
            put(canvas, gy + r, gx + c, s)
    for row in range(4):
        for col in range(4):
            key = flick.GRID[row][col]
            top, mid = gy + row * CH, gx + col * CW + CW // 2
            if key in NAMES:
                put(canvas, top + 2, mid - width(NAMES[key]) // 2, NAMES[key])
                continue
            k = list(key) + [" "] * (5 - len(key))
            put(canvas, top + 1, mid - 1, k[2])
            put(canvas, top + 2, mid - 5, k[1])
            put(canvas, top + 2, mid - 1, k[0])
            put(canvas, top + 2, mid + 3, k[3])
            put(canvas, top + 3, mid - 1, k[4])
    return canvas


def mark(canvas, p, s):
    put(canvas, math.floor(p[1] / KEY * CH), math.floor(p[0] / KEY * CW), s)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--keys-only", action="store_true", help="draw only the key grid, not the rest of the touchpad")
    args = ap.parse_args()
    pad = flick.find_touchpad()
    xi, yi = pad.absinfo(e.ABS_X), pad.absinfo(e.ABS_Y)
    pw, ph = xi.max - xi.min, yi.max - yi.min
    x0, y0 = pw - 4 * KEY - 100, 60 - KEY / 2
    vx, vy, vw, vh = (x0, y0, 4 * KEY, 4 * KEY) if args.keys_only else (0, 0, pw, ph)
    header = (f"{pad.path} {pad.name}\n"
              f"X {xi.min}..{xi.max} res {xi.resolution}  Y {yi.min}..{yi.max} res {yi.resolution}  "
              f"key {KEY}x{KEY}, grid at ({x0:.0f},{y0:.0f})\n"
              f"(S=touch down, E=lift, *=finger, .=pad outside grid)  ^C to quit")
    history = []
    x = y = 0
    touching = False
    start = None
    pad.grab()

    def draw():
        canvas = layout(vw, vh, x0 - vx, y0 - vy)
        if start is not None:
            mark(canvas, (start[0] - vx, start[1] - vy), "S")
            mark(canvas, (x - vx, y - vy), "*")
        elif history:
            mark(canvas, (history[-1][0][0] - vx, history[-1][0][1] - vy), "S")
            mark(canvas, (history[-1][1][0] - vx, history[-1][1][1] - vy), "E")
        lines = ["".join(r) for r in canvas]
        for s, end, cell, dx, dy, d, out in history[-8:]:
            lines.append(f"start ({s[0]:5d},{s[1]:5d}) end ({end[0]:5d},{end[1]:5d}) {cell:6s} "
                         f"d=({dx:+.2f},{dy:+.2f}) {DIRS[d]:5s} -> {out}")
        print("\x1b[H\x1b[2J" + header + "\n" + "\n".join(lines), flush=True)

    draw()
    try:
        for ev in pad.read_loop():
            if ev.type == e.EV_ABS and ev.code == e.ABS_X:
                x = ev.value - xi.min
            elif ev.type == e.EV_ABS and ev.code == e.ABS_Y:
                y = ev.value - yi.min
            elif ev.type == e.EV_KEY and ev.code == e.BTN_TOUCH:
                touching = bool(ev.value)
            elif ev.type == e.EV_SYN and ev.code == e.SYN_REPORT:
                if touching and start is None:
                    start = (x, y)
                elif not touching and start is not None:
                    col, row = int((start[0] - x0) // KEY), int((start[1] - y0) // KEY)
                    dx, dy = (x - start[0]) / KEY, (y - start[1]) / KEY
                    d = flick.direction(dx, dy)
                    if 0 <= row < 4 and 0 <= col < 4:
                        cell = f"r{row}c{col}"
                        key = flick.GRID[row][col]
                        if key == "SPACE" and d in (1, 3):
                            out = "Left" if d == 1 else "Right"
                        else:
                            out = NAMES.get(key) or (key[d] if d < len(key) else "(nothing)")
                    else:
                        cell, out = "out", "(nothing)"
                    history.append((start, (x, y), cell, dx, dy, d, out))
                    start = None
                elif not touching:
                    continue
                draw()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
