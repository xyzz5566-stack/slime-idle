extends UIPage

## 飄字（獨立檔案，用 preload 不依賴 class_name 匯入順序）。
const FloatTextScript = preload("res://scripts/ui/shared/FloatText.gd")
const DragToolChipScript = preload("res://scripts/ui/shared/DragToolChip.gd")
const FloatingTextScript = preload("res://scripts/ui/shared/FloatingText.gd")

## ============================================================================
## mine/page.gd — 挖礦頁模組
##
## 版面：能量條 → 7×7 礦坑視窗（可上下捲動）→ 三種開採模式 → 工具列
## 資料全來自 MiningSystem，本頁不自己算產出或扣資源。
## ============================================================================



var _mining: Node = null
var _grid: Control = null

var _energy_title: Label = null
var _energy_label: Label = null
var _energy_bar: ProgressBar = null
var _energy_hint: Label = null
var _refill_btn: Button = null
## 開採模式按鈕：mode -> Button
var _mode_buttons: Dictionary = {}

## 工具列三顆比例色塊：mode -> {panel, fill, label}
var _ratio_ui: Dictionary = {}
var _bomb_btn: Button = null
var _drill_btn: Button = null
var _bomb_label: Label = null
var _drill_label: Label = null
## 下方獨立購買卡片區的左側說明文字。
var _pick_buy_hint: Label = null
var _bomb_buy_hint: Label = null
var _drill_buy_hint: Label = null
## 鎬子比例填充鈕（工具列最上方）。
var _pick_fill: ProgressBar = null
var _pick_label: Label = null
var _tool_chips: Dictionary = {}     ## kind -> DragToolChip（點選亮框／拖曳兩用）
var _tool_panels: Dictionary = {}    ## kind -> {bg, hot} 卡片比例色塊

var _stats_label: Label = null
var _help_btn: Button = null
var _depth_label: Label = null
var _depth_sub: Label = null

var _mode: String = "dig"

## 拖曳施放狀態（炸彈／鑽頭）。
## 為什麼要用頁面層級的 _input 抓事件：Control 的 _gui_input 只在游標
## 停在該 Control 上時才收到 Motion，手指一離開晶片就收不到，
## 根本做不出「拖到礦坑裡預覽」。所以開始拖曳後改由 _input 全域接手。
var _drag_kind: String = ""
var _drag_global: Vector2 = Vector2.ZERO
var _drag_valid: bool = false
var _drag_chip: Control = null


func _build_body() -> void:
	_mining = get_node_or_null("/root/MiningSystem")

	build_header()

	_build_fever_bar()
	_build_grid_card()
	_build_tool_row()
	_build_footer()

	# 礦坑／地圖都是固定高度大區塊，小螢幕上整頁會超出可視高度，
	# 改成可捲動才不會被底部導覽列蓋住。
	enable_scroll()
	# 手機式操作：右邊不畫捲動條，空白處按住就能上下拖。
	hide_scroll_bar()
	enable_blank_drag_scroll()


# ---------------------------------------------------------------------------
# 深度（最顯眼的位置）
# ---------------------------------------------------------------------------

## 深度是玩家唯一在追的數字（換鎬子、換礦種都看它），所以放在礦坑正上方
## 大字顯示；原本縮在頁尾小字，挖了半天不知道自己多深。
func _build_depth_card(parent_box: VBoxContainer = null) -> void:
	# 96px 的大深度卡（約 200px 高）已經被玩家反映「吃掉版面」：
	# 礦坑才是主角，深度只是輔助資訊。改成緊貼礦坑上緣的一行小字，
	# 金色數字一眼可讀，其餘（最深／礦脈）用灰色小字帶過。
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	if parent_box != null:
		parent_box.add_child(row)
	else:
		content().add_child(row)

	_depth_label = UIStyle.label("深度 0 m", 30, UIStyle.GOLD)
	_depth_label.add_theme_constant_override("outline_size", 5)
	_depth_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	row.add_child(_depth_label)

	_depth_sub = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_depth_sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_depth_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_depth_sub)


