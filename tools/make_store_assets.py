#!/usr/bin/env python3
"""產生 Google Play 上架需要的圖像素材。

輸出一律放在 store/ 目錄：
  icon-512.png            512x512  應用程式圖示（必填）
  feature-graphic-1024x500.png      主題圖片（必填）
  phone-01..08.png        1080x1920 手機螢幕擷取畫面（至少 2 張）
  tv-banner-1280x720.png  選用
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

ROOT = "/home/node/.openclaw/workspace/projects/slime_idle"
OUT = os.path.join(ROOT, "store")
BG = (18, 26, 35)
TEAL = (94, 234, 178)
TEAL_DARK = (32, 158, 122)
WHITE = (240, 248, 250)
MUTED = (150, 170, 185)
GOLD = (255, 205, 92)
PINK = (255, 138, 160)

FONT_CANDIDATES = [
    os.path.join(ROOT, "assets/fonts/ui_font.ttf"),
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
]


def font(size, bold=False):
    """可變字型用 set_variation_by_axes 控制字重（wght）。"""
    for p in FONT_CANDIDATES:
        if os.path.exists(p):
            try:
                f = ImageFont.truetype(p, size)
                try:
                    f.set_variation_by_axes([700 if bold else 400])
                except Exception:
                    pass
                return f
            except Exception:
                continue
    return ImageFont.load_default()


def rounded(draw, box, radius, fill):
    draw.rounded_rectangle(box, radius=radius, fill=fill)


def make_icon():
    """512x512 應用程式圖示，沿用遊戲內的史萊姆造型。"""
    size = 512
    img = Image.new("RGB", (size, size), BG)
    d = ImageDraw.Draw(img)
    # 背景圓角方
    rounded(d, (0, 0, size, size), 96, (24, 36, 48))
    # 史萊姆身體
    cx, base_y = size // 2, 380
    d.ellipse((96, 250, 416, 470), fill=TEAL)
    d.ellipse((168, 130, 344, 330), fill=TEAL)
    # 高光
    d.ellipse((178, 165, 236, 235), fill=(190, 255, 232))
    # 眼睛
    d.ellipse((196, 318, 232, 356), fill=BG)
    d.ellipse((280, 318, 316, 356), fill=BG)
    # 微笑
    d.arc((214, 340, 298, 402), start=20, end=160, fill=BG, width=10)
    img.save(os.path.join(OUT, "icon-512.png"))
    print("icon-512.png")


def make_feature():
    """1024x500 主題圖片。"""
    W, H = 1024, 500
    img = Image.new("RGB", (W, H), (20, 30, 42))
    d = ImageDraw.Draw(img)
    # 漸層底色
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=(int(20 + 14 * t), int(30 + 26 * t), int(42 + 30 * t)))
    # 裝飾圓
    d.ellipse((-120, 260, 300, 680), fill=(26, 46, 60))
    d.ellipse((760, -160, 1180, 260), fill=(26, 46, 60))
    # 史萊姆
    d.ellipse((712, 216, 944, 452), fill=TEAL)
    d.ellipse((758, 128, 898, 300), fill=TEAL)
    d.ellipse((766, 152, 812, 212), fill=(190, 255, 232))
    d.ellipse((788, 272, 818, 304), fill=(20, 30, 42))
    d.ellipse((852, 272, 882, 304), fill=(20, 30, 42))
    d.arc((806, 292, 872, 340), start=20, end=160, fill=(20, 30, 42), width=8)
    # 文字
    d.text((64, 150), "史萊姆放置", font=font(78), fill=WHITE)
    d.text((64, 248), "掛機養成 · 領地爭奪 · 釣魚挖礦", font=font(34), fill=TEAL)
    d.text((64, 320), "離線也在長大", font=font(28), fill=MUTED)
    img.save(os.path.join(OUT, "feature-graphic-1024x500.png"))
    print("feature-graphic-1024x500.png")


def card(d, box, fill=(30, 44, 58), radius=24):
    rounded(d, box, radius, fill)


def make_shot(path, title, subtitle, rows, accent=TEAL):
    """把既有截圖加上商店用的標題帶（僅在沒有真實截圖時使用）。"""
    shot = Image.open(path).convert("RGB")
    shot = shot.resize((1080, 1920), Image.LANCZOS)
    W, H = shot.size
    img = Image.new("RGB", (W, H), BG)
    img.paste(shot, (0, 0))
    d = ImageDraw.Draw(img)
    # 頂部漸層讓標題好讀
    for y in range(0, 360):
        a = int(200 * (1 - y / 360))
        d.line([(0, y), (W, y)], fill=(14, 20, 28))
    overlay = Image.new("RGBA", (W, 360), (14, 20, 28, 210))
    img.paste(overlay, (0, 0), overlay)
    d.text((56, 60), title, font=font(64, True), fill=WHITE)
    d.text((56, 150), subtitle, font=font(36), fill=accent)
    y = 250
    for r in rows:
        d.text((56, y), "· " + r, font=font(30), fill=MUTED)
        y += 46
    img.save(os.path.join(OUT, f"phone-{os.path.basename(path)}"))
    print(f"phone-{os.path.basename(path)}")


def main():
    os.makedirs(OUT, exist_ok=True)
    make_icon()
    make_feature()
    print("done")


if __name__ == "__main__":
    main()
