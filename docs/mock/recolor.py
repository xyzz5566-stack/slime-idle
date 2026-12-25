#!/usr/bin/env python3
"""
SlimeIdle recolour tool  (stdlib only + ffmpeg)

Rotates the body hue in OKLCH space while preserving:
  - per-stop lightness (L)
  - per-stop chroma (C)
  - the 218 -> 240 hue DRIFT down the body (this drift is what makes it read as jelly)

Highlights stay white. The outline follows the body hue but keeps its own L/C.

Usage:
  python3 recolor.py --in body_ball.png --hue -120 --out out/body_ball__pink.png
  python3 recolor.py --in body_ball.png --to pink
  python3 recolor.py --list

No pip, no PIL, no numpy. Reads RGBA through ffmpeg.
"""

import argparse
import json
import math
import os
import subprocess
import sys

# ---------------------------------------------------------------- colour math

def srgb_to_linear(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def linear_to_srgb(c):
    c = 0.0 if c < 0 else (1.0 if c > 1 else c)
    v = c * 12.92 if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055
    return max(0, min(255, int(round(v * 255))))


def rgb_to_oklab(r, g, b):
    r, g, b = srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b)
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s = (x ** (1 / 3) if x > 0 else -((-x) ** (1 / 3)) for x in (l, m, s))
    return (
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    )


def oklab_to_rgb(L, a, b):
    l = L + 0.3963377774 * a + 0.2158037573 * b
    m = L - 0.1055613458 * a - 0.0638541728 * b
    s = L - 0.0894841775 * a - 1.2914855480 * b
    l, m, s = (x ** 3 for x in (l, m, s))
    r = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    bb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return linear_to_srgb(r), linear_to_srgb(g), linear_to_srgb(bb)


def rgb_to_oklch(r, g, b):
    L, a, bb = rgb_to_oklab(r, g, b)
    C = math.hypot(a, bb)
    H = math.degrees(math.atan2(bb, a)) % 360.0
    return L, C, H


def oklch_to_rgb(L, C, H):
    rad = math.radians(H)
    return oklab_to_rgb(L, C * math.cos(rad), C * math.sin(rad))


def hex_to_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def rgb_to_hex(c):
    return "#%02X%02X%02X" % tuple(c)


# ---------------------------------------------------------------- presets
# Hue delta relative to the blue baseline (H ~ 218-240).
# L and C are NOT changed: only hue rotates, so the material stays identical.

# The blue baseline sits at OKLCH hue ~234 (measured, see palette-v1.json).
# Deltas are absolute degrees from THAT, so "red" is 29 - 234 = -205 (== +155).
# chroma is a multiplier: low-chroma hues (yellow, red) need a boost to read
# as the colour people name, otherwise they look khaki / dusty.
BASE_HUE = 233.6

PRESETS = {
    "blue":    (0.0,    1.00, 0.00),   # baseline, the approved body_ball
    "cyan":    (-33.6,  1.00, 0.00),
    "teal":    (-53.6,  1.05, 0.00),
    "green":   (-83.6,  1.15, 0.02),
    "lime":    (-105.6, 1.25, 0.05),
    "yellow":  (-133.6, 1.55, 0.11),
    "orange":  (-173.6, 1.35, 0.02),
    "red":     (+155.4, 1.30, 0.03),
    "pink":    (+121.4, 1.20, 0.04),
    "magenta": (+96.4,  1.15, 0.02),
    "purple":  (+66.4,  1.10, 0.00),
}

# Pixels brighter than this (and low chroma) are treated as specular white
# and are never tinted.
# Specular protection uses the QUANTISED lightness byte (0..255) so that this
# script and the tintmap decoder agree bit-for-bit. Using a float threshold
# here made 8-bit rounding decide whether a pixel was protected (0.930 stored
# as 237 becomes 0.9294 and silently fails a `> 0.93` test).
WHITE_L_BYTE = 236          # ~0.9255
WHITE_C_MAX = 0.06


