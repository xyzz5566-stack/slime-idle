extends RefCounted

## ============================================================================
## codex/module.gd — 模組身分證
##
## 圖鑑頁：把「已經在算、但玩家看不到」的收集加成攤開來。
## GameManager.get_player_combat_stats() 早就把魚拓圖鑑與美食圖鑑的加成
## 併進戰力了，但沒有任何一頁告訴玩家「你收集了什麼、因此變強多少」。
## 玩家只會發現數字莫名變大，收集動機等於零。
## ============================================================================

const PAGE_ID := "codex"
const PAGE_TITLE := "圖鑑"
const PAGE_SCRIPT := "res://scripts/ui/modules/codex/page.gd"
const NAV_ORDER := 15   ## 放在冒險(20)之前：圖鑑是「我收集了什麼」的總覽
const IN_NAV := false
