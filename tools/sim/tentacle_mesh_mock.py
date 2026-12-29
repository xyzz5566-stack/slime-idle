#!/usr/bin/env python3
"""觸手固定拓撲網格的離線驗算（第二階段）。

不執行 Godot：把 SlimeView.gd 的 _tent_geom / _tent_mesh_index 幾何
原樣重寫一份，逐幀取樣後檢查「不變量」，並用測試材質烤一張 PNG。

檢查項目（對應規格 §05 / §11）：
  1. 全部頂點 finite（無 NaN / INF）。
  2. 相鄰頂點不重合（無重複頂點）。
  3. 每個三角形面積 > 0（無零面積、無退化）。
  4. 索引繞序一致（無網格翻轉）——用有號面積正負判斷。
  5. UV.x ∈ [0,1] 單調遞增、UV.y ∈ {0,1}。
  6. 完全收回（k = 0）時不產生任何幾何。

用法：python3 tools/sim/tentacle_mesh_mock.py [out.png]
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from slime_body_pipeline import write_png  # noqa: E402

SEGS = 24
CAP_U = 0.12
TIP_MIN_HW = 0.45
CAP_SEGS = 6
ARM_REACH = 2.0
ROOT_K = 0.9
ROOT_REF_R = 96.0
ROOT_MIN_RATIO = 0.26
ROOT_MAX_RATIO = 0.58


def quad(a, b, c, t):
    u = 1.0 - t
    return (a[0] * u * u + b[0] * 2 * u * t + c[0] * t * t,
            a[1] * u * u + b[1] * 2 * u * t + c[1] * t * t)


def geom(origin, radius, k, aim, side):
    if k <= 0.06 or radius <= 1.0:
        return None
    w = radius * 2.0
    dx, dy = aim[0] - origin[0], aim[1] - origin[1]
    if math.hypot(dx, dy) < 1.0:
        s = 1.0 if side >= 0 else -1.0
        dx, dy = s * w, 0.0
    ln = math.hypot(dx, dy)
    dirx, diry = dx / ln, dy / ln
    reach = min(ln, w * ARM_REACH) * k
    if reach < 2.0:
        return None
    size_k = max(0.0, min(1.0, radius / ROOT_REF_R))
    safe_k = ROOT_MIN_RATIO + (ROOT_MAX_RATIO - ROOT_MIN_RATIO) * size_k
    root_k = min(safe_k, ROOT_K, ROOT_MAX_RATIO)
    root = (origin[0] + dirx * radius * root_k, origin[1] + diry * radius * root_k * 0.72)
    tip = (root[0] + dirx * reach, root[1] + diry * reach)
    mid = (root[0] + (tip[0] - root[0]) * 0.5 - diry * radius * 0.16 * k,
           root[1] + (tip[1] - root[1]) * 0.5 + dirx * radius * 0.16 * k)
    thick = radius * 0.115
    probe = 128
    acc = [0.0]
    for i in range(1, probe + 1):
        acc.append(acc[i - 1] + math.dist(quad(root, mid, tip, i / probe),
                                          quad(root, mid, tip, (i - 1) / probe)))
    arc_total = acc[probe]
    if arc_total < 0.5:
        return None
    cap_r = min(thick, arc_total * 0.45)
    body_len = max(arc_total - cap_r, arc_total * 0.35)
    body_segs = SEGS - CAP_SEGS
    body_end_u = 1.0
    for i in range(probe + 1):
        if acc[i] >= body_len:
            a0 = acc[max(0, i - 1)]
            seg = max(0.0001, acc[i] - a0)
            body_end_u = min(1.0, max(0.0, (i - 1 + (body_len - a0) / seg) / probe))
            break
    body_end = quad(root, mid, tip, body_end_u)
    btx = (mid[0] - root[0]) * 2 * (1 - body_end_u) + (tip[0] - mid[0]) * 2 * body_end_u
    bty = (mid[1] - root[1]) * 2 * (1 - body_end_u) + (tip[1] - mid[1]) * 2 * body_end_u
    bl = math.hypot(btx, bty)
    body_tan = (btx / bl, bty / bl) if bl > 1e-4 else (dirx, diry)
    center, tan, hw = [], [], []
    for i in range(body_segs + 1):
        t = i / body_segs
        u = body_end_u * t
        p = quad(root, mid, tip, u)
        ddx = (mid[0] - root[0]) * 2 * (1 - u) + (tip[0] - mid[0]) * 2 * u
        ddy = (mid[1] - root[1]) * 2 * (1 - u) + (tip[1] - mid[1]) * 2 * u
        dl = math.hypot(ddx, ddy)
        if dl < 1e-4:
            ddx, ddy, dl = dirx, diry, 1.0
        base = 1.95 + (1.0 - 1.95) * min(1.0, max(0.0, u / 0.42))
        center.append(p)
        tan.append((ddx / dl, ddy / dl))
        hw.append(thick * base)
    for i in range(1, CAP_SEGS + 1):
        th = (math.pi * 0.5 * 0.94) * (i / CAP_SEGS)
        center.append((body_end[0] + body_tan[0] * cap_r * math.sin(th),
                       body_end[1] + body_tan[1] * cap_r * math.sin(th)))
        tan.append(body_tan)
        hw.append(max(TIP_MIN_HW, cap_r * math.cos(th)))
    total = 0.0
    dist = [0.0]
    for i in range(1, len(center)):
        total += math.dist(center[i], center[i - 1])
        dist.append(total)
    if total < 0.5:
        return None
    arc = [d / total for d in dist]
    return {"center": center, "tan": tan, "hw": hw, "arc": [d / total for d in dist],
            "root": root, "tip": tip}


def build(origin, radius, k, aim, side=1.0):
    g = geom(origin, radius, k, aim, side)
    if g is None:
        return None
    verts, uvs, idx = [], [], []
    n = len(g["center"])
    for i in range(n):
        p, d, h = g["center"][i], g["tan"][i], g["hw"][i]
        nx, ny = -d[1], d[0]
        u = g["arc"][i]
        verts.append((p[0] + nx * h, p[1] + ny * h))
        verts.append((p[0] - nx * h, p[1] - ny * h))
        uvs.append((u, 0.0))
        uvs.append((u, 1.0))
    for i in range(SEGS):
        a = i * 2
        idx += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
    return {"verts": verts, "uvs": uvs, "idx": idx}


def area2(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def check(name, mesh, expect_ok=True):
    if mesh is None:
        ok = not expect_ok
        print(f"{'PASS' if ok else 'FAIL'}  {name}: 無幾何（預期={'收回' if not expect_ok else '有觸手'}）")
        return ok
    verts, uvs, idx = mesh["verts"], mesh["uvs"], mesh["idx"]
    bad = []
    for v in verts:
        if not (math.isfinite(v[0]) and math.isfinite(v[1])):
            bad.append("non-finite")
    for i in range(1, len(verts)):
        if math.dist(verts[i], verts[i - 1]) < 1e-6:
            bad.append(f"duplicate-vertex@{i}")
    signs = set()
    zero = 0
    for t in range(0, len(idx) - 2, 3):
        a, b, c = verts[idx[t]], verts[idx[t + 1]], verts[idx[t + 2]]
        s = area2(a, b, c)
        if abs(s) < 0.01:
            zero += 1
        else:
            signs.add(1 if s > 0 else -1)
    if zero:
        bad.append(f"zero-area-triangles={zero}")
    if len(signs) > 1:
        bad.append(f"flipped-winding={sorted(signs)}")
    # 每個取樣點有左右兩個頂點，兩者 U 相同；比較相鄰「取樣點」才對。
    us = [uv[0] for uv in uvs][0::2]
    if any(b <= a for a, b in zip(us, us[1:])):
        bad.append("uv.x-not-monotonic")
    if any(u < 0.0 for u in us):
        bad.append("uv.x-negative")
    if any(uv[1] not in (0.0, 1.0) for uv in uvs):
        bad.append("uv.y-out-of-range")
    print(f"{'PASS' if not bad else 'FAIL'}  {name}: verts={len(verts)} tris={len(idx)//3}"
          + ("" if not bad else "  -> " + ", ".join(bad)))
    return not bad


def strip_texture(w=64, h=48):
    """同一份程序化佔位條帶（深框 → 亮帶 → 主色 → 深芯 → 對稱）。"""
    rows = []
    for y in range(h):
        v = y / (h - 1)
        e = abs(v - 0.5) * 2.0
        if e > 0.94:
            col = (0.00, 0.39, 0.61)
        elif e > 0.78:
            t = min(1.0, (e - 0.78) / 0.16) * 0.55
            col = mix((0.79, 0.97, 1.00), (0.00, 0.39, 0.61), t)
        elif e > 0.44:
            t = min(1.0, (0.78 - e) / 0.34) * 0.55
            col = mix((0.47, 0.87, 1.00), (0.79, 0.97, 1.00), t)
        else:
            col = mix((0.00, 0.67, 0.85), (0.47, 0.87, 1.00), min(1.0, e / 0.44))
        rows.append(col)
    return rows


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def render(meshes, w, h, path):
    px = [[(0.10, 0.13, 0.18) for _ in range(w)] for _ in range(h)]
    tex = strip_texture()
    for m in meshes:
        if m is None:
            continue
        verts, uvs, idx = m["verts"], m["uvs"], m["idx"]
        for t in range(0, len(idx) - 2, 3):
            tri = [idx[t], idx[t + 1], idx[t + 2]]
            xs = [verts[i][0] for i in tri]
            ys = [verts[i][1] for i in tri]
            x0, x1 = max(0, int(min(xs))), min(w - 1, int(max(xs)) + 1)
            y0, y1 = max(0, int(min(ys))), min(h - 1, int(max(ys)) + 1)
            a, b, c = [verts[i] for i in tri]
            den = area2(a, b, c)
            if abs(den) < 1e-9:
                continue
            for y in range(y0, y1 + 1):
                for x in range(x0, x1 + 1):
                    p = (x + 0.5, y + 0.5)
                    w0 = area2(b, c, p) / den
                    w1 = area2(c, a, p) / den
                    w2 = 1.0 - w0 - w1
                    if w0 < -0.002 or w1 < -0.002 or w2 < -0.002:
                        continue
                    u = sum(v * uvs[i][0] for v, i in zip((w0, w1, w2), tri))
                    v = sum(v * uvs[i][1] for v, i in zip((w0, w1, w2), tri))
                    col = tex[max(0, min(len(tex) - 1, int(v * (len(tex) - 1))))]
                    px[y][x] = col
    flat = bytearray()
    for y in range(h):
        for x in range(w):
            r, g, b = px[y][x]
            flat += bytes((int(r * 255), int(g * 255), int(b * 255), 255))
    write_png(path, w, h, flat)


def draw_tri(px, w, h, verts, idx, uvs, tex, tint=(1, 1, 1)):
    for t in range(0, len(idx) - 2, 3):
        tri = [idx[t], idx[t + 1], idx[t + 2]]
        xs = [verts[i][0] for i in tri]
        ys = [verts[i][1] for i in tri]
        x0, x1 = max(0, int(min(xs))), min(w - 1, int(max(xs)) + 1)
        y0, y1 = max(0, int(min(ys))), min(h - 1, int(max(ys)) + 1)
        a, b, c = [verts[i] for i in tri]
        den = area2(a, b, c)
        if abs(den) < 1e-9:
            continue
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                q = (x + 0.5, y + 0.5)
                w0 = area2(b, c, q) / den
                w1 = area2(c, a, q) / den
                w2 = 1.0 - w0 - w1
                if w0 < -0.002 or w1 < -0.002 or w2 < -0.002:
                    continue
                u = sum(v * uvs[i][0] for v, i in zip((w0, w1, w2), tri))
                v = sum(v * uvs[i][1] for v, i in zip((w0, w1, w2), tri))
                col = tex[max(0, min(len(tex) - 1, int(v * (len(tex) - 1))))]
                px[y][x] = tuple(col[i] * tint[i] for i in range(3))


def seam_mock(out):
    """合成驗證：觸手 → 本體（含深色描邊）→ 接合橋接段重畫。"""
    w, h = 820, 700
    ox, oy, R = 410.0, 470.0, 120.0
    px = [[(0.11, 0.14, 0.19)] * w for _ in range(h)]
    tex = strip_texture()
    meshes = [build((ox, oy), R, 1.0, (ox + 420, oy - 210), 1.0),
              build((ox, oy), R, 1.0, (ox + 330, oy + 300), 1.0)]
    for m in meshes:
        draw_tri(px, w, h, m["verts"], m["idx"], m["uvs"], tex)
    # 本體：主色橢圓 + 3px 深框（模擬 body_blue.png 的描邊）
    body_main = (0.47, 0.87, 1.00)
    body_band = (0.79, 0.97, 1.00)
    rim = (0.00, 0.39, 0.61)
    rx, ry = R, R * 0.76
    for y in range(int(oy - ry - 3), int(oy + ry + 4)):
        for x in range(int(ox - rx - 3), int(ox + rx + 4)):
            dx = (x + 0.5 - ox) / rx
            dy = (y + 0.5 - oy) / ry
            d = (dx * dx + dy * dy) ** 0.5
            if d > 1.0:
                continue
            band_k = max(0.0, 1.0 - d / 0.72)
            col = tuple(body_main[i] + (body_band[i] - body_main[i]) * band_k * 0.55
                        for i in range(3))
            if d > 0.975:
                col = rim
            px[y][x] = col
    # 接合橋接：與 GDScript 相同規則（中線離開 0.985R 之後前後幾段重畫）
    for m in meshes:
        n = len(m["verts"]) // 2
        cross = -1
        for i in range(n):
            mid = ((m["verts"][i * 2][0] + m["verts"][i * 2 + 1][0]) * 0.5,
                   (m["verts"][i * 2][1] + m["verts"][i * 2 + 1][1]) * 0.5)
            if math.dist(mid, (ox, oy)) > R * 0.985:
                cross = i
                break
        if cross < 1:
            continue
        f, t2 = max(0, cross - 1), min(n - 1, cross + 3)
        if t2 - f < 2:
            continue
        vs, us, idx = [], [], []
        for i in range(f, t2 + 1):
            vs.append(m["verts"][i * 2])
            vs.append(m["verts"][i * 2 + 1])
            us.append(m["uvs"][i * 2])
            us.append(m["uvs"][i * 2 + 1])
        for i in range(t2 - f):
            a = i * 2
            idx += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
        draw_tri(px, w, h, vs, idx, us, tex)
    flat = bytearray()
    for y in range(h):
        for x in range(w):
            r, g, b = px[y][x]
            flat += bytes((int(r * 255), int(g * 255), int(b * 255), 255))
    write_png(out, w, h, flat)
    print("PNG:", out)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(__file__), "out", "tentacle_mesh_mock.png")
    radius = 151.0
    origin = (300.0, 380.0)
    cases = [
        ("收回 k=0", 0.0, (300 + 900, 380), 1.0, False),
        ("半伸 k=0.5", 0.5, (300 + 900, 330), 1.0, True),
        ("全伸 k=1 直向", 1.0, (300 + 900, 380), 1.0, True),
        ("全伸 k=1 斜下", 1.0, (300 + 700, 700), 1.0, True),
        ("全伸 k=1 偏上", 1.0, (300 + 400, 40), -1.0, True),
        ("全伸 k=1 反側", 1.0, (300 - 600, 200), -1.0, True),
    ]
    allok = True
    for name, k, aim, side, expect in cases:
        allok &= check(name, build(origin, radius, k, aim, side), expect)
    # 驗證用圖：兩條完整可見（含末端封口），刻意縮短到 canvas 內。
    r2 = 120.0
    shot = [build(origin, r2, 1.0, (300 + 470, 150), 1.0),
            build(origin, r2, 1.0, (300 + 450, 620), 1.0)]
    os.makedirs(os.path.dirname(out), exist_ok=True)
    render(shot, 900, 760, out)
    print("PNG:", out)
    seam_mock(os.path.join(os.path.dirname(out), "tentacle_seam_mock.png"))
    print("RESULT:", "PASS" if allok else "FAIL")
    return 0 if allok else 1


if __name__ == "__main__":
    sys.exit(main())
