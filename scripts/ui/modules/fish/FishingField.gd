extends Control

## ============================================================================
## FishingField.gd — 無限池塘射擊場（自繪，v2）
##
## 為什麼自繪：魚會一直動，用 Control 每幀改 position 在 Web 版會引發大量
## layout 重算；單一 CanvasItem 整片重畫反而更省。
##
## 座標：魚由 FishingSystem 管（歸一化深度 + 像素 x），這裡只畫與換算點擊。
## v2 沒有「開局」：點水面就是射魚叉，按撒網鈕後點水面就是丟網。
## ============================================================================

signal aimed(pos: Vector2)
signal field_resized(size: Vector2)

const WATER_TOP := Color("#1b4a63")
const WATER_MID := Color("#14384c")
const WATER_BOTTOM := Color("#0c2433")
const RIPPLE := Color(1, 1, 1, 0.045)

var system: Node = null

## 命中／捕獲的分數飄字：{pos, score, life, color}
var _pops: Array[Dictionary] = []
## 水波紋
var _ripples: Array[Dictionary] = []
## 最近的網子張開動畫：{pos, radius, life}
var _nets: Array[Dictionary] = []
## 連擊水花（TASK 04-A）：{pos, life, strength}
## 用自繪陣列而不是粒子節點——粒子上限、生命週期、不攔截觸控都由這裡控制。
var _splashes: Array[Dictionary] = []
## 連擊數字：{pos, combo, life, strength}，只活 COMBO_POP_LEN 秒後自動消失。
var _combo_pops: Array[Dictionary] = []

## 黃金時間特效（TASK 04-B）：啟動爆點、刷新輕回饋、持續柔光、結束淡出。
## 一樣是自繪陣列＋固定上限，不建節點、不佔觸控、不會無限累積。
var _golden_on: bool = false
## 持續柔光的強度 0→1；關閉時花 GOLDEN_FADE_SEC 淡出，不會瞬間閃黑。
var _golden_glow: float = 0.0
## 啟動爆點粒子：{pos, dir, speed, life, size}
var _golden_parts: Array[Dictionary] = []
## 刷新／啟動的環狀回饋：{pos, life, big}
var _golden_rings: Array[Dictionary] = []
## 「黃金時間」橫幅剩餘時間（秒），>0 才畫。
var _golden_banner: float = 0.0

## 硬上限：畫面再亂也不會累積（超過就丟最舊的）。
const SPLASH_MAX: int = 10
const COMBO_POP_MAX: int = 4
const SPLASH_LEN: float = 0.45
const COMBO_POP_LEN: float = 0.7

const GOLDEN_PART_MAX: int = 14
const GOLDEN_RING_MAX: int = 4
const GOLDEN_PART_LEN: float = 0.9
const GOLDEN_RING_LEN: float = 0.55
const GOLDEN_BANNER_LEN: float = 1.1
const GOLDEN_FADE_SEC: float = 0.7
## 槍口位置（底部中央）
var _muzzle: Vector2 = Vector2.ZERO
var _aim: Vector2 = Vector2(-999, -999)
var _show_aim: bool = false
var _time: float = 0.0
## 魚王保底過場計時（<0 表示沒在播）；播 1.2 秒金色水波＋暗角＋橫幅。
var _mercy_cutscene_t: float = -1.0
const MERCY_CUTSCENE_LEN: float = 1.2

## 目前為「撒網模式」：下一次點擊是丟網而非射魚叉
var net_mode: bool = false
## 拖曳撒網中：準心要畫「張網半徑」而不是魚叉命中圈。
## 不能直接借用 net_mode——那會讓「點水面丟網」的舊操作同時被啟用。
var net_preview: bool = false

