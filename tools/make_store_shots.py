#!/usr/bin/env python3
"""把真實遊戲截圖組成 Google Play 商店用圖（1080x1920，含標題帶）。"""
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = "/home/node/.openclaw/workspace/projects/slime_idle"
OUT = os.path.join(ROOT, "store")
FONT_PATH = os.path.join(ROOT, "assets/fonts/ui_font.ttf")

W, H = 1080, 1920
BAND = 300           # 標題帶高度
BG_TOP = (16, 24, 33)
TEAL = (94, 234, 178)
WHITE = (244, 250, 252)
MUTED = (154, 174, 190)

SHOTS = [
    ("a54c3c27-f889-4dba-9f57.png", None),
]


def font(size, weight=400):
    f = ImageFont.truetype(FONT_PATH, size)
    try:
        f.set_variation_by_axes([weight])
    except Exception:
        pass
    return f


def compose(src, title, sub, out_name):
    shot = Image.open(src).convert("RGB")
    # 目標：下方 1080x1620 放遊戲畫面，等比填滿
    area_h = H - BAND
    ratio = max(W / shot.width, area_h / shot.height)
    new = (int(shot.width * ratio + 0.5), int(shot.height * ratio + 0.5))
    shot = shot.resize(new, Image.LANCZOS)
    left = (new[0] - W) // 2
    top = max(0, (new[1] - area_h) // 2)
    shot = shot.crop((left, top, left + W, top + area_h))

    img = Image.new("RGB", (W, H), BG_TOP)
    img.paste(shot, (0, BAND))
    d = ImageDraw.Draw(img)

    d.text((64, 72), title, font=font(88, 700), fill=WHITE)
    d.text((68, 190), sub, font=font(42, 400), fill=TEAL)
    # 分隔細線
    d.line([(64, BAND - 34), (W - 64, BAND - 34)], fill=(44, 62, 78), width=3)

    img.save(os.path.join(OUT, out_name))
    print(out_name, img.size)


def main():
    os.makedirs(OUT, exist_ok=True)
    media = "/home/node/.openclaw/media/outbound"
    picks = [
        # 最新一輪（v=shots3，1080x1920 原生）
        ("7a8e4436-9339-4fd7-a7fd-e1ba803efdaa---5bf522bf-d466-4bcc-af99-a846bb5cc483.png",
         "掛機也在長大", "離線照樣生產，回來一次收", "phone-01-home.png"),
        ("3b533ed4-351f-4d51-84ff-5a7b0ae33de3---9cfe9f6f-c626-43cc-84a3-ab34e9fabcca.png",
         "領地爭奪", "每天兩個活動，不必天天打架", "phone-02-territory.png"),
        ("96f3e79f-e96a-43a4-82c1-36bba276986a---c94aeb5d-d732-4033-bf66-cb3921ef9049.png",
         "釣魚", "魚叉．撒網．無限池塘", "phone-03-fishing.png"),
        ("7d434331-ce2e-421a-b8b2-299edf71da5d---05a3189b-e271-4683-9e07-cc7b3ab86905.png",
         "挖礦", "7×8 視窗自由探索", "phone-04-mining.png"),
        ("eac90db2-fc2b-4db9-ac0e-66a4c8038a5f---b4e2f135-a6df-41d1-bcbb-4d239074b6d5.png",
         "烹飪", "九格廚房，離線繼續出菜", "phone-05-cooking.png"),
        ("a103f0a8-bc82-4136-b720-4fb186dea6e5---f7e10faa-54a4-4b58-aa99-01ed36a0e4c0.png",
         "市集", "所有產物換金幣", "phone-06-market.png"),
    ]
    for fn, title, sub, out in picks:
        p2 = os.path.join(media, fn)
        if not os.path.exists(p2):
            print("skip missing", fn)
            continue
        compose(p2, title, sub, out)


if __name__ == "__main__":
    main()
