# PROJECT_MAP｜功能索引（增量維護）

用途：新工作階段先讀本檔定位修改點，避免全專案掃描浪費 token。
規則：只記「檔案路徑／主要函式／必要依賴」，不貼原始碼；每次任務只增量更新相關段落，
不重新建立；本次未掌握的項目一律留空，不臆測。

基準：程式 `a5f1f5d`（handoff/slimeidle，TASK 07-E）；更新：2026-12-30。功能索引是定位提示，實作前以指派 SHA 的局部程式碼核對。

**現況：捕魚 02～07 系列已提交、待實機驗收；管理制度第二階段只更新文件。**

**維護方式**：每完成一個任務，只補／改與該任務相關的段落（新增或修訂表格列），
不重寫整份、不為補索引而重新掃描專案。段落編號不重排，以減少 diff。

---

## 0. 文件索引（開工先讀這幾份）

| 文件 | 內容 | 何時讀 |
|---|---|---|
| `AGENTS.md` | 專案開發規範；§0C 低 Token 模式（先讀索引／合併搜尋／定位停損／範圍失控回報／正確性優先） | 每次開工 |
| `HANDOFF.md` | 最新 commit、已完成、未完成、待驗收、下一步 | 每次開工 |
| `PROJECT_MAP.md` | 本檔：功能索引（路徑／函式／依賴） | 要定位修改點時 |
| `PROGRESS.md` | 逐批開發紀錄與已知未做項目 | 查歷史決策時 |
| `DESIGN_LOCK.md` | 已定案設計鎖；更新需 Owner 核准 | 動到已定案數值／手感前 |

## 1. 漁港模組外框（捕魚／船塢 雙頁）

| 用途 | 路徑 | 主要入口 | 依賴 |
|---|---|---|---|
| 模組註冊 | `data/ui_modules.json` | `fish` 項指向 `scripts/ui/modules/fish/module.gd` | Web 匯出無法列舉 `res://`，新模組必須加此行 |
| 模組入口 | `scripts/ui/modules/fish/module.gd` | `PAGE_SCRIPT = fish/hub.gd` | ModuleHub |
| 雙頁切換 | `scripts/ui/modules/fish/hub.gd` | `_gameplay_script_path()`＝捕魚頁、`_panel_script_path()`＝`FishingPanel.gd`（船塢）、`_play_tab_label()`＝「捕魚」、`_auto_tab_label()`＝「船塢」 | `scripts/ui/shared/ModuleHub.gd` |
| 雙頁骨架共用 | `scripts/ui/shared/ModuleHub.gd` | 把內層設 `embedded=true`，不重畫標題／資源列／導覽 | UIPage、AutoPanel |

## 2. 捕魚頁（手動玩法）

檔案：`scripts/ui/modules/fish/page.gd`（`extends UIPage`）

| 區塊 | 函式 | 備註 |
|---|---|---|
| 版面組裝 | `_build_body()` → `_build_field_card()` / `_build_side_cards()` | 池塘吃滿剩餘高度；升級／道具已移至船塢（§2A） |
| 池塘節點 | `FishingField.gd`（`res://scripts/ui/modules/fish/FishingField.gd`） | 自己 `MOUSE_FILTER_STOP`、`set_meta("no_drag_scroll", true)`，點水面射魚叉 |
| 工具列 | `_build_tool_bar(parent)` / `_tool_half(kind)` | TASK 07-A：168×60 長矩形置中於發射台兩側；倒數為獨立浮層，滿額隱藏 |
| 工具切換 | `_select_tool(kind)` / `_active_tool()` / `_refresh_tool_styles()` / `_refresh_status()` | 漁網＝`_field.net_mode`；拖曳撒網晶片 `DragToolChip.gd` |
| ＋號入口 | `_on_plus_pressed(kind)` → `_open_refill_popup(kind, anchor)` | TASK 02-D 起開購買浮窗 |
| 購買浮窗生命週期 | `_open_refill_popup()` / `_close_refill_popup()` / `_on_refill_buy_requested(kind, groups)` | 同時只允許一個；`on_page_hidden()` 會收起 |
| 舊購買入口（保留） | `_on_refill_pressed()` / `_on_net_refill_pressed()` | 直接買 1 次的舊路徑，仍可呼叫系統 API |
| 升級列／永久道具 | **已移出**（TASK 02-E）→ 見 §2A 共用元件 | 捕魚頁不再有下方捲動區，池塘吃滿 |
| 說明／教學入口 | **已移出**（TASK 02-F）→ 見 §5 設定入口的「捕魚教學」 | 捕魚頁不再建標題列 |

