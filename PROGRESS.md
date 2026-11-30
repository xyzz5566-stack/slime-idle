# 進度斷點表（斷線後從這裡接續）

> 每次開工先讀這份。規劃已全部定案，見 `docs/PLAN_v2.md`。

## 狀態：v2 第 2 批完成，進行第 3 批

### 已完成
- [x] 第 1 段：主畫面版面（右上三圓鍵 overlay、底部六格 3×2 撐滿寬度）— commit `80e88d5`
- [x] 原始碼納入版控並推 GitHub `main` — commit `d967ab6`
- [x] v2 需求四輪審核定案 — commit `639167a`（`docs/PLAN_v2.md`）

### 第 1 批 ✅ 完成（commit `92a2bad`）
- [x] `data/ore_tiers.json` 六階礦種
- [x] `data/mine_cells.json` 格子類型＋每列保底 2 泥土
- [x] `data/slime_level.json` 等級與每 10 級突破
- [x] `data/timers.json` 8 段時程（中心 1 小時）
- [x] 新 Autoload：`MineData` / `TimerData` / `SlimeLevelSystem`
- [x] 等級突破加成接進 `get_player_combat_stats()`
- [x] `tests/TestDataLayer.gd`：142 pass / 0 fail
- [x] 全套 9 個 suite：0 失敗

### 第 2 批 ✅ 完成（commit `aef0599`）
- [x] 移除礦脈／上下層，改 7 條各自向下的坑道
- [x] 每列保底 2 格泥土（決定性洗牌）
- [x] 六階稀有度掉落（顏色區分）
- [x] 硬岩石耗 3 下、黑曜石鎬子挖不動
- [x] 炸彈／鑽頭可破黑曜石
- [x] 地圖 seed + 7 個欄位深度，永久不重置、無限深
- [x] 工具列順序 炸彈／鎬子／鑽頭；鎬子顯示 x/150
- [x] 礦坑頁顯示歷史累計礦石＋最深紀錄
- [x] `tests/TestMining.gd` 改寫：68 pass / 0 fail

### 下一步：第 3 批 釣魚重做

### 之後
第 2 批礦坑 → 第 3 批釣魚 → 第 4 批烹飪農場 → 第 5 批等級 → 第 6 批每日 → 第 7 批主畫面 → 第 8 批驗收部署

## 關鍵定案數字
- 鎬子 150／魚叉 150／魚網 12，全部 8 小時填滿
- 擴充 `25/40/65/100/150/220`；加速 1 心 = 5 分鐘
- 時程 5/15/30/60/120/240/480/720 分，效率 72/85/94/100/98/93/87/81%
- 每日：登入 3 心、滿分 8 心、30 天週期 30 心；寶箱 20→1 / 40→2 / 60→3
- 礦石六階：煤 1／鐵 5／金 8／鑽 10／祕銀 18／星塵 30；星塵 800 層起
- 每日 3 池約 260～360 礦石

## 環境提醒
- Godot：`/home/node/.openclaw/workspace/tools/Godot_v4.5-stable_linux.x86_64`
- 測試：`tools/run_all_tests.sh`（設 `GODOT` 環境變數）
- `/tmp` 會被清空，工作目錄需重建
- 部署：匯出 `build/web` → `deploy/` → 暫存 git 目錄 → push `gh-pages`