## 拖曳判定：手指按住水面往下滑是「捲頁」，不是「射魚」。
## 為什麼要分：這一格是 MOUSE_FILTER_STOP，手機上按住滑動會被吃掉，
## 頁面完全捲不動，下面那張「道具」卡就永遠看不到。
const DRAG_THRESHOLD: float = 14.0
var _pressed: bool = false
var _dragged: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_drag_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	# STOP 才能穩定接到「點水面射魚」；滾輪另外手動轉發給外層捲動區
	# （見 _gui_input），不然游標停在池塘上就捲不動頁面，下面那張「道具」卡
	# 永遠看不到（實測網頁版）。
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(0, 640)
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
	if _mercy_cutscene_t >= 0.0:
		_mercy_cutscene_t += delta
		if _mercy_cutscene_t >= MERCY_CUTSCENE_LEN:
			_mercy_cutscene_t = -1.0

	var pops: Array[Dictionary] = []
	for p: Dictionary in _pops:
		p["life"] = float(p["life"]) + delta
		if float(p["life"]) < 0.9:
			pops.append(p)
	_pops = pops

	var ripples: Array[Dictionary] = []
	for r: Dictionary in _ripples:
		r["life"] = float(r["life"]) + delta
		if float(r["life"]) < 0.9:
			ripples.append(r)
	_ripples = ripples

	var nets: Array[Dictionary] = []
	for n: Dictionary in _nets:
		n["life"] = float(n["life"]) + delta
		if float(n["life"]) < 0.55:
			nets.append(n)
	_nets = nets

	var splashes: Array[Dictionary] = []
	for sp: Dictionary in _splashes:
		sp["life"] = float(sp["life"]) + delta
		if float(sp["life"]) < SPLASH_LEN:
			splashes.append(sp)
	_splashes = splashes

	var cpops: Array[Dictionary] = []
	for cp: Dictionary in _combo_pops:
		cp["life"] = float(cp["life"]) + delta
		if float(cp["life"]) < COMBO_POP_LEN:
			cpops.append(cp)
	_combo_pops = cpops

	# 黃金時間：柔光淡入／淡出與短命特效。
	if _golden_on:
		_golden_glow = minf(1.0, _golden_glow + delta / 0.25)
	else:
		_golden_glow = maxf(0.0, _golden_glow - delta / GOLDEN_FADE_SEC)

	var parts: Array[Dictionary] = []
	for gp: Dictionary in _golden_parts:
		gp["life"] = float(gp["life"]) + delta
		if float(gp["life"]) < GOLDEN_PART_LEN:
			gp["pos"] = (gp["pos"] as Vector2) + (gp["dir"] as Vector2) * float(gp["speed"]) * delta
			parts.append(gp)
	_golden_parts = parts

	var rings: Array[Dictionary] = []
	for gr: Dictionary in _golden_rings:
		gr["life"] = float(gr["life"]) + delta
		if float(gr["life"]) < GOLDEN_RING_LEN:
			rings.append(gr)
	_golden_rings = rings

	_golden_banner = maxf(0.0, _golden_banner - delta)

	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _pressed:
			# 按住拖曳 → 捲動頁面（不是瞄準）。
			if mm.position.distance_to(_press_pos) > DRAG_THRESHOLD:
				_dragged = true
			if _dragged:
				_scroll_by(_last_drag_pos.y - mm.position.y)
				_last_drag_pos = mm.position
				accept_event()
			return
		_aim = mm.position
		_show_aim = true
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# 滾輪：手動轉發給外層 ScrollContainer（STOP 不會冒泡，只能自己送）。
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_forward_wheel(mb)
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			# 先只記錄按下位置；真正射擊等放開時再判斷（拖曳就不射）。
			_pressed = true
			_dragged = false
			_press_pos = mb.position
			_last_drag_pos = mb.position
			accept_event()
			return
		# 放開：只有「沒拖曳」才算點擊射魚。
		var was_drag := _dragged
		_pressed = false
		_dragged = false
		if was_drag or system == null:
			accept_event()
			return
		var pos := mb.position
		_ripples.append({"pos": pos, "life": 0.0})

		if net_mode:
			# 連射：撒網模式維持開啟，可以一路點到漁網用完為止
			# （原本點一次就自動退出，玩家每次都得重新按晶片）。
			var r: Dictionary = system.call("throw_net", _muzzle, pos) as Dictionary
			if bool(r.get("ok", false)):
				aimed.emit(pos)
			else:
				net_mode = false
				_pops.append({"pos": pos, "score": 0, "text": str(r.get("reason", "")),
					"life": 0.0, "color": Color("#ff9a9a")})
			accept_event()
			return

		var fired: Dictionary = system.call("fire_spear", _muzzle, pos) as Dictionary
		if bool(fired.get("ok", false)):
			aimed.emit(pos)
		else:
			_pops.append({"pos": pos, "score": 0, "text": str(fired.get("reason", "")),
				"life": 0.0, "color": Color("#ff9a9a")})
		accept_event()


