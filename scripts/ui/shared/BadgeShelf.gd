extends Control

## ============================================================================
## BadgeShelf.gd — 徽章展示槽（1～3 個）
##
## 放在史萊姆主頁名字下方／地盤與排行榜旁，只顯示已裝備的徽章。
## 點一下開啟成就清單（由外部接 signal），未解鎖就顯示空槽。
## ============================================================================

signal pressed

var _row: HBoxContainer = null
var _ach: Node = null


func _ready() -> void:
	_ach = get_node_or_null("/root/AchievementSystem")
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 10)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	# HBoxContainer 是普通 Control 的子節點時不會自動撐滿父層，
	# 只會待在左上角（實測徽章全擠在左邊）。用 full rect 讓它真正置中。
	_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_row)
	custom_minimum_size = Vector2(0, 56)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _ach != null and _ach.has_signal("badges_changed"):
		_ach.connect("badges_changed", func(_e: Array) -> void: _refresh())
	_refresh()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			pressed.emit()


func _refresh() -> void:
	if _row == null:
		return
	for child: Node in _row.get_children():
		child.queue_free()
	if _ach == null:
		return
	var slots := int(_ach.get("max_equipped"))
	var equipped: Array = _ach.get("equipped") as Array
	for i in range(slots):
		if i < equipped.size():
			var def: Dictionary = _ach.call("definition_of", str(equipped[i])) as Dictionary
			_row.add_child(_badge_chip(def.get("badge", {}) as Dictionary, true))
		else:
			_row.add_child(_empty_chip())


## 已裝備徽章：底色用徽章自己的顏色，字用深色才看得清楚。
func _badge_chip(badge: Dictionary, _filled: bool) -> Control:
	var color := Color(str(badge.get("color", "#ffd166")))
	var panel := UIStyle.panel_container(UIStyle.panel(color, 28))
	panel.custom_minimum_size = Vector2(56, 56)
	var label := UIStyle.label(str(badge.get("label", "★")), 30, UIStyle.TEXT_DARK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(label)
	return panel


func _empty_chip() -> Control:
	var panel := UIStyle.panel_container(UIStyle.panel(Color(1, 1, 1, 0.07), 28))
	panel.custom_minimum_size = Vector2(56, 56)
	var label := UIStyle.label("＋", 26, UIStyle.TEXT_MUTED)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(label)
	return panel
