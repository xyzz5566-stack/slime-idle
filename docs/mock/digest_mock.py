#!/usr/bin/env python3
"""
C -> B digestion sequence, three silhouettes, five progress points.
stdlib only (repo has no numpy/PIL; reads pixels through ffmpeg like recolor.py).

Locked design:
  * colour is picked for CONTRAST against the body, never by food class
  * one physics for every class; class only changes the silhouette
  * p 0.00-0.35 : silhouette, blurred, NO specular   (C)
  * p 0.35-0.70 : silhouette contrast collapses -> soft colour cloud (B)
  * p 0.70-1.00 : colour pulls back to the body, alpha dies, faint dark left

Not a shipping asset. Verifies that the three stages read as ONE event.
"""
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recolor import load_rgba, save_rgba, oklch_to_rgb  # noqa: E402

W = H = 1024
CX = CY = 512
HALF = 260                     # only touch this square
X0, Y0, X1, Y1 = CX - HALF, CY - HALF, CX + HALF, CY + HALF
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "out", "_mock")
STEPS = [0.0, 0.22, 0.45, 0.68, 1.0]

TINT = (0.55, 0.175, 28.0)     # warm: maximum contrast on the blue body
BODY_COL = (110, 190, 235)     # approximate body colour for the tail pull


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ silhouettes
def sil_leaf(x, y):
    """irregular leaf cluster, in local coords relative to centre"""
    inside = False
    for dx, dy, rx, ry in ((-18, -16, 34, 24), (20, -18, 32, 22), (2, 14, 36, 22)):
        if ((x - dx) / rx) ** 2 + ((y - dy) / ry) ** 2 <= 1.0:
            inside = True
            break
    if not inside:
        return 0.0
    # three small bites so it never reads as a perfect blob
    for nx, ny, nr in ((-40, 2, 9.0), (44, -4, 8.0), (6, 34, 8.5)):
        if (x - nx) ** 2 + (y - ny) ** 2 <= nr * nr:
            return 0.0
    return 1.0


def sil_fish(x, y):
    # body
    if (x / 44.0) ** 2 + (y / 26.0) ** 2 <= 1.0:
        return 1.0
    # tail: triangle (34,0) (80,-28) (76,24)
    ax, ay = 34.0, 0.0
    bx, by = 80.0, -28.0
    cx_, cy_ = 76.0, 24.0
    d1 = (x - bx) * (ay - by) - (ax - bx) * (y - by)
    d2 = (x - cx_) * (by - cy_) - (bx - cx_) * (y - cy_)
    d3 = (x - ax) * (cy_ - ay) - (cx_ - ax) * (y - ay)
    neg = (d1 < 0) or (d2 < 0) or (d3 < 0)
    pos = (d1 > 0) or (d2 > 0) or (d3 > 0)
    if not (neg and pos):
        return 1.0
    # dorsal fin
    if ((x + 6) / 16.0) ** 2 + ((y + 30) / 12.0) ** 2 <= 1.0:
        return 1.0
    return 0.0


def sil_crystal(x, y):
    import math as m
    ang = m.atan2(y, x)
    r = m.hypot(x, y)
    # hexagonal, alternating long / short radius
    sector = m.pi / 3.0
    k = (ang % sector) - sector / 2.0
    long_tip = (int((ang % (2 * sector)) / sector) % 2) == 0
    edge = (52.0 if long_tip else 40.0) / max(0.25, m.cos(k))
    if r > edge:
        return 0.0
    # facet split: a thin offset line, not a gap through the centre
    if abs(x * 0.55 - y * 0.83 - 9.0) < 1.6 and r < 40:
        return 0.0
    return 1.0


def build_mask(fn, scale):
    """sample the silhouette into a HALF*2 square grid at the given scale"""
    n = HALF * 2
    grid = [[0.0] * n for _ in range(n)]
    inv = 1.0 / scale
    for j in range(n):
        y = (Y0 + j + 0.5 - CY) * inv
        for i in range(n):
            x = (X0 + i + 0.5 - CX) * inv
            if -90 < x < 90 and -90 < y < 90:
                grid[j][i] = fn(x, y)
    return grid


def _box_pass(src, n, rad, horizontal):
    """one box blur pass using prefix sums (O(n^2) total)"""
    out = [[0.0] * n for _ in range(n)]
    span = 2 * rad + 1
    if horizontal:
        for j in range(n):
            row = src[j]
            pre = [0.0] * (n + 1)
            for i in range(n):
                pre[i + 1] = pre[i] + row[i]
            dst = out[j]
            for i in range(n):
                lo = max(0, i - rad)
                hi = min(n, i + rad + 1)
                dst[i] = (pre[hi] - pre[lo]) / (hi - lo)
    else:
        for i in range(n):
            pre = [0.0] * (n + 1)
            for j in range(n):
                pre[j + 1] = pre[j] + src[j][i]
            for j in range(n):
                lo = max(0, j - rad)
                hi = min(n, j + rad + 1)
                out[j][i] = (pre[hi] - pre[lo]) / (hi - lo)
    return out


