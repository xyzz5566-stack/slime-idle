extends UIPage

const PageHelpModalScript := preload("res://scripts/ui/modals/PageHelpModal.gd")
const StageDropBarScript := preload("res://scripts/ui/modules/stage/StageDropBar.gd")
const StageSweepHelperScript := preload("res://scripts/ui/modules/stage/StageSweepHelper.gd")
const StageRunOutcomeHelperScript := preload("res://scripts/ui/modules/stage/StageRunOutcomeHelper.gd")
const StageCardsScript := preload("res://scripts/ui/modules/stage/StageCards.gd")
const TerritoryQuickModalScript := preload("res://scripts/ui/modals/TerritoryQuickModal.gd")

var _stage: Node = null
var _battle: Node = null

var _hero_art: TextureRect = null
var _hero_placeholder: Label = null
var _hero_num: Label = null
var _hero_name: Label = null
var _hero_status: Label = null
var _detail_box: VBoxContainer = null
## 左側「01草原」展開區：選關（上一關／下一關）與黃色總覽都收在這裡。
var _stage_menu: VBoxContainer = null
var _stage_menu_open: bool = false
var _stage_menu_arrow: Label = null
var _menu_prev: Button = null
var _menu_next: Button = null
var _menu_overview: Button = null
var _carousel: Control = null
var _action_box: VBoxContainer = null
var _selected_index: int = 0
var _busy: bool = false
var _pending_sweep: bool = false
var _pending_manual: bool = false
var _energy_bar: ProgressBar = null
var _energy_label: Label = null
var _energy_countdown: Label = null
var _energy_hint: Label = null
var _bonus_hint: Label = null
var _wb_box: VBoxContainer = null
var _wb_open: bool = false
var _drop_bar = null
var _sweep = null
var _outcome = null
var _cards = null
var _sweep_fallback: Dictionary = {}

const SWEEP_RUNS: int = 5
var _sweep_runs: int = SWEEP_RUNS

## 深淵測試關：只透過標題列右上角的浮動泡泡進入，不列入一般關卡清單。
const ABYSS_STAGE_ID: String = "stage_abyss_test"


func make_header_action() -> Control:
	var btn := UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	btn.custom_minimum_size = Vector2(56, 56)
	btn.pressed.connect(func() -> void:
		var modal: Control = PageHelpModalScript.new()
		modal.setup("stage", "戰鬥", [
			"左邊虛擬搖桿拖曳移動，放開就停。",
			"每通關 1 小關從三張卡裡選一張強化。",
			"打通第 7 小關首領即算完整通關；中途陣亡依比例領取保底掉落。",
			"標題列「地盤」可不出頁就搶空地／收成；完整地圖再點「前往完整地盤」。",
			"右上小圖示列：設定（音效）、重看教學、音效開關，與玩法泡泡分開。",
		])
		var root := get_node_or_null("/root/UIRoot")
		if root != null and root.has_method("show_modal"):
			root.call("show_modal", modal)
	)
	return btn


## 深淵泡泡放在標題列最右（一般關卡清單不含它）。
## 「地盤」入口也放同一列：戰鬥時不必先跳頁就能看爭奪狀態、直接搶一格。
func build_header() -> HBoxContainer:
	var header := super() as HBoxContainer
	# 標題列本身已有彈性空白，泡泡直接附加就是最右（避開 UIRoot 右上圓形鍵保留區）。
	header.add_child(_make_territory_entry())
	header.add_child(_make_abyss_bubble())
	return header


## 地盤子入口：小顆圓角鍵，點開是輕量彈窗（狀態＋搶空地／收成＋前往完整地盤）。
func _make_territory_entry() -> Control:
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(104, 104)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var btn := Button.new()
	btn.text = "地盤"
	btn.add_theme_font_override("font", UIStyle.get_bold_font())
	btn.add_theme_font_size_override("font_size", UIStyle.fs(24))
	btn.add_theme_color_override("font_color", UIStyle.TEXT_DARK)
	btn.add_theme_color_override("font_hover_color", UIStyle.TEXT_DARK)
	btn.add_theme_color_override("font_pressed_color", UIStyle.TEXT_DARK)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("normal", UIStyle.panel(UIStyle.GOLD, 26, UIStyle.GOLD.darkened(0.25), 3))
	btn.add_theme_stylebox_override("hover", UIStyle.panel(UIStyle.GOLD.lightened(0.12), 26, UIStyle.GOLD, 4))
	btn.add_theme_stylebox_override("pressed", UIStyle.panel(UIStyle.GOLD.darkened(0.12), 26, UIStyle.GOLD.darkened(0.3), 3))
	btn.custom_minimum_size = Vector2(104, 64)
	btn.set_anchors_preset(Control.PRESET_CENTER)
	btn.pressed.connect(_on_territory_pressed)
	slot.add_child(btn)
	return slot


