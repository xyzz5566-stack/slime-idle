# 進度斷點表（斷線後從這裡接續）

> 每次開工先讀這份。規劃已全部定案，見 `docs/PLAN_v2.md`。

## 狀態：第 1～3 批完成；UI 驗收與資源圖示已補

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


### 第 3 批（釣魚／挖礦／離線）✅ 完成
- [x] 離線上限定案 12 小時，彈窗只留時長（`dc4b568`）
- [x] 魚叉／魚網改名（木魚叉…星塵魚叉、麻網…鋼絲網）、次數 40／8、魚價提高、回滿倒數、撒網合計飄分（`c586321`）
- [x] 魚叉 4 小時回滿、魚網 8 小時；礦坑能量備援值對齊 150／8h（`499b567`）
- [x] 鎬子依最深深度改名（木鎬→銅鎬→鐵鎬→鋼鎬→祕銀鎬→星塵鎬）（`7649a88`）
- [x] 全套 9 個 suite：0 失敗（t6 246 pass、t5 76 pass、t9 142 pass）

### UI 驗收（真實 Main.tscn + Xvfb 截圖）
- [x] 修好資源列：11 條 ResourceBar 在 ResourceDB 載入前就建成空白（`a6c4e41`）
- [x] 圓形鍵標籤（史萊姆三字）溢出圓外 → 自動縮字＋陰影（`a6c4e41`）
- [x] 每日登入禮文案「今天 ++3 愛心」重複加號（`a6c4e41`）
- [x] 資源列改圖示：10 個資源 SVG（金幣／礦石／魚／農作／肉／皮革／料理／戰令／榮譽／愛心），缺圖自動退回文字（`2d31b44`）
- [x] 逐頁截圖檢查：主頁／烹飪／農場／挖礦／釣魚／每日／市集／戰鬥／爭奪／圖鑑／外觀

### 截圖驗證方式（新增，環境缺 libXinerama 也能用）
- `Xvfb :99 -screen 0 1080x1920x24` 起虛擬螢幕，`--rendering-driver opengl3 --resolution 1080x1920`
- 測試腳本載入 `res://scenes/Main.tscn`，切頁後 `RenderingServer.frame_post_draw` 再 `root.get_texture().get_image().save_png()`
- 注意：直接 `Control.new()` + `UIRoot.gd` 不會跑 autoload 順序，ResourceBar 會是空的 → 一定要用真的 Main.tscn

### 第 4～6 批 ✅ 完成（2026-12-01 續）
- [x] 每 5 級小節點（只吃戰鬥素材）＋每 10 級大突破（多一道料理），共 11 個節點；預告改從 Lv.3 起（`7a245f3`）
- [x] 突破卡文案區分「節點／突破」與按鈕「強化／突破」（`7a245f3`）
- [x] 礦坑稀有度圖例：六階色塊＋目前深度對應階標亮；格子高度 560 讓工具列不被切（`26251a4`）
- [x] 釣魚次數列移到池塘上方（原本被導覽列切掉，1080×1920 截圖確認）（`22492ff`）
- [x] 農地 3×3 九宮格：未開墾佔位格（`933529b`）、烹飪台同樣補未擴充佔位格（`fd57919`）

### 下一步（owner 2026-12-04 定案）
- **優先：對戰動畫 `BattleView`**（戰鬥主畫面動態演出），`stage/page.gd` 目前只做結果摘要。
- 暫緩（排在 BattleView 之後）：金流 IAP／收據驗證、雙人解鎖支線、美工圖檔（紅圈圖、綠圈內容、九圓鍵 PNG）、APK／AAB 打包與 Play 商店上架。
- 第 5 批：每 5／10 級節點改耗戰鬥產出（目前 `slime_level.json` 只有 10 級間隔）
- 第 6 批：每日寶箱階梯驗收（20／40／60 + 100 分 8 心，UI 已存在）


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

## 第 7 批（2026-12-02）：愛心幣確認＋農場／商店

- 新增 `ConfirmModal`（奶油底、深字）＋ `UIBridge.confirm_hearts()` / `UIPage.confirm_hearts()`。
  全遊戲扣愛心幣前一律二次確認：農地開墾、烹飪台擴充、釣魚道具、造型解鎖、每日月卡、
  商店兌換、離線雙倍領取。
- 農場「玩法」頁：建築升級區塊移除（統一在「掛機」分頁）；擴地鈕移除，
  未開墾格子自己標「未開墾 / 消耗 XX 愛心幣」並可點，買不起會提示差多少。
- 新增商店頁 `scripts/ui/modules/shop/`，右上第五顆圓鍵；`data/shop.json` 三區。
- 修 `stage/page.gd` 遺失的 `_refresh()`（改版時被砍，詳情卡整片空白）。
- 截圖工具：`_scroll_page` 只捲可見的 ScrollContainer（隱藏分頁 size=0 會捲錯），
  新增 `--confirm=` 拍確認彈窗。
- 測試 `tools/run_all_tests.sh`：9 套 0 failing。

## 第 8 批（2026-12-02）：作物／配方等級＋稀有掉落＋體型成長

- **跨系統稀有掉落**：新增 `data/rare_drops.json` ＋ Autoload `scripts/RareDropTable.gd`。
  四組機率表（battle / fishing / mining / homestead），八種稀有物寫進 `data/resources.json`
  （`show_in_bar: false`、不可賣），`data/resource_rules.json` 的 producers 同步開放。
  串接：`StageSystem`（Boss ×2.5、掃蕩 ×0.45）、`FishingSystem`（只大魚、越遠越會噴、撒網 ×0.7）、
  `MiningSystem`（深度 ≥120 且炸到 `hard_rock` / `obsidian`；清單由 JSON 驅動）、
  `HomesteadSystem`（收成時機率＋作物等級節點加成）。
- **作物等級**（`data/homestead.json` 的 `crop_levels`）：只吃該作物收成＋金幣，不碰稀有物。
  每級產量 +10%；每 5 級 +2% 變異率。UI 在農場「掛機」分頁「作物等級」卡，
  顯示「收成 5 → 6 · 產量 +0% → +10%」與升級價。
- **配方等級／熟練度**：做滿份數自動升級（`recipe_levels.masteries`），每 5 級節點突破
  吃稀有物＋金幣（`breakthroughs`）。每級永久屬性與體型經驗 +6%。
  UI 在烹飪「玩法」頁「配方等級」卡，突破列直接列出素材「香草葉 12/6 · 魔物精華 10/3 · 金幣 5000/400」。
- **史萊姆體型**：`SlimeLevelSystem` 新增 `shape_exp` / `get_body_scale()` / `get_weight_kg()`，
  倍率 = 1.0 + 0.6×(等級進度) + 0.2×(餵食進度)，上限 1.8。餵料理累積體型經驗。
  `SlimeView.set_body_scale()` 放大身體半徑（Control 尺寸不動，版面不跳）。
  突破卡顯示「解鎖外觀：光環／王冠」，`look_name()` 讀 `data/slime_level.json` 的 `looks`。
- **Boss 關**：`stages.json` 的 `stage_05_ruins` / `stage_10_throne` 標 `boss: true`。
- **測試**：新增 `tests/TestRound2.gd`（108 pass / 0 fail）與 `tests/project_round2.godot`。
  全套 0 failing（t1 main、t2 stage2、t3、t4、t5 mining 76、t6 newmods 247、t7 devclock、
  t8 economy、t9 datalayer 174、round2 108）。
- **截圖工具**：新增 `--feed=N`、`--recipe-level=N`、`--cooked=id:count`；
  `project_shot.godot` 補 RareDropTable autoload（不然稀有物沒註冊，商店／資源列會缺）。

### 部署（第 8 批）
- `main` `49f059d`（內容 `63621c2`）、`gh-pages` `d744614`
- `index.pck` 10002724 bytes、sha256 `a8c31c6a78c0c2cd6f5666d4f1a2099b10abaa8580f8c4931542c2de5473aee7`
- 線上 `index.pck` 抓兩次都 MATCH（含 `RareDropTable` / `rare_drops.json` / `crop_levels` 字串）
- 本輪瀏覽器實機檢查未跑（Chromium 一開就撞 pod 記憶體上限 1 GiB），改以 pck 內容比對為準

### 第 9 批：頁面實拍驗收（截圖）
- 截圖走 `/tmp/smoke`（`project_shot.godot`）＋ `Xvfb :98`，逐頁 `--page=` 實拍：
  shop（上／下）、stage、mine、fish、home、homestead(`--tab=auto`)、cook、market。
