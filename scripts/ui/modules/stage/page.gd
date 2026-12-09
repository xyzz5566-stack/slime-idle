extends UIPage

const PageHelpModalScript := preload("res://scripts/ui/modals/PageHelpModal.gd")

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
var _carousel: Control = null
var _action_box: VBoxContainer = null
var _selected_index: int = 0
var _busy: bool = false
## 任務 6-3：首頁掃蕩鍵登記的意圖，進頁面時消費一次。
var _pending_sweep: bool = false
## 任務 6-3：首頁「進入戰鬥」登記的手動戰鬥意圖。
var _pending_manual: bool = false
var _energy_bar: ProgressBar = null
var _energy_label: Label = null
var _energy_countdown: Label = null
var _energy_hint: Label = null
var _bonus_hint: Label = null
var _wb_box: VBoxContainer = null
var _wb_open: bool = false
## 第 3 批：常駐掉落預覽條（關卡名稱下方）與目前點選的掉落物。
var _drop_row: HFlowContainer = null
var _drop_hint: Label = null
var _drop_selected_id: String = ""
var _drop_stage_id: String = ""
## 掃蕩失敗自動退回 N-1 關時顯示的提示橫幅資料；空字典 = 不顯示。
## 手動切關或挑戰成功後清空。
var _sweep_fallback: Dictionary = {}

## 掃蕩一次連打幾場（單次體力消耗 = 場數 × 每場費用）。
const SWEEP_RUNS: int = 5
## 這次掃蕩實際會打幾場（體力不足 5 場時自動降場，讓標示的體力消耗是真的）。
var _sweep_runs: int = SWEEP_RUNS


## 標題旁「?」：操作說明＋底部「重播操作教學」。
func make_header_action() -> Control:
	var btn := UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	btn.custom_minimum_size = Vector2(56, 56)
	btn.pressed.connect(func() -> void:
		var modal: Control = PageHelpModalScript.new()
		modal.setup("stage", "戰鬥", [
			"左邊虛擬搖桿拖曳移動，放開就停。",
			"升級時從三張卡裡選一張。",
			"打贏 1-1 後可用掃蕩重複通關。",
		])
		var root := get_node_or_null("/root/UIRoot")
		if root != null and root.has_method("show_modal"):
			root.call("show_modal", modal)
	)
	return btn


func _build_body() -> void:
	_stage = get_node_or_null("/root/StageSystem")
	_battle = get_node_or_null("/root/BattleSystem")

	build_header()

	# 戰鬥體力：獨立顯示在頁面最上方（跟關卡詳情裡的入場金幣／礦石分開）。
	# 玩家點「出戰」最常卡在這，藏在詳情卡底部等於要往下捲才看得到。
	_build_energy_card()
	_build_weekly_boss_card()

	# 主區：左邊關卡大圖、右邊「選關」＋縮小後的戰況卡（右上角）。
	content().add_child(_build_top_block())

	# 我方 vs 敵方的動態對戰畫面（原本在史萊姆分頁）。
	content().add_child(_build_carousel_card())

	# 出戰／掃蕩固定在下方：數字往上縮進右上角後，按鈕就近拇指。
	_build_actions()

	# 建好就先畫一次：不要等 on_page_shown。外框是預先建好所有頁面的，
	# 沒被切到的那一頁永遠收不到 on_page_shown，會變成一張空白詳情卡。
	_refresh()

	enable_scroll()


func on_page_shown() -> void:
	# 每次進冒險頁都定位到「目前該打的關卡」，避免停在已經打過的舊關。
	_sync_selection_to_progress()
	_refresh()
	_refresh_weekly_boss()
	# 任務 6-3：首頁「掃蕩」鍵的分流。旗標只在這裡消費一次，
	# 之後玩家自己切回冒險頁不會莫名其妙又掃蕩一次。
	var pending_manual := _pending_manual
	var pending_sweep := _pending_sweep
	_pending_manual = false
	_pending_sweep = false
	if pending_manual or pending_sweep:
		var stage_id := ""
		if _stage != null:
			stage_id = str(_stage.call("get_stage_by_index", _selected_index).get("id", ""))
		if not stage_id.is_empty():
			if pending_manual:
				_on_manual_battle_pressed(stage_id)
			else:
				_on_grind_pressed(stage_id)


## 任務 6-3：首頁「進入戰鬥」鍵用。切頁前先登記，on_page_shown 再執行。
func request_manual_battle_on_show() -> void:
	_pending_manual = true


## 任務 6-3：首頁掃蕩鍵用。切頁前先登記，on_page_shown 再執行。
func request_sweep_on_show() -> void:
	_pending_sweep = true


# ============================================================================
# 戰鬥體力
# ============================================================================

func _build_energy_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)

	row.add_child(UIStyle.label("戰鬥體力", 28, UIStyle.TEXT_LIGHT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_energy_label = UIStyle.label("", 32, UIStyle.MINT)
	row.add_child(_energy_label)
	_energy_countdown = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_energy_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_energy_countdown)

	_energy_bar = ProgressBar.new()
	_energy_bar.custom_minimum_size = Vector2(0, 22)
	_energy_bar.show_percentage = false
	_energy_bar.max_value = 1.0
	_energy_bar.value = 1.0
	_energy_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 13))
	_energy_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT, 13))
	box.add_child(_energy_bar)

	# 體力提示與首勝加成合併同一行，壓縮卡片高度，
	# 讓下方「挑戰」「掃蕩」不必捲動就看得到。
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 12)
	box.add_child(hint_row)
	_energy_hint = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	_energy_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_row.add_child(_energy_hint)
	_bonus_hint = UIStyle.label("", 20, UIStyle.GOLD)
	_bonus_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bonus_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_row.add_child(_bonus_hint)


# ============================================================================
# 主區：關卡圖（左）＋選關與戰況（右上）
# ============================================================================

## 每週 BOSS（訓練木樁）：30 秒量傷害，週一 00:00 重置。
## 收在體力卡下方、預設折疊；玩家想挑戰再展開，不擠壓主要出戰動線。
func _build_weekly_boss_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var head := Button.new()
	head.text = "每週 BOSS　▸"
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.add_theme_font_override("font", UIStyle.get_bold_font())
	head.add_theme_font_size_override("font_size", 30)
	head.add_theme_color_override("font_color", UIStyle.GOLD)
	head.flat = true
	head.pressed.connect(_toggle_weekly_boss)
	box.add_child(head)

	_wb_box = VBoxContainer.new()
	_wb_box.add_theme_constant_override("separation", 8)
	_wb_box.visible = _wb_open
	box.add_child(_wb_box)
	_refresh_weekly_boss()


