# 交接 2026-12-01

## 規範
Godot 4.5/GDScript/1080×1920 直屏，Android+Web。禁改 .tscn/.tres（唯 Main.tscn），UI 動態生成走 `UIStyle.gd`。數值全在 `data/*.json`；資源真相 `resources.json`；金幣只由戰鬥產出。時間走 `GameManager.now_unix()`；上架前 `dev_config.json` enabled=false。存檔 JSON→XOR→Base64+SHA256。改完跑 `--headless --quit`。

## 已完成
第9批：離線 8h 上限、烹飪農場詳情 modal。第10批：領地每日活動（`TerritorySystem.gd`、`territory/page.gd`）、月卡 199、九圓鍵 fallback、反擊關閉。`fish/page.gd` 斷行拖曳；`UIRoot.gd` 底部六格、同頁再點回首頁、右上四圓鍵；`MiningSystem.gd` can_dig 已十字。main 已推、gh-pages `3645b21`；AAB v0.3.0 已上 Release 與 `slime-idle-keys`；CI 檔在 `ci/android-build.yml`。

## 待辦
1 離線彈窗去上限字、改 12h。2 釣魚：魚叉命名、減次數、高魚價、回滿倒數、撒網命中圈、死亡飄分。3 挖礦：鎬子命名、序炸彈/鎬子/鑽頭、去上下層礦脈、單一礦石、稀有度色、歷史累計、只能向下+最深、破壞預覽。4 烹飪農場 9 宮格、加速擴充扣心、5m–12h 曲線。5 每 5/10 級節點改耗戰鬥產出。6 每日寶箱階梯。7 市集移右上、原位改史萊姆頁、右上改首頁輪播、刪左上史萊姆、資源列改圖示。8 待 owner：紅圈圖、綠圈內容、九圓鍵 PNG。

## 下次開工
改 `OfflineRewardPopup.gd` 只留離線時長；清 `OfflineRewardModal.gd` 12 小時字；`offline_config.json` 改 12。
