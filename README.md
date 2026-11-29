# 史萊姆掛機養成

直屏 1080×1920 2D 橫向卷軸掛機養成。目前含**資料層 + 可執行的 UI 骨架**。

## 目錄結構

```
project.godot            主專案設定（Autoload、直屏解析度）
scenes/Main.tscn         主場景（根節點掛 UIRoot.gd）
scripts/
  GameManager.gd      Autoload #1  全域資料 / 存檔 / 離線 / 後追計算
  StageSystem.gd      Autoload #2  關卡、掉落、進度
  CookingSystem.gd    Autoload #3  配方、烹飪欄位、收成結算
  BattleSystem.gd     Autoload #4  戰鬥模擬、戰力預覽、掃蕩
  ui/
    UIRoot.gd             外殼：掃描模組、組導覽列、提供 toast/彈窗服務
    UIStyle.gd            樣式、調色盤、格式化工具（程式建樣式，非 .tres）
    ResourceBar.gd        可重用的資源列元件
    SlimeView.gd          程序化繪製的史萊姆（_draw）
    shared/
      UIPage.gd           頁面基底：版面骨架、標題列、共用工具
      UIBridge.gd         頁面 ↔ 外殼的唯一通道
      ResourceNames.gd    資源 key → 中文名稱（單一來源）
    modules/              每一頁一個資料夾，互不影響
      home/     module.gd + page.gd   主畫面：資源列、史萊姆、能力值
      stage/    module.gd + page.gd   冒險：關卡清單、戰前預覽、出戰/掃蕩
      cook/     module.gd + page.gd   烹飪：欄位倒數、配方清單、收成
      cosmetic/ module.gd + page.gd   外觀：頭飾/表情切換與購買
    modals/
      UIModal.gd          彈窗基底（遮罩 + 卡片 + 按鈕）
      BattleResultModal.gd 戰鬥結果
      OfflineRewardModal.gd 離線獎勵
data/
  balance_config.json   基礎屬性、離線產出速率、後追係數、戰鬥常數
  stages.json           關卡、掉落表、進度公式
  recipes.json          烹飪配方
  enemies.json          敵人基礎數值
  cosmetics.json        外觀清單與售價
  rank_snapshot.json    排行榜快照（top10 平均 / rank50）
assets/fonts/           放 ui_font.ttf（CJK 字型），見該目錄 README
assets/android/         Android 啟動圖示（192／432／背景 432）
tests/
  TestMain / TestStage2 / TestStage3 / TestStage4 + 四份 project.godot
  Screenshot.gd         實際渲染截圖工具
```

## 成品位置

| 你要的東西 | 位置 |
|---|---|
| 原始碼（Godot 專案，直接用 4.5 開） | `projects/slime_idle/` |
| 網頁版（雙擊本機就能玩） | `build/web/index.html`（需 http 伺服，不能 file://） |
| 網頁版啟動腳本 | `./serve_web.sh` → http://127.0.0.1:3002/ |
| 原始碼壓縮檔 | `build/web/slime_idle_source.zip` |
| 每次改動前的備份 | `projects/backups/slime_idle-<時間>.tar.gz` |

永久網址（GitHub Pages，已上線）：
`https://xyzz5566-stack.github.io/slime-idle/`
原始碼 repo：`https://github.com/xyzz5566-stack/slime-idle`（`gh-pages` 分支為部署產物）

本機臨時預覽（服務開著時可用）：
`https://05bad364-a6c6-4310-a864-730fe5245791.fc.clawbro.ai/_debug/3002/index.html`

## 執行

```bash
# 用 Godot 4.5 開啟此資料夾後按 F5，或：
godot --path .
```

**中文字型**：Godot 內建字型不含中文，首次開啟會看到方框。
請放一個 CJK 字型到 `assets/fonts/ui_font.ttf`（詳見 `assets/fonts/README.md`）。
沒有字型時遊戲仍可跑，只在輸出視窗印警告——刻意如此，避免缺檔就崩潰。

## Autoload 設定順序（重要）

專案設定 → Autoload，**必須照這個順序**：

| 順序 | 名稱 | 路徑 |
|---|---|---|
| 1 | `GameManager` | `res://scripts/GameManager.gd` |
| 2 | `StageSystem` | `res://scripts/StageSystem.gd` |
| 3 | `CookingSystem` | `res://scripts/CookingSystem.gd` |
| 4 | `BattleSystem` | `res://scripts/BattleSystem.gd` |
| 5 | `MiningSystem` | `res://scripts/MiningSystem.gd` |