## 2A. 升級＋永久道具共用元件（TASK 02-E）

檔案：`scripts/ui/modules/fish/FishingUpgradeCards.gd`（`extends VBoxContainer`，preload 使用）

| 項目 | 位置 | 說明 |
|---|---|---|
| 建立 | `setup(host, fishing)` → `_setup_now()` | 進樹後才取 `/root/GameManager`；重複呼叫安全（`_upgrade_box` 已存在就跳過） |
| 版面 | `_build()` | 兩張卡：標題「升級魚叉／漁網」＋升級列；「道具（愛心幣・買一次永久生效）」＋道具列 |
| 升級列 | `_refresh_upgrades()` / `_upgrade_row()` | 魚叉、漁網各一列；按鈕固定 148×52，有錢亮薄荷、沒錢灰、滿級「已滿級」 |
| 道具列 | `_refresh_items()` | 走 `item_defs`、`get_item_owned()`、`item_currency`，已達 `max_stack` 顯示「已擁有」 |
| 購買／升級 | `_on_upgrade_spear()` / `_on_upgrade_net()` / `_on_buy_item()` / `_do_buy_item()` / `_item_def()` | 一律呼叫 `FishingSystem` 既有 API；愛心幣道具走 `UIBridge.confirm_hearts` |
| 訊號 | `_connect_signals()` / `_on_spear_changed()` / `_on_net_changed()` / `_on_item_changed()` | TASK 05：各訊號依參數數量分開處理後 `refresh()` |
| 對外刷新 | `refresh()` | 宿主（船塢）在 `_refresh_all()` 內呼叫 |

掛載點：`scripts/ui/modules/fish/FishingPanel.gd`（船塢）
- `const FishingUpgradeCardsScript = preload(...)`（第 4 行）
- `_build_cards()`：魚簍升級卡之後 `new()` → `add_child` → `call("setup", self, _fishing)`
- `_refresh_all()`：末尾 `call("refresh")`

## 3. 購買浮窗（TASK 02-D）

檔案：`scripts/ui/modals/RefillShopPopup.gd`（`extends Control`，`preload` 使用，無 `class_name`）

| 項目 | 位置 | 說明 |
|---|---|---|
| 建構／注入 | `setup(kind, fishing, anchor)` | `kind`＝`"spear"`／`"net"`；`anchor`＝工具列的＋號 |
| 訊號 | `buy_requested(kind, groups)` / `closed` | 購買實際動作留在頁面，浮窗不碰扣款 |
| 版面 | `_qty_row()`（－／組數／＋）、`_total_label`、`_limit_label`、`_buy_btn` 最下方 | 上限 `MAX_GROUPS=10` |
| 價格來源 | `_price_for_kind(bought_today)` → `RefillShop.price_for` / `net_price_for` | 逐組累加，金幣用完自動轉愛心幣（可混幣別） |
| 定位 | `_relayout()` | 錨定＋號正上方，水平只做必要夾擠（`EDGE_PAD`） |
| 觸控攔截 | `_catcher`（全螢幕 `MOUSE_FILTER_STOP`）、`_on_catcher_input()` | 點外部關閉；`_ignore_until_ms` 200ms 吞開窗殘留事件；`_closing` 防雙重關閉 |
| 外部刷新 | `refresh_content()` | 部分購買後由頁面呼叫重算價錢與次數 |

掛載點：`UIBridge.open_modal()` → `UIRoot.show_modal()` → `UIRoot._modal_layer`（最上層，
不推擠版面、不遮上下導覽，魚群與計時持續運作）。