- 修 1：商店最末張卡片貼著導覽列，捲到底像被切一半 → 清單尾端補 `SAFE_BOTTOM` 空白。
- 修 2：市集「全賣／賣 10」停用態用 `TEXT_MUTED` 畫在 `LOCKED` 灰底上等於隱形（整排看起來是空灰塊）
  → 停用改 `BG_PANEL_HI` 底＋淡白字，按鈕文字恢復可讀。
- 已驗收無需改：戰鬥頁中央大圖示選關、礦坑 ? 與純文字計量、釣魚 ? 在標題右側、主頁史萊姆分頁／
  資源列只在主頁、右側商店圓鈕、體型列（倍率 1.00x/1.8x · 體重 1.2 kg）。
- 測試：t6 newmods 247 pass、round2 0 failures（改動僅 UI，重跑抽樣確認）。
- 部署：main `fcb1e90`、gh-pages `c6ecaf7`，`index.pck` 10005592 bytes、
  sha256 `27b009c8f39e66f081bdf033e831d576d880043074c0aef31587fd20df5dc18f`，線上 MATCH。

### 第 10 批：無限愛心／戰鬥體力／掃蕩退回／礦坑保底／種子

- **測試模式**：`data/dev_config.json` 的 `unlimited_hearts: true`。啟動印
  `[DEV] 測試模式：愛心幣無限（999999）`；`GameManager` 在扣款、`has_resources`、
  以及讀檔 `_apply_save_data` 收尾都會把 `heart_coins` 拉回 `HEART_COINS_TEST_CAP`，
  存檔不會把愛心幣蓋回舊值（否則重新進遊戲開墾又點不動）。
- **種子系統**：`data/homestead.json` 八種作物各有 `seed_id`（`seed_wheat` …）。
  種植優先扣種子、沒有種子才回退金幣成本；`HomesteadSystem.plant_all()` 一鍵種滿。
  種子商店（`buy_seed` / `exchange_seeds` 3 換 1）在農場「玩法」頁底部；種子
  `sell_price` 為 0（不能賣錢套利）。戰鬥掉落 `data/rare_drops.json` 的 `battle.seeds`。
- **農場版面**：作物選擇器八顆塞一列會爆版（第 5 顆後被切、壓到右側圓鍵），
  改成 4 欄 `GridContainer`；「一鍵種滿」用整寬綠色大鍵。
- **戰鬥體力**：獨立 30 點、8 小時回滿（`data/stages.json` / `BattleSystem`
  `get_battle_energy`、`get_battle_energy_max`、`seconds_to_next_fight`）。
  戰鬥頁最上方新增體力卡（目前/上限 + 進度條 + 下次回復倒數），體力不足時
  出戰鍵直接顯示「戰鬥體力不足」，不必按了才知道。
- **失敗分流**：`grind_stage` 回傳 `lost`；掃蕩中途戰敗 → 退到 N-1 關並停止，
  托斯特提示「掃蕩第 N 場戰敗，已退回第 NN 關」。手動挑戰失敗 → 停在原關卡。
- **礦坑**：`mine_cells.json` 把 vein 機率 0.62→0.70、硬岩 0.23→0.19、
  黑曜石 0.15→0.11（前段更容易出礦）；`ore_tiers.json` 每階新增 `pity_depth`
  （煤 1／藍晶 15／紫晶 40／金 80／祕銀 320／星塵 520），`MiningSystem._pity_due`
  跨過深度時強制掉落一次、`pity_hit` 記錄避免重複。
- **測試**：新增 `tests/TestBatch10.gd`（56 pass / 0 fail）＋ `tests/MainBatch10.tscn`
  ＋ `tests/project_batch10.godot`。全套 t1~t9、round2、batch10 皆 0 失敗
  （t5 mining 76、t6 newmods 247、t9 datalayer 178、r2 108、b10 56）。
- **部署**：main `efcd12b`、gh-pages `f13461d`，`index.pck` 10034760 bytes、
  sha256 `8961503ce6ed7586f6d2adc174e56446f45c27f2cf0b6a2a8326b209f24a940b`，線上 MATCH。

### 第 10 批補正（線上實機驗收後）

- **資源列愛心幣**：測試模式的 999999 會印成「1.00M」，把整列撐寬、最後一項被右上圓形鍵
  蓋掉（線上 1080×1920 實測）。改成測試模式一律顯示「∞」，並在 `_refresh` 之後
  `call_deferred("_update_columns")` 重算欄數（`set_text` 後最小寬度是下一 frame 才更新）。
- **戰鬥頁版面**：關卡大圖從 520 降到 360，出戰／掃蕩鍵不必先捲就按得到。
- 部署：main `7000137`、gh-pages `f917a95`，`index.pck` 10034984 bytes、
  sha256 `38696878069cf608e1342db1b4fc2888fd5d2a9e0c585ee1911efc1ecd8b883d`，線上 MATCH。
- 線上實機（瀏覽器 1080×1920）已驗：離線彈窗領取 → 資源列顯示「∞」不掉字、
  史萊姆分頁版面、戰鬥頁體力卡（30/30、已滿、每場消耗 1 點）、出戰與掃蕩鎖定文案。

### 第 10 批最終版面（戰鬥頁）

- 關卡大圖 520 → 200，並把「選擇關卡」縮成編號列右側的「選關」小鍵（原本獨立一列 84 px）。
  這樣 1080×1920 一屏就同時看得到：戰鬥體力卡 → 關卡圖 → 戰前預估 → 出戰／連續掃蕩。
- 最終部署：main `ecad217`、gh-pages `4f08eff`，`index.pck` 10034872 bytes、
  sha256 `5db80aee8e37ddb1252a241854e753e8c6c2e9ba6cb6029371cb766a3fcdbc93`，線上 MATCH。
- 全套件重跑：t1/t2/t3/t4/t7/t8/r2 0 失敗、t5 76、t6 247、t9 178、b10 56，皆 0 fail。

### 商店頁驗收（2026-12-02）

- 錢包列在測試模式改顯示「愛心 ∞」（原本 999999 會被 `fmt_num` 縮成 `1000.0K`，
  看起來像真的只有一千）。
- 商品列價格原本塞在左側文字欄，會浮在說明與按鈕中間；改成與按鈕同一個
  VBox（`buy_col`），「即將開放」的價格就貼在按鈕正下方、置中。已肉眼截圖確認
  上下兩段（愛心幣包／金幣與愛心換素材）版面。
- 「愛心換素材」區塊的按鈕在愛心無限時正常可點（金色），證明 `has_resources`
  在 `unlimited_hearts` 下放行。
- 部署：main `fad8a07`、gh-pages `6402d94`，`index.pck` 10035080 bytes、
  sha256 `a7b7a774ad4f2a70a82593d53adf706e22cc4b616e3ff1a5e282b54af8ef2577`，線上 MATCH。

### 礦坑模式列位置修正（2026-12-02）

- 1080×1920 實測：`炸彈／鎬子／鑽頭` 模式列原本排在礦坑格子下方，一開頁就被
  底部導覽列整列蓋掉，玩家看不到可以切換工具。改成 `深度卡 → 體力卡 → 模式列 → 礦坑 → 工具列`。
- 截圖驗證：首屏（`--page=mine`）模式列完整可見，格子上方第一排就是三顆模式鍵；
  捲到底（`--scroll=bottom`）炸彈／鑽頭購買列與「累計礦石」都還在頁面內。
- 全套件重跑：t5 mining 76 pass、t6 newmods 247 pass，皆 0 fail。
- 部署：main `837b15d`、gh-pages `e249b8e`，`index.pck` 10035096 bytes、
  sha256 `709e2f6a97aa910a2eec8bfa7b9952b37aa3ff258dc8a6dd3aa1e328bb268de1`，線上 MATCH。

### 奶油底對比與分頁切換修正（2026-12-02）

- **彈窗標題**：`選關／釣魚玩法／挖礦規則` 原本用薄荷綠字印在奶油底（`#f6f1e7`）上，
  截圖確認幾乎看不見；一律改成 `TEXT_DARK`。`選關` 彈窗另外把卡片上的編號／名稱／
  狀態 Label 一起切色（按鈕換色不會帶動子 Label），未解鎖卡不再亮成「已選中」。
- **釣魚說明彈窗**：長句改 `AUTOWRAP_WORD_SMART`（原本整段被切成兩行卻超出卡片寬），
  魚種清單改 `_readable()` 把淡色系壓暗 42%，稀有度色相保留。