func _refresh_depth() -> void:
	if _depth_label == null or _mining == null:
		return
	var depth := int(_mining.call("get_deepest_dug"))
	_depth_label.text = "深度 %d m" % depth
	var tier: Dictionary = _mining.call("current_tier") as Dictionary
	var tier_name := str(tier.get("name", "礦脈"))
	var deepest := int(_mining.call("get_max_depth_reached"))
	if deepest > 0:
		_depth_sub.text = "最深 %d m　·　%s" % [maxi(deepest, depth), tier_name]
	else:
		_depth_sub.text = tier_name


# ---------------------------------------------------------------------------
# 能量條
# ---------------------------------------------------------------------------

## 黃金時間能量條：貼在能量卡下面，跟鎬子能量同一區。
## 玩家在這裡最常猛丟炸彈，所以挖礦的狂熱條一定要看得到。
func _build_fever_bar() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	content().add_child(card)
	var bar: Control = load("res://scripts/ui/shared/FeverBar.gd").new()
	bar.call("setup", "mining")
	card.add_child(bar)


## ? 緊貼「挖礦」標題右側，規則與機率說明全部收進彈窗。
func make_header_action() -> Control:
	_help_btn = UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_help_btn.custom_minimum_size = Vector2(56, 56)
	_help_btn.pressed.connect(_on_help_pressed)
	return _help_btn


func _on_help_pressed() -> void:
	var modal := MiningHelpModal.new()
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var scene := get_tree().current_scene
		if scene != null:
			scene.add_child(modal)


func _build_energy_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)

	_energy_title = UIStyle.label("鎬子", 28, UIStyle.TEXT_LIGHT)
	row.add_child(_energy_title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_energy_label = UIStyle.label("", 30, UIStyle.MINT)
	row.add_child(_energy_label)

	_energy_bar = ProgressBar.new()
	_energy_bar.custom_minimum_size = Vector2(0, 26)
	_energy_bar.show_percentage = false
	_energy_bar.max_value = 1.0
	_energy_bar.value = 1.0

	var bg := UIStyle.panel(UIStyle.BG_DEEP, 13)
	var fill := UIStyle.panel(UIStyle.MINT, 13)
	_energy_bar.add_theme_stylebox_override("background", bg)
	_energy_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(_energy_bar)

	var tail := HBoxContainer.new()
	tail.add_theme_constant_override("separation", 10)
	box.add_child(tail)

	_energy_hint = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_energy_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_energy_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_energy_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tail.add_child(_energy_hint)
	# 購買鎬子已移到工具列的鎬子比例鈕右側，和炸彈／鑽頭的購買鈕排在一起。


# ---------------------------------------------------------------------------
# 礦坑
# ---------------------------------------------------------------------------

func _build_grid_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 14)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	# 深度貼在礦坑正上方（卡片內、格子之上）：
	# 挖的時候視線就在礦坑，深度貼著它才叫「邊挖邊看」，
	# 又不會像原本那張 200px 高的大卡一樣把礦坑往下擠。
	_build_depth_card(box)

	_grid = load("res://scripts/ui/modules/mine/MineGrid.gd").new()
	_grid.set("system", _mining)
	# 礦格要自己接點擊／拖曳預覽，不能被「空白拖曳捲頁」搶走。
	_grid.set_meta("no_drag_scroll", true)
	# 圖例移除後可以放大回 620：7 列 × 88，格子在直屏上更好點。
	_grid.custom_minimum_size = Vector2(0, 620)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.connect("cell_pressed", _on_cell_pressed)
	box.add_child(_grid)





# ---------------------------------------------------------------------------
# 模式切換
# ---------------------------------------------------------------------------

func _build_mode_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	content().add_child(row)

	# 三鈕水平比例色塊：鎬子／炸彈／鑽頭各佔 1/3 寬，顏色直接對應工具列
	# （鎬子薄荷、炸彈橘、鑽頭藍）。鎬子排最左，整列貼在礦坑正上方，
	# 也就是「鎬子在炸彈上方」——玩家不用先下捲到購買區才知道現在用哪個。
	for entry: Array in [
		["dig", "鎬子", UIStyle.MINT],
		["bomb", "炸彈", UIStyle.ORANGE],
		["drill", "鑽頭", UIStyle.BLUE],
	]:
		var mode := str(entry[0])
		var color: Color = entry[2]
		var button := UIStyle.button(str(entry[1]), color, UIStyle.TEXT_DARK, 28)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_stretch_ratio = 1.0
		button.custom_minimum_size = Vector2(0, 84)
		button.pressed.connect(func() -> void: _set_mode(mode))
		row.add_child(button)
		_mode_buttons[mode] = button