（`project.godot` 已設好，無需手動新增。）

`StageSystem` 需在 `CookingSystem` 之前，因為烹飪欄位解鎖要讀關卡進度。
`BattleSystem` 依賴 `GameManager`（玩家屬性）與 `StageSystem`（關卡資料）。

## 開發用時間加速（不開畫面就能驗掛機）

改 `data/dev_config.json` 這一行就好，不需要改程式：

```json
{ "enabled": true, "time_scale": 60, "warp_seconds": 0 }
```

- `enabled`：`false` 時完全走系統真實時間（正式版請保持 `false`）
- `time_scale`：1 真實秒 = N 遊戲秒，`60` 就是一分鐘當一小時
- `warp_seconds`：啟動時一次性往前跳，適合「直接看掛機 8 小時後長怎樣」

或用指令包裝（會順手處理偏移檔）：

```bash
GODOT=/tmp/Godot_v4.5-stable_linux.x86_64
$GODOT --headless --path . -s tools/dev/dev_time.gd -- on 60
$GODOT --headless --path . -s tools/dev/dev_time.gd -- warp 8h
$GODOT --headless --path . -s tools/dev/dev_time.gd -- status
$GODOT --headless --path . -s tools/dev/dev_time.gd -- reset
```

**完全不開 UI 的數值模擬**（終端機輸出，適合調平衡）：

```bash
$GODOT --headless --path . -s tools/sim/sim.gd -- --days=7 --step=900
```

每輪等於一個真實玩家：離線 → 回來 → 領取 → 升級 → 再離線。
結果寫到 `tools/sim/out/sim_report.md`。

## Android APK

`export_presets.cfg` 有兩個 preset：`Web` 與 `Android`。
產出的 APK 放在 `build/android/`：

| 檔案 | 用途 |
|---|---|
| `slime-idle-release.apk` | 上架／實機測試用，已用 `release.keystore` 簽章 |
| `slime-idle-debug.apk` | 開發版，用 debug keystore，可接 `adb logcat` |

建置需要 JDK 17 + Android SDK（platform 34、build-tools 34.0.0、platform-tools）：

```bash
export JAVA_HOME=/tmp/jdk               # Temurin 17
export ANDROID_HOME=/tmp/sdk            # 需含 platform-tools / build-tools / platforms/android-34
export PATH=$JAVA_HOME/bin:$PATH

# 簽章密碼不寫進 repo，用環境變數給：
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$PWD/dist/keys/release.keystore
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=slimeidle
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=<release keystore 密碼>
# dist/keys/ 已列入 .gitignore；備份在 projects/backups/keys/

godot --headless --path . --export-release "Android" build/android/slime-idle-release.apk
```

Godot 的 Android 匯出還需要 `~/.config/godot/editor_settings-4.5.tres` 裡的
`export/android/java_sdk_path`、`export/android/android_sdk_path`、
`export/android/debug_keystore` 三個值，缺一個就會在匯出前被 configuration errors 擋下。

**金鑰狀態（2026-11-29）**：`dist/keys/release.keystore`，PKCS12、alias `slimeidle`、
RSA 2048、10000 天，SHA-256 `FA2F1050AD16137AB1F5AE9607FDF0ED4B65DFE9CB49729797F4298F9A5F81EC`。
說明寫在 `dist/keys/keystore-note.txt`。這是**新**金鑰，舊版 APK 無法覆蓋升級，
曾安裝舊版的裝置要先解除安裝。上架後不可再換。

**兩個常見坑（都踩過）**：

1. `project.godot` 必須有 `textures/vram_compression/import_etc2_astc=true`。
   少了它，Godot 只會印 `Cannot export project ... due to configuration errors`
   加上一行空白的錯誤訊息，完全看不出是紋理匯入設定。
2. 金鑰不能在 preset 裡留半套。`keystore/release_path、_user、_password`
   要嘛三個都給，要嘛三個都空，否則驗證會失敗。

`package/unique_name = com.slimeidle.game`，`minSdk 24`、`targetSdk 35`，
只打包 `arm64-v8a`（Web 版另外輸出）。

### 低記憶體環境的匯出手法（小型容器／CI）

