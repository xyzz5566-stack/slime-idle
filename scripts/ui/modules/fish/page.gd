extends UIPage

## ============================================================================
## fish/page.gd — 釣魚頁（無限池塘，v2）
##
## 版面：標題 → 資源列 → 池塘（點水面就射）→ 魚叉／魚網次數 → 升級 → 道具 → 圖鑑
## 沒有「開始／結束」：點水面就射魚叉，按「撒網」再點水面就是丟網。
## ============================================================================

var _fishing: Node = null
var _field: Control = null

var _spear_label: Label = null
var _net_label: Label = null
var _score_label: Label = null
var _net_btn: Button = null
var _upgrade_box: VBoxContainer = null
var _item_box: VBoxContainer = null
var _help_btn: Button = null


func _build_body() -> void:
	_fishing = get_node_or_null("/root/FishingSystem")

	# 標題列由基底建立；? 由 header_actions() 緊貼在「釣魚」右側同一行。
	build_header()

	# 版面（owner 2026-12-02 定案）：
	#   標題＋? → 池塘 → 次數列（魚叉／魚網／撒網）→ 升級 → 道具
	# 說明文字全部收進 ? 彈窗，主畫面只留能操作的東西。
	_build_field_card()
	_build_fever_bar()
	_build_action_row()
	_build_upgrade_card()
	_build_item_card()
	enable_scroll()


## 黃金時間能量條：池塘正下方，玩家撒網時視線就在這裡。
func _build_fever_bar() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	content().add_child(card)
	var bar: Control = load("res://scripts/ui/shared/FeverBar.gd").new()
	bar.call("setup", "fishing")
	card.add_child(bar)


## ? 緊貼「釣魚」標題右側（同一行對齊）。
func make_header_action() -> Control:
	_help_btn = UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_help_btn.custom_minimum_size = Vector2(56, 56)
	_help_btn.pressed.connect(_on_help_pressed)
	return _help_btn


func _build_field_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	content().add_child(card)

	_field = load("res://scripts/ui/modules/fish/FishingField.gd").new()
	_field.set("system", _fishing)
	# 說明卡拿掉後池塘可以放大：直屏上「水面」才是這一頁的主角。
	_field.custom_minimum_size = Vector2(0, 700)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(_field)


func _build_action_row() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	# 兩行直排：魚叉與魚網各自一行。
	# 併成一行的話「祕銀魚叉 40/40　下支 00:20（滿 08:00）」在 1080 寬會被按鈕擠掉尾巴。
	var counts := VBoxContainer.new()
	counts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	counts.add_theme_constant_override("separation", 2)
	row.add_child(counts)

	_spear_label = UIStyle.label("", 26, UIStyle.TEXT_LIGHT)
	counts.add_child(_spear_label)

	_net_label = UIStyle.label("", 26, UIStyle.TEXT_LIGHT)
	counts.add_child(_net_label)

	# 得分與累計魚獲原本印在上方說明卡，現在改成這裡的一行小字，
	# 主畫面仍然看得到今天钓得順不順。
	_score_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	counts.add_child(_score_label)

	_net_btn = UIStyle.button("撒網", Color("#7ee0b0"), UIStyle.TEXT_DARK, 28)
	_net_btn.custom_minimum_size = Vector2(180, 84)
	_net_btn.pressed.connect(_on_net_pressed)
	row.add_child(_net_btn)


func _build_upgrade_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 10)
	card.add_child(_upgrade_box)


func _build_item_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 20)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	box.add_child(UIStyle.title("道具（愛心幣）", 30, UIStyle.GOLD))

	_item_box = VBoxContainer.new()
	_item_box.add_theme_constant_override("separation", 10)
	box.add_child(_item_box)


# ---------------------------------------------------------------------------
# 生命週期
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()


func _connect_signals() -> void:
	if _fishing == null:
		return
	if _fishing.has_signal("fish_shot"):
		_fishing.connect("fish_shot", _on_fish_shot)
	if _fishing.has_signal("spears_changed"):
		_fishing.connect("spears_changed", _on_pool_changed)
	if _fishing.has_signal("nets_changed"):
		_fishing.connect("nets_changed", _on_pool_changed)
	if _fishing.has_signal("score_changed"):
		_fishing.connect("score_changed", _on_score_changed)
	if _fishing.has_signal("spear_changed"):
		_fishing.connect("spear_changed", _on_upgrade_changed)
	if _fishing.has_signal("net_changed"):
		_fishing.connect("net_changed", _on_upgrade_changed)
	if _fishing.has_signal("item_changed"):
		_fishing.connect("item_changed", _on_item_changed)
	if _fishing.has_signal("net_resolved"):
		_fishing.connect("net_resolved", _on_net_resolved)


func _process(_delta: float) -> void:
	_refresh_status()