- **能力值卡**：「目前戰力」標題由 `TEXT_MUTED` 改 `CARD_TEXT_MUTED`（奶油底可讀）。
- **`TabbedHub.show_tab(key)`**：史萊姆頁四個分頁（史萊姆／能力值／外觀／圖鑑）
  之前沒有切換入口，截圖工具 `--tab=` 無效、一直拍到首頁。補上後四頁都驗過。
- 部署：main `a969ea9`、gh-pages `66f02a7`，`index.pck` 10036040 bytes、
  sha256 `a3271e76809b837091dc2ea9d955da1363eb26fe6a63171328d96a3ad5ed7bc7`，線上 MATCH。

### 全頁面截圖驗收（2026-12-02 收官）

逐頁拍 1080×1920 實機版面並肉眼檢查：`home`（史萊姆／能力值／外觀／圖鑑四頁）、
`fish`（玩法）、`mine`（玩法，含 ? 彈窗）、`cook`（掛機）、`homestead`（玩法／掛機）、
`market`、`daily`、`shop`、`codex`、`stage`（含選關彈窗）、`territory`。

- 修正：`TabbedHub` 沒有 `show_tab`，四頁分頁無法被外部切換（截圖／deep link 全部拍到首頁）。
- 修正：三顆彈窗標題（選關／釣魚玩法／挖礦規則）薄荷綠字印在奶油底上看不見 → `TEXT_DARK`。
- 修正：挖礦說明的保底段落原本寫死「藍晶 15／紫晶 40／金 80」，資料已加祕銀 320／星塵 520
  之後就變錯的 → 改成從 `ore_tiers.json` 動態組。
- 修正：能力值卡「目前戰力」用 `TEXT_MUTED` 印在奶油底上偏淡 → `CARD_TEXT_MUTED`。
- 修正：選關彈窗未解鎖卡片會被畫成「已選中」亮薄荷 → 只有已解鎖才亮。

- 體型成長複驗：Lv.30 時首頁顯示「體型 倍率 1.46x / 1.8x · 體重 3.7 kg」，立繪同步放大；
  Lv.5 節點卡顯示「餵史萊姆素材」，大突破（10/20/30/40/50）帶獸肉＋皮革＋指定料理需求，
  20 級解鎖光環、40 級解鎖王冠（`data/slime_level.json` 的 `looks`）。
- 部署：main `39f6f0a`、gh-pages `eaceebb`，`index.pck` 10036408 bytes、
  sha256 `b1b02c772346230acfd4eb2c41c1b19b22ac98f4262987925da18a3ae9e8683d`，線上 MATCH。
- 全套件：t1/t2/t3/t4/t7/r2 0 失敗、t5 76、t6 247、t8 0 失敗、t9 178、b10 56。

## 第 11 批（2026-12-03）：UI 收尾與線上驗收

- **戰鬥體力面板**：戰鬥頁頂部獨立顯示「戰鬥體力 目前/上限」＋進度條，
  下方小字動態顯示「已滿 · 每場消耗 1 點」或「再等 X 回 1 點（滿 8 小時回滿）」。
- **選關彈窗**：點已解鎖卡片即選中並關閉（`_pick()` → `picked` → `close()`），
  只留一顆「關閉」；未解鎖卡只跳提示、不會亮成已選中。
- **戰敗跳轉**：手動挑戰戰敗停在原關卡（實測 02 關戰敗後仍在 02）；
  掃蕩戰敗由 `StageSystem` 退回 N-1 並停止（`sweep` 回 `ok=false`）。
- **農場一鍵種滿**：`plant_all()` 依序吃種子→不足則扣貨幣，已可用（截圖 3 格全種小麥）。
- **挖礦**：淺層非普通礦物機率提高、各稀有度保底深度（`ore_tiers.json`），
  礦石格改畫菱形標記＋稀有度字樣，深處不可挖格畫半透明礦脈。
- **修正：戰鬥結果彈窗撐破螢幕**。掉落摘要是一行長字串（金幣／種子／精華／經驗），
  沒自動換行時 Label 最小寬度會把 820px 卡片推成 1000px 以上、左右被切掉。
  `BattleResultModal` 的每一行改 `AUTOWRAP_WORD_SMART`，
  截圖驗證 1080×1920 下掉落摘要折成兩行、卡片完整置中。
- 截圖工具新增 `--modal=battle_result`（渲染長掉落摘要的勝場彈窗）。
- 部署：main `dd71602`、gh-pages `d822de7`，`index.pck` 10036632 bytes、
  sha256 `6f38dfca9231451d621a7eef21caea434e6eb6e587336bb3fc2ac7a1fbaed143`，線上 MATCH。

## 第 12 批（2026-12-03）：成就徽章／自動作業分級／黃金時間／戰鬥頁定稿

- **黃金時間（FeverSystem）**：四域各自累計（挖礦 15／釣魚 12／農場 18／烹飪 10 次），
  觸發後 45 秒、冷卻 300 秒；`data/fever.json` 調參。四個玩法頁都加了共用
  `scripts/ui/shared/FeverBar.gd` 能量條（`extends HBoxContainer`，直接塞進卡片）。
  效果：挖礦炸彈免費且礦石 ×1.5、釣魚魚群刷新 ×3、農場生長 ÷5＋收成 ×1.5、
  烹飪領取 25% 大成功雙份（預覽改為不再擲骰，只標示是否在黃金時間）。
- **成就與徽章**：`scripts/AchievementSystem.gd` ＋ `data/achievements.json`（9 個成就，
  三類：肝度／技術／彩蛋）。`bump(metric)` 累計 → 解鎖 → 徽章可裝備 1～3 枚，
  以 `stat_multiplier(stat)` 給微幅加成（挖礦產量 +8%、釣魚速度 +5% 等）。
  已串接：Mining（bombs_thrown、mining_yield）、Fishing（fish_caught、
  empty_net_streak 連續 5 次空網）、Cooking（dishes_cooked、cooking_speed）、
  Homestead（mono_farm 整片同作物、crop_yield）、Battle（no_damage_clears、
  clutch_wins 殘血 <10% 反殺、battle_atk/battle_hp）。
  主頁等級卡下方新增徽章展示槽（`BadgeShelf.gd`），點一下開 `AchievementsModal`。
- **自動作業分級（AutoPrivilegeSystem）**：free 30 秒／次、premium（月卡／永久包）
  5 秒／次並支援離線、trial 由首次解鎖生活系統發一次性 24 小時體驗券（7 天可再領）。
  `auto_speed_multiplier()` = 30÷區間（特權 6 倍），四個 `get_auto_rate_per_hour()`
  都乘上它，特權是真的變快而不是只有文字。掛機頁最上方新增特權卡＋「領體驗券」鍵。
- **戰鬥頁定稿**：戰況卡 2×2 格子收掉「生命/受傷」長行（原本在 430px 欄位裡折行、
  留下孤零零的「·」）；掃蕩一律停在當前選取關卡（成功或中途戰敗都不跳關）。
- 新測試 `tests/TestBatch11.gd`（35 pass）；t3／t4 的舊「每日出戰鎖」斷言改寫成
  「歷史首通永久解鎖＋每日首勝加成」。
- 全套件：t1/t2/t3/t4/t7/r2/t8 0 失敗、t5 76、t6 247、t9 178、b10 56、b11 35。

- 部署：main `f8abcba`、gh-pages `cb71ac1`，`index.pck` 10084656 bytes、
  sha256 `3bd67f3db27ca16761a80f436e196db1327ecf52a427c66cb94ed06d55778da8`，線上 curl 比對 MATCH。

## 第 13 批（2026-12-03）：徽章展示槽修正與排行榜徽章

- **主頁徽章展示槽置中**：`BadgeShelf.gd` 的 `HBoxContainer` 是普通 `Control` 的子節點，
  不會自動撐滿父層，所以三枚徽章一直擠在左上角。改用 `PRESET_FULL_RECT`，
  展示槽真正置中（截圖驗證）。
- **地盤排行榜名字旁掛徽章**：`territory/page.gd` 在「1. 我」那一列插入已裝備徽章的
  小圓片（36～44px，圓形 `StyleBox` 的內距必須留在 stylebox 上，否則字被裁掉）。
  NPC 列不掛（沒有徽章資料）。
- 截圖工具新增 `--badges=demo`：直接解鎖並裝備前三枚徽章，驗證展示槽與排行榜。
- 回歸：t1 0 失敗、b11 35 pass、t6 247 pass。
- 部署：main `65f0285`、gh-pages `69fd546`，`index.pck` 10085856 bytes、
  sha256 `3fc852b7901133f0487aff3e1735cd66ea178db8a6ab4ba1c8584e83720ec845`，
  線上 curl 比對 MATCH。

