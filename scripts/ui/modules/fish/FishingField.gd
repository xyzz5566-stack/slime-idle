extends Control

## ============================================================================
## FishingField.gd — 魚槍射擊場（自繪）
##
## 為什麼自繪：魚要不斷移動，用 Control 節點每幀改 position 在 Web 版
## 會產生大量 layout 重算；單一 CanvasItem 重畫整片反而更省。
##
## 座標：魚由 FishingSystem 管理（歸一化深度 + 像素 x），
## 這裡只負責畫與把點擊換算成世界座標。
## ============================================================================

signal aimed(pos: Vector2)
signal field_resized(size: Vector2)
## 點擊水面（未在狩獵中時），讓頁面決定要不要「一鍵開局」。
signal tapped_when_idle(pos: Vector2)

const WATER_TOP := Color("#1b4a63")
const WATER_MID := Color("#14384c")
const WATER_BOTTOM := Color("#0c2433")
const RIPPLE := Color(1, 1, 1, 0.045)

const RARITY_COLORS: Dictionary = {
	"common": Color("#9fd6e8"),
	"uncommon": Color("#7ee0b0"),
	"rare": Color("#a99cff"),
	"legendary": Color("#ffd166"),
}

var system: Node = null

## 命中回饋（短暫顯示的命中圈）
var _hit_marks: Array[Dictionary] = []
## 水波紋
var _ripples: Array[Dictionary] = []
## 槍口位置（畫面底部中央）
var _muzzle: Vector2 = Vector2.ZERO
## 最近一次瞄準點，畫準心
var _aim: Vector2 = Vector2(-999, -999)
var _show_aim: bool = false

var _time: float = 0.0
## 撒網動畫：{pos, radius, life}
var _nets: Array[Dictionary] = []
## 目前是否為「撒網模式」（下一次點擊變成撒網而不是射魚）
var net_mode: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(0, 620)
	resized.connect(_on_resized)
	_on_resized()


func _on_resized() -> void:
	_recalc()
	if system != null:
		system.set("field_size", Vector2(size.x, size.y))
	field_resized.emit(size)


func _recalc() -> void:
	_muzzle = Vector2(size.x * 0.5, size.y - 26.0)


func _process(delta: float) -> void:
	_time += delta

	# 命中圈淡出
	var marks: Array[Dictionary] = []
	for mark: Dictionary in _hit_marks:
		mark["life"] = float(mark["life"]) + delta
		if float(mark["life"]) < 0.55:
			marks.append(mark)
	_hit_marks = marks

	var ripples: Array[Dictionary] = []
	for r: Dictionary in _ripples:
		r["life"] = float(r["life"]) + delta
		if float(r["life"]) < 0.9:
			ripples.append(r)
	_ripples = ripples

	var nets: Array[Dictionary] = []
	for n: Dictionary in _nets:
		n["life"] = float(n["life"]) + delta
		if float(n["life"]) < 0.7:
			nets.append(n)
	_nets = nets

	if system != null and int(system.get("state")) == int(system.get("STATE_ACTIVE")):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_aim = (event as InputEventMouseMotion).position
		_show_aim = true
		queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return
		if system == null:
			return
		if int(system.get("state")) != int(system.get("STATE_ACTIVE")):
			# 待機時點水面 → 交給頁面決定要不要直接開局（魚已經在游了）。
			tapped_when_idle.emit(mb.position)
			accept_event()
			return

		var pos := mb.position
		_ripples.append({"pos": pos, "life": 0.0})

		if net_mode:
			# 撒網：點了才真正撒，範圍內所有魚一次入袋。
			var radius := float(system.call("get_throw_net_radius"))
			_nets.append({"pos": pos, "radius": radius, "life": 0.0})
			net_mode = false
			var net_result: Dictionary = system.call("throw_net", pos) as Dictionary
			if bool(net_result.get("ok", false)):
				aimed.emit(pos)
				accept_event()
				return

		# 射魚：魚叉從槍口飛出去，命中在飛行途中判定（有延遲感＝真的有射東西）。
		var fired: Dictionary = system.call("fire_spear", _muzzle, pos) as Dictionary
		if bool(fired.get("ok", false)):
			aimed.emit(pos)
		accept_event()


func _rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, RARITY_COLORS["common"]) as Color


