class_name HomesteadPanel
extends AutoPanel

## ============================================================================
## HomesteadPanel.gd — 家園掛機面板（純 GDScript，1080×1920）
##
## 版面：資源列 → 建築產出卡（收成）→ 佃農自動耕作卡 → 佃農升級卡
##       → 建築升級卡片列表 → 導覽列
##
## 需求明文要的「上方顯示當前家園產出速率（每分鐘資源）、中間可滾動的建築
## 升級卡片列表（等級、升級消耗、下級加成）、點擊升級扣款並存檔」都在這裡。
## 數值全部來自 res://data/homestead.json。
## ============================================================================

var _homestead: Node = null

var _passive_card: Dictionary = {}
var _auto_card: Dictionary = {}
var _farmer_card: Dictionary = {}
var _buildings_box: VBoxContainer = null
var _crops_box: VBoxContainer = null


func _panel_title() -> String:
	return "農場"


func _systems() -> Array[String]:
	return ["/root/HomesteadSystem"]


func _panel_resource_keys() -> Array[String]:
	return ["crops"]


func _ready() -> void:
	_homestead = get_node_or_null("/root/HomesteadSystem")
	set_meta("current_page", "home_stead")
	super._ready()


func _build_cards(container: VBoxContainer) -> void:
	# 建築被動產出（手動收成）
	_passive_card = build_auto_card("建築產出", "")
	container.add_child(_passive_card["card"])
	(_passive_card["button"] as Button).pressed.connect(_on_collect_passive)

	# 佃農自動耕作
	_auto_card = build_auto_card("佃農自動耕作", "")
	container.add_child(_auto_card["card"])
	(_auto_card["button"] as Button).pressed.connect(_on_collect_auto)

	_farmer_card = build_upgrade_card("升級佃農", "升級", UIStyle.MINT)
	container.add_child(_farmer_card["card"])
	(_farmer_card["button"] as Button).pressed.connect(_on_upgrade_farmer)

	# 作物等級：只吃金幣與「該作物自己的收成」，每級產量 +10%。
	# 故意放在掛機分頁：升級是「調數值」不是「玩」，跟建築升級放一起。
	_crops_box = VBoxContainer.new()
	_crops_box.add_theme_constant_override("separation", 10)
	container.add_child(_crops_box)

	_buildings_box = VBoxContainer.new()
	_buildings_box.add_theme_constant_override("separation", 10)
	container.add_child(_buildings_box)


func _refresh_all() -> void:
	if _homestead == null:
		return
	_refresh_passive()
	_refresh_auto()
	_refresh_farmer()
	_refresh_crops()
	_refresh_buildings()


func _refresh_passive() -> void:
	var hourly: Dictionary = _homestead.call("get_hourly_output") as Dictionary
	var pending: Dictionary = _homestead.call("get_pending_output") as Dictionary
	var cap_hours := float(_homestead.get("collect_cap_hours"))

	# 需求要「每分鐘資源」——每小時 ÷ 60 比「每小時」更直覺。
	var per_minute: Dictionary = {}
	for key: Variant in hourly.keys():
		var amount := float(hourly[key]) / 60.0
		if amount > 0.0:
			per_minute[str(key)] = amount

	var rate_text := "每分鐘 " + _decimal_gains_text(per_minute)
	refresh_auto_card(_passive_card, hourly, pending, cap_hours, rate_text)

	var note := _passive_card.get("note") as Label
	if note != null:
		var level := int(_homestead.call("get_level"))
		note.text = "農場 Lv.%d" % level


func _refresh_auto() -> void:
	var rate: Dictionary = _homestead.call("get_auto_rate_per_hour") as Dictionary
	var pending: Dictionary = _homestead.call("get_auto_pending") as Dictionary
	var cap_hours := float(_homestead.get("auto_cap_hours"))
	var level := int(_homestead.get("farmer_level"))
	var crop: Dictionary = _homestead.call("get_auto_crop") as Dictionary
	var crop_name := str(crop.get("name", "—"))

	refresh_auto_card(
		_auto_card, rate, pending, cap_hours,
		"自動種植「%s」　·　佃農 Lv.%d" % [crop_name, level]
	)
	var note := _auto_card.get("note") as Label
	if note != null:
		note.text = crop_name


