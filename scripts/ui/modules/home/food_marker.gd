extends Control

## ============================================================================
## food_marker.gd — 全螢幕主頁「中央那顆食物」的占位美術
##
## 現階段用程序畫（金色圓 + 高光 + 地面影子），目的是先把版面與動線定下來。
## 之後接正式素材時，只要把 _draw() 換成 draw_texture_rect() 即可，
## 外部（page.gd）完全不用改。
## ============================================================================

## owner 2026-12-29：只是「開食物倉庫」的按鈕，不做互動演出，
## 縮到 48（直徑 96）不擋視線，也還在一指可點範圍。
const BASE_RADIUS: float = 48.0

var _t: float = 0.0
var pulse: float = 1.0


func _ready() -> void:
	# 這是「食物庫存」的點擊入口，必須收事件（先前 IGNORE 會讓點擊穿透到舞台）。
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := BASE_RADIUS * pulse
	# 呼吸：2.6 秒一循環，幅度 4%（吃到會用 pulse 放大一次）。
	var breathe := 1.0 + sin(_t * 2.4) * 0.04
	r *= breathe

	# 地面影子：壓扁的橢圓，不隨呼吸浮動
	draw_set_transform(c + Vector2(0.0, r * 0.92), 0.0, Vector2(1.0, 0.30))
	draw_circle(Vector2.ZERO, r * 1.05, Color(0.0, 0.0, 0.0, 0.16))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 本體：三段同心圓做出球面感（由深到亮）
	draw_circle(c, r, Color("#f2b31c"))
	draw_circle(c + Vector2(-r * 0.10, -r * 0.12), r * 0.86, Color("#ffc93c"))
	draw_circle(c + Vector2(-r * 0.18, -r * 0.22), r * 0.52, Color("#ffe07a"))

	# 高光：左上兩點（大 + 小），與角色光源同方向
	draw_circle(c + Vector2(-r * 0.34, -r * 0.40), r * 0.20, Color(1, 1, 1, 0.55))
	draw_circle(c + Vector2(-r * 0.10, -r * 0.56), r * 0.075, Color(1, 1, 1, 0.65))

	# 下緣反光：讓它讀成「圓的」而不是貼紙
	draw_set_transform(c + Vector2(0.0, r * 0.62), 0.0, Vector2(1.0, 0.28))
	draw_circle(Vector2.ZERO, r * 0.34, Color(1.0, 0.95, 0.72, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
