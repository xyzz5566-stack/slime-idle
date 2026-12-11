extends Control

signal finished(cleared: bool)

const BattleFieldScript := preload("res://scripts/BattleField.gd")
const RunManagerScript := preload("res://scripts/manual_run/ManualRunManager.gd")
const DraftModalScript := preload("res://scripts/manual_run/RunDraftModal.gd")

var _field: Node2D = null
var _run_mgr: RefCounted = null
var _stage_id: String = ""
var _stage_name: String = ""
var _aim_visible: bool = false
var _touch_index: int = -1
var _dragging: bool = false
var _exit_btn: Button = null
var _hud: Label = null
var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _ended: bool = false
var _draft_open: bool = false
var _waves_cleared: int = 0
var _max_waves: int = 7
var _draft_modal: Control = null


func setup(new_stage_name: String, stage_id: String) -> void:
	_stage_name = new_stage_name
	_stage_id = stage_id


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color("#0b1620")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_run_mgr = RunManagerScript.new()
	_run_mgr.call("start_run")
	_waves_cleared = 0

	_field = BattleFieldScript.new()
	add_child(_field)
	_field.call("setup_wave", _stage_id, 1, false, {})
	_field.connect("field_cleared", _on_wave_cleared)
	_field.connect("player_died", _on_player_died)

	_build_hud()
	set_process(true)


