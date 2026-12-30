class_name ToolIcon
extends Control

## ============================================================================
## ToolIcon.gd — 捕魚工具列圖示（可替換 PNG）
##
## 美術尚未定案：先畫簡易線稿佔位，之後把圖丟到
## res://assets/ui/tools/<key>.png（或 .svg）就會自動替換，不必改程式。
## key：spear（魚叉）、net（漁網）。找不到檔案不是錯誤，只是還沒換皮。
## ============================================================================

const ICON_DIR: String = "res://assets/ui/tools"

var icon_key: String = "spear"
var tint: Color = Color(1, 1, 1, 1)

var _texture: Texture2D = null


func set_icon_key(key: String) -> void:
	icon_key = key
	_texture = null
	for ext: String in ["png", "svg"]:
		var path := "%s/%s.%s" % [ICON_DIR, key, ext]
		if not ResourceLoader.exists(path):
			continue
		var res: Variant = ResourceLoader.load(path)
		if res is Texture2D:
			_texture = res as Texture2D
			break
	queue_redraw()


func set_tint(color: Color) -> void:
	tint = color
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 2.0 or h <= 2.0:
		return
	if _texture != null:
		draw_texture_rect(_texture, Rect2(Vector2.ZERO, size), false, tint)
		return

	var span := minf(w, h)
	if icon_key == "net":
		var center := size * 0.5
		var radius := span * 0.40
		draw_arc(center, radius, 0.0, TAU, 26, tint, 2.5)
		for i in range(2):
			var k := float(i + 1) / 3.0
			draw_arc(center, radius * k, 0.0, TAU, 20,
				Color(tint.r, tint.g, tint.b, tint.a * 0.45), 1.5)
		draw_line(center + Vector2(radius * 0.72, radius * 0.72),
			Vector2(w * 0.93, h * 0.93), tint, 2.5)
		return

	# 魚叉：斜桿 + 兩根倒刺。
	var tip := Vector2(w * 0.78, h * 0.20)
	var base := Vector2(w * 0.20, h * 0.80)
	draw_line(base, tip, tint, 3.0)
	var dir := (tip - base).normalized()
	var side := Vector2(-dir.y, dir.x)
	var barb := tip - dir * span * 0.28
	draw_line(tip, barb + side * span * 0.20, tint, 3.0)
	draw_line(tip, barb - side * span * 0.20, tint, 3.0)
