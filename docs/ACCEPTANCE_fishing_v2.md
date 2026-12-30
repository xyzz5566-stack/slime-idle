# 捕魚 v2 改版｜集中靜態驗收紀錄（TASK 05）

- 驗收日期：2026-12-30（Asia/Taipei）
- 驗收基準：`a73e9e9`（TASK 04-B）＋本次 TASK 05 修正
- 分支：`handoff/slimeidle`（未部署、未觸碰 `main`／`gh-pages`／正式站）
- 驗收方式：**純靜態**（讀碼、grep 交叉比對、規則以 Python 複刻模擬）。未執行 Godot、未匯出、未實機。
- 範圍：僅本次捕魚改版涉及的檔案（TASK 02-C／02-D／02-E／02-F／03-A／03-B／04-A／04-B）。

## 1. 已通過的靜態驗收項目

| # | 項目 | 依據 |
|---|---|---|
| 1 | 魚叉數值：Lv1 命中半徑 26px、每級 +3.09px、Lv12 上限、名稱 6 段 | `data/fishing.json` `spear` 與 `FishingSystem._load_spear_config` |
| 2 | 漁網數值：Lv1 半徑 130px、每級 +18px、Lv8 上限、名稱 4 段、`score_factor 0.55` | `data/fishing.json` `net` |
| 3 | 次數池：魚叉 Lv1 20 支（+2/級→Lv12 42）、漁網 Lv1 12 張（+1/級→Lv8 19） | `pond` 區塊與 `get_spear_max`／`get_net_max` |
| 4 | 回充時間（TASK 05-A 複核後定案）：**單支魚叉 5 分、單張漁網 20 分**；`_spear_per_second()=1/300`、`_net_per_second()=1/1200`。`spear_refill_hours=1.6667`／`net_refill_hours=4.0` 只是**整池從 0 回滿**（20×5=100 分／12×20=240 分），兩者換算一致 | `FishingSystem:853-866`、`data/fishing.json` `pond` |
| 5 | 升級消耗：`cost_growth=1.55`，魚叉礦石 40 起、漁網魚 60＋金 400 起 | `data/fishing.json` |
| 6 | 永久道具：**5 件**（經 05-A 複核更正，原記 6 件為誤）、統一愛心幣、`one_time=true`、`max_stack=1`、效果鍵（`spear_radius`／`net_radius`／`spear_speed`／`spear_max`／`net_max`）皆在 `get_item_bonus` 有對應分支 | `items` 區塊、`FishingSystem:648` 起 |
| 7 | 每日限購：魚叉金幣 500/800/1200/1800/2500、之後愛心幣 20 起每階 +10；漁網每日金幣 3 次後轉愛心幣 | `RefillShop`、`buy_refill`／`buy_net_refill` |
| 8 | 超買保留：`spear_count` 不受上限截斷（28/20 合法），讀檔亦不截斷 | `buy_refill` 註解與 `_restore_from_save` |
| 9 | 船塢／捕魚分頁：`hub.gd` 玩法→`page.gd`、掛機→`FishingPanel.gd`，分頁名「捕魚」／「船塢」，預設開玩法頁 | `scripts/ui/modules/fish/hub.gd` |
| 10 | 捕魚頁版面：`_build_field_card()` 以 `SIZE_EXPAND_FILL` 吃滿、`custom_minimum_size=320` 僅防呆；頁面無捲動區、無空白標題列、無 `?` 按鈕 | `page.gd:33-71` |
| 11 | 極簡工具列：魚叉｜漁網兩半、點數字＝切換工具、＋＝浮窗入口、選中才轉亮、魚叉 <1/3 轉紅 | `_build_tool_bar`／`_refresh_tool_half` |
| 12 | 升級與永久道具只在船塢：`FishingUpgradeCards.gd` 由 `FishingPanel._build_cards()` 掛載，捕魚頁 `grep` 已無任何升級／道具卡 | `FishingPanel.gd:56`、全庫 grep |
| 13 | 音訊與教學集中全域設定：`QuickSettingsModal` 具音效開關／音量加減／大額確認／重播教學 | `QuickSettingsModal.gd` |
| 14 | 浮窗錨點：錨定＋號上方，貼邊只做水平夾擠（`_relayout`） | `RefillShopPopup.gd:254` |
| 15 | 浮窗觸控攔截：全螢幕 catcher、`_ignore_until_ms` 開場忽略、外部點擊即關、`on_page_hidden()` 自動收起、同時只允許一個 | `_on_catcher_input`、`page.gd:224-245`、`:334` |
| 16 | 浮窗沿用既有扣款：`buy_refill`／`buy_net_refill` 走 `spend_resource`，未改價格／幣別／每日限制 | `FishingSystem:731-830` |
| 17 | 連擊：成功 +1、失敗 1～2 保留、第 3 次歸零、成功歸零失敗數、10 秒閒置歸零 | `_resolve_combo_op`／`_tick_combo_idle` |
| 18 | 單次結算：三條呼叫路徑（魚叉命中／魚叉飛完未中／撒網爆開）皆經 `_resolve_combo_op(op_id, …)`，同 `op_id` 直接 return | `FishingSystem:1824-1827` |
| 19 | 黃金時間：第 7 次成功啟動、黃金中成功重設為 10 秒（不累加）、失敗 1～2 不影響、第 3 次立即結束、自然逾時歸零 | `_start_golden`／`_refresh_golden`／`_end_golden`／`_tick_golden` |
| 20 | 倍率：`_apply_gain` 只對 `fish` 乘 `_next_success_yield_mult()`，第 7 次本身也吃 ×2；愛心幣／分數／稀有材料不動；固定值不疊乘 | `FishingSystem:_apply_gain` |
| 21 | 計時分離：`_tick_combo_idle` 在黃金期間直接 return，`_tick_golden` 只處理黃金窗口；兩者都用 `Time.get_ticks_msec` 真實秒 | `FishingSystem:270`、`:1735` |
| 22 | 特效不影響操作：`FishingField` 全程自繪、不新增節點、`mouse_filter` 未變更、所有特效只存在於 `_draw()` | `FishingField.gd` |
| 23 | 特效資源釋放：`_pops`／`_ripples`／`_nets`／`_splashes`／`_combo_pops`／`_golden_parts`／`_golden_rings` 皆有壽命淘汰＋硬上限；`play_golden_end()` 立即 `clear()` | `FishingField.gd` |
| 24 | 訊號 arity 一致：`combo_changed(3)`／`golden_started(2)`／`golden_refreshed(1)`／`golden_ended(1)` 的唯一接收端 `page.gd` 簽名相符 | 全庫 grep（僅 `page.gd`、`AudioSystem.gd` 接收） |
| 25 | 資源路徑：本次涉及的 5 個 `preload` 全部存在 | 逐檔 `test -e` |
| 26 | GDScript 潛在解析錯誤：4 個主要檔案括號平衡為 0、無「tab 縮排混空白」、無亂碼字元、無重複函式名 | 靜態掃描腳本 |
| 27 | 存檔相容性：本次新增 `combo_chain`／`golden_*` 全為**執行期狀態**，未寫入 `SAVE_SECTION_ID="fishing"`；舊存檔不需要 migration | `_push_save_section`／`_restore_from_save` 對照 |
| 28 | 黃金時間與 FeverSystem 的關係：`open_window`／`refresh_window`／`close_window` 只動 `active_until`，`_process` 收尾照舊；漁港頁無 `FeverBar`，不會留下死進度條 | `FeverSystem.gd:233-268` |