## 把垂直位移套到最近的外層 ScrollContainer（拖曳捲頁）。
func _scroll_by(dy: float) -> void:
	var node: Node = get_parent()
	while node != null:
		if node is ScrollContainer:
			var sc := node as ScrollContainer
			sc.scroll_vertical = int(round(float(sc.scroll_vertical) + dy))
			return
		node = node.get_parent()


## 把滾輪事件送給最近的外層 ScrollContainer（整頁捲動）。
func _forward_wheel(mb: InputEventMouseButton) -> void:
	var node: Node = get_parent()
	while node != null:
		if node is ScrollContainer:
			var sc := node as ScrollContainer
			var bar := sc.get_v_scroll_bar()
			var step := float(bar.page) * 0.35
			if step <= 0.0:
				step = 180.0
			var dir := -1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			sc.scroll_vertical = int(round(float(sc.scroll_vertical) + dir * step))
			accept_event()
			return
		node = node.get_parent()


## 由頁面在 fish_shot 時呼叫：在死亡點飄分數。
func add_pop(pos: Vector2, score: int, color: Color, text: String = "") -> void:
	_pops.append({"pos": pos, "score": score, "text": text, "life": 0.0, "color": color})


func add_net_burst(pos: Vector2, radius: float) -> void:
	_nets.append({"pos": pos, "radius": radius, "life": 0.0})


## 拖曳施放時在落點畫一圈水波（沒有命中魚也要有「網子出去了」的回饋）。
func add_ripple(pos: Vector2) -> void:
	_ripples.append({"pos": pos, "life": 0.0})


## 連擊回饋（TASK 04-A）：捕獲位置打一圈水花，連擊越高水花越大越多。
## 由頁面在 combo_changed 時呼叫，一次有效操作只會呼叫一次（多魚也只一次）。
func add_combo_splash(pos: Vector2, combo: int) -> void:
	_splashes.append({"pos": pos, "life": 0.0, "strength": combo})
	while _splashes.size() > SPLASH_MAX:
		_splashes.remove_at(0)


## 連擊數字：短暫出現、上浮淡出，結束就從陣列移除（不設常駐計數器）。
func add_combo_pop(pos: Vector2, combo: int) -> void:
	_combo_pops.append({"pos": pos, "combo": combo, "life": 0.0, "strength": combo})
	while _combo_pops.size() > COMBO_POP_MAX:
		_combo_pops.remove_at(0)


## 連擊段位：0=1～2 連（只有水花）、1=3～4、2=5～6、3=7 以上（黃金時間門檻）。
func _combo_tier(combo: int) -> int:
	if combo >= 7:
		return 3
	if combo >= 5:
		return 2
	if combo >= 3:
		return 1
	return 0