func _refresh_farmer() -> void:
	var level := int(_homestead.get("farmer_level"))
	var max_level := int(_homestead.get("farmer_max_level"))
	var interval := float(_homestead.call("get_farmer_interval"))
	var plots := int(_homestead.get("farmer_virtual_plots"))
	var check: Dictionary = _homestead.call("can_upgrade_farmer") as Dictionary
	refresh_upgrade_card(
		_farmer_card, level, max_level,
		[
			"每 %.0f 秒收成一輪　·　虛擬農地 %d 塊" % [interval, plots],
		],
		check, "升級", UIStyle.MINT, "已達最高等級"
	)


## 作物升級卡片列表：每種已解鎖作物一張，顯示等級、產量倍率、升級成本。
func _refresh_crops() -> void:
	if _crops_box == null or _homestead == null:
		return
	clear_children(_crops_box)
	_crops_box.add_child(UIStyle.label("作物等級", 32, UIStyle.TEXT_LIGHT))

	var lv := int(_homestead.call("get_level"))
	var crops: Variant = _homestead.get("crops")
	if typeof(crops) != TYPE_ARRAY:
		return
	for item: Variant in (crops as Array):
		var crop: Dictionary = item as Dictionary
		if int(crop.get("unlock_level", 1)) > lv:
			continue
		_crops_box.add_child(_build_crop_row(crop))


func _build_crop_row(crop: Dictionary) -> Control:
	var crop_id := str(crop.get("id", ""))
	var level := int(_homestead.call("get_crop_level", crop_id))
	var max_level := int(_homestead.get("crop_max_level"))
	var mult := float(_homestead.call("get_crop_yield_mult", crop_id))
	var nodes := int(_homestead.call("get_crop_node_count", crop_id))
	var base_gain := int((crop.get("yield", {}) as Dictionary).get("crops", 0))

	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	var name_label := UIStyle.label(str(crop.get("name", crop_id)), 30, UIStyle.TEXT_LIGHT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	head.add_child(UIStyle.label("Lv.%d / %d" % [level, max_level], 26, UIStyle.GOLD))

	# 1 級時「+0%」看起來像壞掉，所以一律顯示「升到下一級會變多少」。
	if level >= max_level:
		box.add_child(UIStyle.label(
			"目前收成 %d　·　產量 +%d%%" % [int(round(float(base_gain) * mult)), int(round((mult - 1.0) * 100.0))],
			24, UIStyle.TEXT_MUTED))
	else:
		var next_mult := 1.0 + float(_homestead.get("crop_yield_per_level")) * float(level)
		box.add_child(UIStyle.label(
			"收成 %d → %d　·　產量 +%d%% → +%d%%" % [
				int(round(float(base_gain) * mult)),
				int(round(float(base_gain) * next_mult)),
				int(round((mult - 1.0) * 100.0)),
				int(round((next_mult - 1.0) * 100.0)),
			],
			24, UIStyle.TEXT_MUTED))
	if nodes > 0:
		box.add_child(UIStyle.label("稀有變異伴生 +%d%%（%d 個節點）" % [
			int(round(float(_homestead.call("get_crop_rare_bonus", crop_id)) * 100.0)), nodes
		], 22, UIStyle.MINT_DARK))

	var btn := UIStyle.button("", UIStyle.MINT, UIStyle.TEXT_DARK, 28)
	box.add_child(btn)
	if level >= max_level:
		btn.text = "已達最高等級"
		btn.disabled = true
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, true)
		return card

	var check: Dictionary = _homestead.call("can_upgrade_crop", crop_id) as Dictionary
	var can := bool(check.get("ok", false))
	var cost: Dictionary = check.get("cost", {})
	btn.text = "升級　%s" % cost_text(cost)
	btn.disabled = not can
	UIStyle.apply_button_style(btn,
		UIStyle.MINT if can else UIStyle.BG_PANEL_HI,
		UIStyle.TEXT_DARK if can else UIStyle.TEXT_LIGHT, true)
	if can:
		btn.pressed.connect(_on_upgrade_crop.bind(crop_id))
	return card


func _on_upgrade_crop(crop_id: String) -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("upgrade_crop", crop_id) as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "作物升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法升級")))
	refresh()


## 建築升級卡片列表（可捲動，隨等級更新消耗與下級加成）。
func _refresh_buildings() -> void:
	if _buildings_box == null or _homestead == null:
		return
	clear_children(_buildings_box)

	_buildings_box.add_child(UIStyle.label("建築", 32, UIStyle.TEXT_LIGHT))

	var buildings: Variant = _homestead.get("buildings")
	if typeof(buildings) != TYPE_ARRAY:
		return

	var level_now := int(_homestead.call("get_level"))
	for item: Variant in (buildings as Array):
		var b: Dictionary = item as Dictionary
		_buildings_box.add_child(_build_building_row(b, level_now))