Godot 匯出 Android 時會把整個 `android_release.apk` 模板讀進記憶體，而模板內含
四個 ABI 的 `libgodot_android.so`（合計約 300 MB）。在記憶體受限的容器裡會直接
被 watchdog 砍掉（症狀：`Command killed for exceeding its host memory bound`，
`--export-pack` 卻能成功）。

繞法是「自己組 APK」，分三步：

```bash
# 1. 用不含 .so 的精簡模板匯出（內容都在 assets/，只有 12 MB）
#    先把 export_presets.cfg 的 custom_template/release 指到這個檔
python3 - <<'EOF'
import zipfile
src = '~/.local/share/godot/export_templates/4.5.stable/android_release.apk'
zin = zipfile.ZipFile(src)
with zipfile.ZipFile('/tmp/tpl_noso.apk', 'w', zipfile.ZIP_STORED) as zout:
    for item in zin.infolist():
        if item.filename.startswith(('lib/armeabi-v7a/', 'lib/x86/', 'lib/x86_64/')):
            continue
        if item.filename.endswith('libgodot_android.so'):
            continue          # 這一個稍後手動塞回去
        zout.writestr(item, zin.read(item.filename))
EOF
godot --headless --path . --export-release "Android" /tmp/apkb/unsigned.apk

# 2. 把 arm64 的引擎 .so 塞進 APK，再 zipalign
# 3. apksigner 簽章（金鑰用環境變數，不要寫進 repo）
```

簽完務必 `apksigner verify --print-certs`，確認 SHA-256 與 keystore 一致。

## 執行測試

一鍵跑全部（t1–t8，每個 suite 各自獨立目錄，最後印出總結）：

```bash
./tools/run_all_tests.sh
```

腳本內容就是下面各段指令的集合；失敗的 suite 會讓它 exit 1。

```bash
# 階段一（GameManager）
mkdir -p /tmp/t1 && cp -r scripts data tests /tmp/t1/ && cp /tmp/t1/tests/project.godot /tmp/t1/project.godot
godot --headless --path /tmp/t1

# 階段二（關卡 + 烹飪）
mkdir -p /tmp/t2 && cp -r scripts data tests /tmp/t2/ && cp /tmp/t2/tests/project_stage2.godot /tmp/t2/project.godot
godot --headless --path /tmp/t2

# 階段三（戰鬥 + 遞減進度）
mkdir -p /tmp/t3 && cp -r scripts data tests /tmp/t3/ && cp /tmp/t3/tests/project_stage3.godot /tmp/t3/project.godot
godot --headless --path /tmp/t3
```

```bash
# 階段四（UI）
mkdir -p /tmp/t4 && cp -r scripts data tests /tmp/t4/ && cp /tmp/t4/tests/project_stage4.godot /tmp/t4/project.godot
godot --headless --path /tmp/t4 --import   # 首次需建 class_name 快取
godot --headless --path /tmp/t4
```

> 帶 `class_name` 的 UI 腳本，headless 首次執行前需先跑一次 `--import`，
> 否則會出現 `Identifier "UIStyle" not declared`。

```bash
# 時間加速（開發用時鐘）
mkdir -p /tmp/t7 && cp -r scripts data tests /tmp/t7/ && cp /tmp/t7/tests/project_devclock.godot /tmp/t7/project.godot
godot --headless --path /tmp/t7
```

> 每個測試都用不同的 `config/name`（`SlimeTest` / `SlimeTest2` …），
> 各自的 `user://` 是分開的；但**同一個測試重跑前仍要先刪**
> `~/.local/share/godot/app_userdata/<name>`，否則會讀到上一次的存檔。

```bash
# 經濟分區（每區塊只產自己的資源 + 領地賽季）
mkdir -p /tmp/t8 && cp -r scripts data tests /tmp/t8/ && cp /tmp/t8/tests/project_economy.godot /tmp/t8/project.godot
godot --headless --path /tmp/t8
```

目前結果：階段一、二、三、四、挖礦、新模組、時間加速、經濟分區全部
`FAILURES: 0`（`MINING ALL PASS` / `NEW MODULES ALL PASS`）。

### 經濟結構：一區一產

每個區塊只產出自己的資源，跨區漏出由 `ResourceDB` 直接擋掉：

| 區塊 | 產出 |
|---|---|
| 戰鬥 | **金幣**、肉類、皮革 |
| 挖礦 | 礦石 |
| 釣魚 | 魚獲 |
| 家園 | 農作物 |
| 烹飪 | 料理（可賣）、愛心幣 |
| 領地 | 只產領地榮譽（5 天一季，與對手爭奪） |
| 市集 | 不產東西，把上面所有產物換成金幣 |

