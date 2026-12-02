extends UIPage

## ============================================================================
## stage/page.gd — 冒險頁模組：關卡清單 + 戰力預覽 + 出戰
##
## 只呼叫 BattleSystem.fight_stage()，不自己算傷害或掉落。
## 戰鬥結果的動畫重播留給之後的 BattleView；這頁先做「結果摘要」。
## ============================================================================

var _stage: Node = null
var _battle: Node = null

var _hero_art: TextureRect = null
var _hero_placeholder: Label = null
var _hero_num: Label = null
var _hero_name: Label = null
var _hero_status: Label = null
var _hero_btn: Button = null
var _detail_box: VBoxContainer = null
var _selected_index: int = 0
var _busy: bool = false
var _energy_bar: ProgressBar = null
var _energy_label: Label = null
var _energy_hint: Label = null


func _build_body() -> void:
	_stage = get_node_or_null("/root/StageSystem")
	_battle = get_node_or_null("/root/BattleSystem")

	build_header()

	# 戰鬥體力：獨立顯示在頁面最上方（跟關卡詳情裡的入場金幣／礦石分開）。
	# 玩家點「出戰」最常卡在這，藏在詳情卡底部等於要往下捲才看得到。
	_build_energy_card()

	# 中央：當前關卡大圖示（點一下開左右滑動選關）。
	# 原本那條從 01 草原入口一路排到 10 史萊姆王座的長列表整個拿掉：
	# 十列吃掉整頁高度，還沒開始玩就先看到一堆「尚未解鎖」。
	content().add_child(_build_stage_hero())

	# 下：詳情 + 出戰
	var detail_card := UIStyle.card_container(UIStyle.CARD, 28)
	content().add_child(detail_card)

	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 12)
	detail_card.add_child(_detail_box)

	# 建好就先畫一次：不要等 on_page_shown。外框是預先建好所有頁面的，
	# 沒被切到的那一頁永遠收不到 on_page_shown，會變成一張空白詳情卡。
	_refresh()

	enable_scroll()


func on_page_shown() -> void:
	# 每次進冒險頁都定位到「目前該打的關卡」，避免停在已經打過的舊關。
	_sync_selection_to_progress()
	_refresh()


# ============================================================================
# 戰鬥體力
# ============================================================================

func _build_energy_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)

	row.add_child(UIStyle.label("戰鬥體力", 28, UIStyle.TEXT_LIGHT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_energy_label = UIStyle.label("", 32, UIStyle.MINT)
	row.add_child(_energy_label)

	_energy_bar = ProgressBar.new()
	_energy_bar.custom_minimum_size = Vector2(0, 26)
	_energy_bar.show_percentage = false
	_energy_bar.max_value = 1.0
	_energy_bar.value = 1.0
	_energy_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 13))
	_energy_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT, 13))
	box.add_child(_energy_bar)

	_energy_hint = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_energy_hint)


func _refresh_energy() -> void:
	if _battle == null or _energy_bar == null:
		return
	var cur := int(_battle.call("get_battle_energy"))
	var mx := int(_battle.call("get_battle_energy_max"))
	_energy_bar.max_value = float(mx)
	_energy_bar.value = float(cur)
	_energy_label.text = "%d / %d" % [cur, mx]
	_refresh_energy_hint()


func _refresh_energy_hint() -> void:
	if _battle == null or _energy_hint == null:
		return
	if int(_battle.call("get_battle_energy")) >= int(_battle.call("get_battle_energy_max")):
		_energy_hint.text = "已滿　·　每場消耗 1 點"
		return
	_energy_hint.text = "再等 %s 回 1 點（滿 8 小時回滿）" % UIStyle.fmt_clock(
		float(int(_battle.call("seconds_to_next_fight"))))


func _process(_delta: float) -> void:
	if _battle != null and _energy_hint != null:
		_refresh_energy_hint()


# ============================================================================
# 中央關卡大圖示
# ============================================================================

