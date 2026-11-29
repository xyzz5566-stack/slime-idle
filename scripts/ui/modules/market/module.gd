extends RefCounted

## ============================================================================
## market/module.gd — 模組身分證
##
## 市集是把區塊產物換成金幣的地方。金幣唯一來源是戰鬥，其餘資源只能賣。
## 放在冒險旁邊（NAV_ORDER 25），玩家打完怪、採完礦就能順手換錢。
## ============================================================================

const PAGE_ID := "market"
const PAGE_TITLE := "市集"
const PAGE_SCRIPT := "res://scripts/ui/modules/market/page.gd"
const NAV_ORDER := 50
const IN_NAV := true