func _toggle_weekly_boss() -> void:
	_wb_open = not _wb_open
	if _wb_box != null:
		_wb_box.visible = _wb_open
	_refresh_weekly_boss()


func _refresh_weekly_boss() -> void:
	if _wb_box == null:
		return
	for child in _wb_box.get_children():
		_wb_box.remove_child(child)
		child.queue_free()
	if not _wb_open:
		return
	if _battle == null:
		return

	var state: Dictionary = _battle.call("get_weekly_boss_state") as Dictionary
	var reset_secs := int(state.get("seconds_to_reset", 0))
	_wb_box.add_child(UIStyle.label(
		"單次最高 %s　·　本週累計 %s　·　剩 %s 重置" % [
			UIStyle.fmt_num(int(state.get("best_damage", 0))),
			UIStyle.fmt_num(int(state.get("total_damage", 0))),
			UIStyle.fmt_clock(float(reset_secs)),
		], 22, UIStyle.TEXT_MUTED))

	var try_btn := UIStyle.button("試打 %d 秒（免費）" % int(state.get("duration", 30)),
		UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	try_btn.custom_minimum_size = Vector2(0, 64)
	try_btn.pressed.connect(_on_weekly_boss_try)
	_wb_box.add_child(try_btn)

	var tiers: Array = state.get("tiers", [])
	for item: Variant in tiers:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var tier: Dictionary = item
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_wb_box.add_child(row)

		var reached := bool(tier.get("reached", false))
		var info := UIStyle.label("%s　%s" % [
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
			btn.pressed.connect(_on_weekly_boss_claim.bind(str(tier.get("id", ""))))
		else:
			btn.text = "未達成"
			btn.disabled = true
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, true)
		row.add_child(btn)


func _on_weekly_boss_try() -> void:
	if _battle == null:
		return
	var result: Dictionary = _battle.call("run_weekly_boss") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法試打")))
		return
	var shell := shell_for_float()
	if shell != null:
		FloatingText.spawn_center_top(shell,
			"木樁傷害 %s（最高 %s）" % [
				UIStyle.fmt_num(int(result.get("damage", 0))),
				UIStyle.fmt_num(int(result.get("best_damage", 0))),
			], UIStyle.GOLD)
	_refresh_weekly_boss()


func _on_weekly_boss_claim(tier_id: String) -> void:
	if _battle == null:
		return
	var result: Dictionary = _battle.call("claim_weekly_boss_tier", tier_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法領取")))
		return
	var granted: Dictionary = result.get("rewards", {})
	var parts: Array[String] = []
	for key: Variant in granted.keys():
		parts.append("%s +%d" % [resource_name(str(key)), int(granted[key])])
	toast("已領取：" + "、".join(parts))
	_refresh_weekly_boss()

func _build_top_block() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)

	var hero := _build_stage_hero()
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hero)

	# 右上角：選關鍵在最上，下面接縮小後的戰況卡。
	# 原本戰況是一整張奶油色大卡佔滿下方，把出戰鍵一路推到導覽列後面。
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(430, 0)
	right.add_theme_constant_override("separation", 10)
	row.add_child(right)

	_hero_btn = UIStyle.button("選關", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_hero_btn.custom_minimum_size = Vector2(0, 68)
	_hero_btn.pressed.connect(_open_picker)
	right.add_child(_hero_btn)

	var detail_card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	detail_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(detail_card)

	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 6)
	detail_card.add_child(_detail_box)
	return row


## 下方操作區：上排切關、下排挑戰／掃蕩。結果摘要仍在彈窗，這裡只放按鈕。
func _build_actions() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)
	_action_box = VBoxContainer.new()
	_action_box.add_theme_constant_override("separation", 14)
	card.add_child(_action_box)

	# 底部留白：六大分頁導覽列固定在畫面最底部，這裡至少留 112px，
	# 最後一排按鈕才不會被導覽列蓋住（規格要求 >= 96px）。
	var bottom_gap := Control.new()
	bottom_gap.custom_minimum_size = Vector2(0, 112)
	bottom_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content().add_child(bottom_gap)


func _build_carousel_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	_carousel = load("res://scripts/ui/modules/home/BattleCarousel.gd").new()
	_carousel.custom_minimum_size = Vector2(0, 260)
	_carousel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_carousel)
	return card


## 把目前選取關卡的敵人丟給對戰畫面。只讀資料，不呼叫戰鬥。
func _refresh_carousel() -> void:
	if _carousel == null or _stage == null or _battle == null:
		return
	var stage_data: Dictionary = _stage.call("get_stage_by_index", _selected_index) as Dictionary
	var pool: Array = stage_data.get("enemy_pool", [])
	var table: Dictionary = _battle.get("enemies") as Dictionary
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
		_carousel.call("set_opponents", list)


func _refresh_energy() -> void:
	if _battle == null or _energy_bar == null:
		return
	var cur := int(_battle.call("get_battle_energy"))
	var mx := int(_battle.call("get_battle_energy_max"))
	_energy_bar.max_value = float(mx)
	_energy_bar.value = float(cur)
	_energy_label.text = "%d / %d" % [cur, mx]
	_refresh_energy_countdown()
	_refresh_energy_hint()
	_refresh_bonus_hint()


## 體力數值旁：距回滿 HH:MM:SS（已滿顯示「已回滿」）。
func _refresh_energy_countdown() -> void:
	if _battle == null or _energy_countdown == null:
		return
	var cur := int(_battle.call("get_battle_energy"))
	var mx := int(_battle.call("get_battle_energy_max"))
	if cur >= mx:
		_energy_countdown.text = "已回滿"
		_energy_countdown.add_theme_color_override("font_color", UIStyle.MINT)
		return
	var secs := int(_battle.call("seconds_to_full_energy"))
	_energy_countdown.text = "距回滿 %s" % _fmt_hms(secs)
	_energy_countdown.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


## HH:MM:SS；UIStyle.fmt_clock 是 MM:SS，這裡要完整時分秒。
func _fmt_hms(total: int) -> String:
	var secs := maxi(0, total)
	return "%02d:%02d:%02d" % [secs / 3600, (secs % 3600) / 60, secs % 60]


