# 專案開發規範（SlimeIdle / Godot 4.5 / GDScript）

> 這份文件是本專案的**唯一開發準則**。任何後續任務都必須以此為準；
> 若規範與舊程式碼衝突，以本文件為準並順手修正舊碼。

## 0. 自動化交付與防爆記憶體規範（最高優先級）

1. **本機／容器不得自行執行 Godot（含測試、匯入與匯出）**：
   禁止 `--export-pack`、`--export-release`、`--export-debug`
   以及 APK/AAB 打包（含 Web）。本容器記憶體約 661 MiB，
   連 `--export-pack` 都會被 kill，不必再嘗試。
2. **先同步候選分支，不自動推 main**：改動按需提交至獨立候選分支；
   未驗收及未獲 owner 明確上線授權前，禁止更新正式分支或網站。
3. **雲端建置與正式部署分離**：`.github/workflows/deploy-web.yml` 僅手動產生候選 Web 成品，
   不自動推送 `gh-pages`。驗收通過後使用同一份已封存的 Web 檔案部署，
   不重複匯出。正式網址 `https://xyzz5566-stack.github.io/slime-idle/`。
   容器不得執行 Godot 或產生新的引擎發行檔。
4. **兩次失敗即停損**：任何指令**連續失敗 2 次**立刻停止並回報原因，
   嚴禁反覆試錯或自行猜測環境底層參數。
5. **精簡回覆**：單輪回覆保持精簡，不要輸出冗長思考過程或貼出整份未修改的程式碼。
6. **精準讀檔，禁止全檔掃描**：改程式碼前先用 `grep` / `rg` 找目標函式與行號，
   只讀目標區塊前後 30 行；禁止一次讀整個大檔或無關目錄。
7. **禁止無意義重跑全套測試**：改哪個模組就跑該模組的測試檔
   （例如只改 UI 就不重跑全部 180+ 測試），僅重大架構變更才跑全套。
8. **改檔前先輸出 3 行以內計畫**：先確認修改點再動手，
   禁止反覆試寫、大面積重構或印出整份檔案。
9. **極簡結案回報**：完成後回報控制在 150 字內，
   只條列「改了哪些檔案＋核心改動＋測試結果」，不長篇解釋原理。

## 0A. Owner 確認的八項開發規範（2026-12-29；優先於舊流程規則）

1. **理解與目標**：開始實作或給出修復方案前，以兩句話複述目標與底層結構／方法。
2. **隱性假設**：列出尚未明確確認的前提，例如長度、重疊、變形、效能與相依模組。
3. **極端情境與翻車點**：先假設方案會失敗，列出最可能崩潰或失真的 2～3 個風險及驗證方式，包括最大拉長、急轉彎、連續變形與模組互動。
4. **替代方案對照**：比較至少一條合理替代路線的穩定性、代價與擴充性；重大架構／跨模組／物理／存檔／部署改動須等待 owner 確認路線再實作。純數值或小型局部改動可簡化四點，但不可忽略風險或突破範圍。
5. **修改範圍控制**：實作前列出預計修改的檔案及函式，只做必要局部修改，不擅自重構無關模組，不破壞已驗收功能。
6. **版本隔離與回退**：新功能與修復必須在獨立候選分支進行，保留穩定原始碼及與其對應的 Web 成品備份、提交 SHA、回退點。未經 owner 驗收及明確上線授權，禁止更新 main、gh-pages 或正式網站。禁止強制覆蓋歷史；先備份再部署。首次穩定基準原始碼為 `1b64c18`，對應 Web 成品 `863d885`；不得清除或改寫玩家正式存檔。
7. **驗收證據與省資源**：GitHub Actions 成功不是實際遊戲驗收。會影響遊戲的修改才做一次必要的雲端匯出，先檢查解析／啟動與相關單元測試，再以獨立 localhost 網址或獨立測試站使用 HTML/WASM 成品做相關功能、待機 Console、分頁、存讀檔及退化檢查；不讀寫正式站存檔。通過後封存並直接部署完全相同的 Web 成品，不重新匯出；純文件、交接或不影響成品的變更無需建置。每次只驗本次改動涉及的功能，除重大架構變更外不跑全套；未驗證項目必須明列，不得假稱通過。
8. **停損機制**：同一問題首次失敗後最多修復一次，第二次失敗即停止盲目修改，呈報證據與未確認原因，重新評估替代方案並等待 owner 確認，避免無限試錯及消耗額度。

## 0B. 原型保真移植與 CLAW 交接補充（Owner 指示；0A 同等優先）

### 原型是行為基準，不是僅供參考的示意圖

