extends UIPage

## 飄字（獨立檔案，用 preload 不依賴 class_name 匯入順序）。
const FloatTextScript = preload("res://scripts/ui/shared/FloatText.gd")

## ============================================================================
## mine/page.gd — 挖礦頁模組
##
## 版面：能量條 → 7×7 礦坑視窗（可上下捲動）→ 三種開採模式 → 工具列
## 資料全來自 MiningSystem，本頁不自己算產出或扣資源。
## ============================================================================



var _mining: Node = null
var _grid: Control = null

var _energy_title: Label = null
var _energy_bar: ProgressBar = null
var _energy_label: Label = null
var _energy_hint: Label = null

var _mode_buttons: Dictionary = {}   ## mode -> Button
var _bomb_btn: Button = null
var _drill_btn: Button = null
var _bomb_label: Label = null
var _drill_label: Label = null

var _stats_label: Label = null
var _help_btn: Button = null
var _depth_label: Label = null
var _depth_sub: Label = null

var _mode: String = "dig"


func _build_body() -> void:
	_mining = get_node_or_null("/root/MiningSystem")

	build_header()

	_build_depth_card()
	_build_energy_card()
	_build_fever_bar()
	# 模式切換放在礦坑上方：原本排在格子下面，1080×1920 一開頁就被
	# 底部導覽列蓋住，玩家根本看不到「炸彈／鎬子／鑽頭」可以切。
	_build_mode_row()
	_build_grid_card()
	_build_tool_row()
	_build_footer()

	# 礦坑／地圖都是固定高度大區塊，小螢幕上整頁會超出可視高度，
	# 改成可捲動才不會被底部導覽列蓋住。
	enable_scroll()


# ---------------------------------------------------------------------------
# 深度（最顯眼的位置）
# ---------------------------------------------------------------------------

## 深度是玩家唯一在追的數字（換鎬子、換礦種都看它），所以放在礦坑正上方
## 大字顯示；原本縮在頁尾小字，挖了半天不知道自己多深。
func _build_depth_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)

	_depth_label = UIStyle.title("0 m", 96, UIStyle.GOLD)
	_depth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_depth_label)

	_depth_sub = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	_depth_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_depth_sub)


func _refresh_depth() -> void:
	if _depth_label == null or _mining == null:
		return
	var depth := int(_mining.call("get_deepest_dug"))
	_depth_label.text = "%d m" % depth
	var tier: Dictionary = _mining.call("current_tier") as Dictionary
	var tier_name := str(tier.get("name", "礦脈"))
	var deepest := int(_mining.call("get_max_depth_reached"))
	if deepest > 0:
		_depth_sub.text = "最深 %d m　·　目前礦脈：%s" % [maxi(deepest, depth), tier_name]
	else:
		_depth_sub.text = "目前礦脈：%s" % tier_name


# ---------------------------------------------------------------------------
# 能量條
# ---------------------------------------------------------------------------

## 黃金時間能量條：貼在能量卡下面，跟鎬子能量同一區。
## 玩家在這裡最常猛丟炸彈，所以挖礦的狂熱條一定要看得到。
func _build_fever_bar() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	content().add_child(card)
	var bar: Control = load("res://scripts/ui/shared/FeverBar.gd").new()
	bar.call("setup", "mining")
	card.add_child(bar)


## ? 緊貼「挖礦」標題右側，規則與機率說明全部收進彈窗。
func make_header_action() -> Control:
	_help_btn = UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_help_btn.custom_minimum_size = Vector2(56, 56)
	_help_btn.pressed.connect(_on_help_pressed)
	return _help_btn


func _on_help_pressed() -> void:
	var modal := MiningHelpModal.new()
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var scene := get_tree().current_scene
		if scene != null:
			scene.add_child(modal)


func _build_energy_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)

	_energy_title = UIStyle.label("鎬子", 28, UIStyle.TEXT_LIGHT)
	row.add_child(_energy_title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_energy_label = UIStyle.label("", 30, UIStyle.MINT)
	row.add_child(_energy_label)

	_energy_bar = ProgressBar.new()
	_energy_bar.custom_minimum_size = Vector2(0, 26)
	_energy_bar.show_percentage = false
	_energy_bar.max_value = 1.0
	_energy_bar.value = 1.0

	var bg := UIStyle.panel(UIStyle.BG_DEEP, 13)
	var fill := UIStyle.panel(UIStyle.MINT, 13)
	_energy_bar.add_theme_stylebox_override("background", bg)
	_energy_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(_energy_bar)

	_energy_hint = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_energy_hint)


# ---------------------------------------------------------------------------
# 礦坑
# ---------------------------------------------------------------------------