func _refresh_bonus_hint() -> void:
	if _bonus_hint == null or _stage == null:
		return
	var left := int(_stage.call("daily_bonus_left"))
	if left > 0:
		_bonus_hint.text = "首勝加成 +50%% 剩 %d 次" % left
		_bonus_hint.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		_bonus_hint.text = "今日加成已用完"
		_bonus_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func _refresh_energy_hint() -> void:
	if _battle == null or _energy_hint == null:
		return
	if int(_battle.call("get_battle_energy")) >= int(_battle.call("get_battle_energy_max")):
		_energy_hint.text = "已滿　·　每場消耗 1 點"
		return
	# 倒數到「下 1 點」而不是「回滿」：玩家真正在等的是下一場。
	var secs := int(_battle.call("seconds_to_energy_point"))
	_energy_hint.text = "下 1 點體力 %s" % UIStyle.fmt_clock(float(secs))


func _process(_delta: float) -> void:
	if _battle != null and _energy_hint != null:
		_refresh_energy_countdown()
		_refresh_energy_hint()


# ============================================================================
# 中央關卡大圖示
# ============================================================================

## 一個大方塊：關卡主題圖（有就用，沒有就畫編號佔位）＋編號／名稱／狀態。
## 點整塊開左右滑動選關，避免直屏一次列出十列。
func _build_stage_hero() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 14)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var art_holder := Control.new()
	# 關卡圖只負責「認得出是哪一關」，高度讓給下面的對戰畫面。
	art_holder.custom_minimum_size = Vector2(0, 210)
	art_holder.clip_contents = true
	box.add_child(art_holder)

	# 佔位：還沒給關卡圖時畫「02」大字，一眼知道是哪一關。
	_hero_placeholder = UIStyle.title("", 120, Color(1, 1, 1, 0.16))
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

	# 編號與名稱分成兩行：橫排時「10 史萊姆王座」在 430px 寬的右欄旁邊
	# 會被擠掉尾巴（實測第 5 關以後名稱都少一個字），改成直排。
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	_hero_num = UIStyle.title("", 44, UIStyle.MINT)
	head.add_child(_hero_num)
	_hero_name = UIStyle.title("", 38, UIStyle.TEXT_LIGHT)
	_hero_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 名稱標籤不裁切：空間不夠時寧可換行，也不要顯示成「史萊姆王…」。
	_hero_name.clip_text = false
	_hero_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(_hero_name)

	_hero_status = UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	box.add_child(_hero_status)

	# 掉落預覽條：掛在名稱／狀態下方，屬於 box 的內容流，
	# 每一顆掉落物按鈕都不會被覆蓋層擋住點擊。
	box.add_child(_build_drop_preview())

	# 點關卡主題圖開選關；覆蓋層只蓋圖區，
	# 否則整張卡的透明按鈕會吃掉下方掉落物按鈕的點擊。
	var catcher := Button.new()
	catcher.flat = true
	catcher.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.pressed.connect(_open_picker)
	art_holder.add_child(catcher)

	return card


# ============================================================================
# 常駐掉落預覽（第 3 批）
# ============================================================================

## 精簡一列：標題 + 橫向可捲動的掉落物按鈕 + 下方庫存提示。
func _build_drop_preview() -> Control:
	var holder := VBoxContainer.new()
	holder.add_theme_constant_override("separation", 8)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	holder.add_child(head)
	head.add_child(UIStyle.label("常駐掉落", 22, UIStyle.TEXT_MUTED))
	var tip := UIStyle.label("（點一下看庫存）", 20, UIStyle.TEXT_MUTED)
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tip)

	# 用 HFlowContainer 自動換行，不用 ScrollContainer（水平捲動會把標籤文字裁掉）。
	_drop_row = HFlowContainer.new()
	_drop_row.add_theme_constant_override("h_separation", 8)
	_drop_row.add_theme_constant_override("v_separation", 8)
	_drop_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(_drop_row)

	_drop_hint = UIStyle.label("", 22, UIStyle.GOLD)
	_drop_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drop_hint.clip_text = false
	holder.add_child(_drop_hint)
	return holder