- 使用者已完成調校並驗收的 HTML／JavaScript 原型是手感、物理、動畫及互動的唯一行為基準。先保留原始檔及版本，禁止改原型來遷就 Godot。
- 原型尚未提供時，只能列出待確認項目及讀取現有程式；禁止憑印象重寫、假設參數或宣稱移植完成。取得原型後先唯讀對照 `SlimeView.gd` 與相關輸入/物理函式，再依 0A 提出方案、等 owner 確認。
- 移植時保持原始公式、常數、運算順序、時間步進、插值、隨機規則、動作曲線及事件順序。不可擅自「優化」、「改善手感」或重新調參。只在引擎差異確有必要時做等價轉換；逐項列出來源、目標、單位與理由，任何有意改變行為須先獲 owner 同意。
- 專門比對：座標/縮放、像素與世界單位、delta 秒或毫秒、物理更新頻率、滑鼠/觸控取樣、投擲初速、重力、阻尼、碰撞法向、反彈、地面摩擦、速度上限、急停及連續變形。不要把畫面縮放誤當物理縮放。
- 優先沿用已驗收的物理邏輯；將畫面、輸入、物理之間的轉換隔離在必要接點。不可為了「拆模組」大改穩定類別、ArrayMesh 拓撲或現有美術資產，除非有明確證據及 owner 批准。
- 驗收應使用相同初始位置、速度、角度、觸控輸入、碰撞條件及時間點，對照軌跡、落地、反彈、速度衰減、形變與收回；容許差異由 owner 確認。先以純數學/資料紀錄比對，不以截圖相似替代行為驗證。只在確有需要時產生一次候選 Web 成品。未證實等價不得要求 owner 重新打磨手感。
- 記錄已驗收的公式、參數與來源版本；後續變更只改明確指定部分，其他已定案行為維持不變。

### 省額度與防止錯誤版回流

- 每次開工先讀本規範、`git status --short`、目前分支與最近三個 commit，再核對已知穩定備份與 GitHub 現況；禁止把 CLAW 崩潰前的舊工作樹、未提交修改或舊建置直接同步至正式版。發現分支落後、衝突或未提交修改先保全並報告，不可 `reset --hard`、`clean -fd` 或強制推送。
- 源碼穩定基準：`1b64c18`；已驗收 Web 成品：`863d885`。正式上線時的源碼提交為 `e87fc8d`、網頁提交為 `3d4e056`。這些是歷史定位點，不假設遠端 HEAD 永遠不變；開工必須重新核對。
- 備份分支：`backup/stable-20261229-1b64c18`、`backup/web-stable-20261229-1b64c18`、`backup/pre-stabilization-20261229`、`backup/web-pre-stabilization-20261229`。不得刪除、移動或覆寫。
- 不掃描整個專案、不安裝大型軟體、不重跑全套測試。只找相關函式及必要上下文；同一個小改動最多使用一次必要的候選匯出，若失敗先讀確切日誌，修正後才可再建置，兩次失敗即停損。純文件變更不匯出。
- 新功能始終先做候選分支，正式推送需 owner 明確授權。手動候選工作流程只建置成品，不部署；驗收時使用獨立 URL（含不同 origin 的 localhost）及獨立測試存檔；不可清除正式站 Local Storage／IndexedDB。不要把本機測試成功直接等同舊正式存檔相容。
- 上線使用實際驗收過且校驗一致的 Web 成品；須核對來源 SHA、成品 SHA、備份及正式網址載入的資源。不重新匯出、不跳過驗收、不強制改歷史。Actions 綠燈、靜態檢查、實際遊玩三者分開回報。
- 回報使用「改動檔案與原因 / commit / 已驗項目 / 未驗項目 / 下一步」，簡短但不可隱瞞警告、失敗、未驗證功能或自行決定的變動。不得捏造測試結果；出現錯誤立即保留完整日誌，追查根因，不用靜默吞錯冒充修好。
- 如 owner 指示交接或驗收，而非修改程式，僅交接／唯讀檢查，不自行加功能或推出新版本。

## 0C. 低 Token 開發模式（Owner 2026-12-30 定案；與 0／0A／0B 併用，不重複條文）

本節只記錄與前述規範的**差異**；未寫到的部分一律沿用 0／0A／0B。

1. **沿用上下文**：已掌握的檔案與結論不重讀、不重新掃描；只對「本次確定要改」的函式用 `grep`／指定行號精準定位。
2. **先讀索引與交接**：新工作階段開工前依序讀 `PROJECT_MAP.md`（功能索引：檔案路徑／主要函式／
   必要依賴）與 `HANDOFF.md`（最新 commit、已完成、未完成、下一步），用它們直接跳到目標檔案，
   不為了「先熟悉專案」而掃描目錄或整份程式。索引只增量更新相關段落，不重新建立；
   未知項目留空，不臆測補齊。
3. **合併搜尋**：一次 `grep`／`rg` 撈多個關鍵字（`-e A -e B`），不要為同一個目標連續開多次搜尋。
4. **定位停損**：同一個修改點連續 10 次搜尋或讀檔仍未定位，立刻停止並回報
   「已搜尋的關鍵字／檔案範圍／目前假設」，等 Owner 指示，禁止繼續盲掃或改猜測位置。
5. **範圍失控先回報**：發現任務範圍持續擴大（例如原本一個小改動變成跨模組／跨系統、
   需要改存檔格式或部署），先停下回報並列出新增範圍，不自行擴張實作。
6. **正確性優先於省 Token**：不得為了節省 Token 省略必要的正確性驗證——
   靜態檢查、該模組相關測試、規範要求的驗收證據與「未驗項目」揭露一律照做；
   省的是重複掃描與重複驗證，不是省掉該做的檢查。
7. **小改優先**：優先沿用既有類別、函式與資料來源；能改 3 行就不要改 30 行，不順手重構相鄰程式。
8. **功能索引漸進補充**：需要「這功能在哪」時就地增量更新 `PROJECT_MAP.md` 對應段落
   （專案總覽），模組細節可再記到 `PROGRESS.md` 或模組註解；不為建立索引而全面掃描。
   **每次完成任務只增量更新相關段落，不重新建立整份索引。**