func _build_hud() -> void:
	var title := UIStyle.label("手動出戰 · %s" % _stage_name, 30, UIStyle.TEXT_LIGHT)
	title.position = Vector2(48, 48)
	add_child(title)

	_hud = UIStyle.label("第 1 / %d 關 · 拖曳移動、放開自動射擊" % _max_waves, 24, UIStyle.GOLD)
	_hud.position = Vector2(48, 96)
	add_child(_hud)

	_hp_bar = ProgressBar.new()
	_hp_bar.position = Vector2(48, 144)
	_hp_bar.custom_minimum_size = Vector2(540, 26)
	_hp_bar.show_percentage = false
	_hp_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_PANEL, 10))
	_hp_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT, 10))
	add_child(_hp_bar)

	_hp_label = UIStyle.label("", 22, UIStyle.TEXT_LIGHT)
	_hp_label.position = Vector2(604, 142)
	add_child(_hp_label)

	_exit_btn = UIStyle.button("撤退", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_exit_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_exit_btn.offset_left = -180
	_exit_btn.offset_right = -40
	_exit_btn.offset_top = 40
	_exit_btn.offset_bottom = 116
	_exit_btn.pressed.connect(_finish.bind(false))
	add_child(_exit_btn)


func get_field() -> Node2D:
	return _field


func get_waves_cleared() -> int:
	return _waves_cleared


func get_max_waves() -> int:
	return _max_waves


func _joystick_origin() -> Vector2:
	var h := size.y
	return Vector2(210.0, h - 300.0)


func _gui_input(event: InputEvent) -> void:
	if _field == null or _draft_open:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _touch_index < 0:
			_touch_index = t.index
			_dragging = true
			_apply_drag(t.position)
			accept_event()
		elif not t.pressed and (t.index == _touch_index or _touch_index < 0):
			_touch_index = -1
			_release()
			accept_event()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _dragging and (d.index == _touch_index or _touch_index < 0):
			_apply_drag(d.position)
			accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_apply_drag(mb.position)
			else:
				_release()
	elif event is InputEventMouseMotion:
		if _dragging:
			_apply_drag((event as InputEventMouseMotion).position)


func _apply_drag(pos: Vector2) -> void:
	var offset := pos - _joystick_origin()
	_field.call("set_joystick", offset)
	_aim_visible = offset.length() > 1.0


func _release() -> void:
	_dragging = false
	if _field != null:
		_field.call("release_joystick")
	_aim_visible = false


func is_dragging() -> bool:
	return _dragging


func _process(_delta: float) -> void:
	if _field == null or _ended:
		return
	if _hp_bar != null and _hp_label != null:
		var cur := float(_field.get("player_hp"))
		var mx := maxf(1.0, float(_field.get("player_max_hp")))
		_hp_bar.max_value = mx
		_hp_bar.value = cur
		_hp_label.text = "生命 %d / %d" % [int(ceil(cur)), int(ceil(mx))]
	if _hud != null and not _draft_open:
		var wave := int(_run_mgr.get("current_wave"))
		var alive := int(_field.call("get_alive_count"))
		if bool(_run_mgr.call("is_boss_wave")):
			_hud.text = "BOSS 決戰（第 %d / %d 關）· 剩餘 %d 隻" % [wave, _max_waves, alive]
			_hud.add_theme_color_override("font_color", UIStyle.CORAL)
		else:
			_hud.text = "第 %d / %d 關 · 剩餘 %d 隻" % [wave, _max_waves, alive]
			_hud.add_theme_color_override("font_color", UIStyle.GOLD)
	_update_aim()
	queue_redraw()


func _update_aim() -> void:
	if _field == null or _dragging or _draft_open:
		_aim_visible = false
		return
	var target: Dictionary = _field.call("get_nearest_enemy")
	_aim_visible = not target.is_empty()


func _draw() -> void:
	if _field == null or not _aim_visible or _draft_open:
		return
	var target: Dictionary = _field.call("get_nearest_enemy")
	if target.is_empty():
		return
	var from: Vector2 = _field.get("player_pos")
	var to: Vector2 = target.get("pos", Vector2.ZERO)
	draw_line(from, to, Color(1.0, 0.82, 0.4, 0.45), 3.0)
	draw_circle(to, 14.0, Color(1.0, 0.82, 0.4, 0.65))


func _on_wave_cleared() -> void:
	if _ended or _draft_open:
		return
	var cleared_wave := int(_run_mgr.get("current_wave"))
	_waves_cleared = maxi(_waves_cleared, cleared_wave)
	_run_mgr.call("advance_wave")

	if bool(_run_mgr.call("is_run_complete")):
		if _hud != null:
			_hud.text = "7 關全通 · 首領擊破！"
		_finish(true)
		return

	var mods: Dictionary = _run_mgr.call("get_aggregate_stats") as Dictionary
	var wave_heal := float(mods.get("wave_heal", 0.0))
	if wave_heal > 0.0 and _field.has_method("heal_player_ratio"):
		_field.call("heal_player_ratio", wave_heal)

	_release()
	_draft_open = true
	_field.set_process(false)

	var cards: Array = _run_mgr.call("roll_three_cards")
	if cards.is_empty():
		_on_card_picked("")
		return

	if _draft_modal == null or not is_instance_valid(_draft_modal):
		_draft_modal = DraftModalScript.new()
		add_child(_draft_modal)
		_draft_modal.connect("card_selected", _on_card_picked)
	_draft_modal.call("show_draft", cleared_wave, cards)


func _on_card_picked(card_id: String) -> void:
	if not card_id.is_empty():
		_run_mgr.call("apply_card", card_id)
		var mods: Dictionary = _run_mgr.call("get_aggregate_stats") as Dictionary
		if _field != null and _field.has_method("apply_run_skills"):
			_field.call("apply_run_skills", mods)
	_draft_open = false
	if _field != null and not _ended:
		var next_wave := int(_run_mgr.get("current_wave"))
		var is_boss := bool(_run_mgr.call("is_boss_wave"))
		_field.call("setup_wave", _stage_id, next_wave, is_boss, {})
		_field.set_process(true)


func _on_player_died() -> void:
	if _ended:
		return
	if _hud != null:
		_hud.text = "史萊姆倒下了（通關 %d / %d 關）" % [_waves_cleared, _max_waves]
	_finish(false)


func _finish(cleared: bool) -> void:
	if _ended:
		return
	_ended = true
	_release()
	finished.emit(cleared)
	queue_free()


func apply_run_skills(mods: Dictionary) -> void:
	if _field != null and _field.has_method("apply_run_skills"):
		_field.call("apply_run_skills", mods)
