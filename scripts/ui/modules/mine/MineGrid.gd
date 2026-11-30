extends Control

## ============================================================================
## MineGrid.gd — 礦坑格狀視圖（自繪，v2）
##
## v2 的礦坑是「7 條各自向下的坑道」：
##   每一欄有自己的深度 column_depth[x]，玩家選要往下挖哪一欄。
##   畫面上只顯示目前視窗（VISIBLE_ROWS 列），以 top_y 為起點。
##
## 為什麼不用 7000 個 Button：7×1000 個 Control 會讓 Web 版明顯卡頓。
## 這裡只畫可見視窗內的格子。
## ============================================================================

signal cell_pressed(x: int, y: int)
signal view_changed(top_y: int)

const VISIBLE_ROWS: int = 7

const COLOR_DUG := Color("#1b2b36")
const COLOR_REACHABLE := Color("#274b5f")
const COLOR_DEEP := Color("#12222e")
const COLOR_GRID := Color("#0b1720")
const COLOR_OBSIDIAN := Color("#0f172a")

var system: Node = null
var top_y: int = 0
var selected: Vector2i = Vector2i(-1, -1)
var mode: String = "dig"

var _cell_size: float = 0.0
var _origin: Vector2 = Vector2.ZERO


func _ready() -> void:
	custom_minimum_size = Vector2(0, 560)
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	resized.connect(_recalc_layout)


func _recalc_layout() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	_cell_size = minf(w / 7.0, h / float(VISIBLE_ROWS))
	_origin = Vector2(
		(w - _cell_size * 7.0) * 0.5,
		(h - _cell_size * float(VISIBLE_ROWS)) * 0.5
	)


func set_top_row(new_top: int) -> void:
	var clamped := maxi(0, new_top)
	if clamped == top_y:
		return
	top_y = clamped
	view_changed.emit(top_y)
	queue_redraw()


func scroll_rows(delta_rows: int) -> void:
	set_top_row(top_y + delta_rows)


## 挖完一格後把視窗跟著往下帶（保持目標欄位可見）。
func follow_deepest() -> void:
	if system == null:
		return
	var deepest := int(system.call("get_deepest_dug"))
	var target := deepest - VISIBLE_ROWS + 3
	if target > top_y:
		set_top_row(target)
	elif deepest < top_y:
		set_top_row(maxi(0, deepest - 2))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll_rows(-1)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			scroll_rows(1)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var hit := _cell_at(mb.position)
			if hit.x >= 0:
				selected = hit
				cell_pressed.emit(hit.x, hit.y)
				queue_redraw()
			accept_event()


func _cell_at(pos: Vector2) -> Vector2i:
	if _cell_size <= 0.0:
		return Vector2i(-1, -1)
	var local := pos - _origin
	if local.x < 0.0 or local.y < 0.0:
		return Vector2i(-1, -1)
	if local.y >= _cell_size * float(VISIBLE_ROWS):
		return Vector2i(-1, -1)
	var cx := int(floor(local.x / _cell_size))
	var cy := int(floor(local.y / _cell_size))
	if cx < 0 or cx > 6:
		return Vector2i(-1, -1)
	return Vector2i(cx, top_y + cy)


func _draw() -> void:
	if system == null or _cell_size <= 0.0:
		_recalc_layout()
		if _cell_size <= 0.0:
			return

	draw_rect(Rect2(Vector2.ZERO, size), COLOR_GRID, true)

	for cy in range(VISIBLE_ROWS):
		var y := top_y + cy
		for cx in range(7):
			var rect := Rect2(
				_origin + Vector2(cx * _cell_size, cy * _cell_size),
				Vector2(_cell_size, _cell_size)
			)
			_draw_cell(rect, cx, y)

	_draw_depth_marker()


func _draw_cell(rect: Rect2, x: int, y: int) -> void:
	var inset := rect.grow(-1.5)
	var dug_state := int(system.get("STATE_DUG"))
	var reachable_state := int(system.get("STATE_REACHABLE"))

	# 已挖過：暗色空洞
	if bool(system.call("is_dug", x, y)):
		draw_rect(inset, COLOR_DUG, true)
		draw_circle(inset.get_center(), _cell_size * 0.08, Color(0, 0, 0, 0.35))
		return

	var state := int(system.call("cell_state", x, y))
	var is_obsidian := bool(system.call("cell_is_obsidian", x, y))
	var tint := Color(str(system.call("cell_color", x, y)))

	if state == reachable_state:
		# 這一欄的下一格：可以點
		draw_rect(inset, COLOR_REACHABLE.lerp(tint, 0.35), true)
		draw_rect(inset, tint.lightened(0.15), false, 3.0)
		var c := inset.get_center()
		var r := _cell_size * 0.12
		draw_colored_polygon(
			PackedVector2Array([
				c + Vector2(0, -r), c + Vector2(r, 0),
				c + Vector2(0, r), c + Vector2(-r, 0),
			]),
			tint
		)
		if is_obsidian:
			_draw_cross(inset, Color("#ef4444"))
	else:
		# 還沒到：看得出類型但不能點
		draw_rect(inset, COLOR_DEEP.lerp(tint, 0.22), true)
		if is_obsidian:
			draw_rect(inset, COLOR_OBSIDIAN, true)
			_draw_cross(inset, Color("#64748b"))

	# 選取框
	if selected.x == x and selected.y == y:
		draw_rect(inset, Color("#ffd166"), false, 3.0)


func _draw_cross(rect: Rect2, color: Color) -> void:
	var m := rect.grow(-_cell_size * 0.28)
	draw_line(m.position, m.position + m.size, color, 2.0)
	draw_line(Vector2(m.position.x + m.size.x, m.position.y), Vector2(m.position.x, m.position.y + m.size.y), color, 2.0)


func _draw_depth_marker() -> void:
	var font := UIStyle.get_font()
	draw_string(
		font,
		_origin + Vector2(6, -6),
		"%d m" % top_y,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		Color("#7c8b99")
	)
