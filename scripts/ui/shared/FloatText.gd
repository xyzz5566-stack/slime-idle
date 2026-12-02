class_name FloatText
extends Node

## ============================================================================
## FloatText.gd — 飄字（挖礦／收成回饋）
##
## 為什麼要有：挖到礦、收到作物時，只跳一行 toast 玩家根本不知道是哪一格
## 給的。直接在該格上方往上飄「+1 藍晶礦」，顏色跟礦種一致，一瞬間就懂。
##
## 純視覺，不影響任何數值；節點動畫結束就自動 free。
## ============================================================================


## 在 parent 的 local 座標 pos 處往上飄一段文字。
static func spawn(
	parent: Control, pos: Vector2, text: String, color: Color,
	font_size: int = 30, rise: float = 90.0, duration: float = 0.9
) -> Label:
	if parent == null or not is_instance_valid(parent):
		return null

	var label := UIStyle.label(text, font_size, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 50
	# 描邊：礦色有亮有暗，沒有描邊在亮色格子上會看不見。
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 6)
	label.size = Vector2(360, 40)
	label.position = pos - Vector2(180, 20)
	parent.add_child(label)

	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", label.position + Vector2(0, -rise), duration)
	tween.tween_property(label, "modulate:a", 0.0, duration).set_delay(duration * 0.35)
	tween.chain().tween_callback(label.queue_free)
	return label
