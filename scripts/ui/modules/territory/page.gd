extends UIPage

## ============================================================================
## territory/page.gd — 領地爭奪（賽季制）
##
## 版面：賽季倒數＋排名 → 地圖 → 選取說明／行動按鈕 → 排行榜 → 收成
## 所有判定在 TerritorySystem，本頁只顯示與派發點擊。
##
## 這一頁只碰「領地榮譽」，不顯示也不發放金幣／礦石／魚／農作。
## ============================================================================

var _territory: Node = null
var _grid: Control = null

var _season_label: Label = null
var _rank_label: Label = null
var _owned_label: Label = null
var _core_label: Label = null
var _output_label: Label = null
var _pending_label: Label = null
var _action_btn: Button = null
var _collect_btn: Button = null
var _ranking_box: VBoxContainer = null
var _activities_box: VBoxContainer = null

var _selected: Vector2i = Vector2i(-1, -1)


func _build_body() -> void:
	_territory = get_node_or_null("/root/TerritorySystem")

	build_header()
	# 資源列只在主頁顯示（owner 規則）；榮譽數字在下面狀態卡就有。

	_build_status_card()
	_build_activities_card()
	_build_grid_card()
	_build_action_row()
	_build_ranking_card()

	# 礦坑／地圖都是固定高度大區塊，小螢幕上整頁會超出可視高度，
	# 改成可捲動才不會被底部導覽列蓋住。
	enable_scroll()
	# 爭奪頁：按住卡片／標籤／空白處都能上下拖曳捲頁。
	enable_blank_drag_scroll()
	_soften_mouse(content())

	if _territory != null:
		if _territory.has_signal("territory_changed"):
			_territory.connect("territory_changed", _on_changed)
		if _territory.has_signal("season_settled"):
			_territory.connect("season_settled", _on_season_settled)
		if _territory.has_signal("season_started"):
			_territory.connect("season_started", _on_season_started)

	_refresh()


func _build_status_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)

	_owned_label = UIStyle.label("", 26, UIStyle.MINT)
	row.add_child(_owned_label)

	_core_label = UIStyle.label("", 26, UIStyle.GOLD)
	row.add_child(_core_label)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)

	_output_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	row.add_child(_output_label)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	box.add_child(row2)

	_season_label = UIStyle.label("", 24, UIStyle.TEXT_LIGHT)
	row2.add_child(_season_label)

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(sp2)

	_rank_label = UIStyle.label("", 24, UIStyle.GOLD)
	row2.add_child(_rank_label)

	_pending_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_pending_label)


## 每日活動：今天開放的活動與剩餘次數。
## 放在地圖上面，因為「今天不想打架」時玩家會直接在這裡點完就走。
func _build_activities_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	var title := UIStyle.label("今日活動", 26, UIStyle.TEXT_LIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(UIStyle.label("每天 00:00 換一批", 20, UIStyle.TEXT_MUTED))

	_activities_box = VBoxContainer.new()
	_activities_box.add_theme_constant_override("separation", 8)
	box.add_child(_activities_box)


func _build_grid_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 10)
	content().add_child(card)

	_grid = load("res://scripts/ui/modules/territory/TerritoryGrid.gd").new()
	_grid.set("system", _territory)
	_grid.custom_minimum_size = Vector2(0, 600)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.connect("cell_pressed", _on_cell_pressed)
	card.add_child(_grid)