func _set_mode(mode: String) -> void:
	_mode = mode
	if _grid != null:
		_grid.set("mode", mode)
		_grid.queue_redraw()
	_restyle_modes()
	_restyle_tools()


func _restyle_modes() -> void:
	for mode: Variant in _mode_buttons.keys():
		var button: Button = _mode_buttons[mode]
		var active := str(mode) == _mode
		# 選中＝本色亮塊＋深字；未選＝同色壓暗＋淺字，三格拼起來仍是一條比例色帶。
		var base := _mode_color(str(mode))
		var bg := base if active else base.darkened(0.42)
		var fg := UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT
		UIStyle.apply_button_style(button, bg, fg, true)


## 模式色塊本色：與工具列晶片（橘／藍）一致，鎬子用薄荷。
func _mode_color(mode: String) -> Color:
	match mode:
		"bomb":
			return UIStyle.ORANGE
		"drill":
			return UIStyle.BLUE
		_:
			return UIStyle.MINT


# ---------------------------------------------------------------------------
# 工具列
# ---------------------------------------------------------------------------

func _build_tool_row() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var tip := UIStyle.label("點道具讓它亮框，再點礦坑格子施放；也可按住拖到礦坑放開", 22, UIStyle.TEXT_MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(tip)

	# 工具列與下方購買列共用同一個父級容器（stack）與同一組 16px 邊距：
	# 上排「鎬子｜炸彈｜鑽頭」和三列購買列的左右緣才會完全切齊，
	# 不會像各自一張卡片時被內距差推出鋸齒。
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(stack)

	# 上排工具列也包一層同寬內距，左右緣才會和購買卡片內的按鈕切齊。
	var tool_pad := MarginContainer.new()
	tool_pad.add_theme_constant_override("margin_left", BUY_CARD_PAD)
	tool_pad.add_theme_constant_override("margin_right", BUY_CARD_PAD)
	tool_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_child(tool_pad)

	# 三欄等寬並排（左：鎬子、中：炸彈、右：鑽頭）。
	# 每欄固定 160 高 = 上 120（75% 使用區）＋下 40（25% 購買區），
	# 左右與上下邊緣完全切齊，三張卡拼成一條完整色帶。
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tool_pad.add_child(row)

	for kind: String in ["dig", "bomb", "drill"]:
		row.add_child(_build_tool_card(kind))

	_restyle_tools()

	# 購買區：同一個 stack 內，左右緣與上排工具列完全切齊。
	stack.add_child(_build_buy_card())
	# 底部安全間距：最後一列購買按鈕（鑽頭）不要被底部導覽列切掉一半。
	# 導覽列約 100px 高，這裡留 112 讓三列購買項目完整露在導覽列上方；
	# 捲動頁本身還會再加 SCROLL_BOTTOM_PAD，兩者相加絕對夠。
	box.add_child(UIStyle.spacer(112))


## 工具列三顆按鈕的本色：亮綠（鎬子）、亮橘（炸彈）、亮藍（鑽頭）。
## 整顆純色塗滿、不用比例雙色填充，玩家一眼看到就是「一顆可以按的按鈕」。
const TOOL_GREEN := Color("#3DDC84")
const TOOL_ORANGE := Color("#FF9D3D")
const TOOL_BLUE := Color("#3DA5FF")
## 下方購買卡片區的深色底。
const BUY_CARD_BG := Color("#1B2430")


## 單一工具按鈕：整顆純色塗滿（不畫剩餘比例），購買鈕全部移到下方獨立卡片。
func _build_tool_card(kind: String) -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.0
	col.custom_minimum_size = Vector2(0, 120)
	col.add_theme_constant_override("separation", 0)

	# --- 整顆純色按鈕 ---
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 120)
	panel.add_theme_stylebox_override("panel", UIStyle.panel(_tool_solid_color(kind), 18))
	col.add_child(panel)

	var label: Label = null

	if kind == "dig":
		# 先讀真實數量當初始值，避免任何刷新空窗期露出 0/0。
		var cur := int(_mining.call("get_energy")) if _mining != null else 0
		var mx := _pick_max()
		label = _make_card_label("鎬子 %d/%d" % [cur, mx])
		panel.add_child(label)
		_pick_label = label
		_pick_fill = null

		var click := Button.new()
		click.flat = true
		click.focus_mode = Control.FOCUS_NONE
		click.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		click.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		click.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		click.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		click.pressed.connect(func() -> void: _set_mode("dig"))
		panel.add_child(click)
		return col

	# 炸彈／鑽頭：純色按鈕上鋪透明拖曳晶片，點一下選模式、按住可拖到礦坑。
	label = _make_card_label("炸彈 ×0" if kind == "bomb" else "鑽頭 ×0")
	panel.add_child(label)
	if kind == "bomb":
		_bomb_label = label
	else:
		_drill_label = label

	var chip: PanelContainer = DragToolChipScript.new()
	chip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var empty := StyleBoxEmpty.new()
	chip.add_theme_stylebox_override("panel", empty)
	panel.add_child(chip)

	chip.drag_started.connect(_on_drag_started.bind(kind))
	chip.drag_released.connect(_on_drag_released.bind(kind))
	chip.connect("tapped", func(_c: Control) -> void: _set_mode(kind))
	_tool_chips[kind] = chip
	_tool_panels[kind] = {"panel": panel}

	return col