func _build_building_row(building: Dictionary, homestead_level: int) -> Control:
	var building_id := str(building.get("id", ""))
	var current := int(_homestead.call("get_building_level", building_id))
	var max_level := int(building.get("max_level", 10))
	var unlock_level := int(building.get("unlock_level", 1))
	var locked := homestead_level < unlock_level and current <= 0

	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var name_label := UIStyle.label(
		str(building.get("name", building_id)), 30,
		UIStyle.TEXT_LIGHT if not locked else UIStyle.TEXT_MUTED
	)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	head.add_child(UIStyle.label("Lv.%d / %d" % [current, max_level], 26, UIStyle.GOLD))

	# 產出 / 加成說明
	var per_hour: Dictionary = building.get("per_hour", {})
	if not per_hour.is_empty():
		var text_parts: PackedStringArray = []
		for key: Variant in per_hour.keys():
			text_parts.append("每小時 %s +%s" % [
				ResourceNames.short(str(key)), UIStyle.fmt_num(int(per_hour[key]))
			])
		box.add_child(UIStyle.label("、".join(text_parts), 24, UIStyle.TEXT_MUTED))
	else:
		var sell_bonus := float(building.get("sell_bonus_per_level", 0.0))
		if sell_bonus > 0.0:
			box.add_child(UIStyle.label("市集：每級賣價 +%d%%，所有產物都換更多金幣" % int(round(sell_bonus * 100.0)), 24, UIStyle.TEXT_MUTED))
		elif building_id == "training_ground":
			box.add_child(UIStyle.label("每級提供攻擊力 +3%（永久）", 24, UIStyle.TEXT_MUTED))

	# 下級加成（預覽）
	if current < max_level and not per_hour.is_empty():
		var next_parts: PackedStringArray = []
		for key: Variant in per_hour.keys():
			next_parts.append("%s +%s" % [
				ResourceNames.short(str(key)),
				UIStyle.fmt_num(int(per_hour[key]) * (current + 1))
			])
		box.add_child(UIStyle.label("升級後：每小時 " + "、".join(next_parts), 24, UIStyle.MINT_DARK))

	var btn := UIStyle.button("", UIStyle.MINT, UIStyle.TEXT_DARK, 28)
	box.add_child(btn)

	if locked:
		btn.text = "農場 Lv.%d 解鎖" % unlock_level
		btn.disabled = true
		UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_LIGHT, true)
		return card

	if current >= max_level:
		btn.text = "已達最高等級"
		btn.disabled = true
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, true)
		return card

	var check: Dictionary = _homestead.call("can_upgrade", building_id) as Dictionary
	var can := bool(check.get("ok", false))
	var cost: Dictionary = check.get("cost", {})
	var action := "升級" if current > 0 else "建造"
	btn.text = "%s　%s" % [action, cost_text(cost)]
	btn.disabled = not can
	UIStyle.apply_button_style(
		btn,
		UIStyle.MINT if can else UIStyle.BG_PANEL_HI,
		UIStyle.TEXT_DARK if can else UIStyle.TEXT_LIGHT,
		true
	)
	if can:
		btn.pressed.connect(_on_upgrade_building.bind(building_id))
	return card


func _decimal_gains_text(gains: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: Variant in gains.keys():
		parts.append("%s +%.1f" % [ResourceNames.short(str(key)), float(gains[key])])
	return "、".join(parts) if not parts.is_empty() else "—"


func _on_collect_passive() -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("collect_passive") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "收成 " + gains_text(result.get("gained", {})))
	else:
		UIBridge.toast(self, str(result.get("reason", "還沒有可收成的產出")))
	refresh()


func _on_collect_auto() -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("collect_auto") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "收成 " + gains_text(result.get("gained", {})))
	else:
		UIBridge.toast(self, str(result.get("reason", "佃農還沒有收成")))
	refresh()


func _on_upgrade_farmer() -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("upgrade_farmer") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "佃農升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法升級")))
	refresh()


func _on_upgrade_building(building_id: String) -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("upgrade_building", building_id) as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "升級完成（Lv.%d）" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法升級")))
	refresh()
