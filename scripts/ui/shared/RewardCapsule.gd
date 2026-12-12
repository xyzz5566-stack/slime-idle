class_name RewardCapsule
extends Control

## ============================================================================
## RewardCapsule.gd — 固定位置的獎勵膠囊（取代獎勵飄字）
##
## 為什麼要改：飄字會跟著格子/物件亂飛，連續收成時一堆字往上衝，數字互相蓋住，
## 玩家反而看不清到底拿了什麼。改成固定在畫面上方的一顆半透明膠囊：
##   1. 同一段時間內的新獎勵合併成同一顆（同名項目累加數字）
##   2. 平滑淡出，不會留下殘影
## 純視覺；不影響任何數值。
## ============================================================================

const HOLD_SECONDS: float = 1.6

var _panel: PanelContainer = null
var _label: Label = null
var _entries: Dictionary = {}      ## 顯示名稱 -> 數量（保持插入順序）
var _order: Array[String] = []
var _tween: Tween = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	z_index = 80

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# 底色加深、加亮邊：獎勵數字要從任何背景（草地、礦洞、海面）跳出來。
	var box := UIStyle.panel(Color(0.04, 0.09, 0.13, 0.92), 26)
	box.set_content_margin_all(20.0)
	box.border_color = UIStyle.MINT_DARK
	box.set_border_width_all(3)
	_panel.add_theme_stylebox_override("panel", box)
	add_child(_panel)

	_label = UIStyle.title("", 38, UIStyle.TEXT_LIGHT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_label.add_theme_constant_override("outline_size", 10)
	_panel.add_child(_label)


## 加入一批獎勵文字；同名項目會累加，整顆膠囊重新淡入並延長停留。
func add_reward(text: String, color: Color = UIStyle.MINT) -> void:
	if _panel == null:
		_ready()
	for part: String in text.split("　"):
		var line := part.strip_edges()
		if line.is_empty():
			continue
		_merge_line(line)
	_label.add_theme_color_override("font_color", color)
	_render()
	_restart()


## 「農作 +3」→ 同名累加；無法解析的整句照原樣顯示。
func _merge_line(line: String) -> void:
	var idx := line.rfind(" +")
	if idx > 0 and line.substr(idx + 2).is_valid_int():
		var key := line.substr(0, idx).strip_edges()
		var amount := line.substr(idx + 2).to_int()
		if not _entries.has(key):
			_order.append(key)
			_entries[key] = 0
		_entries[key] = int(_entries[key]) + amount
		return
	# 已經帶著「×N」的（烹飪收成）也合併。
	var cross := line.rfind("×")
	if cross > 0 and line.substr(cross + 1).is_valid_int():
		var key2 := line.substr(0, cross).strip_edges()
		if not _entries.has(key2):
			_order.append(key2)
			_entries[key2] = 0
		_entries[key2] = int(_entries[key2]) + line.substr(cross + 1).to_int()
		return
	if not _entries.has(line):
		_order.append(line)
		_entries[line] = -1


func _render() -> void:
	var parts: Array[String] = []
	for key: String in _order:
		var amount := int(_entries[key])
		parts.append(key if amount < 0 else "%s +%d" % [key, amount])
	_label.text = "　".join(parts)


func _restart() -> void:
	visible = true
	modulate.a = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.16)
	_tween.tween_interval(HOLD_SECONDS)
	_tween.tween_property(self, "modulate:a", 0.0, 0.55)
	_tween.tween_callback(_clear)


func _clear() -> void:
	visible = false
	_entries.clear()
	_order.clear()
	if _label != null:
		_label.text = ""


## 目前顯示的文字（測試用）。
func display_text() -> String:
	return _label.text if _label != null else ""