9. **驗證去重**：同一改動只驗一次（靜態檢查＋該模組相關測試）；不重跑已綠燈的檢查，不改完就立刻重驗下一輪。
10. **回報格式固定**：只寫「變更檔案／已驗項目／風險與未驗項目／commit hash」，不貼未修改程式碼、不寫推導過程。
11. **停損上報**：重大依賴變更、規格衝突、同一問題首次失敗後修復一次仍失敗、或達 §19 診斷上限，立即回報等 Owner；其餘自行沿既有架構推進。
12. **交付紀律不變**：禁止本機 godot／匯出／serve；依 §0D 僅推送獲指派的任務分支，`handoff/slimeidle` 由 ChatGPT 協調經審查的整合與文件更新；main、gh-pages 與正式站需 Owner 明確授權。

## 0D. CLAW／Gemini 共用開發與交付（Owner 2026-12-30 同意）

本節補充 §0A／0B／0C、§19，統一分工及分支規則，不解除原有安全／設計鎖。兩個 AI 適用相同標準，初期按預估工作量各半分配，不按任務件數硬拆；品質、耗用與返工依實際紀錄調整。

1. **Owner／ChatGPT／工程師**：Owner 決定需求、實玩及上線；ChatGPT 先讀 GitHub、定位依賴、按需拆分、指派、審查差異及協調整合；CLAW、Gemini 均可實作玩法、UI、數值及修復。高風險改動仍遵守 §0A／§19，必須另獲 Owner 授權。
2. **任務契約**：每次派工必列任務編號、負責 AI、基準 SHA、分支、需求、允許修改檔案／函式、已知依賴、禁止範圍、驗證與完成條件；已確認事實不重複探索。若本機與基準不符、缺少必要資料或需擴大範圍，先保全並回報，不強制覆蓋。
3. **版本／所有權**：`main` 是已驗收正式原始碼，`gh-pages` 是正式成品；`handoff/slimeidle` 是共同開發整合與交接分支，不等同已驗收。每個任務由單一負責人自最新已核對、明確指派的整合 SHA 建立獨立 `task/claw-<id>` 或 `task/gemini-<id>` 分支（不得從舊 main 遺漏尚未發布工作）。平行任務用獨立工作目錄／worktree；重疊檔案、共用 API 或相依任務改依序進行。同一功能不交兩人重複修改。
4. **工作前確認**：讀最新版 AGENTS、HANDOFF、PROJECT_MAP，必要時 DESIGN_LOCK；先核對工作樹、分支、最近三筆 commit、遠端基準。兩 AI 不共用未提交工作，不能代替另一方清除或重設本機檔案。切換 AI 前先保全並更新交接。
5. **精準搜尋與停損**：從索引及任務提供的函式直接定位，合併關鍵字、只讀必要上下文；必要依賴未明則限定範圍查證，不因省 Token 省略正確性。首次失敗後只修復一次，第二次失敗即停止；同任務定位／診斷達 10 步仍未解決即回報，不以更換 AI 逃避停損。重大跨系統探索先說明必要範圍及成本，等 Owner 確認。
6. **交付與整合**：工程師只提交本次指定範圍至指派任務分支，回報 commit、差異、已驗／未驗及風險。ChatGPT 核對基準、差異與衝突後協調整合至 handoff；不得自行合併另一任務、推送 main／gh-pages 或部署。任務索引及 HANDOFF 由整合者集中更新，避免平行分支同時改共用文件。
7. **必要驗證一次**：靜態檢查與相關測試依 §0A／§0C；相關任務可在整合後一次雲端候選建置並由 Owner 一起實玩，不重複匯出。純文件不用建置。測試專用資源旗標須與正式發布隔離，驗收成品須記錄來源 SHA、artifact 與校驗值；帶測試資源的成品不得發布正式站。正式成品必須由 Owner 驗收、核准並以同一份封存成品發布。
8. **簡明回報**：只列任務、改動檔案、commit、驗證證據／未驗／風險、下一步；相互衝突的舊字數限制不得用來省略重要證據。HANDOFF 的現況／任務表優先於歷史段落；規章仍以 AGENTS 為準。

## 1. 純程式碼架構

- 引擎：**Godot 4.5 stable**，語言：**純 GDScript**。
- **嚴禁建立或修改任何 `.tscn` / `.tres` 檔案。**
- 所有場景節點與 UI 必須完全透過 GDScript 動態生成
  （`Control.new()`、`add_child()`、`queue_free()`）。
- `tests/*.tscn` 是測試的啟動殼（單節點，掛 `Test*.gd`），屬於測試設施，
  不是遊戲場景；但仍**不得**在裡面放 UI 節點或當成 UI 開發方式。
- 唯一遊戲場景例外：`scenes/Main.tscn` 是專案的**啟動殼**（單節點，掛 `UIRoot.gd`）。
  Godot 需要一個 main scene 才能開機，此檔不視為「建立場景」，
  但**不得再往裡面加節點、也不得新增其他 `.tscn`**。
- 禁止使用編輯器建的 Theme 資源；樣式一律走 `UIStyle.gd`。

## 2. 直屏 UI 與字型規範

- 設計基準解析度：**1080 × 1920**（Android 直屏），Web WASM 共用同一份 UI。
- 所有動態生成的 UI 節點必須正確設定 `anchor` 與 `size_flags_horizontal` / `size_flags_vertical`，
  確保在手機與瀏覽器上都不會擠壓或溢出。