**金幣只有在戰鬥中掉。** 其他資源本身不是錢，只能拿到市集賣
（`sell_price` 在 `data/resources.json`，市集建築每級 +5% 賣價）。
離線也一樣：`GameManager._offline_battle_sweep()` 會依關卡掉落表推算
「這段時間自動掃蕩幾場」，所以離線包裹的金幣一定標在 `battle` 底下；
旋鈕是 `balance_config.json` 的 `battle.offline_runs_per_hour`（預設 6 場/小時）。

資源清單唯一真相在 `data/resources.json`；要加新資源改那份 JSON 就好，
不用回來改 `GameManager`、`ResourceBar`、`ResourceNames` 三份對照表。

### 視覺驗證

headless 測不到「醜」，所以另備截圖工具：

```bash
Xvfb :99 -screen 0 1080x1920x24 &
DISPLAY=:99 godot --path . --resolution 1080x1920 -- --page=home --shot=/tmp/home.png
```

可用 `--page=home|stage|cook|cosmetic`。這輪就是靠它抓到三個純程式碼看不出來的版面問題
（史萊姆尖頂畫到下半部、背景硬邊接縫、技術 id 外露給玩家）。

## 挖礦（MiningSystem）

7 格寬 × 1000 格深，起點固定為頂部七格的正中央 `(3, 0)`。

### 格子四種狀態

| 狀態 | 意義 | 能不能挖 |
|---|---|---|
| `DUG` | 已挖開，亮綠 | — |
| `REACHABLE` | 從起點沿已挖格上下左右延伸可達，有亮邊 | ✅ |
| `SHALLOW` | 緊鄰可挖格再往外一格，看得見輪廓 | ❌ |
| `DEEP` | 其餘全部，深到看不出來 | ❌ |

所以實際可挖範圍會像十字一樣從 `(3,0)` 往外長，但會沿已挖格持續延伸（不是固定十字）。

### 三種開採

| 方式 | 範圍 | 成本 |
|---|---|---|
| 十字挖掘 | 點單一格 | 鎬子 1 點 |
| 炸彈 | 中心 3×3 九宮格 ∪ 中心十字 ±2 | 1 個炸彈 |
| 鑽頭 | 點一欄，由畫面頂端往下貫穿 8 格 | 1 個鑽頭 |

炸彈**可以丟在任何位置**（含深陰影），是探路工具。鑽頭不會重複領已挖過的格。

### 鎬子（能量條）

- 上限 60 點，12 小時由 0 回滿（每小時 +5）
- 連續補充，不是跳階；離線期間也會補
- 時間跳太大（改手機時間）視為 0，不給暴利

### 工具取得

- 每天各免費 5 個（炸彈、鑽頭），**不累積**
- 可花金幣加購，價格 `base × growth^當日已買次數`，有上限
  - 炸彈：80 起，×1.45，上限 5000
  - 鑽頭：150 起，×1.6，上限 9000
- 關卡通關有 15% 機率掉工具，每日合計上限 10 個

### 產出

- 礦石 = `1 + floor(y / 120)`，深度 ≥ 500 再 +2
- 18% 機率給一項副產物（魚類／農作物／關卡掉落物）

### 調數值

全部在 `data/mining.json`，程式不寫死。

## 音效（AudioSystem）

- 完全以程式合成，專案內沒有任何音訊檔；參數在 `data/audio.json`。
- 八個音效：tap / dig / catch / cook / coin / win / lose / claim。
- 由系統訊號自動觸發，不需在各頁面手動播放。
- 開關在「外觀」頁最上方，狀態存 `user://audio_settings.cfg`。

## 存檔

- 位置：`user://savegame.dat`（+ `.bak` 備援）
- 格式：`SID1:<sha256>:<base64(xor(json))>`
- 主檔校驗失敗自動退回 `.bak`
- 版本：`SAVE_VERSION = 3`（v1 純 Base64 可讀，載入後自動升級）

### 子系統存檔

子系統不直接碰檔案，透過 GameManager 的區塊 API：

```gdscript
GameManager.set_save_section("cooking", {...})   # 寫
var data := GameManager.get_save_section("cooking")  # 讀
GameManager.mark_dirty()                          # 標記，30 秒自動存檔
GameManager.game_saving.connect(_on_saving)        # 寫檔前推資料
GameManager.game_loaded.connect(_on_loaded)        # 讀檔後還原
```

