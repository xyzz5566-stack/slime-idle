extends UIPage

## ============================================================================
## stage/page.gd — 冒險頁模組：關卡清單 + 戰力預覽 + 出戰
##
## 只呼叫 BattleSystem.fight_stage()，不自己算傷害或掉落。
## 戰鬥結果的動畫重播留給之後的 BattleView；這頁先做「結果摘要」。
## ============================================================================

var _stage: Node = null
var _battle: Node = null

var _list_box: VBoxContainer = null
var _detail_box: VBoxContainer = null
var _selected_index: int = 0
var _busy: bool = false


func _build_body() -> void:
	_stage = get_node_or_null("/root/StageSystem")
	_battle = get_node_or_null("/root/BattleSystem")

	build_header()
	add_below_header(ResourceBar.new())

	# 上：關卡清單（可捲動）
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 520)
	content().add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 14)
	scroll.add_child(_list_box)

	# 下：詳情 + 出戰
	var detail_card := UIStyle.card_container(UIStyle.CARD, 28)
	content().add_child(detail_card)

	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 12)
	detail_card.add_child(_detail_box)


func on_page_shown() -> void:
	# 每次進冒險頁都定位到「目前該打的關卡」，避免停在已經打過的舊關。
	_sync_selection_to_progress()
	_refresh()


# ============================================================================
# 清單
# ============================================================================

func _refresh() -> void:
	_refresh_list()
	_refresh_detail()


func _refresh_list() -> void:
	for child in _list_box.get_children():
		child.queue_free()

	if _stage == null:
		_list_box.add_child(UIStyle.label("StageSystem 未就緒", 30, UIStyle.CORAL))
		return

	var count := int(_stage.call("get_stage_count"))
	if count == 0:
		_list_box.add_child(UIStyle.label("目前沒有關卡資料", 30, UIStyle.TEXT_MUTED))
		return

	for index in range(count):
		_list_box.add_child(_build_row(index))


func _build_row(index: int) -> Control:
	var stage_data: Dictionary = _stage.call("get_stage_by_index", index) as Dictionary
	var unlocked := bool(_stage.call("is_stage_unlocked", index))
	var cleared_through: int = int(_stage.get("highest_cleared"))
	var is_current := index == int(_stage.get("current_stage_index"))

	var bg := UIStyle.BG_PANEL if unlocked else UIStyle.LOCKED
	if index == _selected_index and unlocked:
		bg = UIStyle.BG_PANEL_HI
	var btn := UIStyle.button("", bg, UIStyle.TEXT_LIGHT, 30)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 128)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 28
	row.offset_right = -28
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	# 左：編號
	var num := UIStyle.label("%02d" % (index + 1), 40,
		UIStyle.MINT if is_current else (UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED))
	num.custom_minimum_size = Vector2(80, 0)
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(num)

	# 中：名稱 + 狀態
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 4)
	row.add_child(mid)

	mid.add_child(UIStyle.label(
		str(stage_data.get("name", "未命名")), 34,
		UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED))

	var status := ""
	if not unlocked:
		status = "尚未解鎖"
	elif index <= cleared_through:
		status = "已通關"
	else:
		status = "可挑戰"
	mid.add_child(UIStyle.label(status, 24,
		UIStyle.MINT if (unlocked and index > cleared_through) else UIStyle.TEXT_MUTED))

	# 右：時限
	var limit := float(stage_data.get("clear_seconds", 60.0))
	var time_label := UIStyle.label("%d 秒" % int(limit), 28, UIStyle.TEXT_MUTED)
	time_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(time_label)

	btn.pressed.connect(_on_row_pressed.bind(index))
	return btn


func _on_row_pressed(index: int) -> void:
	_selected_index = index
	_refresh_detail()


# ============================================================================
# 詳情
# ============================================================================

