# 交接摘要（2026-12-01）

## 一、核心規範
- Godot 4.5 stable / 純 GDScript / 1080×1920 直屏 Android+Web WASM。
- 禁改 .tscn/.tres（唯 `scenes/Main.tscn`）；UI 全動態生成，樣式走 `scripts/ui/UIStyle.gd`。
- 數值全放 `res://data/*.json`，禁止硬編。資源唯一真相 `data/resources.json`；金幣只由戰鬥產出。
- 時間一律 `GameManager.now_unix()`；上架前 `data/dev_config.json` enabled=false。
- 存檔 JSON→XOR→Base64+SHA256，寫 `user://savegame.dat` 留 `.bak`。音效只改 `data/audio.json`。
- 領地一季 120h；離線硬上限 8h（`data/offline_config.json`）。
- 改完跑 `godot --headless --quit`；測試用 `extends SceneTree` + `-s`，不新增場景。

## 二、已完成
- 第9批：離線硬上限 8h；烹飪/農場格只顯示狀態，詳情走 `CookingSlotModal.gd`/`FarmPlotModal.gd`。
- 第10批：`data/territory.json` 每日活動輪替（`scripts/TerritorySystem.gd` 增 get_daily_activities/can_do_activity/do_activity）；`territory/page.gd` 加「今日活動」卡；`data/daily.json` 月卡 price_twd=199；`data/ui_icons.json` 九顆圓鍵 fallback；對手反擊關閉、擴張改 60 分/上限 10。
- 已修 `fish/page.gd` 提示斷行、池塘拖曳捲頁、滾輪轉發。
- `scripts/ui/UIRoot.gd`：底部六格；同頁再點回首頁；右上圓鍵 home/daily/territory/market。
- `scripts/MiningSystem.gd` `can_dig()` 已為十字判定。
- 發布：main `99d0b70`、gh-pages `3645b21`；AAB v0.3.0（versionCode 5，指紋 FA:2F:10:50:…:5F:81:EC）已上 GitHub Release 與 private repo `slime-idle-keys`。
- CI：PAT 缺 workflow scope，流程檔放 `ci/android-build.yml`+`ci/README.md`，secrets 已設。

## 三、待辦
1. 離線彈窗刪「已達 N 小時上限」；上限建議改 12h。
2. 釣魚：改名魚叉、減次數、提高魚價、加回滿倒數、改 12h 回滿。
3. 釣魚：撒網顯示命中範圍圈；魚死亡點飄分數；升級只增子彈大小。
4. 挖礦：改名「鎬子 0/x」、工具序 炸彈/鎬子/鑽頭、移除上下層與礦脈、單一礦石、稀有度顏色、歷史累計、只能向下+最深紀錄。
5. 挖礦：炸彈/鑽頭加破壞範圍預覽。
6. 烹飪/農場：加大 9 宮格；加速與擴充扣愛心幣；時程 5m–12h 效率曲線需調。
7. 升級每 5/10 級節點改消耗戰鬥產���或跨系統合成物。
8. 每日寶箱改階梯（20 分 1 個、40 分 2 個）。
9. 市集移到右上圓鍵（爭奪下方）；原位置改「史萊姆」頁（外觀/能力值/圖鑑）。
10. 右上鍵改「首頁」輪播戰鬥畫面；刪左上史萊姆；資源列改圖示+顏色。
11. 待 owner 給：紅圈刪除圖、綠圈搬釣魚問號內容、九顆圓鍵 PNG。

## 四、下次開工第一項
改 `scripts/ui/modals/OfflineRewardPopup.gd`：移除 cap 與衰減提示，只留「離線 X 小時 Y 分」；同步刪 `OfflineRewardModal.gd` 的 12 小時硬字；`data/offline_config.json` 的 max_offline_hours / hard_cap_hours 改 12。