- 版面留白一律使用 `UIStyle.SAFE_TOP` / `SAFE_BOTTOM` / `PAD` / `GAP`，不要自己發明數字。
- 配色與字型**只能**透過 `UIStyle` 取得：
  - 顏色：`UIStyle.MINT` / `TEXT_LIGHT` / `CARD` … 等常數。
  - 字型：`UIStyle.get_font()`，粗體用 `UIStyle.get_bold_font()`
    （以 `FontVariation` 拉 `wght` 軸，軸標籤 `0x77676874`）。
  - **禁止額外載入任何字型檔**，也禁止 `load("res://assets/fonts/...")` 直接取用。
- 按鈕狀態會變動時，必須呼叫 `UIStyle.apply_button_style(node, bg, text_color)`
  重新上色；只改 `text` / `disabled` 會留下「假禁用」外觀。

## 3. 數據與邏輯分離

- 所有配方、作物、魚種、礦石階級、建築升級消耗與數值成長公式參數，
  一律放在 `res://data/*.json`。
- **腳本中禁止寫死數值（Magic Numbers）**：
  讀取時給的 fallback 必須是「明顯的預設常數」或 0，不可當成平衡數值來源。
- 新增資料時：先改 JSON，再讓系統讀取；不要在 GDScript 裡加 `if id == "xxx"` 的特例。

## 4. 存檔與 WASM 相容性

- 所有持久化狀態必須經由 `GameManager` 的
  **JSON → UTF-8 → XOR → Base64（+ `SID1` 標頭與 SHA-256 校驗）** 流程，
  寫入 `user://savegame.dat`，並維護 `user://savegame.bak` 備援。
- 檔案寫入 / 重新命名必須考慮 **Godot Web Export（Emscripten IndexedDB 虛擬檔案系統）**：
  - 寫入後呼叫 `FileAccess.flush()`，確保資料真的落盤。
  - `DirAccess.rename_absolute()` **前**若目標檔已存在，先 `DirAccess.remove_absolute()` 再 rename。
  - rename 失敗時要有 fallback（直接覆寫主檔），不可讓存檔整個失效。
- 任何新增的存檔欄位，都要在 `_migrate()` / `_apply_save_data()` 裡補上預設值，
  確保舊存檔可升級。

## 5. 自我驗證

- 修改會影響遊戲的程式碼後，透過 GitHub Actions 雲端執行必要的啟動檢查（不得在本機／容器執行）：

```bash
godot --headless --quit
```

  確認沒有 GDScript 語法或型別錯誤；僅有必要時重跑測試，遵守 0A 的停損與驗收規則。
- 動到系統邏輯時，另外跑 `tests/` 下的 headless 測試（各 `project_*.godot`）。
- 僅在隔離的雲端測試環境，測試前可清理專用測試資料 `~/.local/share/godot/app_userdata/SlimeTest*`（禁止碰玩家正式存檔）：
  測試會讀到上一次執行留下的 `savegame.dat`，殘留進度會讓「初始狀態」斷言整批失敗。
- 在暫存目錄跑測試前要先 `--import`，否則 `class_name`（`UIStyle` 等）快取不存在，
  整份測試會以 Parse Error 失敗而不是真的執行。

## 6. 命名與結構

- Autoload 順序固定：`GameManager` → `StageSystem` → `CookingSystem` → `BattleSystem`
  → `MiningSystem` → `FishingSystem` → `HomesteadSystem` → `TerritorySystem`。
- 系統腳本放 `scripts/`，UI 放 `scripts/ui/`，頁面模組放 `scripts/ui/modules/<id>/`。
- 新增頁面時：建 `scripts/ui/modules/<id>/module.gd`，並把路徑加進
  `data/ui_modules.json`（Web 匯出後 `DirAccess` 無法列舉 `res://`）。

## 7. 掛機面板與「玩法 / 掛機」雙頁

- 四個掛機模組（`mine` / `fish` / `cook` / `home_stead`）的自動化面板
  一律繼承 `scripts/ui/modules/shared/AutoPanel.gd`，不要各自重寫骨架。
  子類別只覆寫 `_panel_title()`、`_systems()`、`_build_cards()`、`_refresh_all()`。
- 同一模組若同時有手動玩法頁與掛機面板，`module.gd` 的 `PAGE_SCRIPT`
  指向該模組的 `hub.gd`（繼承 `ModuleHub`），由它疊放兩份內容並切 `visibility`；
  不要為了兩份內容多佔一格底部導覽。
- `ModuleHub` 會把內層設成 `embedded = true`：`UIPage` 與 `AutoPanel` 在
  `embedded` 時不畫自己的標題列／資源列／導覽列，也不再加一次 `PAD`
  邊界（外框已經留過，重複會出現雙標題與兩倍縮排）。

## 8. 開發用時間加速（`data/dev_config.json`）

掛機遊戲的驗證成本幾乎都在「等」：等 8 小時看離線結算、等 30 分鐘看體力、
等作物成熟。因此專案內建一個**純文字檔**控制的虛擬時鐘，正式版預設關閉。

- **唯一時間來源**：`GameManager.now_unix()`。
  任何系統、UI 想拿「現在幾點」都必須經由 `GameManager`，
  禁止直接呼叫 `Time.get_unix_time_from_system()`（`GameManager` 內部除外）。
  各系統既有的 `_now()` 已經是薄包裝，新程式碼照這個模式寫。
- `dev_config.json` 的 `enabled=false` 時，`now_unix()` 完全等於系統時間，
  行為與沒有這個功能一模一樣——**上架前確認這裡是 `false`**。
