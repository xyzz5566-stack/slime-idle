extends Control

## ============================================================================
## TerritoryGrid.gd — 領地格狀圖（自繪，支援多陣營）
##
## 視覺：
##   我方＝綠、我方核心＝亮綠＋內框、對手＝該對手顏色（核心加白框）、
##   可佔領＝深藍底＋金邊＋中央十字、可進攻＝對手色底＋紅邊＋中央箭頭、
##   不可互動＝近黑。
##
## 只負責畫與回報點擊；所有判定都在 TerritorySystem。
## ============================================================================

signal cell_pressed(x: int, y: int)

const COLOR_PLAYER := Color("#2fa87c")
const COLOR_PLAYER_CORE := Color("#6ee7b7")
const COLOR_CLAIMABLE := Color("#274b5f")
const COLOR_CLAIMABLE_EDGE := Color("#ffd166")
const COLOR_ATTACK_EDGE := Color("#ff5c5c")
const COLOR_EMPTY := Color("#12222e")
const COLOR_GRID := Color("#0b1720")

var system: Node = null
var selected: Vector2i = Vector2i(-1, -1)

var _cell: float = 0.0
var _origin: Vector2 = Vector2.ZERO
var _rival_colors: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(0, 620)
	resized.connect(_recalc)


func _recalc() -> void:
	if system == null:
		return
	var w := int(system.get("width"))
	var h := int(system.get("height"))
	if w <= 0 or h <= 0:
		return
	_cell = minf(size.x / float(w), size.y / float(h))
	_origin = Vector2(
		(size.x - _cell * float(w)) * 0.5,
		(size.y - _cell * float(h)) * 0.5
	)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return
		var hit := _cell_at(mb.position)
		if hit.x >= 0:
			selected = hit
			cell_pressed.emit(hit.x, hit.y)
			queue_redraw()
		accept_event()


func _cell_at(pos: Vector2) -> Vector2i:
	if _cell <= 0.0:
		return Vector2i(-1, -1)
	var local := pos - _origin
	var cx := int(floor(local.x / _cell))
	var cy := int(floor(local.y / _cell))
	if cx < 0 or cx >= int(system.get("width")):
		return Vector2i(-1, -1)
	if cy < 0 or cy >= int(system.get("height")):
		return Vector2i(-1, -1)
	return Vector2i(cx, cy)


func _rival_color(owner_id: String) -> Color:
	if _rival_colors.has(owner_id):
		return _rival_colors[owner_id]
	var color := Color("#7a5cff")
	if system != null and system.has_method("get_rivals"):
		for r: Dictionary in system.call("get_rivals") as Array:
			if str(r.get("id", "")) == owner_id:
				var text := str(r.get("color", ""))
				if not text.is_empty():
					color = Color(text)
				break
	_rival_colors[owner_id] = color
	return color


func _draw() -> void:
	_recalc()
	if system == null or _cell <= 0.0:
		return

	draw_rect(Rect2(Vector2.ZERO, size), COLOR_GRID, true)

	var w := int(system.get("width"))
	var h := int(system.get("height"))

	for y in range(h):
		for x in range(w):
			var rect := Rect2(
				_origin + Vector2(float(x) * _cell, float(y) * _cell),
				Vector2(_cell, _cell)
			)
			_draw_cell(rect, x, y)

	# 選取框
	if selected.x >= 0:
		var rect := Rect2(
			_origin + Vector2(float(selected.x) * _cell, float(selected.y) * _cell),
			Vector2(_cell, _cell)
		)
		draw_rect(rect.grow(-1.0), Color("#ffffff"), false, 4.0)


