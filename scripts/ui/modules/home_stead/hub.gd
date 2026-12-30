extends ModuleHub

## 自動產生：HomesteadHub — 玩法／掛機 雙頁切換。
## 手動玩法走 res://scripts/ui/modules/home_stead/page.gd，掛機面板走 res://scripts/ui/modules/home_stead/HomesteadPanel.gd。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/home_stead/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/home_stead/HomesteadPanel.gd"


## 田莊分頁名字：玩法＝種田、掛機＝農舍。
func _play_tab_label() -> String:
	return "種田"


func _auto_tab_label() -> String:
	return "農舍"
