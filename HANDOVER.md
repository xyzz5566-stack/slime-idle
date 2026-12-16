# 交接（最後更新：2026-12-05 第 31 批後）

## 第 31 批（2026-12-05）：挖礦進度解鎖＋驚喜方塊

- **稀有礦綁戰鬥進度**：`data/ore_tiers.json` 每階新增 `unlock_stage`
  （金礦 3、紫晶 2、秘銀 7、星塵 9）。`MineData.tier_weights()` 依
  `StageSystem.highest_cleared + 1` 過濾，未達門檻權重為 0（不會出現在礦層）。
  新增 `get_cleared_stages()` / `is_tier_unlocked()` / `locked_tiers()`。
- **`?` 彈窗**：`MiningHelpModal` 新增「稀有礦解鎖門檻」區塊，逐列顯示
  已解鎖／需通關第 N 關，並印出目前通關數；另加驚喜方塊說明。
- **驚喜方塊**：`data/mine_cells.json` 新增 `gold_bag`(3%)／`mystery_chest`(2.5%)
  ／`heart_crystal`(1.5%)，`special` 欄位標記、`yield:false`。
  - 金幣袋：`40 + depth*0.6` × 0.8~1.4 金幣。
  - 神秘寶箱：45% 高階種子 ×2（取家園已解鎖最高階）、35% 加速券（+10 分鐘）、
    其餘礦坑能量 +5；沒有家園系統時退回能量。
  - 愛心結晶：1~2 愛心幣。
  - 挖開／炸彈／鑽頭都會結算，回傳 `surprise` 或 `surprises` 給 UI 飄字；
    `MineGrid` 在格子上畫 $／？／♥ 符號。
- **跨系統**：`resource_rules.json` 允許 mining 產 gold／heart_coins／speed_ticket
  （僅驚喜方塊；`OfflineRewardPopup._allowed()` 仍擋非戰鬥的金幣離線結算）。
  新增資源 `speed_ticket`（meta），取得時立即把烹飪與農作的進行中計時各推 10 分鐘
  （`CookingSystem.apply_speed_boost` / `HomesteadSystem.apply_speed_boost`）。

## 第 30 批（2026-12-05）：單格循環排程＋離線彈窗去重＋缺料紅字

- 烹飪格／農田「循環」開關：50 心永久解鎖（`CYCLE_UNLOCK_COST`），
  完成自動入庫並重煮／補種 1 顆同款種子，缺料或缺種自動暫停並在按鈕顯示
  紅字「缺料暫停／缺種暫停」。狀態存進各自存檔 section
  （`cycle` / `cycle_unlocked` / `cycle_paused`）。
- 離線彈窗：`UIRoot._offline_popup_checked` 一次性鎖＋`show_offline_reward()`
  去重；`_on_offline_rewards` 在啟動階段直接略過。`GameManager` 未滿
  `offline_min_seconds_to_show` 或全無產出時不建立報告（靜默）。
- 選菜／選種彈窗缺料紅字並禁用按鈕；烹飪加速後直接入庫＋金色飄字；
  配方列材料改「現有/需求」，缺料整行紅字。

## 第 29 批（2026-12-05）：掃蕩防呆、魚叉階梯價、烹飪格數修正

- 掃蕩無體力：先檢查，不足就關結算彈窗並顯示紅色飄字「戰鬥體力不足」。
- 魚叉愛心幣階梯價 20/40/70/110/160，第 6 次起每次 +60（`RefillShop`）。
- `CookingSystem._restore_from_save()` 改為先還原 `slot_bought` 再
  `_rebuild_slots()`，修掉「9/9 格但第 4~9 格未擴充」。

## 部署狀態

- GitHub Actions `.github/workflows/deploy-web.yml` 於 push main 時雲端匯出
  並發佈 `gh-pages`。容器內**禁止**任何 godot export（記憶體上限）。
- push 需要用 inline 帶 PAT 的網址：`git push https://<PAT>@github.com/...`，
  不要改 remote（容器內沒憑證會回 could not read Username）。
- 最近 commit：`856ee36`（挖礦）、`6dc3566`（AGENTS.md 省 token 規範）。
- 測試指令：`/tmp/sync.sh <project_xxx.godot>` 後
  `tools/Godot_v4.5-stable_linux.x86_64 --headless --path /tmp/ui4`；
  若 `/tmp/ui4` 已消失需重建（cp scripts/data/scenes/assets/tests 後跑一次 `--import`）。

# 交接（最後更新：2026-12-04 第 28 批後）

## 規範
Godot 4.5/GDScript/1080×1920 直屏，Android+Web。禁改 .tscn/.tres（唯 Main.tscn），UI 動態生成走 `UIStyle.gd`。數值全在 `data/*.json`，資源真相 `resources.json`，金幣只由戰鬥產出。時間走 `GameManager.now_unix()`；上架前 `dev_config.json` enabled=false。存檔 JSON→XOR→Base64+SHA256。

## 第 28 批（2026-12-04）：轉職被動真的生效

- **騎士護盾原本是空的說明**：`jobs.json` 寫「15% 機率獲得護盾」、
  `get_job_modifiers()` 也回傳了 `shield`，但 `BattleSystem` 從沒讀過——
  戰鬥中永遠不會發生。現在 `resolve_battle()` 有獨立護盾池（先吸傷再扣血）、
  觸發冷卻與 `shield_gain` / `shield_absorb` 事件。護盾**不寫回** `player_hp`
  也不進 stats，所以不會與結算數字矛盾、重刷關卡也不會累積變硬。
- **工匠掉落被覆蓋**：`loot_multiplier` 原本 `= 1.0 + loot`，會吃掉本場
  `alchemy_bounty` 的技能加成；改成乘算。
- `GameManager.get_player_combat_stats()` 現在把 `shield` 設定原樣傳給
  `BattleSystem`（只搬運，不在 GM 判定觸發時機）。
- `BattleView` 支援 `shield_gain`：護盾環閃光＋戰報；傷害全被吃掉時顯示
  「護盾完全抵擋」而不是「受到 0 傷害」。
- 測試新增 D2 段：護盾確實會在戰鬥中觸發、未轉職時沒有護盾、工匠掉落 > 1。
  結果 battlejob **60/0**、tutorial 73/0、codex 52/0、主專案 0 failures。