## 關鍵公式

### 離線收益

```
seconds  = min(現在 - max(last_logout, time_high_water), 12h)
rewards[k] = floor(offline_rates[k] * seconds)
```

`time_high_water` 是防作弊用的時間高水位線：把時鐘往回調拿不到任何離線獎勵。

### 後追（烹飪）

```
若 rank <= 50:
    gain = base_gain

否則，對每個屬性 s：
    cap    = rank50_stats[s] * 0.8
    若 current[s] >= cap:  gain = base_gain[s]        # 已追上，不加
    否則:
        bonus = top10_avg_stats[s] * 0.005
        room  = cap - current[s]                      # 剩餘追趕空間
        gain  = min(base_gain[s] + bonus, room)
```

重點：上限約束的是**屬性總值**（`current + gain <= cap`），不是單次獲得量。
`crit_rate` 另有絕對上限 1.0。

#### 後追的指數遞減（不是硬上限）

只補公式還不夠——它會獎勵「故意不煮、卡進度讓排名掉出去」。
但又不想做成硬煞車（「這週不能再煮了」的體感很差，大課長也會不爽），
所以做成**軟上限 + 指數遞減**：

```
軟上限[s]  = rank50_stats[s] × ratio × soft_cap_ratio     # 0.25 → 1840 生命
效率[s]    = exp(-本週已用[s] / 軟上限[s] × decay_rate)    # 1.0 → 0
本次加成   = 公式加成 × 效率[s]
```

- **永遠還能吃**，但越吃越不甜：用滿軟上限時效率剩 37%，兩倍時剩 13.5%
- 基礎 `base_gain` **完全不受影響**——再怎麼衰減，煮了還是會變強
- 週識別碼用「年-W週序」，跨週自動回到 100%，不需排程
- `preview_gain()` 不扣額度，只有真的收成才記帳
- 300 次狂刷的總加成只有線性的 12%（實測 3383 vs 27750）：
  數學上收斂到 `軟上限 / decay_rate`，刷不出東西但也不會被擋

設計目的：後追是追趕工具，不能當成長捷徑；但擋人的方式要溫和，
讓「就是想硬刷」的玩家自然發現不划算，而不是撞到一堵牆。

### 每日出戰鎖（掃蕩前置）

```
last_manual_fight_date = 最後一次「手動出戰」的本地日期（YYYY-MM-DD）
can_grind() = (last_manual_fight_date == 今天)
```

- 只要**進場**就算，輸贏不影響資格（贏不了的關卡不會把玩家鎖在隔天）
- 掃蕩內部的 `fight_stage` 會帶 `is_grind: true`，不會反過來解鎖自己
- 存日期字串而非時間戳：把時鐘往回調只會**失去**當日資格，不能重複刷
- 自然跨日失效，不需要額外的重置排程

### 排名估算（後追的前提）

```
power_expected = 20.5 × 2^((progress - 1) × 0.25)     # 該進度「應該」有的戰力
rank           = clamp(40 / (power_actual / power_expected), 1, 200)
```

原本 `player_rank` 固定為 1，`rank > 50` 的後追條件永遠不成立——公式寫了但實戰不會跑。
現在改成依戰力與進度估算名次：

- 戰力跟上進度 → 排名落在 40（門檻內，沒有後追加成）
- 戰力落後 → 比值變小、名次變大，超過 50 就啟用後追
- `rank_auto = false` 可凍結名次；`update_rank_data()` 會自動關閉估算，交給真排行榜

關鍵是**用相對進度的期望值當基準**，不是拿榜尾絕對值。否則新手一進場就會被
判定成第 200 名、直接領滿額後追加成，經濟會崩。

### 進度分數（關卡 → 解鎖）

```
progress = start + 已通關關數 * per_stage + Σ 重複通關收益
重複第 n 次（n 從 0 起）的收益 = per_repeat_clear / (1 + n * repeat_decay)
                              = 0.25 / (1 + n * 0.05)
```

重複通關也計分，但**遞減**：第 1 次 0.25、第 20 次約 0.125，收斂於
`(per_repeat/decay) * ln(1 + n*decay)`。實測 100 次重複只累積 9.06 分
（線性會是 25 分），避免靠刷舊關卡無限膨脹解鎖進度。

### 戰鬥

