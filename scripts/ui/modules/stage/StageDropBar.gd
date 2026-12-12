extends RefCounted

## 關卡掉落預覽列：建立、刷新、圖示與庫存提示。

var page = null

var _drop_row: HFlowContainer = null
var _drop_hint: Label = null
var _drop_selected_id: String = ""
var _drop_stage_id: String = ""


func setup(host) -> void:
	page = host


func build() -> Control:
	var holder := VBoxContainer.new()
	holder.add_theme_constant_override("separation", 8)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	holder.add_child(head)
	head.add_child(UIStyle.label("常駐掉落", 22, UIStyle.TEXT_MUTED))
	var tip := UIStyle.label("（點一下看庫存）", 20, UIStyle.TEXT_MUTED)
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tip)

	_drop_row = HFlowContainer.new()
	_drop_row.add_theme_constant_override("h_separation", 8)
	_drop_row.add_theme_constant_override("v_separation", 8)
	_drop_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(_drop_row)

	_drop_hint = UIStyle.label("", 22, UIStyle.GOLD)
	_drop_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drop_hint.clip_text = false
	holder.add_child(_drop_hint)
	return holder


func stage_drop_entries(stage_data: Dictionary) -> Array:
	var out: Array = []
	var seen: Dictionary = {}

	var first: Dictionary = stage_data.get("first_clear_rewards", {}) as Dictionary
	for key: Variant in first.keys():
		var id := str(key)
		if id.is_empty() or seen.has(id) or int(first[key]) <= 0:
			continue
		seen[id] = true
		out.append({"id": id, "first_clear": true, "rare": _looks_rare(id)})

	var table: Variant = stage_data.get("drop_table", [])
	if table is Array:
		for raw: Variant in (table as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw
			var id := str(entry.get("id", ""))
			if id.is_empty() or seen.has(id) or float(entry.get("chance", 1.0)) <= 0.0:
				continue
			seen[id] = true
			out.append({"id": id, "first_clear": false, "rare": _looks_rare(id)})

	for key_name: String in ["rare_drops", "rare_table"]:
		var rare: Variant = stage_data.get(key_name, null)
		if rare is Dictionary:
			for id_key: Variant in (rare as Dictionary).keys():
				var id := str(id_key)
				if id.is_empty() or seen.has(id):
					continue
				seen[id] = true
				out.append({"id": id, "first_clear": false, "rare": true})
		elif rare is Array:
			for raw: Variant in (rare as Array):
				var id := ""
				if typeof(raw) == TYPE_DICTIONARY:
					id = str((raw as Dictionary).get("id", ""))
				else:
					id = str(raw)
				if id.is_empty() or seen.has(id):
					continue
				seen[id] = true
				out.append({"id": id, "first_clear": false, "rare": true})
	return out


func _looks_rare(id: String) -> bool:
	var low := id.to_lower()
	return low.contains("essence") or id.contains("精華") \
		or low.contains("rare") or id.contains("長時")


func _drop_border_color(id: String, entry: Dictionary) -> Color:
	var low := id.to_lower()
	var is_essence := low.contains("essence") or id.contains("精華")
	var is_seed := low.contains("seed") or id.contains("種子")
	if is_essence:
		return Color("#FFD76E")
	if is_seed and (bool(entry.get("rare", false)) or id.contains("長時")):
		return Color("#C08CFF")
	if bool(entry.get("rare", false)):
		return Color("#C08CFF")
	return Color(1, 1, 1, 0.12)


func _chip_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIStyle.BG_PANEL_HI
	sb.set_corner_radius_all(12)
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.border_color = color
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _make_drop_chip(entry: Dictionary) -> Button:
	var id := str(entry.get("id", ""))
	var first := bool(entry.get("first_clear", false))
	var btn := Button.new()
	btn.clip_text = false
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.custom_minimum_size = Vector2(150, 68)
	btn.text = "%s\n%s · 持有 %d" % [
		page.resource_name(id),
		"首通掉落" if first else "常規掉落",
		inventory_of(id),
	]
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_constant_override("outline_size", 0)
	btn.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_color_override("font_hover_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_color_override("font_pressed_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	var sb := _chip_style(_drop_border_color(id, entry))
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_stylebox_override("disabled", sb)

	btn.pressed.connect(_on_drop_chip_pressed.bind(id))
	return btn


func refresh(stage_data: Dictionary) -> void:
	if _drop_row == null:
		return
	for child: Node in _drop_row.get_children():
		_drop_row.remove_child(child)
		child.queue_free()

	var stage_id := str(stage_data.get("id", ""))
	if stage_id != _drop_stage_id:
		_drop_stage_id = stage_id
		_drop_selected_id = ""

	var entries := stage_drop_entries(stage_data)
	if entries.is_empty():
		_drop_selected_id = ""
		if _drop_hint != null:
			_drop_hint.text = "本關沒有常駐掉落"
			_drop_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
		return

	var known := false
	for raw: Variant in entries:
		var entry: Dictionary = raw
		if str(entry.get("id", "")) == _drop_selected_id:
			known = true
		_drop_row.add_child(_make_drop_chip(entry))
	if not known:
		_drop_selected_id = str((entries[0] as Dictionary).get("id", ""))

	_refresh_drop_hint(entries)


func _on_drop_chip_pressed(id: String) -> void:
	_drop_selected_id = id
	if page._stage == null:
		return
	var stage_data: Dictionary = page._stage.call("get_stage_by_index", page._selected_index) as Dictionary
	_refresh_drop_hint(stage_drop_entries(stage_data))


func _refresh_drop_hint(entries: Array) -> void:
	if _drop_hint == null:
		return
	var chosen: Dictionary = {}
	for raw: Variant in entries:
		if typeof(raw) == TYPE_DICTIONARY and str((raw as Dictionary).get("id", "")) == _drop_selected_id:
			chosen = raw
			break
	if chosen.is_empty():
		_drop_hint.text = "點一下上方的掉落物查看庫存"
		_drop_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
		return
	var tag := "首通掉落" if bool(chosen.get("first_clear", false)) else "常規掉落"
	_drop_hint.text = "【%s】目前持有：%d 個 · %s" % [
		page.resource_name(_drop_selected_id), inventory_of(_drop_selected_id), tag]
	var color := _drop_border_color(_drop_selected_id, chosen)
	_drop_hint.add_theme_color_override("font_color", color if color.a > 0.5 else UIStyle.TEXT_LIGHT)


func inventory_of(id: String) -> int:
	var gm_node = page.get_node_or_null("/root/GameManager")
	if gm_node == null:
		return 0
	for method_name: String in ["get_resource", "resource_amount", "get_amount"]:
		if gm_node.has_method(method_name):
			return int(gm_node.call(method_name, id))
	var res: Variant = gm_node.get("inventory")
	if res is Dictionary and (res as Dictionary).has(id):
		return int((res as Dictionary)[id])
	return 0
