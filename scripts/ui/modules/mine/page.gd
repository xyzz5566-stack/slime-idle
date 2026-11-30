extends UIPage

## ============================================================================
## mine/page.gd — 挖礦頁模組
##
## 版面：能量條 → 7×7 礦坑視窗（可上下捲動）→ 三種開採模式 → 工具列
## 資料全來自 MiningSystem，本頁不自己算產出或扣資源。
## ============================================================================

const VISIBLE_ROWS: int = 7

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
var _hint_label: Label = null

var _mode: String = "dig"


func _build_body() -> void:
	_mining = get_node_or_null("/root/MiningSystem")

	build_header()
	add_below_header(ResourceBar.new())

	_build_energy_card()
	_build_grid_card()
	_build_mode_row()
	_build_tool_row()
	_build_footer()

	# 礦坑／地圖都是固定高度大區塊，小螢幕上整頁會超出可視高度，
	# 改成可捲動才不會被底部導覽列蓋住。
	enable_scroll()


# ---------------------------------------------------------------------------
# 能量條
# ---------------------------------------------------------------------------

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

	# 上／下捲動按鈕（手機上比滑動可靠，滑動另外也支援）
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 10)
	box.add_child(nav)

	var up := UIStyle.button("▲ 上層", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	up.pressed.connect(func() -> void: _scroll(-VISIBLE_ROWS))
	nav.add_child(up)

	var down := UIStyle.button("▼ 下層", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	down.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	down.pressed.connect(func() -> void: _scroll(VISIBLE_ROWS))
	nav.add_child(down)


	_grid = load("res://scripts/ui/modules/mine/MineGrid.gd").new()
	_grid.set("system", _mining)
	_grid.custom_minimum_size = Vector2(0, 600)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.connect("cell_pressed", _on_cell_pressed)
	box.add_child(_grid)

	_hint_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint_label)


func _scroll(delta_rows: int) -> void:
	if _grid != null:
		_grid.call("scroll_rows", delta_rows)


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
	_refresh_hint()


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
	_refresh_stats_only()


func _on_energy_changed(_cur: int, _max: int) -> void:
	_refresh_energy()


func _on_tools_changed(_counts: Dictionary) -> void:
	_refresh_tools()


func _refresh() -> void:
	_restyle_modes()
	_refresh_energy()
	_refresh_tools()
	_refresh_stats_only()
	_refresh_hint()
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
		_energy_title.text = "鎬子 %d/%d" % [cur, mx]

	var secs := int(_mining.call("seconds_to_full"))
	if secs <= 0:
		_energy_hint.text = "鎬子已滿"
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
	var deepest := int(_mining.call("get_max_depth_reached"))
	var total_ore := int(_mining.call("get_total_ore_mined"))
	var depth_text := "尚未開挖" if deepest <= 0 else "最深 %d m" % deepest
	_stats_label.text = "%s　·　累計礦石 %s" % [depth_text, UIStyle.fmt_num(total_ore)]


func _refresh_hint() -> void:
	if _hint_label == null:
		return
	match _mode:
		"dig":
			_hint_label.text = "點亮的菱形是這一欄的下一格；只能往下，不能往回"
		"bomb":
			_hint_label.text = "炸彈可清掉黑曜石；點某一欄的下一格附近即可"
		"drill":
			_hint_label.text = "點一欄，直接往下貫穿 8 層（含黑曜石）"
		_:
			_hint_label.text = ""


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_cell_pressed(x: int, y: int) -> void:
	if _mining == null:
		return

	match _mode:
		"dig":
			var result: Dictionary = _mining.call("dig_cell", x, y) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法挖掘")))
				return
			var cell_id := str(result.get("cell", ""))
			if cell_id == "dirt":
				pass  # 泥土本來就沒有產出，不用提示
			elif cell_id == "hard_rock":
				toast("硬岩石 · 耗 3 下")
				_report_gain(result.get("gained", {}))
			else:
				_report_gain(result.get("gained", {}))
			if _grid != null:
				_grid.call("follow_deepest")
		"bomb":
			var result: Dictionary = _mining.call("use_bomb", x, y) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法使用炸彈")))
				return
			_report_gain(result.get("gained", {}))
		"drill":
			var result: Dictionary = _mining.call("use_drill", x) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法使用鑽頭")))
				return
			_report_gain(result.get("gained", {}))
	_refresh()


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
		if _energy_hint.text != "鎬子已滿":
			_energy_hint.text = "鎬子已滿"
		return
	_energy_hint.text = "回滿還需 %s" % UIStyle.fmt_clock(float(secs))
	_energy_bar.value = float(int(_mining.call("get_energy")))
	_energy_label.text = "%d / %d" % [
		int(_mining.call("get_energy")), int(_mining.call("get_energy_max"))
	]
