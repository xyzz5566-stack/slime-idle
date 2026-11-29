extends SceneTree

## 驗證：切到子頁面後，右上角圓形鍵只留 home 一顆。

func _initialize() -> void:
	_run()

func _run() -> void:
	var main_scene: PackedScene = load("res://scenes/Main.tscn")
	if main_scene == null:
		print("FAIL: no Main.tscn")
		quit(1)
		return
	var inst: Node = main_scene.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	await process_frame

	var ui := root.get_node_or_null("UIRoot")
	if ui == null:
		for child in root.get_children():
			if child.name == "UIRoot" or child.has_method("goto_page"):
				ui = child
				break
	if ui == null:
		print("FAIL: no UIRoot")
		quit(1)
		return

	ui.call("goto_page", "home")
	await process_frame
	var wrappers: Dictionary = ui.get("_corner_wrappers")
	print("home visible: ", _report(wrappers))

	ui.call("goto_page", "fish")
	await process_frame
	await process_frame
	print("fish visible: ", _report(wrappers))

	ui.call("goto_page", "market")
	await process_frame
	print("market visible: ", _report(wrappers))

	quit(0)


func _report(wrappers: Dictionary) -> String:
	var parts: Array[String] = []
	for key: String in wrappers.keys():
		var node: Variant = wrappers[key]
		var visible := false
		if node is CanvasItem:
			visible = (node as CanvasItem).visible
		parts.append("%s=%s" % [key, str(visible)])
	parts.sort()
	return ", ".join(parts)