## 卡片文字：純白粗體＋黑字陰影，壓在亮色與淡底上都清楚。
func _make_card_label(text: String) -> Label:
	var label := UIStyle.title(text, 28, Color(1, 1, 1, 1))
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## 工具本色的最亮版本（整顆按鈕底色）。
func _tool_solid_color(kind: String) -> Color:
	match kind:
		"bomb":
			return TOOL_ORANGE
		"drill":
			return TOOL_BLUE
		_:
			return TOOL_GREEN


func _restyle_tools() -> void:
	for kind: Variant in _tool_panels.keys():
		var entry: Dictionary = _tool_panels[kind]
		var base := _tool_solid_color(str(kind))
		var active := _mode == str(kind)
		var panel: PanelContainer = entry.get("panel")
		if panel == null:
			continue
		# 選中＝本色再提亮並加金色粗框；未選＝本色＋細暗框。整顆都是同一色。
		panel.add_theme_stylebox_override("panel",
			UIStyle.panel(
				base.lightened(0.12) if active else base,
				18,
				UIStyle.GOLD if active else Color(0, 0, 0, 0.18),
				6 if active else 2
			))


## 購買區：獨立於比例色塊的深色卡片，三列都是「左說明＋右按鈕」。
## 按鈕固定 200 寬，三列右緣完全切齊，不會像原本貼在色塊下的小條。
## 購買卡片的內距；上排工具列用同一個數值包一層 MarginContainer，兩者左右切齊。
const BUY_CARD_PAD: int = 16


