extends UIPage

## ============================================================================
## fish/page.gd — 釣魚頁（魚槍射魚）
##
## 版面：狀態列（體力／時間／分數）→ 射擊場 → 依稀有度分色的魚種說明
## 射擊判定全在 FishingSystem，本頁只負責畫與顯示。
## ============================================================================

var _fishing: Node = null
var _field: Control = null

var _score_label: Label = null
var _time_label: Label = null
var _stamina_label: Label = null
var _start_btn: Button = null
var _net_btn: Button = null
var _result_card: VBoxContainer = null
var _legend_box: VBoxContainer = null
var _upgrade_box: VBoxContainer = null
var _status_hint: Label = null
var _item_box: VBoxContainer = null


func _build_body() -> void:
	_fishing = get_node_or_null("/root/FishingSystem")

	build_header()
	add_below_header(ResourceBar.new())

	_build_hero()
	_build_status_card()
	_build_field_card()
	_build_action_row()
	_build_upgrade_card()
	_build_item_card()
	_build_legend()
	# 射擊場固定 700px，整頁一定比可視高度高；改成可捲動才不會被底部導覽蓋掉。
	enable_scroll()


func _build_status_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	_stamina_label = UIStyle.label("", 26, UIStyle.MINT)
	row.add_child(_stamina_label)

	_score_label = UIStyle.label("", 26, UIStyle.GOLD)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_score_label)

	_time_label = UIStyle.label("", 26, UIStyle.TEXT_LIGHT)
	row.add_child(_time_label)


func _build_field_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	_field = load("res://scripts/ui/modules/fish/FishingField.gd").new()
	_field.set("system", _fishing)
	_field.custom_minimum_size = Vector2(0, 700)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_field)

	# 待機時點水面直接開局：魚已經在游，不需要先找按鈕。
	if _field.has_signal("tapped_when_idle"):
		_field.connect("tapped_when_idle", _on_field_idle_tap)


func _build_action_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	content().add_child(row)

	_start_btn = UIStyle.button("開始狩獵（體力 -1）", UIStyle.MINT, UIStyle.TEXT_DARK, 32)
	_start_btn.custom_minimum_size = Vector2(0, 108)
	_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_btn.size_flags_stretch_ratio = 1.5
	_start_btn.pressed.connect(_on_start_pressed)
	row.add_child(_start_btn)

	_net_btn = UIStyle.button("撒網", Color("#7ee0b0"), UIStyle.TEXT_DARK, 30)
	_net_btn.custom_minimum_size = Vector2(220, 108)
	_net_btn.pressed.connect(_on_net_pressed)
	row.add_child(_net_btn)

	_result_card = VBoxContainer.new()
	_result_card.add_theme_constant_override("separation", 8)
	_result_card.visible = false
	content().add_child(_result_card)


## 頁首大卡：一進頁面就知道怎麼玩（這是「點進去就看到」的核心）。
func _build_hero() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var title := UIStyle.title("點水面就能射魚", 34, UIStyle.GOLD)
	box.add_child(title)

	_status_hint = UIStyle.label("", 24, UIStyle.TEXT_LIGHT)
	_status_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_hint)


func _build_upgrade_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)

	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 10)
	card.add_child(_upgrade_box)


## 付費道具：用愛心幣買，永久疊加，買了直接改數值（不影響升級等級）。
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


func _refresh_items() -> void:
	if _item_box == null or _fishing == null:
		return
	for child in _item_box.get_children():
		_item_box.remove_child(child)
		child.queue_free()

	var defs: Array = _fishing.get("item_defs") as Array
	for item: Variant in defs:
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
			btn.disabled = true
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, false)
		else:
			var affordable := _gm != null and bool(_gm.call("has_resources", {"heart_coins": price}))
			btn.text = "%d 愛心幣" % price
			btn.disabled = not affordable
			UIStyle.apply_button_style(
				btn,
				UIStyle.GOLD if affordable else UIStyle.BG_PANEL_HI,
				UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
				false
			)
			btn.pressed.connect(_on_buy_item.bind(id))
		row.add_child(btn)
		_item_box.add_child(row)