func _draw_cell(rect: Rect2, x: int, y: int) -> void:
	var inset := rect.grow(-2.0)
	var owner_id := str(system.call("get_cell_owner", x, y))

	if owner_id == "player":
		var core := bool(system.call("is_core", x, y))
		draw_rect(inset, COLOR_PLAYER_CORE if core else COLOR_PLAYER, true)
		if core:
			draw_rect(inset.grow(-inset.size.x * 0.22), Color(1, 1, 1, 0.35), false, 3.0)
	elif not owner_id.is_empty():
		# 對手領地：填色 + 核心白框
		var base := _rival_color(owner_id)
		draw_rect(inset, base.darkened(0.15), true)
		var is_enemy_core := false
		if system.has_method("_is_enemy_core"):
			is_enemy_core = bool(system.call("_is_enemy_core", x, y, owner_id))
		if is_enemy_core:
			draw_rect(inset.grow(-inset.size.x * 0.24), Color(1, 1, 1, 0.45), false, 3.0)
		if bool(system.call("is_attackable", x, y)):
			draw_rect(inset, COLOR_ATTACK_EDGE, false, 3.0)
			# 中央小箭頭（往上的三角），暗示可進攻
			var center := inset.get_center()
			var half := _cell * 0.16
			draw_colored_polygon(
				PackedVector2Array([
					center + Vector2(0, -half),
					center + Vector2(-half * 0.8, half * 0.6),
					center + Vector2(half * 0.8, half * 0.6),
				]),
				COLOR_ATTACK_EDGE
			)
	elif bool(system.call("is_claimable", x, y)):
		draw_rect(inset, COLOR_CLAIMABLE, true)
		draw_rect(inset, COLOR_CLAIMABLE_EDGE, false, 2.0)
		var c := inset.get_center()
		var r := _cell * 0.12
		draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), COLOR_CLAIMABLE_EDGE, 2.0)
		draw_line(c + Vector2(0, -r), c + Vector2(0, r), COLOR_CLAIMABLE_EDGE, 2.0)
	else:
		draw_rect(inset, COLOR_EMPTY, true)

	# 空地盤塊：依稀有度上色，讓玩家排隊挑目標（稀有＝暖色、常見＝冷色）。
	var parcel: Dictionary = {}
	if system.has_method("parcel_at"):
		parcel = system.call("parcel_at", x, y) as Dictionary
	if not parcel.is_empty() and str(parcel.get("owner", "")).is_empty():
		var rarity := str(parcel.get("rarity", "common"))
		var tint: Color = {
			"common": Color("#243a48"),
			"uncommon": Color("#2f4a3e"),
			"rare": Color("#4a3450"),
			"palace": Color("#5a4420"),
		}.get(rarity, COLOR_EMPTY)
		draw_rect(inset, tint, true)
		# 稀有／宮殿加一圈外框，一眼看出值得搶
		if rarity in ["rare", "palace"]:
			var edge: Color = Color("#ffd166") if rarity == "palace" else Color("#b892ff")
			draw_rect(inset.grow(-1.0), edge, false, 2.0)
			if rarity == "palace":
				var c0 := inset.get_center()
				draw_circle(c0, _cell * 0.14, Color("#ffd166"))

	# 基地：不可佔領，畫成鐵灰＋齒輪圈
	if parcel.is_empty() and system.call("is_base", x, y) == true:
		draw_rect(inset, Color("#3a4450"), true)

	if not parcel.is_empty() and bool(parcel.get("base", false)):
		draw_rect(inset, Color("#4a5563"), true)
		var center_b := inset.get_center()
		draw_arc(center_b, _cell * 0.30, 0.0, TAU, 20, Color("#9fb0c0"), 3.0)
		draw_circle(center_b, _cell * 0.10, Color("#ff9e6b"))

	# 地盤塊邊界：只在塊的外框畫，格與格之間不畫，看起來才像「一整塊」
	_draw_parcel_border(parcel, rect)

	draw_line(rect.position, rect.position + Vector2(rect.size.x, 0), COLOR_GRID, 1.0)
	draw_line(rect.position, rect.position + Vector2(0, rect.size.y), COLOR_GRID, 1.0)


## 畫地盤塊的外框線（只畫這塊與外界相鄰的邊）。
func _draw_parcel_border(parcel: Dictionary, rect: Rect2) -> void:
	if parcel.is_empty():
		return
	var pid := str(parcel.get("id", ""))
	if pid.is_empty():
		return
	var owner_id := str(parcel.get("owner", ""))
	var edge := Color(1, 1, 1, 0.10)
	if owner_id == "player":
		edge = Color(1, 1, 1, 0.34)
	elif not owner_id.is_empty() and owner_id != "base":
		edge = Color(1, 1, 1, 0.24)

	# 以格座標為準：這條邊是否與同一塊相鄰
	var cx := int(round((rect.position.x - _origin.x) / _cell))
	var cy := int(round((rect.position.y - _origin.y) / _cell))
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var neighbor: Dictionary = system.call("parcel_at", cx + dir.x, cy + dir.y) as Dictionary
		if not neighbor.is_empty() and str(neighbor.get("id", "")) == pid:
			continue
		var p := rect.position
		var e := rect.end
		match dir:
			Vector2i.UP:
				draw_line(p, Vector2(e.x, p.y), edge, 2.0)
			Vector2i.DOWN:
				draw_line(Vector2(p.x, e.y), e, edge, 2.0)
			Vector2i.LEFT:
				draw_line(p, Vector2(p.x, e.y), edge, 2.0)
			Vector2i.RIGHT:
				draw_line(Vector2(e.x, p.y), e, edge, 2.0)