- `time_scale`：1 真實秒 = N 遊戲秒（`_process` 依 delta 累加偏移）。
- `warp_seconds`：啟動時一次性往前跳；採「增量」語意
  （改成 8h 跳 8h，再改成 16h 只再跳 8h），要歸零就刪 `user://dev_clock_state.json`。
- 偏移會寫進 `user://dev_clock_state.json`，所以關掉遊戲再開會延續，
  不會因為重啟而讓成熟中的作物倒退。
- 離線結算、體力回復、作物成熟、週預算換週、每日出戰鎖全部走同一個時鐘，
  改時間就能一次驗到全部。

指令（專案根目錄）：

```bash
GODOT=/tmp/Godot_v4.5-stable_linux.x86_64
$GODOT --headless --path . -s tools/dev/dev_time.gd -- status
$GODOT --headless --path . -s tools/dev/dev_time.gd -- on 60      # 60 倍速
$GODOT --headless --path . -s tools/dev/dev_time.gd -- warp 8h    # 跳 8 小時
$GODOT --headless --path . -s tools/dev/dev_time.gd -- off
$GODOT --headless --path . -s tools/dev/dev_time.gd -- reset      # 關加速＋清存檔
```

無畫面模擬器（不開 UI、不開瀏覽器，直接在終端機看數值曲線）：

```bash
$GODOT --headless --path . -s tools/sim/sim.gd -- --days=7 --step=900
# 產出 tools/sim/out/sim_report.md（每輪資源、等級、每小時淨收益）
```

`sim.gd` 每輪做的事等於一個真實玩家：離線 → 回來 → 領取 → 升級 → 再離線。
它只動資料層，不會產生任何 UI，因此可以在 CI 或純終端環境跑。

## 9. 經濟分區（每個區塊只產自己的東西）

**唯一原則：一個資源只有一個產地。** 打怪不會掉農作物，釣魚不會噴礦石，
家園種不出魚。跨區漏出會讓每個系統都變成裝飾（玩家不必挖礦也能有礦）。

- 資源定義只在 `data/resources.json`；`ResourceDB`（Autoload，排在 `GameManager`
  **之前**）負責讀取與查詢。新增資源 = 改 JSON，不要改程式。
- 產地規則在 `data/resource_rules.json` 的 `producers`。系統要發資源前呼叫
  `GameManager.add_resource_from(source_id, key, amount)`；越界會 `push_warning`
  並忽略，不會默默寫進背包。
- **`gold` 只由戰鬥產出**（`domain = battle`）。唯一例外：礦坑驚喜方塊的
  金幣袋（`MiningSystem._grant_surprise`，深度越深金額越高）。其他區塊的產物一律不能當錢用，
  只能拿到市集賣（`GameManager.sell_resource()` / `sell_all_sellable()`）。
  離線時的金幣也走同一條路：`GameManager._offline_battle_sweep()` 依關卡掉落表
  推算「離線期間自動掃蕩幾場」，所以離線包裹的 `gold` 一定掛在 `battle` 底下。
- 市集價目在 `data/resources.json` 的 `sell_price`（0 = 不可賣，例如金幣本身、
  榮譽、愛心幣）。市集建築升級會提高賣價（`sell_bonus_per_level`，每級 +5%）。
- 目前的分工：

| 區塊 | 產出 | 消耗 |
|---|---|---|
| 戰鬥（`stage`） | **金幣**、肉類、皮革 | 體力／入場費 |
| 挖礦（`mine`） | 礦石 | 鎬子能量、工具 |
| 釣魚（`fish`） | 魚獲 | 體力 |
| 家園（`home_stead`） | 農作物 | 種子、建材 |
| 烹飪（`cook`） | 料理（可賣）、愛心幣、屬性 | 農作／魚／礦／肉 |
| 領地（`territory`） | **只有領地榮譽** | 金幣（佔領）、榮譽（戰敗） |
| 市集（`market`） | 把上述產物換成金幣 | 產物本身 |

- 離線金幣的旋鈕只有一個：`data/balance_config.json` 的
  `battle.offline_runs_per_hour`（每小時最多掃蕩幾場，預設 6）。
  這個值決定離線收入上限，調高會直接讓金幣通膨（實測 5 天會從 6 萬變 44 萬）。

- `stage_drops` 已廢除。舊存檔由 `ResourceDB.migrate_legacy()` 依
  `resources.json` 的 `legacy_map`（肉 60% / 皮革 40%）轉換；測試會驗
  「總量不變、舊 key 不殘留」。

## 10. 領地爭奪（賽季制）

- 一季 **5 天**（`data/territory.json` 的 `season.duration_hours = 120`），
  `season.epoch_unix` 是第 0 季起算點。換季時地圖重開、對手重生。
- 地圖上除了玩家，還有 `rivals.count` 個對手（目前是 AI，佔地圖四角）。
  **真正的玩家對戰需要伺服器**；單機版用 AI 對手模擬「別人在搶」的壓力，
  資料結構（`owners` 是 `格 → 擁有者 id`）已經可以直接換成真實玩家 id。
- 兩種行動：
  - **佔領**空格：花金幣，只能點相鄰我方的格，成本隨格數成長。
  - **進攻**對手格：比「玩家戰力 vs 該對手防禦」，勝率約
    `power / (power + defense)`，並有 `power_variance` 浮動。
    贏了搶下該格並得榮譽，輸了掉榮譽。
- 玩家戰力 = `GameManager.get_player_combat_stats()` 的
  `attack × 2 + max_hp × 0.25`——所以鍛造、烹飪、圖鑑的成長會直接反映在搶地上。