## 黃金時間開始（TASK 04-B）：一次爆點粒子 ＋ 一圈大金環 ＋ 短暫橫幅。
## 重複呼叫只會補粒子，不會重置柔光（呼叫端本來就只在啟動時叫一次）。
func play_golden_start() -> void:
	_golden_on = true
	_golden_banner = GOLDEN_BANNER_LEN
	var center := Vector2(size.x * 0.5, size.y * 0.42)
	_golden_rings.append({"pos": center, "life": 0.0, "big": true})
	while _golden_rings.size() > GOLDEN_RING_MAX:
		_golden_rings.remove_at(0)
	# 固定 12 道、角度均分：不用亂數，每次啟動的畫面一致。
	for i in 12:
		var ang := TAU * float(i) / 12.0
		_golden_parts.append({
			"pos": center,
			"dir": Vector2(cos(ang), sin(ang)),
			"speed": 110.0,
			"life": 0.0,
			"size": 2.4,
		})
	while _golden_parts.size() > GOLDEN_PART_MAX:
		_golden_parts.remove_at(0)


## 成功刷新：只給一圈輕量金環（不重播啟動動畫、不加粒子）。
func play_golden_refresh(pos: Vector2 = Vector2.ZERO) -> void:
	if not _golden_on:
		return
	var at := pos
	if at == Vector2.ZERO:
		at = Vector2(size.x * 0.5, size.y * 0.42)
	_golden_rings.append({"pos": at, "life": 0.0, "big": false})
	while _golden_rings.size() > GOLDEN_RING_MAX:
		_golden_rings.remove_at(0)


## 黃金時間結束：柔光在 GOLDEN_FADE_SEC 內淡出，粒子與金環當場清空。
func play_golden_end() -> void:
	_golden_on = false
	_golden_parts.clear()
	_golden_rings.clear()
	_golden_banner = 0.0


## 切頁／回到頁面時同步狀態（避免背景期間停住而回頁後還亮著）。
func sync_golden(active: bool) -> void:
	if active:
		_golden_on = true
	else:
		play_golden_end()


## 外部（拖曳撒網）指定目前瞄準點：直接畫準心與張網半徑。
## local 用池塘本地座標；超出池塘就清掉，避免預覽框黏在畫面邊界。
func preview_aim(local: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(local):
		clear_aim()
		return false
	_aim = local
	_show_aim = true
	net_preview = true
	queue_redraw()
	return true


func clear_aim() -> void:
	_show_aim = false
	net_preview = false
	queue_redraw()


## 本地座標是否在池塘內（放開時判斷要不要真的丟網）。
func has_point_local(local: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(local)


func _rarity_color(rarity: String) -> Color:
	if system != null:
		return Color(str(system.call("get_rarity_color", rarity)))
	return Color("#9fd6e8")


# ---------------------------------------------------------------------------
# 繪製
# ---------------------------------------------------------------------------

func _draw() -> void:
	_recalc()
	_draw_water()
	# 柔光畫在魚之前：魚的顏色完全不被覆蓋，只在水色上提亮。
	_draw_golden_glow()

	if system == null:
		return

	var sorted: Array = (system.get("alive") as Array).duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["y_norm"]) < float(b["y_norm"])
	)
	for fish: Dictionary in sorted:
		_draw_fish(fish)

	_draw_projectiles()
	_draw_nets()
	_draw_ripples()
	_draw_splashes()
	_draw_pops()
	_draw_combo_pops()
	_draw_golden_fx()
	_draw_aim()
	_draw_gun()
	_draw_mercy_cutscene()


## 保底過場：金色水波由中心擴散、暗角收縮、中央橫幅。
func play_mercy_cutscene() -> void:
	_mercy_cutscene_t = 0.0


func _draw_mercy_cutscene() -> void:
	if _mercy_cutscene_t < 0.0:
		return
	var t := clampf(_mercy_cutscene_t / MERCY_CUTSCENE_LEN, 0.0, 1.0)
	var fade := sin(t * PI)
	var center := size * 0.5
	# 暗角閃光
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.04, 0.06, 0.55 * fade))
	# 金色水波
	for i in range(3):
		var r := 40.0 + (t * 1.15 + float(i) * 0.28) * size.x * 0.7
		draw_arc(center, r, 0.0, TAU, 64, Color(1.0, 0.84, 0.35, 0.55 * fade), 4.0)
	# 橫幅
	var font := UIStyle.get_bold_font()
	var msg := "海流劇烈翻湧……魚王的憐憫降臨！"
	var fs := 34
	var w := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var band := Rect2(0, center.y - 34, size.x, 68)
	draw_rect(band, Color(0.05, 0.08, 0.10, 0.72 * fade))
	draw_line(Vector2(0, band.position.y), Vector2(size.x, band.position.y), Color(1.0, 0.84, 0.35, 0.9 * fade), 2.0)
	draw_line(Vector2(0, band.end.y), Vector2(size.x, band.end.y), Color(1.0, 0.84, 0.35, 0.9 * fade), 2.0)
	draw_string(font, Vector2((size.x - w) * 0.5, center.y + 12),
		msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.9, 0.6, fade))


