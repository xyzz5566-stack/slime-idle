# Slime Idle 上架資料（Google Play）

狀態：**AAB 已產出並簽章，商店素材已產出。剩下的是 Play Console 的人工填寫與帳號審核。**

| 項目 | 值 |
|---|---|
| 套件名稱 | `com.slimeidle.game`（**上架後不可改**） |
| 版本名稱 | `0.3.0` |
| 版本代碼 | `5`（每次上傳必須 +1） |
| minSdk | 24（Android 7.0） |
| targetSdk | 35（Android 15，符合 Play 現行要求） |
| ABI | arm64-v8a（64 位元，Play 強制） |
| 簽章 | `dist/keys/release.keystore`，alias `slimeidle` |
| AAB | `build/android/slime-idle-release.aab`（約 33.5 MiB） |

---

## 一、上傳前必做

### 1. 備份 keystore（做兩份，放兩個不同地方）
`dist/keys/release.keystore` + 密碼。**遺失就再也不能更新這個 App**（除非啟用 Play App Signing 托管）。
目前密碼寫在 `dist/keys/keystore-note.txt`，該目錄已被 `.gitignore` 排除，不會進 repo。

### 2. 建議開啟 Play App Signing
上傳 AAB 時 Play 會要求選擇。選「由 Google 管理金鑰」的話，我們手上這把變成「上傳金鑰」，之後換掉不影響已發布的 App。**強烈建議選這個。**

### 3. 確認 `data/dev_config.json` 的 `enabled` 為 `false`
已確認 ✓（開發時間加速不可帶進正式版）。

---

## 二、商店頁面文案

### 應用程式名稱（上限 30 字）
```
史萊姆放置 - 掛機養成
```

### 簡短說明（上限 80 字）
```
掛機也在長大。釣魚、挖礦、烹飪、領地爭奪，離線最多 8 小時回來一次收。
```

### 完整說明（上限 4000 字）
```
《史萊姆放置》是一款直式掛機養成遊戲。你養一隻史萊姆，牠會自己長大——你不在的時候也在長。

■ 離線也賺
關掉遊戲照樣生產。回來最多能領 8 小時的收益，金幣、礦石、魚獲一次收下。

■ 六個區域，各自有得玩
・釣魚：魚叉打中第一隻就收工，撒網以第一隻魚為圓心整圈撈。池塘無限，越遠的魚越大尾。
・挖礦：7×8 視窗自由探索，全場統一深度往下挖。鏢子、炸彈、鎬頭三種工具。
・烹飪：九格廚房自動出菜，八道配方從 5 分鐘到 12 小時。首次做出來會永久提升生命與回血。
・農場：作物持續生產，建築持續加成。
・市集：所有產物換成金幣。金幣只能靠戰鬥取得，其他東西都拿來這裡換。
・領地：5 天一季，跟對手搶 13×13 的地圖。每天抽 2 個活動，不必天天打架。

■ 沒有體力限制，沒有強制廣告
想玩就玩，不玩就放著。掛機收益是設計的一部分，不是處罰。

■ 離線單機
不需要註冊帳號，不需要網路連線。存檔存在你自己的裝置上。
```

### 分類與標籤
- 應用程式類型：**遊戲**
- 類別：**模擬**（次分類：放置／Idle）
- 標籤：放置、養成、單機、像素

---

## 三、圖像素材（`store/` 目錄）

| 檔案 | 尺寸 | Play 要求 | 狀態 |
|---|---|---|---|
| `icon-512.png` | 512×512 | 32 位元 PNG，無透明度 | ✓ |
| `feature-graphic-1024x500.png` | 1024×500 | 主題圖片 | ✓ |
| `phone-01-home.png` | 1080×1920 | 手機截圖 1 | ✓ |
| `phone-02-territory.png` | 1080×1920 | 手機截圖 2 | ✓ |
| `phone-03-fishing.png` | 1080×1920 | 手機截圖 3 | ✓ |
| `phone-04-mining.png` | 1080×1920 | 手機截圖 4 | ✓ |
| `phone-05-cooking.png` | 1080×1920 | 手機截圖 5 | ✓ |
| `phone-06-market.png` | 1080×1920 | 手機截圖 6 | ✓ |

Play 要求：至少 2 張手機截圖，最多 8 張。目前 6 張。

