# Android 建置目錄

`build/` 是 Godot 的 Android 建置模板，由 `export_templates/4.5.stable/android_source.zip`
解出來，**不進版控**（見 `.gitignore`）。重新產生方式：

```bash
python3 -c "
import zipfile
z = zipfile.ZipFile('/home/node/.local/share/godot/export_templates/4.5.stable/android_source.zip')
z.extractall('android/build')
"
```

## 本目錄的兩個手動檔案

### `.build_version`
Godot 匯出時會檢查 `res://android/.build_version`，內容必須等於
`ExportTemplateManager::get_android_template_identifier()`，也就是 Godot 版本字串。

```
4.5.stable
```

少了這個檔案，匯出會失敗並說「no version info for it exists」。
內容不能寫完整版號（`4.5.stable.official.876b29033`），Godot 只認 `GODOT_VERSION_FULL_CONFIG`
的前兩段。

### 為何 `build/gradlew` 要能被替換
容器的 exec 記憶體上限是 1 GiB，Godot 與 Gradle 同時跑一定爆掉。
做法是先把 `gradlew` 換成一個只記錄參數的樁，讓 Godot 把 `assets/` 寫進 Gradle 專案後
就以失敗收場（素材已經寫好了），再單獨呼叫真正的 `gradlew` 建置。

詳細指令見 `store/PLAY_STORE_CHECKLIST.md` 第七節。
