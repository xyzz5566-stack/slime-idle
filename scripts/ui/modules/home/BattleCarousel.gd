extends Control

## ============================================================================
## home/BattleCarousel.gd — 首頁的「打鬥輪播」
##
## 為什麼要有這個：首頁原本只有一隻史萊姆站著，玩家開遊戲看不到
## 「我在打什麼」。這裡用程式畫出史萊姆 vs 目前關卡敵人的自動對打，
## 純視覺不影響任何數值（不呼叫 BattleSystem，不扣體力、不給獎勵）。
##
## 全程 _draw()，不新增任何圖檔：素材是圓形＋眼睛，跟 SlimeView 一致。
## ============================================================================

## 輪播的每一格：{name, color, hp} —— 由首頁從 StageSystem 目前關卡帶入。
var opponents: Array[Dictionary] = []

var _t: float = 0.0
var _index: int = 0
var _swap_cd: float = 0.0
var _flash: float = 0.0
var _hit_t: float = 0.0
var _next_hit: float = 1.2


func _ready() -> void:
	custom_minimum_size = Vector2(0, 300)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func set_opponents(list: Array[Dictionary]) -> void:
	opponents = list
	if _index >= opponents.size():
		_index = 0
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta

	# 每 6 秒換一位對手，讓輪播有變化但不會讓眼睛累。
	_swap_cd -= delta
	if _swap_cd <= 0.0:
		_swap_cd = 6.0
		if opponents.size() > 1:
			_index = (_index + 1) % opponents.size()

	# 假裝在打：定期觸發一次撞擊動畫。
	_next_hit -= delta
	if _next_hit <= 0.0:
		_next_hit = randf_range(0.9, 1.8)
		_hit_t = 0.22
	if _hit_t > 0.0:
		_hit_t -= delta
	if _flash > 0.0:
		_flash -= delta

	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return

	var mid_y := h * 0.56

	# 地面陰影
	draw_rect(Rect2(0, h - 34.0, w, 34.0), Color(0, 0, 0, 0.18))

	# 我方史萊姆（左）：碰撞時往右衝一點
	var lunge := sin(maxf(0.0, _hit_t) / 0.22 * PI) * 26.0
	var mine_x := w * 0.28 + lunge
	var mine_r := 62.0 + sin(_t * 2.0) * 2.0
	_draw_slime(Vector2(mine_x, mid_y), mine_r, Color("#6ee7b7"), true)

	# 對手（右）
	if not opponents.is_empty():
		var foe: Dictionary = opponents[_index % opponents.size()]
		var foe_color := Color(str(foe.get("color", "#ff8a7a")))
		var hurt := maxf(0.0, _hit_t) / 0.22
		var foe_x := w * 0.72 - lunge * 0.6
		_draw_slime(Vector2(foe_x, mid_y), 58.0, foe_color.lightened(hurt * 0.45), false)

		# 對手的名字與血條（純裝飾，數值不是即時血量）
		var font := UIStyle.get_font()
		var label := str(foe.get("name", "敵人"))
		draw_string(font, Vector2(w * 0.72 - 70.0, mid_y + 110.0), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.fs(22), Color("#cfe1ee", 0.8))

	# 中間的「VS」
	var vs_font := UIStyle.get_bold_font()
	var vs_pos := Vector2(w * 0.5 - 26.0, mid_y + 8.0)
	draw_string(vs_font, vs_pos, "VS", HORIZONTAL_ALIGNMENT_LEFT, -1,
		UIStyle.fs(26), Color(1, 1, 1, 0.22))


## 畫一隻史萊姆：水滴形身體 + 兩顆眼睛。
##
## 注意：不要「先畫橢圓再補一條底線」——補的點會跟弧線交叉，
## 多邊形自相交就會被填成一塊被切平的怪形狀（實際踩過）。
## 這裡用單一封閉曲線：下半圓 + 上方收尖，一筆畫完。
func _draw_slime(center: Vector2, radius: float, color: Color, facing_right: bool) -> void:
	var points := PackedVector2Array()
	var segments := 36
	for i in range(segments):
		var t := float(i) / float(segments)
		# 0 → 1 走一圈：先右半、再左半，用角度參數保證封閉且不自交。
		var a := t * TAU
		var dx := cos(a)
		var dy := sin(a)
		# 上半（dy < 0）依 |dx| 收窄，做出水滴尖；下半維持圓弧。
		var taper := 1.0
		if dy < 0.0:
			taper = 1.0 - 0.34 * pow(absf(dx), 0.85)
		points.append(center + Vector2(dx * radius * taper, dy * radius))

	draw_colored_polygon(points, color)

	# 眼睛
	var eye_dx := radius * 0.26
	var eye_y := center.y - radius * 0.06
	var eye_r := maxf(2.0, radius * 0.075)
	var dir := 1.0 if facing_right else -1.0
	draw_circle(Vector2(center.x - eye_dx + dir * 4.0, eye_y), eye_r, Color("#1f2d3a"))
	draw_circle(Vector2(center.x + eye_dx + dir * 4.0, eye_y), eye_r, Color("#1f2d3a"))

	# 高光
	draw_circle(center + Vector2(-radius * 0.32, -radius * 0.40),
		maxf(3.0, radius * 0.13), Color(1, 1, 1, 0.22))
