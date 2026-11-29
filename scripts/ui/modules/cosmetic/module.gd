extends RefCounted

## ============================================================================
## cosmetic/module.gd — 模組身分證
##
## 只要這個資料夾存在，UIRoot 就會自動掛上這一頁。
## 新增頁面 = 複製一個資料夾、改下面四行，不必動 UIRoot。
## ============================================================================

const PAGE_ID := "cosmetic"
const PAGE_TITLE := "外觀"
const PAGE_SCRIPT := "res://scripts/ui/modules/cosmetic/page.gd"
const NAV_ORDER := 40   ## 底部導覽列排序，數字小的在左邊
const IN_NAV := false