- 季末依**佔領格數**排名（同分比榮譽），發放榮譽與愛心幣，**不發其他區塊的資源**。
- 離線跨季時，`_restore_from_save()` 必須**先結算舊賽季再清地圖**，
  否則玩家的地盤被清掉、獎勵也跟著消失。
- **對手會反擊**（`data/territory.json` 的 `backlash` 區塊）：
  每 `interval_seconds` 嘗試搶一格「與自己相鄰的玩家領地」，
  單次結算硬上限 `max_cells_per_settlement`（預設 3）。
  離線一週回來跟離線三小時被搶的量一樣——**上限不隨時間放大**，
  否則掛機會變成懲罰。被搶會扣 `honor_loss` 榮譽，
  進領地頁時 `take_backlash_report()` 取一次就清空（避免重複提示）。

## 11. Android 打包

- Preset 在 `export_presets.cfg`（`Web` + `Android`），產物放 `build/android/`。
- `project.godot` **必須**有 `rendering/textures/vram_compression/import_etc2_astc=true`。
  少了它 Godot 只印 `Cannot export project ... due to configuration errors` 加一行空白，
  完全看不出原因（已踩過兩次）。
- 金鑰三件套（path / user / password）要嘛全給、要嘛全空，半套會驗證失敗。
  簽章密碼用 `GODOT_ANDROID_KEYSTORE_RELEASE_*` 環境變數傳，不寫進 repo。
- 打包指令會吃 1GB 記憶體；在資源有限的機器上先把專案複製到 `/tmp` 再匯出，
  避免和執行中的遊戲程序搶記憶體被 OOM 砍掉。
- `package/unique_name = com.slimeidle.game`、`minSdk 24`、`targetSdk 35`，只打 `arm64-v8a`。
- release 金鑰：`dist/keys/release.keystore`（PKCS12、alias `slimeidle`、RSA 2048／10000 天），
  說明在 `dist/keys/keystore-note.txt`。`dist/keys/` 已進 `.gitignore`，
  另備份在 `projects/backups/keys/`。SHA-256：
  `FA:2F:10:50:AD:16:13:7A:B1:F5:AE:96:07:FD:F0:ED:4B:65:DF:E9:CB:49:72:97:97:F4:29:8F:9A:5F:81:EC`
  **這是 2026-11-29 重建的新金鑰**，舊 APK（`6e71…a124`）無法用它升級；
  上架後不可再換，務必離線備份。
- Android 匯出除了環境變數，還需要 `~/.config/godot/editor_settings-4.5.tres` 的
  `export/android/java_sdk_path`／`android_sdk_path`／`debug_keystore` 三項齊備，
  否則在 `--export-release` 前就會被 configuration errors 擋下（訊息不會指出是哪一項）。
- Web 匯出的 `404.html` 是**部署產物**，不能是 `location.replace('./index.html')`：
  GitHub Pages 對任何不存在的路徑都回 404.html，深層網址會自己餵自己造成
  「一直重新載入」。`deploy/404.html` 用 sessionStorage 8 秒鎖 + `HEAD` 探測真正站台根目錄，
  匯出 Web 後要記得 `cp deploy/404.html build/web/404.html`。
- 測試的經濟入口是 `tests/TestEconomyRunner.gd`（`-s` 執行），**不要再為測試新增 `.tscn`**。

## 12. 每日任務與圖鑑

- 每日任務在 `scripts/DailySystem.gd`，任務資料在 `data/daily.json`。
  - 事件由系統**自己訂閱**子系統訊號（`cell_dug` / `fish_shot` /
    `battle_finished` / `slot_collected`），不要叫子系統反過來呼叫每日任務。
  - 日期用 `GameManager.now_unix()`，跨日靠「日期字串不同」重置，不寫計時器。
  - 獎勵**只發愛心幣**（走 `meta` 產地）。發金幣會直接和戰鬥經濟打架。
  - 存檔區塊 `daily`；`_ensure_today()` 會補齊缺少的 quest key，
    所以新增任務不用寫遷移。
- 圖鑑頁在 `scripts/ui/modules/codex/`，只讀資料不改狀態：
  魚拓來自 `FishingSystem.get_species_progress()`，美食來自
  `GameManager.has_cooking_discovery()`，加成分解讀 `data/progression.json`
  的 `permanent_bonus`。改加成公式時，`GameManager.get_player_combat_stats()`
  與這一頁要一起看，否則玩家看到的數字和實際戰力會對不上。
- **UI 重建清單時一定要 `remove_child()` 再 `queue_free()`。**
  `queue_free()` 是延後執行，剛清掉的節點還算在 `get_child_count()` 裡，
  會出現「明明有資料卻整張卡空白」這種極難查的 bug（踩過一次）。

## 13. 關卡與內容擴充

- 關卡在 `data/stages.json`、敵人在 `data/enemies.json`，目前 10 關。
  加關卡只改 JSON：`enemy_pool` 引用敵人 id，`enemy_repeat` 讓同一批敵人重複幾輪。
- 測試**不要寫死關卡數／敵人數**，用 `>= N` 或 `get_stage_count()` 推算，
  否則每加內容就要改一堆測試。

## 14. 音效（程式合成，不載入音檔）

- `scripts/AudioSystem.gd` 在 `_ready()` 依 `data/audio.json` 合成 8 個
  `AudioStreamWAV`（方波／三角波／雜訊 + 掃頻 + 指數衰減）。
  **不要**新增 .wav/.ogg；改音色只改 JSON。