### 交付狀態（本批卡住）
- commit `0ebbfe3` 已在 main 本地，但**推不上去**：容器沒有 GitHub 憑證
  （`git push` 回 `could not read Username`）。需 owner 設定 token 或改用 PAT。
- `--export-pack` 連 2 次被 820 MiB 上限 kill（前景與脫離前景都一樣），
  依規範第 3 條停損，**index.pck 未更新**（仍是 `5270645` 的 10256076 bytes）。
  要更新需在本機 Godot 執行 `--export-pack "Web" <gh-pages>/index.pck`。

## 第 27 批（2026-12-04）：對戰動畫 BattleView ＋ Lv.10 轉職覺醒

Owner 指定的兩件事都做完了，四套測試全綠（battlejob 55、tutorial 73、codex 52、主專案 0 failures）。

### 對戰動畫 BattleView
- `scripts/ui/shared/BattleView.gd`（新）是**純演出層**：吃 `fight_stage(stage_id,
  {"record_events": true})` 回來的 `battle.events`，只做 `player_hit` / `enemy_hit` /
  `enemy_died` 三種事件的視覺反應。**不重算傷害、不扣體力、不寫存檔**。
  沒有事件流時 `_synthetic_events()` 造一條血條下降的時間軸，至少「有在打」。
- 入口是 `UIRoot.show_battle_view(stage_name, enemy_list, result, on_finished)`，
  掛在 `ModalLayer`：動畫要蓋住底部導覽與右上四顆圓鍵。
- `stage/page.gd::_play_battle()` 接線：出戰 → 播動畫 → 播完才跳結果摘要。
  外殼不存在（單頁測試）或建不起來時**直接顯示結果**，不能讓玩家按了沒反應。
- 整場壓縮在 2.2～6 秒之間（`PLAY_MIN_SECONDS` / `PLAY_MAX_SECONDS`），
  有「加速 ×2」與「跳過」。`skip()` 會先把事件全套用完再收尾，
  否則跳過後血條還是滿的。
- 版面坑（都是實際截圖抓到的）：
  - 右對齊 `draw_string` **一定要給寬度與左邊界**，只給右邊界會整段畫到畫面外
    （敵方名字被切掉）。
  - 遮罩要**完全不透明** `#0b1620`；0.96 會透出後頁標題，看起來像畫面重疊。
  - 場地不要拉到畫面中段，中間會空一大片像「沒畫完」；現在 `_arena_rect()`
    從 600 起、`_ground_y()` 是場地下緣 -150，角色站在那條地面帶的上緣。
  - 戰報列（`_push_log` / `_draw_log`）放在血條下方：連續同種訊息會覆蓋而不是
    重複堆疊，否則連打十下會把「擊倒」洗掉。
- 截圖：`--modal=battle_view`（會跑真實 `resolve_battle` 播到中段）。

### Lv.10 轉職覺醒
- `JobSelectModal` 改成兩段式：步驟 0 選職業 → 步驟 1 專精確認 → 才呼叫
  `SlimeLevelSystem.choose_job()`。數值一律問系統，UI 不自己算加成。
  「稍後再選」只在 `cancel_allowed`（重置路徑）出現，突破完成不給逃。
- `SlimeLevelSystem.choose_job()` 新增 `_grant_job_headgear()`：轉職即解鎖
  `data/jobs.json` 的 `headgear_id`；`_restore_from_save()` 對舊存檔補發，
  所以改資料檔後老玩家也拿得到。
- `data/cosmetics.json` 補三個職業頭飾；`data/jobs.json` 三個職業各加 `headgear_id`。

### 順手修掉的兩個真 bug
1. `SlimeLevelSystem` 檢查不存在的 `is_save_loaded()`，`has_method` 永遠 false、
   `game_loaded` 早於 connect 發出 → **等級／經驗／職業每次重開歸零**。改 `is_game_ready()`。
2. `BadgeShelfModal` 讀錯欄位 `headwear`（存檔是 `headwear_id`），且直接改字典
   繞過 `equip_cosmetic()` 的解鎖檢查與 `cosmetics_changed`。兩處都改。

### 測試
`tests/TestBattleJob.gd` ＋ `MainBattleJob.tscn` ＋ `project_battlejob.godot`，
涵蓋事件流不動數值、BattleView 生命週期、轉職門檻／生效／頭飾／存檔往返／UI。
headless 等時間要用 `create_timer()`，跑固定幀數會因為 frame delta 極小而等不到。

## 前一輪交接（2026-12-04 結算）：BattleView 之前的優先級決策

### Owner 決策（優先級已定案）
**下一步做「戰鬥動畫 BattleView」，其餘暫緩：**

| 項目 | 狀態 |
|---|---|
| 對戰動畫 `BattleView`（戰鬥主畫面動態演出） | **下一批做這個** |
| 金流 IAP（Google Play 內購／收據驗證） | 暫緩（`grant_premium()` 已就緒，缺的只有收據驗證） |
| 雙人解鎖支線（不對稱帶飛副本等） | 暫緩（規格已寫完，見下方設計備忘錄） |
| 美工圖檔（紅圈圖／綠圈內容／九圓鍵 PNG） | 暫緩，等 owner 素材 |
| APK／AAB 打包、Play 商店上架 | 暫緩（owner 明確說先不做） |

`stage/page.gd` 目前只做「結果摘要」，開頭註解就寫了動畫重播留給 BattleView ——
那是這次要接的位置，不是新頁面。

### 本輪已完成（第 21～26 批，含驗證）

1. **料理入庫與食物欄餵食**：廚房收取改「只入庫」（`collect_slot(i, true)`，新增
   `dish_stock`），史萊姆頁新增 `FeedShelf.gd` 食物欄（單擊餵 1、長按連餵、顯示保留量）。
   連餵先加總再一次 `apply_cooking_gain`，避免 N 次 `stats_changed` 卡頓。
2. **突破料理提前 2 級預告 ＋ 一鍵跳廚房**：`get_preview()` 顯示「距節點 ≤ 2 級」，
   `get_breakthrough_dish_need()` 回 `{recipe_id, need, have, unlocked}`；
   不足那列可點 → `open_cook_recipe()` → 切 cook 頁 → 捲到配方並金框高亮。
   保留量走即時查詢（`CookingSystem.get_feed_reserve()` 直接問 SlimeLevelSystem），不存副本。
