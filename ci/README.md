# CI：Android 建置

`android-build.yml` 是 GitHub Actions 工作流程，**必須放在 `.github/workflows/` 才會被執行**。

## 為什麼放在這個目錄

推送 workflow 檔需要 PAT 具備 `workflow` scope。目前的 PAT 只有 `repo`，所以先放這裡做版控，
由有權限的一方搬過去。

## 啟用方式（二選一）

### A. 讓 PAT 有 workflow scope（一次設定，之後自動化）

1. https://github.com/settings/tokens → 找到目前這支 token → 勾選 `workflow` → Update
2. 執行：
   ```bash
   mkdir -p .github/workflows
   cp ci/android-build.yml .github/workflows/android-build.yml
   git add .github/workflows/android-build.yml
   git commit -m "ci(android): 啟用 GitHub Actions 建置"
   git push
   ```
3. 到 Actions 頁面按 **Run workflow**。

### B. 用 GitHub 網頁貼上（不用改 token）

1. 開 https://github.com/xyzz5566-stack/slime-idle/new/main/.github/workflows
2. 檔名填 `android-build.yml`
3. 把 `ci/android-build.yml` 全部內容貼進去 → Commit

## 需要的 Repository secrets

已透過 API 設定完成（Settings → Secrets and variables → Actions）：

| 名稱 | 內容 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `release.keystore` 的 base64 |
| `ANDROID_KEYSTORE_USER` | `slimeidle` |
| `ANDROID_KEYSTORE_PASSWORD` | keystore 密碼（見 `keystore-note.txt`） |

## 觸發方式

- 手動：Actions → Android Release → Run workflow
- 打 tag：`git tag v0.3.1 && git push origin v0.3.1`（會自動建 Release 並附上 AAB + SHA256）

## 產出

- Artifact `slime-idle-release-aab`（保留 30 天）
- 若是 tag 觸發，會直接附到該 Release

建置完全在 GitHub 的 runner 上跑，不佔用開發容器記憶體。
