# 母圖生成 Prompt（給 Gemini / 影像模型）v1

用途：產出 **唯一一張藍色母圖**，之後 10 色由 `png-recolour-variants` 換色，不重新生成。
交付格式：PNG、512×512、RGBA、透明背景、無臉、無陰影、無場景。

---

## 貼給 Gemini 的完整內容（英文，直接複製）

```text
TASK
Create ONE game asset: a 2.5D isometric-ish slime body base plate, viewed from
a slightly high front angle, centered, on a fully transparent background.
This is a texture, not an illustration. No scene, no ground plane, no shadow beneath,
no face, no eyes, no mouth, no blush, no text, no watermark, no border frame.

CANVAS
512 x 512 px, RGBA, transparent outside the silhouette.
The silhouette must occupy roughly 74% of canvas width and 78% of canvas height,
centered horizontally, sitting near the bottom edge (small transparent margin ~2%).

SILHOUETTE (this is the hard constraint - match these row widths in % of max width)
y=0.00 : 5%      (rounded dome top, single point, NOT flat)
y=0.10 : 54%
y=0.20 : 73%
y=0.30 : 85%
y=0.40 : 93%
y=0.50 : 98%
y=0.60 : 100%    (widest point)
y=0.70 : 99%
y=0.80 : 93%
y=0.90 : 76%
y=0.95 : 63%
y=0.99 : 37%     (BROAD ROUND BASE - see below)
Overall height / width ratio = 0.80

THE BASE IS THE MOST IMPORTANT PART:
The bottom is a broad, rounded, weight-bearing base where the body flattens onto
the ground - the contact line is a wide arc about 37% of the body width, softly
squashed, like a gel blob pressing down. It must NOT taper to a point, NOT end in a
hard horizontal line, and NOT float or cut off abruptly. There should be a very
subtle squeeze bulge just above the contact line (around y=0.90-0.95) reading as
soft pressure, then a smooth arc into the base. No corner, no crease.

MATERIAL
Soft, glossy, translucent hydrogel / jelly. Rounded, plump, edible-looking.
Not glass, not plastic, not metal, not rubber ball, not matte clay.
Reads as a semi-transparent gummy with light passing through it.

COLOR
Base hue: clear sky blue, main body around #4EC3F0 to #63C8F2 (OKLCH hue ~232,
chroma ~0.145). Keep saturation moderate - no neon, no pastel washout.

LIGHTING SKELETON (vertical luminance gradient, must be smooth, no banding)
y=0.00 -> L 0.90 (lit top)
y=0.42 -> L 0.76 (body mid tone)
y=0.86 -> L 0.64 (lower body)
y=1.00 -> L 0.52 (inner base, deepest)
Also add a gentle center-to-edge falloff: the vertical center of the body about
4-5% brighter than left and right edges, so it reads as a sphere, not a flat shape.
Blend with smooth continuous curves. Avoid any visible horizontal seam or stripe.

OUTER RIM / STROKE
A soft dark outline hugging the silhouette, about 3 px thick at 512 canvas,
same hue family as the body but darker (luminance ~0.34), slightly less saturated.
It should look like thicker jelly at the edge refracting darker, not a drawn
comic outline, not black. Feather it slightly inward. It must follow the whole
silhouette including the base.

KEY HIGHLIGHT (one only)
A single soft-edged elongated ellipse of near-white light in the UPPER LEFT
quadrant. Center at (0.335 W, 0.245 H) measured from the silhouette's bounding box.
Half width 13% of body width, half height 8% of body width, rotated about -24 degrees.
Soft feathered edge (no hard sticker edge), peak brightness near white.
It should occupy no more than ~1.5-2% of the silhouette area.
DO NOT make it large. DO NOT add a second highlight. DO NOT make it a hard circle.

INTERNAL BUBBLES (exactly 6, small, sparse)
Six tiny air bubbles suspended inside, all in the RIGHT half and LOWER area
(keep clear of the key highlight). Positions as fraction of body width/height,
radius as fraction of body width:
  (0.64, 0.335, 0.026)
  (0.70, 0.415, 0.017)
  (0.585, 0.545, 0.013)
  (0.30, 0.640, 0.011)
  (0.76, 0.590, 0.009)
  (0.395, 0.470, 0.008)
Each bubble = a small bright core with a thin brighter refracting ring around it.
Smallest bubble is 4 px radius at 512. Nothing smaller - it would vanish when scaled.
Do NOT fill the body with bubbles. Sparse and quiet.

BOTTOM CAUSTIC LIGHT
A soft horizontal band of light near the base, centered at about y=0.90, spanning
the middle ~85% of the width, fading toward both sides and fading out before the
very bottom edge. It reads as light refracted through the gel and pooling on the
surface it rests on. Bright, not white-hot, not a hard stripe.

FORBIDDEN
- No face, eyes, mouth, blush, cheeks, expression of any kind
- No background, no ground, no floor shadow, no drop shadow, no vignette
- No outline frame around the canvas, no border
- No dense bubble clusters, no speckles, no noise texture
- No flat bottom, no pointed/tapered bottom, no floating gap at the base
- No oversized or blown-out highlight
- No text, no icons, no UI, no hands

STYLE
Clean mobile game asset, smooth gradients, painterly but restrained, no visible
brush strokes, no texture noise, no dithering. Must survive being downscaled to
302 px wide and still read as a plump gel blob with a clear highlight, a broad base,
and a visible rim.
```

---

## 回傳時必須附帶的數字（否則我無法接線）

生成後請用任一看圖工具量這三個值，貼在回覆裡：

| 要量 | 怎麼量 | 目前值 |
|---|---|---|
| 可見輪廓 bbox | 非透明像素的 x0,y0,x1,y1 | 67,130 → 445,424 |
| bbox 寬 ÷ 512 | | 0.739 |
| bbox 高 ÷ 512 | | 0.574 |
| 底緣 y=0.99 列寬 ÷ bbox 寬 | | 0.093（目標 0.37）|

---

## 拿到母圖後我做的事（不用你動手）

1. 量列寬剖面 → 比對 §2 驗收表，不合格直接退回（附剖面圖）。
2. 合格 → `png-recolour-variants` 產 10 色，**不動形狀**。
3. 11 色遮罩比對（`maskdiff` 必須 = 0）。
4. 重算 `SlimeView._draw_composite` 三個 bbox 常數。
5. 出對照表 `art/slime_body/contact_sheet.png` 給你看。

---

## 已知：現有 11 色形狀是一致的

剛驗過，11 張 `body_*.png` 遮罩完全相同（`maskdiff = 0`，面積皆 90344 px）。
所以「單一模板 + 色票」這條路可行性沒問題，唯一要換的是**母圖本身**：
底緣從 9.3% 加寬到 37%、高寬比 0.778 → 0.80、高光縮小 2 倍。
