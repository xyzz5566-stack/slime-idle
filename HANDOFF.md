# SlimeIdle｜共同開發交接（唯一現況記錄）

更新：2026-12-30 Asia/Taipei。Owner 已同意雙 AI 開發管理制度。
固定位置：`origin/handoff/slimeidle:HANDOFF.md`；設計鎖：同分支 `DESIGN_LOCK.md`。
本分支為共同開發整合及交接入口，承載未發布捕魚改版；不等同已驗收正式版。開發在獨立任務分支進行，由 ChatGPT 協調審查與整合；純文件更新不觸發 Web 建置。
`AGENTS.md` 為唯一開發規範，§0D 為雙 AI 共同流程；開工先讀最新版規章、本文件及 PROJECT_MAP，必要時 DESIGN_LOCK。
記錄是可核對的快照，不代表遠端 HEAD 永遠不變。下方「最近已知狀態／任務表」優先於歷史段落（歷史保留供追溯）。

## 最近已知狀態
| 項目 | SHA／位置 | 狀態 |
|---|---|---|
| handoff/slimeidle 最新程式基準 | `a5f1f5dd849f6baafa18b3827af58913eb5c1b96`（TASK 07-E） | 捕魚 02～07 系列已提交；本輪之後為純文件更新，HEAD 以 `git rev-parse origin/handoff/slimeidle` 為準；未宣稱最新程式已驗收／上線 |
| 功能索引 | handoff/slimeidle:PROJECT_MAP.md | 2026-12-30 建立；往後只增量更新 |
| 開發狀態 | 02～07 系列已提交，最新為測試資源及獨立存檔 | 本輪僅管理文件；下一輪待 Owner 指派，先處理存檔隔離風險 |
| 正式原始碼 main | 796614ea594785bb9c38e31082120c7fc8534e34 | 2026-12-29 13:25 UTC Owner 授權後以 ff-only 推進（ed6118a→796614e） |
| 正式 Web gh-pages | 1e2e95b10145981f953aa2e58416aacfbdcc4898 | 已部署 796614e 已驗收成品，未重新匯出 |
| 最新已驗收候選原始碼 | 796614ea594785bb9c38e31082120c7fc8534e34 | Owner 實際試玩，無新問題回報 |
| 候選分支 | candidate/slime-throw-integration | 同上 SHA |
| 不可移動的備份 | backup/accepted-zigzag-796614e | 同上 SHA |
| 對應 Web 成品 | Actions run 52522306839 / artifact 18145995073 | 原始 ZIP 已保留 |
| 狀態 | 2026-12-29 正式上線、Owner 驗收 OK | Owner 明確授權；Pages build＝built（1e2e95b）；CLAW 實測站台 index.html／index.pck 與成品一致；Owner 回覆正式站「驗收OK」 |
| 部署前正式版備份 | backup/web-deployed-3d4e056-20261229（3d4e056）、backup/source-deployed-ed6118a-20261229（ed6118a） | 新增，不動舊備份 |
| CLAW 本機 | 已核對（2026-12-29, handoff/slimeidle 6f47d90） | 工作樹乾淨、無 stash；origin 各基準 SHA 與本文件相符；`AGENTS.md` 與 796614e 版本 sha256 相同（764c499e…）。未改任何程式。 |