func _build_grid_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 14)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	_grid = load("res://scripts/ui/modules/mine/MineGrid.gd").new()
	_grid.set("system", _mining)
	# 圖例移除後可以放大回 620：7 列 × 88，格子在直屏上更好點。
	_grid.custom_minimum_size = Vector2(0, 620)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.connect("cell_pressed", _on_cell_pressed)
	box.add_child(_grid)





# ---------------------------------------------------------------------------
# 模式切換
# ---------------------------------------------------------------------------

func _build_mode_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	content().add_child(row)

	for entry: Array in [["bomb", "炸彈"], ["dig", "鎬子"], ["drill", "鑽頭"]]:
		var mode := str(entry[0])
		var button := UIStyle.button(str(entry[1]), UIStyle.BG_PANEL, UIStyle.TEXT_LIGHT, 28)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void: _set_mode(mode))
		row.add_child(button)
		_mode_buttons[mode] = button


func _set_mode(mode: String) -> void:
	_mode = mode
	if _grid != null:
		_grid.set("mode", mode)
		_grid.queue_redraw()
	_restyle_modes()


func _restyle_modes() -> void:
	for mode: Variant in _mode_buttons.keys():
		var button: Button = _mode_buttons[mode]
		var active := str(mode) == _mode
		var bg := UIStyle.MINT if active else UIStyle.BG_PANEL
		var fg := UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT
		UIStyle.apply_button_style(button, bg, fg, true)


# ---------------------------------------------------------------------------
# 工具列
# ---------------------------------------------------------------------------

