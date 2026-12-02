extends RefCounted

## ============================================================================
## shop/module.gd — 模組身分證
##
## 商店：買愛心幣（金流尚未開通，先列價）與用金幣／愛心換素材。
## 不放底部導覽：底部六格是玩法入口，商店是「花錢」的地方，
## 掛在右上角圓形鍵最下面（owner 2026-12-02 指定）。
## ============================================================================

const PAGE_ID := "shop"
const PAGE_TITLE := "商店"
const PAGE_SCRIPT := "res://scripts/ui/modules/shop/page.gd"
const NAV_ORDER := 80
const IN_NAV := false
