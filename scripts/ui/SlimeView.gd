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

	queue_redraw()


## 跳一下（收成、戰鬥勝利時呼叫）
func play_bounce(strength: float = 1.0) -> void:
	_bounce_strength = clampf(strength, 0.0, 2.0)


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

	_draw_looks(origin, radius)
	_draw_face(origin, radius)
	_draw_headwear(origin, radius)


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