## 4. 漁業系統與定價

| 用途 | 路徑 | 主要函式 |
|---|---|---|
| 漁業狀態／購買 | `scripts/FishingSystem.gd` | `buy_refill()`、`buy_net_refill()`、`can_buy_refill()`、`can_buy_net_refill()`、`get_refill_price()`、`get_net_refill_price()`、`get_refill_gold_left()`、`get_net_refill_gold_left()`、`get_refill_amount()`、`get_refill_bought_today()`、`get_net_refill_bought()` |
| 連擊（TASK 03-A） | `scripts/FishingSystem.gd` | `_resolve_combo_op(op_id, caught)`（單一結算入口）、`_tick_combo_idle()`、`get_combo()`、`get_combo_failures()`、`is_golden_ready()`；訊號 `combo_changed`／`golden_ready`；參數在 `data/fishing.json` 的 `combo_chain`（`idle_seconds`／`max_failures`／`golden_at`） |
| 黃金時間（TASK 03-B） | `scripts/FishingSystem.gd` | `is_golden_active()`／`golden_seconds_left()`／`_start_golden()`／`_refresh_golden()`／`_end_golden()`／`_tick_golden()`；訊號 `golden_started(combo, secs)`／`golden_refreshed(secs)`／`golden_ended(peak)`；參數 `combo_chain.golden_seconds`／`golden_yield_mult` |
| 黃金倍率 | `FishingSystem._apply_gain()` | `_next_success_yield_mult()` 只乘 `fish`，愛心幣等其他獎勵不動；第 7 次本身的捕獲也吃 ×2 |
| 連擊／黃金呼叫鏈 | `FishingSystem` | 魚叉命中→`_move_projectiles()`→`_resolve_combo_op(proj.id,1)`；魚叉飛完未中→`_resolve_combo_op(proj.id,0)`；撒網爆開→`_explode_net(center,radius,op_id)`→`_resolve_combo_op(op_id,caught.size())`。`_resolve_combo_op` 是唯一結算入口（同 `op_id` 去重），也是唯一啟動／刷新／結束黃金時間的地方 |
| 倍率取用點 | `_resolve_catch()` → `_apply_gain()` | `_next_success_yield_mult()` 在 `_apply_gain` 內取值，因此每條魚只結算一次；`_resolve_catch` 不得再乘一次 |
| 每幀更新 | `_process()` | 依序 `_tick_pools()` → `_tick_combo_idle()` → `_tick_golden()`；黃金中 `_tick_combo_idle` 直接 return，兩套計時互不覆寫 |
| FeverSystem 視窗 API | `scripts/FeverSystem.gd` | `open_window(domain,secs)`／`refresh_window(domain,secs)`／`close_window(domain)`；漁港以 `open_window` 開啟，`is_active("fishing")` 的魚群刷新／稀有度加成照舊生效 |
| 連擊視覺（TASK 04-A） | `scripts/ui/modules/fish/FishingField.gd` | `add_combo_splash(pos,combo)`／`add_combo_pop(pos,combo)`；自繪陣列 `_splashes`／`_combo_pops`，上限 `SPLASH_MAX=10`／`COMBO_POP_MAX=4`，壽命 `SPLASH_LEN=0.45`／`COMBO_POP_LEN=0.7`；段位 `_combo_tier()`（1～2＝0、3～4＝1、5～6＝2、7＋＝3）；全部在 `_draw()` 內畫，不建節點、不佔觸控 |
| 連擊視覺接線 | `scripts/ui/modules/fish/page.gd` | `_on_combo_changed(combo, failures, pos)`：`combo>0` 且 `pos != Vector2.ZERO` 才播；`combo_changed` 由 `_connect_signals()` 連接 |
| 黃金時間特效（TASK 04-B） | `scripts/ui/modules/fish/FishingField.gd` | `play_golden_start()`／`play_golden_refresh(pos)`／`play_golden_end()`／`sync_golden(active)`；狀態 `_golden_on`／`_golden_glow`／`_golden_parts`／`_golden_rings`／`_golden_banner`；上限 `GOLDEN_PART_MAX=14`／`GOLDEN_RING_MAX=4`；柔光 `_draw_golden_glow()` 畫在魚之前、爆點與橫幅 `_draw_golden_fx()` 畫在魚之後 |
| 捕魚音效 | `scripts/AudioSystem.gd` ＋ `data/audio.json` | 既有合成音效系統（`play(id, pitch)`，全域 `enabled`／`volume_scale`）；新增 `golden`（啟動）、`golden_refresh`（刷新）；`catch` 由 AudioSystem 以連擊換算 pitch 1.0～1.6（TASK 05 修正） |
| 音效接線 | `scripts/AudioSystem.gd` | 捕魚音效**只在 AudioSystem**：綁 `combo_changed(combo, failures, pos)`，`pos != Vector2.ZERO` 才播 `catch`，pitch 由 `catch_fish(combo)` 依連擊換算（上限 1.6）。一次操作只發一次 → 多魚不疊播 |
| 頁面音效出口 | `scripts/ui/modules/fish/page.gd` | `_play_sfx(id, pitch)`（缺 AudioSystem／缺 id 安靜跳過）只給 `golden`／`golden_refresh` 使用；`_on_golden_started/refreshed/ended` |
| 回充速率 | `scripts/FishingSystem.gd` | `_spear_per_second()=1/300`（單支 5 分）、`_net_per_second()=1/1200`（單張 20 分）；常數，不隨等級／道具變動。`pond.spear_refill_hours=1.6667`／`net_refill_hours=4.0` 僅代表整池回滿（100 分／240 分） |
| 驗收紀錄（TASK 05） | `docs/ACCEPTANCE_fishing_v2.md` | 28 項靜態驗收、4 項修正（F1 音效重複、F2 升級列 arity、F3 註解、F5 回充秒數）＋1 項複核（F4）、9 項待實機、素材缺口清單 |
| 連擊觸發點 | `FishingSystem._move_projectiles()` | 魚叉命中 → `_resolve_combo_op(id,1)`；魚叉飛完未中 → `(id,0)`（不提前判定）；撒網 → `_explode_net(..., op_id)` 內以捕獲數結算一次 |
| 次數重置 | `FishingSystem._ensure_refill_day()` | 以 `GameManager` 遊戲時鐘跨日歸零（`refill_bought_today` / `net_refill_bought`） |
| 價格階梯 | `scripts/RefillShop.gd`（`class_name RefillShop`，純函式） | 魚叉：金幣 500/800/1200/1800/2500 → 愛心 20/40/70/110/160 之後 +60；漁網：金幣 1500/3000/5000 → 愛心 30/60/100/150 之後 +60 |
| 數值設定 | `scripts/FishingSystem.gd` 讀 `data/*.json`（`spear_max`、`refill_amount`、`net_max`、`net.refill_amount` 等） | 禁止在 GDScript 寫死平衡數值 |