# ---------------------------------------------------------------------------
# 繪製
# ---------------------------------------------------------------------------

func _draw() -> void:
	_recalc()
	_draw_water()

	if system == null:
		return

	var show_fish := true   # 待機時也畫魚：進頁面就看得到水裡的魚

	# 依深度排序，深處的魚畫在後面（視覺上更遠）
	var sorted: Array = (system.get("alive") as Array).duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["y_norm"]) < float(b["y_norm"])
	)

	if show_fish:
		for fish: Dictionary in sorted:
			_draw_fish(fish)

	_draw_live_spears()
	_draw_hit_marks()
	_draw_ripples()
	_draw_nets()

	if show_fish and int(system.get("state")) == int(system.get("STATE_ACTIVE")):
		_draw_aim()
		_draw_net_preview()
		_draw_spear_gun()


func _draw_water() -> void:
	var steps := 24
	for i in range(steps):
		var t := float(i) / float(steps)
		var color := WATER_TOP.lerp(WATER_MID, minf(t * 2.0, 1.0))
		if t > 0.5:
			color = WATER_MID.lerp(WATER_BOTTOM, (t - 0.5) * 2.0)
		draw_rect(Rect2(0, size.y * t, size.x, size.y / float(steps) + 1.0), color)

	# 水面光帶
	for i in range(5):
		var phase := _time * 0.35 + float(i) * 1.3
		var y := 40.0 + float(i) * 26.0 + sin(phase) * 5.0
		draw_line(Vector2(0, y), Vector2(size.x, y), RIPPLE, 6.0)

	# 底部暗部
	draw_rect(Rect2(0, size.y - 90.0, size.x, 90.0), Color(0, 0, 0, 0.22))


func _draw_fish(fish: Dictionary) -> void:
	var pos: Vector2 = system.call("fish_position", fish) as Vector2
	var s := float(fish["size"])
	var dir := float(fish["dir"])
	var color := _rarity_color(str(fish["rarity"]))
	var alpha := 1.0 - float(fish["y_norm"]) * 0.35   # 越深越暗

	var body := Color(color.r, color.g, color.b, alpha)

	# 身體（橢圓）
	var points := PackedVector2Array()
	var segments := 18
	for i in range(segments):
		var a := float(i) / float(segments) * TAU
		points.append(pos + Vector2(cos(a) * s * 1.35, sin(a) * s * 0.85))
	draw_colored_polygon(points, body)

	# 尾鰭
	var tail_x := pos.x - dir * s * 1.3
	var tail := PackedVector2Array([
		Vector2(tail_x, pos.y),
		Vector2(tail_x - dir * s * 0.75, pos.y - s * 0.6),
		Vector2(tail_x - dir * s * 0.75, pos.y + s * 0.6),
	])
	draw_colored_polygon(tail, Color(body.r, body.g, body.b, alpha * 0.85))

	# 眼睛
	var eye := pos + Vector2(dir * s * 0.7, -s * 0.18)
	draw_circle(eye, s * 0.16, Color(1, 1, 1, alpha))
	draw_circle(eye + Vector2(dir * s * 0.05, 0), s * 0.08, Color(0.08, 0.1, 0.14, alpha))

	# 稀有魚加光暈
	if str(fish["rarity"]) in ["rare", "legendary"]:
		draw_arc(pos, s * 1.9, 0.0, TAU, 28, Color(color.r, color.g, color.b, alpha * 0.28), 3.0)


func _draw_hit_marks() -> void:
	for mark: Dictionary in _hit_marks:
		var t := float(mark["life"]) / 0.55
		var color: Color = mark["color"]
		var radius := 26.0 + t * 46.0
		draw_arc(mark["pos"], radius, 0.0, TAU, 30, Color(color.r, color.g, color.b, 1.0 - t), 4.0)
		draw_circle(mark["pos"], 8.0 + t * 6.0, Color(1, 1, 1, (1.0 - t) * 0.85))

		var font := UIStyle.get_bold_font()
		var text := "+%d" % int(mark["score"])
		draw_string(
			font,
			(mark["pos"] as Vector2) + Vector2(-14, -34 - t * 30.0),
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30,
			Color(color.r, color.g, color.b, 1.0 - t)
		)