## 第 14 批（2026-12-03）：戰況卡爆版與礦坑重複數值

- **戰況卡數字壓成 K/M**：第 8 關以後「生命 / 受傷」會印成 `100 / 75107`，
  430px 寬的右欄被撐破、旁邊「預估剩餘」整格被擠掉。新增 `stage/page.gd` 的
  `_num()`：≥1000 一律走 `UIStyle.fmt_num`（`75.1K`），其餘照原樣印整數。
  總血量／DPS／受傷／剩餘全部套用（截圖 08 熔岩火山驗證）。
- **礦坑鎬子列重複印數值**：`_energy_title` 原本寫「木鎬 150/150」，
  右邊 `_energy_label` 又是「150 / 150」，1080 寬卡片裡擠成一長串。
  現在標題只留鎬子名稱，數值只由右邊那顆負責。
- 回歸：t1／t3／t4 0 失敗、b11 35 pass。
- 部署：main `1a13ac5`、gh-pages `feff75a`，`index.pck` 10086128 bytes、
  sha256 `de51971cc9934542be7e3152d0e63e837f2d29066fd447a8cb9973bfa048ea68`，
  線上 curl 比對 MATCH。
- **工具注意**：exec 的記憶體上限（約 1/2 剩餘記憶體，實測 ~820 MiB）比 Godot
  Web 匯出峰值（~730 MiB）＋Gateway 常駐太接近，直接跑會被 watchdog 砍。
  解法：外層包一個小 shell 迴圈追蹤 RSS 的 `measure` 腳本（見 /tmp/measure3.sh），
  或先砍掉 playwright chrome 子行程再匯出。

## 第 15 批（2026-12-03）：特權體驗券自動發放與作物徽章

- **生活系統首次解鎖自動發體驗券**：`AutoPanel._maybe_grant_trial()` 在掛機頁
  `_ready` 時呼叫 `AutoPrivilegeSystem.grant_trial_for(<page id>)`。
  `system_id` 用頁面 id（fish／mine／cook／home_stead），不用顯示標題——
  之後改中文標題才不會把「已領過的體驗券」誤認成新的生活系統。
- **體驗券不能被疊加延長**：原本 `grant_trial_for` 每開一個新系統就把
  `trial_expires_at` 往後推 24 小時，一天內開四個系統＝96 小時免費特權。
  改成「已在體驗中」只記錄該系統已領（`granted=false`），到期時間不動。
- **體驗中不再顯示「領體驗券」鍵**：`_trial_btn` 由 `_refresh_privilege()`
  依 `current_tier()=="free"` 切 visible，領完立刻收起來（原本要重開頁面）。
- **作物產量徽章真的生效**：`HomesteadSystem.get_crop_yield_mult()` 原本只算
  「等級 × 10%」，`crop_yield` 徽章（單一作物信仰 +5%）完全沒接上。
  現在收成、種子卡「收成後產出」與預覽都吃同一個倍率。
- 回歸：b11 39 pass（新增 4 項：體驗券不疊加、到期不變、作物徽章 ×倍率）、
  t1／t3／t4／r2 0 失敗、t6 247 pass。
- 部署：main `6b38923`、gh-pages `ea050ad`，`index.pck` 10086944 bytes、
  sha256 `2757676b644c5173ad1a96dcd15cd95ccacdda94926338cc670ed5d72aad43ec`，線上 curl 比對 MATCH。

## 第 16 批（2026-12-04）：特權分級資料化＋離線套用真的生效

- **分級參數搬到 `data/privilege.json`**：原本免費 30 秒／特權 5 秒／體驗券 24 小時
  全部寫死在 `AutoPrivilegeSystem.gd` 常數裡，改平衡要動程式。現在 `_load_config()`
  讀 tiers（`auto_interval`、`offline_auto`）＋ `trial_hours`、`trial_refresh_hours`；
  讀不到才退回常數，遊戲照跑。
- **「支援離線套用」從空頭支票變成真的**：`supports_offline_auto()` 以前只有查詢、
  沒有任何系統呼叫，四個生活系統的 `process_offline_time()` 照樣一律發獎勵。
  現在 Mining／Fishing／Cooking 的自動那一段、Homestead 的佃農自動耕作，
  都先問 `_offline_auto_allowed()`；免費版照規格離線不累積自動作業。
  （Homestead 的「建築被動產出」不算自動作業，免費版照給。）
- **掛機頁把差別寫出來**：特權卡的狀態下面多一行
  「每 30 秒自動一次　·　離線不累積（免費）／離線也照此結算（特權）」。
  原本只寫「基礎版　·　自動 30 秒／次」，玩家看不出買特權差在哪。
- 回歸：b11 40 pass（新增「免費礦坑離線結算必須為空」）、t1／t3／t4／r2 0 失敗、
  t6 247 pass。
- 部署：main `9a500be`、gh-pages `c163b17`，`index.pck` 10090204 bytes、
  sha256 `729377e2a05b4bbce9caf63c22b8aedb6837d960b599768a3baf06d846ad6054`，線上 curl 比對 MATCH。
- **環境**：Gateway 重啟後 `~/.local/share/godot/export_templates/4.5.stable/` 不見了，
  Web 匯出直接失敗（`No export template found ... web_nothreads_release.zip`）。
  從 `tools/et/t.tpz` 解出 `templates/*` 到該目錄即可（見 HANDOVER）。

## 第 17 批（2026-12-04）：魚叉易讀性／防連點、拖曳預覽施放

### 魚叉
- **剩餘量改成主角**：原本「木魚叉 40/40　下支 00:20／滿 08:00」26px 擠在兩行裡，
  射到 0 才發現（實測回報）。改成獨立深底卡：72px 金色粗體大字（帶黑描邊）、
  右上角顯示冷卻倒數、剩下 1/3 以下轉珊瑚紅。重複印的「下支 已滿 · 回滿 已滿」也收成一種。
- **數值節奏**：`data/fishing.json` 的 `spear_max` 40→**20**、`spear_refill_hours` 4→**1.5**
  （每 4.5 分回 1 支）。池子變小但回得快，玩家不會一次射完就卡半天。
- **0.25 秒射擊冷卻**：`FishingSystem.FIRE_COOLDOWN`，`can_fire_spear()` 回
  `{ok:false, cooldown:true}`（空字串 reason，UI 不跳錯誤），冷卻中不扣魚叉。
  用 `Time.get_ticks_msec()` 真實時間，不吃開發時間加速。

### 拖曳預覽施放
- 新增 `scripts/ui/shared/DragToolChip.gd`：PanelContainer 自己接 `_gui_input`，
  送出 `drag_started / drag_moved / drag_released / tapped` 四個訊號。
  （Button 的 pressed 只在放開時觸發，拿不到軌跡，所以不用 Button。）
- **礦坑**：炸彈／鑽頭變可拖曳晶片（顯示 ×N 與「按住拖曳」），純點一下仍切換模式。
  拖曳期間由頁面層 `_input` 全域接手（Control 的 `_gui_input` 一離開晶片就收不到 Motion），
  即時呼叫 `MineGrid.preview_local()` 畫範圍；放開在礦坑外 → `clear_preview()` 取消、不消耗。
- **釣魚**：撒網晶片同樣可拖曳，`FishingField.preview_aim()` 畫張網半徑（新增 `net_preview`
  旗標，不借用 `net_mode`，否則「點水面丟網」的舊操作會同時被啟用）。
- **拖曳時鎖捲動**：`ScrollContainer` 光靠 `set_input_as_handled` 擋不乾淨（觸控在 Web 走另一條路），
  改成 `_process` 每幀把 `scroll_vertical` 釘回按下時的值。
- 切頁（`on_page_hidden`）會把拖曳狀態收乾淨，避免 `_input` 卡在半途。
- 回歸：b11 55 pass（新增冷卻 5 項＋拖曳預覽 8 項）、t6 247、t9 178、t1/t3/t4/t5/t8/r2/b10 0 失敗。
- 部署：main `309d8d8`、gh-pages `c4442a6`，`index.pck` 10100712 bytes、
  sha256 `eac2517fb38cc90106ad7e40ea330dc4de7ddebae64a0ef9a28ccbbe5180b2ac`，線上 curl 比對 MATCH。

## 第 18 批（2026-12-04）：手機式捲動、深度貼齊礦坑、教學待辦