平板截圖為選用；若要上架平板，需另備 7 吋／10 吋截圖。

---

## 四、內容分級與資料安全（Play Console 問卷）

### 內容分級問卷（IARC）
- 暴力：**無**（戰鬥為抽象剪影對撞，無血、無死亡描寫）
- 情色：**無**
- 粗俗語言：**無**
- 賭博：**無**（無轉蛋、無付費抽獎）
- 藥物／酒精：**無**
- 使用者互動：**無**（純單機，無聊天、無 UGC、無交友）
- 位置分享：**無**
- 預期分級：**3+ / 全年齡**

### 資料安全表單
| 問題 | 回答 |
|---|---|
| 是否收集或分享使用者資料 | **否** |
| 是否有帳號登入 | 否 |
| 是否傳送資料到伺服器 | **否**（完全離線，遊戲內無任何 HTTP 請求） |
| 是否使用廣告 SDK | 否 |
| 是否使用分析 SDK | 否 |
| 資料是否加密傳輸 | 不適用（無傳輸） |

> 這份回答必須是真的。程式碼內 `HTTPRequest`／`HTTPClient`／`WebSocketPeer` 皆為零筆，屬實。

### 廣告宣告
**不含廣告。**

### 應用程式存取權
所有功能無需登入即可使用，選「所有功能皆可存取」。

---

## 五、建議的發布流程

1. **內部測試**（Internal testing）：先上 1 個版本，用 5 個測試帳號裝起來跑一輪。
2. **封閉測試**（Closed testing）：如果要正式上架給大眾，Google 目前要求**新個人開發者帳號需先做 12 人 × 14 天的封閉測試**。公司帳號不受此限。
3. **正式版**（Production）：完成上述後才能發布。

> ⚠️ 這是 2023 年後的新規定，很多人在這一步才發現卡住。**先確認你的開發者帳號是個人還是公司。**

---

## 六、目前還缺的（需要你決定或提供）

1. **開發者帳號**：Play Console 註冊費 **US$25（一次性）**，需要信用卡與身分驗證。
2. **隱私權政策網址**：即使是完全離線的 App，Play 仍要求提供一個 URL。可以放 GitHub Pages 的一頁靜態頁。
3. **月卡 NT$199 是否要真的收錢**：
   - 若要 → 需接 Google Play Billing，並在 Play Console 建立商品（`slime_card_30d`），還要另外處理伺服器端收據驗證（目前無伺服器）。
   - 若不要 → 建議把「NT$199」字樣從商店頁與遊戲內移除，只留「200 愛心幣」，避免審核認為有未實作的付費功能。
4. **客服信箱**：Play 必填。

---

## 七、重新產出指令

```bash
export JAVA_HOME=/tmp/jdk17
export PATH=/tmp/jdk17/bin:$PATH
export ANDROID_HOME=/tmp/asdk
export ANDROID_SDK_ROOT=/tmp/asdk
export GRADLE_USER_HOME=/tmp/gradlehome
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$PWD/dist/keys/release.keystore"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=slimeidle
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD='<見 keystore-note.txt>'

# 1. Godot 準備素材（gradlew 需為樁，避免與 gradle 同時吃記憶體）
godot --headless --path . --export-release "Android" build/android/slime-idle-release.aab

# 2. gradle 單獨建置（容器記憶體上限 1 GiB，必須單工）
cd android/build
./gradlew bundleStandardRelease --no-daemon --max-workers=1 -p "$PWD" \
  -Pexport_package_name=com.slimeidle.game -Pexport_version_code=5 \
  -Pexport_version_name=0.3.0 -Pexport_version_min_sdk=24 \
  -Pexport_version_target_sdk=35 -Pexport_enabled_abis=arm64-v8a \
  -Pperform_signing=true -Pperform_zipalign=true \
  -Prelease_keystore_file="$PWD/../../dist/keys/release.keystore" \
  -Prelease_keystore_alias=slimeidle -Prelease_keystore_password='<同上>'

# 3. 取出
cp build/outputs/bundle/standardRelease/build-standard-release.aab \
   ../../build/android/slime-idle-release.aab
```

商店圖重新產生：
```bash
PYTHONPATH=/tmp/pylibs python3 tools/make_store_assets.py   # 圖示 + 主題圖
PYTHONPATH=/tmp/pylibs python3 tools/make_store_shots.py    # 手機截圖
```
