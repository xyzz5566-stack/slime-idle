class_name FloatText
extends Node

## ============================================================================
## FloatText.gd — 飄字（挖礦／收成回饋）
##
## 為什麼要有：挖到礦、收到作物時，只跳一行 toast 玩家根本不知道是哪一格
## 給的。直接在該格上方往上飄「+1 藍晶礦」，顏色跟礦種一致，一瞬間就懂。
##
## 純視覺，不影響任何數值；節點動畫結束就自動 free。
##
## 2026-12-12：字級放大、粗體、厚描邊＋陰影，並加一段「彈出」縮放。
## 之前 30 級細字在亮色礦格上幾乎看不到，玩家回報「飄字一閃就沒了」。
## ============================================================================


## 在 parent 的 local 座標 pos 處往上飄一段文字。
static func spawn(
	parent: Control, pos: Vector2, text: String, color: Color,
	font_size: int = 36, rise: float = 110.0, duration: float = 1.1
) -> Label:
	if parent == null or not is_instance_valid(parent):
		return null

	var label := UIStyle.title(text, font_size, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 50
	# 厚描邊：礦色有亮有暗，沒有描邊在亮色格子上會直接消失。
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 12)
	# 陰影再加一層保險，深色底與亮色底都讀得到。
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	label.add_theme_constant_override("shadow_offset_x", 3)
	label.add_theme_constant_override("shadow_offset_y", 4)
	label.size = Vector2(560, 74)
	label.position = pos - Vector2(280, 37)
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2(0.7, 0.7)
	parent.add_child(label)

	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", label.position + Vector2(0, -rise), duration)
	tween.tween_property(label, "scale", Vector2(1.12, 1.12), 0.16)
	tween.tween_property(label, "scale", Vector2(1.0, 1.0), 0.12).set_delay(0.16)
	tween.tween_property(label, "modulate:a", 0.0, duration * 0.45).set_delay(duration * 0.55)
	tween.chain().tween_callback(label.queue_free)
	return label
