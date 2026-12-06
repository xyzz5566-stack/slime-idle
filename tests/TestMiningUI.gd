extends Node

## ============================================================================
## TestMiningUI.gd — 挖礦頁 UI 冒煙測試
##
## 只驗畫面與互動，不重驗資料層（那是 TestMining）：
##   1 炸彈鈕是橘色、鑽頭鈕是藍色、購買鈕亮金色（不是舊的深灰底）
##   2 點道具會亮出金色外框，接著點礦坑格子就直接施放（不必再點一次道具）
##   3 礦坑格子不再印 N/R 稀有度字母
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var mining: Node
var md: Node
var page: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	mining = get_node_or_null("/root/MiningSystem")
	md = get_node_or_null("/root/MineData")
	check("GameManager 存在", gm != null)
	check("MiningSystem 存在", mining != null)
	if gm == null or mining == null or md == null:
		_finish()
		return

	mining.set("mine_seed", 123456789)
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("max_depth_reached", 0)
	mining.set("energy", 150.0)
	mining.set("tool_counts", {"bomb": 5, "drill": 5})

	var script: Script = load("res://scripts/ui/modules/mine/page.gd")
	check("挖礦 page.gd 可載入", script != null)
	if script == null:
		_finish()
		return
	page = Control.new()
	page.set_script(script)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	await get_tree().process_frame
	await get_tree().process_frame

	_test_tool_buttons()
	await _test_tap_then_cell()
	_test_no_rarity_letters()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _chip_bg(kind: String) -> Color:
	var chips: Dictionary = page.get("_tool_chips") as Dictionary
	if not chips.has(kind):
		return Color(0, 0, 0, 0)
	var chip: PanelContainer = chips[kind]
	var box := chip.get_theme_stylebox("panel") as StyleBoxFlat
	if box == null:
		return Color(0, 0, 0, 0)
	return box.bg_color


func _btn_bg(button: Button) -> Color:
	var box := button.get_theme_stylebox("normal") as StyleBoxFlat
	if box == null:
		return Color(0, 0, 0, 0)
	return box.bg_color


## 炸彈橘、鑽頭藍、購買金：顏色都用色相判斷，避免亮度微調就紅燈。
func _test_tool_buttons() -> void:
	print("--- 道具大按鈕配色 ---")
	var bomb := _chip_bg("bomb")
	var drill := _chip_bg("drill")
	check("炸彈鈕偏橘（R 最高）", bomb.r > bomb.g and bomb.g > bomb.b, str(bomb))
	check("炸彈鈕夠醒目（明亮）", bomb.get_luminance() > 0.45, str(bomb.get_luminance()))
	check("鑽頭鈕偏藍（B 最高）", drill.b > drill.g and drill.b > drill.r, str(drill))
	check("鑽頭鈕夠醒目（明亮）", drill.get_luminance() > 0.45, str(drill.get_luminance()))

	var buy: Button = page.get("_bomb_btn") as Button
	check("購買鈕存在", buy != null)
	if buy != null:
		var bg := _btn_bg(buy)
		check("購買鈕亮金色", bg.r > 0.9 and bg.g > 0.7 and bg.b < 0.6, str(bg))
		check("購買鈕顯示價格", buy.text.contains("購買"), buy.text)
	var buy_drill: Button = page.get("_drill_btn") as Button
	check("鑽頭購買鈕也是金色",
		buy_drill != null and _btn_bg(buy_drill).b < 0.6, "")


## 點道具亮框 → 直接點礦坑格子就施放。
func _test_tap_then_cell() -> void:
	print("--- 點選後直接點格子施放 ---")
	var chips: Dictionary = page.get("_tool_chips") as Dictionary
	var chip: Control = chips.get("bomb") as Control
	check("炸彈晶片存在", chip != null)
	if chip == null:
		return
	chip.emit_signal("tapped", chip)
	await get_tree().process_frame
	check("點炸彈後進入炸彈模式", str(page.get("_mode")) == "bomb", str(page.get("_mode")))
	var selected_box := chip.get_theme_stylebox("panel") as StyleBoxFlat
	check("選中的炸彈有金色亮框",
		selected_box != null and selected_box.border_width_top >= 4
		and selected_box.border_color.r > 0.9, str(selected_box.border_width_top if selected_box else 0))

	var before := int(mining.call("get_tool_count", "bomb"))
	var grid: Control = page.get("_grid") as Control
	check("礦坑格子存在", grid != null)
	if grid == null:
		return
	# 找一個真的可施放的格子（推進列中間）再送出點擊。
	var hit := Vector2i(-1, -1)
	for y: int in range(int(mining.get("map_top")), int(mining.call("bottom_row")) + 1):
		for x: int in range(7):
			if int(mining.call("cell_state", x, y)) == int(mining.get("STATE_REACHABLE")):
				hit = Vector2i(x, y)
				break
		if hit.x >= 0:
			break
	check("有可施放的格子", hit.x >= 0, str(hit))
	if hit.x < 0:
		return
	grid.emit_signal("cell_pressed", hit.x, hit.y)
	await get_tree().process_frame
	var after := int(mining.call("get_tool_count", "bomb"))
	check("點格子直接消耗 1 顆炸彈", after == before - 1, "%d → %d" % [before, after])


## 稀有度字母已從格子移除：_draw_ore_mark 不再接受／繪製 rarity 字串。
func _test_no_rarity_letters() -> void:
	print("--- 格子不再印稀有度字母 ---")
	var src := FileAccess.get_file_as_string("res://scripts/ui/modules/mine/MineGrid.gd")
	check("礦格不再讀 rarity 欄位", not src.contains("get(\"rarity\""))
	check("礦格保留發光邊框", src.contains("_draw_glow_border"))
	check("礦格仍畫礦石菱形", src.contains("draw_colored_polygon"))
