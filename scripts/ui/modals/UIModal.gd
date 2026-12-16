class_name UIModal
extends Control

## ============================================================================
## UIModal.gd — 彈窗基底
##
## 彈窗原本直接寫死在 UIRoot 裡（離線獎勵、戰鬥結果兩大段），
## 導致「加一個新彈窗」要動全域檔案。現在每個彈窗自己是個節點，
## 掛在 ModalLayer 底下，自己管自己的生命週期。
##
## 用法：
##   var modal := OfflineRewardModal.new()
##   modal.setup(report)
##   modal_layer.add_child(modal)
##   modal.closed.connect(func(): ...)
## ============================================================================

signal closed

var _dim: ColorRect = null
var _center: CenterContainer = null
## 便條紙匯出用：卡片容器（子類別可換底色／加色帶）
var _card: PanelContainer = null


func _ready() -> void:
	# 必須用 set_anchors_and_offsets_preset：只設 anchors 的話，節點剛進樹時
	# 父層尺寸還沒定，size 會停在 0，整個彈窗就縮成卡片大小鎖在左上角。
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.72)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(_on_dim_gui_input)
	add_child(_dim)

	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 置中層本身不吃事件，點擊才會穿到 _dim；卡片自己是 STOP，仍攔得住。
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)

	_card = UIStyle.card_container(UIStyle.CARD, 40)
	_card.custom_minimum_size = Vector2(820, 0)
	_center.add_child(_card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	_card.add_child(box)

	_build_content(box)


## 子類別在這裡塞內容。
func _build_content(_box: VBoxContainer) -> void:
	pass


## 點擊卡片外的半透明遮罩即關閉彈窗。
func _on_dim_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()


## 關閉並釋放自己。所有彈窗都走這條路，避免漏掉 _dim 變成卡死的黑幕。
func close() -> void:
	closed.emit()
	queue_free()


## 建立一顆主要動作鈕（會自動關閉彈窗）。
func add_primary_button(box: VBoxContainer, text: String, color: Color = UIStyle.MINT, on_press: Callable = Callable()) -> Button:
	var btn := UIStyle.button(text, color, UIStyle.TEXT_DARK, 36)
	btn.pressed.connect(func() -> void:
		close()
		if on_press.is_valid():
			on_press.call()
	)
	box.add_child(btn)
	return btn


## 建立一顆次要動作鈕。
func add_secondary_button(box: VBoxContainer, text: String, on_press: Callable) -> Button:
	var btn := UIStyle.button(text, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 30)
	btn.pressed.connect(func() -> void:
		close()
		if on_press.is_valid():
			on_press.call()
	)
	box.add_child(btn)
	return btn