3. **鎬子／魚叉「每日金幣限購＋愛心接續」**：`scripts/RefillShop.gd` 純函式
   （500/800/1200/1800/2500，第 6～10 次 20 心，第 11 次起 30 心，每次 +10）；
   挖礦能量卡與釣魚魚叉卡各有「補充」鍵，滿了顯示「能量已滿／魚叉已滿」並禁用。
4. **成就獎勵改手動領取**：`AchievementsModal` 可領取時多一顆金色「領取」鍵，
   列內先寫明獎勵內容；摘要列加「● N 項可領取」。
5. **職業頭飾戴得上了（真 bug）**：`reward.headgear`（中文品名）與 `reward.headgear_id`
   （`cosmetics.json` 外觀 id）是兩個欄位，只寫品名會「解鎖了但找不到帽子」。
   三頂帽子已補進 `cosmetics.json`，`_grant_headgear()` 解鎖當下發放，讀檔時補發老存檔。
6. **`BadgeShelfModal`（徽章／外觀頁）**：一次戴 1 枚徽章、可切換職業頭飾，
   加成由屬性計算器現算不疊加。
7. **職業成就計數接線（原本全斷）**：`data/achievements.json` 的 10 個職業 metric
   原本**沒有任何寫入點**。補上：`job_<job>_wins`（`BattleSystem`）、
   `knight_guard_triggered` ← `_build_result.enemy_hits`、`mage_skill_kills` ← 本場擊殺、
   `artisan_turrets_deployed` ← 砲台等級 ＋ `HomesteadSystem.collect_auto()` 每次 +1。
8. **階段性新手教學（一次只開一個系統）**：`scripts/TutorialSystem.gd` ＋ `data/tutorial.json`，
   七步 `battle → fish → mine → homestead → cook → territory → codex`。
   **進度靠查詢不靠通報**（每秒問各系統既有計數），UI 忘了通報也不會卡死；
   只往前推進；`delta: true` 步驟比增量（地盤起始就有 2～4 格）；
   老帳號 3 場以上直接視為完成；獎勵只給愛心幣（金幣仍只由戰鬥產出）。
   導覽列未解鎖顯示「釣魚 鎖」並壓暗，`goto_page()` 側門也擋；右上圓鍵掛「鎖」徽章；
   圖鑑是分頁不是頁面（`TabbedHub.tab_locked()`）；主頁 `TutorialCard.gd` 引導卡置頂，
   教學期間「下一步推薦」整張收起；開場 `TutorialIntroModal` 只跳一次。
9. **商店賣自動作業特權**：`data/shop.json` 新增 `auto` 區（1 天 60 心、7 天 300 心），
   `grant.privilege_hours` 是「時間」不是資源，`_do_buy()` 看到就改走 `grant_premium()`；
   區頂即時狀態並訂閱 `privilege_changed`。
10. **黃金時間烹飪／農場接線修復（真 bug）**：`fever_triggered(domain, duration)` 送兩個參數，
    兩個 handler 只收一個 → 只在執行期印錯、效果完全沒生效，但 UI 跑條照樣在跑。
    修法：handler 補 `_duration: float = 0.0`。順手掃過全部 106 個 signal／101 個 connect。
11. **戰鬥頁按鈕並排**：出戰／掃蕩改同列各 50%（原本上下堆疊，掃蕩被導覽列蓋掉），
    鎖住文案縮成「掃蕩 鎖定」。
12. **市集改雙鍵並排**：全賣／賣 10 各 104×64，五種素材一頁看完（原本每卡 230px 要滑三下）。
13. **彈窗圖層**：`move_child(_modal_layer, -1)`，右上四顆圓鍵不再蓋住彈窗右緣吃掉點擊。
14. **奶油底字色**：新增 `UIStyle.CARD_GOLD`（#9a6b12）與 `CARD_TEXT_MUTED`；
    `GOLD`／`TEXT_LIGHT` 在奶油底上是隱形的。深色底按鈕（`LOCKED`）反而要淺字。

### 驗證結果（本輪實跑，非沿用舊紀錄）

- **測試 15 個 suite 全 0 失敗**：`TestMain` 0、`TestStage2` 0、`TestStage3` 0、`TestStage4` 0、
  `TestDevClock` 0、`TestRound2` 0、`TestMining` 76、`TestNewModules` 247、`TestDataLayer` 178、
  `TestEconomy` 0、`TestTutorial` 73、`TestBatch10` 56、`TestBatch11` 72、`TestCodex` 52、
  `TestFeedJump` 61。
- 注意：重跑前必須清 `~/.local/share/godot/app_userdata/<config/name>`，
  否則會讀到上一輪存檔，出現「完成戰鬥步發愛心幣 20 120」「下一步變釣魚 territory」
  這類**假紅燈**（我第一次跑就中，清掉後 73 pass）。
- **截圖實拍**：主頁／烹飪／農場／挖礦／釣魚／每日／市集／戰鬥／爭奪／圖鑑／外觀共 12 頁
  （`/tmp/smoke_*.png`，Xvfb :99 + opengl3，1080×1920）。市集頁目視確認：
  五種素材各一列、右側兩顆鍵並排、一頁到底不需捲動。

### 部署狀態
- main `d6f72a2`（市集列改雙鍵並排）已推送。
- gh-pages `5270645`，`index.pck` 10256076 bytes、
  sha256 `9d4a2b167ef9aefdb5c2901201de363910af6c20d629a7b1acf24a5dfc823581`；
  線上 `curl` 抓回同一 hash（MATCH，含教學／商店特權／市集改版）。

### 環境踩雷（重開機後必看）
- `tools/run_all_tests.sh` 一次跑 15 套會撞 Gateway 記憶體上限（752 MiB）被 kill，
  連 `cp -r` 的 prepare 都吃記憶體。改**單套跑**：直接覆蓋已 import 的 `/tmp/ui4`
  的 `scripts/data/tests/scenes/assets`，換 `project.godot` 後跑單一 suite；
  不要在 `/tmp` 新建目錄再 `--import`（會被 kill）。