func _draw_water() -> void:
	var steps := 24
	for i in range(steps):
		var t := float(i) / float(steps)
		var color := WATER_TOP.lerp(WATER_MID, minf(t * 2.0, 1.0))
		if t > 0.5:
			color = WATER_MID.lerp(WATER_BOTTOM, (t - 0.5) * 2.0)
		draw_rect(Rect2(0, size.y * t, size.x, size.y / float(steps) + 1.0), color)

	for i in range(5):
		var phase := _time * 0.35 + float(i) * 1.3
		var y := 40.0 + float(i) * 26.0 + sin(phase) * 5.0
		draw_line(Vector2(0, y), Vector2(size.x, y), RIPPLE, 6.0)

	draw_rect(Rect2(0, size.y - 90.0, size.x, 90.0), Color(0, 0, 0, 0.22))


func _draw_fish(fish: Dictionary) -> void:
	var pos: Vector2 = system.call("fish_position", fish) as Vector2
	var s := float(fish["size"])
	var dir := float(fish["dir"])
	var color := _rarity_color(str(fish["rarity"]))
	var alpha := 1.0 - float(fish["y_norm"]) * 0.30
	var is_special := bool(fish.get("special", false))
	var ghost := false
	if is_special:
		# 特殊魚：整條魚發亮＋週期性半透明（隱身時只剩 12% 輪廓）。
		# 隱身時仍然打得到（判定半徑不變），所以一定要留一點輪廓，
		# 不然玩家會以為牠消失了。
		ghost = bool(system.call("fish_is_ghost", fish))
		if ghost:
			alpha *= 0.12
		# 外圈光暈：讓「這隻不一樣」一眼可辨，不用讀名字。
		draw_circle(pos, s * 2.1, Color(color.r, color.g, color.b, alpha * 0.16))
		draw_arc(pos, s * 1.75, 0.0, TAU, 32,
			Color(color.r, color.g, color.b, alpha * 0.55), 3.0)

	var body := Color(color.r, color.g, color.b, alpha)
	# 隱身時只剩水波紋：三圈淡弧暗示「這裡有東西」，不畫實體。
	if ghost:
		for i in range(3):
			var rr := s * (2.4 + 0.5 * float(i))
			draw_arc(pos, rr, _time * 0.9 + float(i) * 0.7, _time * 0.9 + float(i) * 0.7 + 2.2,
				20, Color(0.8, 0.95, 1.0, 0.10 - float(i) * 0.02), 2.0)
		return

	var points := PackedVector2Array()
	var segments := 18
	for i in range(segments):
		var a := float(i) / float(segments) * TAU
		points.append(pos + Vector2(cos(a) * s * 1.35, sin(a) * s * 0.85))
	draw_colored_polygon(points, body)

	var tail_x := pos.x - dir * s * 1.3
	var tail := PackedVector2Array([
		Vector2(tail_x, pos.y),
		Vector2(tail_x - dir * s * 0.75, pos.y - s * 0.6),
		Vector2(tail_x - dir * s * 0.75, pos.y + s * 0.6),
	])
	draw_colored_polygon(tail, Color(body.r, body.g, body.b, alpha * 0.85))

	var eye := pos + Vector2(dir * s * 0.7, -s * 0.18)
	draw_circle(eye, s * 0.16, Color(1, 1, 1, alpha))
	draw_circle(eye + Vector2(dir * s * 0.05, 0), s * 0.08, Color(0.08, 0.1, 0.14, alpha))

	# 不在魚身上畫外環：那圈會被誤認成「判定框壞掉」。
	# 體型差異改由本體大小與尾鰭厚度呈現。


