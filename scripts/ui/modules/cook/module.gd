extends RefCounted

## ============================================================================
## cook/module.gd — 模組身分證
##
## 只要這個資料夾存在，UIRoot 就會自動掛上這一頁。
## 新增頁面 = 複製一個資料夾、改下面四行，不必動 UIRoot。
## ============================================================================

const PAGE_ID := "cook"
const PAGE_TITLE := "烹飪"
const PAGE_SCRIPT := "res://scripts/ui/modules/cook/hub.gd"
const NAV_ORDER := 40
const IN_NAV := true
