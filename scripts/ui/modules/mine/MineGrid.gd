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

## 炸彈／鑽頭的破壞範圍預覽：{cells: Array[Vector2i], color: Color}
## 滑鼠移到格子上就顯示，玩家才知道按下去會打到哪裡。
var _preview_cells: Array[Vector2i] = []
var _preview_color: Color = Color("#ffd166")
## 拖曳預覽：按住道具晶片拖進礦坑時，由頁面呼叫 preview_local() 更新。
var _drag_preview: bool = false


func _ready() -> void:
	# 稀有度圖例已移除，回到 620：7 列 × 約 88，直屏上格子更好點。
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
	if event is InputEventMouseMotion and mode in ["bomb", "drill"]:
		var hover := _cell_at((event as InputEventMouseMotion).position)
		_update_preview(hover.x, hover.y)
		queue_redraw()
		return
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


## 拖曳預覽入口：把「礦坑本地座標」換成格子後更新預覽。
## 手指還在道具列上（尚未進入礦坑）時回 (-1,-1) 並清空預覽。
func preview_local(local: Vector2) -> Vector2i:
	if _cell_size <= 0.0:
		_recalc_layout()
	var hit := _cell_at(local)
	_drag_preview = true
	_update_preview(hit.x, hit.y)
	queue_redraw()
	return hit


## 結束拖曳：清掉預覽（放開或拖回道具列）。
func clear_preview() -> void:
	_drag_preview = false
	_preview_cells.clear()
	queue_redraw()


## 這個本地座標是否落在礦坑格子上（放開時判斷「有沒有效」）。
func cell_at_local(local: Vector2) -> Vector2i:
	if _cell_size <= 0.0:
		_recalc_layout()
	return _cell_at(local)


## 依目前模式算出「這次會破壞哪些格」，只做顯示，不動資料。
func _update_preview(x: int, y: int) -> void:
	_preview_cells.clear()
	if system == null or x < 0:
		return
	if mode == "bomb":
		_preview_color = Color("#ff8a4c")
		# 範圍與 MiningSystem.bomb_offsets() 同一份真相：
		# 3×3 九宮格 + 上下左右各延伸 bomb_cross_reach 格（共 13 格）。
		# 以前這裡自己再寫一次 3×3，改範圍時兩邊會不同步。
		var offsets: Array = []
		if system.has_method("bomb_offsets"):
			offsets = system.call("bomb_offsets") as Array
		if offsets.is_empty():
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					offsets.append(Vector2i(dx, dy))
		for off: Variant in offsets:
			var d := off as Vector2i
			var tx := x + d.x
			var ty := y + d.y
			if tx < 0 or tx > 6 or ty < _top() or ty >= _top() + _rows():
				continue
			if bool(system.call("is_dug", tx, ty)):
				continue
			_preview_cells.append(Vector2i(tx, ty))
	elif mode == "drill":
		_preview_color = Color("#66d9ff")
		# 鑽頭從這一欄最上面還沒挖開的列往下貫穿 drill_depth 層
		var start_y := _top()
		for yy in range(_top(), _top() + _rows()):
			if not bool(system.call("is_dug", x, yy)):
				start_y = yy
				break
		var depth := int(system.get("drill_depth")) if system.get("drill_depth") != null else 8
		for i in range(depth):
			var ty2 := start_y + i
			if ty2 >= _top() + _rows():
				break
			_preview_cells.append(Vector2i(x, ty2))


