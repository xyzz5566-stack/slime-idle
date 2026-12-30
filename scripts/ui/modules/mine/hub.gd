extends ModuleHub

## 礦山：玩法（格子挖掘）／掛機（自動採礦 + 礦工 + 鍛造）雙頁切換。

func _gameplay_script_path() -> String:
	return "res://scripts/ui/modules/mine/page.gd"


func _panel_script_path() -> String:
	return "res://scripts/ui/modules/mine/MiningPanel.gd"


## 礦山同理：進頁面先看到礦場，而不是掛機數字。
func _default_tab() -> String:
	return "play"


## 礦山分頁名字：玩法＝挖礦、掛機＝煤窩。
func _play_tab_label() -> String:
	return "挖礦"


func _auto_tab_label() -> String:
	return "煤窩"