## 5. 設定入口

| 用途 | 路徑 | 入口 |
|---|---|---|
| 右上⚙快捷鍵 | `scripts/ui/UIRoot.gd` | `_make_utility_button("⚙", ...)` → `_open_quick_settings()` |
| 快速設定彈窗 | `scripts/ui/modals/QuickSettingsModal.gd` | 由 `_modal_layer` 掛載；內容：音效開關、音量、大額確認、重播操作教學、**捕魚教學** |
| 捕魚教學（TASK 02-F） | `QuickSettingsModal._on_fishing_help()` → `preload FishingHelpModal.gd` | 關掉設定後把說明掛到同一層 ModalLayer，沿用原有內容 |
| 右上♪音效 | `UIRoot._utility_sound_btn` → `/root/AudioSystem.toggle()` | 全域音訊唯一入口，捕魚頁不再有自己的音訊控制 |
| 玩家偏好 | `scripts/ui/shared/UiPrefs.gd` | ConfirmModal 等處 preload 使用 |

## 6. 共用樣式與外殼

| 用途 | 路徑 |
|---|---|
| 顏色／字級／按鈕樣式 | `scripts/ui/UIStyle.gd`（`fs()`、`apply_button_style()`、`panel()`、`card_container()`、`fmt_num()`） |
| 頁面基底 | `scripts/ui/shared/UIPage.gd`（`content()`、`_extra_input()`、`enable_blank_drag_scroll()`） |
| 頁面↔外殼通道 | `scripts/ui/shared/UIBridge.gd`（`toast`、`open_modal`、`confirm_hearts`、`goto_page`） |
| 彈窗基底 | `scripts/ui/modals/UIModal.gd`（全螢幕 `_dim`＋置中卡片；本浮窗未繼承，自行做錨定定位） |

