extends RefCounted

## 關卡頁的畫面組裝與刷新（純版面，不含流程決策）。

var page = null


func setup(host) -> void:
	page = host


func num(value: float) -> String:
	if absf(value) >= 1000.0:
		return UIStyle.fmt_num(int(round(value)))
	return "%.0f" % value


func stat_cell(title_text: String, value_text: String, value_color: Color = UIStyle.TEXT_LIGHT) -> Control:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 2)

	var title := UIStyle.label(title_text, 20, UIStyle.TEXT_MUTED)
	cell.add_child(title)

	var value := UIStyle.label(value_text, 26, value_color)
	cell.add_child(value)

	return cell


func build_energy_card() -> void:
	var host = page
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	host.content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)

	row.add_child(UIStyle.label("戰鬥體力", 28, UIStyle.TEXT_LIGHT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	host._energy_label = UIStyle.label("", 32, UIStyle.MINT)
	row.add_child(host._energy_label)
	host._energy_countdown = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	host._energy_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(host._energy_countdown)
	host._energy_bar = ProgressBar.new()
	host._energy_bar.custom_minimum_size = Vector2(0, 22)
	host._energy_bar.show_percentage = false
	host._energy_bar.max_value = 1.0
	host._energy_bar.value = 1.0
	host._energy_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 13))
	host._energy_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT, 13))
	box.add_child(host._energy_bar)

	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 12)
	box.add_child(hint_row)
	host._energy_hint = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	host._energy_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_row.add_child(host._energy_hint)
	host._bonus_hint = UIStyle.label("", 20, UIStyle.GOLD)
	host._bonus_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host._bonus_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_row.add_child(host._bonus_hint)


func build_weekly_boss_card() -> void:
	var host = page
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	host.content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var head := Button.new()
	head.text = "每週 BOSS ▸"
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.add_theme_font_override("font", UIStyle.get_bold_font())
	head.add_theme_font_size_override("font_size", 30)
	head.add_theme_color_override("font_color", UIStyle.GOLD)
	head.flat = true
	head.pressed.connect(toggle_weekly_boss)
	box.add_child(head)

	host._wb_box = VBoxContainer.new()
	host._wb_box.add_theme_constant_override("separation", 8)
	host._wb_box.visible = host._wb_open
	box.add_child(host._wb_box)
	refresh_weekly_boss()


func toggle_weekly_boss() -> void:
	var host = page
	host._wb_open = not host._wb_open
	if host._wb_box != null:
		host._wb_box.visible = host._wb_open
	refresh_weekly_boss()


func refresh_weekly_boss() -> void:
	var host = page
	if host._wb_box == null:
		return
	for child in host._wb_box.get_children():
		host._wb_box.remove_child(child)
		child.queue_free()
	if not host._wb_open or host._battle == null:
		return

	var state: Dictionary = host._battle.call("get_weekly_boss_state") as Dictionary
	var reset_secs := int(state.get("seconds_to_reset", 0))
	host._wb_box.add_child(UIStyle.label(
		"單次最高 %s · 本週累計 %s · 剩 %s 重置" % [
			UIStyle.fmt_num(int(state.get("best_damage", 0))),
			UIStyle.fmt_num(int(state.get("total_damage", 0))),
			UIStyle.fmt_clock(float(reset_secs)),
		], 22, UIStyle.TEXT_MUTED))

	var try_btn := UIStyle.button("試打 %d 秒（免費）" % int(state.get("duration", 30)),
		UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	try_btn.custom_minimum_size = Vector2(0, 64)
	try_btn.pressed.connect(on_weekly_boss_try)
	host._wb_box.add_child(try_btn)

	var tiers: Array = state.get("tiers", [])
	for item: Variant in tiers:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var tier: Dictionary = item
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		host._wb_box.add_child(row)

		var reached := bool(tier.get("reached", false))
		var info := UIStyle.label("%s %s" % [
			UIStyle.fmt_num(int(tier.get("damage", 0))),
			str(tier.get("label", "")),
		], 22, UIStyle.MINT if reached else UIStyle.TEXT_MUTED)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(info)

		var btn := UIStyle.button("", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
		btn.custom_minimum_size = Vector2(150, 56)
		if bool(tier.get("claimed", false)):
			btn.text = "已領取"
			btn.disabled = true
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, true)
		elif bool(tier.get("claimable", false)):
			btn.text = "領取"
			btn.pressed.connect(on_weekly_boss_claim.bind(str(tier.get("id", ""))))
		else:
			btn.text = "未達成"
			btn.disabled = true
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, true)
		row.add_child(btn)


