extends PanelContainer

## ============================================================================
## DragToolChip.gd — 「按住拖曳到目標、放開施放」的道具晶片
##
## 為什麼不用 Button：Button 的 pressed 只在放開時觸發，拿不到拖曳軌跡。
## 這裡自己接 _gui_input，把「按下 → 移動 → 放開」三段都往外送，
## 由頁面決定要預覽什麼、放開時要不要真的施放。
##
## 手勢規則：
##   1. 在晶片上按下（Press）→ 進入拖曳，通知外部開始預覽
##   2. 手指移動 → 外部即時更新範圍預覽（並鎖���頁面捲動）
##   3. 在任何地方放開（Release）→ 外部判斷落點有沒有效
##      落點在目標區 → 施放；落回晶片或無效區 → 取消、不消耗
## ============================================================================

signal drag_started(card: Control)
signal drag_moved(card: Control, global_pos: Vector2)
signal drag_released(card: Control, global_pos: Vector2)
## 按了但沒拖（純點擊）——給「點一下切換模式」的用法。
signal tapped(card: Control)

## 振幅：手指移動超過這個距離才算「開始拖曳」，
## 避免只是點一下晶片就誤觸發施放。
const DRAG_THRESHOLD: float = 12.0

var _pressed: bool = false
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
## 拖曳中且尚未放開時為 true：頁面用它判斷「現在要吃掉全域事件」。
var active: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func is_dragging() -> bool:
	return _dragging


## 頁面在 _input 攔到放開事件後呼叫：把晶片自己恢復成「沒按」的狀態。
## 不放開的話，下一次按下的 pressed 判斷會被永遠鎖住（晶片以為還按著）。
func reset_state() -> void:
	_pressed = false
	_dragging = false
	active = false


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_pressed = true
			_dragging = false
			active = false
			_press_pos = mb.global_position
			accept_event()
			return
		if not _pressed:
			return
		var was_dragging := _dragging
		_pressed = false
		_dragging = false
		active = false
		if was_dragging:
			drag_released.emit(self, mb.global_position)
		else:
			tapped.emit(self)
		accept_event()
		return

	if event is InputEventMouseMotion and _pressed:
		var mm := event as InputEventMouseMotion
		if not _dragging and mm.global_position.distance_to(_press_pos) > DRAG_THRESHOLD:
			_dragging = true
			active = true
			drag_started.emit(self)
		if _dragging:
			drag_moved.emit(self, mm.global_position)
			accept_event()