## 一個大方塊：關卡主題圖（有就用，沒有就畫編號佔位）＋編號／名稱／狀態。
## 點整塊開左右滑動選關，避免直屏一次列出十列。
func _build_stage_hero() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	var art_holder := Control.new()
	# 520 → 360 → 200 一路實測下修：直屏 1080×1920 上「出戰」一直被推到
	# 導覽列後面。200 才讓「體力卡＋關卡圖＋詳情表＋出戰／掃蕩」同屏。
	art_holder.custom_minimum_size = Vector2(0, 200)

	# 「選擇關卡」改成貼在編號列右側的小鍵，省下原本獨立一整列的 84 px。
	# 整張卡本來就可點，這顆只是給「看得見的入口」。
	art_holder.clip_contents = true
	box.add_child(art_holder)

	# 佔位：還沒給關卡圖時畫「02」大字，一眼知道是哪一關。
	_hero_placeholder = UIStyle.title("", 140, Color(1, 1, 1, 0.16))
	_hero_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hero_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	art_holder.add_child(_hero_placeholder)

	_hero_art = TextureRect.new()
	_hero_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hero_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hero_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_hero_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_holder.add_child(_hero_art)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	box.add_child(head)
	_hero_num = UIStyle.title("", 56, UIStyle.MINT)
	head.add_child(_hero_num)
	_hero_name = UIStyle.title("", 44, UIStyle.TEXT_LIGHT)
	_hero_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_hero_name)

	_hero_btn = UIStyle.button("選關", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_hero_btn.custom_minimum_size = Vector2(120, 64)
	_hero_btn.pressed.connect(_open_picker)
	head.add_child(_hero_btn)

	_hero_status = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	box.add_child(_hero_status)


	# 整張卡都可點（按鈕以外的空白也算），手感比較好。
	var catcher := Button.new()
	catcher.flat = true
	catcher.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_PASS
	catcher.pressed.connect(_open_picker)
	card.add_child(catcher)

	return card


func _refresh() -> void:
	_refresh_energy()
	_refresh_hero()
	_refresh_detail()


func _refresh_hero() -> void:
	if _stage == null or _hero_name == null:
		return
	var index := _selected_index
	var stage_data: Dictionary = _stage.call("get_stage_by_index", index) as Dictionary
	var unlocked := bool(_stage.call("is_stage_unlocked", index))
	var cleared_through: int = int(_stage.get("highest_cleared"))

	_hero_num.text = "%02d" % (index + 1)
	_hero_name.text = str(stage_data.get("name", "未命名"))
	_hero_placeholder.text = "%02d" % (index + 1)

	if not unlocked:
		_hero_status.text = "尚未解鎖"
		_hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	elif index <= cleared_through:
		_hero_status.text = "已通關　·　可掃蕩"
		_hero_status.add_theme_color_override("font_color", UIStyle.MINT)
	else:
		_hero_status.text = "可挑戰"
		_hero_status.add_theme_color_override("font_color", UIStyle.GOLD)

	# 關卡圖走 assets/stages/<id>.png，沒有就留編號佔位（正常情況，不是錯誤）。
	var tex := _stage_texture(str(stage_data.get("id", "")))
	_hero_art.texture = tex
	_hero_art.visible = tex != null


## 關卡主題圖：assets/stages/<stage_id>.png → .svg → .webp。
## 用 id（stage_02_forest）而不是編號，新增關卡不必改程式。
func _stage_texture(stage_id: String) -> Texture2D:
	if stage_id.is_empty():
		return null
	for ext: String in ["png", "svg", "webp", "jpg"]:
		var path := "res://assets/stages/%s.%s" % [stage_id, ext]
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				return res as Texture2D
	return null


func _open_picker() -> void:
	if _stage == null:
		return
	var modal := StagePickerModal.new()
	modal.setup(_stage, _selected_index)
	modal.picked.connect(_on_picker_picked)
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var scene := get_tree().current_scene
		if scene != null:
			scene.add_child(modal)


func _on_picker_picked(index: int) -> void:
	_selected_index = index
	_refresh()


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
	# 體力不足也是在「不能打」的一種：按鈕直接寫出來，玩家不必先按了才知道。
	if can_go and _battle != null and not bool(_battle.call("has_battle_energy")):
		can_go = false
		can = {"ok": false, "reason": "戰鬥體力不足"}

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

	# 掃蕩中途戰敗：自動退回上一關並停止。手動挑戰失敗則停在原關（見 _show_result），
	# 因為手動的人正在「調整數值重試」，把他踢回上一關只會更煩。
	if bool(summary.get("lost", false)) and _selected_index > 0:
		_selected_index -= 1
		toast("掃蕩第 %d 場戰敗，已退回第 %02d 關" % [runs, _selected_index + 1])
		_refresh()
		return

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