func _draw_gun() -> void:
	var base := Rect2(_muzzle.x - 34.0, _muzzle.y - 12.0, 68.0, 26.0)
	draw_rect(base, Color("#2c3f52"))
	draw_line(_muzzle, _muzzle + Vector2(0, -42), Color("#9fd6e8"), 6.0)
	draw_circle(_muzzle, 7.0, Color("#dff4fb"))


func _draw_projectiles() -> void:
	var list: Array = system.get("projectiles") as Array
	for proj: Dictionary in list:
		var pos: Vector2 = proj["pos"]
		var dir: Vector2 = proj["dir"]
		if str(proj["kind"]) == "spear":
			# 不再畫大圓圈：碰撞是「魚叉本體線段（長度＋粗度）」，
			# 所以只畫實際的細長叉身與叉尖，外觀與判定完全一致。
			var length := float(system.call("get_spear_length"))
			var half_w := float(system.call("get_spear_half_width"))
			var tail := pos - dir * length
			var side := Vector2(-dir.y, dir.x)
			draw_line(tail, pos, Color("#e8fbff"), maxf(2.0, half_w * 2.0))
			draw_line(tail, tail + dir * (length * 0.18), Color("#8fd8ef"), maxf(1.0, half_w * 0.9))
			# 叉尖：兩根斜刺＋尖端，看得出是魚叉而不是一條線。
			draw_line(pos - dir * 6.0, pos + dir * 8.0, Color("#ffffff"), maxf(2.0, half_w * 1.2))
			draw_line(pos, pos + side * (half_w * 2.2) - dir * (half_w * 1.2), Color("#ffffff"), 2.0)
			draw_line(pos, pos - side * (half_w * 2.2) - dir * (half_w * 1.2), Color("#ffffff"), 2.0)
		else:
			# 網子本體是一顆小球：外圈淡線才是爆開後的捕獲半徑，
			# 兩者畫在一起玩家才看得懂「現在很小、碰到才張大」。
			var radius := float(proj.get("radius", 130.0))
			var hit_radius := float(proj.get("hit_radius", 26.0))
			draw_arc(pos, radius, 0.0, TAU, 48, Color(0.62, 0.9, 0.78, 0.20), 2.0)
			draw_circle(pos, hit_radius, Color(0.62, 0.9, 0.78, 0.85))
			# 簡易網紋，看得出是一張網而不是一顆球。
			for i in range(3):
				var r := hit_radius * (0.35 + 0.22 * float(i))
				draw_arc(pos, r, 0.0, TAU, 16, Color(0.10, 0.28, 0.22, 0.55), 1.0)


func _draw_nets() -> void:
	for n: Dictionary in _nets:
		var t := float(n["life"]) / 0.55
		var pos: Vector2 = n["pos"]
		var radius := float(n["radius"])
		var color := Color(0.62, 0.9, 0.78, 1.0 - t)
		draw_arc(pos, radius * (0.55 + t * 0.45), 0.0, TAU, 44, color, 3.0)
		var grid_color := Color(0.62, 0.9, 0.78, (1.0 - t) * 0.5)
		for i in range(1, 6):
			draw_arc(pos, radius * (0.55 + t * 0.45) * float(i) / 6.0, 0.0, TAU, 32, grid_color, 1.0)
		for i in range(6):
			var ang := TAU * float(i) / 6.0
			draw_line(
				pos + Vector2(cos(ang), sin(ang)) * radius * 0.2,
				pos + Vector2(cos(ang), sin(ang)) * radius * (0.55 + t * 0.45),
				grid_color, 1.0
			)