## 6A. 測試資源／存檔隔離（TASK 07-E）

| 用途 | 路徑 | 入口／依賴 |
|---|---|---|
| 測試旗標 | `data/dev_config.json` | `test_unlimited_resources` 預設 false；既有 `enabled`／`unlimited_hearts` 不替代此旗標 |
| 資源定義、來源規則 | `data/resources.json`、`data/resource_rules.json` | `ResourceDB` 讀取；`GameManager.add_resource_from()` 管制產地 |
| ResourceDB 查詢 | `scripts/ResourceDB.gd` | `all_ids()`、`has(id)`、`get_definition(id)`、`name_of(id)`、`short_name(id)` |
| 測試資源補滿／消耗 | `scripts/GameManager.gd` | `_load_dev_config()` → `_apply_dev_inventory()`／`_fill_test_resources()`；`refill_test_resources()`；`spend_resource()`、`has_resources()` 依旗標分流 |
| 魚叉與漁網補滿 | `scripts/FishingSystem.gd` | `_apply_test_refill()`／`refill_all_for_test()`，只在測試旗標為 true 時生效 |
| 設定入口 | `scripts/ui/modals/QuickSettingsModal.gd` | `_build_test_section()`、`_on_test_refill_resources()`、`_on_test_refill_tools()` |
| 存讀檔 | `scripts/GameManager.gd` | `_load_dev_config()`、`save_game()`、`load_game()`、`_sync_save_paths()`、`_write_atomic()`；正式 `user://savegame.dat/.bak/.tmp`；測試 `user://dev_savegame.dat/.bak/.tmp` |
| 存檔刪除風險 | `scripts/GameManager.gd` | `delete_save()` 目前同時刪除兩組路徑；呼叫端未定位，待獨立授權及修復，不可宣稱完全隔離 |
| 候選建置 | `.github/workflows/candidate-web.yml`、`.github/workflows/deploy-web.yml` | push 特定舊候選／手動建置，不部署；既有 release settings 未檢查 `test_unlimited_resources`，待獨立授權處理 |

## 7. 尚未建立索引（本次未掌握，不臆測）

- 船塢（`FishingPanel.gd`）其餘卡片（魚王鱗片兌換、歷史累計）的細節尚未逐項記錄。
- 礦山頁 `scripts/ui/modules/mine/page.gd` 的補充入口細節（僅知存在 `_on_refill_pressed()`）：如需比照本次浮窗再補。
- 其他模組（mine／cook／home_stead）的索引尚未建立。

## 8. 本檔變更紀錄（只記文件層，程式改動看 HANDOFF／PROGRESS）

| 日期 | 任務 | 變動 |
|---|---|---|
| 2026-12-30 | 02-D.1 | 建立本檔：§1～§7 |
| 2026-12-30 | 02-D.2 | 新增 §0 文件索引、現況與維護方式；§8 變更紀錄 |
| 2026-12-30 | 02-E | 升級列／永久道具移出捕魚頁 → 新增 §2A 共用元件與船塢掛載點 |
| 2026-12-30 | 02-F | 捕魚頁 ? 按鈕與空白標題列移除；「捕魚教學」改由設定彈窗進入 |
| 2026-12-30 | 管理制度第二階段 | 更新程式基準；修正舊版面／訊號／音效描述，新增 §6A 測試資源與存檔索引 |
