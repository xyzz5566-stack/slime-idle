extends Control

## ============================================================================
## ManualBattleView.gd — 任務 6-3 補完：把 BattleField 真正掛進主 UI
##
## 為什麼需要這一支：
##   BattleField.gd（6-1）與 RunSkillPool.gd（6-2）都已完成，但一直沒有
##   任何頁面實例化它 —— 玩家只能看 BattleView 的自動重播，玩不到
##   「拖曳移動 + 自動射擊」。這裡負責把場地接上真實輸入與結束流程。
##
## 分層：
##   本節點（全螢幕 Control，吃輸入）→ BattleField（Node2D，畫場地與投射物）
## 數值仍全部由 BattleField / BattleSystem 決定，這裡不重算傷害。
## ============================================================================

signal finished(cleared: bool)

const BattleFieldScript := preload("res://scripts/BattleField.gd")

var _field: Node2D = null
var _stage_id: String = ""
var _stage_name: String = ""
var _aim_visible: bool = false
var _touch_index: int = -1
var _dragging: bool = false
var _exit_btn: Button = null
var _hud: Label = null
var _ended: bool = false


func setup(new_stage_name: String, stage_id: String) -> void:
	_stage_name = new_stage_name
	_stage_id = stage_id


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# 背景：蓋掉下面的頁面，與 BattleView 同一套語言。
	var bg := ColorRect.new()
	bg.color = Color("#0b1620")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_field = BattleFieldScript.new()
	add_child(_field)
	_field.call("setup", _stage_id, {})
	_field.connect("field_cleared", _on_cleared)

	_build_hud()
	set_process(true)


func _build_hud() -> void:
	var title := UIStyle.label("手動戰鬥　·　%s" % _stage_name, 30, UIStyle.TEXT_LIGHT)
	title.position = Vector2(48, 48)
	add_child(title)

	_hud = UIStyle.label("拖曳左下搖桿移動　·　放開自動射擊最近敵人", 24, UIStyle.TEXT_MUTED)
	_hud.position = Vector2(48, 96)
	add_child(_hud)

	_exit_btn = UIStyle.button("離開", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_exit_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_exit_btn.offset_left = -180
	_exit_btn.offset_right = -40
	_exit_btn.offset_top = 40
	_exit_btn.offset_bottom = 116
	_exit_btn.pressed.connect(_finish.bind(false))
	add_child(_exit_btn)

	# 自動瞄準指示線：由這一層畫在最上面，避免被場地遮住。
	set_process(true)


func get_field() -> Node2D:
	return _field


# ---------------------------------------------------------------------------
# 輸入：單指拖曳 → 虛擬搖桿
# ---------------------------------------------------------------------------

func _joystick_origin() -> Vector2:
	var h := size.y
	return Vector2(210.0, h - 300.0)


func _gui_input(event: InputEvent) -> void:
	if _field == null:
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
	if _hud != null:
		_hud.text = "剩餘 %d 隻　·　拖曳移動、放開自動射擊" % int(_field.call("get_alive_count"))
	_update_aim()
	queue_redraw()


## 瞄準線：站定且有目標時，從玩家指向最近敵人。
func _update_aim() -> void:
	if _field == null or _dragging:
		_aim_visible = false
		return
	var target: Dictionary = _field.call("get_nearest_enemy")
	_aim_visible = not target.is_empty()


func _draw() -> void:
	if _field == null or not _aim_visible:
		return
	var target: Dictionary = _field.call("get_nearest_enemy")
	if target.is_empty():
		return
	var from: Vector2 = _field.get("player_pos")
	var to: Vector2 = target.get("pos", Vector2.ZERO)
	draw_line(from, to, Color(1.0, 0.82, 0.4, 0.45), 3.0)
	draw_circle(to, 14.0, Color(1.0, 0.82, 0.4, 0.65))


func _on_cleared() -> void:
	if _ended:
		return
	_hud.text = "全部擊倒！"
	_finish(true)


func _finish(cleared: bool) -> void:
	if _ended:
		return
	_ended = true
	_release()
	finished.emit(cleared)
	queue_free()


## 供測試/外部套用局內三選一技能。
func apply_run_skills(mods: Dictionary) -> void:
	if _field != null and _field.has_method("apply_run_skills"):
		_field.call("apply_run_skills", mods)
