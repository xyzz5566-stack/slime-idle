class_name SlimeView
extends Control

## ============================================================================
## SlimeView.gd — 程序化繪製的史萊姆
##
## 為什麼用 _draw() 而不是 Sprite2D：這階段沒有美術資源，用程式畫出可辨識的
## 史萊姆輪廓，UI 版面與互動就能先驗證。之後換成 AnimatedSprite2D 時，
## 只要把這支換掉，外部 API（set_cosmetics / play_bounce）不變。
## ============================================================================

var body_color: Color = Color("#6ee7b7")
var headwear_id: String = ""
var expression_id: String = ""

## 體型成長倍率（SlimeLevelSystem.get_body_scale()）：1.0 = 原始大小。
## 只用來放大「身體半徑」，不動物件本身的 Control 尺寸，版面才不會跳動。
var body_scale: float = 1.0
## 進階外觀特徵（大突破解鎖）：aura / crown。
var look_ids: Array[String] = []

var _bounce_t: float = 0.0
var _bounce_strength: float = 0.0
var _blink_t: float = 0.0
var _next_blink: float = 3.0

## 體內食物演出（進食回饋）。-1 = 沒東西在消化。
## 規格見 docs/DIGEST_TREATMENT_SPEC.md：只縮小、不淡出，色相全程不動。
var _food_color: Color = Color.WHITE
var _food_t: float = -1.0
var _burst: bool = false
## 食物在嘴裡待幾秒才開始縮（吞下去的那一拍）。
const FOOD_SWALLOW_DELAY: float = 0.18
## 從「進嘴」到「完全消失」的總時長。
const FOOD_DIGEST_TIME: float = 1.35


func _ready() -> void:
	custom_minimum_size = Vector2(420, 420)
	set_process(true)


func _process(delta: float) -> void:
	# 待機呼吸感：讓畫面不至於完全靜止。
	_bounce_t += delta
	_bounce_strength = lerpf(_bounce_strength, 0.0, delta * 6.0)

	_next_blink -= delta
	if _next_blink <= 0.0:
		_blink_t = 0.12
		_next_blink = randf_range(2.5, 5.5)

	if _blink_t > 0.0:
		_blink_t -= delta

	if _food_t >= 0.0:
		_food_t += delta
		if _food_t >= FOOD_SWALLOW_DELAY + FOOD_DIGEST_TIME:
			_food_t = -1.0
			_burst = false

	queue_redraw()


## 跳一下（收成、戰鬥勝利時呼叫）
func play_bounce(strength: float = 1.0) -> void:
	_bounce_strength = clampf(strength, 0.0, 2.0)


## 餵食演出入口：把一顆料理畫進體內再讓它消失。
## 同一時間只演一顆——呼叫端要負責排隊（連餵 0.15 秒一份比這短很多）。
func show_food(food_color: Color) -> void:
	_food_color = food_color
	_food_t = 0.0
	queue_redraw()


## 一鍵餵全部的特寫：多顆同時湧入，比單顆大也消失得慢一點。
func show_food_burst(food_color: Color) -> void:
	_food_color = food_color
	_food_t = 0.0
	_burst = true
	_bounce_strength = 1.2
	queue_redraw()


func is_digesting() -> bool:
	return _food_t >= 0.0


func set_cosmetics(new_headwear: String, new_expression: String) -> void:
	headwear_id = new_headwear
	expression_id = new_expression
	queue_redraw()


func set_body_color(color: Color) -> void:
	body_color = color
	queue_redraw()


## 設定體型倍率（帶平滑過渡，避免升級瞬間「啪」地變大）。
func set_body_scale(scale: float) -> void:
	var target := clampf(scale, 0.5, 2.5)
	if is_equal_approx(target, body_scale):
		return
	body_scale = target
	queue_redraw()


func set_looks(ids: Array) -> void:
	look_ids.clear()
	for item: Variant in ids:
		var id := str(item)
		if not id.is_empty() and not look_ids.has(id):
			look_ids.append(id)
	queue_redraw()


