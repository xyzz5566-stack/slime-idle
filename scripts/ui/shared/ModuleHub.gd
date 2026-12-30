class_name ModuleHub
extends UIPage

## ============================================================================
## ModuleHub.gd — 「玩法 / 掛機」雙頁切換器
##
## 為什麼要這一層：漁港、餐廳、家園都同時有
##   (a) 手動玩法頁（原 page.gd：射魚、餐廳欄位、農地）
##   (b) 自動掛機面板（FishingPanel / CookingPanel / HomesteadPanel）
## 兩者都需要存在，但不該各佔一格底部導覽（8 頁已經滿了）。
##
## 做法：模組的 PAGE_SCRIPT 指向一個很薄的子類別，本檔負責
##   - 上方分段按鈕：玩法 / 掛機
##   - 兩份內容都實例化，只切 visibility（切回去不會重置狀態）
## ============================================================================

var _gameplay: Control = null
var _panel: Control = null
var _gameplay_holder: Control = null
var _panel_holder: Control = null
var _tab_buttons: Dictionary = {}
var _current: String = "auto"


## 子類別覆寫：手動玩法頁腳本路徑。
func _gameplay_script_path() -> String:
	return ""


## 子類別覆寫：掛機面板腳本路徑。
func _panel_script_path() -> String:
	return ""


## 子類別覆寫：一進頁面先顯示哪一頁。預設掛機；玩法優先的模組改成 "play"。
func _default_tab() -> String:
	return "auto"


## 子類別覆寫：兩顆分頁按鈕的文字。
## 為什麼不寫死「玩法／掛機」：每個樂園都有自己的名字
## （漁港＝捕魚／船塢、礦山＝挖礦／礦窩、餐廳＝料理／廚房、農場＝農地／農舍）。
func _play_tab_label() -> String:
	return "玩法"


func _auto_tab_label() -> String:
	return "掛機"


## 子類別覆寫：上方分頁列左右留白（px）。
## 0＝沿用舊行為：整列靠左拉伸，右側由 add_below_header 保留
## UIPage.CORNER_RESERVE_W 避開右上圓形快捷鍵（其他模組原樣不動）。
## 覆寫成正值＝左右對稱留白，分頁鍵等寬置中，右側不再多一塊單邊空白。
func _tab_row_side_inset() -> int:
	return 0


var _header: HBoxContainer = null


func _build_body() -> void:
	var header := build_header()
	_header = header

	# 分段切換：掛機是預設（掛機遊戲的玩家九成時間在看產出）。
	# 放在標題正下方、整列拉伸：這是玩家最常切的控制，不能變成標題列右側的小按鈕
	# （右側又是上方圓形快捷鍵的地盤，兩者疊在一起會互相干擾）。
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 10)

	for entry: Array in [["auto", _auto_tab_label()], ["play", _play_tab_label()]]:
		var key := str(entry[0])
		var btn := UIStyle.tab_pill(str(entry[1]), 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_switch_to.bind(key))
		seg.add_child(btn)
		_tab_buttons[key] = btn

	_place_tab_row(seg)


	# 兩份內容疊在同一個容器（用 full-rect 疊層），只切 visibility。
	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content().add_child(stack)

	_gameplay_holder = _make_holder(stack)
	_panel_holder = _make_holder(stack)

	var gameplay_path := _gameplay_script_path()
	if not gameplay_path.is_empty() and ResourceLoader.exists(gameplay_path):
		var script := load(gameplay_path)
		if script != null:
			_gameplay = Control.new()
			_gameplay.set_script(script)
			# 外框已提供標題與資源列，內嵌頁不再重複畫。
			_gameplay.set("embedded", true)
			_gameplay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			if _gameplay.has_method("setup"):
				_gameplay.call("setup", page_id, page_title)
			_gameplay_holder.add_child(_gameplay)
			_attach_header_action()

	var panel_path := _panel_script_path()
	if not panel_path.is_empty() and ResourceLoader.exists(panel_path):
		var script := load(panel_path)
		if script != null:
			_panel = Control.new()
			_panel.set_script(script)
			_panel.set("embedded", true)
			_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_panel_holder.add_child(_panel)

	_current = _default_tab()
	_switch_to(_current)


## 把分頁列插到標題下方（index 1）。
func _place_tab_row(seg: Control) -> void:
	var inset := _tab_row_side_inset()
	if inset <= 0:
		add_below_header(seg, 1)
		return
	if embedded:
		seg.free()
		return
	# 對稱留白時不能走 add_below_header：它固定只加 176px 右邊距，
	# 會讓整組分頁鍵被推向左、右側留下一塊不對稱空白。
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", inset)
	wrap.add_theme_constant_override("margin_right", inset)
	wrap.add_child(seg)
	_column.add_child(wrap)
	_column.move_child(wrap, 1)


## 內層玩法頁若有「緊貼標題」的小按鈕（? 說明），搬到外框標題列上，
## 插在標題與彈性空白之間，才會是「標題正右邊」。
func _attach_header_action() -> void:
	if _header == null or _gameplay == null:
		return
	if not _gameplay.has_method("make_header_action"):
		return
	var extra: Variant = _gameplay.call("make_header_action")
	if not (extra is Control):
		return
	_header.add_child(extra as Control)
	# 要放最右的（農場種子商店）就留在最後；其餘維持「標題正右邊」。
	var at_right := _gameplay.has_method("header_action_at_right") \
		and bool(_gameplay.call("header_action_at_right"))
	if not at_right:
		_header.move_child(extra as Control, 1)


func _make_holder(parent: Control) -> Control:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.visible = false
	parent.add_child(holder)
	return holder


func _switch_to(key: String) -> void:
	_current = key
	if _gameplay_holder != null:
		_gameplay_holder.visible = key == "play"
	if _panel_holder != null:
		_panel_holder.visible = key == "auto"

	for tab: Variant in _tab_buttons.keys():
		var btn: Button = _tab_buttons[tab]
		UIStyle.apply_tab_pill_style(btn, str(tab) == key)

	if key == "auto" and _panel != null and _panel.has_method("refresh"):
		_panel.call("refresh")
	if key == "play" and _gameplay != null and _gameplay.has_method("on_page_shown"):
		_gameplay.call("on_page_shown")


func on_page_shown() -> void:
	_switch_to(_current)


## 給外部（測試／除錯）取得內層頁面用。
## 因為 PAGE_SCRIPT 指向 hub 之後，pages["cook"] 拿到的是 hub 而不是 page.gd。
func gameplay_page() -> Control:
	return _gameplay


func auto_panel() -> Control:
	return _panel


func current_tab() -> String:
	return _current


## 讓外部可以叫 hub 切到指定分頁（測試與 deep link 用）。
func show_tab(key: String) -> void:
	_switch_to(key)
