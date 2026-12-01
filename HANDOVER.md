# 交接 2026-12-01

## 規範
Godot 4.5/GDScript/1080×1920 直屏，Android+Web。禁改 .tscn/.tres（唯 Main.tscn），UI 動態生成走 `UIStyle.gd`。數值全在 `data/*.json`；資源真相 `resources.json`；金幣只由戰鬥產出。時間走 `GameManager.now_unix()`；上架前 `dev_config.json` enabled=false。存檔 JSON→XOR→Base64+SHA256→`user://savegame.dat`。改完跑 `godot --headless --quit`；測試用 `extends SceneTree`+`-s`。

## 已完成
- 第9批：離線 8h 硬上限；烹飪/農場詳情改走 `CookingSlotModal.gd`/`FarmPlotModal.gd`。
- 第10批：`territory.json` 每日活動輪替（`TerritorySystem.gd`）；`territory/page.gd` 活動卡；`daily.json` 月卡 price_twd=199；`ui_icons.json` 九圓鍵 fallback；對手反擊關閉。
- `fish/page.gd` 提示斷行+拖曳；`UIRoot.gd` 底部六格、同頁再點回首頁、右上四圓鍵；`MiningSystem.gd` can_dig 已十字判定。
- main `e80d939`、gh-pages `3645b21`；AAB v0.3.0 已上 Release 與 private repo `slime-idle-keys`；CI 檔在 `ci/android-build.yml`（缺 workflow scope 需手動搬）。

## 待辦
1. 離線彈窗刪「已達 N 小時上限」，上限改 12h。
2. 釣魚：改名魚叉、減次數、提高魚價、加回滿倒數、12h 回滿、撒網顯示命中圈、死亡點飄分數。
3. 挖礦：名「鎬子 0/x」、序 炸彈/鎬子/鑽頭、去上下層與礦脈、單一礦石、稀有度顏色、歷史累計、只能向下+最深紀錄、炸彈鑽頭加破壞預覽。
4. 烹飪/農場：9 宮格加大；加速擴充扣愛心幣；5m–12h 效率曲線調整。
5. 每 5/10 級節點改消耗戰鬥產出或跨系統合成物。
6. 每日寶箱改階梯（20 分 1 個、40 分 2 個）。
7. 市集移到右上圓鍵；原位改「史萊姆」頁（外觀/能力值/圖鑑）；右上改「首頁」輪播戰鬥、刪左上史萊姆、資源列改圖示+顏色。
8. 待 owner：紅圈刪除圖、綠圈問號內容、九圓鍵 PNG。

## 下次開工
改 `OfflineRewardPopup.gd` 移除上限與衰減文字、只留離線時長；清 `OfflineRewardModal.gd` 12 小時硬字；`offline_config.json` 上限改 12。