func on_weekly_boss_try() -> void:
	var host = page
	if host._battle == null:
		return
	var result: Dictionary = host._battle.call("run_weekly_boss") as Dictionary
	if not bool(result.get("ok", false)):
		host.toast(str(result.get("reason", "無法試打")))
		return
	var shell: Node = host.shell_for_float()
	if shell != null:
		FloatingText.spawn_center_top(shell,
			"木樁傷害 %s（最高 %s）" % [
				UIStyle.fmt_num(int(result.get("damage", 0))),
				UIStyle.fmt_num(int(result.get("best_damage", 0))),
			], UIStyle.GOLD)
	refresh_weekly_boss()


func on_weekly_boss_claim(tier_id: String) -> void:
	var host = page
	if host._battle == null:
		return
	var result: Dictionary = host._battle.call("claim_weekly_boss_tier", tier_id) as Dictionary
	if not bool(result.get("ok", false)):
		host.toast(str(result.get("reason", "無法領取")))
		return
	var granted: Dictionary = result.get("rewards", {})
	var parts: Array[String] = []
	for key: Variant in granted.keys():
		parts.append("%s +%d" % [host.resource_name(str(key)), int(granted[key])])
	host.toast("已領取：" + "、".join(parts))
	refresh_weekly_boss()


func build_top_block() -> Control:
	var host = page
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)

	var hero := build_stage_hero()
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hero)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(430, 0)
	right.add_theme_constant_override("separation", 10)
	row.add_child(right)

	var detail_card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	detail_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(detail_card)

	host._detail_box = VBoxContainer.new()
	host._detail_box.add_theme_constant_override("separation", 6)
	detail_card.add_child(host._detail_box)
	return row


func build_actions_box() -> void:
	var host = page
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	host.content().add_child(card)
	host._action_box = VBoxContainer.new()
	host._action_box.add_theme_constant_override("separation", 14)
	card.add_child(host._action_box)

	var bottom_gap := Control.new()
	bottom_gap.custom_minimum_size = Vector2(0, 112)
	bottom_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.content().add_child(bottom_gap)


func build_carousel_card() -> Control:
	var host = page
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	host._carousel = load("res://scripts/ui/modules/home/BattleCarousel.gd").new()
	host._carousel.custom_minimum_size = Vector2(0, 260)
	host._carousel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(host._carousel)
	return card


func refresh_carousel() -> void:
	var host = page
	if host._carousel == null or host._stage == null or host._battle == null:
		return
	var stage_data: Dictionary = host._stage.call("get_stage_by_index", host._selected_index) as Dictionary
	var pool: Array = stage_data.get("enemy_pool", [])
	var table: Dictionary = host._battle.get("enemies") as Dictionary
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
	if not list.is_empty():
		host._carousel.call("set_opponents", list)


func refresh_energy() -> void:
	var host = page
	if host._battle == null or host._energy_bar == null:
		return
	var cur := int(host._battle.call("get_battle_energy"))
	var mx := int(host._battle.call("get_battle_energy_max"))
	host._energy_bar.max_value = float(mx)
	host._energy_bar.value = float(cur)
	host._energy_label.text = "%d / %d" % [cur, mx]
	refresh_energy_countdown()
	refresh_energy_hint()
	refresh_bonus_hint()


func refresh_energy_countdown() -> void:
	var host = page
	if host._battle == null or host._energy_countdown == null:
		return
	var cur := int(host._battle.call("get_battle_energy"))
	var mx := int(host._battle.call("get_battle_energy_max"))
	if cur >= mx:
		host._energy_countdown.text = "已回滿"
		host._energy_countdown.add_theme_color_override("font_color", UIStyle.MINT)
		return
	var secs := int(host._battle.call("seconds_to_full_energy"))
	host._energy_countdown.text = "距回滿 %s" % fmt_hms(secs)
	host._energy_countdown.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func fmt_hms(total: int) -> String:
	var secs := maxi(0, total)
	return "%02d:%02d:%02d" % [secs / 3600, (secs % 3600) / 60, secs % 60]


