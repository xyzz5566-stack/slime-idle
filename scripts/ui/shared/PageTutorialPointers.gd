extends Control

## ============================================================================
## PageTutorialPointers.gd — 分頁操作指引高亮（重播教學用）
##
## 全螢幕半透明遮罩 + 中央步驟卡：一步一卡、點畫面下一張，最後一張說「開始玩」。
## 不攔截任何遊戲輸入以外的東西；關閉即釋放，不留在樹上。
## ============================================================================

const STEPS: Dictionary = {
	"stage": [
		"左邊虛擬搖桿拖曳移動，放開就停。",
		"升級時從三張卡裡選一張，選了就變強。",
		"打贏 1-1 後可改用掃蕩快速重複通關。",
	],
	"fish": [
		"點水面射魚叉，命中第一條魚就收工。",
		"按「撒網」再點水面，整圈撈起。",
		"魚叉與魚網會隨時間自動補充。",
	],
	"homestead": [
		"點農地選作物，再按種植。",
		"成熟後點農地收成，會自動補種。",
		"種子不足時點標題旁的「種子」鍵購買。",
	],
	"cook": [
		"選一道配方放進空閒欄位開始烹飪。",
		"倒數結束後點欄位收成。",
		"料理可餵給史萊姆，提升體型。",
	],
	"mine": [
		"點礦格挖礦，越深礦石越好。",
		"炸彈炸 3×3 十字範圍，鑽頭往下挖 8 列。",
		"鎬子能量用完要等回復或補充。",
	],
}

var _page_id: String = ""
var _steps: Array = []
var _index: int = 0
var _card: PanelContainer = null
var _label: Label = null
var _hint: Label = null


func setup(page_id: String) -> void:
	_page_id = page_id


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 90

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = UIStyle.card_container(UIStyle.CARD, 32)
	_card.custom_minimum_size = Vector2(840, 0)
	center.add_child(_card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	_card.add_child(box)

	var title := UIStyle.title("操作指引", 36, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_label = UIStyle.label("", 30, UIStyle.TEXT_DARK)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_label)

	_hint = UIStyle.label("點畫面繼續", 22, UIStyle.LOCKED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint)

	_steps = STEPS.get(_page_id, ["跟著畫面提示操作即可。"])
	_index = 0
	_show_step()
	gui_input.connect(_on_gui_input)


func _show_step() -> void:
	if _index >= _steps.size():
		queue_free()
		return
	_label.text = "%d/%d　%s" % [_index + 1, _steps.size(), str(_steps[_index])]
	_hint.text = "點畫面繼續" if _index < _steps.size() - 1 else "點畫面開始玩"


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_index += 1
		_show_step()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
		queue_free()