### 捲動
- **隱藏捲動條**：挖礦／釣魚頁改 `SCROLL_MODE_SHOW_NEVER`（原本是預設的
  右側 12px bar），仍可捲動、只是不畫那條。`UIPage.hide_scroll_bar()`。
- **空白處按住拖曳捲頁**：`UIPage.enable_blank_drag_scroll()`。
  原本 ScrollContainer 在桌面／Web 不吃滑鼠拖曳，而池塘與礦格又被標成不能拖，
  整頁只剩細縫能滑，玩家體感就是「卡住」。現在按在卡片／留白上就能上下拖；
  按在按鈕、道具晶片、池塘、礦格上則完全不影響（`no_drag_scroll` meta 標記）。
- **事件攔截點改為 `_extra_input`**：`UIPage._input` 已被空白拖曳佔用，
  子類別若再覆寫 `_input` 會整組蓋掉父類（GDScript 不會呼叫 super 的 _input），
  拖曳道具就再也收不到 Motion。挖礦／釣魚的拖曳改走 `_extra_input`。

### 深度
- 96px 大深度卡（約 200px）→ 礦坑卡片**內部最上方**一行：
  左邊「深度 7 m」30px 金色帶描邊、右邊「最深 8 m · 煤炭」22px 灰字。
  貼著格子但不重疊，不影響點擊。

### 待辦（記錄用）
- **階段性新手教學流程**：初次進入先帶一小段基礎戰鬥，再依序解鎖並引導
  釣魚、挖礦等六大系統，避免一開場資訊過載。
- 部署：main `d2160b9`、gh-pages `93f3242`，`index.pck` 10103240 bytes、
  sha256 `6de5c7f70981dde341bee7364fcbce4bea24c79099a2ab461ecb5b76748ea575`，線上 curl 比對 MATCH。

## 第 19 批（2026-12-04）：文件 — 雙人解謎支線與商業化規劃

**未動任何程式碼**，只在 `HANDOVER.md` 寫入待辦規劃：
- 三種雙人模組：不對稱帶飛副本、雙人無盡秘境、雙人契約合力技。
- 各自的機制、商業化誘因與社交設計意圖。
- 兩階段路線：單機模擬（好友離線快照＋AI 按機關）→ 正式組隊。
- 既有架構衝突點：金幣只由戰鬥產出、時間走 `now_unix()`、
  離線快照需新存檔欄位、帶飛失敗與戰鬥體力的關係。

## 第 20 批（2026-12-04）：文件 — 雙人 Boss 戰規格

**未動任何程式碼**，`HANDOVER.md` 新增兩節：
- 即死倒數（12s／光環 15s、破防 4s +100%、成功回血 30%）與後場三種機關
  （礦脈共振／料理補給／深海鎖鏈），以及單機 AI 助戰 7~10 秒模擬。
- 雙人專屬掉落（成對稱號、羈絆碎片 30/40/50、限定食材）與首通展示
  （名人堂永久、主城雕像 7 天、跑馬燈與全服紅包）。
- 附平衡風險註記：合體技跳過階段的濫用、AI 破解須可能失敗、紅包是唯一憑空產幣點。
- **owner 2026-12-04 核定三點**：合體技一輪最多存 1 次且跳過不進破防；
  AI 破解分教學 7~10s／正式 10.5~13.5s；首通紅包全服前 500 名且每帳號
  每 Boss 限領一次。⚠️ 註記已改寫為定案條文。

## 第 21 批（2026-12-04）：料理入庫、食物欄餵食、突破料理跳廚房、補充購買

### 1. 廚房只收菜、餵食才生效
- `CookingSystem.collect_slot(index, store_only=false)`：新增 `dish_stock`（料理庫存）。
  `store_only=true` 時只把成品放進食物欄，**不套用屬性、不給體型經驗**，
  歷史 `cooked_counts` 照算（突破需求看的是「做過幾份」，不能因改流程而倒退）。
- 廚房頁收取改呼叫 `collect_slot(i, true)`，toast 明講「收進食物欄，到史萊姆頁餵食」。
- 新增 `get_dish_stock` / `get_dish_amount` / `feed_slime(id, n)` / `feed_all()`，
  連餵先加總再一次性 `apply_cooking_gain`（逐份套用會發 N 次 stats_changed 導致卡頓）。
- 存檔新增 `dish_stock` 欄位，讀檔時過濾掉已不存在的配方。

### 2. 史萊姆頁「食物欄」
- 新元件 `scripts/ui/shared/FeedShelf.gd`：列庫存、顯示每份屬性、單擊餵 1 份、
  按住 0.3 秒後每 0.15 秒連餵；保留量會寫在列上（「保留 3 份給突破」）。
- `home/page.gd` 新增 `_build_feed_section()` ＋「一鍵餵食」，餵完 `play_bounce(0.6)`。
- 訂閱 `CookingSystem.slot_collected` / `slot_ready` 即時刷新食物欄。

### 3. 突破料理提前 2 級預告 ＋ 自動保留
- `SlimeLevelSystem.get_preview()` 顯示條件加上「距節點 ≤ 2 級」，
  所以 Lv.8 就看得到 Lv.10 的指定料理與數量（正式資料 `preview_from_level=3`）。
- `get_breakthrough_dish_need()` 回 `{recipe_id, need, have, unlocked}`；
  未進入預告階段時回空（避免低等時莫名鎖住食物）。
- 保留量改為**即時查詢**：`CookingSystem.get_feed_reserve()` 直接問 SlimeLevelSystem，
  不存副本，省掉「升級沒同步／讀檔忘了重建」的失效路徑（原本寫過一版，測出問題後改掉）。

### 4. 一鍵跳轉廚房食譜
- 突破卡中「料理不足」那一列可點，右側顯示金色「＋ 前往製作」徽章，數量紅字（如 `0/3`）。
- `home/page.gd: open_cook_recipe(recipe_id)` → `UIRoot.goto_page("cook")` →
  `ModuleHub.show_tab("play")` → `cook/page.gd: open_recipe()` 重建並捲到定位。
- 配方卡在金框高亮（3px 金邊 + 亮底）；未解鎖時顯示
  「🔒 關卡進度 0 / 9 解鎖 · 還差 9」＋「先回去打關卡推進度」。
- 修 `_rebuild_recipes()`：先 `remove_child` 再 `queue_free`，
  否則同幀新舊卡片並存、容器高度暴增（實測偏移 22000px）。
- 修跳轉捲動：不能用 `ensure_control_visible`（卡片會貼死標題列），
  也不能用 `global_position` 相減（捲動時兩者一起位移，差值恆 0）；
  改累加「卡片相對內容頂端」的 offset。

### 5. 鎬子／魚叉「每日金幣限購＋愛心幣接續」
- `scripts/RefillShop.gd`（純函式）：500／800／1200／1800／2500 金幣，
  第 6～10 次 20 心、第 11 次起 30 心，每次固定 +10。
- `MiningSystem` / `FishingSystem` 各自有 `refill_bought_today`（跨日歸零）＋
  `get_refill_price` / `get_refill_gold_left` / `can_buy_refill` / `buy_refill`。
- UI：挖礦能量卡右下、釣魚魚叉卡下方各加一顆補充鍵，金幣價金色、愛心價轉珊瑚色，
  釣魚另顯示「今日金幣價還剩 N 次」。滿了顯示「能量已滿／魚叉已滿」並禁用。

### 測試
- 新增 `tests/TestFeedJump.gd`（+ `MainFeedJump.tscn`、`project_feedjump.godot`）：61 pass / 0 fail。
- 全套 11 個 suite 回歸：全部 0 失敗
  （main 0、batch10 56、batch11 55、round2 0、stage2/3/4 0、mining 76、newmods 247、devclock 0、feedjump 61）。
- 截圖驗證：主頁食物欄、Lv.8 提前預告 + 「＋前往製作」徽章、跳轉後金框高亮、
  挖礦補充鍵（金幣 500／能量已滿）、釣魚補充鍵（金幣 500 + 剩 5 次）。

## 第 22 批（2026-12-04）：職業成就獎勵領取／頭飾與徽章外觀頁

### 1. 成就獎勵「手動領取」補完
- `AchievementsModal` 每列右側改為 `VBox`：可領取時多一顆金色「領取」鍵，
  下面才是「裝備／卸下」。原本只寫「已解鎖 N／19」卻沒有任何領取入口，
  owner 要求的「達成後手動點擊領取」實際上做不到。
- 列內新增「獎勵：愛心幣 ×20、最大生命 +50、解鎖頭飾【皇家金邊鐵盔】」一行，
  可領取時轉金色，玩家按鍵前就知道拿到什麼。