func _draw_ripples() -> void:
	for r: Dictionary in _ripples:
		var t := float(r["life"]) / 0.9
		draw_arc(r["pos"], 8.0 + t * 34.0, 0.0, TAU, 24, Color(1, 1, 1, (1.0 - t) * 0.22), 2.0)


## 水花：一圈外擴的圓弧＋（3 連以上）幾道向外濺的水滴。
## 全部用 draw_arc／draw_circle 現場畫，沒有粒子節點也沒有隨機數，畫面不會漂移。
func _draw_splashes() -> void:
	for sp: Dictionary in _splashes:
		var t := float(sp["life"]) / SPLASH_LEN
		var tier := _combo_tier(int(sp["strength"]))
		var pos: Vector2 = sp["pos"]
		var fade := 1.0 - t
		var radius := 10.0 + t * (20.0 + float(tier) * 6.0)
		draw_arc(pos, radius, 0.0, TAU, 20,
			Color(0.85, 0.97, 1.0, fade * (0.22 + float(tier) * 0.1)), 1.5 + float(tier) * 0.6)
		# 第二圈內縮的水波，讓「有打到東西」的體感更明確。
		draw_arc(pos, radius * 0.55, 0.0, TAU, 16,
			Color(1, 1, 1, fade * (0.16 + float(tier) * 0.08)), 1.2)
		if tier <= 0:
			continue
		var drips := 4 if tier == 1 else 8
		var spread := 16.0 + t * (14.0 + float(tier) * 5.0)
		for i in drips:
			var ang := TAU * float(i) / float(drips) - PI * 0.5
			var p := pos + Vector2(cos(ang), sin(ang)) * spread
			draw_circle(p, 1.6 + float(tier) * 0.5,
				Color(0.9, 0.99, 1.0, fade * (0.35 + float(tier) * 0.12)))


## 連擊數字：上浮＋淡出。2 連以下不跳數字（只留水花），避免每發都閃一個 1。
func _draw_combo_pops() -> void:
	var font := UIStyle.get_bold_font()
	for cp: Dictionary in _combo_pops:
		var combo := int(cp["combo"])
		if combo < 2:
			continue
		var tier := _combo_tier(combo)
		var t := float(cp["life"]) / COMBO_POP_LEN
		var fade := 1.0 - t
		var pos: Vector2 = cp["pos"]
		var base := Color(1.0, 0.93, 0.62) if tier < 3 else Color(1.0, 0.82, 0.35)
		var text := "連擊 %d" % combo
		var fs := 26 + tier * 4
		var rise := 34.0 + t * 40.0
		var at := pos + Vector2(-float(text.length()) * float(fs) * 0.18, -rise)
		# 描邊：池塘底色偏暗，純色字會糊掉。
		draw_string(font, at + Vector2(1.5, 1.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			Color(0, 0, 0, fade * 0.45))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			Color(base.r, base.g, base.b, fade * (0.75 + float(tier) * 0.08)))


## 柔和金色場景光：上下兩層低透明度漸層＋一圈內縮光暈，強度隨 _golden_glow 變化。
## 只提亮水色，畫在魚底下，因此魚的顏色與辨識度不受影響。
func _draw_golden_glow() -> void:
	if _golden_glow <= 0.001:
		return
	# 呼吸感：0.9～1.0 之間緩慢起伏，避免死板的固定亮度。
	var pulse := 0.9 + 0.1 * sin(_time * 2.4)
	var a := _golden_glow * pulse
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(1.0, 0.82, 0.35, 0.06 * a))
	draw_rect(Rect2(0, 0, w, h * 0.42), Color(1.0, 0.88, 0.45, 0.07 * a))
	draw_rect(Rect2(0, h * 0.78, w, h * 0.22), Color(1.0, 0.78, 0.30, 0.05 * a))
	draw_arc(Vector2(w * 0.5, h * 0.42), minf(w, h) * 0.46, 0.0, TAU, 40,
		Color(1.0, 0.86, 0.42, 0.10 * a), 3.0)