func refresh_bonus_hint() -> void:
	var host = page
	if host._bonus_hint == null or host._stage == null:
		return
	var left := int(host._stage.call("daily_bonus_left"))
	if left > 0:
		host._bonus_hint.text = "首勝加成 +50%% 剩 %d 次" % left
		host._bonus_hint.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		host._bonus_hint.text = "今日加成已用完"
		host._bonus_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func refresh_energy_hint() -> void:
	var host = page
	if host._battle == null or host._energy_hint == null:
		return
	if int(host._battle.call("get_battle_energy")) >= int(host._battle.call("get_battle_energy_max")):
		host._energy_hint.text = "已滿 · 每場消耗 1 點"
		return
	var secs := int(host._battle.call("seconds_to_energy_point"))
	host._energy_hint.text = "下 1 點體力 %s" % UIStyle.fmt_clock(float(secs))


func build_stage_hero() -> Control:
	var host = page
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 14)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var art_holder := Control.new()
	art_holder.custom_minimum_size = Vector2(0, 210)
	art_holder.clip_contents = true
	box.add_child(art_holder)

	host._hero_placeholder = UIStyle.title("", 120, Color(1, 1, 1, 0.16))
	host._hero_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host._hero_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	host._hero_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	art_holder.add_child(host._hero_placeholder)

	host._hero_art = TextureRect.new()
	host._hero_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host._hero_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	host._hero_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	host._hero_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_holder.add_child(host._hero_art)

	# 左側「01草原」入口：整顆標題列就是開關，點一下展開選關／總覽。
	var head_btn := Button.new()
	head_btn.flat = true
	head_btn.focus_mode = Control.FOCUS_NONE
	head_btn.custom_minimum_size = Vector2(0, 72)
	head_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	head_btn.pressed.connect(toggle_stage_menu)
	box.add_child(head_btn)

	var head := HBoxContainer.new()
	head.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_btn.add_child(head)
	host._hero_num = UIStyle.title("", 44, UIStyle.MINT)
	host._hero_num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host._hero_num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(host._hero_num)
	host._hero_name = UIStyle.title("", 38, UIStyle.TEXT_LIGHT)
	host._hero_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host._hero_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	host._hero_name.clip_text = false
	host._hero_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host._hero_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(host._hero_name)
	host._stage_menu_arrow = UIStyle.title("▾", 32, UIStyle.TEXT_MUTED)
	host._stage_menu_arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	host._stage_menu_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(host._stage_menu_arrow)

	host._hero_status = UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	box.add_child(host._hero_status)
	box.add_child(host._drop_bar.build())

	host._stage_menu = VBoxContainer.new()
	host._stage_menu.add_theme_constant_override("separation", 10)
	host._stage_menu.visible = host._stage_menu_open
	box.add_child(host._stage_menu)
	build_stage_menu()

	var catcher := Button.new()
	catcher.flat = true
	catcher.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.pressed.connect(toggle_stage_menu)
	art_holder.add_child(catcher)

	return card