## 收集本關首通＋常規（含稀有）掉落，去重後回傳 [{id, first_clear, rare}]。
func _stage_drop_entries(stage_data: Dictionary) -> Array:
	var out: Array = []
	var seen: Dictionary = {}

	var first: Dictionary = stage_data.get("first_clear_rewards", {}) as Dictionary
	for key: Variant in first.keys():
		var id := str(key)
		if id.is_empty() or seen.has(id) or int(first[key]) <= 0:
			continue
		seen[id] = true
		out.append({"id": id, "first_clear": true, "rare": _looks_rare(id)})

	var table: Variant = stage_data.get("drop_table", [])
	if table is Array:
		for raw: Variant in (table as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw
			var id := str(entry.get("id", ""))
			if id.is_empty() or seen.has(id) or float(entry.get("chance", 1.0)) <= 0.0:
				continue
			seen[id] = true
			out.append({"id": id, "first_clear": false, "rare": _looks_rare(id)})

	# 稀有掉落（精華／長時種子）不寫在 drop_table，另外補上。
	for key_name: String in ["rare_drops", "rare_table"]:
		var rare: Variant = stage_data.get(key_name, null)
		if rare is Dictionary:
			for id_key: Variant in (rare as Dictionary).keys():
				var id := str(id_key)
				if id.is_empty() or seen.has(id):
					continue
				seen[id] = true
				out.append({"id": id, "first_clear": false, "rare": true})
		elif rare is Array:
			for raw: Variant in (rare as Array):
				var id := ""
				if typeof(raw) == TYPE_DICTIONARY:
					id = str((raw as Dictionary).get("id", ""))
				else:
					id = str(raw)
				if id.is_empty() or seen.has(id):
					continue
				seen[id] = true
				out.append({"id": id, "first_clear": false, "rare": true})
	return out


func _looks_rare(id: String) -> bool:
	var low := id.to_lower()
	return low.contains("essence") or id.contains("精華") \
		or low.contains("rare") or id.contains("長時")


## 精華 → 淡金；稀有長時種子 → 亮紫；其餘用低對比白框。
func _drop_border_color(id: String, entry: Dictionary) -> Color:
	var low := id.to_lower()
	var is_essence := low.contains("essence") or id.contains("精華")
	var is_seed := low.contains("seed") or id.contains("種子")
	if is_essence:
		return Color("#FFD76E")
	if is_seed and (bool(entry.get("rare", false)) or id.contains("長時")):
		return Color("#C08CFF")
	if bool(entry.get("rare", false)):
		return Color("#C08CFF")
	return Color(1, 1, 1, 0.12)


func _chip_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIStyle.BG_PANEL_HI
	sb.set_corner_radius_all(12)
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.border_color = color
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _make_drop_chip(entry: Dictionary) -> Button:
	var id := str(entry.get("id", ""))
	var first := bool(entry.get("first_clear", false))
	var btn := Button.new()
	btn.clip_text = false
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.custom_minimum_size = Vector2(116, 52)
	btn.text = "%s· %s" % ["首通 " if first else "常規 ", resource_name(id)]
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_color_override("font_hover_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_color_override("font_pressed_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	var sb := _chip_style(_drop_border_color(id, entry))
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_stylebox_override("disabled", sb)

	btn.pressed.connect(_on_drop_chip_pressed.bind(id))
	return btn


## 重建掉落條；切換關卡時清掉舊選取，換成新關卡的第一項。
func _refresh_drop_bar(stage_data: Dictionary) -> void:
	if _drop_row == null:
		return
	for child: Node in _drop_row.get_children():
		_drop_row.remove_child(child)
		child.queue_free()

	var stage_id := str(stage_data.get("id", ""))
	if stage_id != _drop_stage_id:
		_drop_stage_id = stage_id
		_drop_selected_id = ""

	var entries := _stage_drop_entries(stage_data)
	if entries.is_empty():
		_drop_selected_id = ""
		if _drop_hint != null:
			_drop_hint.text = "本關沒有常駐掉落"
			_drop_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
		return

	var known := false
	for raw: Variant in entries:
		var entry: Dictionary = raw
		if str(entry.get("id", "")) == _drop_selected_id:
			known = true
		_drop_row.add_child(_make_drop_chip(entry))
	if not known:
		_drop_selected_id = str((entries[0] as Dictionary).get("id", ""))

	_refresh_drop_hint(entries)


func _on_drop_chip_pressed(id: String) -> void:
	_drop_selected_id = id
	if _stage == null:
		return
	var stage_data: Dictionary = _stage.call("get_stage_by_index", _selected_index) as Dictionary
	_refresh_drop_hint(_stage_drop_entries(stage_data))


func _refresh_drop_hint(entries: Array) -> void:
	if _drop_hint == null:
		return
	var chosen: Dictionary = {}
	for raw: Variant in entries:
		if typeof(raw) == TYPE_DICTIONARY and str((raw as Dictionary).get("id", "")) == _drop_selected_id:
			chosen = raw
			break
	if chosen.is_empty():
		_drop_hint.text = "點一下上方的掉落物查看庫存"
		_drop_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
		return
	var tag := "首通掉落" if bool(chosen.get("first_clear", false)) else "常規掉落"
	_drop_hint.text = "【%s】目前持有：%d 個　·　%s" % [
		resource_name(_drop_selected_id), _inventory_of(_drop_selected_id), tag]
	var color := _drop_border_color(_drop_selected_id, chosen)
	_drop_hint.add_theme_color_override("font_color", color if color.a > 0.5 else UIStyle.TEXT_LIGHT)


## 庫存查詢：GameManager 是唯一真實來源，方法名逐一探測以相容各版本。
func _inventory_of(id: String) -> int:
	var gm_node := get_node_or_null("/root/GameManager")
	if gm_node == null:
		return 0
	for method_name: String in ["get_resource", "resource_amount", "get_amount"]:
		if gm_node.has_method(method_name):
			return int(gm_node.call(method_name, id))
	var res: Variant = gm_node.get("inventory")
	if res is Dictionary and (res as Dictionary).has(id):
		return int((res as Dictionary)[id])
	return 0


func _refresh() -> void:
	_refresh_energy()
	_refresh_hero()
	_refresh_drop_bar(_stage.call("get_stage_by_index", _selected_index) as Dictionary if _stage != null else {})
	_refresh_detail()
	_refresh_carousel()


## 真實戰鬥體力：跟頁面上方「30 / 30 已回滿」那條體力條同一個來源。
## 下方挑戰／掃蕩／手動戰鬥全部只認這一份，避免各按鈕自己算一套而不同步。
func _fight_energy_cost() -> int:
	if _battle == null:
		return 1
	return maxi(1, int(_battle.get("battle_fight_cost")))


## 以目前真實體力最多能掃蕩幾場（至少 1，實際上限 SWEEP_RUNS）。
func _sweep_runs_available() -> int:
	var cost := _fight_energy_cost()
	var cur := 0
	if _battle != null:
		cur = int(_battle.call("get_battle_energy"))
	if cost <= 0:
		return SWEEP_RUNS
	return clampi(cur / cost, 1, SWEEP_RUNS)


func _has_battle_stamina() -> bool:
	if _battle == null:
		return false
	if _battle.has_method("has_battle_energy"):
		return bool(_battle.call("has_battle_energy"))
	var cur := int(_battle.call("get_battle_energy"))
	return cur >= _fight_energy_cost()


## 挑戰閘門：關卡已解鎖且戰鬥體力足夠，才算「可挑戰」。
## 左上角狀態、挑戰鍵、手動戰鬥鍵共用同一份判斷，避免三處各算一套而不同步。
func _challenge_gate(index: int) -> Dictionary:
	var stage_id := ""
	if _stage != null:
		var data: Dictionary = _stage.call("get_stage_by_index", index) as Dictionary
		stage_id = str(data.get("id", ""))
	var gate := {"ok": false, "reason": "無法挑戰", "stage_id": stage_id}
	if stage_id.is_empty():
		return gate

	# 已通關關卡：只要解鎖且體力足夠，就能重新挑戰／進入手動戰鬥，
	# 不受 can_challenge（僅針對首次挑戰）限制。
	var cleared_through := int(_stage.get("highest_cleared"))
	if index <= cleared_through and bool(_stage.call("is_stage_unlocked", index)) \
			and _has_battle_stamina():
		gate["ok"] = true
		gate["reason"] = ""
		return gate

	var can: Dictionary = _stage.call("can_challenge", stage_id) as Dictionary
	gate["ok"] = bool(can.get("ok", false))
	gate["reason"] = str(can.get("reason", "無法挑戰"))
	if bool(gate["ok"]) and not _has_battle_stamina():
		gate["ok"] = false
		gate["reason"] = "戰鬥體力不足"
	return gate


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

	var gate := _challenge_gate(index)
	if not unlocked:
		_hero_status.text = "尚未解鎖"
		_hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	elif index <= cleared_through:
		# 已通關也要看真實體力：沒體力時掃蕩鍵是暗的，這裡不能寫「可掃蕩」。
		if _has_battle_stamina():
			_hero_status.text = "已通關　·　可掃蕩"
			_hero_status.add_theme_color_override("font_color", UIStyle.MINT)
		else:
			_hero_status.text = "已通關　·　體力不足"
			_hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	elif bool(gate.get("ok", false)):
		_hero_status.text = "可挑戰"
		_hero_status.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		# 已解鎖、未通關，但閘門沒過：照實顯示原因（可能是體力不足，
		# 也可能是其他阻擋條件），不要把別的原因誤寫成「體力不足」。
		_hero_status.text = str(gate.get("reason", "無法挑戰"))
		_hero_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)

	# 關卡圖走 assets/stages/<id>.png，沒有就留編號佔位（正常情況，不是錯誤）。
	var tex := _stage_texture(str(stage_data.get("id", "")))
	_hero_art.texture = tex
	_hero_art.visible = tex != null


## 關卡主題圖：assets/stages/<stage_id>.png → .svg → .webp。
## 用 id（stage_02_forest）而不是編號，新增關卡不必改程式。
func _stage_texture(stage_id: String) -> Texture2D:
	if stage_id.is_empty():
		return null
	for ext: String in ["png", "webp", "jpg", "svg"]:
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
	modal.setup(_stage, _selected_index, _selected_index + 1)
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
	_sweep_fallback = {}
	_refresh()


## 上排切關列：只換選取關卡，絕不出戰（防誤觸核心）。
func _on_prev_stage_pressed() -> void:
	if _busy or _selected_index <= 0:
		return
	_selected_index -= 1
	_sweep_fallback = {}
	_refresh()


func _on_next_stage_pressed() -> void:
	if _busy or _stage == null:
		return
	var next_index := _selected_index + 1
	if next_index >= int(_stage.call("get_stage_count")):
		return
	if not bool(_stage.call("is_stage_unlocked", next_index)):
		return
	_selected_index = next_index
	_sweep_fallback = {}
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
		_detail_box.add_child(UIStyle.label("請選擇關卡", 24, UIStyle.TEXT_MUTED))
		return

	var stage_data: Dictionary = _stage.call("get_stage_by_index", _selected_index) as Dictionary
	var stage_id := str(stage_data.get("id", ""))
	if stage_id.is_empty():
		_detail_box.add_child(UIStyle.label("請選擇關卡", 24, UIStyle.TEXT_MUTED))
		return

	var preview: Dictionary = _battle.call("preview_battle", stage_id) as Dictionary
	var ok_preview := bool(preview.get("ok", false))

	# 這張卡現在只有右半邊（430px），所以標題與結論各佔一行，
	# 不再並排擠成一條看不到尾巴的長字串。
	# 掃蕩失敗退關提示：放在關卡資訊區最上方，玩家一進這頁就看到。
	if not _sweep_fallback.is_empty():
		_detail_box.add_child(_build_sweep_fallback_banner())

	var title := UIStyle.label("戰況", 24, UIStyle.TEXT_MUTED)
	_detail_box.add_child(title)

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
		_detail_box.add_child(tag)

	if not ok_preview:
		var why := UIStyle.label(str(preview.get("reason", "無法預覽")), 22, UIStyle.CORAL)
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(why)
		return

	_detail_box.add_child(UIStyle.hsep(2, Color(1, 1, 1, 0.10)))

	# 2×2 小格：直向排列在窄卡裡比四欄橫排好讀。
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	_detail_box.add_child(grid)

	grid.add_child(_stat_cell("敵人", "%d 隻" % int(preview.get("enemy_count", 0))))
	grid.add_child(_stat_cell("總血量", _num(float(preview.get("total_enemy_hp", 0)))))
	grid.add_child(_stat_cell("我方 DPS", _num(float(preview.get("dps", 0.0)))))
	grid.add_child(_stat_cell("預估耗時", "%.1fs" % float(preview.get("estimated_clear_seconds", 0.0))))

	# 玩家最在意的其實是「我會不會死」：塞進同一個 2 欄格子，
	# 原本寫成一長行會在 430px 寬的卡裡折成兩行、還留一個孤零零的「·」。
	var max_hp := float(preview.get("player_max_hp", 0.0))
	var taken := float(preview.get("estimated_damage_taken", 0.0))
	var hp_left := maxf(0.0, max_hp - taken)
	grid.add_child(_stat_cell("生命 / 受傷", "%s / %s" % [_num(max_hp), _num(taken)], UIStyle.TEXT_LIGHT))
	grid.add_child(_stat_cell("預估剩餘", _num(hp_left),
		UIStyle.MINT if hp_left > 0.0 else UIStyle.CORAL))

	_refresh_actions(stage_id, preview, ok_preview)


## 高對比琥珀色提示條：掃蕩未通過、已自動退回前一關。
## 主文寫清楚「哪一關失敗 → 退到哪一關 → 建議戰力」，
## 右側純文字小提示指向烹飪／強化，不額外放按鈕（避免誤觸出戰）。
func _build_sweep_fallback_banner() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.GOLD, 12))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	var failed_index := int(_sweep_fallback.get("failed_index", 0))
	var back_index := int(_sweep_fallback.get("back_index", 0))
	var power := int(_sweep_fallback.get("power", 0))
	var main_text := "第 %d 關掃蕩未通過，已自動退回第 %d 關" % [failed_index + 1, back_index + 1]
	if power > 0:
		main_text += "（建議戰力：%d）" % power

	var main := UIStyle.label(main_text, 22, UIStyle.TEXT_DARK)
	main.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(main)

	var hint := UIStyle.label("可前往烹飪或強化提升戰力", 20, UIStyle.TEXT_DARK)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.custom_minimum_size = Vector2(150, 0)
	row.add_child(hint)
	return panel


