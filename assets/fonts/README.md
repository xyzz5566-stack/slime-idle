# 字型

Godot 內建字型**不含中文字**，直接執行會顯示方框。請放入一個 CJK 字型並命名為：

```
assets/fonts/ui_font.ttf
```

建議（皆為開源可商用）：

- Noto Sans TC — https://fonts.google.com/noto/specimen/Noto+Sans+TC
- 思源黑體 / Source Han Sans

放置後 `UIStyle.get_font()` 會自動偵測並使用；沒有檔案時會退回內建字型並在
輸出視窗印出警告，遊戲仍可執行。
