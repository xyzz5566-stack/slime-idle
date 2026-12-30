extends ModuleHub

## 自動產生：CookHub — 玩法／掛機 雙頁切換。
## 手動玩法走 res://scripts/ui/modules/cook/page.gd，掛機面板走 res://scripts/ui/modules/cook/CookingPanel.gd。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/cook/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/cook/CookingPanel.gd"


## 廚房分頁名字：玩法＝下廚、掛機＝餐坊。
func _play_tab_label() -> String:
	return "下廚"


func _auto_tab_label() -> String:
	return "餐坊"
