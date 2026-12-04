class_name FloatingText
extends Label

## ============================================================================
## FloatingText.gd — 共用跳字（數值回饋）
##
## 為什麼要一個共用元件：烹飪收成、餵食屬性、挖礦礦石都想跳字，
## 各自寫一份 Tween 很容易出現「有的往上飛、有的原地淡出」這種不一致。
##
## 用法（兩行，不用管生命週期）：
##   FloatingText.spawn(parent, "ATK +12", UIStyle.MINT, Vector2(540, 700))
##   FloatingText.spawn_center_top(shell, "HP +50", UIStyle.GOLD)
##
## 自己會 queue_free，呼叫端不需要保存參考。
## ============================================================================

const RISE: float = 110.0
const LIFE: float = 1.15


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 描邊讓跳字在深色底與格子上都看得清楚（純色字在礦格上會糊掉）。
	add_theme_constant_override("outline_size", 8)
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.65))
	pivot_offset = size * 0.5


## 在 parent 的座標系裡，以 pos 為中心跳字。
static func spawn(
	parent: Node,
	text: String,
	color: Color,
	pos: Vector2,
	font_size: int = 40
) -> Label:
	if parent == null or text.is_empty():
		return null
	var node := Label.new()
	node.set_script(load("res://scripts/ui/shared/FloatingText.gd"))
	node.text = text
	node.add_theme_font_override("font", UIStyle.get_bold_font())
	node.add_theme_font_size_override("font_size", UIStyle.fs(font_size))
	node.add_theme_color_override("font_color", color)
	parent.add_child(node)

	# 用文字實際大小置中，避免長短字串左右不對稱。
	var text_size := node.get_minimum_size()
	node.size = text_size
	node.position = pos - text_size * 0.5
	node._play()
	return node


## 畫面中央偏上的一次性跳字（烹飪收成／餵食屬性）。
## 沒有外殼時直接退化成 console 輸出，單頁測試不會壞。
static func spawn_center_top(shell: Node, text: String, color: Color) -> void:
	if shell == null or not shell.is_inside_tree():
		print("[float] ", text)
		return
	var layer: Node = null
	if shell.has_method("float_layer"):
		layer = shell.call("float_layer") as Node
	if layer == null:
		layer = shell
	# 多行文字（烹飪一次給兩三項屬性）要往上排，否則會疊成一團。
	var stack := 0
	for child in layer.get_children():
		if child is Label and child.has_meta("floating") and child.visible:
			stack += 1
	var viewport := shell.get_viewport()
	var base := Vector2(540.0, 620.0)
	if viewport != null:
		base = Vector2(viewport.get_visible_rect().size.x * 0.5, 620.0)
	spawn(layer, text, color, base + Vector2(0.0, -float(stack) * 54.0), 44)


func _play() -> void:
	set_meta("floating", true)
	modulate.a = 0.0
	scale = Vector2(0.7, 0.7)
	var tween := create_tween()
	tween.set_parallel(true)
	# 先彈出來再淡出：純淡入淡出看起來像「貼上去」，有 pop 才有打到東西的感覺。
	tween.tween_property(self, "modulate:a", 1.0, 0.12)
	tween.tween_property(self, "scale", Vector2.ONE, 0.18) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "position:y", position.y - RISE, LIFE) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "modulate:a", 0.0, 0.35).set_delay(LIFE - 0.35)
	tween.chain().tween_callback(queue_free)