```
DPS = attack × attack_speed × (1 + crit_rate × (crit_multiplier - 1))
勝負 = 在 clear_seconds 內全殲敵人、且玩家 HP 未歸零
```

採固定步長模擬（`SIM_STEP = 0.02s`）+ 可指定 seed，同一份輸入必得同一份結果——
這是掛機結算必須的可重現性，避免不同裝置效能造成戰鬥結果漂移。

## 對外 API 速查

### GameManager

| 函式 | 說明 |
|---|---|
| `calculate_cooking_gain(base, rank, top10, rank50)` | 後追結算（純函式，不改狀態） |
| `apply_cooking_gain(gain)` | 套用屬性成長 |
| `calculate_offline_rewards(seconds)` | 離線收益試算 |
| `take_offline_report()` | 取一次性的「歡迎回來」報告 |
| `add_resource / spend_resource / has_resources` | 背包操作 |
| `unlock_cosmetic / equip_cosmetic` | 外觀 |
| `save_game / load_game / delete_save` | 存檔 |
| `read_json_file(path)` | 通用 JSON 讀取 |

### StageSystem

| 函式 | 說明 |
|---|---|
| `get_progress_score()` | 進度分數（給解鎖用） |
| `is_stage_unlocked(index)` | 關卡是否解鎖 |
| `can_challenge(id)` / `consume_entry_cost(id)` | 挑戰前檢查 / 扣入場費 |
| `has_fought_today()` / `mark_manual_fight()` | 每日出戰鎖：今天是否手動出戰過 / 標記 |
| `can_grind()` | 掃蕩是否可用（回 `{ok, reason}` 供 UI 直接顯示） |
| `roll_drops(stage, multiplier)` | 依掉落表擲骰 |
| `complete_stage(id, multiplier)` | 通關結算 + 推進進度 |

### BattleSystem

| 函式 | 說明 |
|---|---|
| `get_player_dps()` | 期望 DPS（含爆擊） |
| `preview_battle(stage_id)` | 戰前預估：DPS、總血量、能否在時限內打完 |
| `build_enemies(stage)` | 依關卡倍率展開敵人實例 |
| `resolve_battle(stage_id, options)` | 純模擬，不扣費不推進度；`options` 可帶 `seed` / `max_seconds` / `record_events` |
| `fight_stage(stage_id, options)` | 完整流程：檢查解鎖 → 扣入場費 → 模擬 → 勝利結算（`is_grind: true` 時不計入每日出戰） |
| `grind_stage(stage_id, runs, options)` | 掛機掃蕩；今天沒手動出戰過會直接回 `{ok: false, reason: "今日尚未出戰"}` |

`resolve_battle()` 的 `events` 是逐擊事件流（`player_hit` / `enemy_hit` / `enemy_died`），
UI 只要照 `t` 重播就能做動畫，不必把戰鬥邏輯寫進場景。

### CookingSystem

| 函式 | 說明 |
|---|---|
| `can_start(recipe_id, slot)` | 檢查能否開工 |
| `start_cooking(recipe_id, slot)` | 扣材料、開始計時 |
| `get_power_score()` | 目前戰力指數（`max_hp/10 + DPS`） |
| `get_expected_power()` | 當前進度應有的戰力（落後判定基準） |
| `estimate_rank()` / `refresh_rank()` | 依戰力估算名次 / 寫回 `player_rank` |
| `update_rank_data(rank, top10, rank50)` | 接真排行榜（會關閉自動估算） |
| `get_weekly_budget(stat)` / `get_catchup_efficiency(stat)` | 後追軟上限 / 當前效率（0~1） |
| `preview_gain(recipe_id)` | 預覽（含遞減效率，但不扣額度） |
| `rush_slot(index)` | 立即完成（廣告 / 加速道具） |
| `is_slot_ready / collect_slot / collect_all_ready` | 收成 |
| `preview_gain(recipe_id)` | 預覽含後追的獲得量 |
| `update_rank_data(rank, top10, rank50)` | 推入最新排名 |

## UI 架構要點

- **樣式用程式建，不用 .tres**：`UIStyle` 提供調色盤與控制項工廠。
  好處是能版控 diff、能在測試裡驗證；穩定期後再匯出 .tres 給設計師調。
- **頁面模組化**：每一頁是一個自帶身分證的資料夾（`modules/<id>/module.gd` +
  `page.gd`）。`UIRoot` 掃目錄自動掛載、自動排導覽列，**沒有任何寫死的頁面清單**。
  新增一頁 = 複製一個資料夾、改四個常數，其餘檔案零改動。