## 啟動粒子、刷新金環與「黃金時間」橫幅（畫在魚之上，壽命極短）。
func _draw_golden_fx() -> void:
	for gp: Dictionary in _golden_parts:
		var t := float(gp["life"]) / GOLDEN_PART_LEN
		var fade := 1.0 - t
		draw_circle(gp["pos"] as Vector2, float(gp["size"]) * (1.0 - t * 0.5),
			Color(1.0, 0.87, 0.45, fade * 0.55))
	for gr: Dictionary in _golden_rings:
		var t := float(gr["life"]) / GOLDEN_RING_LEN
		var fade := 1.0 - t
		var base := 70.0 if bool(gr["big"]) else 34.0
		draw_arc(gr["pos"] as Vector2, 12.0 + t * base, 0.0, TAU, 32,
			Color(1.0, 0.86, 0.42, fade * (0.42 if bool(gr["big"]) else 0.30)),
			3.0 if bool(gr["big"]) else 2.0)
	if _golden_banner <= 0.0:
		return
	var t2 := 1.0 - clampf(_golden_banner / GOLDEN_BANNER_LEN, 0.0, 1.0)
	var fade2 := 1.0 - t2
	var font := UIStyle.get_bold_font()
	var text := "黃金時間"
	var fs := 44
	var at := Vector2(size.x * 0.5 - 88.0, size.y * 0.30 - t2 * 10.0)
	draw_string(font, at + Vector2(2, 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
		Color(0, 0, 0, fade2 * 0.45))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
		Color(1.0, 0.88, 0.45, fade2 * 0.95))


func _draw_pops() -> void:
	var font := UIStyle.get_bold_font()
	for p: Dictionary in _pops:
		var t := float(p["life"]) / 0.9
		var color: Color = p["color"]
		var text := str(p["text"])
		if text.is_empty():
			# 空拋／0 分不飄「+0」，避免沒命中卻跳數字。
			if int(p["score"]) <= 0:
				continue
			text = "+%d" % int(p["score"])
		draw_string(
			font,
			(p["pos"] as Vector2) + Vector2(-14, -30.0 - t * 44.0),
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, 32,
			Color(color.r, color.g, color.b, 1.0 - t)
		)


func _draw_aim() -> void:
	if not _show_aim:
		return
	var c := Color(1, 1, 1, 0.55)
	draw_arc(_aim, 20.0, 0.0, TAU, 26, c, 2.0)
	draw_line(_aim + Vector2(-30, 0), _aim + Vector2(-10, 0), c, 2.0)
	draw_line(_aim + Vector2(10, 0), _aim + Vector2(30, 0), c, 2.0)
	draw_line(_aim + Vector2(0, -30), _aim + Vector2(0, -10), c, 2.0)
	draw_line(_aim + Vector2(0, 10), _aim + Vector2(0, 30), c, 2.0)
	draw_line(_muzzle, _aim, Color(1, 1, 1, 0.10), 2.0)

	if not net_mode and not net_preview and system != null:
		# 魚叉模式：畫出實際叉身長度與粗度（碰撞是線段，不是圓）。
		var aim_dir := (_aim - _muzzle).normalized()
		if aim_dir == Vector2.ZERO:
			aim_dir = Vector2.UP
		var length := float(system.call("get_spear_length"))
		var half_w := float(system.call("get_spear_half_width"))
		draw_line(_aim - aim_dir * length, _aim, Color(1, 1, 1, 0.35), maxf(2.0, half_w * 2.0))
		draw_arc(_aim, maxf(half_w, 2.0), 0.0, TAU, 16, Color(1, 1, 1, 0.45), 1.5)

	if (net_mode or net_preview) and system != null:
		# 撒網模式：外圈就是實際張網半徑
		var radius := float(system.call("get_net_radius"))
		draw_circle(_aim, radius, Color(0.62, 0.9, 0.78, 0.10))
		draw_arc(_aim, radius, 0.0, TAU, 48, Color(0.62, 0.9, 0.78, 0.75), 3.0)