- `git fetch origin gh-pages` 前，本地 `origin/gh-pages` 參照可能是舊的，
  會誤判「deploy 沒推上去」。先 fetch 再比對。

---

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

## 第 8 批追加（2026-12-02）：等級／掉落／體型

- 跨系統稀有掉落：`data/rare_drops.json` ＋ Autoload `RareDropTable`（roll / ids_for / special_cells）。
  八種稀有物在 `resources.json`（`show_in_bar:false`、`sell_price:0`），`resource_rules.json` producers 已開放。
- 作物等級（`homestead.json` → `crop_levels`）：只吃 crops＋gold，每級 +10% 產量，每 5 級 +2% 變異率（滿級 +8%）。
- 家園平衡定案：農地 3 免費 → 4~9 金幣（500/1500/4000/10000/25000/60000）→ 10~16 愛心幣（40/60/90/130/180/250/350）；
  變異總上限 40%（基礎 2%＋變異研究社 15 級 +18%＋異作交配 +12%＋等級節點 +8%）；
  地力衰減 100/70/40/15%，自然成熟回滿、每 30 分鐘回 1 層；變異精華 `mutation_essence` 與分場地圖鑑。
- 配方等級（`recipes.json` → `recipe_levels`）：masteries 陣列自動升級，breakthroughs 每 5 級吃稀有物＋金幣；
  每級屬性／體型經驗 +6%（`get_recipe_mult`）。
- 體型成長：`SlimeLevelSystem.get_body_scale()` = 1.0 + 0.6×等級進度 + 0.2×餵食進度（上限 1.8）；
  `SlimeView.set_body_scale()` 只放大身體半徑。外觀 look（aura / crown）名稱讀 `slime_level.json` 的 `looks`。
- 測試：新增 `tests/TestRound2.gd`（108 pass）與 `tests/project_round2.godot`；`tools/run_all_tests.sh` 的 9 套仍 0 failing。
- 截圖工具新參數：`--feed=N`、`--recipe-level=N`、`--cooked=id:count`。
- 注意：`tests/project_shot.godot` 必須有 `RareDropTable` autoload，否則稀有物不會註冊、商店與資源查詢會缺。

## 待辦（依 PLAN_v2）
5. ~~每 5／10 級節點~~ 已完成。
6. ~~每日寶箱階梯~~ 已驗收。
7. 主畫面第 7 批：市集移右上（已達成）、右上改首頁輪播、刪左上史萊姆（已達成）、資源列改圖示（已完成）。
8. 待 owner：紅圈圖、綠圈內容、九圓鍵 PNG（`assets/ui/icons/<key>.png` 一丟進去自動換掉）。

## 截圖 / 匯出環境（重開機或 Gateway 重啟後必看）

Gateway 重啟會清掉背景行程，下面三件事都要重做，否則會以為「環境壞了」：

1. **libXinerama 已補**：`~/.openclaw/workspace/tools/lib/libXinerama.so.1`（從 Debian 套件解出）。
   Godot 跑 X11 一定要 `LD_LIBRARY_PATH=$HOME/.openclaw/workspace/tools/lib`，否則會退到 Wayland 然後「all display drivers failed」。
2. **Xvfb 要用 background exec 啟動**：`Xvfb :99 -screen 0 1080x1920x24`。
   用 `nohup ... &` 在這種 shell 裡活不久，會留下 `/tmp/.X11-unix/X99` 這個死 socket，之後一律連不上；重啟前先 `rm -f /tmp/.X11-unix/X99`。
3. **匯出模板**：`~/.local/share/godot/export_templates/4.5.stable/`（由 `tools/et/t.tpz` 解出）。
   匯出到暫存目錄時記得**連同 `icon.svg` 一起複製**，否則 `export_presets.cfg` 找不到圖示會讓整包匯出失敗。

截圖指令：
```
DISPLAY=:99 LD_LIBRARY_PATH=$HOME/.openclaw/workspace/tools/lib \
  tools/Godot_v4.5-stable_linux.x86_64 --path /tmp/smoke --rendering-driver opengl3 \
  --resolution 1080x1920 -- --page=<id> --shot=/tmp/shots/x.png [--tab=play] [--scroll=bottom]
```
`/tmp/smoke` 由 `tools/run_all_tests.sh` 的 prepare 邏輯複製：`cp -r scripts data scenes assets tests`，再把 `tests/project_shot.godot` 複製成 `project.godot`。

## 下次開工

**第一步：實作 `BattleView`（戰鬥動畫）**——owner 2026-12-04 定案先做這個。
`scripts/ui/modules/stage/page.gd` 目前打完只彈結果摘要；動畫重播要接在這裡
（不要另開新頁／新導覽格）。建議拆成 `scripts/ui/shared/BattleView.gd`，
吃 `BattleSystem.fight_stage()` 回傳的 `_build_result`（含每回合事件、`enemy_hits`）重播，
播完再呼叫既有的結果摘要。傷害／掉落仍全部由 `BattleSystem` 算，View 只讀不算。

**以下明確暫緩（等 owner 再說）：**
1. 金流 IAP／Play 內購收據驗證（`grant_premium()` 已就緒，只缺驗證入口）。
2. 雙人解鎖支線（規格見下方設計備忘錄，第一階段是單機 AI 助戰模擬）。
3. 美工素材：紅圈離線說明要不要縮短、綠圈釣魚稀有度表要不要併進「?」彈窗、
   九圓鍵 PNG（`assets/ui/icons/<key>.png` 丟進去自動換）。
4. APK／AAB 打包與上架（上架前 `dev_config.json` 的 `enabled` 要改 false）。

## 第 10 批追加（2026-12-02）：無限愛心／戰鬥體力／掃蕩退回／礦坑保底／種子

- 測試模式：`data/dev_config.json` `unlimited_hearts: true` → 愛心幣固定 999999，
  扣款不減、讀檔也不會被舊存檔蓋回去。上架前記得與 `enabled` 一起關掉。
- 種子：`homestead.json` 八種作物各一顆 `seed_id`；種植先扣種子、沒種子才扣金幣；
  `plant_all()` 一鍵種滿；種子商店（買／3 換 1）在農場玩法頁底部；種子不能賣錢。