func _draw() -> void:
	var size := get_size()
	var center := Vector2(size.x * 0.5, size.y * 0.58)
	var base_radius := minf(size.x, size.y) * 0.30 * body_scale

	# 呼吸 + 跳躍位移
	var breathe := sin(_bounce_t * 1.8) * 0.012
	var lift := -absf(sin(_bounce_t * 3.0)) * 0.0
	var squash := 1.0 + breathe + _bounce_strength * 0.06
	var stretch := 1.0 - breathe - _bounce_strength * 0.04
	var radius := base_radius * (1.0 + _bounce_strength * 0.08)
	var origin := center + Vector2(0, lift - _bounce_strength * 18.0)

	# 地面陰影（貼在身體底部，不隨尖頂浮動）
	var shadow_w := radius * 1.6 * squash
	var shadow_y := center.y + radius * 0.86
	draw_set_transform(Vector2(origin.x, shadow_y), 0.0, Vector2(1.0, 0.26))
	draw_circle(Vector2.ZERO, shadow_w * 0.5, Color(0, 0, 0, 0.20))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 身體：底部圓潤、上方略尖的果凍形
	var pts := PackedVector2Array()
	var segments := 56
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		# Godot 的 +Y 朝下：sin(a) < 0 才是畫面上半部。
		# 尖頂要長在上方，所以對上半部拉長；底部則略壓平（坐在地上）。
		var sx := cos(a) * radius * squash
		var sy := sin(a) * radius * stretch
		if sin(a) < 0.0:
			# 越靠近正上方拉得越長，做出史萊姆的錐形頭
			var t := -sin(a)
			sy *= 1.0 + 0.34 * pow(t, 3.0)
			# 同時往內收一點，讓尖頂不會太寬
			sx *= 1.0 - 0.20 * pow(t, 6.0)
		else:
			# 底部微壓扁
			sy *= 0.92
		pts.append(origin + Vector2(sx, sy))

	draw_colored_polygon(pts, body_color)

	# 高光（左上，配合尖頂稍微往上）
	draw_circle(origin + Vector2(-radius * 0.34, -radius * 0.46), radius * 0.16,
		Color(1, 1, 1, 0.45))
	draw_circle(origin + Vector2(-radius * 0.12, -radius * 0.62), radius * 0.065,
		Color(1, 1, 1, 0.32))

	_draw_food(origin, radius, squash, stretch)
	_draw_looks(origin, radius)
	_draw_face(origin, radius)
	_draw_headwear(origin, radius)


## 體內的料理：一個沒有高光、柔邊的圓，靠「縮小」消失。
## 為什麼不淡出：兩個對立色相以 RGB 線性混合必經中性灰（見消化規格 §4）。
func _draw_food(origin: Vector2, radius: float, squash: float, stretch: float) -> void:
	if _food_t < 0.0:
		return

	var digest := maxf(0.0, _food_t - FOOD_SWALLOW_DELAY) / FOOD_DIGEST_TIME
	digest = clampf(digest, 0.0, 1.0)
	var grow := 1.0
	# 進嘴階段：0.18 秒內從身體下緣「飛」到嘴邊，順便由 0.55 彈到 1.0。
	# 不跨容器做座標換算 —— 起點與終點都用身體半徑表示，SlimeView 自己算得出來。
	var fly := Vector2(0.0, radius * 0.30)
	if _food_t < FOOD_SWALLOW_DELAY:
		var k := _food_t / FOOD_SWALLOW_DELAY
		grow = lerpf(0.55, 1.0, k)
		var ease_k := 1.0 - pow(1.0 - k, 2.0)
		fly = Vector2(lerpf(-radius * 0.34, 0.0, ease_k),
			lerpf(radius * 1.20, radius * 0.30, ease_k))
	var shrink := 1.0 - digest
	# 一鍵餵食：5 顆從不同方位同時湧入，最後合併成一顆大的吞下。
	if _burst:
		_draw_food_burst_blobs(origin, radius, grow, digest)
		return

	var food_r := radius * 0.34 * grow * shrink * shrink
	if food_r <= 1.0:
		return

	# 色相不動，只把亮度往身體拉。
	var body_l := _luma(body_color)
	var food_l := _luma(_food_color)
	var target_l := body_l - 0.22 if body_l > 0.45 else body_l + 0.22
	var mix_l := lerpf(food_l, target_l, digest * 0.85)
	var blob := _with_luma(_food_color, mix_l)
	# 越消化越沉下去，像被身體吸收而不是浮在表面。
	var sink := radius * 0.10 * digest
	var pos := origin + fly + Vector2(0.0, sink)
	draw_set_transform(pos, 0.0, Vector2(squash, stretch))
	draw_circle(Vector2.ZERO, food_r, blob)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 光子碎屑：只在消化後半段出現，環繞食物往外飄。
	# 用固定相位表而不是亂數，才不會每幀跳動（_draw 每幀都跑）。
	if digest > 0.45:
		_draw_food_sparks(origin + fly + Vector2(0.0, sink), food_r, digest, blob)


