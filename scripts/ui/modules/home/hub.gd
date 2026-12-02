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


## 只有「史萊姆」那一頁顯示資源列；能力值／外觀／圖鑑保持乾淨。
func resource_bar_visible_for(key: String) -> bool:
	return key == "home"


## 首頁不印左上大字「史萊姆」：右上角圓形主頁鍵已經表示身分，
## 左上留給分頁鍵，視線才不會被一個 46px 標題切斷。
func wants_page_title() -> bool:
	return false