- 摘要列加上「● N 項可領取」（與圖鑑的紅點同一套語彙）。

### 2. 職業頭飾真的戴得上（修一個實際破口）
- 原本 `reward.headgear` 存的是**中文品名**（皇家金邊鐵盔），
  但佩戴要寫 `cosmetics.headwear_id`（`hat_royal_helm`），
  兩邊字串對不上 → 玩家「已解鎖但找不到那頂帽子」。
- `data/achievements.json` 三件職業頭飾補 `reward.headgear_id`；
  `data/cosmetics.json` 新增 `hat_royal_helm`／`hat_arcane_cap`／`hat_gear_goggle`
  （`unlocked_by_default=false`、`cost={}`，只由成就發放）。
- `AchievementSystem.unlocked_headgears()` 改回傳外觀 id；
  新增 `_grant_headgear()` 在解鎖當下 `unlock_cosmetic()`，
  並在 `_restore_from_save()` 對已解鎖成就補發一次（老存檔不會缺帽子）。

### 3. `BadgeShelfModal`（徽章與外觀）
- 一次佩戴 1 枚徽章（`max_equipped`），佩戴中顯示珊瑚色「卸下」；
  標題列即時顯示「佩戴中：爆破專家」。
- 職業頭飾橫排按鈕，可直接換 `headwear_id`，切換即存檔。
- 卡片是奶油底，所有標題字必須用 `TEXT_DARK`；用 `TEXT_LIGHT` 會整行隱形
  （實際踩過：只看到一片空白）。
- HBox 內的說明文字**不能**開 `autowrap_mode`，否則會被擠成「一字一行」直條。

### 4. `JobSelectModal` / `JobDetailModal` 改接 `UIModal`
- 這兩支與 `BadgeShelfModal` 原本 `extends Control`，直接 `new()` 會缺
  `toast()`／`_card`（`UIModal` 才有）。改繼承後三選一、重置職業都能正常開。
- `_card.custom_minimum_size` 必須在 `super._ready()` **之後**設，
  否則 `_card` 還是 null（`Invalid assignment ... on a base object of type 'Nil'`）。

### 5. 圖鑑即時刷新
- `codex/page.gd` 訂閱 `CodexSystem.codex_changed`，逛別的頁面抽到新技能、
  收成新作物後回來會自動亮起，不用手動切分頁。

### 測試與截圖
- `TestCodex`：49 pass / 0 fail（新增 5 項頭飾斷言：解鎖、清單回傳 id、
  可佩戴、未解鎖不可佩戴）。
- 回歸：main 0 失敗、newmods 247、batch11 55、stage4 0 失敗。
- 截圖參數新增 `--jobach=demo[:mid]`（解鎖職業里程碑並捲到該區）、
  `--modal=badges`（徽章與外觀頁）。

## 第 23 批（2026-12-04）：職業成就計數接線（原本全斷）

### 問題
`data/achievements.json` 的 10 個職業里程碑 metric，程式中**完全沒有寫入點**
（`grep job_knight_wins` 只命中 AchievementSystem 自己）。也就是說 owner 要的
「鋼鐵意志／奧術洪流／工程奇蹟」三系列成就，玩家再怎麼玩都停在 0/5、0/100，
只有測試手動 `bump` 才看得到。

### 補上的來源
| metric | 來源 |
|---|---|
| `job_<job>_wins` | `BattleSystem._record_job_progress()`（原本就有，這次確認接線）|
| `knight_guard_triggered` | 新增 `_build_result.enemy_hits`（敵人實際命中玩家的次數），勝利時累加 |
| `mage_skill_kills` | 本場 `enemies_killed`（法師流派才累加）|
| `artisan_turrets_deployed` | 戰鬥：本場自動小砲台等級；後場：`HomesteadSystem.collect_auto()` 每次收成 +1 |
| `*_triple_max` | `_record_run_skills()`（原本就有）|

- `_record_achievements()` 依 `SlimeLevelSystem.job_id` 分派，切職業不清既有進度。
- 工匠的後場收成用 `CodexSystem.is_unlocked("job:artisan")` 判定「曾經是工匠」，
  所以重置職業後仍會繼續計數（成就是歷史累計）。

### 測試
- `TestCodex` 擴到 52 pass / 0 fail（新增 3 項：`enemy_hits` 欄位存在、
  騎士受擊累加 7、法師擊殺累加 4）。
- 全套 11 個 suite 回歸全 0 失敗（main／stage2／stage3／stage4／round2 皆 0 failures；
  batch10 56、batch11 55、mining 76、newmods 247、feedjump 61、codex 52）。

## 第 24 批（2026-12-04）：階段性新手教學（一次只開一個系統）

### 問題
一開場底部六格＋右上四顆圓鍵全部亮著，新手看到七個入口不知道從哪開始；
HANDOVER 早就列了這個待辦，但一直沒動工。

### 做法
- 新 autoload `TutorialSystem`（`scripts/TutorialSystem.gd`）＋ `data/tutorial.json`。
  七步：戰鬥 → 釣魚 → 挖礦 → 農場 → 烹飪 → 爭奪 → 圖鑑。
- **進度不靠 UI 回報**：每秒去問各系統的既有計數
  （`StageSystem.total_clears`／`FishingSystem.get_total_fish_caught`／
  `MiningSystem.get_dug_count`／`HomesteadSystem.harvest_total`／
  `CookingSystem.get_cooked_lifetime`／`TerritorySystem.get_owned_parcel_count`／
  `CodexSystem.unlocked` 計數）。玩家用手動、掛機、離線哪條路完成都算數，
  也不會出現「UI 忘了通報 → 教學卡死」。
- 只往前推進：從第一步往後掃，遇到第一個沒達標的就停，順序永遠一致。
- 獎勵只給愛心幣（20/20/20/30/30/40/30）。**金幣只能由戰鬥產出**，
  教學不能開第二條金幣來源。
- `delta: true` 的步驟比「相對起始值的增量」：地盤起始就有 2～4 格，
  用絕對值當門檻會一開場就自動完成。基準值存進存檔，重開不會歸零。
- 老帳號（`veteran_skip_clears` = 3 場）直接視為教學完成，不強迫回鍋玩家重跑。

### UI
- 底部導覽列：未解鎖的入口文字變「釣魚 鎖」並壓暗，點了只跳
  「先完成「釣魚入門」教學」，不切頁。`goto_page()` 這條側門也一併擋。
- 右上圓形鍵：未解鎖時右下角掛一顆珊瑚色「鎖」徽章並壓暗
  （地盤要等爭奪那步、商店／每日／市集不受教學限制）。
- 史萊姆頁：新增 `TutorialCard.gd` 引導卡（標題／目標／進度條／前往鍵），
  放在最上面；教學期間「下一步推薦」卡整張收起來，避免兩張卡互相抵銷。
  全部完成後引導卡自動隱藏、下一步推薦接手。
- 圖鑑是「史萊姆」頁底下的分頁，不是獨立頁：`TabbedHub.tab_locked()` 讓
  未解鎖分頁顯示「圖鑑 鎖」且切不過去；主頁的「圖鑑」鍵同步壓暗。
- 開場說明 `TutorialIntroModal`（只跳一次，存檔記 `intro_seen`）：
  先講清楚「一次只開一個」，玩家才不會以為遊戲壞了。

### 測試
- 新 `tests/TestTutorial.gd`（＋ `MainTutorial.tscn`、`project_tutorial.godot`）：
  73 pass / 0 fail。涵蓋步驟順序、導覽鎖、各系統計數驅動、delta 基準、
  老帳號跳過、老存檔補完、UI（引導卡換步／前往鍵導頁／完成後隱藏／圖鑑分頁鎖）、存檔往返。
- 全套 16 個 suite 全 0 失敗（t1～t10；batch10 56、batch11 55、codex 52、
  feedjump 61、mining 76、newmods 247、datalayer 178、round2 0 failures）。
- 截圖新增 `--tut=<step_id|done|off>`，可拍任一步的引導卡與鎖頭狀態。

## 第 25 批（2026-12-04）：商店賣自動作業特權、黃金時間接線修復、戰鬥頁按鈕

### 商店：自動作業特權（原本買不到）
`AutoPrivilegeSystem` 的 `grant_premium()` 早就寫好，但整個遊戲沒有任何入口呼叫它——
玩家看得到「特權縮短到 5 秒並支援離線」，卻永遠買不到。現在：

