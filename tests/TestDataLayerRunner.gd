extends SceneTree

## 第 1 批（資料層）測試入口：
##   godot --headless --path <dir> -s res://tests/TestDataLayerRunner.gd
func _initialize() -> void:
	var runner: Node = load("res://tests/TestDataLayer.gd").new()
	runner.name = "TestDataLayer"
	root.add_child(runner)
