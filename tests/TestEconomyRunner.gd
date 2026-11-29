extends SceneTree

## ============================================================================
## TestEconomyRunner.gd — 經濟測試的純 GDScript 入口
##
## 為什麼不用 .tscn：專案規則禁止新增場景檔（唯一的例外是啟動殼
## scenes/Main.tscn）。先前為了跑經濟測試多開了一個 MainEconomy.tscn，
## 那是違規的，所以在這裡用 SceneTree 直接掛測試節點：
##
##   godot --headless --path <專案> -s res://tests/TestEconomyRunner.gd
##
## autoload 在 -s 模式下仍會載入（已實測），所以 TestEconomy 裡的
## /root/GameManager、/root/ResourceDB 照樣拿得到。
## ============================================================================


func _initialize() -> void:
	var runner: Node = load("res://tests/TestEconomy.gd").new()
	runner.name = "TestEconomy"
	root.add_child(runner)