func _build_buy_card() -> Control:
	var card := PanelContainer.new()
	var bg := UIStyle.panel(BUY_CARD_BG, 18)
	bg.set_content_margin_all(float(BUY_CARD_PAD))
	card.add_theme_stylebox_override("panel", bg)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	# --- 補充鎬子 ---
	var pick_row := _buy_row()
	_pick_buy_hint = UIStyle.label("補充鎬子（上限 %d）" % _pick_max(), 24, UIStyle.TEXT_LIGHT)
	_pick_buy_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pick_buy_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pick_buy_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pick_row.add_child(_pick_buy_hint)
	_refill_btn = UIStyle.button("購買", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	_refill_btn.custom_minimum_size = Vector2(200, 64)
	_refill_btn.pressed.connect(_on_refill_pressed)
	pick_row.add_child(_refill_btn)
	box.add_child(pick_row)

	# --- 炸彈／鑽頭 ---
	for kind: String in ["bomb", "drill"]:
		var row := _buy_row()
		var title := "炸彈" if kind == "bomb" else "鑽頭"
		var hint := UIStyle.label(
			"%s ×%d" % [title, int(_mining.call("get_tool_count", kind))], 24, UIStyle.TEXT_LIGHT
		)
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(hint)

		var buy := UIStyle.button("購買", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
		buy.custom_minimum_size = Vector2(200, 64)
		buy.pressed.connect(func() -> void: _buy(kind))
		row.add_child(buy)

		if kind == "bomb":
			_bomb_buy_hint = hint
			_bomb_btn = buy
		else:
			_drill_buy_hint = hint
			_drill_btn = buy
		box.add_child(row)

	return card


func _buy_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	return row


func _buy(kind: String) -> void:
	if _mining == null:
		return
	var result: Dictionary = _mining.call("buy_tool", kind) as Dictionary
	if bool(result.get("ok", false)):
		toast("買到 1 個，花了 %d 金幣" % int(result.get("paid", 0)))
		# 買完直接亮框，玩家接著點礦坑就施放，不必再多點一次道具。
		_set_mode(kind)
	else:
		toast(str(result.get("reason", "無法購買")))
	_refresh()


# ---------------------------------------------------------------------------
# 拖曳施放（炸彈／鑽頭）
# ---------------------------------------------------------------------------

## 訊號是 (card) + bind(kind) → 參數順序是 (card, kind)。
func _on_drag_started(card: Control, kind: String) -> void:
	if _mining == null or _grid == null:
		return
	if int(_mining.call("get_tool_count", kind)) <= 0:
		toast("沒有%s了，先買一個" % ("炸彈" if kind == "bomb" else "鑽頭"))
		return
	_drag_kind = kind
	_drag_chip = card
	# 拖曳期間鎖住頁面捲動，否則手指一動整頁跟著跑，預覽框永遠對不上。
	_set_scroll_locked(true)
	# 拖曳時把模式切到對應道具，礦坑描邊／選取才會同步。
	_set_mode(kind)


func _extra_input(event: InputEvent) -> void:
	if _drag_kind.is_empty():
		return
	if not is_visible_in_tree():
		return
	if event is InputEventMouseMotion:
		_drag_global = (event as InputEventMouseMotion).global_position
		_update_drag_preview()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT or mb.pressed:
			return
		_drag_global = mb.global_position
		_finish_drag()
		get_viewport().set_input_as_handled()


## 由 DragToolChip 的 drag_released 進來（正常路徑；_input 是保險）。
## 訊號是 (card, global_pos) + bind(kind)。
func _on_drag_released(_card: Control, global_pos: Vector2, kind: String) -> void:
	if _drag_kind.is_empty() or _drag_kind != kind:
		return
	_drag_global = global_pos
	_finish_drag()


func _update_drag_preview() -> void:
	if _grid == null:
		return
	var local := _grid.get_global_transform().affine_inverse() * _drag_global
	var hit: Vector2i = _grid.call("preview_local", local)
	_drag_valid = hit.x >= 0


func _finish_drag() -> void:
	var kind := _drag_kind
	_drag_kind = ""
	if _drag_chip != null:
		_drag_chip.call("reset_state")
		_drag_chip = null
	if _grid != null:
		_grid.call("clear_preview")
	_set_scroll_locked(false)

	# 鬆手位置在礦坑外（例如拖回道具列）→ 取消，不消耗。
	if not _drag_valid or _grid == null:
		_drag_valid = false
		return
	_drag_valid = false

	var local := _grid.get_global_transform().affine_inverse() * _drag_global
	var hit: Vector2i = _grid.call("cell_at_local", local)
	if hit.x < 0:
		return
	# 直接把「拖到哪就炸哪」接到原本的施放路徑，不重寫一套規則。
	_on_cell_pressed(hit.x, hit.y)
	# 施放後維持該道具模式：跟原本「先選模式再點格子」的行為一致，
	# 玩家想連續炸好幾顆時不用每顆都重新拖一次。


## 鎖住／解鎖外層 ScrollContainer 的捲動（拖曳期間手指不該捲頁）。
## ScrollContainer 收到拖曳會自己捲，光靠 set_input_as_handled 擋不乾淨
## （觸控在 Web 上會走另一條路徑），所以直接把捲動位置釘住。
var _lock_scroll: ScrollContainer = null
var _lock_scroll_y: int = 0


func _set_scroll_locked(locked: bool) -> void:
	if not locked:
		_lock_scroll = null
		return
	var node: Node = get_parent()
	while node != null:
		if node is ScrollContainer:
			_lock_scroll = node as ScrollContainer
			_lock_scroll_y = _lock_scroll.scroll_vertical
			return
		node = node.get_parent()


# ---------------------------------------------------------------------------
# 頁尾統計
# ---------------------------------------------------------------------------

func _build_footer() -> void:
	_stats_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content().add_child(_stats_label)


# ---------------------------------------------------------------------------
# 生命週期 / 綁定
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()


## 切頁時把拖曳狀態收乾淨：不然 _input 會留在半途中，
## 下一次進頁面手指一動就被當成還在拖曳。
func on_page_hidden() -> void:
	if not _drag_kind.is_empty():
		_finish_drag()


func _connect_signals() -> void:
	if _mining == null:
		return
	if _mining.has_signal("mining_changed"):
		_mining.connect("mining_changed", _on_mining_changed)
	if _mining.has_signal("energy_changed"):
		_mining.connect("energy_changed", _on_energy_changed)
	if _mining.has_signal("tools_changed"):
		_mining.connect("tools_changed", _on_tools_changed)


func _on_mining_changed() -> void:
	if _grid != null:
		_grid.queue_redraw()
	# 挖開新格子只發 mining_changed 時，鎬子數量也要同步（不只是重畫礦坑）。
	_refresh_energy()
	_refresh_depth()
	_refresh_stats_only()


func _on_energy_changed(_cur: int, _max: int) -> void:
	_refresh_energy()


func _on_tools_changed(_counts: Dictionary) -> void:
	_refresh_tools()


func _refresh() -> void:
	_restyle_modes()
	_restyle_tools()
	_refresh_depth()
	_refresh_energy()
	_refresh_tools()
	_refresh_stats_only()
	if _grid != null:
		_grid.queue_redraw()


func _refresh_energy() -> void:
	# 注意：這具函式不能因為能量條沒建就提早 return。
	# 目前 _build_body() 沒有建 _build_energy_card()，_energy_bar／_energy_label／
	# _energy_hint 全是 null；以前在這裡 return，工具列的「鎬子 數量/上限」
	# 就永遠停在初始值（看起來像挖礦完全不消耗）。
	if _mining == null:
		return
	var cur := int(_mining.call("get_energy"))
	var mx := _pick_max()
	if _energy_bar != null:
		_energy_bar.max_value = float(mx)
		_energy_bar.value = float(cur)
	if _energy_label != null:
		_energy_label.text = "%d / %d" % [cur, mx]
	# 工具列那一顆才是玩家實際盯著的數字：每次都無條件刷新。
	_update_pick_card(cur, mx)
	if _energy_title != null:
		# 鎬子會隨最深深度換名字（木鎬→銅鎬→…），玩家看得出自己往下推進了。
		# 數值只印一次：右邊那顆 label 已經是「150 / 150」，
		# 標題再寫一次會在 1080 寬的卡片裡擠成「木鎬 150/150 … 150 / 150」。
		_energy_title.text = str(_mining.call("get_pickaxe_name"))

	if _energy_hint != null:
		var secs := int(_mining.call("seconds_to_full"))
		if secs <= 0:
			_energy_hint.text = "已滿"
		else:
			# 明寫「距離全滿 HH:MM:SS」：長時間回復用分:秒看不出還有多久。
			_energy_hint.text = "距離全滿 %s" % _hms(float(secs))
	_refresh_refill()


## 鎬子上限：直接綁 MiningSystem 的回復上限；系統尚未載入時退回 1 避免出現 0/0。
func _pick_max() -> int:
	var mx := int(_mining.call("get_energy_max")) if _mining != null else 0
	if mx <= 0:
		mx = maxi(1, int(_mining.call("get_energy")) if _mining != null else 1)
	return mx


## 鎬子比例卡：填充＝實際能量濃度，文字＝實際持有／回復上限。
func _update_pick_card(cur: int, mx: int) -> void:
	if _pick_fill != null:
		_pick_fill.max_value = float(mx)
		_pick_fill.value = float(clampi(cur, 0, mx))
	if _pick_label != null:
		_pick_label.text = "鎬子 %d/%d" % [cur, mx]
	# 同一個節點也當兩列購買卡的資訊源：保持與 MiningSystem 即時值一致。
	if _pick_buy_hint != null:
		_pick_buy_hint.text = "補充鎬子（上限 %d）" % mx


## 秒數 → HH:MM:SS（挖礦回滿動輒好幾小時，分:秒不夠用）。
func _hms(seconds: float) -> String:
	var total := maxi(0, int(ceil(seconds)))
	return "%02d:%02d:%02d" % [total / 3600, (total % 3600) / 60, total % 60]


## 補充按鈕：價格階梯由 RefillShop 決定，這裡只負責顯示與呼叫。
func _refresh_refill() -> void:
	if _refill_btn == null or _mining == null:
		return
	var price: Dictionary = _mining.call("get_refill_price") as Dictionary
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	var full := int(_mining.call("get_energy")) >= int(_mining.call("get_energy_max"))
	if _pick_buy_hint != null:
		_pick_buy_hint.text = "補充鎬子（上限 %d）" % _pick_max()

	if full:
		_refill_btn.text = "已滿"
		_refill_btn.disabled = true
		return

	# 這裡就是「購買鎬子」：付金幣／愛心幣把鎬子能量補滿一段。
	_refill_btn.text = "%s %d" % [RefillShop.currency_name(currency), amount]
	_refill_btn.disabled = not bool((_mining.call("can_buy_refill") as Dictionary).get("ok", false))
	# 金幣次數用完就轉愛心幣色，玩家一眼知道「今天免費的用完了」。
	UIStyle.apply_button_style(
		_refill_btn,
		UIStyle.GOLD if currency == "gold" else UIStyle.CORAL,
		UIStyle.TEXT_DARK,
		_refill_btn.disabled)


func _on_refill_pressed() -> void:
	if _mining == null:
		return
	var result: Dictionary = _mining.call("buy_refill") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "購買失敗")))
		return
	toast("鎬子能量 +10（付 %s %d）" % [
		RefillShop.currency_name(str(result.get("currency", "gold"))),
		int(result.get("paid", 0)),
	])
	_refresh_energy()


