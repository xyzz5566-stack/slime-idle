extends RefCounted

## ============================================================================
## mine/module.gd — 模組身分證
##
## 挖礦頁。只要這個資料夾存在，UIRoot 會自動掛上這一頁。
## ============================================================================

const PAGE_ID := "mine"
const PAGE_TITLE := "挖礦"
const PAGE_SCRIPT := "res://scripts/ui/modules/mine/hub.gd"
const NAV_ORDER := 30
const IN_NAV := true
