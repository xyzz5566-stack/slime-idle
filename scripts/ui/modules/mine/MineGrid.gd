extends Control

## ============================================================================
## MineGrid.gd — 礦坑格狀視圖（自繪）
##
## 為什麼不用 7000 個 Button：7×1000 = 7000 個 Control 會讓 Web 版明顯卡頓，
## 而且絕大多數格子永遠在畫面外。這裡只畫「可見視窗」內的格子。
##
## 座標系：內部一律用「格座標」(x: 0..6, y: 0..999)，
## 視窗以 top_y 表示目前捲到第幾列（0 = 最頂端）。
## ============================================================================

signal cell_pressed(x: int, y: int)
signal view_changed(top_y: int)

const VISIBLE_ROWS: int = 7      ## 一次顯示 7 列（7×7 視窗）

## 四種格子狀態的顏色
const COLOR_DUG := Color("#6ee7b7")
const COLOR_DUG_DEEP := Color("#3fae86")
const COLOR_REACHABLE := Color("#274b5f")
const COLOR_REACHABLE_EDGE := Color("#6ee7b7")
const COLOR_SHALLOW := Color("#1b3444")
const COLOR_DEEP := Color("#12222e")
const COLOR_GRID := Color("#0b1720")

var system: Node = null

var top_y: int = 0
var selected: Vector2i = Vector2i(-1, -1)

## 目前模式：dig / bomb / drill。影響點擊行為與高亮。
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
	# 格子必須是正方形，而且 7 列要能完整塞進容器高度。
	# 只按寬度算（w/7）會讓格子邊長遠大於 h/7，整個棋盤被推到容器外，
	# 玩家看到的最上排其實是第 2 排 → 點擊座標全部位移。
	_cell_size = minf(w / 7.0, h / float(VISIBLE_ROWS))
	_origin = Vector2(
		(w - _cell_size * 7.0) * 0.5,
		(h - _cell_size * float(VISIBLE_ROWS)) * 0.5
	)


func set_top_row(new_top: int) -> void:
	if system == null:
		return
	var max_top := maxi(0, int(system.get("depth")) - VISIBLE_ROWS)
	var clamped := clampi(new_top, 0, max_top)
	if clamped == top_y:
		return
	top_y = clamped
	# 捲上去之後，把遠在上方的挖礦紀錄忘掉，避免 dug 無限膨脹。
	if system != null and system.has_method("prune_for_window"):
		system.call("prune_for_window", top_y)
	view_changed.emit(top_y)
	queue_redraw()


func scroll_rows(delta_rows: int) -> void:
	set_top_row(top_y + delta_rows)


## 無限向下：挖到底列就自動往下捲一列，最上面那列移出視窗。
func follow_deepest() -> void:
	if system == null:
		return
	var deepest := int(system.call("get_deepest_dug"))
	var target := deepest - VISIBLE_ROWS + 2
	if target > top_y:
		set_top_row(target)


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
	var wy := top_y + cy
	if system != null and wy >= int(system.get("depth")):
		return Vector2i(-1, -1)
	return Vector2i(cx, wy)


func _draw() -> void:
	if system == null or _cell_size <= 0.0:
		_recalc_layout()
		if _cell_size <= 0.0:
			return

	draw_rect(Rect2(Vector2.ZERO, size), COLOR_GRID, true)

	for cy in range(VISIBLE_ROWS):
		var y := top_y + cy
		if y >= int(system.get("depth")):
			break
		for cx in range(7):
			var rect := Rect2(
				_origin + Vector2(cx * _cell_size, cy * _cell_size),
				Vector2(_cell_size, _cell_size)
			)
			_draw_cell(rect, cx, y)

	_draw_bomb_preview()
	_draw_drill_preview()
	_draw_depth_marker()


func _draw_cell(rect: Rect2, x: int, y: int) -> void:
	var inset := rect.grow(-1.5)
	var state := int(system.call("cell_state", x, y))

	var dug_state := int(system.get("STATE_DUG"))
	var reachable_state := int(system.get("STATE_REACHABLE"))
	var shallow_state := int(system.get("STATE_SHALLOW"))

	# 注意：match 的樣式必須是常數／識別字，不能放函式呼叫，
	# 所以四種狀態這裡用 if/elif 比較。
	# 狀態常數定義在 MiningSystem 上（不是本檔），必須向它取值。
	if state == dug_state:
		var base := COLOR_DUG if y < 500 else COLOR_DUG_DEEP
		draw_rect(inset, base, true)
		# 已挖格的中央小點，暗示「空的」
		draw_circle(inset.get_center(), _cell_size * 0.10, Color(base.darkened(0.45), 0.8))
	elif state == reachable_state:
		draw_rect(inset, COLOR_REACHABLE, true)
		# 可挖格：亮邊 + 中央小菱形，明顯比淺陰影亮一階
		draw_rect(inset, COLOR_REACHABLE_EDGE, false, 3.0)
		var c := inset.get_center()
		var r := _cell_size * 0.13
		draw_colored_polygon(
			PackedVector2Array([
				c + Vector2(0, -r), c + Vector2(r, 0),
				c + Vector2(0, r), c + Vector2(-r, 0),
			]),
			COLOR_REACHABLE_EDGE
		)
	else:
		# 未挖開：底色依礦脈階級微調（越深越貴氣），
		# 但只給「看得出來但不確定」的程度——不然就沒有繞過去的取捨。
		var tier_color := _tier_tint(y)
		if state == shallow_state:
			draw_rect(inset, COLOR_SHALLOW.lerp(tier_color, 0.30), true)
			draw_rect(inset, Color(tier_color, 0.35), false, 2.0)
		else:
			draw_rect(inset, COLOR_DEEP.lerp(tier_color, 0.18), true)

		# 碎岩：明顯不同的斜紋，玩家一看就知道「這格不用挖，直接過」
		if bool(system.call("is_rubble", x, y)):
			var stripe := Color("#3d4a57")
			var steps := 4
			for i in range(steps):
				var t := (float(i) + 0.5) / float(steps)
				var off := _cell_size * t
				draw_line(
					inset.position + Vector2(off - _cell_size * 0.5, inset.size.y),
					inset.position + Vector2(off, 0),
					stripe, 2.0
				)
			draw_circle(inset.get_center(), _cell_size * 0.08, Color("#586674"))

	# 選取框
	if selected.x == x and selected.y == y:
		draw_rect(inset.grow(1.0), Color("#ffd166"), false, 4.0)

	# 格線（畫在格與格之間，避免蓋掉內容）
	draw_line(rect.position, rect.position + Vector2(rect.size.x, 0), COLOR_GRID, 1.0)
	draw_line(rect.position, rect.position + Vector2(0, rect.size.y), COLOR_GRID, 1.0)