- `data/shop.json` 新增 `auto` 區塊（排在愛心幣之後）：全自動 1 天 60 愛心、
  7 天 300 愛心（比買七次省 120）。`currency` 走 `heart_coins`，
  不碰金幣，也不依賴還沒開通的金流。
- 商品用 `grant.privilege_hours` 表達「給的是時間不是資源」；
  `shop/page.gd` 的 `_do_buy()` 看到這個 key 就改呼叫 `grant_premium(hours/24)`，
  其餘 grant 仍走一般資源。特權是時間，混進資源表會變成一個沒人讀的假欄位。
- 該區多一行即時狀態「目前：基礎版／全自動體驗中 · 剩 N 小時／特權完全體」，
  並訂閱 `privilege_changed`，買完當場變字，不必重進頁面。
- 愛心幣消費一律走既有的二次確認（`confirm_hearts`）。

### 黃金時間：烹飪／農場其實沒接上（真 bug）
`FeverSystem.fever_triggered` 送 `(domain, duration)` 兩個參數，
但 `CookingSystem._on_fever_triggered` 與 `HomesteadSystem._on_fever_triggered`
只宣告一個參數。Godot 不會報編譯錯，只在觸發瞬間印
`Method expected 1 argument(s), but called with 2`——效果完全沒生效，
而 UI 照樣顯示「黃金時間」跑條。玩家看到的是「觸發了但什麼都沒變」。

- 兩個 handler 補上 `_duration: float = 0.0`。
- `TestBatch11` 新增三段：烹飪剩餘時間減半、作物成熟時間變短、
  挖礦的黃金時間不會誤動農場（域隔離）。
- 另寫一次性掃描腳本比對全部 106 個 signal 與 101 個 connect，
  沒有其他參數數量不符的接線。

### 市集：五種素材擠成一長條
「全賣／賣 10」原本上下堆疊，每張卡片被拉到 230px，五種素材要滑三下才看完。
改成兩顆鍵並排（各 104×64），一頁就能看完全部庫存。

### 戰鬥頁：掃蕩鍵被推出畫面
出戰／掃蕩原本上下堆疊，直屏上掃蕩鍵整個落在底部導覽列後面，
玩家得先捲一下才知道有掃蕩這功能。改成同一列並排（各 50% 寬）。
連帶把鎖住時的文案從「掃蕩鎖定　·　尚未通關任何關卡」縮成「掃蕩 鎖定」——
半寬按鈕塞不下整句，會撐出邊界。

### 部署
- Web 匯出在 Gateway 容器內會被 819 MiB 記憶體上限殺掉（`--export-release`
  與 `--export-pack` 都一樣），改用 exec 背景工作（`background: true`）
  讓它脫離前景記憶體計量即可完成。
- gh-pages `a395e1e`，`index.pck` 10253884 bytes、
  sha256 `33d54dc0c37d8f287242ad5bf895f3cb488ebc5dff581e55b63bae84cafebbfd`，
  線上 curl 比對 MATCH。

### 測試
全套 16 個 suite 全 0 失敗（t1～t10；batch10 56、batch11 72、codex 52、
feedjump 61、mining 76、newmods 247、datalayer 178、round2 0 failures）。

## 第 26 批（2026-12-04）：交接文件結算與優先級定案

### Owner 定案：先做對戰動畫 BattleView
「先執行對戰動畫（BattleView），暫緩金流 IAP、雙人解鎖支線、美工圖檔與 APK 打包。」
已寫進 `HANDOVER.md`「本輪交接」與「下次開工」兩處，避免下次開工又從素材／金流開始。

`scripts/ui/modules/stage/page.gd` 開頭註解原本就寫「動畫重播留給之後的 BattleView」，
所以這是接線位置、不是新頁面：建議 `scripts/ui/shared/BattleView.gd`，
只讀 `BattleSystem` 算好的回合事件重播，播完才進結果摘要。

### 本輪文件補齊
- `HANDOVER.md` 新增「本輪交接（2026-12-04 結算）」：14 項已完成、驗證數字、部署 hash、
  環境踩雷（15 套一次跑會撞 752 MiB、`origin/gh-pages` 需先 fetch）。
- 「待辦規劃：雙人解謎支線」與「下次開工」都標明目前暫緩，排在 BattleView 之後。
- `PROGRESS.md` 的「下一步」改成 owner 定案版本。

### 驗證（本輪重跑，非沿用）
15 個 suite 全 0 失敗：main／stage2／stage3／stage4／devclock／round2 皆 0、
mining 76、newmods 247、datalayer 178、economy 0、tutorial 73、batch10 56、
batch11 72、codex 52、feedjump 61。

> 重跑踩雷：`tools/run_all_tests.sh` 一次 15 套會超過 Gateway 752 MiB 被 kill，
> 連 prepare 的 `cp -r` 都算在內。改成覆蓋已 import 的 `/tmp/ui4` 再單套跑；
> 且**必須清 `app_userdata/<config/name>`**，否則會讀到舊存檔產生假紅燈
> （實例：tutorial 66 pass / 7 fail → 清掉後 73 pass / 0 fail）。

### 部署
main `d6f72a2` 已推送；gh-pages `5270645`，`index.pck` 10256076 bytes、
sha256 `9d4a2b167ef9aefdb5c2901201de363910af6c20d629a7b1acf24a5dfc823581`，線上 MATCH。

## 第 36 批（2026-12-25）：進食演出第一階段（未跑引擎驗證）

> 依 owner 融斷令執行：全程未執行任何 godot 指令／測試／語法檢查（工作區 AGENTS.md 禁止）。
> 只做靜態檢查：tab 縮排 0 處空白縮排、括號平衡與 baseline 相同（CookingSystem 的 −2 是原本就有）。

### 已完成
- [x] `data/recipes.json`：17 道料理補 `color`。按類型分色系（果凍／莓果／烘焙／南瓜／海鮮／盛宴／星辰／快炒／暗黑），同色系內用 8° 色相偏移分開（果凍 158/166、烘焙 70/78）。
- [x] `data/audio.json`：新增 `eat`（0.09s 三角波 300→180Hz）與 `gulp`（0.16s 200→120Hz）兩個合成音效。
- [x] `scripts/ui/SlimeView.gd`：新增 `show_food(color)` / `show_food_burst(color)` / `is_digesting()`，以及 `_draw_food()`。
      - 依 `docs/DIGEST_TREATMENT_SPEC.md`：**只縮小消失、不 alpha 淡出**，色相全程不動，只把亮度往身體拉（`body_L ∓ 0.22`，方向跟隨身體亮度）。
      - 進嘴 0.18s 由 0.55 彈到 1.0（吞入感），之後 1.35s 縮到 0 並下沉。
- [x] `scripts/CookingSystem.gd`：`feed_all()` 回傳新增 `all: true` 與代表色 `color`（第一道有顏色的料理），供 UI 播「一次吞入」特寫。
- [x] `scripts/ui/modules/home/page.gd`：
      - 進食演出**排隊**：`_feed_queue`，前一顆 `is_digesting()` 變 false 才播下一顆（連餵 0.15s/份比演出短，不排會疊三顆在嘴裡）。
      - 一次餵 N 份 → 佇列丟 N 顆（上限 8）；`feed_all` → `show_food_burst()` 特寫，清空佇列。
      - 食物欄標題列加「演出」勾選框（`CheckBox`），取消勾選即清空佇列、不再播特效。
      - 音效節流 `FEED_SFX_MIN_GAP = 0.06s`，避免連餵時音效風暴。

### 已跳過 / 未做
- [ ] 食物「從食物欄飛到嘴邊」的位移演出：需要跨容器座標換算（ScrollContainer 內 → SlimeView），風險高，本輪跳過。
- [ ] 粒子系統（`SparkSystem`）：全專案 0 筆 particle，屬新系統，屬第二階段。
- [ ] 稀有度染色（base_hue + 偏移 + OKLCH 0.8s 插值）：第三階段。
- [ ] 表情泡泡 + 皇冠避讓（+0.82R, −1.32R 動態抬高）：owner 指示先放置。
- [ ] 引擎實跑驗證（截圖／測試）：受工作區規範禁止。

### 修改檔案清單
- `data/recipes.json`
- `data/audio.json`
- `scripts/ui/SlimeView.gd`
- `scripts/CookingSystem.gd`
- `scripts/ui/modules/home/page.gd`
- `PROGRESS.md`

