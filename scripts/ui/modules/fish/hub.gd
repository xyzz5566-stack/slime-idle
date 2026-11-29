extends ModuleHub

## 自動產生：FishHub — 玩法／掛機 雙頁切換。
## 手動玩法走 res://scripts/ui/modules/fish/page.gd，掛機面板走 res://scripts/ui/modules/fish/FishingPanel.gd。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/fish/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/fish/FishingPanel.gd"


## 釣魚是「點進去就要能玩」的模組，預設直接開射擊場。
func _default_tab() -> String:
	return "play"