func _refresh_tools() -> void:
	if _mining == null:
		return
	if _bomb_label != null:
		_bomb_label.text = "炸彈 ×%d" % int(_mining.call("get_tool_count", "bomb"))
	if _drill_label != null:
		_drill_label.text = "鑽頭 ×%d" % int(_mining.call("get_tool_count", "drill"))
	if _bomb_buy_hint != null:
		_bomb_buy_hint.text = "炸彈 ×%d" % int(_mining.call("get_tool_count", "bomb"))
	if _drill_buy_hint != null:
		_drill_buy_hint.text = "鑽頭 ×%d" % int(_mining.call("get_tool_count", "drill"))
	if _bomb_btn != null:
		_bomb_btn.text = "%d 金幣" % int(_mining.call("get_tool_price", "bomb"))
	if _drill_btn != null:
		_drill_btn.text = "%d 金幣" % int(_mining.call("get_tool_price", "drill"))


func _refresh_stats_only() -> void:
	if _mining == null or _stats_label == null:
		return
	var total_ore := int(_mining.call("get_total_ore_mined"))
	_stats_label.text = "累計礦石 %s" % UIStyle.fmt_num(total_ore)


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_cell_pressed(x: int, y: int) -> void:
	if _mining == null:
		return

	var spot := _cell_spot(x, y)
	match _mode:
		"dig":
			var result: Dictionary = _mining.call("dig_cell", x, y) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法挖掘")))
				return
			var cell_id := str(result.get("cell", ""))
			var tier_name := str(result.get("tier_name", ""))
			var tier_color := str(result.get("tier_color", ""))
			if cell_id == "dirt":
				_float_at(spot, "挖開", Color("#9aa7b4"), 24)
			elif cell_id == "hard_rock":
				_float_at(spot, "硬岩 ×3", Color("#d4d4d8"), 24)
			if not tier_name.is_empty():
				# 直接寫「+1 藍晶礦」：玩家要知道挖到的是哪一種礦，不是「+1 礦石」。
				var color := Color(tier_color) if not tier_color.is_empty() else UIStyle.GOLD
				_float_at(spot, "+%d %s" % [int(result.get("gained", {}).get("ore", 0)), tier_name], color, 28)
			# 驚喜方塊：金幣袋／神秘寶箱／愛心結晶，直接在格子上飄獎勵。
			var surprise: Dictionary = result.get("surprise", {}) as Dictionary
			if not surprise.is_empty():
				var scolor := Color(str(surprise.get("color", "#ffd166")))
				_float_at(spot, str(surprise.get("label", "驚喜")), scolor, 26)
			if _grid != null:
				_grid.queue_redraw()
			# 挖開就算成功：立刻同步，「鎬子 數量/上限」不能等下一個信號。
			_refresh_energy()
		"bomb":
			var result: Dictionary = _mining.call("use_bomb", x, y) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法使用炸彈")))
				return
			_float_cells(result.get("cell_gains", []))
			_report_surprises(result.get("surprises", []))
			_report_gain(result.get("gained", {}))
		"drill":
			var result: Dictionary = _mining.call("use_drill", x) as Dictionary
			if not bool(result.get("ok", false)):
				toast(str(result.get("reason", "無法使用鑽頭")))
				return
			_float_cells(result.get("cell_gains", []))
			_report_surprises(result.get("surprises", []))
			_report_gain(result.get("gained", {}))
	_refresh()