## 「01草原」展開區：關卡切換（上一關／下一關）與總覽（黃色）都收在這裡。
func build_stage_menu() -> void:
	var host = page
	if host._stage_menu == null:
		return

	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 8)
	host._stage_menu.add_child(nav)

	host._menu_prev = UIStyle.button("上一關", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	host._menu_prev.custom_minimum_size = Vector2(0, 56)
	host._menu_prev.clip_text = false
	host._menu_prev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host._menu_prev.pressed.connect(host._on_prev_stage_pressed)
	nav.add_child(host._menu_prev)

	host._menu_overview = UIStyle.button("總覽", UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
	host._menu_overview.custom_minimum_size = Vector2(0, 56)
	host._menu_overview.clip_text = false
	host._menu_overview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host._menu_overview.pressed.connect(host._open_picker)
	nav.add_child(host._menu_overview)

	host._menu_next = UIStyle.button("下一關", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	host._menu_next.custom_minimum_size = Vector2(0, 56)
	host._menu_next.clip_text = false
	host._menu_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host._menu_next.pressed.connect(host._on_next_stage_pressed)
	nav.add_child(host._menu_next)

	refresh_stage_menu()


func toggle_stage_menu() -> void:
	var host = page
	host._stage_menu_open = not host._stage_menu_open
	if host._stage_menu != null:
		host._stage_menu.visible = host._stage_menu_open
	if host._stage_menu_arrow != null:
		host._stage_menu_arrow.text = "▴" if host._stage_menu_open else "▾"
	refresh_stage_menu()


func refresh_stage_menu() -> void:
	var host = page
	if host._menu_prev == null or host._menu_overview == null or host._menu_next == null:
		return
	if host._stage == null:
		return
	host._menu_overview.text = "第 %02d 關 總覽" % (int(host._selected_index) + 1)
	var next_index := int(host._stage.call("get_adjacent_main_stage_index", host._selected_index, 1))
	var prev_index := int(host._stage.call("get_adjacent_main_stage_index", host._selected_index, -1))
	var next_unlocked := next_index >= 0 \
		and bool(host._stage.call("is_stage_unlocked", next_index))
	host._menu_prev.disabled = prev_index < 0 or host._busy
	host._menu_next.disabled = not next_unlocked or host._busy
	host._menu_overview.disabled = host._busy


func refresh_hero() -> void:
	var host = page
	if host._stage == null or host._hero_name == null:
		return
	var index: int = int(host._selected_index)
	var stage_data: Dictionary = host._stage.call("get_stage_by_index", index) as Dictionary
	var unlocked := bool(host._stage.call("is_stage_unlocked", index))
	var cleared_through: int = int(host._stage.get("highest_cleared"))

	host._hero_num.text = "%02d" % (index + 1)
	host._hero_name.text = str(stage_data.get("name", "未命名"))
	host._hero_placeholder.text = "%02d" % (index + 1)

	var gate: Dictionary = host._challenge_gate(index)
	if not unlocked:
		host._hero_status.text = "尚未解鎖"
		host._hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	elif index <= cleared_through:
		if host._has_battle_stamina():
			host._hero_status.text = "已通關 · 可掃蕩"
			host._hero_status.add_theme_color_override("font_color", UIStyle.MINT)
		else:
			host._hero_status.text = "已通關 · 體力不足"
			host._hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	elif bool(gate.get("ok", false)):
		host._hero_status.text = "可挑戰"
		host._hero_status.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		host._hero_status.text = str(gate.get("reason", "無法挑戰"))
		host._hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)

	var tex := stage_texture(str(stage_data.get("id", "")))
	host._hero_art.texture = tex
	host._hero_art.visible = tex != null


func stage_texture(stage_id: String) -> Texture2D:
	if stage_id.is_empty():
		return null
	for ext: String in ["png", "webp", "jpg", "svg"]:
		var path := "res://assets/stages/%s.%s" % [stage_id, ext]
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				return res as Texture2D
	return null


func refresh_detail() -> void:
	var host = page
	for child in host._detail_box.get_children():
		child.queue_free()

	if host._stage == null or host._battle == null:
		return

	if int(host._stage.call("get_stage_count")) <= 0:
		host._detail_box.add_child(UIStyle.label("請選擇關卡", 24, UIStyle.TEXT_MUTED))
		return

	var stage_data: Dictionary = host._stage.call("get_stage_by_index", host._selected_index) as Dictionary
	var stage_id := str(stage_data.get("id", ""))
	if stage_id.is_empty():
		host._detail_box.add_child(UIStyle.label("請選擇關卡", 24, UIStyle.TEXT_MUTED))
		return

	var preview: Dictionary = host._battle.call("preview_battle", stage_id) as Dictionary
	var ok_preview := bool(preview.get("ok", false))

	if not host._sweep_fallback.is_empty():
		host._detail_box.add_child(host._sweep.build_fallback_banner(host._sweep_fallback))

	var title := UIStyle.label("戰況", 24, UIStyle.TEXT_MUTED)
	host._detail_box.add_child(title)

	if ok_preview:
		var clearable := bool(preview.get("likely_clearable", false))
		var will_survive := bool(preview.get("will_survive", true))
		var tag_text := "預估可通關"
		var tag_color := UIStyle.MINT
		if not will_survive:
			tag_text = "會被擊倒"
			tag_color = UIStyle.CORAL
		elif not clearable:
			tag_text = "時間可能不足"
			tag_color = UIStyle.CORAL
		var tag := UIStyle.title(tag_text, 30, tag_color)
		tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		host._detail_box.add_child(tag)

	if not ok_preview:
		var why := UIStyle.label(str(preview.get("reason", "無法預覽")), 22, UIStyle.CORAL)
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		host._detail_box.add_child(why)
		return

	host._detail_box.add_child(UIStyle.hsep(2, Color(1, 1, 1, 0.10)))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	host._detail_box.add_child(grid)

	grid.add_child(stat_cell("敵人", "%d 隻" % int(preview.get("enemy_count", 0))))
	grid.add_child(stat_cell("總血量", num(float(preview.get("total_enemy_hp", 0)))))
	grid.add_child(stat_cell("我方 DPS", num(float(preview.get("dps", 0.0)))))
	grid.add_child(stat_cell("預估耗時", "%.1fs" % float(preview.get("estimated_clear_seconds", 0.0))))

	var max_hp := float(preview.get("player_max_hp", 0.0))
	var taken := float(preview.get("estimated_damage_taken", 0.0))
	var hp_left := maxf(0.0, max_hp - taken)
	grid.add_child(stat_cell("生命 / 受傷", "%s / %s" % [num(max_hp), num(taken)], UIStyle.TEXT_LIGHT))
	grid.add_child(stat_cell("預估剩餘", num(hp_left),
		UIStyle.MINT if hp_left > 0.0 else UIStyle.CORAL))

	refresh_actions(stage_id, preview, ok_preview)


func refresh_actions(stage_id: String, preview: Dictionary, ok_preview: bool) -> void:
	var host = page
	if host._action_box == null:
		return
	for child in host._action_box.get_children():
		child.queue_free()

	var gate: Dictionary = host._challenge_gate(host._selected_index)
	var can_go := bool(gate.get("ok", false))
	var free_stage: bool = host.stage_ignores_stamina(stage_id)

	# 關卡切換與總覽已收進左側「01草原」展開區，這裡只留出戰／掃蕩。
	refresh_stage_menu()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	host._action_box.add_child(row)

	var risky := ok_preview and not bool(preview.get("will_survive", true))
	var fight_text := "出戰"
	var fight_bg := Color("#10B981")
	var fight_fg := UIStyle.TEXT_DARK
	if not free_stage and not host._has_battle_stamina():
		fight_text = "體力不足"
		fight_bg = UIStyle.LOCKED
		fight_fg = UIStyle.TEXT_MUTED
	elif not can_go:
		fight_text = "無法出戰"
		fight_bg = UIStyle.LOCKED
		fight_fg = UIStyle.TEXT_MUTED
	elif risky:
		fight_text = "仍要出戰"

	var fight_btn := UIStyle.button(fight_text, fight_bg, fight_fg, 30)
	fight_btn.custom_minimum_size = Vector2(196, 54)
	fight_btn.clip_text = false
	fight_btn.disabled = not can_go or host._busy
	fight_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fight_btn.pressed.connect(host._on_manual_battle_pressed.bind(stage_id))
	row.add_child(fight_btn)

	var grind_gate: Dictionary = host._stage.call("can_grind", stage_id) as Dictionary
	var can_grind := bool(grind_gate.get("ok", false))
	var stamina: bool = host._has_battle_stamina()
	host._sweep_runs = host._sweep.runs_available()
	var sweep_cost := maxi(1, host._sweep_runs * host._sweep.fight_energy_cost())
	var grind_btn: Button
	if can_grind and stamina:
		grind_btn = UIStyle.button("掃蕩 (-%d 體)" % sweep_cost, UIStyle.GOLD, UIStyle.TEXT_DARK, 30)
		grind_btn.disabled = host._busy
	elif can_grind:
		grind_btn = UIStyle.button("體力不足", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 30)
		grind_btn.disabled = true
	else:
		grind_btn = UIStyle.button("需先通關", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 30)
		grind_btn.disabled = true
	grind_btn.custom_minimum_size = Vector2(196, 54)
	grind_btn.clip_text = false
	grind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grind_btn.pressed.connect(host._on_grind_pressed.bind(stage_id))
	row.add_child(grind_btn)