func _draw_ripples() -> void:
	for r: Dictionary in _ripples:
		var t := float(r["life"]) / 0.9
		draw_arc(r["pos"], 8.0 + t * 34.0, 0.0, TAU, 24, Color(1, 1, 1, (1.0 - t) * 0.22), 2.0)


func _draw_aim() -> void:
	if not _show_aim:
		return
	var c := Color(1, 1, 1, 0.55)
	draw_arc(_aim, 20.0, 0.0, TAU, 26, c, 2.0)
	draw_line(_aim + Vector2(-30, 0), _aim + Vector2(-10, 0), c, 2.0)
	draw_line(_aim + Vector2(10, 0), _aim + Vector2(30, 0), c, 2.0)
	draw_line(_aim + Vector2(0, -30), _aim + Vector2(0, -10), c, 2.0)
	draw_line(_aim + Vector2(0, 10), _aim + Vector2(0, 30), c, 2.0)

	# 槍口到準心的細線
	draw_line(_muzzle, _aim, Color(1, 1, 1, 0.10), 2.0)


## 撒網模式：準心外圈就是實際捕撈半徑，玩家點下去前就知道會撈到多大一圈。
func _draw_net_preview() -> void:
	if not net_mode or not _show_aim or system == null:
		return
	var radius := float(system.call("get_throw_net_radius"))
	var fill := Color(0.62, 0.9, 0.78, 0.10)
	var line := Color(0.62, 0.9, 0.78, 0.75)
	draw_circle(_aim, radius, fill)
	draw_arc(_aim, radius, 0.0, TAU, 48, line, 3.0)
	# 內圈網格：看得出這是網子而不是普通圓
	for i in range(1, 4):
		draw_arc(_aim, radius * float(i) / 4.0, 0.0, TAU, 36, Color(0.62, 0.9, 0.78, 0.28), 1.0)
	for i in range(6):
		var ang := TAU * float(i) / 6.0
		draw_line(
			_aim + Vector2(cos(ang), sin(ang)) * radius * 0.12,
			_aim + Vector2(cos(ang), sin(ang)) * radius,
			Color(0.62, 0.9, 0.78, 0.28), 1.0
		)


func _draw_spear_gun() -> void:
	# 底部槍座：讓玩家知道魚叉從哪裡出來（不然「飛出去」看不出起點）。
	var base := Rect2(_muzzle.x - 34.0, _muzzle.y - 12.0, 68.0, 26.0)
	draw_rect(base, Color("#2c3f52"))
	draw_line(_muzzle, _muzzle + Vector2(0, -42), Color("#9fd6e8"), 6.0)
	draw_circle(_muzzle, 7.0, Color("#dff4fb"))


func _draw_live_spears() -> void:
	if system == null:
		return
	var list: Array = system.get("spears") as Array
	if list.is_empty():
		return
	for spear: Dictionary in list:
		var pos: Vector2 = spear["pos"]
		var dir: Vector2 = spear["dir"]
		var tail := pos - dir * 26.0
		draw_line(tail, pos, Color("#e8fbff"), 4.0)
		# 矛頭
		var side := Vector2(-dir.y, dir.x)
		var tip := PackedVector2Array([
			pos + dir * 10.0,
			pos + side * 5.0,
			pos - side * 5.0,
		])
		draw_colored_polygon(tip, Color("#ffffff"))


func _draw_nets() -> void:
	for n: Dictionary in _nets:
		var t := float(n["life"]) / 0.7
		var pos: Vector2 = n["pos"]
		var radius := float(n["radius"])
		var color := Color(0.62, 0.9, 0.78, 1.0 - t)
		# 網圈 + 網格線（看得出是「網」不是普通圓）
		draw_arc(pos, radius * (0.4 + t * 0.6), 0.0, TAU, 40, color, 3.0)
		var grid_color := Color(0.62, 0.9, 0.78, (1.0 - t) * 0.45)
		for i in range(1, 6):
			var f := float(i) / 6.0
			var offset := radius * (0.4 + t * 0.6) * f
			draw_arc(pos, offset, 0.0, TAU, 32, grid_color, 1.0)
		for i in range(4):
			var ang := TAU * float(i) / 4.0 + 0.4
			draw_line(
				pos + Vector2(cos(ang), sin(ang)) * radius * 0.2,
				pos + Vector2(cos(ang), sin(ang)) * radius * (0.4 + t * 0.6),
				grid_color, 1.0
			)
