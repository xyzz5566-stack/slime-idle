extends UIPage

## ============================================================================
## home/page.gd — 主頁分頁：史萊姆 + 排名
##
## 一律從 GameManager 讀即時值並訂閱 signal，不在本地快取數值，
## 避免「顯示的和實際的不同步」這類經典 bug。
##
## 這一頁被包在 home/hub.gd 的分頁外框裡（embedded=true），
## 外框已經提供標題列與資源列，所以這裡只畫史萊姆本身。
## ============================================================================

var _slime: SlimeView = null
var _rank_label: Label = null
var _level_label: Label = null
var _exp_bar: ProgressBar = null
var _exp_label: Label = null
var _body_label: Label = null
var _body_bar: ProgressBar = null
var _carousel: Control = null
var _break_card: PanelContainer = null
var _break_title: Label = null
var _break_box: VBoxContainer = null
var _break_btn: Button = null


func _build_body() -> void:
	var column := content()
	column.add_theme_constant_override("separation", UIStyle.GAP)

	column.add_child(_build_slime_area())
	column.add_child(_build_level_card())
	column.add_child(_build_carousel_card())
	_break_card = _build_breakthrough_card()
	column.add_child(_break_card)

	# 史萊姆區固定 700px，加上兩張卡片一定會超過可視高度，
	# 不捲動的話等級卡會直接被導覽列切掉一半。
	enable_scroll()


## 中央：史萊姆 + 名字 + 排名
func _build_slime_area() -> Control:
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, 460)

	_slime = SlimeView.new()
	_slime.set_anchors_preset(Control.PRESET_CENTER)
	_slime.custom_minimum_size = Vector2(420, 420)
	_slime.position = Vector2(-210, -210)
	holder.add_child(_slime)

	# 點擊史萊姆 → 跳一下（回饋感）
	var btn := Button.new()
	btn.flat = true
	# 這顆按鈕蓋滿整個史萊姆區，一旦被點到就會拿到焦點，
	# 預設 focus 樣式會在整個區塊外圍畫一圈白框——看起來像版面壞掉。
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(func() -> void:
		if _slime != null:
			_slime.play_bounce(1.0)
	)
	holder.add_child(btn)

	# 排名文字已移除：主頁只留史萊姆本體，數字資訊都收進「能力值」分頁。

	return holder


## 打鬥輪播：史萊姆 vs 目前關卡的敵人（純視覺，不影響數值）。
func _build_carousel_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	_carousel = load("res://scripts/ui/modules/home/BattleCarousel.gd").new()
	_carousel.custom_minimum_size = Vector2(0, 300)
	_carousel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_carousel)
	return card


## 等級卡：Lv.N + 經驗條。經驗只由戰鬥給，所以在這裡寫清楚「去打戰鬥」。
func _build_level_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	box.add_child(head)
	_level_label = UIStyle.label("Lv.1", 40, UIStyle.GOLD)
	head.add_child(_level_label)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	_exp_label = UIStyle.label("0 / 0", 26, UIStyle.TEXT_MUTED)
	head.add_child(_exp_label)

	_exp_bar = ProgressBar.new()
	_exp_bar.custom_minimum_size = Vector2(0, 26)
	_exp_bar.show_percentage = false
	_exp_bar.max_value = 1.0
	_exp_bar.value = 0.0
	_exp_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 13))
	_exp_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.GOLD, 13))
	box.add_child(_exp_bar)

	# 體型成長：餵料理會長大，這裡顯示倍率與體重。
	var body_row := HBoxContainer.new()
	body_row.add_theme_constant_override("separation", 10)
	box.add_child(body_row)
	body_row.add_child(UIStyle.label("體型", 24, UIStyle.TEXT_MUTED))
	_body_label = UIStyle.label("—", 24, UIStyle.MINT)
	_body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_row.add_child(_body_label)

	_body_bar = ProgressBar.new()
	_body_bar.custom_minimum_size = Vector2(0, 18)
	_body_bar.show_percentage = false
	_body_bar.max_value = 1.0
	_body_bar.value = 0.0
	_body_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 9))
	_body_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT_DARK, 9))
	box.add_child(_body_bar)

	return card