func _on_territory_pressed() -> void:
	var modal: Control = TerritoryQuickModalScript.new()
	modal.setup()
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var scene := get_tree().current_scene
		if scene != null:
			scene.add_child(modal)


## 暗紫色圓形浮動泡泡：標示「深淵」，點擊直接以手動出戰進入測試關。
func _make_abyss_bubble() -> Control:
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(104, 104)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var btn := Button.new()
	btn.text = "深淵"
	btn.add_theme_font_override("font", UIStyle.get_bold_font())
	btn.add_theme_font_size_override("font_size", UIStyle.fs(24))
	btn.add_theme_color_override("font_color", Color("#e9d5ff"))
	btn.add_theme_color_override("font_hover_color", Color("#f5edff"))
	btn.add_theme_color_override("font_pressed_color", Color("#d8b4fe"))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var base := Color("#3b1d63")
	var normal := UIStyle.panel(base, 52, Color("#a78bfa"), 4)
	normal.shadow_color = Color(0.42, 0.16, 0.75, 0.55)
	normal.shadow_size = 10
	var hover := UIStyle.panel(base.lightened(0.15), 52, Color("#c4b5fd"), 5)
	hover.shadow_color = Color(0.42, 0.16, 0.75, 0.65)
	hover.shadow_size = 12
	var pressed := UIStyle.panel(base.darkened(0.15), 52, Color("#8b5cf6"), 4)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.custom_minimum_size = Vector2(104, 104)
	btn.pressed.connect(_on_abyss_pressed)
	slot.add_child(btn)
	# 進樹後才建立 tween（未進樹的節點拿不到 SceneTree）。
	slot.tree_entered.connect(_start_abyss_float.bind(slot, btn))
	return slot


## 上下浮動：只動按鈕位置，容器版面不受影響。
func _start_abyss_float(slot: Control, btn: Button) -> void:
	if not is_instance_valid(slot) or not is_instance_valid(btn):
		return
	var tween := slot.create_tween()
	tween.set_loops()
	tween.tween_property(btn, "position:y", -6.0, 1.1).set_trans(Tween.TRANS_SINE)
	tween.tween_property(btn, "position:y", 4.0, 1.1).set_trans(Tween.TRANS_SINE)


func _on_abyss_pressed() -> void:
	_on_abyss_manual_battle()


func _on_abyss_manual_battle() -> void:
	if _busy:
		return
	var gate: Dictionary = _gate_for_stage(ABYSS_STAGE_ID)
	if not bool(gate.get("ok", false)):
		_dismiss_result_modal_and_warn(str(gate.get("reason", "無法挑戰")))
		return
	_outcome.manual_battle(ABYSS_STAGE_ID)


## 以關卡 id 檢查能否出戰（不依賴目前選取索引，深淵不進清單）。
func _gate_for_stage(stage_id: String) -> Dictionary:
	var gate := {"ok": false, "reason": "無法挑戰", "stage_id": stage_id}
	if _stage == null or stage_id.is_empty():
		return gate
	var can: Dictionary = _stage.call("can_challenge", stage_id) as Dictionary
	gate["ok"] = bool(can.get("ok", false))
	gate["reason"] = str(can.get("reason", "無法挑戰"))
	if bool(gate["ok"]) and not stage_ignores_stamina(stage_id) and not _has_battle_stamina():
		gate["ok"] = false
		gate["reason"] = "戰鬥體力不足"
	return gate


## 關卡是否免體力（stamina_cost <= 0）；缺少欄位時預設 1，維持一般關卡扣體力。
func stage_ignores_stamina(stage_id: String) -> bool:
	if stage_id.is_empty() or _stage == null:
		return false
	var data: Dictionary = _stage.call("get_stage_by_id", stage_id) as Dictionary
	if data.is_empty():
		return false
	return int(data.get("stamina_cost", 1)) <= 0


func _build_body() -> void:
	_stage = get_node_or_null("/root/StageSystem")
	_battle = get_node_or_null("/root/BattleSystem")

	_drop_bar = StageDropBarScript.new()
	_drop_bar.setup(self)
	_sweep = StageSweepHelperScript.new()
	_sweep.setup(self)
	_outcome = StageRunOutcomeHelperScript.new()
	_outcome.setup(self)
	_cards = StageCardsScript.new()
	_cards.setup(self)

	build_header()
	_cards.build_energy_card()
	_cards.build_weekly_boss_card()
	content().add_child(_cards.build_top_block())
	content().add_child(_cards.build_carousel_card())
	_cards.build_actions_box()
	_refresh()
	enable_scroll()
	# 戰鬥頁：按住卡片／標籤／空白處都能上下拖曳捲頁。
	enable_blank_drag_scroll()
	_soften_mouse(content())


func on_page_shown() -> void:
	_sync_selection_to_progress()
	_refresh()
	_cards.refresh_weekly_boss()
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


