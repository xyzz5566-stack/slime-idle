class_name HomeHUD
extends Control

## ============================================================================
## home_hud.gd — 主頁左上角三條浮空資訊（owner 2026-12-26 手繪定案）
##
## 為什麼不沿用 ResourceBar：ResourceBar 是「深色面板卡片」，會在主頁壓出一塊
## 色塊蓋住史萊姆。這份改成全部透明背景 + 深色描邊字，直接浮在畫面上。
##
## 三條（由上而下）：
##   1. 基礎物資：只顯示 錢／肉／魚／礦，橫向「圖示＋數量」。
##      點單一圖示 → 圖示下方跳一個深色半透明小框，只寫該物資名稱，
##      2.5 秒自動關；點畫面空白處提前關；連點不同圖示直接換內容並重置計時。
##   2. 史萊姆狀態：LV8 12.5KG 像籃球一樣大（生活化對比，不印體積數值）。
##   3. 突破提示：距 Lv.10 突破還差：肉 12/40、…
##
## 資料一律即時從 GameManager／SlimeLevelSystem 讀，並訂閱 signal，
## 不在本地快取數值。
## ============================================================================

## 第一條只留這四項；其餘物資仍在各自的系統視窗裡顯示。
const BASIC_KEYS: Array[String] = ["gold", "meat", "fish", "ore"]

## 文字：淺色字 + 深色描邊（描邊＝深色，才在任何背景上都讀得到）。
const OUTLINE_COLOR := Color("#0a1620")
const TEXT_COLOR := Color("#f4f9fd")
const OUTLINE_SIZE: int = 7

## 提示框停留秒數。
const TIP_HOLD_SECONDS: float = 2.5

## 圖示邊長（設計像素 1080 寬基準）。
const ICON_PX: int = 46

## 體重 → 生活化對比。門檻由小到大比對，第一個「體重 <= 門檻」就採用。
## 數字都寫在資料側（這裡），之後要調只改這張表。
## 體重上限：base_weight 1.2kg × scale³（scale 1.0~1.8）≈ 1.2~7.0kg，
## 所以整條階梯只要覆蓋到 8kg 就夠，門檻設在實際玩得到的中段。
const SIZE_LADDER: Array = [
	[1.5, "像一顆網球一樣大"],
	[3.5, "像一顆籃球一樣大"],
	[5.5, "像一顆保齡球一樣大"],
	[7.5, "像一顆西瓜一樣大"],
	[9999.0, "像一袋米一樣大"],
]

var _gm: Node = null
var _db: Node = null
var _slime: Node = null

var _col: VBoxContainer = null
var _values: Dictionary = {}          ## resource_key -> Label
var _chips: Dictionary = {}           ## resource_key -> Control
var _lv_label: Label = null
var _break_label: Label = null

var _tip: PanelContainer = null
var _tip_label: Label = null
var _tip_left: float = 0.0
var _tip_anchor: Control = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gm = get_node_or_null("/root/GameManager")
	_db = get_node_or_null("/root/ResourceDB")
	_slime = get_node_or_null("/root/SlimeLevelSystem")

	_build()
	_connect_signals()
	refresh()
	set_process(true)


func _build() -> void:
	_col = VBoxContainer.new()
	_col.position = Vector2(22, 14)
	_col.add_theme_constant_override("separation", 6)
	_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_col)

	# --- 第一條：四種基礎物資 -------------------------------------------------
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(row)

	for key: String in BASIC_KEYS:
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 6)
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		chip.gui_input.connect(_on_chip_input.bind(key))

		var tex := UIIcon.resource_texture(key, ICON_PX)
		if tex != null:
			var rect := TextureRect.new()
			rect.texture = tex
			rect.custom_minimum_size = Vector2(ICON_PX, ICON_PX)
			rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chip.add_child(rect)
		else:
			# 還沒有圖檔時退回短名，不要留一格空白。
			var name_label := _make_label(22)
			name_label.text = _short_name(key)
			chip.add_child(name_label)

		var value_label := _make_label(26)
		value_label.text = "0"
		chip.add_child(value_label)

		_values[key] = value_label
		_chips[key] = chip
		row.add_child(chip)

	# --- 第二條：史萊姆狀態 ---------------------------------------------------
	_lv_label = _make_label(24)
	_lv_label.text = "LV1 1.2KG 像一顆網球一樣大"
	_col.add_child(_lv_label)

	# --- 第三條：突破提示 -----------------------------------------------------
	_break_label = _make_label(20)
	_break_label.visible = false
	_col.add_child(_break_label)

	# --- 提示框（深色半透明，只寫物資名稱）-----------------------------------
	_tip = PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.04, 0.08, 0.12, 0.82)
	box.set_corner_radius_all(10)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	_tip.add_theme_stylebox_override("panel", box)
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	add_child(_tip)

	_tip_label = _make_label(22)
	_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(_tip_label)