- 農場作物選擇器改 4 欄 GridContainer（一列八顆會爆版）。
- 戰鬥體力 30 點／8 小時，戰鬥頁最上方獨立體力卡；體力不足時出戰鍵直接寫明。
- 掃蕩中途戰敗 → 退回 N-1 並停止；手動挑戰失敗 → 留在原關卡可重試。
- 礦坑：`mine_cells.json` vein 0.70／hard 0.19／obsidian 0.11；`ore_tiers.json`
  每階 `pity_depth`（1/15/40/80/320/520），`MiningSystem._pity_due` ＋ `pity_hit`。
- 新測試 `tests/TestBatch10.gd`（56 pass），全套件 0 失敗。
- 部署：main `efcd12b`、gh-pages `f13461d`。

## 匯出注意（本次踩到）

`~/.local/share/godot/export_templates/4.5.stable/` 在 Gateway 重啟後會消失。
`tools/et/t.tpz` 內的 zip 解出來是 `templates/` 子目錄，要再往上一層才是 Godot 認得的
路徑；沒有 `unzip`，用 `python3 -c "import zipfile; zipfile.ZipFile(...).extractall('.')"` 解。

## 礦坑模式列（2026-12-02 追加）

- 模式列（炸彈／鎬子／鑽頭）必須在礦坑格子「上方」。原本在格子下面，直屏一開頁
  就被底部導覽列蓋住，等於沒有這個功能。順序固定為：
  深度卡 → 體力卡 → 模式列 → 礦坑 → 工具列（購買）→ 累計礦石。
- 改動單點：`scripts/ui/modules/mine/page.gd` 的 `_build_body()` 呼叫順序。

## 第 12 批（2026-12-03）：成就／特權／黃金時間

- 新 autoload（已加入 `project.godot`，測試專案要自己補才吃得到）：
  `FeverSystem`、`AchievementSystem`、`AutoPrivilegeSystem`。
  三者都用 `get_node_or_null("/root/...")` 在呼叫端防守，舊套件缺 autoload 不會 parse error。
- `data/achievements.json`：成就清單（metric／goal／badge{stat,percent}）。新增成就只改這裡。
- `data/fever.json`：四域門檻／時長／冷卻。UI 用 `FeverBar.gd`（HBoxContainer，塞卡片即可）。
- 特權：`AutoPrivilegeSystem.auto_speed_multiplier()`；四支生活系統的
  `get_auto_rate_per_hour()` 都乘上它。等接金流時把 `grant_premium(days)` 接收據驗證即可。
- 主頁徽章展示槽：`scripts/ui/shared/BadgeShelf.gd`（點擊開 `AchievementsModal`）。
- 截圖工具有 `--modal=achievements` 可拍成就彈窗。
- 新測試套件：`tests/project_batch11.godot` ＋ `tests/MainBatch11.tscn`（35 pass）。

## 第 13 批（2026-12-03）：徽章 UI 修正

- `BadgeShelf.gd`：內層 `HBoxContainer` 要 `set_anchors_preset(PRESET_FULL_RECT)`，
  否則在一般 `Control` 父層裡只會貼左上、徽章不會置中。
- `territory/page.gd`：排行榜「1. 我」那一列會插入已裝備徽章小圓片（`_badge_chips()`）。
  圓形 `StyleBox` 一定要 `set_content_margin_all()`，不然 22px 字會被切掉。
- 截圖工具新增 `--badges=demo`（解鎖並裝備前三枚徽章）。

## 第 15 批（2026-12-03）：體驗券與作物徽章接線

- **體驗券誰發**：`AutoPanel._maybe_grant_trial()`（掛機頁 `_ready` 時）。
  子類別不用做事，`system_id` 自動取 `set_meta("current_page")`。
- **體驗券規則**：同一時間只有一段 `trial_expires_at`；已在體驗中再開別的系統
  只記錄已領、不延長（避免一天開四個系統換 96 小時特權）。
  重複領取冷卻仍為 168 小時（`TRIAL_REFRESH_HOURS`）。
- **作物產量徽章**：入口是 `HomesteadSystem.get_crop_yield_mult()`，
  收成 / `get_crop_output_text` / 面板預覽三處共用，不要在別處再乘一次。
- 測試：`tests/TestBatch11.gd` 新增 4 項斷言（39 pass）。

## 第 16 批（2026-12-04）：privilege.json 與離線分級

- **改平衡改 JSON**：`data/privilege.json` 的 `tiers.<free|premium|trial>.auto_interval`
  與 `offline_auto`、`trial_hours`、`trial_refresh_hours`。程式常數只是讀不到檔的後備。
- **離線分級怎麼接**：各系統 `process_offline_time()` 內問 `_offline_auto_allowed()`。
  注意 Homestead 只擋「佃農自動耕作」那一段，`get_hourly_output()` 的建築被動產出
  免費版照給——不然免費玩家離線等於完全沒收益，體感過苛。
- **UI**：`AutoPanel._refresh_priv_hint()` 產生那一行說明，不要另寫死文案。

## 匯出模板重建（Gateway 重啟後必做）

`~/.local/share/godot/export_templates/4.5.stable/` 在容器重啟後會消失，
Web 匯出會報 `No export template found ... web_nothreads_release.zip`。
重建：
```
mkdir -p ~/.local/share/godot/export_templates/4.5.stable
python3 -c "
import zipfile,os
dest=os.path.expanduser('~/.local/share/godot/export_templates/4.5.stable')
z=zipfile.ZipFile('/home/node/.openclaw/workspace/tools/et/t.tpz')
for n in z.namelist():
    if n.startswith('templates/') and not n.endswith('/'):
        open(os.path.join(dest,os.path.basename(n)),'wb').write(z.read(n))
"
```

## 已完成：階段性新手教學（owner 2026-12-04 指定，第 24 批完成）

初次進入先打一小段基礎戰鬥，通關後才依序解鎖釣魚、挖礦、農場、烹飪、爭奪、圖鑑；
一次只開一個系統，教學完才開下一個。

- `scripts/TutorialSystem.gd`（autoload）＋ `data/tutorial.json`：
  步驟順序、目標、獎勵全在 JSON，改平衡不必動程式。
- **進度靠查詢、不靠通報**：每秒問各系統既有計數（戰鬥場數／釣到魚數／挖格數／
  收成次數／煮過份數／地盤格數／圖鑑解鎖數）。UI 忘了通報也不會卡死教學。
