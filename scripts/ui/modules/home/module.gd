extends RefCounted

## ============================================================================
## home/module.gd — 模組身分證
##
## 只要這個資料夾存在，UIRoot 就會自動掛上這一頁。
## 新增頁面 = 複製一個資料夾、改下面四行，不必動 UIRoot。
## ============================================================================

const PAGE_ID := "home"
const PAGE_TITLE := "史萊姆"
const PAGE_SCRIPT := "res://scripts/ui/modules/home/hub.gd"
const NAV_ORDER := 50   ## 底部導覽列排序，數字小的在左邊
const IN_NAV := true          ## 取代原市集位置；右上角圓形鍵仍保留
