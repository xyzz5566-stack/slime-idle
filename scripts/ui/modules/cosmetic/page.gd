extends UIPage

## ============================================================================
## cosmetic/page.gd — 外觀頁模組：頭飾 / 表情切換
##
## 外觀清單本身外部化到 data/cosmetics.json，未來出新造型不用改程式。
## ============================================================================

const COSMETICS_DATA_PATH: String = "res://data/cosmetics.json"

const SLOT_HEADWEAR := "headwear_id"
const SLOT_EXPRESSION := "expression_id"

var _catalog: Dictionary = {}     ## "headwear"/"expression" -> Array[Dictionary]

var _preview: SlimeView = null
var _headwear_box: VBoxContainer = null
var _expression_box: VBoxContainer = null


func _build_body() -> void:
	_load_catalog()
	build_header()

	# 預覽
	var preview_holder := Control.new()
	preview_holder.custom_minimum_size = Vector2(0, 380)
	content().add_child(preview_holder)

	_preview = SlimeView.new()
	_preview.set_anchors_preset(Control.PRESET_CENTER)
	_preview.custom_minimum_size = Vector2(420, 420)
	_preview.position = Vector2(-210, -210)
	preview_holder.add_child(_preview)

	# 兩區：頭飾 / 表情
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	var sections := VBoxContainer.new()
	sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections.add_theme_constant_override("separation", 18)
	scroll.add_child(sections)

	sections.add_child(_build_audio_toggle())

	sections.add_child(UIStyle.label("頭飾", 30, UIStyle.TEXT_MUTED))
	_headwear_box = VBoxContainer.new()
	_headwear_box.add_theme_constant_override("separation", 10)
	sections.add_child(_headwear_box)

	sections.add_child(UIStyle.label("表情", 30, UIStyle.TEXT_MUTED))
	_expression_box = VBoxContainer.new()
	_expression_box.add_theme_constant_override("separation", 10)
	sections.add_child(_expression_box)


func _connect_signals() -> void:
	if _gm != null and _gm.has_signal("cosmetics_changed"):
		_gm.connect("cosmetics_changed", _on_cosmetics_changed)


# ============================================================================
# 資料
# ============================================================================

func _load_catalog() -> void:
	_catalog = {"headwear": [], "expression": []}

	var config: Dictionary = {}
	if _gm != null and _gm.has_method("read_json_file"):
		config = _gm.call("read_json_file", COSMETICS_DATA_PATH) as Dictionary

	if config.is_empty():
		# 沒有外部資料時用最小內建清單，確保 UI 不會空著。
		_catalog["headwear"] = [
			{"id": "", "name": "不戴", "cost": {}, "unlocked_by_default": true},
			{"id": "hat_leaf", "name": "葉片帽", "cost": {}, "unlocked_by_default": true},
			{"id": "hat_bow", "name": "蝴蝶結", "cost": {"heart_coins": 3}, "unlocked_by_default": false},
			{"id": "hat_crown", "name": "小皇冠", "cost": {"heart_coins": 8}, "unlocked_by_default": false},
		]
		_catalog["expression"] = [
			{"id": "", "name": "預設", "cost": {}, "unlocked_by_default": true},
			{"id": "happy", "name": "開心", "cost": {}, "unlocked_by_default": true},
			{"id": "sleepy", "name": "想睡", "cost": {"heart_coins": 2}, "unlocked_by_default": false},
			{"id": "excited", "name": "興奮", "cost": {"heart_coins": 5}, "unlocked_by_default": false},
		]
		return

	for slot_key: String in ["headwear", "expression"]:
		var list: Variant = config.get(slot_key, [])
		if typeof(list) != TYPE_ARRAY:
			continue
		var parsed: Array = []
		for item: Variant in (list as Array):
			if typeof(item) == TYPE_DICTIONARY:
				parsed.append((item as Dictionary).duplicate(true))
		_catalog[slot_key] = parsed


# ============================================================================
# 刷新
# ============================================================================

func _refresh() -> void:
	_refresh_preview()
	_refresh_section("headwear", _headwear_box, SLOT_HEADWEAR)
	_refresh_section("expression", _expression_box, SLOT_EXPRESSION)


func _on_cosmetics_changed(_cosmetics: Dictionary) -> void:
	_refresh()


func _refresh_preview() -> void:
	if _preview == null or _gm == null:
		return
	var cosmetics: Dictionary = _gm.get("cosmetics")
	_preview.set_cosmetics(
		str(cosmetics.get("headwear_id", "")),
		str(cosmetics.get("expression_id", ""))
	)