func request_manual_battle_on_show() -> void:
	_pending_manual = true


func request_sweep_on_show() -> void:
	_pending_sweep = true


func _refresh_weekly_boss() -> void:
	_cards.refresh_weekly_boss()


func _process(_delta: float) -> void:
	if _battle != null and _energy_hint != null:
		_cards.refresh_energy_countdown()
		_cards.refresh_energy_hint()


func _refresh() -> void:
	_cards.refresh_energy()
	_cards.refresh_hero()
	_drop_bar.refresh(_stage.call("get_stage_by_index", _selected_index) as Dictionary if _stage != null else {})
	_cards.refresh_detail()
	_cards.refresh_carousel()
	_cards.refresh_stage_menu()


func _has_battle_stamina() -> bool:
	return _sweep.has_stamina()


func _challenge_gate(index: int) -> Dictionary:
	var stage_id := ""
	if _stage != null:
		var data: Dictionary = _stage.call("get_stage_by_index", index) as Dictionary
		stage_id = str(data.get("id", ""))
	var gate := {"ok": false, "reason": "無法挑戰", "stage_id": stage_id}
	if stage_id.is_empty():
		return gate

	var free_stage := stage_ignores_stamina(stage_id)
	var cleared_through := int(_stage.get("highest_cleared"))
	if index <= cleared_through and bool(_stage.call("is_stage_unlocked", index)) \
			and (free_stage or _has_battle_stamina()):
		gate["ok"] = true
		gate["reason"] = ""
		return gate

	var can: Dictionary = _stage.call("can_challenge", stage_id) as Dictionary
	gate["ok"] = bool(can.get("ok", false))
	gate["reason"] = str(can.get("reason", "無法挑戰"))
	if bool(gate["ok"]) and not free_stage and not _has_battle_stamina():
		gate["ok"] = false
		gate["reason"] = "戰鬥體力不足"
	return gate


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


func _on_prev_stage_pressed() -> void:
	if _busy or _stage == null:
		return
	var prev_index := int(_stage.call("get_adjacent_main_stage_index", _selected_index, -1))
	if prev_index < 0:
		return
	_selected_index = prev_index
	_sweep_fallback = {}
	_refresh()


func _on_next_stage_pressed() -> void:
	if _busy or _stage == null:
		return
	var next_index := int(_stage.call("get_adjacent_main_stage_index", _selected_index, 1))
	if next_index < 0:
		return
	if not bool(_stage.call("is_stage_unlocked", next_index)):
		return
	_selected_index = next_index
	_sweep_fallback = {}
	_refresh()


func _on_manual_battle_pressed(stage_id: String) -> void:
	_outcome.manual_battle(stage_id)


func _on_grind_pressed(stage_id: String) -> void:
	_sweep.run_grind(stage_id)


func _on_fight_pressed(stage_id: String) -> void:
	if _busy:
		return
	var gate := _challenge_gate(_selected_index)
	if not bool(gate.get("ok", false)):
		_dismiss_result_modal_and_warn(str(gate.get("reason", "無法挑戰")))
		return
	_busy = true

	var result: Dictionary = _battle.call(
		"fight_stage", stage_id, {"record_events": true}) as Dictionary
	_busy = false

	if not bool(result.get("ok", false)):
		_show_result(result)
		_refresh()
		return

	_play_battle(result)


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

	var level_before := _slime_level()
	shell.call("show_battle_view", _stage_name(result), enemy_list, result,
		func() -> void:
			if _slime_level() > level_before:
				_show_run_level_up(shell, _slime_level() - level_before)
			_show_result(result)
			_refresh()
	)


func _slime_level() -> int:
	return _outcome.slime_level()


func _show_run_level_up(shell: Node, gained: int) -> void:
	_outcome.show_run_level_up(shell, gained)


func _sync_selection_to_progress() -> void:
	if _stage == null:
		return
	var current := int(_stage.get("current_stage_index"))
	if current > _selected_index:
		_selected_index = current
	if not bool(_stage.call("is_main_stage_index", _selected_index)):
		var fallback := int(_stage.call("get_closest_main_stage_index", _selected_index))
		if fallback < 0:
			fallback = int(_stage.call("get_adjacent_main_stage_index", _selected_index, -1))
		if fallback >= 0:
			_selected_index = fallback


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
	_outcome.show_result(result)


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


## 純展示容器（面板、盒狀排版、背景、圖片）不吃滑鼠按住事件，
## 讓拖曳與觸控滑動穿過它們到達捲動層；按鈕等互動元件維持原樣。
func _soften_mouse(node: Node) -> void:
	if node is Control and not (node is BaseButton) and not bool(node.get_meta("no_drag_scroll", false)):
		var c := node as Control
		if c is PanelContainer or c is BoxContainer or c is MarginContainer or c is ColorRect or c is TextureRect or c is CenterContainer:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in node.get_children():
		_soften_mouse(child)
