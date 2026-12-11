extends RefCounted
## BattlePortalChestHelper — 場中央傳送門生成、1.5 秒站立蓄力進度更新，
## 以及第 7 關首領寶箱生成與 2.0 秒自動開箱倒數演出。

## 場中央傳送門：半徑與需停留時間（秒）。
const PORTAL_RADIUS: float = 110.0
const PORTAL_HOLD: float = 1.5
## 首領寶箱自動開啟倒數（秒）。
const CHEST_COUNTDOWN: float = 2.0

var field: Variant = null

var active: bool = false
var progress: float = 0.0
var chest_active: bool = false
var chest_pos: Vector2 = Vector2.ZERO
var chest_timer: float = 0.0
## 開箱光效殘留時間（秒），只影響繪製。
var chest_flash: float = 0.0


func _init(owner_field: Variant) -> void:
	field = owner_field


func reset() -> void:
	active = false
	progress = 0.0
	chest_active = false
	chest_timer = 0.0
	chest_flash = 0.0


func center() -> Vector2:
	var arena: Rect2 = field.arena
	return arena.get_center()


## 清完一波並完成三選一後呼叫：在戰場正中央開啟傳送門。
func open_portal() -> void:
	active = true
	progress = 0.0
	field.queue_redraw()


func close_portal() -> void:
	active = false
	progress = 0.0
	field.queue_redraw()


## 0.0～1.0 的蓄力進度（供 HUD 顯示）。
func progress_ratio() -> float:
	return clampf(progress / PORTAL_HOLD, 0.0, 1.0)


func tick_portal(delta: float) -> void:
	if not active:
		return
	var player_pos: Vector2 = field.player_pos
	if player_pos.distance_to(center()) > PORTAL_RADIUS:
		# 離開範圍立刻歸零（不是慢慢消退）。
		progress = 0.0
		return
	progress += delta
	if progress >= PORTAL_HOLD:
		progress = PORTAL_HOLD
		active = false
		field.emit_signal("portal_charged")


## 在指定位置掉落寶箱並開始自動開啟倒數。
func spawn_chest(pos: Vector2) -> void:
	chest_pos = pos
	chest_active = true
	chest_timer = CHEST_COUNTDOWN
	chest_flash = 0.0
	field.queue_redraw()


func is_chest_active() -> bool:
	return chest_active or chest_flash > 0.0


## 剩餘倒數秒數（供 HUD 顯示）。
func get_chest_remaining() -> float:
	return maxf(0.0, chest_timer)


func tick_chest(delta: float) -> void:
	if chest_flash > 0.0:
		chest_flash = maxf(0.0, chest_flash - delta)
	if not chest_active:
		return
	chest_timer -= delta
	if chest_timer <= 0.0:
		chest_timer = 0.0
		chest_active = false
		chest_flash = 0.6
		field.emit_signal("chest_opened")
	field.queue_redraw()


## 傳送門視覺（外圈光暈、蓄力扇段、圓環）。
func draw_portal(ci: CanvasItem) -> void:
	if not active:
		return
	var c: Vector2 = center()
	var pulse: float = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
	ci.draw_circle(c, PORTAL_RADIUS * 1.16, Color(0.42, 0.72, 1.0, 0.10 + 0.08 * pulse))
	ci.draw_circle(c, PORTAL_RADIUS, Color(0.16, 0.30, 0.52, 0.55))
	var ratio: float = progress_ratio()
	if ratio > 0.001:
		var points := PackedVector2Array()
		var steps: int = maxi(6, int(48.0 * ratio))
		points.append(c)
		for i in range(steps + 1):
			var ang: float = -PI * 0.5 + TAU * ratio * (float(i) / float(steps))
			points.append(c + Vector2(cos(ang), sin(ang)) * PORTAL_RADIUS)
		if points.size() >= 3:
			ci.draw_colored_polygon(points, Color(0.46, 0.94, 0.78, 0.62))
	ci.draw_arc(c, PORTAL_RADIUS, 0.0, TAU, 64, Color(0.55, 0.85, 1.0, 0.95), 6.0, true)
	ci.draw_arc(c, PORTAL_RADIUS * 0.86, 0.0, TAU, 64, Color(0.42, 0.72, 1.0, 0.45), 3.0, true)