- 觸發點一律由系統訊號驅動（`cell_dug` / `fish_shot` / `slot_collected` /
  `battle_finished` / `quest_completed` / `quest_claimed`），
  不在各 UI 按鈕裡重複寫 `play()`。
- 播放器池 `max_concurrent`（預設 6），滿了就輪替最舊的；
  掛機遊戲常一瞬間爆出一堆產出，全部同時播會變噪音。
- 開關與音量存在 `user://audio_settings.cfg`（`ConfigFile`），
  刻意不進遊戲存檔：換裝置各自記，也不影響存檔遷移。
- 開關 UI 在外觀頁最上方。

## 15. 省 Token 與額度上限提醒規範（所有對話嚴格執行）

1. **自動精簡思考與輸出**：除非 owner 明確要求深入分析或排查連續報錯，
   否則一律採用精簡執行模式：禁止長篇推理與重複讀檔，
   結案回報控制在 100 字以內。
2. **上下文達標主動提醒交接**：每次任務完成後，若當前對話的上下文預算超過 120k，
   必須在結案最後一行明確輸出：
   「⚠️ 上下文已達 120k 以上，建議輸入『交接』並開新對話以節省額度」
3. **複雜任務切換提示**：若新任務涉及跨系統重構或複雜結算邏輯，
   動手前先提醒 owner 將右下角推理強度切為 Medium；
   一般數值或小功能修改則提示維持 Low 即可。

## 16. 熔斷與極簡結案（2026-12-05 追加）

1. **熔斷門檻**：單輪執行任何測試／截圖指令累計失敗超過 2 次，
   或單輪輸出 >30k token，必須立即強制停止並回報原因，
   禁止繼續重試（不得再改參數、重啟服務或換路徑硬試）。
   停止時用 <=50 字回報涉及的檔案與原因，
   並輸出：「⚠️ 觸發熔斷，請切 Medium 輸入『繼續排錯』」。
2. **精簡**：只跑對應的單元測試，不重跑全套；結案回報 <=50 字；
   上下文 >120k 時輸出「⚠️ 上下文 >120k，請輸入『交接』開新對話」；
   小修改只看 `git log -n 3`，完成大階段才更新 HANDOVER.md。
3. **禁止截圖測試**：本容器 X11／Xvfb 不可用（libXinerama 缺失、X server 連不上），
   `tests/Screenshot.gd` 與任何 `--shot=` 指令一律不執行，重試也不行。
   單元測試只在雲端執行；正式上線前另依 0A 使用實際 Web 成品驗收。
   未驗證項目須明列；容器截圖失敗不可當成程式壞掉的證據。

## 17. 極速省資源規則（2026-12-05 追加，最高優先級）

1. **測試範圍最小化**：禁止 X11／Xvfb 截圖測試（`Screenshot.gd`、`--shot=` 一律不跑）。
   單元測試**只跑本次修改對應的那一個測試檔**；
   只有「整份 TODO.md 全部勾選完畢」時才允許跑一次全套 `tools/run_all_tests.sh`。
   中途跑全套＝浪費額度，不是嚴謹。
2. **禁止整檔重寫**：任何超過 200 行的腳本不得整檔覆寫，
   一律用局部精準替換（edit／apply_patch），只改真正要改的片段。
   新建檔案不受此限，但不得藉「新建」繞過既有檔案的局部修改。
3. **先查地圖再動手**：開工先讀下面的核心路徑地圖直接定位，禁止全專案盲搜
   （`grep -r`／`find` 全樹）。地圖沒有才做一次限定目錄的搜尋，
   找到後**順手把新路徑補進地圖**，下一個人不必再找。

### 核心路徑地圖（新增核心檔請補在這裡）

| 用途 | 路徑 |
|---|---|
| 主場景／外殼組裝 | `scenes/Main.tscn`、`scripts/ui/UIRoot.gd` |
| 頁面基底／分頁外框 | `scripts/ui/shared/UIPage.gd`、`scripts/ui/shared/TabbedHub.gd` |
| 樣式與共用元件 | `scripts/ui/UIStyle.gd`、`scripts/ui/shared/{UIBridge,FloatingText,BattleView}.gd` |
| 底部導覽模組清單 | `data/ui_modules.json`（＋ `scripts/ui/modules/<id>/module.gd`） |
| 史萊姆頁四分頁 | `scripts/ui/modules/home/hub.gd` |
| 圖鑑（資料／UI） | `scripts/CodexSystem.gd`、`scripts/ui/modules/codex/page.gd`、`data/codex.json` |
| 戰鬥與關卡 | `scripts/BattleSystem.gd`、`scripts/StageSystem.gd`、`data/stages.json` |
| 類弓箭傳說即時戰鬥場地 | `scripts/BattleField.gd`、`data/battle_field.json`（測試 `tests/TestBattleField.gd`／`project_battlefield.godot`） |
| 局內三選一技能池 | `scripts/RunSkillPool.gd`、`data/run_skills.json`（測試 `tests/TestRunSkills.gd`／`project_runskills.godot`） |
| 手動戰鬥外殼（輸入/結束流程） | `scripts/ui/shared/ManualBattleView.gd`＋`UIRoot.show_manual_battle`（入口：首頁「進入手動戰鬥」／冒險頁金鍵） |
| 三選一彈窗／戰鬥 UI 回饋 | `scripts/ui/modals/RunLevelUpModal.gd`、`scripts/ui/shared/BattleView.gd`（搖桿＋瞄準線）、`scripts/ui/modules/home/page.gd`（戰鬥/掃蕩分流） |
| 釣魚／挖礦 | `scripts/FishingSystem.gd`、`scripts/MiningSystem.gd`、`data/fishing.json`、`data/ore_tiers.json`、`data/mine_cells.json` |
| 農場／烹飪 | `scripts/HomesteadSystem.gd`、`scripts/CookingSystem.gd`、`data/homestead.json`、`data/recipes.json` |
| 領地／每日／特權 | `scripts/TerritorySystem.gd`、`scripts/DailySystem.gd`、`scripts/AutoPrivilegeSystem.gd` |
| 全域狀態／存檔／戰力 | `scripts/GameManager.gd`（`get_player_combat_stats`、`calculate_offline_bundle`） |
| 等級與突破 | `scripts/SlimeLevelSystem.gd`、`data/slime_level.json` |
| 資源／掉落表 | `scripts/ResourceDB.gd`、`scripts/RareDropTable.gd`、`data/resources.json` |
| 教學 | `scripts/TutorialSystem.gd`、`data/tutorial.json` |
| 測試 | `tests/Test*.gd` ＋ 對應 `tests/project_*.godot`／`tests/Main*.tscn` |
| 全套測試入口 | `tools/run_all_tests.sh` |
| 月度賽季（資料） | `scripts/SeasonSystem.gd`、`data/season.json` |