func _refresh_section(catalog_key: String, box: VBoxContainer, slot: String) -> void:
	for child in box.get_children():
		child.queue_free()

	var items: Array = _catalog.get(catalog_key, [])
	if items.is_empty():
		box.add_child(UIStyle.label("（無資料）", 26, UIStyle.TEXT_MUTED))
		return

	var cosmetics: Dictionary = _gm.get("cosmetics") if _gm != null else {}
	var equipped := str(cosmetics.get(slot, ""))
	var unlocked_list: Array = cosmetics.get("unlocked", [])

	for item: Dictionary in items:
		var item_id := str(item.get("id", ""))
		var is_unlocked := bool(item.get("unlocked_by_default", false)) \
			or item_id.is_empty() \
			or unlocked_list.has(item_id)
		var is_equipped := item_id == equipped

		box.add_child(_build_item_row(item, slot, item_id, is_unlocked, is_equipped))


func _build_item_row(
	item: Dictionary, slot: String, item_id: String, is_unlocked: bool, is_equipped: bool
) -> Control:
	var bg := UIStyle.BG_PANEL_HI if is_equipped else UIStyle.BG_PANEL
	var card := UIStyle.card_container(bg, 18)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var name_label := UIStyle.label(
		str(item.get("name", item_id)), 28,
		UIStyle.TEXT_LIGHT if is_unlocked else UIStyle.TEXT_MUTED
	)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name_label)

	var btn: Button
	if is_equipped:
		btn = UIStyle.button("使用中", UIStyle.MINT_DARK, UIStyle.TEXT_LIGHT, 26)
		btn.disabled = true
	elif is_unlocked:
		btn = UIStyle.button("穿上", UIStyle.MINT, UIStyle.TEXT_DARK, 26)
		btn.pressed.connect(_on_equip_pressed.bind(slot, item_id))
	else:
		var cost: Dictionary = item.get("cost", {})
		var cost_text := _cost_text(cost)
		var affordable := _gm != null and bool(_gm.call("has_resources", cost))
		btn = UIStyle.button(cost_text if not cost_text.is_empty() else "未解鎖",
			UIStyle.GOLD if affordable else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_LIGHT, 24)
		btn.disabled = not affordable
		if affordable:
			btn.pressed.connect(_on_unlock_pressed.bind(item_id, cost, slot))
		else:
			# 買不起時保留深藍底，只用略淡的亮字表達不可按；
			# 否則 LOCKED 灰底 + 灰字在深色頁面上幾乎讀不到金額。
			UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_LIGHT, true)

	btn.custom_minimum_size = Vector2(190, 0)
	row.add_child(btn)

	return card


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: String in cost.keys():
		parts.append("%s×%d" % [resource_name(key), int(cost[key])])
	return " ".join(parts)


# ============================================================================
# 動作
# ============================================================================

func _on_equip_pressed(slot: String, item_id: String) -> void:
	if _gm == null:
		return

	if bool(_gm.call("equip_cosmetic", slot, item_id)):
		toast("已換上")
	else:
		toast("無法裝備（尚未解鎖）")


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

	# 先扣資源再解鎖；任一項扣款失敗就中止。
	for key: String in cost.keys():
		if not bool(_gm.call("spend_resource", key, int(cost[key]))):
			toast("資源不足")
			return

	if bool(_gm.call("unlock_cosmetic", item_id)):
		toast("解鎖成功")
	else:
		toast("已擁有此造型")


## 音效開關。放在外觀頁是因為這裡本來就是「設定自己想要的樣子」的地方，
## 而且它不會擠到主線頁面的版面。
## 狀態存在 user://audio_settings.cfg（不進存檔，換裝置各自記）。
func _build_audio_toggle() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	info.add_child(UIStyle.label("音效", 26, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label("點擊、挖礦、釣魚、收成都有回饋音", 20, UIStyle.TEXT_MUTED))

	var audio := get_node_or_null("/root/AudioSystem")
	var btn := UIStyle.button("", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
	btn.custom_minimum_size = Vector2(140, 0)
	btn.pressed.connect(func() -> void:
		if audio == null:
			return
		var on: bool = bool(audio.call("toggle"))
		_sync_audio_button(btn, on)
		if on and audio.has_method("claim"):
			audio.call("claim")
	)
	row.add_child(btn)

	_sync_audio_button(btn, audio != null and bool(audio.get("enabled")))
	return card


func _sync_audio_button(btn: Button, enabled: bool) -> void:
	btn.text = "開　啟" if enabled else "已關閉"
	UIStyle.apply_button_style(
		btn,
		UIStyle.MINT if enabled else UIStyle.BG_PANEL_HI,
		UIStyle.TEXT_DARK if enabled else UIStyle.TEXT_MUTED,
		true
	)