## 格子的本地座標（給飄字定位）；拿不到就回 (-1,-1)。
func _cell_spot(x: int, y: int) -> Vector2:
	if _grid == null or not _grid.has_method("cell_center"):
		return Vector2(-1, -1)
	var spot: Vector2 = _grid.call("cell_center", x, y)
	return spot


## 在格子上方飄「+N 礦名」，顏色跟礦種一致。
func _float_at(spot: Vector2, text: String, color: Color, font_size: int = 28) -> void:
	if _grid == null or spot.x < 0.0:
		return
	FloatTextScript.spawn(_grid, spot, text, color, font_size)


## 炸彈／鑽頭一次打很多格：只挑有產出的格飄字（全飄會糊成一片）。
func _float_cells(cell_gains: Variant) -> void:
	if typeof(cell_gains) != TYPE_ARRAY:
		return
	var shown := 0
	for entry: Variant in (cell_gains as Array):
		if shown >= 5:
			break
		var row: Array = entry as Array
		if row.size() < 5:
			continue
		var spot := _cell_spot(int(row[0]), int(row[1]))
		var color := Color(str(row[4])) if not str(row[4]).is_empty() else UIStyle.GOLD
		_float_at(spot, "+%d %s" % [int(row[2]), str(row[3])], color, 24)
		shown += 1