func _refresh_detail() -> void:
	for child in _detail_box.get_children():
		child.queue_free()

	if _stage == null or _battle == null:
		return

	if int(_stage.call("get_stage_count")) <= 0:
		_detail_box.add_child(UIStyle.label("請選擇關卡", 30, UIStyle.TEXT_MUTED))
		return

	var stage_data: Dictionary = _stage.call("get_stage_by_index", _selected_index) as Dictionary
	var stage_id := str(stage_data.get("id", ""))
	if stage_id.is_empty():
		_detail_box.add_child(UIStyle.label("請選擇關卡", 30, UIStyle.TEXT_MUTED))
		return

	var preview: Dictionary = _battle.call("preview_battle", stage_id) as Dictionary
	var ok_preview := bool(preview.get("ok", false))

	# 標題列（顯示關卡名稱給玩家看，不直接露技術 id）
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	_detail_box.add_child(header)

	var title := UIStyle.label(
		"%02d　%s" % [_selected_index + 1, str(stage_data.get("name", stage_id))],
		32, UIStyle.TEXT_DARK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	if ok_preview:
		var clearable := bool(preview.get("likely_clearable", false))
		var will_survive := bool(preview.get("will_survive", true))
		var tag_text := "預估可通關"
		var tag_color := UIStyle.MINT_DARK
		if not will_survive:
			tag_text = "會被擊倒"
			tag_color = UIStyle.CORAL
		elif not clearable:
			tag_text = "時間可能不足"
			tag_color = UIStyle.CORAL
		header.add_child(UIStyle.label(tag_text, 26, tag_color))

	if not ok_preview:
		_detail_box.add_child(UIStyle.label(str(preview.get("reason", "無法預覽")), 28, UIStyle.CORAL))
		return

	_detail_box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	# 數據列
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 24)
	_detail_box.add_child(stats_row)

	stats_row.add_child(_stat_cell("敵人", "%d 隻" % int(preview.get("enemy_count", 0))))
	stats_row.add_child(_stat_cell("總血量", UIStyle.fmt_num(int(preview.get("total_enemy_hp", 0)))))
	stats_row.add_child(_stat_cell("我方 DPS", "%.0f" % float(preview.get("dps", 0.0))))
	stats_row.add_child(_stat_cell("預估耗時", "%.1fs" % float(preview.get("estimated_clear_seconds", 0.0))))

	# 玩家最在意的其實是「我會不會死」，這格直接把它寫出來。
	var max_hp := float(preview.get("player_max_hp", 0.0))
	var taken := float(preview.get("estimated_damage_taken", 0.0))
	var hp_left := maxf(0.0, max_hp - taken)
	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 24)
	_detail_box.add_child(hp_row)
	hp_row.add_child(_stat_cell("我方生命", "%.0f" % max_hp))
	hp_row.add_child(_stat_cell("預期受傷", "%.0f" % taken))
	hp_row.add_child(_stat_cell("預期剩餘", "%.0f" % hp_left,
		UIStyle.MINT_DARK if hp_left > 0.0 else UIStyle.CORAL))

	_detail_box.add_child(UIStyle.spacer(6))

	# 出戰按鈕
	var can := _stage.call("can_challenge", stage_id) as Dictionary
	var can_go := bool(can.get("ok", false))

	# 預覽說「會被擊倒」時不要用一樣自信的綠色出戰鍵，
	# 改成警示色＋「仍要出戰」，讓玩家知道這是一場硬仗。
	var risky := ok_preview and not bool(preview.get("will_survive", true))
	var fight_text := "無法挑戰"
	var fight_bg := UIStyle.LOCKED
	var fight_fg := UIStyle.TEXT_MUTED
	if can_go:
		fight_text = "仍要出戰" if risky else "出戰"
		fight_bg = UIStyle.CORAL if risky else UIStyle.MINT
		fight_fg = UIStyle.TEXT_DARK
	else:
		fight_text = str(can.get("reason", "無法挑戰"))

	var fight_btn := UIStyle.button(fight_text, fight_bg, fight_fg, 36)
	fight_btn.disabled = not can_go or _busy
	fight_btn.pressed.connect(_on_fight_pressed.bind(stage_id))
	_detail_box.add_child(fight_btn)

	var grind_btn := UIStyle.button("連續掃蕩 ×5", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 30)
	# 每日出戰鎖：先手動打一場，今天才開放掃蕩。
	var grind_gate: Dictionary = _stage.call("can_grind") as Dictionary
	var can_grind := bool(grind_gate.get("ok", false))
	if not can_grind:
		grind_btn.text = "掃蕩鎖定　·　今日先出戰一場"
		grind_btn.disabled = true
		# 保留底色：灰底配灰字在深色背景上幾乎看不見，玩家會以為按鈕壞了。
		UIStyle.apply_button_style(grind_btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, true)
	else:
		grind_btn.disabled = not can_go or _busy
	grind_btn.pressed.connect(_on_grind_pressed.bind(stage_id))
	_detail_box.add_child(grind_btn)