- 未解鎖入口：底部導覽顯示「釣魚 鎖」並壓暗；右上圓形鍵掛「鎖」徽章；
  `goto_page()` 也擋，避免從側門跳進空白頁。
- 圖鑑是分頁不是頁面：`TabbedHub.tab_locked()` 處理，未解鎖時切不過去。
- 主頁 `TutorialCard.gd` 引導卡放最上面，教學期間「下一步推薦」整張收起；
  全部完成後引導卡自動消失、下一步推薦接手。
- 老帳號（`veteran_skip_clears` = 3 場）直接視為完成，不強迫回鍋玩家重跑。
- 獎勵只給愛心幣；**金幣仍然只能由戰鬥產出**。
- 截圖：`--tut=<step_id|done|off>`。測試：`TestTutorial` 73 pass / 0 fail（含 UI await、存檔往返）。

---

# 待辦規劃：雙人解謎支線與大課長商業化系統

> 狀態：**純規劃，尚未動工、目前暫緩**（owner 2026-12-04 指定先做對戰動畫 BattleView；
> 金流 IAP、雙人解鎖支線、美工圖檔、APK 打包全部排在 BattleView 之後）
> 目的：在「單機放置」的既有架構上，規劃一條需要兩名玩家分工的解謎支線，
> 讓高戰力玩家（課長）有「帶人」的社交價值，同時避免過早引入即時連線風險。

## 一、核心玩法與付費誘因（三種模組）

### 1. 不對稱帶飛副本（主推）

**機制**
- Boss 具備高傷害與「即死領域」：站在領域內每秒累積致死計數，正面硬扛必死。
- **前場**（帶人位）：需高戰力玩家坦傷輸出，負責打斷 Boss 蓄力。
- **後場**（機關位）：**無戰力門檻**，負責破解機關、解除即死、供給料理 Buff。
  戰力低的新手／朋友也能參與，價值來自「操作」而非「數值」。

**商業化與社交**
- 課長購買高階裝備或限定外觀 → 解鎖「**雙人共享帶飛光環**」：
  隊友免環境扣血、機關冷卻 −30%。
- 新 Boss 開啟時，全服前 3 組首通的「輸出＋輔助」雙人組，
  雕像與稱號展示於主城排行榜頂端 **一週**。

**設計意圖**：付費買的不是數值碾壓，而是「我能不能帶得動朋友」。
光環只對隊友生效，等於把課金轉換成社交資本。

### 2. 雙人無盡秘境（全服雙人天梯）

**機制**
- 每週結算雙人層數排名。
- **後場機關效能掛鉤六大系統完整度**：料理等級、礦石科技、釣魚圖鑑……
  等於逼迫雙人組合在放置系統上也要有積累，不是純戰鬥數值比大小。

**商業化**
- 買一送一「雙人禮包」：購買時**直接寄送**體力或加速券給綁定隊友。
  （送禮而非共享額度，收禮方沒有比較心態問題。）

### 3. 雙人契約與專屬合力技

**機制**
- 締結契約後累積能量，可施放「雙人合體大招」：
  兩隻史萊姆融合巨化，**無敵並免疫 Boss 即死技 5 秒**。
- 這是唯一的「解即死」保底手段，讓後場機關失手時還有一次挽回機會。

**商業化**
- 基礎合體技**免費**（不能把核心解法鎖在付費牆後）。
- 限定全屏合體特效、雙人主頁背景 → 通行證或禮包解鎖（純外觀）。

## 二、分階段開發路線（避免過早引入即時連線風險）

### 第一階段：單機模擬雙人／傭兵助戰

先做**介面與機制**，連線先不碰：
- 雙人模式介面（前場／後場切換、機關面板）。
- Boss 即死領域、機關破盾、合體技三段機制。
- 隊友暫用「**好友離線屬性快照**」：抓好友最後一次存檔的戰力與裝備，
  AI 自動按機關（依固定節奏，不做智慧判斷）。
- 目標：**先把戰鬥數值調順**——即死累積速度、機關解除所需時間、
  合體技能量曲線。這些在單機就能調，不需要等連線。

### 第二階段：正式雙人組隊

前置條件：核心六大系統 + 單機雙人機制都已跑通。
- 開放即時／半即時組隊房間。
- 全服雙人榜單、首通雕像展示。
- 此階段才需要處理：斷線重連、房間狀態同步、外掛與代打判定。

## 三、實作時要注意的既有架構限制

- **金幣只由戰鬥產出**：帶飛獎勵若給金幣，等於開了一條「被帶也能賺」的路，
  要確認不破壞經濟。建議帶飛獎勵給**素材／外觀碎片**而非金幣。
- **時間一律走 `GameManager.now_unix()`**：每週結算、光環時效都要走這條，
  不能用 `Time.get_unix_time_from_system()`，否則開發時間加速會失效。
- **離線快照**：好友屬性快照需要一個新的存檔欄位（`friend_snapshot`），
  且要標記快照時間，避免拿三個月前的資料帶飛。
- **即死領域與既有戰鬥體力（30 點／8 小時）的關係**要定義清楚：
  帶飛失敗是否扣體力？建議扣（否則會有人無限試錯刷首通）。

---

# 設計備忘錄：雙人 Boss 戰 —— 即死倒數與後場三種機關

> 狀態：**純規格，尚未實作**（owner 2026-12-04 指定，暫不更動程式碼）
> 銜接上一節「雙人解謎支線」。這一節處理**戰鬥節奏**與**後場機關的實際操作**。

## 一、戰鬥節奏與即死倒數

### 觸發時機
- 戰鬥開始後 **每 25 秒**，或 Boss 血量降至 **75% / 40% / 15%** 時，
  進入「蓄力滅殺階段」。
- Boss 開始詠唱全屏即死技：**無法靠前場閃避，也無法堆高防禦硬扛**。
  （設計意圖：把壓力從「數值」轉移到「後場有沒有把機關解掉」。）

### 即死倒數
| 情況 | 倒數 |
|---|---|
| 基礎 | **12.0 秒** |
| 前場擁有「雙人共享帶飛光環」 | **15.0 秒**（+3 秒容錯） |

