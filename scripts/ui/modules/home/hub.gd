extends TabbedHub

## ============================================================================
## home/hub.gd — 史萊姆頁外框
##
## 把四塊原本各自獨立、各佔一格底部導覽的頁面收成一頁：
##   主頁（史萊姆）／能力值／外觀／圖鑑
##
## 每個分頁的內容仍是原本的 page.gd，只是 embedded=true，
## 不重複畫標題列與資源列。所以舊頁面完全不用改。
## ============================================================================

func tabs() -> Array[Dictionary]:
	return [
		{
			"key": "home",
			"title": "史萊姆",
			"script": "res://scripts/ui/modules/home/page.gd",
		},
		{
			"key": "stats",
			"title": "能力值",
			"script": "res://scripts/ui/modules/home/stats_page.gd",
		},
		{
			"key": "cosmetic",
			"title": "外觀",
			"script": "res://scripts/ui/modules/cosmetic/page.gd",
		},
		{
			"key": "codex",
			"title": "圖鑑",
			"script": "res://scripts/ui/modules/codex/page.gd",
		},
	]


func default_tab() -> String:
	return "home"


## 教學鎖：圖鑑要等「翻開圖鑑」那一步才會解鎖（掛在史萊姆頁底下，
## 所以不是獨立頁面，得用分頁鎖處理）。
func tab_locked(key: String) -> bool:
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial == null or not tutorial.has_method("is_tab_unlocked"):
		return false
	return not bool(tutorial.call("is_tab_unlocked", page_id, key))


## 全螢幕主頁：分頁列、資源列、頁面標題全部不畫（owner 2026-12-25）。
## 其餘入口改由主頁右上角泡泡圈（占位）提供，等接好再逐項開回來。
func is_fullscreen_home() -> bool:
	return true


## 全螢幕時不畫分頁按鈕列。
func wants_tab_row() -> bool:
	return true


## 全螢幕時不畫「深色面板資源列」：左上角改由 HomeHUD 的透明浮空三條代替
## （owner 2026-12-26 手繪定案）。其他頁面各自的外框不受影響。
func wants_resource_bar() -> bool:
	return false


## 只有「史萊姆」那一頁顯示資源列；能力值／外觀／圖鑑保持乾淨。
func resource_bar_visible_for(key: String) -> bool:
	return key == "home"


## 首頁不印左上大字「史萊姆」：右上角圓形主頁鍵已經表示身分，
## 左上留給分頁鍵，視線才不會被一個 46px 標題切斷。
func wants_page_title() -> bool:
	return false