func _build_action_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	content().add_child(row)

	_action_btn = UIStyle.button("選擇要佔領的格子", UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, 26)
	_action_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_btn.custom_minimum_size = Vector2(0, 92)
	_action_btn.pressed.connect(_on_action_pressed)
	row.add_child(_action_btn)

	_collect_btn = UIStyle.button("收成", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_collect_btn.custom_minimum_size = Vector2(180, 92)
	_collect_btn.pressed.connect(_on_collect_pressed)
	row.add_child(_collect_btn)


func _build_ranking_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	box.add_child(UIStyle.label("本季排名", 26, UIStyle.TEXT_MUTED))

	_ranking_box = VBoxContainer.new()
	_ranking_box.add_theme_constant_override("separation", 6)
	box.add_child(_ranking_box)


# ---------------------------------------------------------------------------
# 生命週期
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()
	# 離線期間地盤被對手搶過 → 進頁面時講清楚，不要讓玩家以為是 bug。
	if _territory != null and _territory.has_method("take_backlash_report"):
		var report: Dictionary = _territory.call("take_backlash_report") as Dictionary
		if not report.is_empty():
			toast("離線期間被搶走 %d 格（榮譽 -%d）" % [
				int(report.get("count", 0)), int(report.get("honor_lost", 0))
			], 3.2)


func _on_changed() -> void:
	if _grid != null:
		_grid.queue_redraw()
	_refresh()


func _on_season_settled(report: Dictionary) -> void:
	var rank := int(report.get("rank", 0))
	toast("本季結算：第 %d 名" % rank)
	_refresh()


func _on_season_started(index: int) -> void:
	if _grid != null:
		_grid.queue_redraw()
	toast("第 %d 賽季開始" % (index + 1))
	_refresh()


func _process(_delta: float) -> void:
	# 倒數與待收成量隨時間變動，低頻更新即可。
	if _territory != null and _pending_label != null:
		_refresh_pending()
		_refresh_season()


# ---------------------------------------------------------------------------
# 顯示
# ---------------------------------------------------------------------------

func _refresh() -> void:
	_refresh_status()
	_refresh_season()
	_refresh_activities()
	_refresh_ranking()
	_refresh_buttons()


func _refresh_status() -> void:
	if _territory == null:
		return
	var owned := int(_territory.call("get_owned_count"))
	var total := int(_territory.call("get_total_cells"))
	var parcels := int(_territory.call("get_owned_parcel_count"))

	_owned_label.text = "爭奪 %d 塊 / %d 格" % [parcels, owned]
	_core_label.text = "宮殿 3×3" if _owns_palace() else "" 

	var hourly: Dictionary = _territory.call("get_hourly_output") as Dictionary
	var parts: Array[String] = []
	for key: Variant in hourly.keys():
		parts.append("%s %d/h" % [ResourceNames.short(str(key)), int(hourly[key])])
	_output_label.text = "　".join(parts)

	_refresh_pending()


func _owns_palace() -> bool:
	if _territory == null:
		return false
	for p: Variant in (_territory.get("parcels") as Array):
		var pd: Dictionary = p as Dictionary
		if bool(pd.get("palace", false)) and str(pd.get("owner", "")) == "player":
			return true
	return false


func _refresh_season() -> void:
	if _territory == null or _season_label == null:
		return
	var seconds := int(_territory.call("seconds_left_in_season"))
	var info: Dictionary = _territory.call("get_season_info") as Dictionary
	var index := int(info.get("index", 0))
	_season_label.text = "第 %d 季　剩餘 %s" % [index + 1, _fmt_time(seconds)]

	var rank := int(_territory.call("get_player_rank"))
	_rank_label.text = "排名 %d" % rank if rank > 0 else ""


func _refresh_pending() -> void:
	if _territory == null or _pending_label == null:
		return
	var pending: Dictionary = _territory.call("get_pending_output") as Dictionary
	if pending.is_empty():
		_pending_label.text = "待收成：還沒有累積"
		if _collect_btn != null:
			_collect_btn.disabled = true
			UIStyle.apply_button_style(_collect_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	else:
		var parts: Array[String] = []
		for key: Variant in pending.keys():
			parts.append("%s +%d" % [ResourceNames.short(str(key)), int(pending[key])])
		_pending_label.text = "待收成：" + "　".join(parts)
		if _collect_btn != null:
			_collect_btn.disabled = false
			UIStyle.apply_button_style(_collect_btn, UIStyle.MINT, UIStyle.TEXT_DARK, true)


## 每日活動列：名字、報酬、剩餘次數、成本。按鈕直接執行一次。
func _refresh_activities() -> void:
	if _territory == null or _activities_box == null:
		return
	for child in _activities_box.get_children():
		_activities_box.remove_child(child)
		child.queue_free()

	var rows: Array = []
	if _territory.has_method("get_daily_activities"):
		rows = _territory.call("get_daily_activities") as Array

	if rows.is_empty():
		_activities_box.add_child(UIStyle.label("今天沒有排活動", 22, UIStyle.TEXT_MUTED))
		return

	for item: Variant in rows:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var act: Dictionary = item as Dictionary
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		_activities_box.add_child(line)

		var info := VBoxContainer.new()
		info.add_theme_constant_override("separation", 2)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(info)

		var name_text := "%s　+%d 榮譽" % [str(act.get("name", "")), int(act.get("honor", 0))]
		info.add_child(UIStyle.label(name_text, 24, UIStyle.TEXT_LIGHT))

		var left := int(act.get("left", 0))
		var attempts := int(act.get("attempts", 0))
		var cost: Dictionary = act.get("cost", {}) as Dictionary
		var cost_text := _cost_text(cost)
		var sub := "剩 %d / %d 次" % [left, attempts]
		if not cost_text.is_empty():
			sub += "　每次 " + cost_text

		# 資源不夠時先講清楚，不要讓玩家按下去才彈「資源不足」。
		var affordable := left > 0
		if affordable and not cost.is_empty():
			var check: Dictionary = _territory.call("can_do_activity", str(act.get("id", ""))) as Dictionary
			affordable = bool(check.get("ok", false))
			if not affordable:
				sub += "　（資源不足）"
		info.add_child(UIStyle.label(sub, 20, UIStyle.TEXT_MUTED if affordable else UIStyle.CORAL))

		var btn := UIStyle.button("執行" if affordable else ("已用完" if left <= 0 else "資源不足"),
			UIStyle.MINT, UIStyle.TEXT_DARK, 22)
		btn.custom_minimum_size = Vector2(150, 72)
		btn.disabled = not affordable
		if affordable:
			UIStyle.apply_button_style(btn, UIStyle.MINT, UIStyle.TEXT_DARK, true)
		else:
			UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, false)
		btn.pressed.connect(_on_activity_pressed.bind(str(act.get("id", ""))))
		line.add_child(btn)


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: Variant in cost.keys():
		parts.append("%s %d" % [ResourceNames.short(str(key)), int(cost[key])])
	return "　".join(parts)


func _on_activity_pressed(activity_id: String) -> void:
	if _territory == null or activity_id.is_empty():
		return
	var result: Dictionary = _territory.call("do_activity", activity_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法執行")))
		return
	toast("完成　榮譽 +%d" % int(result.get("honor", 0)))
	_refresh()


func _refresh_ranking() -> void:
	if _territory == null or _ranking_box == null:
		return
	for child in _ranking_box.get_children():
		_ranking_box.remove_child(child)
		child.queue_free()

	var ranking: Array = _territory.call("get_ranking") as Array
	for row: Dictionary in ranking:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)

		var is_player := bool(row.get("is_player", false))
		var color := UIStyle.GOLD if is_player else UIStyle.TEXT_LIGHT
		var name_text := "%d. %s" % [int(row.get("rank", 0)), str(row.get("name", ""))]

		var name_label := UIStyle.label(name_text, 26, color)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)

		# 排行榜名字旁掛玩家已裝備的徽章（1～3 枚）。
		# 只掛自己那一列：別人是 NPC，沒有徽章資料。
		if is_player:
			for chip: Control in _badge_chips():
				line.add_child(chip)

		var cells_label := UIStyle.label("%d 格" % int(row.get("cells", 0)), 26, color)
		line.add_child(cells_label)

		_ranking_box.add_child(line)


