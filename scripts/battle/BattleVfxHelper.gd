extends RefCounted
## BattleVfxHelper — 場內傷害跳字、受擊閃白、技能彈道／光效與開箱噴寶視覺特效。
## 預設 enabled=false 以維持既有畫面完全一致；啟用後才顯示跳字與閃白。

var field: Variant = null

## 是否啟用新增的跳字／閃白演出（預設關閉＝零畫面變化）。
var enabled: bool = false

## 傷害跳字：{ "pos": Vector2, "text": String, "life": float, "max": float, "crit": bool }
var floaters: Array[Dictionary] = []
## 受擊閃白：enemy_id -> 剩餘秒數。
var hit_flash: Dictionary = {}

const FLOATER_LIFE: float = 0.7


func _init(owner_field: Variant) -> void:
	field = owner_field


func reset() -> void:
	floaters.clear()
	hit_flash.clear()


## 敵方受傷時呼叫（由 BattleField 的 enemy_damaged 轉發）。
func on_enemy_damaged(enemy_id: String, damage: float, pos: Vector2) -> void:
	if not enabled:
		return
	hit_flash[enemy_id] = 0.12
	var ratio: float = clampf(damage / maxf(1.0, float(field._base_atk)), 0.0, 9.0)
	floaters.append({
		"pos": pos,
		"text": str(int(round(damage))),
		"life": FLOATER_LIFE,
		"max": FLOATER_LIFE,
		"crit": ratio >= 1.9,
	})


func tick(delta: float) -> void:
	if not enabled:
		return
	if not floaters.is_empty():
		var keep: Array[Dictionary] = []
		for f: Dictionary in floaters:
			f["life"] = float(f.get("life", 0.0)) - delta
			if float(f["life"]) > 0.0:
				keep.append(f)
		floaters = keep
	if not hit_flash.is_empty():
		var keys: Array = hit_flash.keys()
		for k: Variant in keys:
			var v: float = float(hit_flash.get(k, 0.0)) - delta
			if v <= 0.0:
				hit_flash.erase(k)
			else:
				hit_flash[k] = v


func flash_amount(enemy_id: String) -> float:
	if not enabled:
		return 0.0
	return clampf(float(hit_flash.get(enemy_id, 0.0)) / 0.12, 0.0, 1.0)


## 技能彈道光效。
func draw_projectiles(ci: CanvasItem, projectiles: Array[Dictionary], radius: float) -> void:
	for pr: Dictionary in projectiles:
		ci.draw_circle(pr.get("pos", Vector2.ZERO), radius, Color("#ffe08a"))


## 開箱噴寶：寶箱本體、倒數光暈與開啟爆閃。
func draw_chest(ci: CanvasItem, helper: Variant) -> void:
	var flash: float = float(helper.chest_flash)
	if flash <= 0.0 and not bool(helper.chest_active):
		return
	var c: Vector2 = helper.chest_pos
	var size := Vector2(96.0, 72.0)
	if flash > 0.0:
		# 開箱光效：一圈擴散光環。
		var t: float = 1.0 - (flash / 0.6)
		for i in range(3):
			var r: float = 60.0 + 150.0 * t + float(i) * 40.0
			ci.draw_arc(c, r, 0.0, TAU, 48, Color(1.0, 0.85, 0.35, 0.55 * (1.0 - t)), 8.0, true)
		ci.draw_circle(c, 40.0 + 60.0 * t, Color(1.0, 0.92, 0.55, 0.35 * (1.0 - t)))
		return
	var pulse2: float = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.008)
	ci.draw_circle(c, 86.0, Color(1.0, 0.82, 0.28, 0.16 + 0.12 * pulse2))
	var rect := Rect2(c - size * 0.5, size)
	ci.draw_rect(rect, Color("#8a5a1e"), true)
	ci.draw_rect(rect, Color("#ffd166"), false, 4.0)
	ci.draw_rect(Rect2(rect.position, Vector2(size.x, size.y * 0.34)), Color("#a8702a"), true)
	ci.draw_rect(Rect2(rect.position + Vector2(size.x * 0.44, size.y * 0.30), Vector2(size.x * 0.12, size.y * 0.28)),
		Color("#ffd166"), true)


## 傷害跳字繪製。
func draw_floaters(ci: CanvasItem) -> void:
	if not enabled:
		return
	for f: Dictionary in floaters:
		var life: float = float(f.get("life", 0.0))
		var mx: float = maxf(0.001, float(f.get("max", 1.0)))
		var t: float = clampf(1.0 - life / mx, 0.0, 1.0)
		var pos: Vector2 = f.get("pos", Vector2.ZERO) - Vector2(0.0, 40.0 * t)
		var col: Color = Color("#ffd166") if bool(f.get("crit", false)) else Color("#ffffff")
		col.a = 1.0 - t
		ci.draw_string(ThemeDB.fallback_font, pos, str(f.get("text", "")), HORIZONTAL_ALIGNMENT_CENTER, -1, 28, col)