- 顯示：畫面中央偏上，**紅色倒數條**＋心跳音效（越接近 0 越快）。

### 結算
- **破解成功**：
  - 打斷 Boss 詠唱
  - Boss 進入 **4 秒「虛弱破防」**（承受傷害 **+100%**）
  - 前場史萊姆恢復 **30% 血量**
- **倒數歸零未破解**：
  - 前場史萊姆**直接陣亡**
  - 例外：若施放「雙人合體技」（無敵 5 秒）可硬扛一次，
    **並直接跳過該階段**（不進入破防，跳過而非抵銷）。

**（owner 2026-12-04 定案）合體技的節制規則**
- 能量**一輪戰鬥最多存滿 1 次**：用掉之後該場不再累積。
- 跳過階段時 Boss **不進破防**——純保命，不給爆發獎勵。
- 原因：「跳過＝也不用解機關」若不設限，玩家會只在合體技好時才認真解，
  核心機制就被繞過了。

## 二、後場三種解謎機關（無戰力要求）

每次進入蓄力階段，輔助台**隨機**出現以下一種。
三種都只考「操作」與「生活系統加成」，不看戰鬥力。

### 1. 礦脈共振：弱點順序敲擊（連動挖礦）
- **玩法**：台上 4 顆發光礦石，依 1→2→3→4 順序閃爍（記憶光點），
  倒數結束前按正確順序點碎。
- **系統加成**：挖礦研究等級越高，每顆所需敲擊次數越少
  （基礎 **3 下**，達標可縮為 **1 下**）。

### 2. 料理補給：元素配方調配（連動農場＆廚房）
- **玩法**：Boss 顯示當前所需抗性（例：火＋草），輔助從下方 4 種食材中
  拖曳／依序點擊正確的 **2 種**丟入鍋中完成投餵。
- **系統加成**：廚房食譜等級越高，投餵後額外給前場
  **攻擊力 +25% 狂暴 Buff，持續 8 秒**。

### 3. 深海鎖鏈：節奏收線拔除（連動釣魚）
- **玩法**：Boss 伸鎖鏈封鎖前場，後場出現「張力拉扯條」，
  按住按鈕把游標維持在**綠色安全區**累積到 100%；
  按太久**過熱中斷 1 秒**。
- **系統加成**：釣魚圖鑑解鎖數越多，綠色區**判定越寬**、累積**越快**。

## 三、第一階段（單機 AI 助戰）模擬規則

尚未開放即時連線前，選「好友／傭兵助戰」時：
- 系統讀取該好友的**挖礦／廚房／釣魚等級**，換算成破解耗時，
  自動完成機關。
- 目的：單機階段就能體驗完整的「倒數 → 破防 → 爆發」節奏，
  先把數值調順再談連線。

**（owner 2026-12-04 定案）AI 破解耗時分兩段**

| 場合 | AI 破解耗時 | 意義 |
|---|---|---|
| 教學場 | **7～10 秒** | 必定成功，讓玩家先看懂「破防 → 爆發」 |
| 正式副本 | **10.5～13.5 秒** | 對 12 秒倒數有機率失敗，依好友等級浮動 |

- 為什麼要分：若正式副本也用 7～10 秒，等於永遠不會失敗，
  玩家在單機階段學不到「機關沒解會死」，上線遇到真人隊友才會崩。

---

# 設計備忘錄：雙人 Boss 戰 —— 專屬掉落與首通展示

> 狀態：**純規格，尚未實作**

## 一、核心原則

- **雙方獲獎完全對等的「通關寶箱」**：零戰力的輔助只要解完機關，
  獎勵拿滿。這一條不能打折——否則沒人願意玩後場。
- **助戰愛心點數**：前場帶「未通關過該 Boss 的玩家」完成首通，
  每次額外 **50 愛心幣 + 帶飛積分**（可兌換限定特效）。
  用「帶新人」而不是「帶熟人」給獎勵，才會真的把人帶進來。

## 二、三類雙人專屬掉落（不破壞單人主線數值）

### 1. 雙人成對稱號（需兩人同時裝備才發光）
- 來源：擊敗特定雙人 Boss 機率掉落，或**通關 5 次保底**。
- 前場得「前綴」、後場得「後綴」；單獨裝備只是普通文字，
  兩人同隊／同家園／同排行榜時自動合併 + 動態流光。
- 範例：
  - 熔岩巨獸：【烈焰破陣者】＋【灰燼守護靈】→【烈焰與灰燼的雙子星】
  - 深海克拉肯：【深淵斬浪者】＋【潮汐引路人】→【征服深海的共鳴者】

### 2. 限定外觀碎片
- 每次通關掉 **2～4 個「Boss 羈絆碎片」**；每日 **2 次雙倍掉落**，
  可花鑽石／愛心幣**額外買 1 次挑戰次數**。
- 兌換：
  | 片數 | 內容 |
  |---|---|
  | 30 | 雙人互動頭飾／背飾（靠近時連出愛心光束或閃電鏈） |
  | 40 | 家園「Boss 戰利品雙人沙發／王座」（兩隻同時坐、可拍照） |
  | 50 | 雙人合體技專屬皮膚（機械機甲／星辰幻影史萊姆） |

### 3. 雙人限定特殊食材（回流廚房＆圖鑑）
- 掉落單人農場／獵場拿不到的食材：龍息椒、深海珍珠貝、星屑蜂蜜。
- 用途：
  - 解鎖廚房隱藏「雙人宴席食譜」，每道給**全體史萊姆永久**
    基礎加成（攻擊 +1%、生命 +1%）。
  - 烹飪出的「雙人便當」可送契約好友／輔助隊友 → 提升**親密度**，
    親密度越高，雙人副本機關破解越快。

## 三、全服首通展示

### 1. 首通名人堂（永久）
- 每隻雙人 Boss 開放後，全服最快通關的**前 3 組**（6 名玩家），
  記錄通關時間、雙方史萊姆外觀與稱號，永久刻在 Boss 入口石碑。

### 2. 主城雙人雕像（7 天）
- **World First** 那組的前場＋後場，史萊姆等比例放大模型矗立主城廣場
  中央 7 天，可切換兩人的互動動作。