def blur(grid, sigma):
    """approximate gaussian: three box passes"""
    if sigma <= 0.4:
        return grid
    n = len(grid)
    # box width matching a gaussian of this sigma
    rad = max(1, int(round(sigma * 1.15)))
    cur = grid
    for _ in range(3):
        cur = _box_pass(cur, n, rad, True)
        cur = _box_pass(cur, n, rad, False)
    return cur


def blob_grid(r, soft):
    n = HALF * 2
    g = [[0.0] * n for _ in range(n)]
    R = r * (1.0 + soft)
    for j in range(n):
        dy = (Y0 + j + 0.5) - CY
        for i in range(n):
            dx = (X0 + i + 0.5) - CX
            d = math.hypot(dx, dy)
            if d < R:
                g[j][i] = (1.0 - max(0.0, (d - r) / max(1e-6, R - r))) ** 1.6
    return g


def render(body, sil, p):
    buf = bytearray(body)

    sc = 1.0 - 0.22 * smooth(p)
    m = build_mask(sil, sc)
    # C stage keeps the silhouette readable; the edge only starts to give way
    # after the outline has already registered. Blurring hard from frame one
    # destroys the very thing stage C exists to preserve.
    m = blur(m, 1.2 + 6.0 * smooth(p / 0.55))

    r_blob = 26.0 + 58.0 * smooth(p)
    b = blob_grid(r_blob, 0.85)

    struct = smooth(1.0 - p / 0.55)
    fade = smooth(1.0 - p / 0.88) * 0.92

    # Two separate looks, because a silhouette and a stain are different objects:
    #   solid : readable warm food colour (stage C)
    #   stain : the jelly DARKENED, warm-biased (stage B). Darkening cannot cancel
    #           with the body hue the way a 50/50 RGB mix does.
    solid = oklch_to_rgb(TINT[0], TINT[1], TINT[2])
    stain_rgb = list(oklch_to_rgb(TINT[0] - 0.16, TINT[1] * 0.80, TINT[2]))

    pull = smooth((p - 0.66) / 0.34)
    if pull > 0.0:                       # tail: let the body win again
        solid = tuple(int(round(solid[k] * (1.0 - pull) + BODY_COL[k] * pull)) for k in range(3))

    n = HALF * 2
    # The silhouette can be near-opaque (it is an object); the cloud must not be,
    # or it reads as a flat disc instead of a stain.
    CLOUD_MAX = 0.82
    for j in range(n):
        y = Y0 + j
        mrow, brow = m[j], b[j]
        for i in range(n):
            a_shape = mrow[i] * struct * fade
            a_cloud = brow[i] * (1.0 - struct) * CLOUD_MAX * fade
            if a_shape <= 0.004 and a_cloud <= 0.004:
                continue
            x = X0 + i
            idx = (y * W + x) * 4
            px = [float(buf[idx + k]) for k in range(3)]
            if a_shape > 0.004:
                px = [px[k] * (1.0 - a_shape) + solid[k] * a_shape for k in range(3)]
            if a_cloud > 0.004:
                # warm-biased darkening: blue channel crushed hardest
                mul = (1.0 - 0.78 * a_cloud, 1.0 - 0.86 * a_cloud, 1.0 - 0.93 * a_cloud)
                px = [px[k] * mul[k] for k in range(3)]
                px = [px[k] * (1.0 - 0.45 * a_cloud) + stain_rgb[k] * (0.45 * a_cloud)
                      for k in range(3)]
            for k in range(3):
                buf[idx + k] = max(0, min(255, int(round(px[k]))))
    return buf


def main():
    os.makedirs(OUT, exist_ok=True)
    body = load_rgba(os.path.join(os.path.dirname(__file__), "..", "out", "tint_blue.png"), W, H)

    files = []
    for name, fn in (("farm", sil_leaf), ("fish", sil_fish), ("mineral", sil_crystal)):
        for i, p in enumerate(STEPS):
            f = os.path.join(OUT, "seq_%s_%d.png" % (name, i))
            save_rgba(f, render(body, fn, p), W, H)
            files.append(f)
            print("  ", os.path.basename(f))

    crop = "crop=424:424:300:300"
    ins = []
    for f in files:
        ins += ["-i", f]
    fc = ";".join("[%d:v]%s[c%d]" % (i, crop, i) for i in range(15))
    fc += ";[c0][c1][c2][c3][c4]hstack=5[r0]"
    fc += ";[c5][c6][c7][c8][c9]hstack=5[r1]"
    fc += ";[c10][c11][c12][c13][c14]hstack=5[r2]"
    fc += ";[r0][r1][r2]vstack=inputs=3,scale=1500:-1"
    sheet = os.path.join(OUT, "sequence_sheet.png")
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + ins + ["-filter_complex", fc, sheet], check=True)
    print("wrote", sheet)


if __name__ == "__main__":
    main()
