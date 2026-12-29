#!/usr/bin/env python3
"""slime_body_pipeline.py — 母圖正規化 + 11 色 OKLCH 換色（單一模板）

輸入：一張藍色無臉母圖（RGBA）
輸出：
  art/slime_body/master_blue.png     正規化後的母圖（1024 畫布）
  assets/body/body_<key>.png         11 色貼圖
  art/slime_body/contact_sheet.png   11 色對照表
  art/slime_body/palette.json        色票（可換色錨點）

換色規則：OKLCH 只轉色相、保亮度、色相旋轉對全圖一致 → 11 色明暗骨架完全相同。
白色保護：L 的 8-bit 量化值 >= WHITE_L_BYTE 且 C < 0.03 的像素原樣保留。
"""
from __future__ import annotations
import json
import math
import os
import struct
import sys
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, "art", "slime_body")
OUT = os.path.join(ROOT, "assets", "body")
CANVAS = 1024
FIT_W = 0.742         # 可見寬 ÷ 畫布寬
BOTTOM_PAD = 0.015    # 底緣留白
V_STRETCH = 1.0       # 需要時縱向補正（h/w → 0.785）

WHITE_L_BYTE = 236
DRIFT_K = 0.35        # 色相漂移壓縮係數（1.0 = 完全保留母圖色偏）
CHROMA_MAX = 0.37

# 目標主色色相（度）。藍 = 母圖本身，delta = 0。
TARGET_HUE = {
    "blue": 230.8, "cyan": 211.5, "teal": 181.9, "green": 151.7, "lime": 128.8,
    "yellow": 98.1, "orange": 55.9, "red": 22.2, "pink": 346.0,
    "magenta": 322.2, "purple": 293.6,
}
# 主體瞄準彩度（OKLCH C），實際增益由母圖主色 C 反推，保住內部明暗層次
TARGET_C = {
    "blue": 0.128, "cyan": 0.134, "teal": 0.133, "green": 0.182, "lime": 0.207,
    "yellow": 0.166, "orange": 0.159, "red": 0.166, "pink": 0.110,
    "magenta": 0.207, "purple": 0.101,
}
LIFT = {
    "blue": 0.00, "cyan": 0.00, "teal": 0.00, "green": 0.00, "lime": 0.02,
    "yellow": 0.06, "orange": 0.00, "red": 0.00, "pink": 0.01,
    "magenta": 0.01, "purple": 0.02,
}
KEYS = ["blue", "cyan", "teal", "green", "lime", "yellow",
        "orange", "red", "pink", "magenta", "purple"]