# ---------------------------------------------------------------- io

def load_rgba(path, w, h):
    """Return a bytearray of RGBA via ffmpeg. No PIL needed."""
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo",
         "-pix_fmt", "rgba", "-"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True,
    ).stdout
    if len(out) != w * h * 4:
        sys.exit("unexpected byte count %d (expected %d)" % (len(out), w * h * 4))
    return bytearray(out)


def save_rgba(path, buf, w, h):
    os.makedirs(os.path.dirname(os.path.abspath(path)) or ".", exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y",
         "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "%dx%d" % (w, h),
         "-i", "-", "-pix_fmt", "rgba", path],
        input=bytes(buf), check=True,
    )


# ---------------------------------------------------------------- core

def rotate_hue(buf, w, h, delta_deg, protect_white=True, saturate=1.0, lift=0.0):
    """Rotate hue of every opaque pixel by delta_deg, preserving L and C."""
    cache = {}
    tinted = kept = 0
    for i in range(0, len(buf), 4):
        a = buf[i + 3]
        if a == 0:
            continue
        key = (buf[i], buf[i + 1], buf[i + 2])
        hit = cache.get(key)
        if hit is None:
            L, C, H = rgb_to_oklch(*key)
            if protect_white and int(round(L * 255)) >= WHITE_L_BYTE and C < WHITE_C_MAX:
                hit = key  # specular highlight: leave alone
                kept += 1
            else:
                C2 = min(C * saturate, 0.37)
                # lift pushes dark areas up so low-chroma hues (yellow) don't
                # sink into olive; it scales with how dark the pixel already is
                L2 = L + lift * (1.0 - L) * 2.0
                hit = oklch_to_rgb(min(L2, 0.99), C2, (H + delta_deg) % 360.0)
                tinted += 1
            cache[key] = hit
        buf[i], buf[i + 1], buf[i + 2] = hit
    return tinted, kept, len(cache)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--in", dest="src", required=False, default="body_ball.png")
    ap.add_argument("--out", dest="dst")
    ap.add_argument("--hue", type=float, help="hue delta in degrees, e.g. -120")
    ap.add_argument("--to", choices=sorted(PRESETS), help="named preset")
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--saturate", type=float, default=None,
                    help="multiply chroma; 1.0 keeps the original material")
    ap.add_argument("--lift", type=float, default=None,
                    help="raise dark areas (0-0.2); stops yellow sinking into olive")
    ap.add_argument("--keep-white", action="store_true", default=True)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if args.list:
        print("presets (hue delta from blue baseline H=%.1f):" % BASE_HUE)
        for k, (d, s, lf) in sorted(PRESETS.items(), key=lambda kv: kv[1][0]):
            print("  %-8s %+7.1f deg  chroma x%.2f  lift %+.2f" % (k, d, s, lf))
        return

    if args.to is not None:
        delta, sat, lift = PRESETS[args.to]
        if args.saturate is None:
            args.saturate = sat
        if args.lift is None:
            args.lift = lift
    elif args.hue is not None:
        delta = args.hue
    else:
        sys.exit("need --hue or --to (see --list)")
    if args.saturate is None:
        args.saturate = 1.0
    if args.lift is None:
        args.lift = 0.0

    if not args.dst:
        base = os.path.splitext(os.path.basename(args.src))[0]
        tag = args.to or ("h%+d" % int(delta))
        args.dst = "out/%s__%s.png" % (base, tag)

    w = h = args.size
    buf = load_rgba(args.src, w, h)
    tinted, kept, uniq = rotate_hue(buf, w, h, delta, True, args.saturate, args.lift)
    save_rgba(args.dst, buf, w, h)

    print("in   %s" % args.src)
    print("out  %s" % args.dst)
    print("hue  %+.1f deg  (chroma x%.2f, lift %+.2f)" % (delta, args.saturate, args.lift))
    print("unique colours %d   tinted %d   white-protected %d" % (uniq, tinted, kept))


if __name__ == "__main__":
    main()
