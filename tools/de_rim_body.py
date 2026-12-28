#!/usr/bin/env python3
"""去除 body_<key>.png 烤死的深藍硬描邊，改成「柔和內縮暗邊」。

問題（實測 512 畫布 body_blue.png 邊緣剖面，橫切 y=281）：
  x=441..437  深藍描邊 #0161BE→#0A6DC7（3-5px，等寬、飽和）
  x=436..  立即轉亮白藍玻璃反光 #A0EEFD
  → 這條等寬深藍就是玩家看到的「一條線」，也是觸手聯集時的色差來源。

做法（無 PIL，純 RGBA，且**不做全域重繪**，避免破壞原本的高光）：
  1. alpha>128 為實心，BFS 求到邊緣深度 depth。
  2. 只處理「深藍描邊候選」像素：depth <= RIM_D 且 b-r > 45 且亮度 < 150。
     也就是只抹掉那條線，不動身體內部與白色高光。
  3. 這些像素往內（朝形心）取 REF_D 處的身體色，再乘連續暗階，
     由外向內 RIM_DARK → 1.0 平滑回升，並保留原本 alpha。
  4. 最外圈近黑 AA 雜點（亮度 < 110 且 alpha < 70）直接清成透明，
     那圈黑點是「硬邊」的另一半來源。
  5. 原檔備份到 assets/body/backup_rim/。

用法： python3 tools/de_rim_body.py blue [cyan ...]
"""
import sys, os, shutil, subprocess
from collections import deque

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BODY = os.path.join(ROOT, "assets", "body")
BACKUP = "/tmp/slime_body_backup"

W = H = 512
RIM_D = 7         # 描邊厚度（px，實測 3-6）
REF_D = 34        # 往內取身體色的深度（跳過白色玻璃反光）
RIM_DARK = 0.86   # 最外緣亮度倍率
BLUE_BIAS = 45    # b-r 大於此值才算「深藍描邊」
MAX_LUMA = 155    # 亮度上限，避免影響亮面


def distance_depth(alpha, solid=128):
    depth = [999] * (W * H)
    q = deque()
    for y in range(H):
        for x in range(W):
            i = y * W + x
            if alpha[i] <= solid:
                depth[i] = 0
                q.append(i)
    while q:
        i = q.popleft()
        d = depth[i] + 1
        if d > REF_D + 4:
            continue
        y, x = divmod(i, W)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < H and 0 <= nx < W:
                j = ny * W + nx
                if depth[j] > d:
                    depth[j] = d
                    q.append(j)
    return depth


def process(key):
    src = os.path.join(BODY, "body_%s.png" % key)
    if not os.path.exists(src):
        print("skip (no file):", key)
        return False
    os.makedirs(BACKUP, exist_ok=True)
    bak = os.path.join(BACKUP, "body_%s.png" % key)
    if not os.path.exists(bak):
        shutil.copy2(src, bak)

    r = subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-i', src,
                        '-vf', 'format=rgba', '-f', 'rawvideo', '-'],
                       capture_output=True)
    px = bytearray(r.stdout)
    if len(px) != W * H * 4:
        print("bad decode", key, len(px))
        return False

    alpha = [px[i * 4 + 3] for i in range(W * H)]
    depth = distance_depth(alpha)

    # 1) 清掉最外圈近黑 AA 雜點
    for y in range(H):
        for x in range(W):
            i = y * W + x
            j = i * 4
            a = alpha[i]
            if 0 < a < 70 and depth[i] <= 3 and px[j] + px[j + 1] + px[j + 2] < 110:
                px[j:j + 4] = b"\x00\x00\x00\x00"
                alpha[i] = 0
    depth = distance_depth(alpha)

    # 形心 → 往內方向
    sx = sy = n = 0
    for i in range(W * H):
        if alpha[i] > 128:
            y, x = divmod(i, W)
            sx += x
            sy += y
            n += 1
    cx, cy = sx / n, sy / n

    hits = 0
    for y in range(H):
        for x in range(W):
            i = y * W + x
            d = depth[i]
            j = i * 4
            if d == 0 or d > RIM_D or alpha[i] == 0:
                continue
            rr, gg, bb = px[j], px[j + 1], px[j + 2]
            luma = 0.299 * rr + 0.587 * gg + 0.114 * bb
            if bb - rr <= BLUE_BIAS or luma >= MAX_LUMA:
                continue                      # 不是深藍描邊（例如白色高光）→ 不動
            # 往內取身體色
            vx, vy = cx - x, cy - y
            vl = (vx * vx + vy * vy) ** 0.5 or 1.0
            ex = min(W - 1, max(0, int(round(x + vx / vl * REF_D))))
            ey = min(H - 1, max(0, int(round(y + vy / vl * REF_D))))
            nj = ey * W + ex
            if alpha[nj] <= 128:
                continue
            k = nj * 4
            # 連續暗階：外緣 0.86 → 內側 1.0
            t = d / float(RIM_D)
            f = RIM_DARK + (1.0 - RIM_DARK) * (t ** 0.8)
            for c in range(3):
                px[j + c] = max(0, min(255, int(px[k + c] * f)))
            hits += 1

    raw = os.path.join(BODY, "_tmp_%s.raw" % key)
    open(raw, "wb").write(bytes(px))
    tmp_png = src + ".tmp.png"
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y',
                    '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '%dx%d' % (W, H),
                    '-i', raw, '-frames:v', '1', tmp_png], check=True)
    os.replace(tmp_png, src)
    os.remove(raw)
    print("de-rimmed:", key, "px:", hits)
    return True


if __name__ == "__main__":
    keys = sys.argv[1:] or ["blue"]
    ok = [k for k in keys if process(k)]
    print("done:", ", ".join(ok) if ok else "none")