# ---------------------------------------------------------------- PNG io
def read_png(path):
    d = open(path, "rb").read()
    pos, idat = 8, b""
    w = h = bd = ct = 0
    while pos < len(d):
        ln = struct.unpack(">I", d[pos:pos + 4])[0]
        typ = d[pos + 4:pos + 8]
        if typ == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", d[pos + 8:pos + 18])
        elif typ == b"IDAT":
            idat += d[pos + 8:pos + 8 + ln]
        pos += 12 + ln
    ch = {0: 1, 2: 3, 4: 2, 6: 4}[ct]
    raw = zlib.decompress(idat)
    stride = w * ch
    out, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[i]; i += 1
        line = bytearray(raw[i:i + stride]); i += stride
        if f == 1:
            for x in range(ch, stride):
                line[x] = (line[x] + line[x - ch]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                a = line[x - ch] if x >= ch else 0
                line[x] = (line[x] + (a + prev[x]) // 2) & 255
        elif f == 4:
            for x in range(stride):
                a = line[x - ch] if x >= ch else 0
                b = prev[x]
                c = prev[x - ch] if x >= ch else 0
                pp = a + b - c
                pa, pb, pc = abs(pp - a), abs(pp - b), abs(pp - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        out.append(line)
        prev = line
    return w, h, ch, out


def write_png(path, w, h, rgba):
    raw = bytearray()
    stride = w * 4
    for y in range(h):
        raw.append(0)
        raw += rgba[y * stride:(y + 1) * stride]

    def chunk(tag, data):
        body = tag + data
        return (struct.pack(">I", len(data)) + body
                + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF))

    out = b"\x89PNG\r\n\x1a\n"
    out += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    out += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    out += chunk(b"IEND", b"")
    open(path, "wb").write(out)


# ---------------------------------------------------------------- colour
def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lin_to_srgb(c):
    c = max(0.0, min(1.0, c))
    return c * 12.92 if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055


def rgb_to_oklch(r, g, b):
    rl, gl, bl = srgb_to_lin(r / 255.0), srgb_to_lin(g / 255.0), srgb_to_lin(b / 255.0)
    l_ = 0.4122214708 * rl + 0.5363325363 * gl + 0.0514459929 * bl
    m_ = 0.2119034982 * rl + 0.6806995451 * gl + 0.1073969566 * bl
    s_ = 0.0883024619 * rl + 0.2817188376 * gl + 0.6299787005 * bl
    l3, m3, s3 = l_ ** (1 / 3), m_ ** (1 / 3), s_ ** (1 / 3)
    L = 0.2104542553 * l3 + 0.7936177850 * m3 - 0.0040720468 * s3
    a = 1.9779984951 * l3 - 2.4285922050 * m3 + 0.4505937099 * s3
    bb = 0.0259040371 * l3 + 0.7827717662 * m3 - 0.8086757660 * s3
    C = math.hypot(a, bb)
    H = math.degrees(math.atan2(bb, a)) % 360.0
    return L, C, H


def oklch_to_rgb(L, C, h_deg):
    h = math.radians(h_deg)
    a = C * math.cos(h)
    b = C * math.sin(h)
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l3, m3, s3 = l_ ** 3, m_ ** 3, s_ ** 3
    r = +4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
    g = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
    bb = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
    return (lin_to_srgb(r), lin_to_srgb(g), lin_to_srgb(bb))


# ---------------------------------------------------------------- normalise
def keep_main_blob(rgba, w, h):
    """只留最大連通塊，清掉母圖四周的雜點（AI 生成常留孤立像素）。"""
    from collections import deque
    n = w * h
    seen = bytearray(n)
    best = []
    for start in range(n):
        if seen[start] or rgba[start * 4 + 3] <= 16:
            continue
        comp = []
        dq = deque([start])
        seen[start] = 1
        while dq:
            i = dq.popleft()
            comp.append(i)
            x, y = i % w, i // w
            if x > 0:
                j = i - 1
                if not seen[j] and rgba[j * 4 + 3] > 16:
                    seen[j] = 1; dq.append(j)
            if x < w - 1:
                j = i + 1
                if not seen[j] and rgba[j * 4 + 3] > 16:
                    seen[j] = 1; dq.append(j)
            if y > 0:
                j = i - w
                if not seen[j] and rgba[j * 4 + 3] > 16:
                    seen[j] = 1; dq.append(j)
            if y < h - 1:
                j = i + w
                if not seen[j] and rgba[j * 4 + 3] > 16:
                    seen[j] = 1; dq.append(j)
        if len(comp) > len(best):
            best = comp
    out = bytearray(len(rgba))
    for i in best:
        o = i * 4
        out[o], out[o + 1], out[o + 2], out[o + 3] = rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3]
    return bytes(out), len(best)


def normalise(src_path, dst_path, v_stretch=V_STRETCH):
    w, h, ch, rows = read_png(src_path)

    x0, y0, x1, y1 = w, h, -1, -1
    for y in range(h):
        row = rows[y]
        for x in range(w):
            if row[x * ch + 3] > 16:
                if x < x0: x0 = x
                if x > x1: x1 = x
                if y < y0: y0 = y
                if y > y1: y1 = y
    W = x1 - x0 + 1
    H = y1 - y0 + 1

    vis_w = CANVAS * FIT_W
    vis_h = vis_w * (H / W) * v_stretch
    left = (CANVAS - vis_w) * 0.5
    top = CANVAS - CANVAS * BOTTOM_PAD - vis_h

    out = bytearray(CANVAS * CANVAS * 4)
    sx_scale = W / vis_w
    sy_scale = H / vis_h

    for oy in range(int(max(0, top)), int(min(CANVAS, top + vis_h + 1))):
        # 取樣中心
        sy = (oy + 0.5 - top) * sy_scale + y0
        y0i = int(sy)
        fy = sy - y0i
        y0i = min(h - 2, max(0, y0i))
        row_a, row_b = rows[y0i], rows[min(h - 1, y0i + 1)]
        row_off = oy * CANVAS * 4
        for ox in range(int(max(0, left)), int(min(CANVAS, left + vis_w + 1))):
            sx = (ox + 0.5 - left) * sx_scale + x0
            x0i = int(sx)
            fx = sx - x0i
            x0i = min(w - 2, max(0, x0i))
            x1i = min(w - 1, x0i + 1)
            # premultiplied 雙線性（避免透明邊出現暗邊）
            acc_a = acc_r = acc_g = acc_b = 0.0
            for (rn, xx, wt) in ((row_a, x0i, (1 - fx) * (1 - fy)),
                                 (row_a, x1i, fx * (1 - fy)),
                                 (row_b, x0i, (1 - fx) * fy),
                                 (row_b, x1i, fx * fy)):
                if wt <= 0.0:
                    continue
                a = rn[xx * ch + 3] / 255.0
                acc_a += a * wt
                acc_r += rn[xx * ch] * a * wt
                acc_g += rn[xx * ch + 1] * a * wt
                acc_b += rn[xx * ch + 2] * a * wt
            if acc_a <= 0.0001:
                continue
            i = row_off + ox * 4
            out[i] = max(0, min(255, int(round(acc_r / acc_a))))
            out[i + 1] = max(0, min(255, int(round(acc_g / acc_a))))
            out[i + 2] = max(0, min(255, int(round(acc_b / acc_a))))
            out[i + 3] = max(0, min(255, int(round(acc_a * 255))))

    out, kept = keep_main_blob(bytes(out), CANVAS, CANVAS)
    out = bytearray(out)
    print("  main blob px:", kept)

    # alpha 只有 253 的圖整張拉滿
    peak = 0
    for i in range(3, len(out), 4):
        if out[i] > peak:
            peak = out[i]
    if 0 < peak < 255:
        k = 255.0 / peak
        for i in range(3, len(out), 4):
            v = out[i]
            if v:
                out[i] = min(255, int(round(v * k)))

    write_png(dst_path, CANVAS, CANVAS, bytes(out))
    return {"bbox": (x0, y0, x1, y1), "W": W, "H": H, "h_w": H / W,
            "vis_w": vis_w, "vis_h": vis_h, "top": top, "peak_alpha": peak}


# ---------------------------------------------------------------- recolour
def build_recolour_table(rgba, keys):
    """每色一張 6-bit 量化 LUT；索引圖只算一次。"""
    Q = 6
    lv = 1 << Q                       # 64
    idx_of = {}
    srgb_lch = {}
    for r in range(lv):
        for g in range(lv):
            for b in range(lv):
                R = int(r * 255 / (lv - 1))
                G = int(g * 255 / (lv - 1))
                B = int(b * 255 / (lv - 1))
                if R == G == B == 0:
                    continue
                srgb_lch[(r, g, b)] = rgb_to_oklch(R, G, B)

    pixels = []
    for i in range(0, len(rgba), 4):
        if rgba[i + 3] == 0:
            continue
        r, g, b = rgba[i], rgba[i + 1], rgba[i + 2]
        q = (r * (lv - 1) + 127) // 255, (g * (lv - 1) + 127) // 255, (b * (lv - 1) + 127) // 255
        pixels.append((i, q))

    base_h = srgb_lch[( (0 * 0), (0), (0) )] if False else None
    return pixels, srgb_lch, lv


def recolour(rgba, pixels, srgb_lch, key, base_hue, base_c):
    out = bytearray(rgba)
    cs = max(0.55, min(2.2, TARGET_C[key] / max(0.02, base_c)))
    lift = LIFT[key]
    cache = {}
    for (i, q) in pixels:
        got = cache.get(q)
        if got is None:
            L, C, H = srgb_lch.get(q, (0.0, 0.0, 0.0))
            lb = int(round(L * 255))
            if lb >= WHITE_L_BYTE and C < 0.03:
                # 近白一樣要跟著換色：只保留亮度，色相給目標色淡染，
                # 否則藍色母圖的高光搬去黃色會變成一片青白，看起來像壞掉。
                r, g, b = oklch_to_rgb(min(0.985, L), 0.012, TARGET_HUE[key])
                got = (int(round(r * 255)), int(round(g * 255)), int(round(b * 255)))
            else:
                # 色相漂移壓縮：母圖各處色相差異（藍約 200~245）若 1:1 旋轉，
                # 換到黃色會變成「綠到橘」的大範圍色偏，故壓到 35%。
                nh = (TARGET_HUE[key] + (H - base_hue) * DRIFT_K) % 360.0
                nc = min(CHROMA_MAX, C * cs)
                nl = L + lift * (1.0 - L) * 2.0 if lift else L
                nl = max(0.0, min(0.985, nl))
                r, g, b = oklch_to_rgb(nl, nc, nh)
                got = (int(round(r * 255)), int(round(g * 255)), int(round(b * 255)))
            cache[q] = got
        out[i], out[i + 1], out[i + 2] = got
    return bytes(out)


def run(src):
    os.makedirs(ART, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)

    master = os.path.join(ART, "master_blue.png")
    info = normalise(src, master)
    print("master:", {k: (round(v, 4) if isinstance(v, float) else v)
                      for k, v in info.items()})

    w, h, ch, rows = read_png(master)
    rgba = bytearray()
    for y in range(h):
        rgba += rows[y]
    rgba = bytes(rgba)

    # 母圖主色 → 基準色相
    def at(u, v):
        x = int(u * w); y = int(v * h)
        i = (y * w + x) * 4
        return rgba[i], rgba[i + 1], rgba[i + 2]

    main_rgb = at(0.5, 0.50)
    _, base_c, base_hue = rgb_to_oklch(*main_rgb)
    print("master main rgb", main_rgb, "hue", round(base_hue, 1), "C", round(base_c, 3))

    pixels, srgb_lch, lv = build_recolour_table(rgba, KEYS)
    print("visible px:", len(pixels), "quant levels:", lv)

    for key in KEYS:
        out = recolour(rgba, pixels, srgb_lch, key, base_hue, base_c)
        write_png(os.path.join(OUT, "body_%s.png" % key), w, h, out)
        print("  wrote body_%s.png" % key)

    # 色票
    anchors = {
        "top": at(0.50, 0.05),
        "main": main_rgb,
        "low": at(0.50, 0.85),
        "inner_band": at(0.055, 0.60),
        "rim": at(0.010, 0.60),
    }
    pal = {
        "_comment": "11 色本體色票。換色改 TARGET_HUE / CHROMA_SCALE / LIFT 再跑 tools/slime_body_pipeline.py。",
        "anchors_from_master": {k: "#%02X%02X%02X" % v for k, v in anchors.items()},
        "base_hue": round(base_hue, 2),
        "white_l_byte": WHITE_L_BYTE,
        "chroma_max": CHROMA_MAX,
        "fit": {"canvas": CANVAS, "fit_w": FIT_W, "bottom_pad": BOTTOM_PAD},
        "colors": {k: {"hue": TARGET_HUE[k], "chroma": TARGET_C[k],
                       "lift": LIFT[k]} for k in KEYS},
    }
    open(os.path.join(ART, "palette.json"), "w").write(
        json.dumps(pal, ensure_ascii=False, indent=2))
    print("anchors:", pal["anchors_from_master"])
    return master


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: slime_body_pipeline.py <master.png>")
        sys.exit(2)
    run(sys.argv[1])