## 1-A. 定案數值複核（TASK 05-A，2026-12-30）

以下六組規格與 `data/fishing.json`／`FishingSystem` 實際值逐項比對，**全部相符**：

| 項目 | 規格 | 實際值 | 出處 |
|---|---|---|---|
| 魚叉半徑 | Lv1 26 / Lv12 60，寬鉤 +22 | 26.0 / 60.0 / +22（滿配 82） | `spear.base_hit_radius=26`、`radius_per_level=3.0909…`（26+3.0909×11=60.0）、`wide_hook.value=22` |
| 漁網半徑 | Lv1 130 / Lv8 256，廣口網 +120 | 130.0 / 256.0 / +120（滿配 376） | `net.base_radius=130`、`radius_per_level=18`（130+18×7=256）、`wide_net.value=120` |
| 魚叉投射速度 | 620，道具 +15% → 713 | 620.0 → 713.0 | `spear.travel_speed=620`、`spear_speed.value=0.15`、`get_spear_speed()` |
| 魚叉容量 | 20～42，備用魚叉 +32 | 20（+2/級→Lv12 42）；+32 → 滿配 74 | `pond.spear_max=20`、`spear_max_per_level=2`、`spare_spear.value=32` |
| 漁網容量 | 12～19，備用漁網 +4 | 12（+1/級→Lv8 19）；+4 → 滿配 23 | `pond.net_max=12`、`net_max_per_level=1`、`spare_net.value=4` |
| 單次回充 | 魚叉 5 分／漁網 20 分 | 300 秒／1200 秒 | 見下 |