## 炸彈／鑽頭炸到多個驚喜方塊：逐一在畫面中上方飄字（最多 3 個）。
func _report_surprises(surprises: Variant) -> void:
	if typeof(surprises) != TYPE_ARRAY:
		return
	var shown := 0
	for entry: Variant in (surprises as Array):
		if shown >= 3:
			break
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = entry
		var color := Color(str(row.get("color", "#ffd166")))
		var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
		FloatingTextScript.spawn_center_top(shell, str(row.get("label", "驚喜")), color)
		shown += 1


func _report_gain(gained: Variant) -> void:
	if typeof(gained) != TYPE_DICTIONARY:
		return
	var parts: Array[String] = []
	for key: Variant in (gained as Dictionary).keys():
		var amount := int((gained as Dictionary)[key])
		if amount <= 0:
			continue
		parts.append("%s +%d" % [resource_name(str(key)), amount])
	if parts.is_empty():
		return
	toast("　".join(parts))


# ---------------------------------------------------------------------------
# 每幀只更新倒數文字，不重建任何節點
# ---------------------------------------------------------------------------

var _last_shown_energy: int = -9999


func _process(_delta: float) -> void:
	if _mining == null:
		return
	# 拖曳期間把捲動位置釘住（手指一移動 ScrollContainer 就會自己捲）。
	if _lock_scroll != null:
		_lock_scroll.scroll_vertical = _lock_scroll_y
	# 先同步鎬子數字再判斷提示文字：這些節點可能不存在（能量卡未建），
	# 但工具列那顆一定要更新，否則挖礦後數字會凍住。
	var cur := int(_mining.call("get_energy"))
	var mx := _pick_max()
	if _energy_bar != null:
		_energy_bar.value = float(cur)
		_energy_bar.max_value = float(mx)
	if _energy_label != null:
		_energy_label.text = "%d / %d" % [cur, mx]
	_update_pick_card(cur, mx)
	# 只有數值真的變了才重算補充鈕，不要每幀重建按鈕文字／樣式。
	if cur != _last_shown_energy:
		_last_shown_energy = cur
		_refresh_refill()
	if _energy_hint == null:
		return
	var secs := int(_mining.call("seconds_to_full"))
	if secs <= 0:
		if _energy_hint.text != "已滿":
			_energy_hint.text = "已滿"
		return
	_energy_hint.text = "回滿還需 %s" % UIStyle.fmt_clock(float(secs))