func _build_tool_row() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	for kind: String in ["bomb", "drill"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		box.add_child(row)

		var name_text := "炸彈" if kind == "bomb" else "鑽頭"
		var icon := UIStyle.label(name_text, 28, UIStyle.TEXT_LIGHT)
		icon.custom_minimum_size = Vector2(90, 0)
		row.add_child(icon)

		var count_label := UIStyle.label("×0", 28, UIStyle.GOLD)
		count_label.custom_minimum_size = Vector2(70, 0)
		row.add_child(count_label)

		var buy := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buy.pressed.connect(func() -> void: _buy(kind))
		row.add_child(buy)

		if kind == "bomb":
			_bomb_label = count_label
			_bomb_btn = buy
		else:
			_drill_label = count_label
			_drill_btn = buy


func _buy(kind: String) -> void:
	if _mining == null:
		return
	var result: Dictionary = _mining.call("buy_tool", kind) as Dictionary
	if bool(result.get("ok", false)):
		toast("買到 1 個，花了 %d 金幣" % int(result.get("paid", 0)))
	else:
		toast(str(result.get("reason", "無法購買")))
	_refresh()


# ---------------------------------------------------------------------------
# 頁尾統計
# ---------------------------------------------------------------------------

func _build_footer() -> void:
	_stats_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content().add_child(_stats_label)


# ---------------------------------------------------------------------------
# 生命週期 / 綁定
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()


func _connect_signals() -> void:
	if _mining == null:
		return
	if _mining.has_signal("mining_changed"):
		_mining.connect("mining_changed", _on_mining_changed)
	if _mining.has_signal("energy_changed"):
		_mining.connect("energy_changed", _on_energy_changed)
	if _mining.has_signal("tools_changed"):
		_mining.connect("tools_changed", _on_tools_changed)


func _on_mining_changed() -> void:
	if _grid != null:
		_grid.queue_redraw()
	_refresh_depth()
	_refresh_stats_only()


func _on_energy_changed(_cur: int, _max: int) -> void:
	_refresh_energy()


func _on_tools_changed(_counts: Dictionary) -> void:
	_refresh_tools()


func _refresh() -> void:
	_restyle_modes()
	_refresh_depth()
	_refresh_energy()
	_refresh_tools()
	_refresh_stats_only()
	if _grid != null:
		_grid.queue_redraw()


func _refresh_energy() -> void:
	if _mining == null or _energy_bar == null:
		return
	var cur := int(_mining.call("get_energy"))
	var mx := int(_mining.call("get_energy_max"))
	_energy_bar.max_value = float(mx)
	_energy_bar.value = float(cur)
	_energy_label.text = "%d / %d" % [cur, mx]
	if _energy_title != null:
		# 鎬子會隨最深深度換名字（木鎬→銅鎬→…），玩家看得出自己往下推進了。
		# 數值只印一次：右邊那顆 label 已經是「150 / 150」，
		# 標題再寫一次會在 1080 寬的卡片裡擠成「木鎬 150/150 … 150 / 150」。
		_energy_title.text = str(_mining.call("get_pickaxe_name"))

	var secs := int(_mining.call("seconds_to_full"))
	if secs <= 0:
		_energy_hint.text = "已滿"
	else:
		_energy_hint.text = "回滿還需 %s" % UIStyle.fmt_clock(float(secs))


func _refresh_tools() -> void:
	if _mining == null:
		return
	if _bomb_label != null:
		_bomb_label.text = "×%d" % int(_mining.call("get_tool_count", "bomb"))
	if _drill_label != null:
		_drill_label.text = "×%d" % int(_mining.call("get_tool_count", "drill"))
	if _bomb_btn != null:
		_bomb_btn.text = "購買 %d 金幣" % int(_mining.call("get_tool_price", "bomb"))
	if _drill_btn != null:
		_drill_btn.text = "購買 %d 金幣" % int(_mining.call("get_tool_price", "drill"))


func _refresh_stats_only() -> void:
	if _mining == null or _stats_label == null:
		return
	var total_ore := int(_mining.call("get_total_ore_mined"))
	_stats_label.text = "累計礦石 %s" % UIStyle.fmt_num(total_ore)


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_cell_pressed(x: int, y: int) -> void:
	if _mining == null:
		return

	var spot := _cell_spot(x, y)
	match _mode:
		"dig":
			var result: Dictionary = _mining.call("dig_cell", x, y) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法挖掘")))
				return
			var cell_id := str(result.get("cell", ""))
			var tier_name := str(result.get("tier_name", ""))
			var tier_color := str(result.get("tier_color", ""))
			if cell_id == "dirt":
				_float_at(spot, "挖開", Color("#9aa7b4"), 24)
			elif cell_id == "hard_rock":
				_float_at(spot, "硬岩 ×3", Color("#d4d4d8"), 24)
			if not tier_name.is_empty():
				# 直接寫「+1 藍晶礦」：玩家要知道挖到的是哪一種礦，不是「+1 礦石」。
				var color := Color(tier_color) if not tier_color.is_empty() else UIStyle.GOLD
				_float_at(spot, "+%d %s" % [int(result.get("gained", {}).get("ore", 0)), tier_name], color, 28)
			if _grid != null:
				_grid.queue_redraw()
		"bomb":
			var result: Dictionary = _mining.call("use_bomb", x, y) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法使用炸彈")))
				return
			_float_cells(result.get("cell_gains", []))
			_report_gain(result.get("gained", {}))
		"drill":
			var result: Dictionary = _mining.call("use_drill", x) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法使用鑽頭")))
				return
			_float_cells(result.get("cell_gains", []))
			_report_gain(result.get("gained", {}))
	_refresh()


## 格子的本地座標（給飄字定位）；拿不到就回 (-1,-1)。
func _cell_spot(x: int, y: int) -> Vector2:
	if _grid == null or not _grid.has_method("cell_center"):
		return Vector2(-1, -1)
	var spot: Vector2 = _grid.call("cell_center", x, y)
	return spot


## 在格子上方飄「+N 礦名」，顏色跟礦種一致。
func _float_at(spot: Vector2, text: String, color: Color, font_size: int = 28) -> void:
	if _grid == null or spot.x < 0.0:
		return
	FloatTextScript.spawn(_grid, spot, text, color, font_size)


## 炸彈／鑽頭一次打很多格：只挑有產出的格飄字（全飄會糊成一片）。
func _float_cells(cell_gains: Variant) -> void:
	if typeof(cell_gains) != TYPE_ARRAY:
		return
	var shown := 0
	for entry: Variant in (cell_gains as Array):
		if shown >= 5:
			break
		var row: Array = entry as Array
		if row.size() < 5:
			continue
		var spot := _cell_spot(int(row[0]), int(row[1]))
		var color := Color(str(row[4])) if not str(row[4]).is_empty() else UIStyle.GOLD
		_float_at(spot, "+%d %s" % [int(row[2]), str(row[3])], color, 24)
		shown += 1


func _report_gain(gained: Variant) -> void:
	if typeof(gained) != TYPE_DICTIONARY:
		return
	var parts: Array[String] = []
	for key: Variant in (gained as Dictionary).keys():
		var amount := int((gained as Dictionary)[key])
		if amount <= 0:
			continue
		parts.append("%s +%d" % [resource_name(str(key)), amount])
	if parts.is_empty():
		return
	toast("　".join(parts))


# ---------------------------------------------------------------------------
# 每幀只更新倒數文字，不重建任何節點
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _mining == null or _energy_hint == null:
		return
	var secs := int(_mining.call("seconds_to_full"))
	if secs <= 0:
		if _energy_hint.text != "已滿":
			_energy_hint.text = "已滿"
		return
	_energy_hint.text = "回滿還需 %s" % UIStyle.fmt_clock(float(secs))
	_energy_bar.value = float(int(_mining.call("get_energy")))
	_energy_label.text = "%d / %d" % [
		int(_mining.call("get_energy")), int(_mining.call("get_energy_max"))
	]
