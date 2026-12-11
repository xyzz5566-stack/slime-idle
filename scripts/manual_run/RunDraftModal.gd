extends Control
class_name RunDraftModal

signal card_selected(card_id: String)

const RARITY_BORDER := {
	"N": Color(0.45, 0.58, 0.72),
	"R": Color(0.24, 0.66, 1.0),
	"SR": Color(0.86, 0.55, 1.0),
}

var _title_label: Label
var _cards_box: VBoxContainer
var _hint_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	hide()


func _build_ui() -> void:
	var overlay := ColorRect.new()
	overlay.color = Color(0.0, 0.0, 0.0, 0.72)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(940, 1420)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.07, 0.09, 0.13, 0.98)
	panel_style.set_corner_radius_all(30)
	panel_style.set_border_width_all(3)
	panel_style.border_color = Color(0.28, 0.48, 0.78, 0.7)
	panel_style.set_content_margin_all(0)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 34)
	panel.add_child(margin)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 26)
	margin.add_child(root_box)

	_title_label = Label.new()
	_title_label.text = ""
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 中文一定要用 UIStyle 的 CJK 字型，否則 Web 版會退回內建字型而顯示方框。
	_title_label.add_theme_font_override("font", UIStyle.get_bold_font())
	_title_label.add_theme_font_size_override("font_size", 36)
	_title_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	root_box.add_child(_title_label)

	_hint_label = Label.new()
	_hint_label.text = "點擊一張卡片以獲得強化"
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_override("font", UIStyle.get_font())
	_hint_label.add_theme_font_size_override("font_size", 24)
	_hint_label.add_theme_color_override("font_color", Color(0.62, 0.72, 0.86))
	root_box.add_child(_hint_label)

	_cards_box = VBoxContainer.new()
	_cards_box.add_theme_constant_override("separation", 22)
	_cards_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_child(_cards_box)


func show_draft(wave: int, cards: Array) -> void:
	_title_label.text = "第 %d / 7 關通關・選擇一項強化" % wave
	for child in _cards_box.get_children():
		_cards_box.remove_child(child)
		child.queue_free()
	for card_value in cards:
		if typeof(card_value) != TYPE_DICTIONARY:
			continue
		var card: Dictionary = card_value
		_cards_box.add_child(_create_card_button(card))
	show()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.18)


func _create_card_button(card: Dictionary) -> Button:
	var rarity := str(card.get("rarity", "N"))
	var accent: Color = RARITY_BORDER.get(rarity, RARITY_BORDER["N"])
	var card_id := str(card.get("id", ""))
	var card_name := str(card.get("name", "未知技能"))
	var desc := str(card.get("desc", ""))
	var card_type := str(card.get("type", "stat"))
	var current_stack := int(card.get("current_stack", 0))
	var max_stack := int(card.get("max_stack", 1))

	var btn := Button.new()
	# 加大可點擊區域：整張卡片（含空白處）都算點擊範圍。
	btn.custom_minimum_size = Vector2(0, 340)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_override("font", UIStyle.get_font())
	btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.13, 0.16, 0.23, 0.98), accent))
	btn.add_theme_stylebox_override("hover", _make_card_style(Color(0.18, 0.23, 0.32, 1.0), accent))
	btn.add_theme_stylebox_override("pressed", _make_card_style(Color(0.10, 0.12, 0.18, 1.0), accent))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 30
	content.offset_right = -30
	content.offset_top = 22
	content.offset_bottom = -22
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 10)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(content)

	var tag := Label.new()
	tag.text = "【%s・%s】" % [rarity, _type_label(card_type)]
	tag.add_theme_font_override("font", UIStyle.get_bold_font())
	tag.add_theme_font_size_override("font_size", 24)
	tag.add_theme_color_override("font_color", accent)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(tag)

	var name_label := Label.new()
	name_label.text = card_name
	name_label.add_theme_font_override("font", UIStyle.get_bold_font())
	name_label.add_theme_font_size_override("font_size", 30)
	name_label.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(name_label)

	var stack_label := Label.new()
	stack_label.text = "目前層數：%d / %d" % [current_stack, max_stack]
	stack_label.add_theme_font_override("font", UIStyle.get_font())
	stack_label.add_theme_font_size_override("font_size", 24)
	stack_label.add_theme_color_override("font_color", Color(0.75, 0.84, 0.95))
	stack_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(stack_label)

	var desc_label := Label.new()
	desc_label.text = desc
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.add_theme_font_override("font", UIStyle.get_font())
	desc_label.add_theme_font_size_override("font_size", 24)
	desc_label.add_theme_color_override("font_color", Color(0.68, 0.76, 0.88))
	desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(desc_label)

	btn.pressed.connect(_on_card_pressed.bind(card_id))
	return btn


func _make_card_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(20)
	style.set_border_width_all(5)
	style.border_color = border
	return style


func _type_label(card_type: String) -> String:
	if card_type == "combat":
		return "戰鬥"
	return "屬性"


func _on_card_pressed(card_id: String) -> void:
	if card_id.is_empty():
		return
	card_selected.emit(card_id)
	hide()
