extends UIModal

## ============================================================================
## BadgeShelfModal.gd — 徽章佩戴 + 職業頭飾切換
##
## 規則（owner）：只能佩戴 1 枚徽章，即時生效；可自由切換已解鎖的頭飾。
## 這裡不改任何數值，只呼叫 toggle_equip / 改 cosmetics，
## 加成一律由屬性計算器在查詢時現算（所以切換立刻生效、不會疊加）。
## ============================================================================

var _ach: Node = null
var _gm: Node = null
var _list: VBoxContainer = null
var _hat_row: HBoxContainer = null
var _status: Label = null


func _ready() -> void:
	_ach = get_node_or_null("/root/AchievementSystem")
	_gm = get_node_or_null("/root/GameManager")
	super._ready()
	# _card 由 UIModal._ready() 建立，尺寸要在 super 之後才設得到。
	_card.custom_minimum_size = Vector2(900, 0)


func _build_content(box: VBoxContainer) -> void:
	var title := UIStyle.title("徽章與外觀", 38, UIStyle.CARD_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var hint := UIStyle.label(
		"一次佩戴 1 枚徽章，效果即時生效。切換或重置職業都不會影響已解鎖徽章。",
		20, UIStyle.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	_status = UIStyle.label("", 22, UIStyle.MINT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status)

	box.add_child(UIStyle.label("職業頭飾", 26, UIStyle.TEXT_DARK))
	_hat_row = HBoxContainer.new()
	_hat_row.add_theme_constant_override("separation", 8)
	box.add_child(_hat_row)

	box.add_child(UIStyle.label("徽章", 26, UIStyle.TEXT_DARK))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 560)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var close_btn := UIStyle.button("關閉", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 28)
	close_btn.pressed.connect(close)
	box.add_child(close_btn)

	_refresh()


func _refresh() -> void:
	_refresh_hats()
	_refresh_badges()
	_refresh_status()


func _refresh_status() -> void:
	if _ach == null or _status == null:
		return
	var equipped: Array = _ach.get("equipped") as Array
	if equipped.is_empty():
		_status.text = "目前未佩戴徽章"
		_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
		return
	var names: Array[String] = []
	for ach_id: Variant in equipped:
		var a: Dictionary = _ach.call("definition_of", str(ach_id)) as Dictionary
		names.append(str(a.get("name", "")))
	_status.text = "佩戴中：%s" % "、".join(names)
	_status.add_theme_color_override("font_color", UIStyle.CARD_GOLD)


func _refresh_hats() -> void:
	if _hat_row == null:
		return
	for child in _hat_row.get_children():
		child.queue_free()
	if _ach == null or not _ach.has_method("unlocked_headgears"):
		return
	var current := ""
	if _gm != null:
		var cos: Dictionary = _gm.get("cosmetics") as Dictionary
		# 存檔欄位叫 headwear_id（GameManager.DEFAULT_COSMETICS）。
		# 原本讀 "headwear" 永遠是空字串，造成「明明戴著帽子，這裡卻每頂都沒亮」。
		current = str(cos.get("headwear_id", ""))
	var hats: Array = _ach.call("unlocked_headgears") as Array
	if hats.is_empty():
		var none := UIStyle.label("尚未解鎖頭飾（完成職業里程碑可獲得）", 20, UIStyle.TEXT_MUTED)
		# 不能開 autowrap：在 HBox 裡會變成「一字一行」的直條。
		none.autowrap_mode = TextServer.AUTOWRAP_OFF
		none.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_hat_row.add_child(none)
		return
	for hat: Variant in hats:
		# unlocked_headgears() 回的是「外觀 id」（佩戴用的鍵），
		# 顯示要翻成中文品名；按鈕直接印 hat_royal_helm 玩家看不懂。
		var hat_id := str(hat)
		var hat_label := _hat_display_name(hat_id)
		var active := hat_id == current
		var btn := UIStyle.button(hat_label, UIStyle.MINT if active else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT, 20)
		btn.pressed.connect(_on_hat.bind(hat_id, hat_label))
		_hat_row.add_child(btn)


## 外觀 id → 中文品名（找不到就退回 id，至少不會空白）。
func _hat_display_name(hat_id: String) -> String:
	if _gm == null or not _gm.has_method("read_json_file"):
		return hat_id
	var catalog: Dictionary = _gm.call("read_json_file",
		"res://data/cosmetics.json") as Dictionary
	var list: Variant = catalog.get("headwear", [])
	if typeof(list) != TYPE_ARRAY:
		return hat_id
	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item
		if str(entry.get("id", "")) == hat_id:
			var nm := str(entry.get("name", ""))
			if not nm.is_empty():
				return nm
	return hat_id


func _on_hat(hat_id: String, hat_label: String = "") -> void:
	if _gm == null:
		return
	# 一律走 equip_cosmetic()：直接改字典會繞過「是否已解鎖」的檢查，
	# 也會漏發 cosmetics_changed，主頁那隻史萊姆不會立刻換帽子。
	if not bool(_gm.call("equip_cosmetic", "headwear_id", hat_id)):
		UIBridge.toast(self, "這頂頭飾尚未解鎖")
		return
	var label := hat_label if not hat_label.is_empty() else _hat_display_name(hat_id)
	UIBridge.toast(self, "已換上頭飾：%s" % label)
	_refresh()


func _refresh_badges() -> void:
	if _list == null or _ach == null:
		return
	for child in _list.get_children():
		child.queue_free()

	var badges: Array = _ach.call("unlocked_badges") as Array
	if badges.is_empty():
		var empty := UIStyle.label(
			"還沒有徽章。完成成就（戰鬥、釣魚、礦坑、職業里程碑）即可解鎖。",
			22, UIStyle.TEXT_MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
		return

	var equipped: Array = _ach.get("equipped") as Array
	for item: Variant in badges:
		var row_data: Dictionary = item as Dictionary
		var ach_id := str(row_data.get("achievement", ""))
		var badge: Dictionary = row_data.get("badge", {}) as Dictionary
		var active := equipped.has(ach_id)

		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel",
			UIStyle.panel(UIStyle.BG_PANEL_HI if active else UIStyle.BG_DEEP, 14))
		var pad := MarginContainer.new()
		for side in ["left", "right", "top", "bottom"]:
			pad.add_theme_constant_override("margin_" + side, 12)
		card.add_child(pad)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		pad.add_child(row)

		var chip := PanelContainer.new()
		chip.custom_minimum_size = Vector2(52, 52)
		chip.add_theme_stylebox_override("panel",
			UIStyle.panel(Color(str(badge.get("color", "#9aa7b4"))), 12))
		row.add_child(chip)
		var chip_label := UIStyle.label(str(badge.get("label", "徽")), 22, UIStyle.TEXT_DARK)
		chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		chip.add_child(chip_label)

		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)

		var def: Dictionary = _ach.call("definition_of", ach_id) as Dictionary
		col.add_child(UIStyle.label(str(def.get("name", ach_id)), 24, UIStyle.TEXT_LIGHT))
		col.add_child(UIStyle.label(_stat_text(badge), 20, UIStyle.MINT))

		var btn := UIStyle.button("卸下" if active else "佩戴",
			UIStyle.CORAL if active else UIStyle.GOLD,
			UIStyle.TEXT_DARK, 22)
		btn.custom_minimum_size = Vector2(150, 66)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.pressed.connect(_on_toggle.bind(ach_id))
		row.add_child(btn)

		_list.add_child(card)


func _stat_text(badge: Dictionary) -> String:
	var stat := str(badge.get("stat", ""))
	var pct := float(badge.get("percent", 0.0))
	var names: Dictionary = {
		"battle_atk": "攻擊力",
		"battle_hp": "最大生命",
		"battle_loot": "戰鬥掉落",
		"all_stats": "全屬性",
		"fishing_speed": "釣魚速度",
		"mining_speed": "挖礦速度",
		"mining_yield": "礦石產量",
		"cooking_speed": "烹飪速度",
		"crop_yield": "作物產量",
	}
	return "%s +%d%%" % [str(names.get(stat, stat)), int(round(pct))]


func _on_toggle(ach_id: String) -> void:
	if _ach == null:
		return
	var result: Dictionary = _ach.call("toggle_equip", ach_id) as Dictionary
	if not bool(result.get("ok", false)):
		UIBridge.toast(self, str(result.get("reason", "無法佩戴")))
		return
	_refresh()