**1.5h／8h 的語意澄清（本次已修正為一致）**
- 舊值 `spear_refill_hours=1.5`、`net_refill_hours=8` 指的是**整池從 0 回滿**，換算單支＝1.5h×60/20＝**4.5 分/支**、單張＝8h×60/12＝**40 分/張**，與定案的 5 分／20 分不符。
- 已改為 `spear_refill_hours=1.6666666666666667`（20 支×5 分＝100 分）、`net_refill_hours=4.0`（12 張×20 分＝240 分），
  並將 `_spear_per_second()`／`_net_per_second()` 直接改為常數 `1/300`、`1/1200`，
  讓**單支／單張間隔不再隨等級或永久道具變動**（買備用魚叉只加容量，不會稀釋每支間隔）。
  兩處換算一致（速率 × 基準上限 = `refill_hours`）。

**第 6 件永久道具：目前不存在**
- `data/fishing.json` 的 `items.list` 實際只有 5 件：寬鉤 150／廣口網 250／魚叉加速 300／備用魚叉 400／備用漁網 500（總價 1600，與 `_comment` 相符）。
- 追溯 git：`8ed3b48` 及更早為 4 件（寬鉤 3000／廣口網 5000／備用魚叉 8000／備用漁網 12000，金幣計價）；
  `37f1fb7`（rebalance）改為現在這 5 件並改成愛心幣；**歷史上沒有出現過第 6 件**。
- 因此「第 6 件既有道具」在程式與資料中都不存在，依指示**未新增也未刪除**任何道具。

## 2. 本次發現並修正的問題