func _on_buy_item(item_id: String) -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("buy_item", item_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法購買")))
		return
	toast("買到了（持有 %d 個）" % int(result.get("owned", 0)))
	_refresh()


func _build_legend() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	_legend_box = VBoxContainer.new()
	_legend_box.add_theme_constant_override("separation", 6)
	card.add_child(_legend_box)


# ---------------------------------------------------------------------------
# 生命週期
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()


func _connect_signals() -> void:
	if _fishing == null:
		return
	if _fishing.has_signal("session_started"):
		_fishing.connect("session_started", _on_session_started)
	if _fishing.has_signal("session_ended"):
		_fishing.connect("session_ended", _on_session_ended)
	if _fishing.has_signal("fish_shot"):
		_fishing.connect("fish_shot", _on_fish_shot)
	if _fishing.has_signal("score_changed"):
		_fishing.connect("score_changed", _on_score_changed)
	if _fishing.has_signal("stamina_changed"):
		_fishing.connect("stamina_changed", _on_stamina_changed)
	if _fishing.has_signal("spear_changed"):
		_fishing.connect("spear_changed", _on_spear_changed)


func _process(_delta: float) -> void:
	if _fishing == null:
		return
	if int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE")):
		_time_label.text = "%.1fs" % float(_fishing.get("time_left"))
		_refresh_net_button()
	elif _time_label.text.begins_with("剩") or _time_label.text.ends_with("s"):
		pass


# ---------------------------------------------------------------------------
# 顯示更新
# ---------------------------------------------------------------------------

func _refresh() -> void:
	_refresh_status()
	_refresh_button()
	_refresh_upgrades()
	_refresh_items()
	_refresh_legend()
	_update_hint()


func _refresh_status() -> void:
	if _fishing == null:
		return
	var st := int(_fishing.call("get_stamina"))
	var mx := int(_fishing.call("get_stamina_max"))
	_stamina_label.text = "體力 %d/%d" % [st, mx]

	if int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE")):
		_score_label.text = "得分 %d" % int(_fishing.get("score"))
		_time_label.text = "%.1fs" % float(_fishing.get("time_left"))
	else:
		_score_label.text = ""
		_time_label.text = "待機"


func _refresh_button() -> void:
	if _fishing == null or _start_btn == null:
		return
	var active := int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE"))
	if active:
		_start_btn.text = "結束狩獵"
		UIStyle.apply_button_style(_start_btn, UIStyle.CORAL, UIStyle.TEXT_DARK, true)
	else:
		var st := int(_fishing.call("get_stamina"))
		_start_btn.text = "開始狩獵（體力 -1）"
		UIStyle.apply_button_style(
			_start_btn,
			UIStyle.MINT if st >= 1 else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if st >= 1 else UIStyle.TEXT_MUTED,
			true
		)

	_refresh_net_button()


func _refresh_net_button() -> void:
	if _net_btn == null or _fishing == null:
		return
	var active := int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE"))
	var remain := float(_fishing.call("get_throw_net_remaining"))
	if not active:
		_net_btn.text = "撒網"
		UIStyle.apply_button_style(_net_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
		return
	if remain > 0.0:
		_net_btn.text = "%ds" % int(ceil(remain))
		UIStyle.apply_button_style(_net_btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, true)
		return
	var level := int(_fishing.get("throw_net_level"))
	_net_btn.text = "撒網Lv%d" % level
	UIStyle.apply_button_style(_net_btn, Color("#7ee0b0"), UIStyle.TEXT_DARK)
	if _field != null and _field.get("net_mode") == true:
		_net_btn.text = "點水面"


func _update_hint() -> void:
	if _status_hint == null or _fishing == null:
		return
	var active := int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE"))
	if active:
		_status_hint.text = "魚槍 Lv.%d　命中半徑 %d px　·　撒網 Lv.%d　·　魚會邊游邊閃，往牠前面一點射" % [
			int(_fishing.get("spear_level")),
			int(round(float(_fishing.call("get_spear_radius")))),
			int(_fishing.get("throw_net_level")),
		]
	else:
		_status_hint.text = "水面上的魚已經在游了，點一下就能開局（體力 -1）"


func _refresh_upgrades() -> void:
	if _upgrade_box == null or _fishing == null:
		return
	for child in _upgrade_box.get_children():
		_upgrade_box.remove_child(child)
		child.queue_free()

	# --- 魚槍 ---
	var spear_level := int(_fishing.get("spear_level"))
	var spear_max := int(_fishing.get("spear_max_level"))
	var spear_cost: Dictionary = _fishing.call("get_spear_upgrade_cost") as Dictionary
	_upgrade_box.add_child(_upgrade_row(
		"魚槍 Lv.%d / %d" % [spear_level, spear_max],
		"速度 %d px/s　·　半徑 %d px" % [
			int(round(float(_fishing.call("get_spear_speed")))),
			int(round(float(_fishing.call("get_spear_radius")))),
		],
		spear_cost, spear_level >= spear_max, _on_upgrade_spear
	))

	# --- 撒網 ---
	var net_level := int(_fishing.get("throw_net_level"))
	var net_max := int(_fishing.get("throw_net_max_level"))
	var net_cost: Dictionary = _fishing.call("get_throw_net_upgrade_cost") as Dictionary
	_upgrade_box.add_child(_upgrade_row(
		"撒網 Lv.%d / %d" % [net_level, net_max],
		"冷卻 %d 秒　·　範圍 %d px" % [
			int(round(float(_fishing.call("get_throw_net_cooldown")))),
			int(round(float(_fishing.call("get_throw_net_radius")))),
		],
		net_cost, net_level >= net_max, _on_upgrade_throw_net
	))


func _upgrade_row(title_text: String, stat_text: String, cost: Dictionary, maxed: bool, on_press: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	info.add_child(UIStyle.label(title_text, 26, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label(stat_text, 20, UIStyle.TEXT_MUTED))
	row.add_child(info)

	if not maxed:
		# 成本另起一行：塞進按鈕文字會把整列擠出畫面（1080 直屏寬度有限）。
		info.add_child(UIStyle.label("升級需　" + _cost_text(cost), 20, UIStyle.GOLD))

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


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: Variant in cost.keys():
		parts.append("%d%s" % [int(cost[key]), resource_name(str(key))])
	return "／".join(parts)


func _on_upgrade_spear() -> void:
	var result: Dictionary = _fishing.call("upgrade_spear") as Dictionary
	if bool(result.get("ok", false)):
		toast("魚槍升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		toast(str(result.get("reason", "無法升級")))
	_refresh()


func _on_upgrade_throw_net() -> void:
	var result: Dictionary = _fishing.call("upgrade_throw_net") as Dictionary
	if bool(result.get("ok", false)):
		toast("撒網升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		toast(str(result.get("reason", "無法升級")))
	_refresh()


func _on_net_pressed() -> void:
	if _fishing == null:
		return
	var check: Dictionary = _fishing.call("can_throw_net") as Dictionary
	if not bool(check.get("ok", false)):
		toast(str(check.get("reason", "現在不能撒網")))
		return
	if _field != null:
		_field.set("net_mode", true)
		toast("點水面撒網")
		_refresh_net_button()


func _on_field_idle_tap(_pos: Vector2) -> void:
	if _fishing == null:
		return
	if int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE")):
		return
	_on_start_pressed()


func _refresh_legend() -> void:
	if _legend_box == null or _fishing == null:
		return
	for child in _legend_box.get_children():
		child.queue_free()

	var types: Array = _fishing.get("fish_types") as Array
	var rarity_names := {
		"common": "常見", "uncommon": "少見", "rare": "稀有", "legendary": "傳說"
	}
	var colors := {
		"common": UIStyle.TEXT_LIGHT,
		"uncommon": UIStyle.MINT,
		"rare": Color("#a99cff"),
		"legendary": UIStyle.GOLD,
	}

	for t: Dictionary in types:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var rarity := str(t["rarity"])
		var tag := UIStyle.label(str(rarity_names.get(rarity, rarity)), 20, colors.get(rarity, UIStyle.TEXT_LIGHT) as Color)
		tag.custom_minimum_size = Vector2(64, 0)
		row.add_child(tag)

		var name_label := UIStyle.label(str(t["name"]), 22, UIStyle.TEXT_LIGHT)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)

		var score_label := UIStyle.label("%d 分" % int(t["score"]), 20, UIStyle.TEXT_MUTED)
		row.add_child(score_label)

		_legend_box.add_child(row)


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_start_pressed() -> void:
	if _fishing == null:
		return

	if int(_fishing.get("state")) == int(_fishing.get("STATE_ACTIVE")):
		var ended: Dictionary = _fishing.call("end_session_now") as Dictionary
		if not bool(ended.get("ok", false)):
			toast(str(ended.get("reason", "無法結束")))
		return

	_result_card.visible = false
	var result: Dictionary = _fishing.call("start_session") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法開始")))
		return

	toast("開始！點魚射擊")


func _on_session_started(_duration: float) -> void:
	_refresh()


func _on_session_ended(report: Dictionary) -> void:
	_refresh()
	_show_result(report)


func _on_fish_shot(_fish: Dictionary, _gained: Dictionary) -> void:
	_score_label.text = "得分 %d" % int(_fishing.get("score"))


func _on_score_changed(score: int) -> void:
	_score_label.text = "得分 %d" % score


func _on_spear_changed(_level: int, _speed: float, _radius: float) -> void:
	_refresh_upgrades()
	_update_hint()


func _on_stamina_changed(_cur: int, _max: int) -> void:
	_refresh_status()
	_refresh_button()


func _show_result(report: Dictionary) -> void:
	for child in _result_card.get_children():
		child.queue_free()

	var card := UIStyle.card_container(UIStyle.CARD, 24)
	_result_card.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var title := UIStyle.title("狩獵結束", 34, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var score := int(report.get("score", 0))
	var hits := int(report.get("hits", 0))
	var shots := int(report.get("shots", 0))
	var acc := float(report.get("accuracy", 0.0)) * 100.0

	box.add_child(UIStyle.label("得分 %d 分" % score, 30, UIStyle.TEXT_DARK))
	box.add_child(UIStyle.label("命中 %d / %d（%.0f%%）" % [hits, shots, acc], 24, UIStyle.TEXT_MUTED))

	var gained: Dictionary = report.get("gained", {}) as Dictionary
	if not gained.is_empty():
		var parts: Array[String] = []
		for key: Variant in gained.keys():
			parts.append("%s +%d" % [resource_name(str(key)), int(gained[key])])
		box.add_child(UIStyle.label("獲得　" + "　".join(parts), 26, UIStyle.TEXT_DARK))

	_result_card.visible = true
