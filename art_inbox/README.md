# SlimeIdle 美術素材規格與交付流程（Art Inbox）

> 這份是「美術交付前檢查」的存檔，不是施工文件。任何 engine 實作等 owner 說要施工再做。

## 1. 檔案放哪裡（三條路，任選）

### A. 直接丟進 fix 的 drop 資料夾（最推薦，改用 GitHub 網頁上傳即可）
開啟（按右上角 Code ▾ 旁邊的 branch 選單確認是 `main`）：
`art_inbox/incoming/drop/`
- GitHub 網頁 → Add file → **Upload files** → 把檔案拖進去 → Commit changes
- 或本機 `projects/slime_idle/art_inbox/incoming/drop/`
- PNG / ZIP / PSD / JSON 都可以，**原始檔名不要改**
- 檔名格式：`<部位>_<狀態>.png`，例：`mouth_normal.png`、`body_melt1.png`
- 我處理完會搬進 `art_inbox/incoming/drop/_processed/`，你只要往 drop 丟就好，不用自己開資料夾
- 我會先跑體檢（尺寸/alpha/bbox/錨點/透明度）再回報，**不會先動手改遊戲**
- 通過的我才會複製到 `art_inbox/approved/<部位>/`，那邊是之後施工的唯一來源

### B. 聊天室直接附檔案（跟你這次一樣）
- 圖片會落在 `~/.openclaw/workspace/media/inbound/openclaw-staged-*/input-*.png`
- 我會自己搬進 `art_inbox/incoming/<日期>_<主題>/`
- 影片會落在 `/home/node/.openclaw/media/inbound/`（不是 workspace），大型檔走這條

### C. 從 zip / 雲端連結
- 貼連結或放 zip 到 `art_inbox/incoming/<日期>_<主題>.zip`，我解開後一樣跑體檢

## 2. 交付時請一起給的明細（最少要有這 4 樣）

1. **這批有哪些檔案、對應遊戲裡哪個角色/零件**（例：mouth_* 接在 base 身體上）
2. **每張 body 的臉部中心點**（或「臉部中心 = body 高 30% 處」這種統一規則）
3. **哪些是成對、哪些是單邊要鏡射**（這次 eye_open 踩過雷）
4. **附帶的 alpha/色調規則**（哪層要乘透明度、哪層要調色）

最理想是附一份 `manifest.json`，欄位我已寫在下方 §5。

## 3. 本次已確認的規格（基準值，後續沿用）

- 畫布 1024×1024 RGBA、直式 alpha（非預乘）
- 地面錨點：**x=512, y=850**
- 三張 body 寬度都是 760，高度：ball 590（top 260）、base 408（top 442）、puddle 270（top 580）
- 眼睛垂直中心 440–442，水平成對中心 511–512
- 光線方向：左上（不要中途改光）

### 目前尚未修正的已知問題（等下一版素材解決）
| # | 問題 | 要求 |
|---|---|---|
| 1 | `eye_open` 單眼中心 401.5，鏡射後兩眼距 146px（其他 41–48px） | 補成對 eye_open，或單眼右移 37px |
| 2 | body 內部 alpha 253 而非 255 | 匯出時內部補滿 255 |
| 3 | 缺全部 mouth_* 與 blush.png | 補齊 6 張 |
| 4 | 未給臉部錨點 | 附 manifest 的 `face_center` |
| 5 | 三種 body 各自重畫高光/陰影 | 拆 highlight 層，或補 1–2 張中間變形幀 |
| 6 | 1024² 畫布包 250×100 的眼睛（97% 空白） | 臉部層改 256²/512² 或成一張 face atlas |
| 7 | 缺 eye_blink、shadow.png、PSD/色票 | 建議補，非阻擋 |

## 4. 我想要加入的素材類型（之後可全給）

- `body_*`：身體型態（含變形中間幀、受傷/瘀青版本）
- `eye_*`：open / joy / shock / dizzy / blink / sleepy / angry
- `mouth_*`：normal / open / drool / eat / disappointed / smile / chew
- `blush.png`（α 建議 0.45 起）
- `shadow.png`（柔邊地面陰影，或明確寫「由引擎畫橢圓」）
- 特效：史萊姆汁液噴濺、氣泡、升級光、tint 版本
- 附 PSD/AI 或至少色票與圖層命名規則

## 5. manifest.json 範本

```json
{
  "batch": "2026-12-25_slime_faces",
  "canvas": [1024, 1024],
  "ground_anchor": [512, 850],
  "bodies": {
    "body_base":   { "face_center": [512, 564] },
    "body_ball":   { "face_center": [512, 437] },
    "body_puddle": { "face_center": [512, 661] }
  },
  "face_layers": {
    "eye_joy":  { "mode": "pair",   "center": [512, 440] },
    "eye_open": { "mode": "single", "center": [438.5, 442] },
    "mouth_normal": { "center": [512, 560] },
    "blush": { "mode": "pair", "center": [512, 505], "alpha": 0.45 }
  }
}
```

機制：`face_center` 以 body 為基準，臉層 `center` 是臉層自身中心；引擎把「臉層中心」對到「body 的 face_center + 該層相對偏移」即可，不必每張身體重畫臉。

## 6. 體檢我會跑的項目（給你知道標準，不是要你手算）

尺寸/格式 → bbox 與錨點 → 內容 alpha 分佈 → 邊緣 halo/色溢 → 各表情層中心與成對間距一致性 → 合成到三張 body 的視覺檢查 → 最小顯示尺寸（120px 寬）可讀性 → 透明島殘留。

## 7. 存放慣例

```
art_inbox/
  incoming/drop/  ← 你上傳這裡，我不會直接拿去用（處理完搬 _processed/）
  approved/    ← 通過體檢，之後施工只讀這裡
  manifest.json（之後每批可放）
```