## 統一的浮空字：淺色 + 深色描邊。UIStyle.label 會套卡片配色，這裡不用它。
func _make_label(size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", UIStyle.get_font())
	label.add_theme_font_size_override("font_size", UIStyle.fs(size))
	label.add_theme_color_override("font_color", TEXT_COLOR)
	label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	label.add_theme_constant_override("outline_size", OUTLINE_SIZE)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## 每個 signal 的參數數量不同，一律用 lambda 吃到正確 arity 後再 refresh，
## 避免「Signal 傳了 3 個參數給 0 參數方法」的執行期錯誤。
func _connect_signals() -> void:
	if _gm != null:
		if _gm.has_signal("inventory_changed"):
			_gm.connect("inventory_changed", func(_inv: Dictionary) -> void: _refresh_values())
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", func() -> void: refresh())
	if _slime != null:
		if _slime.has_signal("level_changed"):
			_slime.connect("level_changed", func(_l: int, _e: int, _n: int) -> void: refresh())
		if _slime.has_signal("shape_changed"):
			_slime.connect("shape_changed", func(_s: float, _w: float, _e: float) -> void: refresh())
		if _slime.has_signal("breakthrough_preview_changed"):
			_slime.connect("breakthrough_preview_changed", func(_info: Dictionary) -> void: refresh())


func refresh() -> void:
	_refresh_values()
	_refresh_status()
	_refresh_breakthrough()


func _refresh_values() -> void:
	if _gm == null:
		return
	var inv: Dictionary = _gm.get("inventory") as Dictionary
	for key: String in _values.keys():
		var amount := int(inv.get(key, 0))
		var label: Label = _values[key]
		label.text = UIStyle.fmt_num(amount)
		# 有量用亮白、沒量壓暗：一眼看出哪一項是 0。
		var alpha := 1.0 if amount > 0 else 0.45
		label.add_theme_color_override("font_color", Color(TEXT_COLOR.r, TEXT_COLOR.g, TEXT_COLOR.b, alpha))


func _refresh_status() -> void:
	if _lv_label == null or _slime == null:
		return
	var lv := int(_slime.get("level"))
	var weight := 0.0
	if _slime.has_method("get_weight_kg"):
		weight = float(_slime.call("get_weight_kg"))
	_lv_label.text = "LV%d %sKG %s" % [lv, _fmt_weight(weight), _size_text(weight)]


func _refresh_breakthrough() -> void:
	if _break_label == null or _slime == null:
		_break_label.visible = false
		return
	var preview: Dictionary = {}
	if _slime.has_method("get_preview"):
		preview = _slime.call("get_preview") as Dictionary
	if preview.is_empty():
		_break_label.visible = false
		return

	var level := int(preview.get("level", 0))
	var items: Array = preview.get("items", []) as Array
	if bool(preview.get("ready", false)):
		_break_label.text = "Lv.%d 突破材料已備齊！" % level
		_break_label.visible = true
		return
	if items.is_empty():
		_break_label.visible = false
		return

	var parts: Array[String] = []
	for item: Variant in items:
		var d: Dictionary = item as Dictionary
		parts.append("%s %d/%d" % [
			str(d.get("name", d.get("id", ""))),
			int(d.get("have", 0)),
			int(d.get("need", 0)),
		])
	_break_label.text = "距 Lv.%d 突破還差：%s" % [level, "、".join(parts)]
	_break_label.visible = true


func _fmt_weight(weight: float) -> String:
	var rounded := snappedf(weight, 0.1)
	if is_equal_approx(rounded, roundf(rounded)):
		return "%d" % int(roundf(rounded))
	return "%.1f" % rounded


func _size_text(weight: float) -> String:
	for entry: Array in SIZE_LADDER:
		if weight <= float(entry[0]):
			return str(entry[1])
	return str(SIZE_LADDER[SIZE_LADDER.size() - 1][1])


func _short_name(key: String) -> String:
	if _db != null:
		return str(_db.call("short_name", key))
	return key


# --- 提示框 ----------------------------------------------------------------

func has_open_tip() -> bool:
	return _tip != null and _tip.visible


func close_tip() -> void:
	if _tip == null:
		return
	_tip.visible = false
	_tip_left = 0.0
	_tip_anchor = null


## 點圖示：顯示「只有名稱」的小框，並重置 2.5 秒計時。
## 連點不同圖示時直接換內容、換位置，不需要先關掉前一個。
func _show_tip(key: String, anchor: Control) -> void:
	if _tip == null or anchor == null:
		return
	_tip_label.text = _short_name(key)
	_tip.visible = true
	_tip.reset_size()
	var pos := anchor.position + Vector2(0, anchor.size.y + 4)
	# 靠右時往左收，避免超出畫面。
	var max_x := size.x - _tip.size.x - 8.0
	pos.x = clampf(pos.x, 8.0, maxf(8.0, max_x))
	_tip.position = pos
	_tip_anchor = anchor
	_tip_left = TIP_HOLD_SECONDS


func _on_chip_input(event: InputEvent, key: String) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_show_tip(key, _chips.get(key) as Control)
	accept_event()


func _process(delta: float) -> void:
	if _tip == null or not _tip.visible:
		return
	_tip_left -= delta
	if _tip_left <= 0.0:
		close_tip()