## UI 按鈕防切字與對齊規範

- 同排或同區塊要對齊的按鈕，一律以「字數最多那顆」為基準設定完全相同的 `custom_minimum_size`（中文字按鈕至少 `Vector2(148, 52)`，每多 1 個字再加 40px 寬度）。
- 嚴禁設定 `clip_text = true`，一律保持 `clip_text = false`，確保任何狀態切換（如「升級」變「已滿級」）都完整留白不被裁切。

## 先苦後甘・模組隔離與數據驅動規範

- 【數據驅動優先】新增關卡、怪物、技能、食譜、魚種、礦物與數值平衡，一律優先擴充 `data/*.json` 設定表，禁止在 `.gd` 程式碼內硬寫死大量清單。
- 【新玩法獨立資料夾】開發全新玩法或活動（例如手動 7 小關抽卡、家園系統）時，一律在 `scripts/` 下建立獨立新資料夾（如 `scripts/manual_run/`），僅透過 `GameManager` 讀取基礎屬性與存入獎勵，嚴禁直接修改 `BattleSystem.gd` 等既有穩定核心檔案。
- 【介面區塊防呆隔離】UI 頁面（如 `stage/page.gd`）各區塊（體力條、戰況預覽、操作按鈕）必須各自獨立渲染；即使某一區塊資料為空或預覽失敗，也不可提早 `return` 阻斷下方操作按鈕的生成。

## 18. 低耗能與零報錯開發鐵律（2026-12-11 追加）

1. **按需局部修改**：僅讀取與修改指令明確指定的檔案與函式，禁止無故掃描或重構未提及的檔案。
2. **禁止 Variant 使用 `:=`**：凡字典取值、節點查詢、方法回傳等無明確靜態型別者，一律寫明確型別或 `=`，嚴禁使用 `:=`。
3. **快速差異檢查代替整檔重讀**：寫入檔案後僅用 `git diff --check` 檢查縮排與衝突，禁止整份重讀已寫入的檔案，只提交本次必要檔案並同步候選分支；正式部署須符合 0A。
4. **精簡結案**：執行完畢後結案回報不超過 20 字。

## 美術素材交付（2026-12-25 定案，未施工）

- 美術圖一律先放 `art_inbox/incoming/<日期>_<主題>/`，體檢通過才搬 `art_inbox/approved/`；施工只讀 approved。
- 規格／manifest 範本／已知待修項目見 `art_inbox/README.md`。Owner 未說施工前，禁止改遊戲檔與匯入素材。

## 19. 任務拆解與資源防爆規範（2026-12-30 追加；與 §0.4／§0A.5／§0A.8／§16／§17 併用，不重複規定）

1. **多任務強制先拆解**：使用者一次提出超過 1 個獨立需求時，先回傳拆解後的「執行清單」，
   **禁止直接改檔**；等 owner 確認要做哪一項（或授權全部照做）才動手。
   單一需求不必拆解，直接執行，避免多一輪對話。
2. **先報範圍再寫入**：沿用 §0A.5，動手前列出預計改動的檔案與影響範圍；
   涉及 `GameManager`、存檔結構、部署流程時必須明列並等 owner 確認。
3. **硬性熔斷上限**：單一問題最多修復 **1 次**（第二次失敗即停損，比 §0.4 的「兩次」更嚴）；
   同一任務的定位／診斷累計達 **10 步**仍未解決就停下來回報卡點與已收集證據，
   禁止換參數、換路徑硬試或反覆重跑消耗額度。
4. **候選匯出與使用者驗收**：改到程式碼（`scripts/`、`data/`）或介面（UI）依 §0D 提交任務分支，
   審查整合後安排一次必要的雲端候選匯出（見 §0.3／§0B：只建成品、不部署）；不影響成品的文件修改不匯出。
   **驗收權一律在「使用者」手上**。未經使用者實際遊玩並明確同意前，禁止合併進 `main`
   或發布 `gh-pages` ／正式站。GitHub Actions 綠燈、靜態檢查、AI 自測都只算前置檢查，
   **不算驗收**。驗收通過後部署的是同一份已封存成品，不重新匯出。