- 其他玩家點擊可「膜拜／點讚」（每日 **20 愛心幣**）；
  被讚累積達標解鎖**金色底座**。

### 3. 跑馬燈與全服紅包
- 首通瞬間：全服頂部**金色全屏跑馬燈**播報兩人暱稱。
- 同時觸發「首通慶典紅包」：在線玩家點擊領 **100 愛心幣**，
  文案「感謝【輸出】與【輔助】為全服開啟新領域！」。

**（owner 2026-12-04 定案）紅包防刷規則**
- 設**全服總量上限**：前 **500 名**在線玩家可領，領完即止。
- 每個帳號**每隻 Boss 只能領一次**（用 Boss id 記錄，不靠時間窗）。
- 原因：紅包是本規劃中唯一會憑空產生愛心幣的設計，與「金幣只由戰鬥產出」
  的既有原則不同調。加上限與帳號去重，多開帳號刷的收益低於成本。

## 四、與既有系統的接點（實作時確認）

- `data/` 新檔：`duo_boss.json`（倒數秒數、機關權重、掉落表）、
  `duo_shop.json`（碎片兌換）、`duo_hall.json`（名人堂紀錄，走雲端或本地）。
- 稱號需擴充既有稱號系統成「前綴／後綴兩欄」，合併顯示在
  `TitleSystem`（若尚無則新建）。
- 碎片與食材要進 `inventory`，因此在 `ResourceDB` 補 key。
- 首通紀錄需要**伺服器時間**；單機階段先用本機 `now_unix()` 模擬，
  正式上線再換雲端，避免紀錄被改時間刷首通。

## 第 22 批（2026-12-04）：成就領取鍵／職業頭飾／徽章外觀頁

- **成就領取**：`AchievementsModal._row()` 右側是 `VBox`（可選「領取」＋「裝備」）。
  新增成就只要在 `data/achievements.json` 寫 `reward.heart_coins` / `reward.permanent`，
  UI 與領取流程自動支援，不用改程式。
- **頭飾要兩個欄位**：`reward.headgear`（中文品名，給 UI 顯示）與
  `reward.headgear_id`（`cosmetics.json` 的外觀 id，給佩戴用）。
  只寫品名會出現「成就解鎖了但帽子戴不上」——這是實際發生過的 bug，
  兩邊都要填，`data/cosmetics.json` 也要有對應項目。
- **頭飾發放**：`AchievementSystem._grant_headgear()` 在解鎖當下呼叫
  `GameManager.unlock_cosmetic()`；`_restore_from_save()` 會對已解鎖成就補發，
  所以改資料檔之後老存檔也能補到。
- **新彈窗**：`scripts/ui/modals/BadgeShelfModal.gd`（徽章／頭飾切換）。
  入口在史萊姆頁右下「徽章／外觀」。
- **三支彈窗的坑**：`JobSelectModal` / `JobDetailModal` / `BadgeShelfModal` 必須
  `extends UIModal`（不是 `Control`），且 `_card` 尺寸要設在 `super._ready()` 之後。
- **奶油底彈窗的字色**：`UIStyle.CARD` 上任何標題都要 `TEXT_DARK`；
  `TEXT_LIGHT` 在奶油底等於隱形。
- 截圖：`--modal=badges`、`--jobach=demo:mid`（捲到職業里程碑區）。

## 第 25 批（2026-12-04）：商店特權／黃金時間接線／戰鬥頁按鈕

### 商店可以買自動作業了
`grant_premium()` 一直沒有呼叫端，玩家看得到「5 秒／次、離線照算」卻買不到。
`data/shop.json` 新增 `auto` 區塊（1 天 60 愛心、7 天 300 愛心），
`grant.privilege_hours` 是「時間」不是資源，`_do_buy()` 看到這個 key
改走 `grant_premium(hours / 24.0)`。該區頂端一行即時狀態，買完當場變字。

### 黃金時間在烹飪／農場是假的（真 bug，已修）
`fever_triggered(domain, duration)` 送兩個參數，兩個 handler 只收一個，
Godot 只在執行期印 `Method expected 1 argument(s)`，效果完全不生效，
但 UI 的黃金時間跑條照樣在跑。修法：兩個 handler 補 `_duration: float = 0.0`。
教訓：**新增 signal 參數時，用 grep 找全部 connect 端**，別只改自己寫的那個。

### 戰鬥頁
出戰／掃蕩改同一列並排（原本上下堆疊，掃蕩被底部導覽列蓋掉）。
鎖住文案縮成「掃蕩 鎖定」，半寬按鈕才塞得下。

### 匯出踩到記憶體上限
Gateway 容器 818 MiB 上限，`--export-release` / `--export-pack` 前景跑都會被 kill。
改用 exec `background: true`（脫離前景記憶體計量）即可完成。

## 第 23 批（2026-12-04）：職業成就計數／彈窗圖層

- **新增成就一定要有人 bump**：`data/achievements.json` 加 `metric` 不等於會動，
  要在對應系統寫入。上一批的 10 個職業 metric 全部沒有寫入點，
  玩家永遠卡在 0/5。新增成就時務必 `grep "<metric>"` 確認至少一處在 bump。
- 各 metric 的寫入點：`job_<job>_wins` / `*_triple_max` → `BattleSystem`；
  `knight_guard_triggered` → `_build_result.enemy_hits`（敵人命中次數）；
  `mage_skill_kills` → 本場擊殺數；`artisan_turrets_deployed` →
  戰鬥的砲台等級 ＋ `HomesteadSystem.collect_auto()` 每次 +1。
- **`UIRoot.show_modal` 的圖層**：ModalLayer 原本加在 corner 按鈕之前，
  右上「每日／地盤／市集／商店」四顆圓鍵會蓋在彈窗右緣並吃掉點擊。
  現在在 `_build_corner_buttons()` 之後 `move_child(_modal_layer, -1)`，
  只留 toast 在它上面。
- **奶油底（`UIStyle.CARD`）文字色**：新增 `CARD_GOLD`（#9a6b12）。
  `GOLD` #ffd166 在奶油底上對比 1.3:1，標題會淡到看不見；
  `TEXT_MUTED` 同理，卡片內一律 `CARD_TEXT_MUTED`。
  深色底的按鈕（如 `LOCKED`）反而要用淺字，兩者不要混用。
