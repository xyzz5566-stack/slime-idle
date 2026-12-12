extends Control

## ============================================================================
## SlimePointerGuide.gd — 迷你史萊姆指路
##
## 為什麼要有：新手看著主頁的教學卡，卻不知道那顆「前往」在哪裡；
## 純文字說明在小螢幕上等於沒說。這裡直接派一隻迷你史萊姆站在目標按鈕
## 上方，用對話泡泡加跳動箭頭指著它，玩家點下去就走到下一步。
##
## 設計原則：
##   1. 全程 MOUSE_FILTER_IGNORE：指路圖示不能吃掉目標按鈕的點擊。
##   2. 每幀追蹤目標按鈕的 global rect，捲動、換頁、換步驟都會自動跟上。
##   3. 目標為 null 或不可見時整隻隱藏，不在畫面上留孤單的史萊姆。
## ============================================================================

const SLIME_SIZE := Vector2(96, 78)
const FLOAT_GAP: float = 14.0

var _slime: PanelContainer = null
var _bubble: PanelContainer = null
var _bubble_label: Label = null
var _arrow: Label = null
var _target: Control = null
var _text: String = "點這裡！"
var _time: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 85
	_build()
	visible = false


func _build() -> void:
	# 對話泡泡（先建，畫在史萊姆後面沒關係，位置不重疊）。
	_bubble = PanelContainer.new()
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := UIStyle.panel(UIStyle.CARD, 18)
	style.set_content_margin_all(14.0)
	style.border_color = UIStyle.MINT_DARK
	style.set_border_width_all(3)
	_bubble.add_theme_stylebox_override("panel", style)
	add_child(_bubble)

	_bubble_label = UIStyle.title("", 30, UIStyle.TEXT_DARK)
	_bubble_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_child(_bubble_label)

	# 史萊姆本體：圓潤薄荷色方塊 + 兩顆眼睛，沒有美術圖也看得懂。
	_slime = PanelContainer.new()
	_slime.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slime.custom_minimum_size = SLIME_SIZE
	_slime.size = SLIME_SIZE
	var body := UIStyle.panel(UIStyle.MINT, 44)
	body.border_color = Color(1, 1, 1, 0.9)
	body.set_border_width_all(4)
	body.shadow_color = Color(0, 0, 0, 0.28)
	body.shadow_size = 8
	body.shadow_offset = Vector2(0, 5)
	_slime.add_theme_stylebox_override("panel", body)
	add_child(_slime)

	var eyes := HBoxContainer.new()
	eyes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	eyes.alignment = BoxContainer.ALIGNMENT_CENTER
	eyes.add_theme_constant_override("separation", 16)
	eyes.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	eyes.offset_top = -6.0
	_slime.add_child(eyes)
	for _i in range(2):
		var eye := UIStyle.panel(Color("#12222e"), 12)
		var dot := PanelContainer.new()
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.add_theme_stylebox_override("panel", eye)
		dot.custom_minimum_size = Vector2(20, 24)
		dot.size = Vector2(20, 24)
		eyes.add_child(dot)

	# 跳動箭頭，讓「往上頂」的動作有方向感。
	_arrow = UIStyle.title("▼", 34, UIStyle.GOLD)
	_arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_arrow)


## 設定目標：任何 Control 都行（按鈕、卡片）。
func set_target(target: Control, text: String = "") -> void:
	_target = target
	if not text.is_empty():
		_text = text
		if _bubble_label != null:
			_bubble_label.text = _text
	visible = target != null and is_instance_valid(target)
	if visible:
		_reposition()


func _process(delta: float) -> void:
	if not visible:
		return
	if _target == null or not is_instance_valid(_target) or not _target.is_visible_in_tree():
		visible = false
		return
	_time += delta
	_reposition()


func _reposition() -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var rect := _target.get_global_rect()
	var center_x := rect.position.x + rect.size.x * 0.5

	# 泡泡疊在史萊姆上方；史萊姆踩在目標按鈕上方。
	var slime_pos := Vector2(
		center_x - SLIME_SIZE.x * 0.5,
		rect.position.y - SLIME_SIZE.y - 54.0
	)
	# 指到畫面最上面時改站在按鈕下方，免得泡泡被切掉。
	if slime_pos.y < 40.0:
		slime_pos.y = rect.position.y + rect.size.y + 54.0
		_arrow.text = "▲"
	else:
		_arrow.text = "▼"

	_slime.position = slime_pos
	_slime.scale = Vector2(1.0, 1.0 + sin(_time * 6.0) * 0.06)

	_bubble.size = Vector2.ZERO
	_bubble.reset_size()
	var bubble_size := _bubble.get_combined_minimum_size()
	bubble_size.x = maxf(bubble_size.x, 160.0)
	_bubble.size = bubble_size
	_bubble.position = Vector2(
		clampf(center_x - bubble_size.x * 0.5, 12.0,
			maxf(12.0, get_viewport_rect().size.x - bubble_size.x - 12.0)),
		slime_pos.y - bubble_size.y - 10.0
	)
	if _bubble.position.y < 0.0:
		_bubble.position.y = slime_pos.y + SLIME_SIZE.y + 78.0

	_arrow.position = Vector2(center_x - 20.0, slime_pos.y + SLIME_SIZE.y - 8.0)