- **頁面不認識外殼**：`UIPage` 透過 `UIBridge` 用 group 找外殼要 toast／彈窗／跳頁，
  所以單獨 render 一頁也能跑（測試就是這樣做的）。
- **頁面自己接 signal**：`UIRoot` 只負責「哪一頁是啟用的」與全域彈窗，
  不當中繼站。頁面直接訂閱 `GameManager` / `CookingSystem` 的訊號。
- **資源名稱單一來源**：`ResourceNames` 之前是四份複製的對照表，而且不一致
  （「魚」vs「魚類」），玩家會以為是兩種東西。
- **不本地快取數值**：一律顯示當下從 GameManager 讀到的值，
  避免「畫面和實際不同步」這類經典 bug。
- **SlimeView 用 `_draw()` 程序化繪製**：沒有美術資源也能驗證版面與互動。
  之後換 AnimatedSprite2D 時，`set_cosmetics()` / `play_bounce()` 介面不變。

## 新增一頁（不需要改 UIRoot）

```bash
mkdir -p scripts/ui/modules/shop
```

`scripts/ui/modules/shop/module.gd`：

```gdscript
extends RefCounted
const PAGE_ID := "shop"
const PAGE_TITLE := "商店"
const PAGE_SCRIPT := "res://scripts/ui/modules/shop/page.gd"
const NAV_ORDER := 35      # 插在烹飪(30)和外觀(40)之間
const IN_NAV := true
```

`scripts/ui/modules/shop/page.gd`：

```gdscript
extends UIPage

func _build_body() -> void:
    build_header()                    # 「商店」標題
    add_below_header(ResourceBar.new())
    content().add_child(UIStyle.label("施工中", 30, UIStyle.TEXT_MUTED))

func _refresh() -> void:
    pass                              # 有資料要更新時填這裡
```

**還要多做一步**：把新模組的路徑加進 `data/ui_modules.json`。

```json
{
  "modules": [
    "...",
    "res://scripts/ui/modules/shop/module.gd"
  ]
}
```

為什麼需要清單檔：Web／行動版匯出後 `res://` 不是真實目錄，
`DirAccess` 列舉不到子資料夾，也沒有原始 `.gd`（已編成二進位 token）。
`UIRoot` 因此兩段式探索：

1. 編輯器／桌面版：掃 `scripts/ui/modules/*/module.gd`
2. 掃不到時：讀 `data/ui_modules.json` 的清單

兩者都用 `ResourceLoader.exists()` 判斷存在（**不要用 `FileAccess.file_exists()`**，
匯出後腳本檔不在 pck 裡，會全部誤判為不存在 → 退回內建 4 頁清單）。

導覽列按鈕會依頁數自動收窄（`1024/頁數`，最少 96、最多 132），
8 頁仍能在 1080 寬內一列排完。

## 每日任務（DailySystem）

- 資料：`data/daily.json`（四項：挖 30 格／釣 20 條／出戰 3 場／收成 2 道）。
- 獎勵只發**愛心幣**，可在外觀頁換造型；全清再加碼。
- 進度即時累加（挖礦、釣魚、戰鬥、烹飪訊號），跨裝置本地日 00:00 重置。
- 存檔區塊 `daily`，跨日自動清空，不需排程。

## 圖鑑（Codex）

- 魚拓圖鑑：每種魚 +攻速／移速，稀有度再加碼（來自 `progression.json`）。
- 美食圖鑑：首次製作料理 +最大生命，每 3 道再一份里程碑加成。
- 兩者的加成本來就計入 `get_player_combat_stats()`，這一頁只是把它顯示出來。

## 關卡

目前 10 關：草原入口 → 螢光森林 → 礦石洞窟 → 潮汐海岸 → 古代遺跡
→ 水晶洞窟 → 霜寒冰原 → 熔岩火山 → 暗影神殿 → 史萊姆王座（雙輪敵人）。

## 尚未實作（後續階段）

- 戰鬥動畫（`resolve_battle(record_events: true)` 已產生逐擊事件流，UI 只要照 `t` 重播）
- 音效與背景音樂
- 排行榜真實資料（目前讀本地 `rank_snapshot.json`）
- 伺服器權威時間與存檔驗證
- 離線期間的自動掃蕩收益（可接 `grind_stage()`）