func _draw_bomb_preview() -> void:
	if mode != "bomb" or selected.x < 0:
		return

	var reach := int(system.get("bomb_cross_reach"))
	var targets: Dictionary = {}
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			targets[Vector2i(selected.x + dx, selected.y + dy)] = true
	for step in range(1, reach + 1):
		targets[Vector2i(selected.x + step, selected.y)] = true
		targets[Vector2i(selected.x - step, selected.y)] = true
		targets[Vector2i(selected.x, selected.y + step)] = true
		targets[Vector2i(selected.x, selected.y - step)] = true

	for cell: Vector2i in targets.keys():
		if cell.x < 0 or cell.x > 6:
			continue
		var cy := cell.y - top_y
		if cy < 0 or cy >= VISIBLE_ROWS:
			continue
		var rect := Rect2(
			_origin + Vector2(cell.x * _cell_size, cy * _cell_size),
			Vector2(_cell_size, _cell_size)
		)
		var dug_target := bool(system.call("is_dug", cell.x, cell.y))
		# 已挖開的格子炸不到：畫成灰色斜線，避免玩家白丟一顆。
		var tint := Color("#5b6470") if dug_target else Color("#ff8a7a")
		var overlay := Color(tint, 0.18 if dug_target else 0.30)
		draw_rect(rect.grow(-1.5), overlay, true)
		draw_rect(rect.grow(-1.5), tint, false, 2.0)
		if dug_target:
			draw_line(rect.position, rect.position + rect.size, Color(tint, 0.55), 2.0)


func _draw_drill_preview() -> void:
	if mode != "drill" or selected.x < 0:
		return
	# 鑽頭貫穿：把「這一欄會被鑽到哪裡」直接畫出來，玩家點之前就知道深度。
	# 起點要跟 MiningSystem.drill_start_y 一致，否則預覽和結果會不同。
	var depth := int(system.get("drill_depth"))
	var start_y := int(system.call("drill_start_y", selected.x, top_y))
	for i in range(depth):
		var y := start_y + i
		var row := y - top_y
		if row < 0 or row >= VISIBLE_ROWS:
			continue
		if y >= int(system.get("depth")):
			break
		var rect := Rect2(
			_origin + Vector2(selected.x * _cell_size, row * _cell_size),
			Vector2(_cell_size, _cell_size)
		)
		var dug_target := bool(system.call("is_dug", selected.x, y))
		var tint := Color("#5b6470") if dug_target else Color("#ffd166")
		var alpha := 0.12 if dug_target else 0.22
		draw_rect(rect.grow(-1.5), Color(tint.r, tint.g, tint.b, alpha), true)
		draw_rect(rect.grow(-1.5), tint, false, 2.0)
	# 底部箭頭：表示會繼續往下
	var last_row := start_y + depth - 1 - top_y
	last_row = mini(last_row, int(system.get("depth")) - 1 - top_y)
	if last_row >= 0 and last_row < VISIBLE_ROWS:
		var c := _origin + Vector2(
			(selected.x + 0.5) * _cell_size, (last_row + 0.92) * _cell_size
		)
		draw_colored_polygon(
			PackedVector2Array([
				c + Vector2(-10, -8), c + Vector2(10, -8), c + Vector2(0, 6),
			]),
			Color("#ffd166")
		)


func _draw_depth_marker() -> void:
	# 目前視窗頂端的深度標記（僅供視覺參考）
	var font := UIStyle.get_font()
	var text := "%d m" % top_y
	draw_string(
		font,
		_origin + Vector2(6, -6),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		Color("#7c8b99")
	)


## 依深度取礦脈顏色（給未挖格一點暗示，但不直接寫出階級名）。
func _tier_tint(y: int) -> Color:
	if system == null:
		return COLOR_DEEP
	var tier: Dictionary = system.call("tier_at_depth", y) as Dictionary
	if tier.is_empty():
		return COLOR_DEEP
	return Color(str(tier.get("color", "#12222e")))
