extends UIPage

const PageHelpModalScript := preload("res://scripts/ui/modals/PageHelpModal.gd")
const StageDropBarScript := preload("res://scripts/ui/modules/stage/StageDropBar.gd")
const StageSweepHelperScript := preload("res://scripts/ui/modules/stage/StageSweepHelper.gd")
const StageRunOutcomeHelperScript := preload("res://scripts/ui/modules/stage/StageRunOutcomeHelper.gd")
const StageCardsScript := preload("res://scripts/ui/modules/stage/StageCards.gd")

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


func make_header_action() -> Control:
	var btn := UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	btn.custom_minimum_size = Vector2(56, 56)
	btn.pressed.connect(func() -> void:
		var modal: Control = PageHelpModalScript.new()
		modal.setup("stage", "戰鬥", [
			"左邊虛擬搖桿拖曳移動，放開就停。",
			"每通關 1 小關從三張卡裡選一張強化。",
			"打通第 7 小關首領即算完整通關；中途陣亡依比例領取保底掉落。",
		])
		var root := get_node_or_null("/root/UIRoot")
		if root != null and root.has_method("show_modal"):
			root.call("show_modal", modal)
	)
	return btn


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