## 某一格在本地座標的中央（飄字用）。格子不在視窗內就回 (-1,-1)。
func cell_center(x: int, y: int) -> Vector2:
	if _cell_size <= 0.0:
		_recalc_layout()
	var cy := y - _top()
	if cy < 0 or cy >= _rows():
		return Vector2(-1, -1)
	return _origin + Vector2((float(x) + 0.5) * _cell_size, (float(cy) + 0.5) * _cell_size)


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

	_draw_preview()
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
		_draw_ore_mark(inset, tint, x, y)
		if is_obsidian:
			_draw_cross(inset, Color("#ef4444"))
	else:
		draw_rect(inset, COLOR_DEEP.lerp(tint, 0.22), true)
		if is_obsidian:
			draw_rect(inset, COLOR_OBSIDIAN, true)
			_draw_cross(inset, Color("#64748b"))
		elif bool(system.call("cell_yields", x, y)):
			# 深處（不可挖）也把礦脈顏色畫小一點：玩家看得到下一段有什麼，
			# 才會有「再往下挖就會拿到藍晶」的期待。
			_draw_ore_mark(inset, tint, x, y, 0.55)

	# 驚喜方塊：畫在底色之上（錢／箱／心），玩家一眼看得出哪格值得炸。
	var special := str(system.call("cell_special", x, y))
	if not special.is_empty():
		_draw_special_mark(inset, special, state == reachable_state)

	if selected.x == x and selected.y == y:
		draw_rect(inset, Color("#ffd166"), false, 3.0)


## 驚喜方塊標記：金幣袋 ＄、神秘寶箱 ？、愛心結晶 ♥。
func _draw_special_mark(inset: Rect2, special: String, reachable: bool) -> void:
	var glyph := "?"
	var color := Color("#b892ff")
	match special:
		"gold_bag":
			glyph = "$"
			color = Color("#ffd166")
		"heart_crystal":
			glyph = "♥"
			color = Color("#ff9ec4")
	var font := UIStyle.get_font()
	var fs := int(maxf(18.0, _cell_size * 0.34))
	var pos := inset.get_center() + Vector2(-_cell_size * 0.5, _cell_size * 0.18)
	draw_string(font, pos, glyph, HORIZONTAL_ALIGNMENT_CENTER, _cell_size, fs,
		color if reachable else color.darkened(0.25))


## 礦石標記：菱形 + 稀有度字樣（N/R/E/C/L），讓玩家一眼分辨礦種。
func _draw_ore_mark(inset: Rect2, tint: Color, x: int, y: int, scale: float = 1.0) -> void:
	var c := inset.get_center()
	var r := _cell_size * 0.14 * scale
	draw_colored_polygon(
		PackedVector2Array([
			c + Vector2(0, -r), c + Vector2(r, 0),
			c + Vector2(0, r), c + Vector2(-r, 0),
		]),
		tint
	)
	# 亮色礦（金、星塵）在深底上要有描邊才看得出輪廓。
	if tint.get_luminance() > 0.55:
		draw_polyline(
			PackedVector2Array([
				c + Vector2(0, -r), c + Vector2(r, 0),
				c + Vector2(0, r), c + Vector2(-r, 0), c + Vector2(0, -r),
			]),
			Color(0, 0, 0, 0.45), 2.0
		)

	var tier: Dictionary = {}
	if system != null and system.has_method("cell_tier"):
		tier = system.call("cell_tier", x, y) as Dictionary
	var rarity := str(tier.get("rarity", ""))
	if rarity.is_empty():
		return
	var font := UIStyle.get_font()
	var fs := int(maxf(14.0, _cell_size * 0.20))
	var text_pos := c + Vector2(-_cell_size * 0.5, _cell_size * 0.42)
	draw_string(font, text_pos, rarity, HORIZONTAL_ALIGNMENT_CENTER, _cell_size, fs, tint.lightened(0.25))


## 破壞範圍預覽：疊在格子上方的半透明色塊 + 外框。
func _draw_preview() -> void:
	if _preview_cells.is_empty() or _cell_size <= 0.0:
		return
	var rows := _rows()
	for cell in _preview_cells:
		var cy := cell.y - _top()
		if cy < 0 or cy >= rows:
			continue
		var rect := Rect2(
			_origin + Vector2(cell.x * _cell_size, cy * _cell_size),
			Vector2(_cell_size, _cell_size)
		).grow(-1.5)
		draw_rect(rect, Color(_preview_color.r, _preview_color.g, _preview_color.b, 0.30), true)
		draw_rect(rect, _preview_color, false, 2.0)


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