正式網址：https://xyzz5566-stack.github.io/slime-idle/
獨立測試站：Owner 持有測試網址，最新實際載入版本尚未查證；最近查到成功雲端候選為 `8ed3b487e1b8bcf6e7b041df53d3978986706580`（[run 52665879395](https://github.com/xyzz5566-stack/slime-idle/actions/runs/52665879395)，artifact 18205857557），早於 07-E，不可當作最新程式驗收證據。
Actions：https://github.com/xyzz5566-stack/slime-idle/actions/runs/52522306839
原始成品：SlimeIdle_796614e_Accepted_Web.zip（25,904,079 bytes；另存 Owner ChatGPT Library）
SHA-256：ab3c1eb381bb91fcc690e106ea5511c6472223653d7048e570d4b84318125c75
持久備份：Owner 的私人已儲存檔案中；CLAW 無法直接存取時請 Owner 提供原始 ZIP，不可重新匯出代替。
Actions artifact 有期限；不可只依賴它。測試站包裝器分段提供 WASM、合併後與原檔逐位元組相同；正式部署應採原始 ZIP，不採測試站包裝器。
原本的四個正式與事故備份、accepted-throw/accepted-grip 備份皆不得刪除、移動、覆寫。

## 分工與開工流程
- Owner：決定需求／方向、實玩驗收、確認是否正式上線。
- ChatGPT：GitHub 分析、定位依賴、拆分／派工、差異審查、協調整合及更新共同文件。
- CLAW、Gemini：同等工程師，初期按預估工作量 50:50 分配；兩者均可承擔玩法、UI、數值、修復與必要驗證。
- 同一任務由單一 AI 持有；獨立任務分支／工作目錄，重疊檔案或 API 依賴改依序開發。切換 AI 先保全工作並更新本文件。
- 不靠聊天記憶，不假設 AI 可讀取另一方本機與對話；先唯讀核對。CLAW、Gemini 此刻本機狀態均未確認，開始任務前須查證。

在 SlimeIdle 專案目錄執行（不改工作樹）：
```sh
git status --short
git branch --show-current
git log -3 --oneline
git fetch origin
git show origin/handoff/slimeidle:HANDOFF.md
git show origin/handoff/slimeidle:DESIGN_LOCK.md
git show origin/handoff/slimeidle:AGENTS.md
git show origin/handoff/slimeidle:PROJECT_MAP.md
git rev-parse origin/handoff/slimeidle origin/main origin/gh-pages origin/candidate/slime-throw-integration origin/backup/accepted-zigzag-796614e
```
若有未提交檔案、stash、分歧或基準不符，先保全並回報；不得 reset --hard、clean -fd、強推、git add -A。
當 Owner 指派新功能，依 §0D 從 ChatGPT 指定且核對過的最新整合 SHA 建立獨立 `task/claw-<id>`／`task/gemini-<id>` 分支，避免遺漏 handoff 未發布成果；正式穩定 SHA 仍為 796614e。僅接手／同步文件時不得自行變更程式、工作流或部署。
目前 candidate-web.yml 只對 candidate/slime-throw-integration 的 push 建置；deploy-web.yml 為手動候選建置，不部署。handoff 純文件更新不建置；整合後按需安排一次候選建置，禁止自行執行本機 Godot 或改 CI 規則。

## 驗收證據與待確認
- 已驗：Owner 手機實際試玩 Z 字反彈，回報目前挑不出毛病；數學角度與速度上限檢查 468 組；雲端 import、headless 啟動、Web export 成功且未見腳本解析錯誤；全部 11 個 Web 檔案位元組校驗一致。
- 已知警告：headless 退出仍有 14 CanvasItem RIDs / ObjectDB instances leaked；tests 內另一 project.godot 被略過；Actions Node.js 舊版/棄用警告。保留日誌，非宣稱零錯誤。
- 正式站 Owner 驗收：2026-12-29 回覆「驗收OK」（針對正式站存檔、捏取甩動、反彈暈眩、待機 Console、重整存檔清單的整體確認）。未另提供逐項測試數據，AI 不宣稱自行實測；完整功能/全套測試、跨裝置與長時間待機、所有舊存檔升級情境仍未全面驗證。正式站存檔不得清除或改寫。
- 結論：796614e 已正式上線且獲 Owner 整體驗收確認，作為目前穩定開發基準；不代表全面測試或零錯誤。

## 當前待辦
1. ✅（2026-12-29）CLAW 已唯讀核對本機狀態及上述分支並回報。
2. ✅（2026-12-29）Owner 已授權；已保全回退點（backup/web-deployed-3d4e056-20261229、backup/source-deployed-ed6118a-20261229），以 796614e 原始成品部署，實測站台與成品一致。
3. 地面深度拖曳暫緩：不干擾已驗收捏取/拋飛。只有未來有必要且 Owner 確認方案才啟動新候選。
4. ✅（2026-12-29）Owner 正式站驗收 OK。等待 Owner 指派新功能；需要更新 DESIGN_LOCK.md 時須 Owner 另行核准。
5. 捕魚 02～07 系列已提交，最新為 07-E；待確認整合版與實際測試站，不能以舊候選綠燈視為最新驗收。

## 共用任務表（目前有效；歷史紀錄見下方）

| 任務 | 負責 AI | 基準／分支 | 狀態／完成條件 |
|---|---|---|---|
| 管理制度第二階段 | ChatGPT | `a5f1f5d`／`handoff/slimeidle` | Owner 已批准；只更新 AGENTS／HANDOFF／PROJECT_MAP，不改程式或建置 |
| 存檔隔離修復 | 待指派 | 最新整合 SHA；獨立任務分支 | 待 Owner 授權；`GameManager.delete_save()` 目前同時刪除正式與測試六個檔案；先確認呼叫端，僅修必要隔離，沒有已發生存檔遺失證據 |
| 測試成品安全檢查 | 待指派 | 最新整合 SHA；獨立任務分支 | 待 Owner 授權；兩個 workflow 尚未檢查 `test_unlimited_resources`；正式發佈需確認三個測試旗標皆 false，測試專用成品明確區分 |
| 捕魚整合實機驗收 | Owner | 最新可驗候選來源 SHA／artifact／測試網址待確認 | 修復並整合、必要候選建置後，確認存檔隔離以及 02～07 相關功能；未驗收不得發布 |

派工必填：任務編號／負責 AI／基準 SHA／工作分支／需求／允許修改檔案與函式／依賴／禁止範圍／必要驗證／完成條件／回報格式。整合者只更新相關索引與任務列；不新增重複任務文件。


## 捕魚 UI 重排（TASK 02 系列，2026-12-30，CLAW）

基準：`0556964`（捕魚場景最大化＋極簡橫向工具列）。分支：`handoff/slimeidle`。

| TASK | commit | 內容 | 狀態 |
|---|---|---|---|
| 02-C | 0556964 | 捕魚場景吃滿高度＋極簡橫向工具列（魚叉｜漁網） | 已提交，未實機驗收 |
| 02-D | d9ac580 | 魚叉／漁網＋號開啟購買浮窗（`RefillShopPopup.gd`） | 已提交，未實機驗收 |
| 02-D.1 | 本輪 | 建立 `PROJECT_MAP.md`、更新本文件、AGENTS.md §0C 補索引規則 | 純文件，無需建置 |
| 02-E | ba4d923／b82dd73 | 升級列＋永久道具卡搬到船塢（新元件 `FishingUpgradeCards.gd`），捕魚頁移除下方捲動區 | 已提交，未實機驗收 |
| 02-F | 043268c | 音訊／教學入口集中到全域設定；捕魚頁移除 ? 按鈕與空白標題列 | 已提交，未實機驗收 |
| 03-A | 5611960 | 連擊核心邏輯（成功／失敗 3 次／10 秒閒置／單次結算／第 7 次 golden 入口） | 已提交，未實機驗收 |
| 03-B | d0be76f | 黃金時間：第 7 次成功啟動 10 秒、成功重設、3 次失敗終止、素材 ×2、三顆事件訊號 | 已提交，未實機驗收 |
| 04-A | 3ad6ab5 | 連擊視覺：捕獲點水花＋短暫連擊數字，段位加強、上限封頂、不攔觸控 | 已提交，未實機驗收 |
| 04-B | a73e9e9 | 黃金時間特效（啟動／刷新／柔光／淡出）＋捕魚與黃金音效 | 已提交，未實機驗收 |
| 05 | 32c313f | 集中靜態驗收（28 項通過／3 項修正），紀錄見 `docs/ACCEPTANCE_fishing_v2.md` | 已提交，待 Owner 批准測試版部署 |
| 05-A | 4422e1e | 定案數值複核：6 組規格全部相符；修正回充秒數（魚叉 5 分／漁網 20 分） | 已提交，待實機驗收 |
| 07-A | cc2de25 | 底部工具列長矩形、倒數浮層 | 已提交，待實機驗收 |
| 07-B | 4866c37 | 池塘底部 15% 無魚操作區 | 已提交，待實機驗收 |
| 07-C | 0971990 | 捕魚／船塢分頁等寬置中 | 已提交，待實機驗收 |
| 07-E | a5f1f5d | 測試資源與魚叉／漁網補滿、存讀檔分流 | 已提交，`test_unlimited_resources=false`；尚未確認最新成品、刪除隔離與實機 |

### 已完成
- 02-D：浮窗顯示組數（－／組數／＋，1～10 組）、補充數量、總價、今日剩餘金幣次數；
  確認購買置於卡片最下方（最靠近＋號）；錨定＋號正上方，貼邊只做水平夾擠。
- 02-D：點外部關閉、全螢幕攔截層阻擋穿透、同時只允許一個浮窗；`on_page_hidden()` 自動收起。
- 02-D：沿用 `RefillShop`（價格）＋`FishingSystem.buy_refill` / `buy_net_refill`（扣款與補量），
  未改價格、幣別、每日限制、持有上限；`FishingSystem` 僅新增 3 個唯讀查詢。
- 02-D.1：`PROJECT_MAP.md` 記錄漁港／船塢／工具列／浮窗／升級／永久道具／設定入口的檔案與函式。

### 未驗項目
- 未執行 Godot、未雲端匯出、未實機試玩（依 §0 容器禁跑引擎）。浮窗實際錨點、字寬與觸控手感未實測。
- 工具列（02-C）與浮窗（02-D）皆未由 Owner 驗收。

### 待驗收事項（暫不修改，等 Owner 決定）
1. **跨幣別扣款**：一次買多組時，金幣次數用完後同批改扣愛心幣，總價會顯示兩段幣別。
2. **中途部分購買成功**：非原子交易；第 N 組餘額不足時前面幾組已成交，浮窗保留並提示原因，
   玩家需自行重試。是否改為「先檢查全部再扣」待 Owner 決定。
3. **觸控行為**：開窗 200ms 內吞掉殘留放開事件、單次關閉保護、攔截層阻擋穿透，
   尚需真機（Android／Web 觸控）確認沒有「一開就關」或誤觸工具列。

### TASK 02-E（2026-12-30）：升級與永久道具移至船塢
- 新增 `scripts/ui/modules/fish/FishingUpgradeCards.gd`（`VBoxContainer`，preload 使用）：
  原本捕魚頁的升級卡＋道具卡整段搬進來，升級走 `upgrade_spear`／`upgrade_net`，
  道具走 `buy_item`、愛心幣確認走 `UIBridge.confirm_hearts`；價格／幣別／上限全由系統與資料檔決定。
  進樹後才取 `GameManager`（`setup()` → `_setup_now()`），重複呼叫安全。
- `scripts/ui/modules/fish/FishingPanel.gd`（船塢）：`_build_cards()` 在魚簍升級卡之後掛上新元件，
  `_refresh_all()` 末尾刷新；船塢原有卡片（自動捕魚、魚簍升級、歷史累計、魚王鱗片）未動。
- `scripts/ui/modules/fish/page.gd`（捕魚頁）：移除 `_build_side_cards()` 及其 400px 捲動區、
  `_build_upgrade_card()`／`_build_item_card()`／`_refresh_upgrades()`／`_upgrade_row()`／
  `_refresh_items()`／`_cost_text()`／`_on_upgrade_*`／`_on_buy_item()`／`_do_buy_item()`／
  `_item_def()` 與 `spear_changed`／`net_changed`／`item_changed` 訂閱（共 −236 行）。
  池塘因此吃滿剩餘高度；極簡工具列、購買浮窗、上下導覽皆保留。
- 未改任何數值、價格、幣別、每日限制；未動音訊／教學／連擊／黃金時間，未處理 02-D 待驗收事項。

### TASK 02-F（2026-12-30）：音訊與教學移至設定
- `scripts/ui/modals/QuickSettingsModal.gd`：新增「捕魚教學」按鈕；`_on_fishing_help()` 先關閉設定，
  再把既有 `FishingHelpModal` 掛到同一層 ModalLayer（沿用原內容，不重寫說明）。
  音訊沿用原本的音效開關／音量（`/root/AudioSystem`），未新增第二套控制。
- `scripts/ui/modules/fish/page.gd`：移除 `make_header_action()`（? 按鈕）、`_on_help_pressed()`、
  `_help_btn` 變數，並在捕魚頁不再建任何標題列——池塘從最上面開始吃滿剩餘高度。
  極簡工具列、購買浮窗、上下導覽皆未動。
- 未改連擊、黃金時間、購買邏輯與任何玩法數值。

### TASK 03-A（2026-12-30）：連擊核心邏輯
- `data/fishing.json` 新增 `combo_chain`：`idle_seconds=10`、`max_failures=3`、`golden_at=7`
  （數值走資料檔，程式端只留同名預設常數）。
- `scripts/FishingSystem.gd`：
  - 狀態 `combo_chain`／`combo_failures`／`_combo_last_ts`／`_combo_last_op_id`／`_combo_has_op`；
    訊號 `combo_changed(combo, failures)`、`golden_ready(combo)`。
  - 唯一結算入口 `_resolve_combo_op(op_id, caught)`：同 `op_id` 重複呼叫直接忽略（防重複訊號）；
    成功 +1 且失敗數歸零；失敗 +1，第 `max_failures` 次把連擊與失敗數一起歸零；
    結算前先判閒置逾時。`_tick_combo_idle()` 在 `_process` 每幀檢查 10 秒未操作即歸零。
  - 觸發點：魚叉命中 `(id,1)`、魚叉飛完未中 `(id,0)`（擲出當下不判定）、
    撒網在 `_explode_net(..., op_id)` 內以捕獲數結算一次（多魚仍算 1 次）。
  - 時鐘用真實秒（`Time.get_ticks_msec`），與射擊冷卻一致，不受開發時間加速影響。
  - 未改獎勵倍率、黃金時間效果、UI、動畫、音效與捕魚數值；`_charge_fever()` 原樣保留。
- 靜態驗證（以同規則的 Python 複刻跑過）：成功×7 → combo 7 且 golden 觸發 1 次；
  失敗 1／2 次保留 combo、第 3 次歸零；多魚捕獲只 +1；11 秒後歸零、9.9 秒不歸零；
  同一 op_id 重複呼叫只結算一次。

### TASK 03-B（2026-12-30）：黃金時間核心邏輯
- `data/fishing.json` `combo_chain` 補 `golden_seconds:10.0`、`golden_yield_mult:2.0`。
- `scripts/FeverSystem.gd` 新增三個不佔能量／不吃冷卻的窗口 API：
  `open_window`／`refresh_window`／`close_window`（沿用既有 `active_until` 與 `fever_ended` 流程，
  其他玩法與原本的 trigger/冷卻完全不受影響）。
- `scripts/FishingSystem.gd`：
  - 狀態 `_golden_until`／`_golden_max_combo`，與 `_combo_last_ts` 閒置計時分開管理。
  - `_resolve_combo_op` 成功時：已在黃金時間 → `_refresh_golden()`（剩餘時間重設回 10 秒、不累加）；
    第 `golden_at`（7）次成功 → `golden_ready` ＋ `_start_golden()`。
    失敗時：1～2 次不動黃金時間；第 3 次走 `_end_golden(true)`（清連擊＋清失敗數）。
  - `_tick_golden()` 每幀檢查自然逾時；逾時後連擊與失敗數歸零，需重新累積 7 次。
    計時用真實秒（`Time.get_ticks_msec`），切頁／背景不會凍結也不會延長。
  - `_apply_gain()` 只在 `fish` 上乘 `_next_success_yield_mult()`（黃金中或本次剛好第 7 次 → ×2），
    愛心幣、魚叉補給、稀有材料、分數都不受影響；倍率固定值、無疊乘。
  - 事件預留：`golden_started(combo, seconds)`／`golden_refreshed(seconds_left)`／`golden_ended(peak_combo)`。
  - `_charge_fever()` 改為 no-op（保留函式與呼叫點）：舊「累計 12 次 → 45 秒」窗口若同時存在，
    會與新的 10 秒窗口重疊、倍率互相加成；漁港頁沒有 FeverBar，不會出現死掉的進度條。
- 靜態驗證（同規則 Python 複刻）：第 7 次 mult=2 且啟動；黃金中連續成功每次重設 10 秒、mult 固定 2；
  失敗 1／2 次仍在窗口內且不重設；第 3 次立即結束並清空；自然逾時後需再累積 7 次才重新啟動；
  同 op_id 重複呼叫只結算一次。

### TASK 04-A（2026-12-30）：捕魚連擊視覺回饋
- `scripts/FishingSystem.gd`
  - `combo_changed(combo, failures, pos)` 多帶一個位置：成功時是本發第一個捕獲點，失敗／歸零／閒置逾時一律 `Vector2.ZERO`。
  - `_resolve_catch()` 只記錄**本發第一個**捕獲位置（`_combo_hit_pos`／`_combo_hit_valid`），在 `_resolve_combo_op` 開頭取出並清掉，因此一網多魚仍只有一個位置。
  - 核心規則（連擊數、黃金時間、倍率）完全沒動，只是多帶參數。
- `scripts/ui/modules/fish/FishingField.gd`
  - 新增 `_splashes`／`_combo_pops` 兩個自繪陣列與 `add_combo_splash()`／`add_combo_pop()` 入口，
    在 `_process()` 推進生命週期、`_draw()` 以 `_draw_splashes()`／`_draw_combo_pops()` 繪製。
  - **不用粒子節點**：池塘本身是單一自繪 Control（`MOUSE_FILTER_STOP`），新增節點會多一層佈局與觸控風險；
    自繪的水花只畫圓弧與水滴，沒有隨機數、沒有位移、不會攔截點擊。
  - 段位 `_combo_tier()`：1～2 連只有一圈水花；3～4、5～6、7＋ 依序增加外擴半徑、線寬、亮度與水滴數。
  - 上限：`SPLASH_MAX=10`、`COMBO_POP_MAX=4`，超過就 `remove_at(0)` 丟最舊的，不會累積。
  - 連擊數字只活 0.7 秒上浮淡出，2 連以下不跳數字（避免每發都閃「連擊 1」）。
- `scripts/ui/modules/fish/page.gd`：連接 `combo_changed`，`combo > 0` 且位置非零才播；
  失敗、連擊歸零、閒置逾時都不播任何特效（沒有懲罰動畫）。
- 靜態驗證（Python 複刻發射與上限規則）：單魚＝1 次、撒網 5 條＝仍 1 次且位置取第一條、
  失敗不帶位置、40 連後 splash/pop 停在 10／4、三連敗歸零且不帶位置、同 op_id 重複訊號只結算一次、
  段位映射 [0,0,1,2,3,3]。三檔括號平衡 0、無混用空白縮排、無亂碼。

### TASK 04-B（2026-12-30）：黃金時間特效與捕魚音效
- 視覺（`scripts/ui/modules/fish/FishingField.gd`，沿用 04-A 的自繪陣列架構，**不建任何節點**）
  - `play_golden_start()`：固定 12 道均分粒子（無亂數）＋一圈大金環＋「黃金時間」字樣 1.1 秒，
    柔光在 0.25 秒內淡入並以 2.4Hz 微幅呼吸。
  - `play_golden_refresh()`：只加一圈小尺寸輕金環，**不重播啟動動畫、不加粒子**。
  - `play_golden_end()`：粒子與金環立刻清空，柔光在 `GOLDEN_FADE_SEC=0.7` 秒內淡出到 0。
  - `sync_golden(active)`：`on_page_shown()` 時同步，避免背景期間結束後回頁還亮著。
  - 柔光 `_draw_golden_glow()` 畫在魚**之前**（只提亮水色，魚的顏色與辨識度不受影響），
    粒子／金環／橫幅 `_draw_golden_fx()` 畫在魚之後；全部在既有 `_draw()` 內，沒有額外佈局、
    沒有位移、沒有觸控攔截。
  - 上限 `GOLDEN_PART_MAX=14`、`GOLDEN_RING_MAX=4`，超過丟最舊；`_golden_banner` 只遞減不清負。
- 音效（沿用既有 `AudioSystem` 程式合成，**沒有下載或新增任何音檔**）
  - `data/audio.json` 新增 `golden`（triangle 560→1180Hz，0.34s，vol 0.20，decay 1.1）＝啟動提示音；
    `golden_refresh`（triangle 900→1180Hz，0.10s，vol 0.13，decay 2.0）＝刷新輕音。
  - `page.gd` `_on_fish_shot_sfx()`：以 `get_combo()` 換算 `pitch = 1.0 + min(0.6, (combo-1)*0.05)`（上限 1.6）；
    60ms 去重（`_last_catch_sfx_at`），一網多魚只播一聲，不疊播。
  - 全部走 `_play_sfx()` → `AudioSystem.play()`，因此沿用全域靜音與音量設定；缺 id 或無 AudioSystem 時安靜跳過。
- 靜態驗證（Python 複刻）：啟動 rings=1／parts=12／banner=1.1；柔光 0.5 秒內到 1.0；
  刷新只加金環不動粒子；刷新 20 次金環仍 ≤4；結束後粒子／金環／橫幅立即歸零、柔光 0.7 秒淡到 0；
  非黃金時刷新無效；8 條同瞬間只播 1 聲；pitch 上限 1.6；combo=1 時 pitch 1.0。兩檔括號平衡 0、無亂碼、JSON 可解析。

### TASK 05（2026-12-30）：捕魚改版整合驗收（靜態）
- 完整紀錄：`docs/ACCEPTANCE_fishing_v2.md`（28 項通過、4 項修正、9 項待實機、素材缺口）。
- **修正 F1（重要）**：捕魚音效原本會被播兩次——`AudioSystem` 已綁 `fish_shot`→`catch_fish()`，
  04-B 又在 `page.gd` 綁 `fish_shot` 用連擊換 pitch，同一條魚兩個音高同時響。
  改為音效**只留在 `AudioSystem`**，並改綁 `combo_changed`：一次有效操作只發一次（多魚天生不疊播），
  且帶的是結算後的連擊數（pitch 不會落後一級）；`pos == Vector2.ZERO`（失敗／歸零／逾時）不播。
  移除 `page.gd` 的 `_on_fish_shot_sfx` 與 `_last_catch_sfx_at`。
- **修正 F2（重要）**：`FishingUpgradeCards` 用單一 2 參數 `_on_changed` 接 `spear_changed`(3 參數)，
  emit 時參數不符會報錯、升級列不刷新。拆成 `_on_spear_changed`／`_on_net_changed`／`_on_item_changed`。
- 修正 F3：`page.gd` 檔頭註解仍寫「→ 升級 → 道具」，已改成現況（升級／道具在船塢）。
- 複核 F4：`FishingField` 4 處陣列上限皆已是 `remove_at(0)`（04-B 已修），無殘留 `slice()`。
- 未改動任何玩法數值、經濟數值、存檔結構；`combo_chain`／`golden_*` 皆為執行期狀態，不寫入存檔。
- 未執行 Godot、未匯出、未部署、未觸碰 `main`／`gh-pages`。

### TASK 05-A（2026-12-30）：定案數值最終複核
- 六組規格逐項比對**全部相符**：魚叉 Lv1 26／Lv12 60（+3.0909/級）＋寬鉤 22（150 心）；
  漁網 Lv1 130／Lv8 256（+18/級）＋廣口網 120（250 心）；魚叉速度 620 → +15% = 713（300 心）；
  容量 20～42 ＋備用魚叉 32（400 心）；漁網 12～19 ＋備用漁網 4（500 心）。
- **修正 F5（回充）**：舊 `spear_refill_hours=1.5`／`net_refill_hours=8` 是「整池回滿」，
  換算單支 4.5 分、單張 40 分，與定案 5 分／20 分不符。
  已改 `_spear_per_second()=1/300`、`_net_per_second()=1/1200`（常數，不隨等級／永久道具變動），
  資料層 `spear_refill_hours=1.6666666666666667`（20×5 分＝100 分）、`net_refill_hours=4.0`（12×20 分＝240 分），
  並改寫 `pond._comment` 說明「refill_hours＝整池回滿、單支／單張固定不變」。
  驗算：單支 300 秒、整池魚叉 1.667h；單張 1200 秒、整池漁網 4h；魚叉滿配 74 支回滿 6.17h；漁網滿配 23 張回滿 7.67h。
- **第 6 件永久道具：不存在**。`items.list` 只有 5 件（寬鉤／廣口網／魚叉加速／備用魚叉／備用漁網，總價 1600 心）；
  git 追溯 `8ed3b48` 以前為 4 件（金幣計價 3000/5000/8000/12000），`37f1fb7` rebalance 成現在 5 件，歷史上從無第 6 件。
  依指示未新增、未刪除任何道具。
- 未改玩法流程、經濟數值（價格／幣別）與存檔結構；僅回充速率與其說明。

### 未驗項目（02-E）
- 未執行 Godot、未雲端匯出、未實機試玩：船塢新卡片的實際版面（字寬／換行）、
  從船塢升級後回到捕魚頁的工具列數字同步（靠 `spear_changed`／`net_changed` 訊號）尚未實測。

### 待驗收事項（暫不修改，等 Owner 決定）
- 02-D 三項維持原狀：跨幣別扣款、中途部分購買成功、觸控行為（見上節）。

### 下一步
- TASK 04 起：黃金時間的視覺／音效／計時顯示（本輪只留 `golden_started`／`golden_refreshed`／`golden_ended`）。
- 黃金時間倒數計時顯示（本輪依規格不做常駐計時器）。
- 將 02-C／02-D／02-E／02-F／03-A／03-B／04-A／04-B 合併做一次候選 Web 匯出，交 Owner 實機驗收（依 §0A／§0B 僅在驗收需要時建置一次）。
- 02-D 三項待驗收事項、02-E 船塢版面、02-F 設定內「捕魚教學」串接與捕魚頁滿版高度一起確認。

### TASK 02-D.2（2026-12-30，純文件）：Token 效率改善
- `PROJECT_MAP.md`：新增 §0 文件索引（AGENTS／HANDOFF／PROJECT_MAP／PROGRESS／DESIGN_LOCK 各何時讀），
  並標註開發暫停現況。
- `AGENTS.md` §0C：第 2 條擴充為「先讀專案索引**及交接紀錄**」；新增第 5 條「範圍失控先回報、
  不自行擴張」與第 6 條「不得為省 Token 省略必要正確性驗證」；條號順延為 1～12。
- 本輪未修改遊戲程式、未建置、未推送正式分支。


## 每次交接必寫（更新上方現況欄位；保留重要歷史）
- 日期 / 本輪負責 AI / Owner 已授權範圍 / 目前任務（無任務則填「等待 Owner」）。
- 正式與候選分支 HEAD / 最近已驗收 SHA / 備份 ref / 實作 commit / 成品位置及 SHA-256。
- 修改檔案與原因 / 已完成 / 未完成 / 已驗證（實玩、CI、數學或靜態分開） / 警告與未驗。
- 待辦下一步與接手者 / 未提交工作是否已保全 / 是否需 Owner 確認。
- 更新交接文件前先 fetch 並核對 remote handoff HEAD；由協調整合者只提交明確文件到 handoff/slimeidle，拒絕衝突或不確定寫入，不 force-push。純文件 commit 不另建遊戲，不把文件 SHA 當作既有 Web 成品的來源 SHA。
- 純文件更新不用建置；更新 DESIGN_LOCK.md 需 Owner 核准且寫清證據與新基準。舊備份不可移動。
- 同一問題連續兩次修復失敗，停止盲試，提交證據及替代方向給 Owner 決策。

本輪：ChatGPT 記錄 Owner 正式站驗收 OK；796614e 為穩定原始碼，1e2e95b 為對應公開 Web。沒有新的功能任務。

## 正式部署紀錄（2026-12-29 13:15–13:30 UTC，CLAW）
- 授權範圍：Owner 明確授權部署已驗收 796614e，使用原已驗收且 SHA-256 一致的 Web 成品，禁止重新匯出；完成後更新 HANDOFF.md。
- 成品取得與校驗：GitHub Actions run 52522306839（artifact 18145995073，25,904,079 bytes）下載為 SlimeIdle_796614e_Accepted_Web.zip，SHA-256＝ab3c1eb381bb91fcc690e106ea5511c6472223653d7048e570d4b84318125c75（與 DESIGN_LOCK／HANDOFF 記載一致，未過期）。解壓 11 檔；本機另存 /home/node/.openclaw/workspace/projects/backups/ 同檔同 SHA-256。
- 差異盤點：成品與部署前 gh-pages（3d4e056）僅 index.html（fileSizes.index.pck 16713820→16739772）與 index.pck 不同；其餘 9 檔位元組相同。index.html／index.js／index.wasm 未改即不缺檔案，故 gh-pages 只更新這 2 檔。
- 部署前保全：新增不可移動備份 ref backup/web-deployed-3d4e056-20261229（3d4e056）與 backup/source-deployed-ed6118a-20261229（ed6118a）；舊有 6 個備份／4 個事故／accepted-throw／accepted-grip 分支未動。
- 正式提交：gh-pages 3d4e056→1e2e95b（commit「deploy: promote exact accepted Web artifact 796614e (source 796614e, no re-export)」，僅 index.html、index.pck）；main ed6118a→796614e（ff-only 推進，無新 commit）。無強推、無 reset --hard、無 clean -fd、無 git add -A。
- 未重新匯出、未跑 Godot／測試，未觸發任何建置。
- 上線後實測（公開站，未使用玩家存檔）：Pages build status＝built（commit 1e2e95b）；https://xyzz5566-stack.github.io/slime-idle/index.html 下載 5,604 bytes，sha256 7f016f67…＝成品 index.html，GODOT_CONFIG index.pck＝16739772；index.pck 下載 16,739,772 bytes，sha256 26f39bce…＝成品 index.pck；index.wasm content-length 38,057,390、index.js 305,185 與成品同。
- 玩家存檔保護：本次僅替換靜態 Web 檔；未更動任何存檔格式／偏好 key，未清除或改寫正式站 Local Storage／IndexedDB；存檔仍由 IndexedDB 以同 origin 延續。
- 未驗：未做實機瀏覽器實玩、未驗舊存檔實際升級情境、未驗不同手機／長時間待機 Console（依規範不於容器執行 Godot；且 Owner 已實玩驗收 796614e 手感本身）。
- 待辦：等待 Owner 於正式站確認；DESIGN_LOCK.md 未更新（更新需 Owner 另行核准）；下一步若 Owner 要求更新鎖定文件再處理。
- 備註：推送憑證 helper 失效（~/.config/openclaw-git/github-token 不存在），本次以 env GITHUB_PUSH_TOKEN 經 GIT_ASKPASS 推送；未把憑證寫入 repo 或日誌。

## CLAW 核對紀錄（2026-12-29, 第一輪）
- 本輪負責 AI：CLAW。Owner 已授權範圍：只同步 GitHub、唯讀讀取 HANDOFF.md／DESIGN_LOCK.md／AGENTS.md、回報同步結果；不含任何程式或部署改動。
- 目前任務：等待 Owner 指派；無新功能。
- 同步結果（全部為 fetch 後實測）：`origin/main`=ed6118a、`origin/gh-pages`=3d4e056、`origin/candidate/slime-throw-integration`=796614e、`origin/backup/accepted-zigzag-796614e`=796614e、`origin/handoff/slimeidle`=6f47d90，皆與上方「最近已知狀態」一致。
- 本機已切到 `handoff/slimeidle` 追蹤 origin，`git status --short` 空、`git stash list` 空；未 push 任何分支，未動 main／gh-pages／candidate。
- 修改檔案與原因：僅 HANDOFF.md（記錄本次核對），commit = 見本檔案最新一筆；無遊戲程式、無 CI、無建置。
- 已驗證（靜態）：git ref／SHA 核對、AGENTS.md 與 796614ea594785bb9c38e31082120c7fc8534e34 位元組相同（sha256 764c499ebd69e718a3ba6a2c92563d662c93fb8188a611b930f251262d46743f）。
- 未驗證：未實玩、未跑 Godot／測試／匯出（依規範容器禁止）；未取得 796614e Web 成品原始 ZIP 與測試站，故未做成品 SHA-256 比對。
- 待辦下一步：仍等 Owner 明確授權才談正式部署；CLAW 目前等待指派。未提交工作：無（本文件 commit 除外）。

## Owner 正式站驗收結案（2026-12-29，ChatGPT 記錄）
- Owner 原話：「驗收OK」。此為使用者正式站整體驗收回報，不是 AI 自行測試或全套功能通過證明。
- 正式穩定原始碼 796614ea594785bb9c38e31082120c7fc8534e34；公開 Web 1e2e95b10145981f953aa2e58416aacfbdcc4898；既有成品與備份繼續保留。DESIGN_LOCK.md 不變更，地面深度拖曳仍暫緩。
- 僅更新 HANDOFF.md，無程式/正式分支/存檔/CI 改動；等待 Owner 新任務。