## 一次吞入：5 顆從身體外圍往嘴邊收，收斂時才合成一顆。
## 角度用固定表，避免每幀亂跳；半徑用 ease 曲線收，讀成「被吸進去」。
func _draw_food_burst_blobs(origin: Vector2, radius: float, grow: float, digest: float) -> void:
	var converge := clampf(digest / 0.55, 0.0, 1.0)
	var ease_k := 1.0 - pow(1.0 - converge, 3.0)
	var mouth := origin + Vector2(0.0, radius * 0.30)
	var target_r := radius * 0.16 * (1.0 - converge) + radius * 0.40 * converge
	target_r *= (1.0 - maxf(0.0, digest - 0.75) / 0.25)
	if target_r <= 1.0:
		return
	var body_l := _luma(body_color)
	var food_l := _luma(_food_color)
	var target_l := body_l - 0.22 if body_l > 0.45 else body_l + 0.22
	var blob := _with_luma(_food_color, lerpf(food_l, target_l, digest * 0.85))
	# 收斂完成後只剩一顆，避免同時畫 5 顆疊出黑塊。
	if converge >= 1.0:
		draw_circle(mouth, target_r, blob)
		_draw_food_sparks(mouth, target_r, digest, blob)
		return
	for i in range(5):
		var ang := -PI * 0.5 + (float(i) - 2.0) * 0.62
		var far := Vector2(cos(ang), sin(ang)) * radius * 1.55 * (1.0 - ease_k)
		var p := mouth + far
		var r := target_r * 0.62 * grow
		if r <= 1.0:
			continue
		draw_circle(p, r, blob)
	_draw_food_sparks(mouth, target_r, maxf(digest, 0.5), blob)


## 8 顆固定相位的亮點，隨 digest 往外擴散並淡出。
func _draw_food_sparks(at: Vector2, food_r: float, digest: float, tint: Color) -> void:
	var t := (digest - 0.45) / 0.55
	var spread := food_r * (1.1 + 1.6 * t)
	var alpha := (1.0 - t) * 0.85
	for i in range(8):
		var ang := TAU * float(i) / 8.0 + digest * 2.2
		var rr := spread * (0.75 + 0.25 * float(i % 3))
		var p := at + Vector2(cos(ang) * rr, sin(ang) * rr * 0.7)
		var size := food_r * 0.16 * (1.0 - 0.5 * t)
		if size <= 0.4:
			continue
		draw_circle(p, size, Color(tint.r, tint.g, tint.b, alpha))


func _luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


## 近似保色相調亮度：往灰階靠或往白靠，色相分量比例不變。
func _with_luma(c: Color, target: float) -> Color:
	var cur := _luma(c)
	if cur <= 0.001:
		return Color(target, target, target)
	var k := target / cur
	var r := clampf(c.r * k, 0.0, 1.0)
	var g := clampf(c.g * k, 0.0, 1.0)
	var b := clampf(c.b * k, 0.0, 1.0)
	return Color(r, g, b, 1.0)