## 出戰／掃蕩按鈕：放在頁面下方獨立卡，不塞進右上角的戰況卡。
## 兩顆鍵並排：直屏上上下堆疊時，掃蕩鍵會被底部導覽列推出去，
## 玩家得先捲一下才發現有掃蕩（實際截圖踩到）。
func _refresh_actions(stage_id: String, preview: Dictionary, ok_preview: bool) -> void:
	if _action_box == null:
		return
	for child in _action_box.get_children():
		child.queue_free()

	# 跟左上角狀態、手動戰鬥鍵共用同一份判斷（解鎖且體力足夠）。
	var gate := _challenge_gate(_selected_index)
	var can_go := bool(gate.get("ok", false))

	# ------------------------------------------------------------------
	# 上排：純切關列（不觸發戰鬥，避免想換關卻誤打）。
	# ------------------------------------------------------------------
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	_action_box.add_child(nav)

	var stage_count := int(_stage.call("get_stage_count"))
	var next_unlocked := _selected_index + 1 < stage_count \
		and bool(_stage.call("is_stage_unlocked", _selected_index + 1))

	var prev_btn := UIStyle.button("上一關", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	prev_btn.custom_minimum_size = Vector2(0, 54)
	prev_btn.clip_text = false
	prev_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prev_btn.disabled = _selected_index <= 0 or _busy
	prev_btn.pressed.connect(_on_prev_stage_pressed)
	nav.add_child(prev_btn)

	# 中間就是關卡總覽入口：點開左右滑動選關。
	var overview_btn := UIStyle.button("第 %02d 關 總覽" % (_selected_index + 1),
		UIStyle.GOLD, UIStyle.TEXT_DARK, 26)
	overview_btn.custom_minimum_size = Vector2(0, 54)
	overview_btn.clip_text = false
	overview_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overview_btn.disabled = _busy
	overview_btn.pressed.connect(_open_picker)
	nav.add_child(overview_btn)

	var next_btn := UIStyle.button("下一關", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	next_btn.custom_minimum_size = Vector2(0, 54)
	next_btn.clip_text = false
	next_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_btn.disabled = not next_unlocked or _busy
	next_btn.pressed.connect(_on_next_stage_pressed)
	nav.add_child(next_btn)

	# ------------------------------------------------------------------
	# 下排：主要行動列，挑戰／掃蕩左右並排、尺寸完全一致。
	# ------------------------------------------------------------------
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_action_box.add_child(row)

	# 出戰：唯一的主行動鍵，直接進入手動戰鬥（走位技術決定勝負）。
	# 預覽說會被擊倒時仍維持翠綠，但文字明講風險，
	# 不把主要行動鍵改成警示色（規格要求固定高對比狀態色）。
	var risky := ok_preview and not bool(preview.get("will_survive", true))
	var fight_text := "出戰"
	# 規格指定亮翠綠 #10B981；不可出戰才退回暗霧灰。
	var fight_bg := Color("#10B981")
	var fight_fg := UIStyle.TEXT_DARK
	if not _has_battle_stamina():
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
	# 出戰／掃蕩尺寸必須完全一致（至少 196×54）且不裁切文字。
	fight_btn.custom_minimum_size = Vector2(196, 54)
	fight_btn.clip_text = false
	fight_btn.disabled = not can_go or _busy
	fight_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fight_btn.pressed.connect(_on_manual_battle_pressed.bind(stage_id))
	row.add_child(fight_btn)

	# 掃蕩：已通關永久可用（亮琥珀金）；未通關轉暗霧灰並寫明原因。
	# 按鈕文字直接寫單次體力消耗，玩家不必先按了才知道要花幾點。
	var grind_gate: Dictionary = _stage.call("can_grind", stage_id) as Dictionary
	var can_grind := bool(grind_gate.get("ok", false))
	# 掃蕩一次最多 SWEEP_RUNS 場，每場費用與上方體力條同一組常數；
	# 體力不夠 5 場就照剩餘體力降場，標示的消耗才跟實際扣的一致。
	var stamina := _has_battle_stamina()
	_sweep_runs = _sweep_runs_available()
	var sweep_cost := maxi(1, _sweep_runs * _fight_energy_cost())
	var grind_btn: Button
	if can_grind and stamina:
		grind_btn = UIStyle.button("掃蕩 (-%d 體)" % sweep_cost, UIStyle.GOLD, UIStyle.TEXT_DARK, 30)
		# 已通關且有體力即可掃蕩，不受挑戰閘門（can_go）限制。
		grind_btn.disabled = _busy
	elif can_grind:
		# 已通關但體力不足：跟挑戰／手動戰鬥講同一句話。
		grind_btn = UIStyle.button("體力不足", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 30)
		grind_btn.disabled = true
	else:
		grind_btn = UIStyle.button("需先通關", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 30)
		grind_btn.disabled = true
	grind_btn.custom_minimum_size = Vector2(196, 54)
	grind_btn.clip_text = false
	grind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grind_btn.pressed.connect(_on_grind_pressed.bind(stage_id))
	row.add_child(grind_btn)


## 戰況卡的數字一律壓成 K/M：
## 「100 / 75107」在 430px 寬的右欄裡會把整格撐破、把旁邊那格擠掉。
## 這裡不吃 int（預覽出來的 DPS／傷害都是 float）。
func _num(value: float) -> String:
	if absf(value) >= 1000.0:
		return UIStyle.fmt_num(int(round(value)))
	return "%.0f" % value


func _stat_cell(title_text: String, value_text: String, value_color: Color = UIStyle.TEXT_LIGHT) -> Control:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 2)

	var title := UIStyle.label(title_text, 20, UIStyle.TEXT_MUTED)
	cell.add_child(title)

	var value := UIStyle.label(value_text, 26, value_color)
	cell.add_child(value)

	return cell


# ============================================================================
# 出戰
# ============================================================================

## 任務 6-3：進入手動戰鬥場地（BattleField）。
## 進場只扣 1 點戰鬥體力，不做數值模擬預判輸贏；
## 勝負完全由玩家走位決定，打完才結算掉落與解鎖。
func _on_manual_battle_pressed(stage_id: String) -> void:
	if _busy:
		return
	# 禁用狀態（體力不足／未解鎖）下絕不切換頁面，開頭就擋。
	var gate := _challenge_gate(_selected_index)
	if not bool(gate.get("ok", false)):
		_dismiss_result_modal_and_warn(str(gate.get("reason", "無法挑戰")))
		return

	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null or not shell.has_method("show_manual_battle"):
		# 單頁測試／沒有外殼：沒有場地可玩，不扣體力也不讓玩家卡住。
		toast("無法進入手動戰鬥")
		_refresh()
		return

	# 進場只扣體力，嚴禁先跑 fight_stage 用數值預判輸贏。
	_busy = true
	var paid := bool(_battle.call("consume_battle_energy"))
	_busy = false
	if not paid:
		_dismiss_result_modal_and_warn("戰鬥體力不足")
		return

	# 進場即計入「今天手動出戰」，每日首勝加成才會正確遞減。
	_stage.call("mark_manual_fight")

	var level_before := _slime_level()
	var stage_name := _stage_name({"stage_id": stage_id})
	shell.call("show_manual_battle", stage_name, stage_id,
		func(cleared: bool) -> void:
			if _slime_level() > level_before:
				_show_run_level_up(shell, _slime_level() - level_before)
			if cleared:
				# 勝利：每日首勝加成（手動才吃）＋職業素材掉落加成。
				var bonus_mult := 1.0
				if bool(_stage.call("consume_daily_bonus")):
					bonus_mult = float(_stage.get("daily_bonus_multiplier"))
				var loot_mult := 1.0
				var stats: Variant = _battle.call("get_combat_stats")
				if stats is Dictionary:
					loot_mult = float((stats as Dictionary).get("loot_multiplier", 1.0))
				var cleared_info: Dictionary = _stage.call(
					"complete_stage", stage_id, 1.0, bonus_mult, loot_mult) as Dictionary
				if not bool(cleared_info.get("ok", false)):
					toast(str(cleared_info.get("reason", "結算失敗")))
					_refresh()
					return
				# 勝利戰報：走位通關，不報數值模擬的耗時／殘血。
				_sweep_fallback = {}
				var drops: Dictionary = cleared_info.get("drops", {}) as Dictionary
				var prefix := "首次通關！" if bool(cleared_info.get("first_clear", false)) else "勝利！"
				var win_lines: Array = [
					"獲得：%s" % _drops_summary(drops),
				]
				if bonus_mult > 1.0:
					win_lines.append("★ 每日首勝加成")
				var next_index := _selected_index + 1
				var has_next := bool(cleared_info.get("first_clear", false)) \
					and _stage != null and next_index < int(_stage.call("get_stage_count")) \
					and bool(_stage.call("is_stage_unlocked", next_index))
				var next_label := ""
				var next_action := Callable()
				if has_next:
					next_label = "前往第 %02d 關" % (next_index + 1)
					next_action = func() -> void:
						_selected_index = next_index
						_refresh()
				battle_result("%s %s" % [stage_name, prefix], win_lines, "win",
					next_label, next_action)
			else:
				# 走位沒過關：才跳挑戰失敗彈窗，掉落與進度都不推進。
				toast("挑戰失敗")
			_refresh()
	)


func _on_fight_pressed(stage_id: String) -> void:
	if _busy:
		return
	var gate := _challenge_gate(_selected_index)
	if not bool(gate.get("ok", false)):
		_dismiss_result_modal_and_warn(str(gate.get("reason", "無法挑戰")))
		return
	_busy = true

	# 要動畫就一定要逐擊事件；record_events 只影響回傳大小，不影響數值。
	var result: Dictionary = _battle.call(
		"fight_stage", stage_id, {"record_events": true}) as Dictionary
	_busy = false

	# 失敗（體力不足／入場資源不足）沒有 battle 可播，直接走原本的提示。
	if not bool(result.get("ok", false)):
		_show_result(result)
		_refresh()
		return

	_play_battle(result)


## 播戰鬥動畫，播完才跳結果摘要。
## 沒有外殼（單頁測試）或動畫建不起來時直接顯示結果，不能讓玩家卡在「按了沒反應」。
func _play_battle(result: Dictionary) -> void:
	var stage_id := str(result.get("stage_id", ""))
	var enemy_list: Array = []
	if _battle != null and _stage != null:
		var stage_data: Dictionary = _stage.call("get_stage_by_id", stage_id) as Dictionary
		if not stage_data.is_empty():
			var table: Dictionary = _battle.get("enemies") as Dictionary
			for inst: Variant in (_battle.call("build_enemies", stage_data) as Array):
				if typeof(inst) != TYPE_DICTIONARY:
					continue
				var d: Dictionary = inst
				var base: Dictionary = table.get(str(d.get("id", "")), {}) as Dictionary
				enemy_list.append({
					"id": str(d.get("id", "")),
					"name": str(d.get("name", "敵人")),
					"color": str(base.get("color", "#ff8a7a")),
					"max_hp": float(d.get("max_hp", 1.0)),
				})

	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null or not shell.has_method("show_battle_view"):
		_show_result(result)
		_refresh()
		return

	# 任務 6-3：戰鬥前記下等級，打完若有升級就彈局內三選一。
	# 放在 finished 回呼最前面：先選技能再看結算，節奏才對。
	var level_before := _slime_level()
	shell.call("show_battle_view", _stage_name(result), enemy_list, result,
		func() -> void:
			if _slime_level() > level_before:
				_show_run_level_up(shell, _slime_level() - level_before)
			_show_result(result)
			_refresh()
	)


func _slime_level() -> int:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return 1
	return int(slime.get("level"))


## 任務 6-3：局內升級三選一。升幾級抽幾次，一次只開一張彈窗，
## 選完立刻套到本場技能池（BattleField 有實體時同步它的投射物參數）。
func _show_run_level_up(shell: Node, gained: int) -> void:
	var pool: RefCounted = load("res://scripts/RunSkillPool.gd").new()
	var field := _active_field()
	var levels_left := gained
	var open_next := func() -> void: pass
	open_next = func() -> void:
		if levels_left <= 0:
			return
		levels_left -= 1
		var choices: Array = pool.call("draft")
		var modal: Control = load("res://scripts/ui/modals/RunLevelUpModal.gd").new()
		modal.call("setup", choices, "升級！選一張技能")
		modal.connect("skill_chosen", func(id: String) -> void:
			pool.call("pick", id)
			if field != null and field.has_method("apply_run_skills"):
				field.call("apply_run_skills", pool.call("get_modifiers"))
			open_next.call()
		)
		modal.connect("skipped", func() -> void:
			open_next.call()
		)
		if shell != null and shell.has_method("show_modal"):
			shell.call("show_modal", modal)
	open_next.call()


## 目前戰鬥畫面上的 BattleField（沒有實體場地時為 null，三選一仍照樣開）。
func _active_field() -> Node:
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null:
		return null
	for child: Node in shell.get_children():
		var found := _find_field(child)
		if found != null:
			return found
	return null


func _find_field(node: Node) -> Node:
	if node.get_script() != null and str(node.get_script().resource_path).ends_with("BattleField.gd"):
		return node
	for c: Node in node.get_children():
		var found := _find_field(c)
		if found != null:
			return found
	return null


## 進度前進後把詳情卡帶到新解鎖的關卡。
## 否則通關第 1 關、第 2 關解鎖了，詳情卡還停在 01，玩家會以為沒生效。
## 注意：只在玩家自己按「前往第 N 關」時才移動，勝利不再自動跳關。
func _sync_selection_to_progress() -> void:
	if _stage == null:
		return
	var current := int(_stage.get("current_stage_index"))
	if current > _selected_index:
		_selected_index = current


func _on_grind_pressed(stage_id: String) -> void:
	if _busy:
		return
	# 先擋體力：不足時掃蕩會回「runs=0、wins=0」的空結果，
	# 結算彈窗就變成「勝利 0 場」——那不是資訊，是雜訊。
	# 這裡直接擋掉並在畫面中央飄紅字，玩家一眼就知道是體力問題。
	if not _has_battle_stamina():
		_dismiss_result_modal_and_warn("戰鬥體力不足")
		return
	_busy = true

	var summary: Dictionary = _battle.call("grind_stage", stage_id, _sweep_runs) as Dictionary
	_busy = false

	# 掃蕩中途把體力耗光：同樣不顯示「勝利 0 場」。
	if int(summary.get("runs", 0)) == 0:
		# 0 場的原因不只「體力不足」（也可能是入場資源不足）：
		# 有 stopped_reason 就照實顯示，沒有才退回體力提示。
		var stopped := str(summary.get("stopped_reason", ""))
		_dismiss_result_modal_and_warn(stopped if stopped != "" else "戰鬥體力不足")
		return

	if not bool(summary.get("ok", true)):
		var reason := str(summary.get("reason", "掃蕩失敗"))
		# 體力不足是最常見的卡點：不要只丟一句 toast，直接給兩條出路。
		if reason.contains("體力"):
			# 兩條出路都給：烹飪（變強）與挖礦（換資源）。
			var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
			if shell != null and shell.has_method("show_battle_result"):
				var modal_lines: Array = [
					"目前體力 %d / %d，打一場需要 1 點。" % [
						int(_battle.call("get_battle_energy")) if _battle != null else 0,
						int(_battle.call("get_battle_energy_max")) if _battle != null else 0,
					],
					"等它回復，或先去別的地方賺資源提升戰力。",
				]
				var modal: Control = load("res://scripts/ui/modals/BattleResultModal.gd").new()
				modal.call("setup", "戰鬥體力不足", modal_lines, "lose",
					"前往廚房烹飪", func() -> void: goto("cook"))
				modal.call("add_action", "前往礦坑挖礦", func() -> void: goto("mine"))
				shell.call("show_modal", modal)
			else:
				toast("戰鬥體力不足")
			_refresh()
			return
		toast(reason)
		_refresh()
		return

	var runs := int(summary.get("runs", 0))
	var wins := int(summary.get("wins", 0))
	var drops: Dictionary = summary.get("total_drops", {})

	# 掃蕩一律停在「當前選取的關卡」：不論成功或中途戰敗都不換關。
	# 掃蕩是重複刷同一個關卡的手段，自動跳關會讓玩家下次點掃蕩時
	# 莫名其妙打到另一關（而且剛跳過去通常還打不動）。
	if bool(summary.get("lost", false)):
		# 掃蕩未通過：自動退回前一關（N-1），並在關卡資訊區留下提示橫幅，
		# 告訴玩家「是哪一關打不動、建議戰力多少、下一步去哪變強」。
		_apply_sweep_fallback(stage_id, runs, wins)
		toast("掃蕩第 %d 場戰敗，已退回第 %d 關（勝 %d 場）" % [
			runs, _selected_index + 1, wins])
		_refresh()
		return

	# 掃蕩戰報用彈窗而不是 toast：連續碾壓 5 場的成果值得看清楚，
	# 而且玩家會想確認「有沒有打到 Boss 關」。
	var lines: Array[String] = [
		"勝利 %d 場　·　獲得：%s" % [wins, _drops_summary(drops)],
	]
	var boss_runs := int(summary.get("boss_runs", 0))
	if boss_runs > 0:
		lines.append("★ 包含 Boss 關卡加成（%d 場）" % boss_runs)
	# 體力藥水：統一金色飄字（與釣魚幸運魚同一套回饋語言）。
	var potions := int(summary.get("potions", 0))
	if potions > 0:
		lines.append("體力藥水 ×%d（回復 %d 體力）" % [potions, int(summary.get("potion_energy", 0))])
		if shell_for_float() != null:
			FloatingText.spawn_center_top(shell_for_float(),
				"體力藥水 ×%d　+%d 體力" % [potions, int(summary.get("potion_energy", 0))], UIStyle.GOLD)
	battle_result(
		"掃蕩完成！連續碾壓 %d 場" % runs, lines, "win",
		"繼續掃蕩", Callable(self, "_on_grind_pressed").bind(stage_id)
	)
	_refresh()


## 關掉目前的結算彈窗，並在畫面中央飄一行紅字。
## 掃蕩戰敗 → 退回 N-1 關並記下提示資料。
## 只在還有前一關時退；第 1 關戰敗就原地留提示（沒有 N-1 可退）。
func _apply_sweep_fallback(stage_id: String, runs: int, wins: int) -> void:
	var failed_index := int(_stage.call("get_stage_index", stage_id))
	if failed_index < 0:
		failed_index = _selected_index
	var back_index := maxi(0, failed_index - 1)
	_sweep_fallback = {
		"failed_index": failed_index,
		"back_index": back_index,
		"power": _recommended_power(stage_id),
		"runs": runs,
		"wins": wins,
	}
	_selected_index = back_index


## 該關卡的建議戰力：以「時間內打完全部血量」所需 DPS 回推。
## 用關卡自己的 clear_seconds，而不是玩家目前 DPS，否則建議值會隨玩家變動。
func _recommended_power(stage_id: String) -> int:
	if _battle == null or _stage == null:
		return 0
	var stage_data: Dictionary = _stage.call("get_stage_by_id", stage_id) as Dictionary
	if stage_data.is_empty():
		return 0
	var clear_seconds := maxf(1.0, float(stage_data.get("clear_seconds", 60)))
	var preview: Dictionary = _battle.call("preview_battle", stage_id) as Dictionary
	var total_hp := float(preview.get("total_enemy_hp", 0.0))
	if total_hp <= 0.0:
		return 0
	var required_dps := total_hp / clear_seconds
	var player_hp := float(preview.get("player_max_hp", 0.0))
	return int(ceil(required_dps * 1.15 + player_hp / 10.0))


## 關掉目前的結算彈窗，並在畫面中央飄一行紅字。
## 掃蕩是從結算彈窗的「繼續掃蕩」按的，所以一定要先關掉那個彈窗，
## 否則玩家看到的還是「上一場勝利」的舊資訊，飄字也會被彈窗蓋住。
func _dismiss_result_modal_and_warn(text: String) -> void:
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell != null and shell.has_method("dismiss_result_modal"):
		shell.call("dismiss_result_modal")
		shell.call("show_center_warning", text)
	else:
		toast(text)
	_refresh()


func shell_for_float() -> Node:
	return get_tree().get_first_node_in_group(UIBridge.GROUP)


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
	# 挑戰成功：掃蕩退關提示已完成任務，自動隱藏。
	_sweep_fallback = {}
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
