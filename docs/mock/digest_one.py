#!/usr/bin/env python3
"""
Single example of the agreed digest treatment.

  circle only, no specular
  colour = food HUE + (bodyL - 0.22), never a fixed hex
  digestion lowers nothing but L -> colour returns to the body and vanishes

Renders one food (meat, hue 25) on the blue body at 5 progress points.
"""
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recolor import load_rgba, save_rgba, oklch_to_rgb

W = H = 1024
CX, CY = 512, 470
BODY_L = 0.810          # measured from out/body_blue.png
BODY_C = 0.111
BODY_H = 228.5
OFFSET = 0.22
FOOD_H, FOOD_C = 25.0, 0.135
R0 = 46.0
STEPS = [0.0, 0.25, 0.5, 0.75, 1.0]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "out", "_mock")


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def render(body, p):
    buf = bytearray(body)

    # gets smaller as it goes
    r = R0 * (1.0 - 0.97 * smooth(p))
    # sinks while it is digested
    cy = CY + 34.0 * smooth(p)
    # edge softens: a dissolving thing has no crisp outline
    soft = max(0.8, r * 0.22)

    # the whole rule: lightness climbs back to the body, chroma fades with it
    # Hue is the food's identity and must not rotate (it would pass through
    # magenta/purple on the way to blue). Instead the orb keeps its warm hue and
    # its coverage falls away, so the body wins by alpha rather than by mixing.
    # Chroma drops slightly so the last visible state is a shadow, not a spot.
    t = smooth(p)
    L = (BODY_L - OFFSET) - 0.05 * t
    C = FOOD_C * (1.0 - 0.35 * t)
    col = oklch_to_rgb(L, C, FOOD_H)
    # Coverage stays at 1.0 the whole time. Any alpha fade would blend the warm
    # hue with the blue body and cross grey again - that is the one thing we must
    # never allow. The orb therefore leaves by shrinking to nothing, keeping full
    # opacity until its last few pixels.

    x0, x1 = int(CX - r - soft - 3), int(CX + r + soft + 3)
    y0, y1 = int(cy - r - soft - 3), int(cy + r + soft + 3)

    for y in range(max(0, y0), min(H, y1)):
        for x in range(max(0, x0), min(W, x1)):
            d = math.hypot(x - CX, y - cy)
            a = (r + soft - d) / soft
            if a <= 0.0:
                continue
            a = min(1.0, a)
            a = a * a * (3 - 2 * a)          # soft shoulder, no hard rim
            i = (y * W + x) * 4
            for k in range(3):
                buf[i + k] = int(round(buf[i + k] * (1.0 - a) + col[k] * a))
    return buf


def main():
    os.makedirs(OUT, exist_ok=True)
    body = load_rgba(os.path.join(os.path.dirname(__file__), "..", "out", "body_blue.png"), W, H)
    files = []
    for i, p in enumerate(STEPS):
        f = os.path.join(OUT, "one_%d.png" % i)
        save_rgba(f, render(body, p), W, H)
        files.append(f)

    ins = []
    for f in files:
        ins += ["-i", f]
    fc = ";".join("[%d:v]crop=560:620:232:150[c%d]" % (i, i) for i in range(5))
    fc += ";[c0][c1][c2][c3][c4]hstack=5,scale=1600:-1"
    sheet = os.path.join(OUT, "one_sheet.png")
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + ins + ["-filter_complex", fc, sheet], check=True)
    print("wrote", sheet)


if __name__ == "__main__":
    main()
