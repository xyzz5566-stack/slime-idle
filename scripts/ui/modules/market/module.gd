extends RefCounted

## ============================================================================
## market/module.gd — 模組身分證
##
## 市集是把區塊產物換成金幣的地方。金幣唯一來源是戰鬥，其餘資源只能賣。
## 不放底部導覽：改由右上角圓形鍵進入（排在「爭奪」下面）。
## ============================================================================

const PAGE_ID := "market"
const PAGE_TITLE := "市集"
const PAGE_SCRIPT := "res://scripts/ui/modules/market/page.gd"
const NAV_ORDER := 70
const IN_NAV := false