### 下次開工先驗證
1. `SlimeView._draw_food()` 的 `_with_luma()` 用乘法逼近保色相調亮度，深色身體（L<0.45）沒有實測樣本。
2. `home/page.gd` 新增的 `_process` 是否與 hub 的分頁切換衝突（UIPage 本身沒有 `_process`，理論上安全）。
3. 「演出」勾選框目前只存在記憶體、不持久化；若要記住需接 `GameManager` 存檔欄位。

### 未驗證警語
本批**完全沒有跑過 Godot**（依規範）。首次開工請先 `--headless --quit` 確認編譯，再跑既有 suite。

## 第 37 批（2026-12-25）：嘴巴凹洞改版 ＋ 進食動畫修正

> 依融斷令：全程未執行 godot／測試。驗證方式改用 Python 像素重現（與 GDScript 同一套公式）出對照圖。
> `docs/mock/` 外的暫存圖在 `art/out/_mock/`（不進版控）。

### 已完成
- [x] **嘴巴改豆形凹洞**（`SlimeView._draw_mouth()`）
      - 形狀：上緣偏平微彎、下緣圓潤的豆形，用 `p = lerp(3.2, 2.0, u)` 的超橢圓控制；不再是正圓貼紙。
      - 內凹：上方偏暗、下方微亮（`base.darkened(0.30)` → `lightened(0.30)`，`pow(t,1.7)`），配合左上 45° 光源。
      - 描邊：同色系細邊 `base.darkened(0.45)`，寬 `radius×0.010`（身體外框的 1/10 以下）。
      - 濕潤反光：下緣外側白色 22% alpha 扁圓。
      - 口腔基底 `#331F2E`，**無舌頭、無純黑**。
      - 收口：`h < radius×0.075` 時改畫一條 28°–152° 的微笑短弧，不縮成單點。
      - 表情對應開口量：sleepy 0.18／預設 0.55／happy 0.85／excited 1.0。
- [x] **尺寸對齊規格**：`w = radius×0.33`（195px）、`h` 上限 `radius×0.245`（145px）。
      規格上限 200×160 → **通過**，留 5px 給描邊。
- [x] **食物本體改豆形**（`SlimeView._draw_food_blob()`）：同樣的上暗下亮內凹＋同色細描邊＋濕潤反光；收口（digest>0.88）改微笑弧。
- [x] **修掉「食物往上飄」的錯誤**：原 `rise = -0.09R` 會讓食物被嘴巴蓋住，玩家只看到「食物消失」看不到「消化」。改成 `sink = +0.18R` 往下沉，才會讀成進肚子。
- [x] **光子碎屑範圍收斂**：只在 `0.45 < digest < 0.88` 出現（原本會跟微笑收尾打架）。
- [x] **一鍵餵食匯聚**（`_draw_food_burst_blobs()`）：5 顆從 `-PI/2 ± 0.62` 扇形外圍往嘴邊收，`ease_k = 1-(1-converge)^3`，收斂完成（converge≥1）才合成一顆。

### 驗證（Python 重現，非引擎）
- 嘴巴四段開口量 + 食物在內，對照圖確認：不再是貼紙圓、上暗下亮有凹陷感、閉合是微笑弧。
- 吞嚥六格序列：食物從身體下緣飛入嘴洞 → 在洞內短暫停留 → 下沉縮小 → 消失。
- 像素尺寸：195×145（規格 ≤200×160）。

### 已跳過（依 owner 指示）
- [ ] 表情泡泡 + 皇冠避讓（+0.82R / −1.32R 動態抬高）
- [ ] 引擎實跑驗證（截圖／headless 測試）

### 未做（剩餘）
- [ ] 稀有度染色（`base_hue + 偏移` + OKLCH 0.8s 插值）：尚未動工。
- [ ] `SparkSystem` 抽成共用系統（目前碎屑寫在 `SlimeView`）。

### 修改檔案（本批）
- `scripts/ui/SlimeView.gd`

### 待確認的規格落差
owner 規格寫「上唇固定 y = 472、bbox 中心 (512,512)」，但本專案是用 `SlimeView._draw()` 的
`center = (size.x*0.5, size.y*0.58)` ＋ `radius = min(w,h)*0.30*body_scale` 現算的（實測身體 bbox 中心在 y≈554）。
嘴巴目前鎖在 `origin.y + radius×0.24`，是**跟著身體動**而不是固定像素。
若之後真的要對齊 472 這條絕對基準線，需要改成貼圖流程，屆時再談。

## 第 38 批（2026-12-25）：隱藏體內食物、改做咀嚼與進食粒子

> 依融斷令：未執行 godot／測試。驗證改用 Python 像素重現出 6 格對照圖。

### 已完成
- [x] **體內食物動畫暫時關閉**：新增 `const SHOW_FOOD_IN_BODY: bool = false`。
      `_draw_food()` 的程式碼完全保留、沒有刪，`_draw()` 只依這個常數決定要不要呼叫。
      之後要把食物畫回體內 → 改這一個常數即可，不用重寫。
- [x] **咀嚼演出**：`_chew_curve()` = `0.5 + 0.5*cos(TAU*3*kk)`，
      尾巴 18% 收口（`kk = min(k/0.82, 1)`）。開口量改寫成 `0.12 + chew*0.88`
      —— 不再疊加在表情基礎值上，否則曲線最小值會停在半開，看不出「咬」。
- [x] **進食粒子**：`_spawn_eat_sparks()` / `_advance_eat_sparks()` / `_draw_eat_sparks()`
      - 12 顆（一鍵餵食 ×2 力量 → 24 顆），從嘴緣 `stagger 1.18–1.62` 出發。
        **startger 必須 ≥1.15**：嘴巴是實心深色洞，粒子若從洞內出生會整片蓋住嘴巴，
        讀成「嘴裡冒泡」而不是「噴出碎屑」。
      - 角度 `-2.90 … -0.24 rad`（上半圈再多一點），避免全擠成一條弧帶。
      - 切線速度 `±130 * power`：純徑向會讓粒子沿嘴緣排成整齊弧線，像「嘴巴發光」。
      - 三層繪製：外圈淡光暈 34% → 主體 → 白色亮芯 85%，單層圓在淺色身體上會糊掉。
      - 半徑以身體半徑為基準（`0.042–0.085 × radius`），不是固定像素，
        才不會在大史萊姆身上變成芝麻。
- [x] API 不變：`show_food()` / `show_food_burst()` / `is_digesting()` 對外行為一致，
      `home/page.gd` 的排隊邏輯不必改。`is_digesting()` 現在看 `_chew_t`（咀嚼是否還在跑）。

### 驗證
6 格咀嚼序列（Python 重現）：嘴巴 0.12→1.0 開合 3 次，粒子從嘴緣往外散開淡出。

### 已跳過
- [ ] 表情泡泡 + 皇冠避讓（owner 指示）
- [ ] 引擎實跑驗證

### 修改檔案
- `scripts/ui/SlimeView.gd`
- `PROGRESS.md`

### 已知未做
- `_eat_sparks` 是 `Array[Dictionary]`，每幀重建陣列。粒子上限 24 顆，量級可接受；
  若未來要跟其他系統共用，才需要抽 `SparkSystem`。
- 食物在體內消失後，身體沒有任何「消化中」的殘留提示。這是 owner 目前要的狀態。

## 第 38 批 ✅ 型變捕食動作（2026-12-25）
- 規格：`docs/PLAN_deform_v1.md`（v1.1，owner 11:52 定案施工）
- `SlimeView` 新增 Act 狀態機：ABSORB／TENTACLE／POUNCE／CRAWL／FLEE，全部走 `_deform_scale` + `_deform_offset`，結束一律 `_reset_act()` 不留殘值
- 捕食決策：貼身→嘴吸、臂展(1.2W)→觸手／撲食**隨機各半**、更遠→先爬到位再隨機收尾
- 場上食物：`drop_food()` / `_draw_drops()`，任意位置、稀有度只影響大小與排序權重（不硬插隊）
- 暴風吸入：≥12 個且 5 秒未下降 → 半徑 2.5W 一次吸光（owner 選 A）
- 軟牆：`set_field()` + `_clamp_offset()`，撞牆阻尼壓扁，畫面邊界可往上彈
- 亂跑：連點三下觸發，5 段隨機方向、1.6 倍速，**不可被點擊打斷**
- 觸手：獨立繪製在身體下方，根部 alpha 漸層收掉（解決半透明身體透出問題）
- `home/page.gd`：餵食改成丟進場上（不再排隊直接咀嚼），連點偵測接管點擊
- 未驗證：尚未在本機跑 Godot（本輪未執行引擎），只做括號/縮排靜態檢查
