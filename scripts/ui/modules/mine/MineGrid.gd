extends Control

## ============================================================================
## MineGrid.gd — 礦坑格狀視圖（自繪，v2.1）
##
## v2.1 的礦坑是「全場統一深度」的 7 × N 視窗：
##   整張圖共用一個 map_top；玩家在視窗內自由探索（挖開相鄰格），
##   只有挖到「最下面那一列（推進列）」時，整個視窗才往下推一列。
##   所以這裡沒有自己的捲動狀態 —— 畫面完全跟著 MiningSystem.map_top 走。
## ============================================================================

signal cell_pressed(x: int, y: int)

const COLOR_DUG := Color("#1b2b36")
const COLOR_REACHABLE := Color("#274b5f")
const COLOR_DEEP := Color("#12222e")
const COLOR_GRID := Color("#0b1720")
const COLOR_OBSIDIAN := Color("#0f172a")
const COLOR_BOTTOM_ROW := Color("#3b2f1f")

var system: Node = null
var selected: Vector2i = Vector2i(-1, -1)
var mode: String = "dig"

var _cell_size: float = 0.0
var _origin: Vector2 = Vector2.ZERO


func _ready() -> void:
	custom_minimum_size = Vector2(0, 620)
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	resized.connect(_recalc_layout)


func _rows() -> int:
	if system != null and system.has_method("get_visible_rows"):
		return int(system.call("get_visible_rows"))
	return 8


func _top() -> int:
	if system != null:
		return int(system.get("map_top"))
	return 0


func _recalc_layout() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var rows := _rows()
	_cell_size = minf(w / 7.0, h / float(rows))
	_origin = Vector2(
		(w - _cell_size * 7.0) * 0.5,
		(h - _cell_size * float(rows)) * 0.5
	)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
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
	var rows := _rows()
	if local.y >= _cell_size * float(rows):
		return Vector2i(-1, -1)
	var cx := int(floor(local.x / _cell_size))
	var cy := int(floor(local.y / _cell_size))
	if cx < 0 or cx > 6:
		return Vector2i(-1, -1)
	return Vector2i(cx, _top() + cy)


func _draw() -> void:
	if system == null or _cell_size <= 0.0:
		_recalc_layout()
		if _cell_size <= 0.0:
			return

	draw_rect(Rect2(Vector2.ZERO, size), COLOR_GRID, true)

	var rows := _rows()
	var top := _top()
	var bottom := top + rows - 1

	for cy in range(rows):
		var y := top + cy
		for cx in range(7):
			var rect := Rect2(
				_origin + Vector2(cx * _cell_size, cy * _cell_size),
				Vector2(_cell_size, _cell_size)
			)
			_draw_cell(rect, cx, y, y == bottom)

	_draw_depth_marker(top, bottom)


func _draw_cell(rect: Rect2, x: int, y: int, is_bottom: bool) -> void:
	var inset := rect.grow(-1.5)
	var dug_state := int(system.get("STATE_DUG"))
	var reachable_state := int(system.get("STATE_REACHABLE"))

	# 推進列：底色標記，讓玩家知道「挖到這裡就往下」
	if is_bottom:
		draw_rect(rect.grow(-0.5), COLOR_BOTTOM_ROW, true)

	# 已挖過：暗色空洞
	if bool(system.call("is_dug", x, y)):
		draw_rect(inset, COLOR_DUG, true)
		draw_circle(inset.get_center(), _cell_size * 0.08, Color(0, 0, 0, 0.35))
		return

	var state := int(system.call("cell_state", x, y))
	var is_obsidian := bool(system.call("cell_is_obsidian", x, y))
	var tint := Color(str(system.call("cell_color", x, y)))

	if state == reachable_state:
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
		draw_rect(inset, COLOR_DEEP.lerp(tint, 0.22), true)
		if is_obsidian:
			draw_rect(inset, COLOR_OBSIDIAN, true)
			_draw_cross(inset, Color("#64748b"))

	if selected.x == x and selected.y == y:
		draw_rect(inset, Color("#ffd166"), false, 3.0)


func _draw_cross(rect: Rect2, color: Color) -> void:
	var m := rect.grow(-_cell_size * 0.28)
	draw_line(m.position, m.position + m.size, color, 2.0)
	draw_line(Vector2(m.position.x + m.size.x, m.position.y), Vector2(m.position.x, m.position.y + m.size.y), color, 2.0)


func _draw_depth_marker(top: int, bottom: int) -> void:
	var font := UIStyle.get_font()
	draw_string(
		font,
		_origin + Vector2(6, -6),
		"%d – %d m" % [top, bottom],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		Color("#7c8b99")
	)
