extends ModuleHub

## 探勘：玩法（格子挖掘）／掛機（自動採礦 + 礦工 + 鍛造）雙頁切換。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/mine/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/mine/MiningPanel.gd"


## 探勘同理：進頁面先看到礦場，而不是掛機數字。
func _default_tab() -> String:
	return "play"
