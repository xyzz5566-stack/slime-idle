# 交接 2026-12-01（更新於第 3 批後）

## 規範
Godot 4.5/GDScript/1080×1920 直屏，Android+Web。禁改 .tscn/.tres（唯 Main.tscn），UI 動態生成走 `UIStyle.gd`。數值全在 `data/*.json`，資源真相 `resources.json`，金幣只由戰鬥產出。時間走 `GameManager.now_unix()`；上架前 `dev_config.json` enabled=false。存檔 JSON→XOR→Base64+SHA256。

## 已完成
1. 離線上限 12 小時；彈窗只留「歡迎回來／離線時長／各系統收益」。
2. 釣魚：魚叉（木魚叉→星塵魚叉，40 支／4h 回滿）、魚網（麻網→鋼絲網，8 張／8h 回滿）、魚價上調、下一支回滿倒數、撒網以第一隻為圓心整圈結算並飄合計分。
3. 挖礦：鎬子依最深深度改名（木/銅/鐵/鋼/祕銀/星塵），礦坑能量 150／8h 與 `mine_cells.json` 對齊。
4. UI 驗收修復：資源列在 ResourceDB 載入前建成空白（重大，全部頁面受影響）、圓形鍵三字標籤溢出、每日登入禮「++3」重複加號。
5. 資源列改圖示：`assets/ui/resources/*.svg` 10 顆（金幣／礦石／魚／農作／肉／皮革／料理／戰令／榮譽／愛心），缺圖自動退回文字，`UIIcon.resource_texture()` 支援 png/svg/webp。
6. 測試：t1~t9 全 0 失敗（t6 246 pass、t5 76、t9 142）。
7. 部署：main `2d31b44`、gh-pages `2772503`，線上 `index.pck` 9528172 bytes、sha256 與本地一致。

## 截圖驗證（新方法，環境缺 libXinerama 也能跑）
```
Xvfb :99 -screen 0 1080x1920x24 &
DISPLAY=:99 $GODOT --path <tmp> --rendering-driver opengl3 --resolution 1080x1920 -s res://tests/Shot.gd
```
`Shot.gd` 必須載入 `res://scenes/Main.tscn`（直接 `Control.new()` + UIRoot 不會觸發 autoload 順序，資源列會空白）。截圖前先把 `_modal_layer` 子節點清掉，否則會被「歡迎回來」離線彈窗蓋住。

## 本輪追加（第 4～6 批）
- 等級節點：每 5 級小節點（只吃 meat/leather）＋每 10 級大突破（多一道料理），共 11 個節點，`kind` 欄位區分；`preview_from_level` 改 3。
- 礦坑：稀有度圖例（六階色塊、目前階標亮）＋格子高度 560。
- 釣魚：次數列移到池塘上方（原本被導覽列切掉）。
- 農地與烹飪台：補未開墾／未擴充佔位格，3×3 九宮格完整可見（用 Panel 不是 disabled Button，否則引擎亮灰樣式會蓋掉自訂色）。
- 每日寶箱階梯（20/40/60＋100 分 8 心）程式與 UI 已驗收，無需改動。

## 待辦（依 PLAN_v2）
5. ~~每 5／10 級節點~~ 已完成。
6. ~~每日寶箱階梯~~ 已驗收。
7. 主畫面第 7 批：市集移右上（已達成）、右上改首頁輪播、刪左上史萊姆（已達成）、資源列改圖示（已完成）。
8. 待 owner：紅圈圖、綠圈內容、九圓鍵 PNG（`assets/ui/icons/<key>.png` 一丟進去自動換掉）。

## 下次開工
PLAN_v2 第 5 批：把突破節點改成每 5 級一次小節點、每 10 級一次大突破，資料表擴充 `breakthroughs`，`SlimeLevelSystem.preview_from_level` 跟著調整，並補 `TestNewModules` 的節點檢查。
