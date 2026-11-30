extends Node

## 把 UIRoot 實際渲染後截圖，用來肉眼檢查版面（headless 測不到「醜」）。
## 執行：godot --path . --headless -- --shot=/tmp/home.png --page=home
## 注意：headless 沒有真正的 renderer，需用 --display-driver dummy + 手動 viewport。
## 因此這裡改用「非 headless + xvfb」執行；此檔只在有顯示環境時有效。

var target_page := "home"
var target_tab := ""
var out_path := "/tmp/shot.png"
var ui: Control = null


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--page="):
			target_page = arg.substr(7)
		elif arg.begins_with("--shot="):
			out_path = arg.substr(7)
		elif arg.begins_with("--tab="):
			target_tab = arg.substr(6)
		elif arg.begins_with("--stats="):
			_apply_stats(arg.substr(8))
		elif arg.begins_with("--progress="):
			_apply_progress(int(arg.substr(11)))
		elif arg.begins_with("--used="):
			_apply_used_budget(float(arg.substr(7)))

	# 截圖時不要被離線收益彈窗蓋住版面。
	var gm_node := get_node_or_null("/root/GameManager")
	if gm_node != null:
		gm_node.set("offline_min_seconds_to_show", 99999999)
		if gm_node.has_method("take_offline_report"):
			gm_node.call("take_offline_report")

	var root_script: Script = load("res://scripts/ui/UIRoot.gd")
	ui = Control.new()
	ui.set_script(root_script)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ui)

	await get_tree().process_frame
	await get_tree().process_frame
	ui.call("_show_page", target_page)

	# 雙頁模組（掛機／玩法）可指定要看哪一個分頁。
	if not target_tab.is_empty():
		var pages: Dictionary = ui.get("pages")
		if pages.has(target_page):
			var page: Control = pages[target_page]
			if page.has_method("show_tab"):
				page.call("show_tab", target_tab)

	# 讓版面與 SlimeView 的 _draw 跑幾幀
	for _i in range(8):
		await get_tree().process_frame

	# 截圖工具不需要離線結算彈窗擋版面。
	_clear_offline_popups(ui)

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out_path)
	print("SHOT ", out_path, " -> ", error_string(err), " size=", img.get_size())
	get_tree().quit(0 if err == OK else 1)


func _clear_offline_popups(node: Node) -> void:
	var popup_script: Script = load("res://scripts/ui/modals/OfflineRewardPopup.gd")
	for child in node.get_children():
		if child.get_script() == popup_script:
			node.remove_child(child)
			child.queue_free()
		else:
			_clear_offline_popups(child)


## --stats=hp,atk,spd,crit：調戰力看版面。
## --progress=N:設定關卡進度（N=已通關的最高索引，-1 = 未通關）。
func _apply_stats(spec: String) -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm == null:
		return
	var parts := spec.split(",")
	var keys := ["max_hp", "attack", "attack_speed", "crit_rate"]
	for i in range(mini(parts.size(), keys.size())):
		gm.base_stats[keys[i]] = float(parts[i])
	if gm.has_method("mark_dirty"):
		gm.call("mark_dirty")


func _apply_progress(cleared_index: int) -> void:
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null and stage.has_method("debug_set_progress"):
		stage.call("debug_set_progress", cleared_index)


## --used=N:預設已用多少後追額度（看遞減後的畫面）。
func _apply_used_budget(used: float) -> void:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return
	cooking.set("catchup_used", {"max_hp": used, "attack": used / 7.8})
