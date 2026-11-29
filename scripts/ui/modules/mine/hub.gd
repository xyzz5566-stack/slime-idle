extends ModuleHub

## 挖礦：玩法（格子挖掘）／掛機（自動採礦 + 礦工 + 鍛造）雙頁切換。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/mine/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/mine/MiningPanel.gd"


## 挖礦同理：進頁面先看到礦坑，而不是掛機數字。
func _default_tab() -> String:
	return "play"