| # | 問題 | 影響 | 修正 |
|---|---|---|---|
| F1 | **捕魚音效重複播放**：`AudioSystem._connect_sources()` 已把 `fish_shot` 接成 `catch_fish()`（固定 1.0 音高），TASK 04-B 又在 `page.gd` 另接一次 `_on_fish_shot_sfx()` 播 `play("catch", pitch)` → 同一條魚兩個音高同時響 | 實機聽感＝破音／金屬感，且多魚時音量暴增 | 音效**只保留在 `AudioSystem`**：改綁 `combo_changed`（一次操作只發一次，天生多魚不疊播、且帶的是結算後的連擊數），`catch(combo)` 依連擊換算 pitch（上限 1.6），`pos==Vector2.ZERO` 或 `combo<=0` 直接不播；移除 `page.gd` 的重複接線與 `_on_fish_shot_sfx`、`_last_catch_sfx_at` |
| F2 | **升級列訊號 arity 不符**：`FishingUpgradeCards._connect_signals()` 用同一個 2 參數 `_on_changed(a,b)` 接 `spear_changed(3 參數)`／`net_changed(2)`／`item_changed(2)`，且 `is_connected` 對 lambda 判斷不可靠 | 船塢升級魚叉後 emit 3 參數 → Callable 參數不符報錯，升級列不刷新（玩家要離開再進來才看到新等級） | 拆成 `_on_spear_changed(3)`／`_on_net_changed(2)`／`_on_item_changed(2)`，各自呼叫 `refresh()` |
| F3 | `page.gd` 檔頭註解仍寫「＋底部工具列 → 升級 → 道具」 | 文件误导後續接手者 | 依 02-E 現況改寫為「池塘吃滿＋工具列；升級／道具在船塢、音訊教學在全域設定」 |
| F5 | 回充規格不符：`1.5h/8h` 等於 4.5 分/支、40 分/張，與定案 5 分／20 分不符 | 玩家實際等待時間比規格短 10%／長 100% | 改 `spear_refill_hours=1.6667`、`net_refill_hours=4.0`，速率改常數 `1/300`、`1/1200`；已驗算整池 100 分／240 分 |
| F4（複核） | `FishingField` 陣列上限原用 `Array.slice()` 截斷 | 每次超限都配置新陣列；高頻連擊時多餘配置 | 已於 04-B（`a73e9e9`）改為 `while size > MAX: remove_at(0)`；本次複核 4 處上限全部走同一寫法，無殘留 `slice()` |

## 3. 尚需實機驗收的項目

1. 捕魚頁池塘在 1080×1920／手機瀏海機的實際吃滿高度與工具列觸控手感。
2. 浮窗錨點在極窄螢幕貼邊時的夾擠位置、以及「點外部關閉」是否會誤關（開場 250ms 忽略是否足夠）。
3. 跨幣別扣款（金幣次數用完同批轉愛心幣）與**中途部分購買成功**（非原子交易）的體感與提示文字。
4. 船塢升級列版面（長名稱換行）與升級後回捕魚頁的數字同步。
5. 連擊水花／連擊數字與既有分數飄字（`_pops`）在同一點同時出現時的視覺衝突。
6. 黃金柔光透明度（0.05～0.10）是否過亮、是否影響魚群辨識；結束淡出 0.7 秒是否自然。
7. 音效實聽：`catch` 連擊升調是否過尖、`golden` 34ms 級啟動音是否夠「開啟感」、6 個並行播放器是否足夠。
8. 背景分頁／切頁時 `_process` 節流下的黃金時間收尾時機（是否延後結束）。
9. 多人同時觸控（兩指射魚＋撒網）時 `_gui_input` 與拖曳捲頁是否衝突。

## 4. 缺少的美術及音效素材

- **美術**：捕魚頁目前**完全沒有圖像素材**——魚、魚叉、網子、水花、金環、連擊字全是 `_draw()` 程式繪製；`assets/ui` 只有 `icons`／`resources` 通用圖示。
  若之後要換成美術稿，需要：魚體 sprite（各稀有度配色，含游動 2～4 幀）、魚叉投射物、漁網張開圖、命中水花序列（4～6 幀）、黃金時間粒子貼圖。
- **音效**：目前**沒有任何音檔**，全部由 `AudioSystem._synthesize()` 用波形合成（專案規則禁止額外載入資源檔）。
  若 Owner 要改用真實音檔，需要（檔名建議／用途）：
  - `assets/audio/sfx_fish_catch.ogg`（捕魚成功短音，需支援 1.0～1.6 變調不破音）
  - `assets/audio/sfx_golden_start.ogg`（黃金時間啟動，約 0.4～0.8 秒上揚音）
  - `assets/audio/sfx_golden_refresh.ogg`（刷新輕提示，約 0.1～0.15 秒）
  - 選用：`sfx_net_cast.ogg`（撒網出手）、`sfx_spear_throw.ogg`（魚叉出手）
- 目前缺素材**不阻塞**任何功能：合成音效與程式繪圖都能正常運作。