func _stat_cell(title_text: String, value_text: String, value_color: Color = UIStyle.TEXT_DARK) -> Control:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 2)

	var title := UIStyle.label(title_text, 22, UIStyle.TEXT_MUTED)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(title)

	var value := UIStyle.label(value_text, 30, value_color)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(value)

	return cell


# ============================================================================
# 出戰
# ============================================================================

func _on_fight_pressed(stage_id: String) -> void:
	if _busy:
		return
	_busy = true

	var result: Dictionary = _battle.call("fight_stage", stage_id, {}) as Dictionary
	_busy = false

	_show_result(result)
	_sync_selection_to_progress()
	_refresh()


## 進度前進後把詳情卡帶到新解鎖的關卡。
## 否則通關第 1 關、第 2 關解鎖了，詳情卡還停在 01，玩家會以為沒生效。
func _sync_selection_to_progress() -> void:
	if _stage == null:
		return
	var current := int(_stage.get("current_stage_index"))
	if current > _selected_index:
		_selected_index = current


func _on_grind_pressed(stage_id: String) -> void:
	if _busy:
		return
	_busy = true

	var summary: Dictionary = _battle.call("grind_stage", stage_id, 5) as Dictionary
	_busy = false

	if not bool(summary.get("ok", true)):
		toast(str(summary.get("reason", "掃蕩失敗")))
		_refresh()
		return

	var runs := int(summary.get("runs", 0))
	var wins := int(summary.get("wins", 0))
	var drops: Dictionary = summary.get("total_drops", {})
	toast("掃蕩 %d 場，勝 %d 場%s" % [runs, wins, _drops_summary(drops)])
	_sync_selection_to_progress()
	_refresh()


func _show_result(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "戰鬥失敗")))
		return

	var battle: Dictionary = result.get("battle", {})
	var won := bool(battle.get("victory", false))
	var elapsed := float(battle.get("duration", 0.0))
	var hp_left := float(battle.get("player_hp", 0.0))
	var max_hp := float(battle.get("player_max_hp", 0.0))

	if not won:
		var reason := str(battle.get("reason", "timeout"))
		var why := "時間耗盡" if reason == "timeout" else "史萊姆倒下了"
		var lines: Array = [
			"失敗原因：%s" % why,
			"剩餘生命：%d / %d" % [int(hp_left), int(max_hp)],
		]
		if reason == "timeout":
			lines.append("建議：先烹煮食物提升攻擊力再回來。")
		else:
			lines.append("建議：先提升生命或攻擊，再挑戰。")
		# 輸了最常見的下一步是「去煮東西變強」，直接給一顆鍵。
		battle_result(
			"%s 挑戰失敗" % _stage_name(result), lines, "lose",
			"去烹飪", func() -> void: goto("cook")
		)
		return

	var drops: Dictionary = result.get("drops", {})
	var prefix := "首次通關！" if bool(result.get("first_clear", false)) else "勝利！"
	var win_lines: Array = [
		"耗時：%.1f 秒" % elapsed,
		"剩餘生命：%d / %d" % [int(hp_left), int(max_hp)],
		"獲得：%s" % _drops_summary(drops),
	]
	# 首通後「下一關」已經解鎖：直接給一顆鍵，別讓玩家自己回列表找。
	var next_index := _selected_index + 1
	var has_next := bool(result.get("first_clear", false)) \
		and _stage != null and next_index < int(_stage.call("get_stage_count")) \
		and bool(_stage.call("is_stage_unlocked", next_index))

	var next_label := ""
	var next_action := Callable()
	if has_next:
		next_label = "前往第 %02d 關" % (next_index + 1)
		next_action = func() -> void:
			_selected_index = next_index
			_refresh()

	battle_result("%s %s" % [_stage_name(result), prefix], win_lines, "win",
		next_label, next_action)


func _stage_name(result: Dictionary) -> String:
	var stage_id := str(result.get("stage_id", ""))
	if stage_id.is_empty() or _stage == null:
		return "關卡"
	var data: Dictionary = _stage.call("get_stage_by_id", stage_id) as Dictionary
	return str(data.get("name", stage_id))


func _drops_summary(drops: Dictionary) -> String:
	if drops.is_empty():
		return ""

	var parts: Array[String] = []
	for key: String in drops.keys():
		var amount := int(drops[key])
		if amount <= 0:
			continue
		parts.append("%s +%s" % [resource_name(key), UIStyle.fmt_num(amount)])

	return "" if parts.is_empty() else "  " + ", ".join(parts)
