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
## 場中央提示（傳送門讀條／寶箱倒數）。
var _center_hint: Label = null
## 開箱跳字期間不讓 _update_center_hint 把提示關掉。
var _hint_locked: bool = false
## 剛清空的小關編號（傳送門階段 HUD 用，避免顯示下一關編號）。
var _last_cleared_wave: int = 1
## 第 1～6 小關清怪後：等待玩家站進傳送門讀條。
var _awaiting_portal: bool = false
## 第 7 小關首領擊破後：等待寶箱自動開啟。
var _awaiting_chest: bool = false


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
	_field.connect("portal_charged", _on_portal_charged)
	_field.connect("chest_opened", _on_chest_opened)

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

	_center_hint = UIStyle.label("", 30, UIStyle.GOLD)
	_center_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_center_hint.set_anchors_preset(Control.PRESET_CENTER)
	_center_hint.offset_left = -320
	_center_hint.offset_right = 320
	_center_hint.offset_top = 60
	_center_hint.offset_bottom = 200
	_center_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center_hint.visible = false
	add_child(_center_hint)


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
		if _awaiting_portal:
			_hud.text = "第 %d / %d 關已清空 · 前往傳送門" % [_last_cleared_wave, _max_waves]
			_hud.add_theme_color_override("font_color", UIStyle.MINT)
		elif _awaiting_chest:
			_hud.text = "首領擊破 · 寶箱自動開啟中"
			_hud.add_theme_color_override("font_color", UIStyle.GOLD)
		elif bool(_run_mgr.call("is_boss_wave")):
			_hud.text = "BOSS 決戰（第 %d / %d 關）· 剩餘 %d 隻" % [wave, _max_waves, alive]
			_hud.add_theme_color_override("font_color", UIStyle.CORAL)
		else:
			_hud.text = "第 %d / %d 關 · 剩餘 %d 隻" % [wave, _max_waves, alive]
			_hud.add_theme_color_override("font_color", UIStyle.GOLD)
	_update_center_hint()
	_update_aim()
	queue_redraw()


func _update_center_hint() -> void:
	if _center_hint == null:
		return
	if _hint_locked:
		return
	if _awaiting_portal and _field != null:
		var pct := int(round(float(_field.call("get_portal_progress")) * 100.0))
		_center_hint.text = "站進傳送門前往下一關\n蓄力 %d%%" % pct
		_center_hint.visible = true
	elif _awaiting_chest and _field != null:
		var remain := float(_field.call("get_chest_remaining"))
		_center_hint.text = "寶箱自動開啟…%.1f 秒" % remain
		_center_hint.visible = true
	else:
		_center_hint.visible = false


func _update_aim() -> void:
	if _field == null or _dragging or _draft_open or _awaiting_portal or _awaiting_chest:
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
	if _ended or _draft_open or _awaiting_portal or _awaiting_chest:
		return
	var cleared_wave := int(_run_mgr.get("current_wave"))
	_waves_cleared = maxi(_waves_cleared, cleared_wave)
	_hint_locked = false
	_last_cleared_wave = cleared_wave

	# 第 7 小關：首領倒下 → 原地掉寶箱，倒數 2 秒後自動開啟再結算。
	if cleared_wave >= _max_waves:
		_awaiting_chest = true
		var boss_pos: Vector2 = _field.get("last_boss_death_pos")
		if boss_pos == Vector2.ZERO:
			boss_pos = _field.call("portal_center")
		_field.call("spawn_chest", boss_pos)
		_field.set_process(true)
		return

	_run_mgr.call("advance_wave")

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
		# 三選一完成後不直接跳關：先在場中央開傳送門，站滿 1.5 秒才進下一關。
		_awaiting_portal = true
		_field.call("open_portal")
		_field.set_process(true)


## 傳送門讀條滿 → 真正切換到下一小關。
func _on_portal_charged() -> void:
	if _ended or not _awaiting_portal or _field == null:
		return
	_awaiting_portal = false
	_field.call("close_portal")
	if _center_hint != null:
		_center_hint.visible = false
	var next_wave := int(_run_mgr.get("current_wave"))
	var is_boss := bool(_run_mgr.call("is_boss_wave"))
	# 第 2～7 小關：血量沿用上一關結束時的 player_hp，不重置回滿。
	# 只有三選一拿到最大生命／治療類技能時，BattleField 才會依差額補血。
	_field.call("setup_wave", _stage_id, next_wave, is_boss, {"preserve_hp": true})
	_field.set_process(true)


## 首領寶箱自動開啟 → 跳字、結算勝利。
func _on_chest_opened() -> void:
	if _ended or not _awaiting_chest:
		return
	_awaiting_chest = false
	if _center_hint != null:
		_hint_locked = true
		_center_hint.text = "寶箱開啟！獲得通關獎勵！"
		_center_hint.add_theme_color_override("font_color", UIStyle.MINT)
		_center_hint.visible = true
	_run_mgr.call("advance_wave")
	# 讓開箱跳字與光效演完（0.8 秒）再結算，避免玩家只看到視窗。
	var tween := create_tween()
	tween.tween_interval(0.8)
	tween.tween_callback(func() -> void:
		if not is_instance_valid(self):
			return
		_finish(true))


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