# ---------------------------------------------------------------------------
# 顯示
# ---------------------------------------------------------------------------

func _refresh() -> void:
	_refresh_status()
	_refresh_net_button()
	_refresh_upgrades()
	_refresh_items()


func _refresh_status() -> void:
	if _fishing == null:
		return
	if _spear_label != null:
		var spear_full := int(_fishing.call("seconds_to_spear_full"))
		var next_spear := int(_fishing.call("seconds_to_next_spear"))
		_spear_label.text = "%s %d/%d　%s" % [
			str(_fishing.call("get_spear_name")),
			int(_fishing.call("get_spear_count")),
			int(_fishing.call("get_spear_max")),
			"已滿" if spear_full <= 0 else "下支 %s／滿 %s" % [
				UIStyle.fmt_clock(float(next_spear)), UIStyle.fmt_clock(float(spear_full))
			],
		]
	if _net_label != null:
		var net_full := int(_fishing.call("seconds_to_net_full"))
		var next_net := int(_fishing.call("seconds_to_next_net"))
		_net_label.text = "%s %d/%d　%s" % [
			str(_fishing.call("get_net_name")),
			int(_fishing.call("get_net_count")),
			int(_fishing.call("get_net_max")),
			"已滿" if net_full <= 0 else "下張 %s／滿 %s" % [
				UIStyle.fmt_clock(float(next_net)), UIStyle.fmt_clock(float(net_full))
			],
		]
	if _score_label != null:
		_score_label.text = "得分 %d　·　累計魚獲 %d 條" % [
			int(_fishing.get("score")),
			int(_fishing.call("get_total_fish_caught")),
		]


func _refresh_net_button() -> void:
	if _net_btn == null or _fishing == null:
		return
	var ok := int(_fishing.call("get_net_count")) >= 1
	if _field != null and _field.get("net_mode") == true:
		_net_btn.text = "點水面"
		UIStyle.apply_button_style(_net_btn, UIStyle.GOLD, UIStyle.TEXT_DARK, true)
		return
	_net_btn.text = "撒網 Lv.%d" % int(_fishing.get("net_level"))
	UIStyle.apply_button_style(
		_net_btn,
		Color("#7ee0b0") if ok else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if ok else UIStyle.TEXT_MUTED,
		true
	)


func _refresh_upgrades() -> void:
	if _upgrade_box == null or _fishing == null:
		return
	for child in _upgrade_box.get_children():
		_upgrade_box.remove_child(child)
		child.queue_free()

	var spear_level := int(_fishing.get("spear_level"))
	var spear_max := int(_fishing.get("spear_max_level"))
	_upgrade_box.add_child(_upgrade_row(
		"%s Lv.%d / %d" % [str(_fishing.call("get_spear_name")), spear_level, spear_max],
		"命中半徑 %d px（升級只加大小）" % int(round(float(_fishing.call("get_spear_radius")))),
		_fishing.call("get_spear_upgrade_cost") as Dictionary,
		spear_level >= spear_max, _on_upgrade_spear
	))

	var net_level := int(_fishing.get("net_level"))
	var net_max := int(_fishing.get("net_max_level"))
	_upgrade_box.add_child(_upgrade_row(
		"%s Lv.%d / %d" % [str(_fishing.call("get_net_name")), net_level, net_max],
		"張網半徑 %d px（升級只加大小）" % int(round(float(_fishing.call("get_net_radius")))),
		_fishing.call("get_net_upgrade_cost") as Dictionary,
		net_level >= net_max, _on_upgrade_net
	))


