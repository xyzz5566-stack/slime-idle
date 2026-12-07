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
## 鎬子比例填充鈕（工具列最上方）。
var _pick_fill: ProgressBar = null
var _pick_label: Label = null
var _tool_chips: Dictionary = {}     ## kind -> DragToolChip（點選亮框／拖曳兩用）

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

	# --- 第一列：鎬子比例填充鈕（左）＋ 購買鎬子（右） ---
	# 淡綠＝尚未消耗的底，亮綠＝目前能量濃度；文字壓在上面置中。
	var pick_row := HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 10)
	box.add_child(pick_row)

	var pick_wrap := Control.new()
	pick_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick_wrap.custom_minimum_size = Vector2(0, 112)
	pick_row.add_child(pick_wrap)

	_pick_fill = ProgressBar.new()
	_pick_fill.show_percentage = false
	_pick_fill.max_value = 1.0
	_pick_fill.value = 1.0
	_pick_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pick_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pick_fill.add_theme_stylebox_override("background", UIStyle.panel(Color("#bbf7d0"), 18))
	_pick_fill.add_theme_stylebox_override("fill", UIStyle.panel(Color("#22c55e"), 18))
	pick_wrap.add_child(_pick_fill)

	_pick_label = UIStyle.label("鎬子 0/0", 32, Color(1, 1, 1, 1))
	_pick_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pick_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pick_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pick_label.add_theme_constant_override("outline_size", 6)
	_pick_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	_pick_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pick_wrap.add_child(_pick_label)

	# 透明點擊層：整顆比例鈕都能按，按一下＝切回鎬子模式。
	var pick_click := Button.new()
	pick_click.flat = true
	pick_click.focus_mode = Control.FOCUS_NONE
	pick_click.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pick_click.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	pick_click.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	pick_click.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	pick_click.pressed.connect(func() -> void: _set_mode("dig"))
	pick_wrap.add_child(pick_click)

	_refill_btn = UIStyle.button("購買鎬子", UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
	_refill_btn.custom_minimum_size = Vector2(250, 112)
	_refill_btn.pressed.connect(_on_refill_pressed)
	pick_row.add_child(_refill_btn)

	# --- 第二列：炸彈（左）／鑽頭（右）並排，各自附購買鈕 ---
	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 10)
	box.add_child(tools_row)

	for kind: String in ["bomb", "drill"]:
		var col := HBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 8)
		tools_row.add_child(col)

		var is_bomb := kind == "bomb"
		# 道具大按鈕：亮橘／亮藍，點一下亮框＝進入施放模式（再點格子即施放），
		# 同時保留原本「按住拖曳」的路徑。
		var base_color := UIStyle.ORANGE if is_bomb else UIStyle.BLUE
		var chip: PanelContainer = DragToolChipScript.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.custom_minimum_size = Vector2(0, 112)
		chip.add_theme_stylebox_override("panel", UIStyle.panel(base_color, 18))
		col.add_child(chip)

		# 文字直接置中，亮白字＋深色描邊，壓在亮橘／亮藍上也清楚。
		var count_label := UIStyle.label("炸彈 ×0" if is_bomb else "鑽頭 ×0", 30, Color(1, 1, 1, 1))
		count_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count_label.add_theme_constant_override("outline_size", 5)
		count_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(count_label)

		chip.drag_started.connect(_on_drag_started.bind(kind))
		chip.drag_released.connect(_on_drag_released.bind(kind))
		# 純點一下＝亮框並切到該道具模式，接著點礦坑格子就施放。
		chip.connect("tapped", func(_c: Control) -> void: _set_mode(kind))
		_tool_chips[kind] = chip

		# 購買鈕統一用亮金色，和橘／藍道具鈕明顯區隔。
		var buy := UIStyle.button("", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
		buy.custom_minimum_size = Vector2(190, 112)
		buy.pressed.connect(func() -> void: _buy(kind))
		col.add_child(buy)

		if is_bomb:
			_bomb_label = count_label
			_bomb_btn = buy
		else:
			_drill_label = count_label
			_drill_btn = buy

	_restyle_tools()


## 未選道具維持原色，選中的加一圈亮框＋提亮底色，玩家一眼知道現在會施放哪個。
func _restyle_tools() -> void:
	for kind: Variant in _tool_chips.keys():
		var chip: PanelContainer = _tool_chips[kind]
		var base := UIStyle.ORANGE if str(kind) == "bomb" else UIStyle.BLUE
		var active := _mode == str(kind)
		var bg := base.lightened(0.18) if active else base.darkened(0.12)
		var border := UIStyle.GOLD if active else Color(0, 0, 0, 0.25)
		chip.add_theme_stylebox_override("panel", UIStyle.panel(bg, 18, border, 6 if active else 2))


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
	if _mining == null or _energy_bar == null:
		return
	var cur := int(_mining.call("get_energy"))
	var mx := int(_mining.call("get_energy_max"))
	_energy_bar.max_value = float(mx)
	_energy_bar.value = float(cur)
	_energy_label.text = "%d / %d" % [cur, mx]
	if _pick_fill != null:
		_pick_fill.max_value = float(mx)
		_pick_fill.value = float(cur)
	if _pick_label != null:
		_pick_label.text = "鎬子 %d/%d" % [cur, mx]
	if _energy_title != null:
		# 鎬子會隨最深深度換名字（木鎬→銅鎬→…），玩家看得出自己往下推進了。
		# 數值只印一次：右邊那顆 label 已經是「150 / 150」，
		# 標題再寫一次會在 1080 寬的卡片裡擠成「木鎬 150/150 … 150 / 150」。
		_energy_title.text = str(_mining.call("get_pickaxe_name"))

	var secs := int(_mining.call("seconds_to_full"))
	if secs <= 0:
		_energy_hint.text = "已滿"
	else:
		# 明寫「距離全滿 HH:MM:SS」：長時間回復用分:秒看不出還有多久。
		_energy_hint.text = "距離全滿 %s" % _hms(float(secs))
	_refresh_refill()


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

	if full:
		_refill_btn.text = "鎬子已滿"
		_refill_btn.disabled = true
		return

	# 這裡就是「購買鎬子」：付金幣／愛心幣把鎬子能量補滿一段。
	var label := "鎬子 %s %d" % [RefillShop.currency_name(currency), amount]
	_refill_btn.text = label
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
	if _bomb_btn != null:
		_bomb_btn.text = "購買 %d 金幣" % int(_mining.call("get_tool_price", "bomb"))
	if _drill_btn != null:
		_drill_btn.text = "購買 %d 金幣" % int(_mining.call("get_tool_price", "drill"))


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

func _process(_delta: float) -> void:
	if _mining == null or _energy_hint == null:
		return
	# 拖曳期間把捲動位置釘住（手指一移動 ScrollContainer 就會自己捲）。
	if _lock_scroll != null:
		_lock_scroll.scroll_vertical = _lock_scroll_y
	var secs := int(_mining.call("seconds_to_full"))
	if secs <= 0:
		if _energy_hint.text != "已滿":
			_energy_hint.text = "已滿"
		return
	_energy_hint.text = "回滿還需 %s" % UIStyle.fmt_clock(float(secs))
	_energy_bar.value = float(int(_mining.call("get_energy")))
	_energy_label.text = "%d / %d" % [
		int(_mining.call("get_energy")), int(_mining.call("get_energy_max"))
	]
