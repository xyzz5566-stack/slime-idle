extends UIPage

## ============================================================================
## home/stats_page.gd — 能力值分頁（嵌在史萊姆頁裡）
##
## 原本首頁下方那張「能力值」小卡只看得到四個數字，玩家看不出
## 「數字為什麼變大」。這裡把 GameManager.get_player_combat_stats()
## 的完整結果攤開，並逐項說明來源（鍛造、美食圖鑑、魚拓圖鑑）。
##
## 只讀不改：這一頁不應該有任何按鈕會影響戰力。
## ============================================================================

## GameManager.get_player_combat_stats() 的 key 是 atk / atk_speed 這種短名，
## 但 UIStyle.fmt_stat() 收的是 attack / attack_speed，所以在這裡做一次對照，
## 顯示與格式都走同一份規則，不要在頁面裡另外手寫百分比。
const STAT_ROWS: Array[Array] = [
	["max_hp", "生命", "max_hp"],
	["atk", "攻擊", "attack"],
	["atk_speed", "攻速", "attack_speed"],
	["crit_rate", "爆擊", "crit_rate"],
	["crit_dmg", "爆傷", "crit_dmg"],
	["damage_reduction", "減傷", "damage_reduction"],
	["hp_regen", "回血", "hp_regen"],
	["move_speed", "移速", "move_speed"],
]

var _stat_grid: GridContainer = null
var _source_box: VBoxContainer = null
var _power_label: Label = null


func _build_body() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", UIStyle.GAP)
	scroll.add_child(column)

	# 戰力總覽
	var summary := UIStyle.card_container(UIStyle.CARD, 26)
	column.add_child(summary)
	var sum_box := VBoxContainer.new()
	sum_box.add_theme_constant_override("separation", 8)
	summary.add_child(sum_box)
	sum_box.add_child(UIStyle.label("目前戰力", 30, UIStyle.CARD_TEXT_MUTED))
	_power_label = UIStyle.label("—", 56, UIStyle.TEXT_DARK)
	sum_box.add_child(_power_label)

	# 主屬性
	var stat_card := UIStyle.card_container(UIStyle.BG_PANEL, 24)
	column.add_child(stat_card)
	var stat_box := VBoxContainer.new()
	stat_box.add_theme_constant_override("separation", 14)
	stat_card.add_child(stat_box)
	stat_box.add_child(UIStyle.label("屬性", 32, UIStyle.TEXT_LIGHT))

	_stat_grid = GridContainer.new()
	_stat_grid.columns = 2
	_stat_grid.add_theme_constant_override("h_separation", 30)
	_stat_grid.add_theme_constant_override("v_separation", 12)
	stat_box.add_child(_stat_grid)

	# 加成來源
	var source_card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 24)
	column.add_child(source_card)
	_source_box = VBoxContainer.new()
	_source_box.add_theme_constant_override("separation", 10)
	source_card.add_child(_source_box)

	_refresh()


func _refresh() -> void:
	if not is_inside_tree():
		return
	var gm_node := gm()
	if gm_node == null:
		return

	var stats: Dictionary = {}
	if gm_node.has_method("get_player_combat_stats"):
		stats = gm_node.call("get_player_combat_stats") as Dictionary

	_fill_stats(stats)
	_fill_sources(stats)
	_refresh_power(stats)


func _fill_stats(stats: Dictionary) -> void:
	if _stat_grid == null:
		return
	for child in _stat_grid.get_children():
		_stat_grid.remove_child(child)
		child.queue_free()

	for entry: Array in STAT_ROWS:
		var key := str(entry[0])
		if not stats.has(key):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		row.add_child(UIStyle.label(str(entry[1]), 27, UIStyle.TEXT_MUTED))

		var value := UIStyle.label(_fmt(str(entry[2]), float(stats.get(key, 0.0))), 29, UIStyle.TEXT_LIGHT)
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(value)

		_stat_grid.add_child(row)


## 百分比類的屬性要印成 %，其餘照 UIStyle 的整數／小數規則。
func _fmt(style_key: String, value: float) -> String:
	match style_key:
		"crit_rate", "damage_reduction":
			return "%.1f%%" % (value * 100.0)
		"crit_dmg":
			return "%.2fx" % value
		"hp_regen":
			return "%.2f/秒" % value
		_:
			return UIStyle.fmt_stat(style_key, value)


func _fill_sources(stats: Dictionary) -> void:
	if _source_box == null:
		return
	for child in _source_box.get_children():
		_source_box.remove_child(child)
		child.queue_free()

	_source_box.add_child(UIStyle.label("加成分解", 30, UIStyle.TEXT_LIGHT))

	var gm_node := gm()
	var base: Dictionary = {}
	if gm_node != null:
		base = gm_node.get("base_stats") as Dictionary

	var lines: Array[String] = []
	lines.append("基礎　生命 %s　攻擊 %s" % [
		UIStyle.fmt_stat("max_hp", float(base.get("max_hp", 0.0))),
		UIStyle.fmt_stat("attack", float(base.get("attack", 0.0))),
	])

	# 鍛造
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null and mining.has_method("get_forge_bonus"):
		var forge: Dictionary = mining.call("get_forge_bonus") as Dictionary
		if float(forge.get("attack", 0.0)) > 0.0 or float(forge.get("crit_dmg", 0.0)) > 0.0:
			lines.append("鍛造　攻擊 +%s　爆傷 +%s" % [
				UIStyle.fmt_stat("attack", float(forge.get("attack", 0.0))),
				UIStyle.fmt_stat("crit_dmg", float(forge.get("crit_dmg", 0.0))),
			])

	# 美食圖鑑
	var discovered := 0
	if gm_node != null:
		var table: Variant = gm_node.get("cooking_discovered")
		if typeof(table) == TYPE_DICTIONARY:
			discovered = (table as Dictionary).size()
	if discovered > 0:
		lines.append("美食圖鑑　已收錄 %d 道" % discovered)

	# 魚拓圖鑑
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		var species: Variant = fishing.get("discovered_species")
		if typeof(species) == TYPE_DICTIONARY:
			lines.append("魚拓圖鑑　已收錄 %d 種" % (species as Dictionary).size())

	for line: String in lines:
		_source_box.add_child(UIStyle.label(line, 26, UIStyle.TEXT_MUTED))


func _refresh_power(stats: Dictionary) -> void:
	if _power_label == null:
		return
	# 戰力指標沿用「攻擊 × 攻速 + 生命/10」這種可比較的粗略值，
	# 目的只是讓玩家看到有沒有變強，不是精準的戰鬥模擬。
	var atk := float(stats.get("atk", 0.0))
	var speed := float(stats.get("atk_speed", 1.0))
	var hp := float(stats.get("max_hp", 0.0))
	var power := atk * maxf(speed, 0.1) + hp * 0.1
	_power_label.text = UIStyle.fmt_num(int(round(power)))


func _connect_signals() -> void:
	var gm_node := gm()
	if gm_node == null:
		return
	if gm_node.has_signal("stats_changed"):
		gm_node.connect("stats_changed", func(_s: Dictionary) -> void: _refresh())
	if gm_node.has_signal("inventory_changed"):
		gm_node.connect("inventory_changed", func(_i: Dictionary) -> void: _refresh())


func on_page_shown() -> void:
	_refresh()
