extends ModuleHub

## 自動產生：FishHub — 玩法／掛機 雙頁切換。
## 手動玩法走 res://scripts/ui/modules/fish/page.gd，掛機面板走 res://scripts/ui/modules/fish/FishingPanel.gd。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/fish/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/fish/FishingPanel.gd"


## 漁港是「點進去就要能玩」的模組，預設直接開射擊場。
func _default_tab() -> String:
	return "play"


## 漁港分頁名字：玩法＝捕魚、掛機＝船塢。
func _play_tab_label() -> String:
	return "捕魚"


func _auto_tab_label() -> String:
	return "船塢"


## 漁港分頁列：左右對稱留白，兩顆分頁鍵等寬置中。
## 舊版只靠 add_below_header 的 176px 右邊距避開右上圓形鍵，
## 整組分頁鍵被推向左，右側留下一塊沒用到的空白。
## 圓形鍵在 y=54~166，分頁列在其下方，不會被蓋到，所以改成左右同寬留白。
func _tab_row_side_inset() -> int:
	return 32
