extends UIPage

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
var _hint_label: Label = null
var _tier_row: HBoxContainer = null

var _mode: String = "dig"


func _build_body() -> void:
	_mining = get_node_or_null("/root/MiningSystem")

	build_header()
	add_below_header(ResourceBar.new())

	_build_energy_card()
	_build_tier_row()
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
# 稀有度圖例
# ---------------------------------------------------------------------------

## 一列六階礦種色塊：玩家看到格子顏色才知道「這格值不值得挖」。
## 顏色全部取自 data/ore_tiers.json，新增礦種不必改程式。
## 目前深度對應的那一階會加亮框，往上換階時一眼看得出來。
func _build_tier_row() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 14)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	_tier_row = HBoxContainer.new()
	_tier_row.add_theme_constant_override("separation", 8)
	box.add_child(_tier_row)

	# 這裡不直接畫 chips：MineData 也是 autoload，UI 有時比它先 _ready，
	# 那時 tiers 還是空的（實測整條圖例變成空白）。實際內容交給
	# _ensure_tier_chips()，在第一次 refresh 時補上。
	_refresh_tier_row()


## 建立六階色塊（只做一次）。MineData 尚未載入時直接跳過，下次 refresh 再補。
func _ensure_tier_chips() -> bool:
	if _tier_row == null or _tier_row.get_child_count() > 0:
		return true
	var md := get_node_or_null("/root/MineData")
	if md == null or typeof(md.get("tiers")) != TYPE_ARRAY:
		return false
	var list: Array = md.get("tiers") as Array
	if list.is_empty():
		return false

	for raw: Variant in list:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var t: Dictionary = raw
		var chip := VBoxContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.add_theme_constant_override("separation", 2)

		var color := Color(str(t.get("color", "#9aa7b4")))
		# Label 沒有 "normal" stylebox（只有 font/shadow 那些），
		# 所以色塊要用 Panel 畫，不然會是一條空白（實際踩過）。
		var swatch := Panel.new()
		swatch.custom_minimum_size = Vector2(0, 24)
		swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swatch.add_theme_stylebox_override("panel", UIStyle.panel(color, 8))
		chip.add_child(swatch)

		var name_label := UIStyle.label(str(t.get("name", "")), 18, UIStyle.TEXT_MUTED)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		chip.add_child(name_label)

		_tier_row.add_child(chip)
	return true


## 依目前最深深度，把對應階的名稱標亮（其他階維持灰字）。
func _refresh_tier_row() -> void:
	if _tier_row == null or _mining == null:
		return
	if not _ensure_tier_chips():
		return
	var md := get_node_or_null("/root/MineData")
	if md == null:
		return
	var cur: Dictionary = _mining.call("current_tier") as Dictionary
	var cur_id := str(cur.get("id", ""))
	var list: Array = []
	if typeof(md.get("tiers")) == TYPE_ARRAY:
		list = md.get("tiers") as Array
	for i in range(mini(list.size(), _tier_row.get_child_count())):
		var t: Dictionary = list[i] as Dictionary
		var chip: Node = _tier_row.get_child(i)
		if chip.get_child_count() < 2:
			continue
		var name_label: Label = chip.get_child(1) as Label
		var active := str(t.get("id", "")) == cur_id
		name_label.add_theme_color_override(
			"font_color",
			Color(str(t.get("color", "#9aa7b4"))) if active else UIStyle.TEXT_MUTED
		)
		name_label.text = "%s%s" % [str(t.get("name", "")), "　◀" if active else ""]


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
	# 560 而非 640：上面多了稀有度圖例，640 會讓工具列被導覽列切掉
	# （可捲動但仍難按）。7 列 × 80 剛好還看得清楚。
	_grid.custom_minimum_size = Vector2(0, 560)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.connect("cell_pressed", _on_cell_pressed)
	box.add_child(_grid)

	_hint_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint_label)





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
	_refresh_tier_row()


func _on_energy_changed(_cur: int, _max: int) -> void:
	_refresh_energy()


func _on_tools_changed(_counts: Dictionary) -> void:
	_refresh_tools()


func _refresh() -> void:
	_restyle_modes()
	_refresh_energy()
	_refresh_tools()
	_refresh_stats_only()
	_refresh_tier_row()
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
		# 鎬子會隨最深深度換名字（木鎬→銅鎬→…），玩家看得出自己往下推進了。
		_energy_title.text = "%s %d/%d" % [str(_mining.call("get_pickaxe_name")), cur, mx]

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
	var deepest := int(_mining.call("get_max_depth_reached"))
	var total_ore := int(_mining.call("get_total_ore_mined"))
	var depth_text := "尚未開挖" if deepest <= 0 else "最深 %d m" % deepest
	_stats_label.text = "%s　·　累計礦石 %s" % [depth_text, UIStyle.fmt_num(total_ore)]


func _refresh_hint() -> void:
	if _hint_label == null:
		return
	match _mode:
		"dig":
			_hint_label.text = "亮的格子代表可以挖：上下左右任一面通了就能推進"
		"bomb":
			_hint_label.text = "炸彈清 3×3；移到格子上會先顯示會炸到哪裡"
		"drill":
			_hint_label.text = "點一欄直接往下貫穿；移到格子上會先顯示整條鑽孔"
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
				_grid.queue_redraw()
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
		if _energy_hint.text != "已滿":
			_energy_hint.text = "已滿"
		return
	_energy_hint.text = "回滿還需 %s" % UIStyle.fmt_clock(float(secs))
	_energy_bar.value = float(int(_mining.call("get_energy")))
	_energy_label.text = "%d / %d" % [
		int(_mining.call("get_energy")), int(_mining.call("get_energy_max"))
	]