## 節點卡：Lv.3 起顯示下一個節點（每 5 級小節點／每 10 級大突破）的清單與持有量。
func _build_breakthrough_card() -> PanelContainer:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 22)
	# PanelContainer 只能有一個子節點，所以先建 VBox 再往裡面塞。
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	card.add_child(outer)

	_break_title = UIStyle.label("", 30, UIStyle.GOLD)
	_break_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_break_title)

	_break_box = VBoxContainer.new()
	_break_box.add_theme_constant_override("separation", 8)
	outer.add_child(_break_box)

	_break_btn = UIStyle.button("突破", UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	_break_btn.custom_minimum_size = Vector2(0, 84)
	_break_btn.pressed.connect(_on_breakthrough_pressed)
	outer.add_child(_break_btn)
	return card


# ============================================================================
# 資料綁定
# ============================================================================

func _connect_signals() -> void:
	if _gm == null:
		push_warning("HomePage: 找不到 GameManager")
		return

	if _gm.has_signal("cosmetics_changed"):
		_gm.connect("cosmetics_changed", _on_cosmetics_changed)
	if _gm.has_signal("game_loaded"):
		_gm.connect("game_loaded", _refresh)

	# 排名隨戰力/進度變動，首頁的「排名 N」要跟著跑，不能等下次重進頁面。
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking != null and cooking.has_signal("rank_updated"):
		cooking.connect("rank_updated", _on_rank_updated)

	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null:
		if slime.has_signal("level_changed"):
			slime.connect("level_changed", _on_level_changed)
		if slime.has_signal("breakthrough_preview_changed"):
			slime.connect("breakthrough_preview_changed", _on_breakthrough_preview)
		if slime.has_signal("shape_changed"):
			slime.connect("shape_changed", _on_shape_changed)
		if slime.has_signal("looks_changed"):
			slime.connect("looks_changed", _on_looks_changed)


func _on_rank_updated(_rank: int) -> void:
	_refresh_rank()


func _refresh() -> void:
	if _gm == null:
		return

	_on_cosmetics_changed(_gm.get("cosmetics"))
	_refresh_rank()
	_refresh_level()
	_refresh_breakthrough()
	_refresh_body()
	_refresh_carousel()


# ---------------------------------------------------------------------------
# 打鬥輪播 / 離線說明
# ---------------------------------------------------------------------------

## 把目前關卡的敵人丟給輪播。只讀資料，不呼叫戰鬥。
func _refresh_carousel() -> void:
	if _carousel == null:
		return
	var stage := get_node_or_null("/root/StageSystem")
	var battle := get_node_or_null("/root/BattleSystem")
	if stage == null or battle == null:
		return

	var current: Dictionary = stage.call("get_current_stage") as Dictionary
	if current.is_empty():
		return

	var pool: Array = current.get("enemy_pool", [])
	var table: Dictionary = battle.get("enemies") as Dictionary
	var list: Array[Dictionary] = []
	var seen: Dictionary = {}
	for raw: Variant in pool:
		var id := str(raw)
		if seen.has(id) or not table.has(id):
			continue
		seen[id] = true
		var e: Dictionary = table[id] as Dictionary
		list.append({
			"name": str(e.get("name", id)),
			"color": str(e.get("color", "#ff8a7a")),
		})
	if list.is_empty():
		return
	_carousel.call("set_opponents", list)


# ---------------------------------------------------------------------------
# 等級與突破
# ---------------------------------------------------------------------------

func _on_level_changed(level: int, exp: int, exp_to_next: int) -> void:
	_refresh_level_values(level, exp, exp_to_next)
	_refresh_breakthrough()
	# 等級也會推體型（滿級給 +0.6 倍），所以升級要一起更新那一列。
	_refresh_body()


func _on_breakthrough_preview(_info: Dictionary) -> void:
	_refresh_breakthrough()


func _on_shape_changed(_scale: float, _weight: float, _exp: float) -> void:
	_refresh_body()


func _on_looks_changed(_looks: Array) -> void:
	_refresh_body()


## 體型資訊：倍率 / 體重 / 下一階段外觀，並同步放大史萊姆立繪。
func _refresh_body() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	var info: Dictionary = slime.call("get_body_info") as Dictionary
	if info.is_empty():
		return

	if _slime != null:
		_slime.set_body_scale(float(info.get("scale", 1.0)))
		_slime.set_looks(info.get("looks", []) as Array)

	if _body_label == null:
		return
	var scale := float(info.get("scale", 1.0))
	var weight := float(info.get("weight_kg", 0.0))
	_body_label.text = "倍率 %.2fx / %.1fx　·　體重 %.1f kg" % [
		scale, float(info.get("scale_max", 1.8)), weight]
	if _body_bar != null:
		# 條要反映「離最大體型還多遠」，不是單看餵食經驗。
		_body_bar.value = clampf(float(info.get("scale_ratio", 0.0)), 0.0, 1.0)


func _refresh_level() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	_refresh_level_values(
		int(slime.get("level")),
		int(slime.get("exp")),
		int(slime.call("exp_to_next"))
	)


func _refresh_level_values(level: int, exp: int, exp_to_next: int) -> void:
	if _level_label == null or _exp_bar == null:
		return
	_level_label.text = "Lv.%d" % level
	if exp_to_next <= 0:
		_exp_bar.value = 1.0
		_exp_label.text = "已滿級"
		return
	_exp_bar.value = clampf(float(exp) / float(exp_to_next), 0.0, 1.0)
	_exp_label.text = "%d / %d" % [exp, exp_to_next]


## 突破卡：沒到預告等級就整張藏起來，避免首頁一開就一堆看不懂的材料清單。
func _refresh_breakthrough() -> void:
	if _break_card == null or _break_box == null:
		return
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		_break_card.visible = false
		return

	var info: Dictionary = slime.call("get_preview") as Dictionary
	if info.is_empty():
		# 預告從 Lv.3 起出現；這裡再分兩種情況：還有節點但等級未到，
		# 以及全部突破都已完成（後者要講清楚，不然玩家以為壞了）。
		var any_left := not (slime.call("next_breakthrough") as Dictionary).is_empty()
		if any_left:
			_break_card.visible = false
		else:
			_break_card.visible = true
			_break_title.text = "所有突破都已完成"
			_clear_children(_break_box)
			_break_btn.visible = false
		return

	_break_card.visible = true
	var need_level := int(info.get("level", 0))
	var current := int(info.get("current_level", 1))
	var can_break := bool(info.get("can_break", false))
	# 每 5 級是小節點（只吃戰鬥素材）、10 的倍數是大突破（多一道料理）。
	# 不區分的話玩家會以為每個節點都要煮菜，看到「材料都有卻不能突破」時一頭霧水。
	var is_major := need_level % 10 == 0

	_clear_children(_break_box)

	var items: Array = info.get("items", [])
	var node_text := "突破" if is_major else "節點"
	if not can_break:
		_break_title.text = "Lv.%d %s　·　還差 %d 級" % [need_level, node_text, need_level - current]
	else:
		_break_title.text = "Lv.%d %s　·　%s" % [
			need_level, node_text,
			"餵史萊姆吃飯" if is_major else "餵史萊姆素材",
		]

	for raw: Variant in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var need := int(row.get("need", 0))
		var have := int(row.get("have", 0))
		var enough := have >= need
		var line := UIStyle.label(
			"%s　%d / %d" % [str(row.get("name", row.get("id", ""))), have, need],
			26,
			UIStyle.MINT if enough else UIStyle.CORAL
		)
		_break_box.add_child(line)

	# 大突破會解鎖進階外觀：先講清楚，不然玩家只看到屬性、不知道造型也變了。
	var look_name := _look_name(str(info.get("look", "")))
	if is_major and not look_name.is_empty():
		var look_line := UIStyle.label("解鎖外觀：%s" % look_name, 24, UIStyle.GOLD)
		_break_box.add_child(look_line)

	_break_btn.visible = true
	_break_btn.text = "%s Lv.%d" % ["突破" if is_major else "強化", need_level]
	var ready := bool(info.get("ready", false))
	_break_btn.disabled = not ready
	UIStyle.apply_button_style(_break_btn, UIStyle.MINT if ready else UIStyle.LOCKED, UIStyle.TEXT_DARK)


## 外觀 id → 顯示名稱（資料在 data/slime_level.json 的 looks）。
func _look_name(look_id: String) -> String:
	if look_id.is_empty():
		return ""
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("look_name"):
		return str(slime.call("look_name", look_id))
	return look_id


func _on_breakthrough_pressed() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	var res: Dictionary = slime.call("do_breakthrough") as Dictionary
	if bool(res.get("ok", false)):
		_toast("突破成功，屬性永久提升！", UIStyle.MINT)
	else:
		_toast(str(res.get("reason", "突破失敗")), UIStyle.CORAL)
	_refresh_breakthrough()


func _toast(text: String, _color: Color) -> void:
	UIBridge.toast(self, text)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _on_cosmetics_changed(cosmetics: Dictionary) -> void:
	if _slime == null:
		return
	_slime.set_cosmetics(
		str(cosmetics.get("headwear_id", "")),
		str(cosmetics.get("expression_id", ""))
	)


func _refresh_rank() -> void:
	if _rank_label == null:
		return

	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		_rank_label.text = "排名 —"
		return

	var rank := int(cooking.get("player_rank"))
	var threshold := _rank_threshold()

	# 一句話講清楚現在好不好：不要讓玩家自己解釋名次。
	if rank > threshold:
		_rank_label.text = "排名 %d　·　落後了，多煮料理可追上" % rank
		_rank_label.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		_rank_label.text = "排名 %d　·　進度正常" % rank
		_rank_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func _rank_threshold() -> int:
	var gm_node := gm()
	if gm_node != null and gm_node.has_method("get_rank_threshold"):
		return int(gm_node.call("get_rank_threshold"))
	return 50