func _upgrade_row(title_text: String, stat_text: String, cost: Dictionary, maxed: bool, on_press: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	info.add_child(UIStyle.label(title_text, 26, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label(stat_text, 20, UIStyle.TEXT_MUTED))
	if not maxed:
		info.add_child(UIStyle.label("升級需　" + _cost_text(cost), 20, UIStyle.GOLD))
	row.add_child(info)

	var btn := UIStyle.button("已滿級" if maxed else "升級", UIStyle.MINT, UIStyle.TEXT_DARK, 26)
	btn.custom_minimum_size = Vector2(120, 76)
	if maxed:
		UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	else:
		var affordable := _gm != null and bool(_gm.call("has_resources", cost))
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if affordable else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
			true
		)
		btn.pressed.connect(on_press)
	row.add_child(btn)
	return row


func _refresh_items() -> void:
	if _item_box == null or _fishing == null:
		return
	for child in _item_box.get_children():
		_item_box.remove_child(child)
		child.queue_free()

	for item: Variant in (_fishing.get("item_defs") as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = item as Dictionary
		var id := str(def.get("id", ""))
		if id.is_empty():
			continue
		var owned := int(_fishing.call("get_item_owned", id))
		var cap := int(def.get("max_stack", 1))
		var price := int(def.get("price", 0))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)
		info.add_child(UIStyle.label("%s　%d / %d" % [str(def.get("name", id)), owned, cap], 26, UIStyle.TEXT_LIGHT))
		var desc := UIStyle.label(str(def.get("desc", "")), 20, UIStyle.TEXT_MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)

		var btn := UIStyle.button("", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
		btn.custom_minimum_size = Vector2(150, 72)
		if owned >= cap:
			btn.text = "已滿"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, false)
		else:
			var affordable := _gm != null and bool(_gm.call("has_resources", {"heart_coins": price}))
			btn.text = "%d 心" % price
			UIStyle.apply_button_style(
				btn,
				UIStyle.GOLD if affordable else UIStyle.BG_PANEL_HI,
				UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
				false
			)
			btn.pressed.connect(_on_buy_item.bind(id))
		row.add_child(btn)
		_item_box.add_child(row)


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: Variant in cost.keys():
		parts.append("%d%s" % [int(cost[key]), resource_name(str(key))])
	return "／".join(parts)


# ---------------------------------------------------------------------------
# 訊號
# ---------------------------------------------------------------------------

func _on_fish_shot(fish: Dictionary, _gained: Dictionary) -> void:
	var rarity := str(fish.get("rarity", "common"))
	var color := Color(str(_fishing.call("get_rarity_color", rarity)))
	if _field != null and _field.has_method("add_pop"):
		_field.call("add_pop", fish.get("popup_pos", Vector2.ZERO), int(fish.get("popup_score", 0)), color)
	_refresh_status()


## 撒網結算：畫網花 + 在網心飄「撈到 N 條  +合計」。
func _on_net_resolved(center: Vector2, radius: float, caught: int, score: int) -> void:
	if _field == null:
		return
	if _field.has_method("add_net_burst"):
		_field.call("add_net_burst", center, radius)
	if caught > 0 and _field.has_method("add_pop"):
		_field.call("add_pop", center, score, Color("#7ee0b0"), "撈到 %d 條  +%d" % [caught, score])


func _on_pool_changed(_cur: int, _max: int) -> void:
	_refresh_status()
	_refresh_net_button()


func _on_score_changed(_score: int) -> void:
	_refresh_status()


func _on_upgrade_changed(_a: Variant = null, _b: Variant = null) -> void:
	_refresh_upgrades()


func _on_item_changed(_id: String, _owned: int) -> void:
	_refresh_items()


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_help_pressed() -> void:
	var modal := FishingHelpModal.new()
	# 掛在 UIRoot 的 ModalLayer 上，才會蓋住底部導覽列。
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var layer := get_tree().current_scene
		if layer != null:
			layer.add_child(modal)


func _on_net_pressed() -> void:
	if _fishing == null:
		return
	var check: Dictionary = _fishing.call("can_throw_net") as Dictionary
	if not bool(check.get("ok", false)):
		toast(str(check.get("reason", "現在不能撒網")))
		return
	if _field != null:
		_field.set("net_mode", not bool(_field.get("net_mode")))
		_refresh_net_button()


func _on_upgrade_spear() -> void:
	var result: Dictionary = _fishing.call("upgrade_spear") as Dictionary
	toast("%s Lv.%d" % [str(_fishing.call("get_spear_name")), int(result.get("level", 0))] if bool(result.get("ok", false)) else str(result.get("reason", "無法升級")))
	_refresh()


func _on_upgrade_net() -> void:
	var result: Dictionary = _fishing.call("upgrade_net") as Dictionary
	toast("%s Lv.%d" % [str(_fishing.call("get_net_name")), int(result.get("level", 0))] if bool(result.get("ok", false)) else str(result.get("reason", "無法升級")))
	_refresh()


func _on_buy_item(item_id: String) -> void:
	if _fishing == null:
		return
	var def := _item_def(item_id)
	var price := int(def.get("price", 0))
	var item_name := str(def.get("name", item_id))
	if price <= 0:
		_do_buy_item(item_id)
		return
	if gm() == null or not bool(gm().call("has_resources", {"heart_coins": price})):
		toast("愛心幣不足（需要 %d）" % price)
		return
	confirm_hearts("購買道具", [item_name], price, _do_buy_item.bind(item_id))


func _item_def(item_id: String) -> Dictionary:
	var list: Variant = _fishing.get("item_defs")
	if typeof(list) != TYPE_ARRAY:
		return {}
	for item: Variant in (list as Array):
		if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("id", "")) == item_id:
			return item as Dictionary
	return {}


func _do_buy_item(item_id: String) -> void:
	var result: Dictionary = _fishing.call("buy_item", item_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法購買")))
		return
	toast("買到了（持有 %d 個）" % int(result.get("owned", 0)))
	_refresh()
