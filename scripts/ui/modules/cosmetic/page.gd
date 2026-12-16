extends UIPage

## ============================================================================
## cosmetic/page.gd — 換裝頁模組：核心 / 衣服 / 飾品 三槽位
## ============================================================================

const COSMETICS_DATA_PATH: String = "res://data/cosmetics.json"
const CODEX_NODE_PATH: String = "/root/CodexSystem"

const SLOT_CORE := "core_id"
const SLOT_CLOTHES := "clothes_id"
const SLOT_ACCESSORIES := "accessories_id"

const CORE_FILTER_ALL := "全部"
const CORE_FILTER_FIRE := "火"
const CORE_FILTER_THUNDER := "雷"
const CORE_FILTER_ICE := "冰"

var _catalog: Dictionary = {}

var _preview: SlimeView = null
var _preview_fx: Control = null
var _slot_boxes: Dictionary = {}

var _modal_layer: Control = null
var _modal_scroll: ScrollContainer = null
var _modal_slot: String = ""
var _core_filter: String = CORE_FILTER_ALL


func _build_body() -> void:
	_load_catalog()
	_ensure_test_items()
	build_header()
	content().add_child(_build_rule_notice())

	# 上半部：中央史萊姆即時預覽
	var preview_holder := Control.new()
	preview_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_holder.custom_minimum_size = Vector2(0, 320)
	content().add_child(preview_holder)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_holder.add_child(center)

	var stage := Control.new()
	stage.custom_minimum_size = Vector2(360, 360)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(stage)

	_preview = SlimeView.new()
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_preview)

	# 測試用外觀疊層（支援核心變色、衣服披風/鎧甲、新飾品頭飾即時預覽）
	_preview_fx = Control.new()
	_preview_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_fx.draw.connect(_on_draw_preview_fx)
	stage.add_child(_preview_fx)

	# 正下方：3 格等寬橫向槽位卡片
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	bar.custom_minimum_size = Vector2(0, 196)
	content().add_child(bar)

	for slot: String in [SLOT_CORE, SLOT_CLOTHES, SLOT_ACCESSORIES]:
		bar.add_child(_build_slot_card(slot))


func _connect_signals() -> void:
	if _gm != null and _gm.has_signal("cosmetics_changed"):
		_gm.connect("cosmetics_changed", _on_cosmetics_changed)


# ============================================================================
# 版面元件
# ============================================================================

func _build_rule_notice() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	info.add_child(UIStyle.label("圖鑑解鎖＝永久生效", 22, UIStyle.GOLD))
	info.add_child(UIStyle.label(
		"解鎖後生命與基礎屬性加成永久生效；穿戴只切換主動技、被動技與外觀。",
		18, UIStyle.TEXT_MUTED))

	var unlock_all_btn := UIStyle.button("測試：全解鎖", UIStyle.GOLD, UIStyle.TEXT_DARK, 18)
	unlock_all_btn.custom_minimum_size = Vector2(150, 0)
	unlock_all_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	unlock_all_btn.pressed.connect(_on_test_unlock_all_pressed)
	row.add_child(unlock_all_btn)
	return card


func _build_slot_card(slot: String) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 14)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.0
	card.custom_minimum_size = Vector2(0, 190)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_slot_card_input.bind(slot))

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	box.add_child(UIStyle.label(_slot_title(slot), 24, UIStyle.GOLD))

	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	box.add_child(body)
	_slot_boxes[slot] = body

	return card