## 已裝備徽章的小圓片（排行榜名字旁用，比主頁展示槽小一號）。
func _badge_chips() -> Array[Control]:
	var out: Array[Control] = []
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return out
	var equipped: Array = ach.get("equipped") as Array
	for raw: Variant in equipped:
		var def: Dictionary = ach.call("definition_of", str(raw)) as Dictionary
		var badge: Dictionary = def.get("badge", {}) as Dictionary
		if badge.is_empty():
			continue
		var panel := _chip(Color(str(badge.get("color", "#ffd166"))), str(badge.get("label", "★")))
		out.append(panel)
	return out


## 排行榜用的小徽章圓片。內距要留在 StyleBox 上，否則 20px 的字會被 36px
## 的圓形卡片切掉（實測字頭被裁掉）。
func _chip(color: Color, text: String) -> Control:
	var style := UIStyle.panel(color, 22)
	style.set_content_margin_all(7.0)
	var panel := UIStyle.panel_container(style)
	panel.custom_minimum_size = Vector2(0, 44)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var label := UIStyle.label(text, 22, UIStyle.TEXT_DARK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(label)
	return panel


func _refresh_buttons() -> void:
	if _territory == null or _action_btn == null:
		return

	if _selected.x < 0:
		_action_btn.text = "選擇要佔領或進攻的格子"
		_action_btn.disabled = true
		UIStyle.apply_button_style(_action_btn, UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, true)
		return

	if bool(_territory.call("is_owned", _selected.x, _selected.y)):
		_action_btn.text = "這塊已經是你的"
		_action_btn.disabled = true
		UIStyle.apply_button_style(_action_btn, UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, true)
		return

	# 基地 → 挑戰刷榮譽（成本越刷越貴、收益越刷越薄）
	if bool(_territory.call("is_base", _selected.x, _selected.y)):
		var runs := int(_territory.get("base_runs_today"))
		var cost := int(_territory.call("get_base_cost", runs))
		var gain := int(_territory.call("get_base_yield", runs, 1.0))
		_action_btn.text = "挑戰基地（%d 戰令 → 榮譽 +%d，今日第 %d 次）" % [cost, gain, runs + 1]
		_action_btn.disabled = false
		UIStyle.apply_button_style(_action_btn, UIStyle.CORAL, UIStyle.TEXT_DARK, true)
		return

	# 敵方格 → 進攻
	if bool(_territory.call("is_attackable", _selected.x, _selected.y)):
		var atk: Dictionary = _territory.call("can_attack", _selected.x, _selected.y) as Dictionary
		if not bool(atk.get("ok", false)):
			_action_btn.text = str(atk.get("reason", "無法進攻"))
			_action_btn.disabled = true
			UIStyle.apply_button_style(_action_btn, UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, true)
			return
		var chance := int(round(float(atk.get("chance", 0.0)) * 100.0))
		var rarity_text: String = {"common": "常見", "uncommon": "少見", "rare": "稀有", "palace": "宮殿"}.get(
			str(atk.get("rarity", "common")), "地盤"
		)
		_action_btn.text = "進攻%s（戰力 %d vs 野怪 %d，勝率 %d%%，1 戰令）" % [
			rarity_text, int(atk.get("power", 0)), int(atk.get("defense", 0)), chance
		]
		_action_btn.disabled = false
		UIStyle.apply_button_style(_action_btn, UIStyle.GOLD, UIStyle.TEXT_DARK, true)
		return

	var check: Dictionary = _territory.call("can_claim", _selected.x, _selected.y) as Dictionary
	if not bool(check.get("ok", false)):
		_action_btn.text = str(check.get("reason", "無法佔領"))
		_action_btn.disabled = true
		UIStyle.apply_button_style(_action_btn, UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, true)
		return

	var cost := int(check.get("cost", 0))
	var size_text := str(check.get("size", ""))
	_action_btn.text = "佔領 %s（金幣 %d）" % [size_text, cost]
	_action_btn.disabled = false
	UIStyle.apply_button_style(_action_btn, UIStyle.MINT, UIStyle.TEXT_DARK, true)


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_cell_pressed(x: int, y: int) -> void:
	_selected = Vector2i(x, y)
	_refresh_buttons()


func _on_action_pressed() -> void:
	if _territory == null or _selected.x < 0:
		return

	# 基地：不可佔領，但可以無限挑戰刷榮譽（同一天內遞減）。
	if bool(_territory.call("is_base", _selected.x, _selected.y)):
		var base_result: Dictionary = _territory.call("challenge_base", _selected.x, _selected.y) as Dictionary
		if not bool(base_result.get("ok", false)):
			toast(str(base_result.get("reason", "無法挑戰")))
			return
		toast("基地挑戰：花 %d 戰令，榮譽 +%d（今日第 %d 次；下次 %d 戰令 / +%d）" % [
			int(base_result.get("war_cost", 0)),
			int(base_result.get("honor", 0)),
			int(base_result.get("runs_today", 0)),
			int(base_result.get("next_cost", 0)),
			int(base_result.get("next_honor", 0)),
		])
		_refresh()
		return

	if bool(_territory.call("is_attackable", _selected.x, _selected.y)):
		var result: Dictionary = _territory.call("attack", _selected.x, _selected.y) as Dictionary
		if not bool(result.get("ok", false)):
			toast(str(result.get("reason", "無法進攻")))
			return
		if bool(result.get("won", false)):
			toast("進攻成功！取得領地，榮譽 +%d" % int(result.get("honor", 0)))
			_selected = Vector2i(-1, -1)
		else:
			toast("進攻失敗，榮譽 -%d" % absi(int(result.get("honor", 0))))
		_refresh()
		return

	var claimed: Dictionary = _territory.call("claim", _selected.x, _selected.y) as Dictionary
	if not bool(claimed.get("ok", false)):
		toast(str(claimed.get("reason", "無法佔領")))
		return
	toast("佔領成功（花費 %d 金幣）" % int(claimed.get("cost", 0)))
	_selected = Vector2i(-1, -1)
	_refresh()


func _on_collect_pressed() -> void:
	if _territory == null:
		return
	var result: Dictionary = _territory.call("collect_passive") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法收成")))
		return
	var gained: Dictionary = result.get("gained", {}) as Dictionary
	var parts: Array[String] = []
	for key: Variant in gained.keys():
		parts.append("%s +%d" % [ResourceNames.short(str(key)), int(gained[key])])
	toast("收成　" + "　".join(parts))


# ---------------------------------------------------------------------------

func _fmt_time(seconds: int) -> String:
	var s := maxi(0, seconds)
	var d := s / 86400
	var h := (s % 86400) / 3600
	var m := (s % 3600) / 60
	if d > 0:
		return "%d 天 %d 小時" % [d, h]
	if h > 0:
		return "%d 小時 %d 分" % [h, m]
	return "%d 分" % m


## 純展示容器（面板、盒狀排版、背景、圖片）不吃滑鼠按住事件，
## 讓拖曳與觸控滑動穿過它們到達捲動層；按鈕等互動元件維持原樣。
func _soften_mouse(node: Node) -> void:
	if node is Control and not (node is BaseButton) and not bool(node.get_meta("no_drag_scroll", false)):
		var c := node as Control
		if c is PanelContainer or c is BoxContainer or c is MarginContainer or c is ColorRect or c is TextureRect or c is CenterContainer:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in node.get_children():
		_soften_mouse(child)