## 大突破解鎖的進階外觀：光環畫在身體後面，王冠交給 headwear 那條路。
func _draw_looks(origin: Vector2, radius: float) -> void:
	if look_ids.has("aura"):
		var pulse := 0.5 + 0.5 * sin(_bounce_t * 1.6)
		draw_arc(origin, radius * 1.28, 0.0, TAU, 48,
			Color(1.0, 0.82, 0.4, 0.25 + 0.25 * pulse), radius * 0.055)
	if look_ids.has("crown"):
		var top := Vector2(origin.x, origin.y - radius * 1.12)
		var w := radius * 0.40
		var h := radius * 0.24
		for i in range(3):
			var x := -w + w * float(i)
			draw_line(top + Vector2(x, 0), top + Vector2(x, -h),
				Color(1.0, 0.82, 0.4, 0.9), radius * 0.045)


func _draw_face(origin: Vector2, radius: float) -> void:
	var eye_y := origin.y - radius * 0.06
	var eye_dx := radius * 0.26
	var open := _blink_t <= 0.0

	for side in [-1.0, 1.0]:
		var eye_pos := Vector2(origin.x + eye_dx * side, eye_y)
		if open:
			draw_circle(eye_pos, radius * 0.075, Color("#1f2d3a"))
			draw_circle(eye_pos + Vector2(-radius * 0.02, -radius * 0.02),
				radius * 0.028, Color(1, 1, 1, 0.9))
		else:
			# 眨眼：一條弧線
			draw_line(eye_pos - Vector2(radius * 0.06, 0), eye_pos + Vector2(radius * 0.06, 0),
				Color("#1f2d3a"), radius * 0.03)

	# 表情
	var mouth_y := origin.y + radius * 0.26
	match expression_id:
		"happy":
			draw_arc(Vector2(origin.x, mouth_y - radius * 0.04), radius * 0.16,
				deg_to_rad(20), deg_to_rad(160), 16, Color("#1f2d3a"), radius * 0.032)
		"sleepy":
			draw_line(Vector2(origin.x - radius * 0.10, mouth_y),
				Vector2(origin.x + radius * 0.10, mouth_y),
				Color("#1f2d3a"), radius * 0.028)
		"excited":
			draw_circle(Vector2(origin.x, mouth_y), radius * 0.085, Color("#1f2d3a"))
		_:
			# 預設：小小微笑
			draw_arc(Vector2(origin.x, mouth_y - radius * 0.02), radius * 0.10,
				deg_to_rad(30), deg_to_rad(150), 12, Color("#1f2d3a"), radius * 0.026)


func _draw_headwear(origin: Vector2, radius: float) -> void:
	if headwear_id.is_empty():
		return

	var top := Vector2(origin.x, origin.y - radius * 1.12)

	match headwear_id:
		"hat_crown":
			var w := radius * 0.52
			var h := radius * 0.30
			var pts := PackedVector2Array([
				top + Vector2(-w, 0), top + Vector2(-w, -h),
				top + Vector2(-w * 0.5, -h * 0.45), top + Vector2(0, -h * 1.15),
				top + Vector2(w * 0.5, -h * 0.45), top + Vector2(w, -h),
				top + Vector2(w, 0),
			])
			draw_colored_polygon(pts, Color("#ffd166"))
			draw_circle(top + Vector2(0, -h * 1.15), radius * 0.05, Color("#ff8a7a"))
		"hat_bow":
			draw_circle(top + Vector2(-radius * 0.16, 0), radius * 0.13, Color("#ff8a7a"))
			draw_circle(top + Vector2(radius * 0.16, 0), radius * 0.13, Color("#ff8a7a"))
			draw_circle(top, radius * 0.07, Color("#e05a4a"))
		"hat_leaf":
			draw_set_transform(top, deg_to_rad(-25), Vector2(1.0, 0.55))
			draw_circle(Vector2.ZERO, radius * 0.20, Color("#2fa87c"))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_line(top, top + Vector2(radius * 0.16, -radius * 0.10),
				Color("#1f6b4d"), radius * 0.018)
		_:
			# 未知名稱：畫個小圓點提示資料有值
			draw_circle(top, radius * 0.09, Color("#ffd166"))