func _on_slot_card_input(event: InputEvent, slot: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_open_modal(slot)
	elif event is InputEventScreenTouch:
		if (event as InputEventScreenTouch).pressed:
			_open_modal(slot)


func _slot_title(slot: String) -> String:
	match slot:
		SLOT_CORE:
			return "核心"
		SLOT_CLOTHES:
			return "衣服"
		SLOT_ACCESSORIES:
			return "飾品"
	return ""


func _slot_hint(slot: String) -> String:
	match slot:
		SLOT_CORE:
			return "屬性 ＋ 主動技"
		SLOT_CLOTHES:
			return "外在造型 ＋ 被動技"
		SLOT_ACCESSORIES:
			return "頭／側邊裝飾"
	return ""


# ============================================================================
# 資料
# ============================================================================

func _load_catalog() -> void:
	_catalog = {"core": [], "clothes": [], "accessories": []}

	var config: Dictionary = {}
	if _gm != null and _gm.has_method("read_json_file"):
		config = _gm.call("read_json_file", COSMETICS_DATA_PATH) as Dictionary

	if config.is_empty():
		_fill_builtin_catalog()
		return

	for slot_key: String in ["core", "clothes", "accessories"]:
		_catalog[slot_key] = _parse_items(config.get(slot_key, []))

	if (_catalog["accessories"] as Array).is_empty():
		for alt_key: String in ["accessory", "headwear", "head", "hats", "trinket"]:
			_catalog["accessories"] = _parse_items(config.get(alt_key, []))
			if not (_catalog["accessories"] as Array).is_empty():
				break

	var headwear := _parse_items(config.get("headwear", []))
	if not headwear.is_empty():
		var acc_items: Array = _catalog["accessories"]
		var seen: Dictionary = {}
		for it: Dictionary in acc_items:
			seen[str(it.get("id", ""))] = true
		for it: Dictionary in headwear:
			var hid := str(it.get("id", ""))
			if hid.is_empty() or seen.has(hid):
				continue
			acc_items.append(it)
			seen[hid] = true
		_catalog["accessories"] = acc_items
	if (_catalog["core"] as Array).is_empty():
		_catalog["core"] = _parse_items(config.get("expression", []))

	_reclassify_headgear()

	if (_catalog["core"] as Array).is_empty() \
		and (_catalog["clothes"] as Array).is_empty() \
		and (_catalog["accessories"] as Array).is_empty():
		_fill_builtin_catalog()


func _reclassify_headgear() -> void:
	var keywords: Array[String] = [
		"帽", "盔", "���目", "眼鏡", "頭飾", "頭巾", "耳飾", "髮飾",
		"hat", "helmet", "hat_", "_hat", "goggle", "glasses", "hood", "beret", "visor", "tiara",
	]
	for source_key: String in ["clothes", "core"]:
		var kept: Array = []
		var moved: Array = []
		for item: Dictionary in (_catalog.get(source_key, []) as Array):
			var probe := ("%s %s" % [str(item.get("id", "")), str(item.get("name", ""))]).to_lower()
			var is_headgear := false
			for kw: String in keywords:
				if probe.contains(kw):
					is_headgear = true
					break
			if is_headgear:
				moved.append(item)
			else:
				kept.append(item)
		_catalog[source_key] = kept
		if moved.is_empty():
			continue
		var acc_items: Array = _catalog["accessories"]
		var seen: Dictionary = {}
		for it: Dictionary in acc_items:
			seen[str(it.get("id", ""))] = true
		for it: Dictionary in moved:
			var mid := str(it.get("id", ""))
			if mid.is_empty() or seen.has(mid):
				continue
			acc_items.append(it)
			seen[mid] = true
		_catalog["accessories"] = acc_items


func _parse_items(raw: Variant) -> Array:
	var parsed: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return parsed
	for item: Variant in (raw as Array):
		if typeof(item) == TYPE_DICTIONARY:
			parsed.append((item as Dictionary).duplicate(true))
	return parsed


func _ensure_test_items() -> void:
	var seeds: Array[Dictionary] = [
		{
			"slot": "core", "token": "熔岩", "id": "core_lava", "name": "熔岩核心",
			"element": CORE_FILTER_FIRE, "active_skill": "熔岩噴發",
			"cost": {"heart_coins": 10},
		},
		{
			"slot": "core", "token": "寒冰", "id": "core_ice", "name": "寒冰核心",
			"element": CORE_FILTER_ICE, "active_skill": "冰霜衝擊",
			"cost": {"heart_coins": 10},
		},
		{
			"slot": "core", "token": "雷霆", "id": "core_thunder", "name": "雷霆核心",
			"element": CORE_FILTER_THUNDER, "active_skill": "落雷",
			"cost": {"heart_coins": 10},
		},
		{
			"slot": "clothes", "token": "見習", "id": "cloth_apprentice", "name": "見習披風",
			"passive_skill": "防禦 +1", "stars": 1, "cost": {"heart_coins": 5},
		},
		{
			"slot": "clothes", "token": "騎士", "id": "cloth_knight", "name": "騎士重鎧",
			"passive_skill": "生命 +8", "stars": 2, "cost": {"heart_coins": 9},
		},
	]

	for seed: Dictionary in seeds:
		var slot_key := str(seed.get("slot", ""))
		var token := str(seed.get("token", ""))
		if not _catalog.has(slot_key):
			continue
		var items: Array = _catalog[slot_key]
		var found := false
		for item: Dictionary in items:
			if str(item.get("name", "")).contains(token):
				found = true
				break
		if found:
			continue

		var new_item: Dictionary = seed.duplicate(true)
		new_item.erase("slot")
		new_item.erase("token")
		new_item["unlocked_by_default"] = false
		items.append(new_item)
		_catalog[slot_key] = items


func _fill_builtin_catalog() -> void:
	_catalog["core"] = [
		{"id": "", "name": "不啟用", "active_skill": "", "cost": {}, "unlocked_by_default": true},
		{"id": "core_slime", "name": "黏液核心", "active_skill": "衝撞", "cost": {}, "unlocked_by_default": true},
		{"id": "core_bubble", "name": "氣泡核心", "active_skill": "水彈", "cost": {"heart_coins": 3}, "unlocked_by_default": false},
		{"id": "core_ember", "name": "餘燼核心", "active_skill": "火苗", "element": CORE_FILTER_FIRE, "cost": {"heart_coins": 8}, "unlocked_by_default": false},
	]
	_catalog["clothes"] = [
		{"id": "", "name": "不穿", "passive_skill": "", "stars": 1, "cost": {}, "unlocked_by_default": true},
		{"id": "cloth_leaf", "name": "葉片衣", "passive_skill": "回復 +1", "stars": 1, "cost": {}, "unlocked_by_default": true},
		{"id": "cloth_bow", "name": "蝴蝶結衣", "passive_skill": "防禦 +2", "stars": 2, "cost": {"heart_coins": 3}, "unlocked_by_default": false},
		{"id": "cloth_crown", "name": "小皇冠衣", "passive_skill": "攻擊 +2", "stars": 3, "cost": {"heart_coins": 8}, "unlocked_by_default": false},
	]
	_catalog["accessories"] = [
		{"id": "", "name": "不戴", "stats": {}, "cost": {}, "unlocked_by_default": true},
		{"id": "acc_hat_leaf", "name": "葉片帽", "stats": {"生命": 5}, "cost": {}, "unlocked_by_default": true},
		{"id": "acc_side_bell", "name": "側邊鈴鐺", "stats": {"速度": 2}, "cost": {"heart_coins": 2}, "unlocked_by_default": false},
		{"id": "acc_hat_crown", "name": "小皇冠", "stats": {"生命": 10, "防禦": 2}, "cost": {"heart_coins": 6}, "unlocked_by_default": false},
	]


func _catalog_key(slot: String) -> String:
	match slot:
		SLOT_CORE:
			return "core"
		SLOT_CLOTHES:
			return "clothes"
		SLOT_ACCESSORIES:
			return "accessories"
	return ""


func _find_item(catalog_key: String, item_id: String) -> Dictionary:
	for item: Dictionary in (_catalog.get(catalog_key, []) as Array):
		if str(item.get("id", "")) == item_id:
			return item
	return {}


# ============================================================================
# 刷新
# ============================================================================

func _refresh() -> void:
	_refresh_preview()
	_refresh_slot_cards()
	if _modal_layer != null:
		var saved_scroll := _modal_scroll.scroll_vertical if _modal_scroll != null else 0
		_rebuild_modal()
		if _modal_scroll != null and saved_scroll > 0:
			_modal_scroll.set_deferred("scroll_vertical", saved_scroll)


func _on_cosmetics_changed(_cosmetics: Dictionary) -> void:
	_refresh()


func _refresh_slot_cards() -> void:
	for slot: String in _slot_boxes.keys():
		var body := _slot_boxes[slot] as VBoxContainer
		if body == null:
			continue
		for child in body.get_children():
			child.queue_free()

		var cosmetics: Dictionary = _gm.get("cosmetics") if _gm != null else {}
		var equipped := str(cosmetics.get(slot, ""))
		var key := _catalog_key(slot)
		var item := _find_item(key, equipped)

		if equipped.is_empty() or item.is_empty():
			body.add_child(UIStyle.label("未裝備", 26, UIStyle.TEXT_LIGHT))
			body.add_child(UIStyle.label(_slot_hint(slot), 18, UIStyle.TEXT_MUTED))
			body.add_child(UIStyle.label("點擊選擇", 16, UIStyle.TEXT_MUTED))
			continue

		body.add_child(UIStyle.label(str(item.get("name", equipped)), 26, UIStyle.TEXT_LIGHT))

		if slot == SLOT_CORE:
			var element := _element_of(item)
			if element.is_empty():
				element = "無屬性"
			body.add_child(UIStyle.label("屬性：%s" % element, 18, UIStyle.GOLD))
		elif slot == SLOT_CLOTHES:
			var passive := str(item.get("passive_skill", ""))
			body.add_child(UIStyle.label(
				"被動：%s" % (passive if not passive.is_empty() else "無"), 18, UIStyle.MINT))
		else:
			body.add_child(UIStyle.label(_slot_hint(slot), 18, UIStyle.MINT))

		var detail := _detail_text(item, slot)
		if not detail.is_empty():
			var detail_label := UIStyle.label(detail, 17, UIStyle.TEXT_MUTED)
			detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.add_child(detail_label)
		body.add_child(UIStyle.label("點擊更換", 16, UIStyle.TEXT_MUTED))


func _refresh_preview() -> void:
	if _preview == null or _gm == null:
		return
	var cosmetics: Dictionary = _gm.get("cosmetics")
	var head := str(cosmetics.get(SLOT_ACCESSORIES, cosmetics.get("headwear_id", "")))
	var core := str(cosmetics.get(SLOT_CORE, ""))
	var body := str(cosmetics.get("expression_id", ""))
	if body.is_empty() and not core.is_empty():
		body = core
	_preview.set_cosmetics(head, body)
	if _preview_fx != null:
		_preview_fx.queue_redraw()


## 針對新測試裝備繪製直觀視覺預覽（不影響舊有 SlimeView 繪製）
func _on_draw_preview_fx() -> void:
	if _preview_fx == null or _gm == null:
		return
	var cosmetics: Dictionary = _gm.get("cosmetics")
	var c := _preview_fx.size * 0.5
	var core_id := str(cosmetics.get(SLOT_CORE, "")).to_lower()
	var cloth_id := str(cosmetics.get(SLOT_CLOTHES, "")).to_lower()
	var acc_id := str(cosmetics.get(SLOT_ACCESSORIES, "")).to_lower()

	# 1. 核心光暈／內在能量球
	if core_id.contains("lava") or core_id.contains("ember"):
		_preview_fx.draw_circle(c + Vector2(0, 18), 72.0, Color(1.0, 0.36, 0.12, 0.28))
		_preview_fx.draw_circle(c + Vector2(0, 26), 18.0, Color(1.0, 0.55, 0.15, 0.85))
	elif core_id.contains("ice") or core_id.contains("frost"):
		_preview_fx.draw_circle(c + Vector2(0, 18), 72.0, Color(0.25, 0.82, 1.0, 0.28))
		_preview_fx.draw_circle(c + Vector2(0, 26), 18.0, Color(0.55, 0.92, 1.0, 0.85))
	elif core_id.contains("thunder") or core_id.contains("volt"):
		_preview_fx.draw_circle(c + Vector2(0, 18), 72.0, Color(0.95, 0.82, 0.18, 0.30))
		_preview_fx.draw_circle(c + Vector2(0, 26), 18.0, Color(1.0, 0.92, 0.32, 0.90))

	# 2. 衣服外在造型（披風 / 鎧甲）
	if cloth_id.contains("apprentice") or cloth_id.contains("cape"):
		var cape := PackedVector2Array([
			c + Vector2(-58, 8), c + Vector2(58, 8),
			c + Vector2(78, 72), c + Vector2(-78, 72)
		])
		_preview_fx.draw_colored_polygon(cape, Color(0.22, 0.38, 0.78, 0.72))
	elif cloth_id.contains("knight") or cloth_id.contains("armor"):
		_preview_fx.draw_arc(c + Vector2(0, 22), 68.0, 0.15, PI - 0.15, 24, Color(0.78, 0.84, 0.92, 0.92), 10.0)
		_preview_fx.draw_circle(c + Vector2(-62, 14), 16.0, Color(0.72, 0.78, 0.88, 0.95))
		_preview_fx.draw_circle(c + Vector2(62, 14), 16.0, Color(0.72, 0.78, 0.88, 0.95))

	# 3. 新飾品（頭盔 / 尖頂帽 / 護目鏡）
	if acc_id.contains("helmet"):
		_preview_fx.draw_arc(c + Vector2(0, -34), 52.0, PI, TAU, 20, Color(0.75, 0.80, 0.88, 0.95), 14.0)
		_preview_fx.draw_line(c + Vector2(0, -86), c + Vector2(0, -106), Color(0.95, 0.28, 0.28, 0.95), 6.0)
	elif acc_id.contains("hat") or acc_id.contains("wizard") or acc_id.contains("mage"):
		var hat := PackedVector2Array([
			c + Vector2(-52, -42), c + Vector2(52, -42), c + Vector2(8, -112)
		])
		_preview_fx.draw_colored_polygon(hat, Color(0.42, 0.28, 0.76, 0.95))
	elif acc_id.contains("goggle"):
		_preview_fx.draw_circle(c + Vector2(-22, -26), 14.0, Color(0.95, 0.76, 0.22, 0.95))
		_preview_fx.draw_circle(c + Vector2(22, -26), 14.0, Color(0.95, 0.76, 0.22, 0.95))
		_preview_fx.draw_line(c + Vector2(-8, -26), c + Vector2(8, -26), Color(0.95, 0.76, 0.22, 0.95), 4.0)


# ============================================================================
# 底部半屏選擇彈窗
# ============================================================================

func _open_modal(slot: String) -> void:
	if _modal_layer == null:
		_modal_layer = Control.new()
		_modal_layer.name = "EquipModal"
		_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
		_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(_modal_layer)
	_modal_slot = slot
	if slot == SLOT_CORE and not [CORE_FILTER_ALL, CORE_FILTER_FIRE, CORE_FILTER_THUNDER, CORE_FILTER_ICE].has(_core_filter):
		_core_filter = CORE_FILTER_ALL
	_rebuild_modal()


func _close_modal() -> void:
	if _modal_layer == null:
		return
	var layer := _modal_layer
	_modal_layer = null
	_modal_scroll = null
	layer.queue_free()


func _rebuild_modal() -> void:
	if _modal_layer == null:
		return
	for child in _modal_layer.get_children():
		child.queue_free()

	var panel := UIStyle.card_container(UIStyle.BG_PANEL_HI, 18)
	panel.anchor_left = 0.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.5
	panel.anchor_bottom = 1.0
	panel.offset_left = 8
	panel.offset_right = -8
	panel.offset_top = 6
	panel.offset_bottom = -6
	_modal_layer.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root.add_child(header)

	var title := UIStyle.label("%s選擇" % _slot_title(_modal_slot), 28, UIStyle.TEXT_LIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var close_btn := UIStyle.button("✕", UIStyle.BG_PANEL, UIStyle.TEXT_LIGHT, 24)
	close_btn.custom_minimum_size = Vector2(52, 44)
	close_btn.pressed.connect(_close_modal)
	header.add_child(close_btn)

	if _modal_slot == SLOT_CORE:
		root.add_child(_build_core_tabs())

	var unequip_btn := UIStyle.button(
		"卸下／不戴" if _modal_slot != SLOT_CORE else "卸下／不啟用",
		UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, 22)
	unequip_btn.custom_minimum_size = Vector2(0, 44)
	unequip_btn.pressed.connect(_on_unequip_pressed.bind(_modal_slot))
	root.add_child(unequip_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_modal_scroll = scroll

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var cosmetics: Dictionary = _gm.get("cosmetics") if _gm != null else {}
	var equipped := str(cosmetics.get(_modal_slot, ""))
	var unlocked_list: Array = cosmetics.get("unlocked", [])

	for item: Dictionary in _modal_items():
		var item_id := str(item.get("id", ""))
		if item_id.is_empty():
			continue
		var is_unlocked := bool(item.get("unlocked_by_default", false)) \
			or unlocked_list.has(item_id)
		list.add_child(_build_item_row(
			item, _modal_slot, item_id, is_unlocked, item_id == equipped))


func _build_core_tabs() -> Control:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	for filter: String in [CORE_FILTER_ALL, CORE_FILTER_FIRE, CORE_FILTER_THUNDER, CORE_FILTER_ICE]:
		var active := filter == _core_filter
		var btn := UIStyle.button(
			filter, UIStyle.MINT if active else UIStyle.BG_PANEL,
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT, 22)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 42)
		btn.pressed.connect(_on_core_filter_pressed.bind(filter))
		tabs.add_child(btn)
	return tabs


func _on_core_filter_pressed(filter: String) -> void:
	_core_filter = filter
	if _modal_scroll != null:
		_modal_scroll.scroll_vertical = 0
	_rebuild_modal()


func _modal_items() -> Array:
	var items: Array = _catalog.get(_catalog_key(_modal_slot), [])
	if _modal_slot != SLOT_CORE or _core_filter == CORE_FILTER_ALL:
		return _filter_unequip(items)

	var filtered: Array = []
	for item: Dictionary in items:
		if str(item.get("id", "")).is_empty():
			continue
		if _element_of(item) == _core_filter:
			filtered.append(item)
	return filtered


func _filter_unequip(items: Array) -> Array:
	var out: Array = []
	for item: Dictionary in items:
		if str(item.get("id", "")).is_empty():
			continue
		out.append(item)
	return out


func _element_of(item: Dictionary) -> String:
	var declared := str(item.get("element", item.get("category", ""))).strip_edges()
	if not declared.is_empty():
		match declared.to_lower():
			"fire", "火", "火屬性":
				return CORE_FILTER_FIRE
			"thunder", "electric", "lightning", "雷", "雷屬性":
				return CORE_FILTER_THUNDER
			"ice", "frost", "冰", "冰屬性":
				return CORE_FILTER_ICE

	var probe := ("%s %s" % [
		str(item.get("id", "")), str(item.get("name", ""))
	]).to_lower()
	if probe.contains("火") or probe.contains("lava") or probe.contains("ember") \
		or probe.contains("flame") or probe.contains("burn") or probe.contains("magma"):
		return CORE_FILTER_FIRE
	if probe.contains("雷") or probe.contains("thunder") or probe.contains("volt") \
		or probe.contains("lightning") or probe.contains("shock"):
		return CORE_FILTER_THUNDER
	if probe.contains("冰") or probe.contains("ice") or probe.contains("frost") \
		or probe.contains("snow") or probe.contains("freeze"):
		return CORE_FILTER_ICE
	return ""


func _build_item_row(
	item: Dictionary, slot: String, item_id: String, is_unlocked: bool, is_equipped: bool
) -> Control:
	var bg := UIStyle.BG_PANEL_HI if is_equipped else UIStyle.BG_PANEL
	var card := UIStyle.card_container(bg, 12)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	var name_label := UIStyle.label(
		str(item.get("name", item_id)), 24,
		UIStyle.TEXT_LIGHT if is_unlocked else UIStyle.TEXT_MUTED
	)
	info.add_child(name_label)

	var detail := _detail_text(item, slot)
	if not detail.is_empty():
		var detail_label := UIStyle.label(detail, 18, UIStyle.TEXT_MUTED)
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(detail_label)

	var btn: Button
	if is_equipped:
		btn = UIStyle.button("使用中", UIStyle.MINT_DARK, UIStyle.TEXT_LIGHT, 20)
		btn.disabled = true
	elif is_unlocked:
		btn = UIStyle.button(_equip_verb(slot), UIStyle.MINT, UIStyle.TEXT_DARK, 20)
		btn.pressed.connect(_on_equip_pressed.bind(slot, item_id))
	else:
		var cost: Dictionary = item.get("cost", {})
		var cost_text := _cost_text(cost)
		var affordable := _gm != null and bool(_gm.call("has_resources", cost))
		btn = UIStyle.button(cost_text if not cost_text.is_empty() else "未解鎖",
			UIStyle.GOLD if affordable else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_LIGHT, 18)
		btn.disabled = not affordable
		if affordable:
			btn.pressed.connect(_on_unlock_pressed.bind(item_id, cost, slot))
		else:
			UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_LIGHT, true)

	btn.custom_minimum_size = Vector2(150, 44)
	row.add_child(btn)

	return card


func _detail_text(item: Dictionary, slot: String) -> String:
	match slot:
		SLOT_CORE:
			var active := str(item.get("active_skill", ""))
			var body := "內在身體外觀"
			if active.is_empty():
				return body
			return "主動技：%s｜%s" % [active, body]
		SLOT_CLOTHES:
			var passive := str(item.get("passive_skill", ""))
			var stars := int(item.get("stars", item.get("tier", 0)))
			var parts: Array[String] = []
			parts.append("被動技：%s" % (passive if not passive.is_empty() else "無"))
			if stars > 0:
				parts.append("%s 階段" % ("★%d" % stars))
			parts.append("僅 1 個被動槽")
			return "｜".join(parts)
		SLOT_ACCESSORIES:
			var stats: Dictionary = item.get("stats", {})
			var parts: Array[String] = ["頭／側邊裝飾"]
			var stat_parts: Array[String] = []
			for key: String in stats.keys():
				stat_parts.append("%s +%d" % [key, int(stats[key])])
			if not stat_parts.is_empty():
				parts.append("數值：%s" % " ".join(stat_parts))
			return "｜".join(parts)
	return ""


func _equip_verb(slot: String) -> String:
	match slot:
		SLOT_CORE:
			return "啟用"
		SLOT_CLOTHES:
			return "換上"
		SLOT_ACCESSORIES:
			return "戴上"
	return "穿上"


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: String in cost.keys():
		parts.append("%s×%d" % [resource_name(key), int(cost[key])])
	return " ".join(parts)


# ============================================================================
# 動作
# ============================================================================

func _on_unequip_pressed(slot: String) -> void:
	_on_equip_pressed(slot, "")


func _on_equip_pressed(slot: String, item_id: String) -> void:
	if _gm == null:
		return

	var equipped_ok := bool(_gm.call("equip_cosmetic", slot, item_id))

	if not equipped_ok and _is_unlocked_in_ui(item_id):
		if not item_id.is_empty():
			_grant_unlock(item_id)
		_flush_persistence()
		equipped_ok = bool(_gm.call("equip_cosmetic", slot, item_id))

	if not equipped_ok and _is_unlocked_in_ui(item_id):
		var cosmetics: Dictionary = _gm.get("cosmetics")
		if not cosmetics.is_empty():
			cosmetics[slot] = item_id
			_gm.set("cosmetics", cosmetics)
			if _gm.has_signal("cosmetics_changed"):
				_gm.emit_signal("cosmetics_changed")
			_flush_persistence()
			equipped_ok = true

	if equipped_ok:
		toast("已卸下" if item_id.is_empty() else "已換上（圖鑑加成不變）")
		_refresh()
	else:
		toast("無法裝備（尚未解鎖）")


func _is_unlocked_in_ui(item_id: String) -> bool:
	if item_id.is_empty():
		return true
	if _gm != null:
		var cosmetics: Dictionary = _gm.get("cosmetics")
		if (cosmetics.get("unlocked", []) as Array).has(item_id):
			return true
	for catalog_key: String in ["core", "clothes", "accessories"]:
		for item: Dictionary in (_catalog.get(catalog_key, []) as Array):
			if str(item.get("id", "")) == item_id:
				return bool(item.get("unlocked_by_default", false))
	return false


func _on_unlock_pressed(item_id: String, cost: Dictionary, slot: String) -> void:
	if _gm == null:
		return

	var hearts := int(cost.get("heart_coins", 0))
	if hearts > 0:
		if not bool(_gm.call("has_resources", cost)):
			toast("資源不足")
			return
		confirm_hearts(
			"解鎖造型",
			[_cosmetic_name(item_id)],
			hearts,
			_do_unlock.bind(item_id, cost, slot)
		)
		return
	_do_unlock(item_id, cost, slot)


func _cosmetic_name(item_id: String) -> String:
	if _gm != null and _gm.has_method("get_cosmetic_name"):
		return str(_gm.call("get_cosmetic_name", item_id))
	return item_id


func _do_unlock(item_id: String, cost: Dictionary, slot: String) -> void:
	if _gm == null:
		return

	if not bool(_gm.call("has_resources", cost)):
		toast("資源不足")
		return

	for key: String in cost.keys():
		if not bool(_gm.call("spend_resource", key, int(cost[key]))):
			toast("資源不足")
			return

	if bool(_gm.call("unlock_cosmetic", item_id)):
		toast("解鎖成功，加成永久生效")
	else:
		toast("已擁有此造型")
	_refresh()


# ============================================================================
# 測試：全解鎖
# ============================================================================

func _on_test_unlock_all_pressed() -> void:
	if _gm == null:
		return

	var cosmetics: Dictionary = _gm.get("cosmetics")
	var unlocked: Array = cosmetics.get("unlocked", [])
	var ids: Array[String] = []
	var count := 0

	for catalog_key: String in ["core", "clothes", "accessories"]:
		for item: Dictionary in (_catalog.get(catalog_key, []) as Array):
			var item_id := str(item.get("id", ""))
			if item_id.is_empty():
				continue
			if not ids.has(item_id):
				ids.append(item_id)
			if unlocked.has(item_id):
				continue
			unlocked.append(item_id)
			count += 1

	cosmetics["unlocked"] = unlocked
	_gm.set("cosmetics", cosmetics)

	for item_id: String in ids:
		_grant_unlock(item_id)

	_flush_persistence()
	_refresh()
	toast("測試：已全解鎖（%d 項）" % count)


func _grant_unlock(item_id: String) -> void:
	if item_id.is_empty():
		return

	if _gm != null:
		if _gm.has_method("unlock_cosmetic"):
			_gm.call("unlock_cosmetic", item_id)
		var cosmetics: Dictionary = _gm.get("cosmetics")
		if not cosmetics.is_empty():
			var unlocked: Array = cosmetics.get("unlocked", [])
			if not unlocked.has(item_id):
				unlocked.append(item_id)
			cosmetics["unlocked"] = unlocked
			_gm.set("cosmetics", cosmetics)

	var codex := get_node_or_null(CODEX_NODE_PATH)
	if codex != null:
		_record_codex_unlock(codex, item_id)


func _record_codex_unlock(codex: Node, item_id: String) -> void:
	for method_name: String in [
		"unlock_cosmetic", "unlock_entry", "grant_unlock", "register_unlock",
		"mark_unlocked", "unlock",
	]:
		if codex.has_method(method_name):
			codex.call(method_name, item_id)
			return

	for prop: String in ["unlocked", "unlocked_cosmetics", "cosmetics_unlocked"]:
		var value: Variant = codex.get(prop)
		if typeof(value) == TYPE_ARRAY:
			var arr: Array = value
			if not arr.has(item_id):
				arr.append(item_id)
				codex.set(prop, arr)
			return
		if typeof(value) == TYPE_DICTIONARY:
			var dict: Dictionary = value
			if not dict.has(item_id):
				dict[item_id] = true
				codex.set(prop, dict)
			return


func _flush_persistence() -> void:
	if _gm != null:
		for method_name: String in [
			"save_game", "save_data", "request_save", "queue_save", "persist", "save",
		]:
			if _gm.has_method(method_name):
				_gm.call(method_name)
				break
		for method_name: String in [
			"recalculate_stats", "recompute_stats", "recalc_stats", "refresh_stats",
			"update_stats", "apply_cosmetic_bonuses", "recalculate",
		]:
			if _gm.has_method(method_name):
				_gm.call(method_name)
				break
		if _gm.has_signal("stats_changed"):
			_gm.emit_signal("stats_changed")

	var codex := get_node_or_null(CODEX_NODE_PATH)
	if codex != null:
		for method_name: String in ["save", "save_data", "save_progress", "flush"]:
			if codex.has_method(method_name):
				codex.call(method_name)
				break
