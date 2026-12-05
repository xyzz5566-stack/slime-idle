class_name UIPage
extends Control

## ============================================================================
## UIPage.gd — 所有頁面的共同基底
##
## 提供頁面真正需要、而且每頁都重複寫一遍的東西：
##   - 標準頁面邊界（MarginContainer + VBox）
##   - 標題列（右側可掛狀態文字）
##   - toast / 戰鬥結果彈窗 / 頁面切換（一律經 UIBridge，不直接摸場景根節點）
##   - 資源名稱（經 ResourceNames，不再各自複製一份對照表）
##
## 子類別只需要覆寫 _build_body()、_refresh()，以及（可選）on_page_shown()。
## 這樣「新增一頁」= 新資料夾 + 一個 module.gd，不用改 UIRoot。
## ============================================================================

## 由 module.gd 指派，UIRoot 靠這個 key 切換頁面。
var page_id: String = ""
## 底部導覽列顯示的名稱。
var page_title: String = ""

## 標題列右側要閃開的寬度：上方圓形快捷鍵疊在內容上層，
## 右邊留白才不會把分頁鍵／狀態文字壓在圓形底下。
const CORNER_RESERVE_W: int = 176

## 捲動頁面底部統一留白（px）：最後一張卡片不貼死在導覽列邊緣。
const SCROLL_BOTTOM_PAD: int = 36

## embedded=true 時表示這一頁被別的外框（ModuleHub）包著顯示：
## 外框已經畫了標題與資源列，內層就不該再畫一份。
var embedded: bool = false

var _gm: Node = null
var _column: VBoxContainer = null
var _content: VBoxContainer = null
## 捲動頁的底部留白（見 enable_scroll）。
var _bottom_pad: Control = null


func setup(id: String, title: String) -> void:
	page_id = id
	page_title = title


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_bottom_pad = UIStyle.spacer(SCROLL_BOTTOM_PAD)
	_build_shell()
	_build_body()
	_refresh()
	_connect_signals()


# ============================================================================
# 版面骨架
# ============================================================================

func _build_shell() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	# 內嵌時外框已經留過邊界，再加一次會變成兩倍寬的縮排。
	var pad := 0 if embedded else UIStyle.PAD
	margin.add_theme_constant_override("margin_left", pad)
	margin.add_theme_constant_override("margin_right", pad)
	margin.add_theme_constant_override("margin_top", 0 if embedded else 24)
	margin.add_theme_constant_override("margin_bottom", 0 if embedded else 16)
	add_child(margin)

	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", UIStyle.GAP)
	margin.add_child(_column)

	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", UIStyle.GAP)
	_column.add_child(_content)


## 標題列：左標題、右側可掛狀態（回傳整列讓子類別自己加右側元件）。
## 注意：_content 已在 _column 裡，標題必須插到 index 0，否則會跑到內容下方。
## 子類別可覆寫成 false：某些頁面（例如首頁）靠右上圓形鍵表示身分，
## 不需要在左上再印一次大字標題。
func wants_page_title() -> bool:
	return true


func build_header() -> HBoxContainer:
	# 右上角是 UIRoot 的圓形快捷鍵，會浮在內容上層；
	# 所有頁面的標題列統一留出這塊右邊距，右側元件才不會被円形鍵蓋住。
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_right", CORNER_RESERVE_W)
	_column.add_child(wrap)
	_column.move_child(wrap, 0)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	wrap.add_child(header)

	# 內嵌時外框已有標題，這裡不再重複印一次。
	if not embedded and wants_page_title():
		var title := UIStyle.label(page_title, 46, UIStyle.TEXT_LIGHT)
		# 標題不自己撐滿：先讓子類別把「緊貼標題」的小按鈕（例如釣魚的 ?）
		# 插進來，再用彈性空白把其餘東西推到右邊。若標題 EXPAND_FILL，
		# 後面的按鈕會被推到最右側，就不是「標題正右邊」了。
		title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		header.add_child(title)
		# 想在「標題列最右」而不是「緊貼標題」的按鈕（例如農場的種子商店），
		# 要先放彈性空白再放按鈕，否則它會黏在標題正右邊。
		if header_action_at_right():
			var gap := Control.new()
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			header.add_child(gap)
		var extra := make_header_action()
		if extra != null:
			header.add_child(extra)
		if not header_action_at_right():
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			header.add_child(spacer)

	return header


## 子類別覆寫：回傳要緊貼標題右側的元件（例如釣魚／挖礦的 ? 按鈕）。
##
## 為什麼是「回傳節點」而不是「自己塞進 header」：這類頁面常常被
## ModuleHub 包成「玩法」分頁（embedded=true），那時標題是外框畫的，
## 頁面根本沒有自己的標題列。回傳節點讓外框也能把它放到標題右側，
## 兩種情況都同一行對齊。
func make_header_action() -> Control:
	return null


## 子類別覆寫成 true：make_header_action 的按鈕改放「標題列最右」。
func header_action_at_right() -> bool:
	return false


## 頁面內容容器（標題列以下）。
func content() -> VBoxContainer:
	return _content


## 這一頁要不要顯示上方資源列。
## 產品規則（owner 2026-12-02）：資源列只在主頁（史萊姆→主頁）顯示，
## 其餘頁面一律乾淨，避免重複的橫幅佔掉直屏高度。
func wants_resource_bar() -> bool:
	return false


## 統一的資源列入口：不想要的頁面直接不建（呼叫端不必再各自判斷）。
func add_resource_bar(filter: Array[String] = []) -> ResourceBar:
	if not wants_resource_bar() or embedded:
		return null
	var bar := ResourceBar.new()
	if not filter.is_empty():
		bar.filter_domains(filter)
	add_below_header(bar)
	return bar


## 把內容區改成可捲動。
## 為什麼需要：直屏手機上單頁很容易比可視高度還高（釣魚頁的射擊場就 700px），
## 多出來的卡片會壹出頁面邊界、畫到底部導覽列下面，變成「按不到也看不到」。
## 改成捲動後，內容自然被切在導覽列上方，手指往上征就能看到剩下的卡片。
func enable_scroll() -> void:
	if _content == null or _column == null:
		return
	if _content.get_parent() is ScrollContainer:
		return
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 內距由各卡片自己負責，这里不再加，避免雙重縮排。
	scroll.follow_focus = true
	# 底部留白統一在這裡加：捲到底時最後一張卡片若緊貼導覽列，
	# 看起來就像被切掉一半（而且按不到最下面那顆按鈕）。
	if _content.get_child_count() == 0 or _content.get_child(_content.get_child_count() - 1) != _bottom_pad:
		_content.add_child(_bottom_pad)
	_column.remove_child(_content)
	_column.add_child(scroll)
	scroll.add_child(_content)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## 隱藏捲動條：行動版用整片手指拖曳捲頁，右邊那條 12px 的 bar
## 在 1080 直屏上又細又礙眼，還常常誤觸。
## SCROLL_MODE_SHOW_NEVER＝仍可捲動、只是不畫 bar（DISABLED 會連捲動都關掉）。
func hide_scroll_bar() -> void:
	var sc := scroll_container()
	if sc == null:
		return
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER


## 這一頁的捲動容器（沒改成捲動頁時回 null）。
func scroll_container() -> ScrollContainer:
	if _content == null:
		return null
	var parent := _content.get_parent()
	return parent as ScrollContainer if parent is ScrollContainer else null


# ---------------------------------------------------------------------------
# 空白處拖曳捲頁
# ---------------------------------------------------------------------------
#
# 為什麼要自己做：ScrollContainer 在桌面／Web 上不吃滑鼠拖曳（手機原生才吃），
# 而池塘／礦坑那幾塊又被標成「不能拖」（要留給點擊與拖曳道具），
# 結果整頁只剩一條細縫能滑，玩家會覺得「卡住」。
#
# 規則：按在空白處（卡片、留白）→ 上下拖＝捲頁；
# 按在互動元件（按鈕、道具晶片、池塘、礦格）→ 交給該元件自己處理。

const DRAG_SCROLL_THRESHOLD: float = 12.0
var _ds_enabled: bool = false
var _ds_pressed: bool = false
var _ds_dragging: bool = false
var _ds_start_y: float = 0.0
var _ds_last_y: float = 0.0


## 開啟「空白處按住拖曳捲頁」。可與 hide_scroll_bar() 一起用。
func enable_blank_drag_scroll() -> void:
	_ds_enabled = true


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# 子類別要攔事件請覆寫 _extra_input，不要覆寫 _input：
	# 一旦覆寫，這裡的空白拖曳捲頁就整個失效（GDScript 不呼叫父類 _input）。
	if _ds_enabled and _handle_drag_scroll(event):
		return
	_extra_input(event)


## 子類別的事件攔截點（可覆寫）。
func _extra_input(_event: InputEvent) -> void:
	pass


## 回傳 true 表示這個事件已經被「空白拖曳捲頁」吃掉。
func _handle_drag_scroll(event: InputEvent) -> bool:

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			# 按在按鈕／道具晶片／池塘／礦格上 → 不是空白，放手。
			if not _ds_is_blank():
				return false
			if scroll_container() == null:
				return false
			_ds_pressed = true
			_ds_dragging = false
			_ds_start_y = mb.position.y
			_ds_last_y = mb.position.y
			return false
		else:
			var was := _ds_dragging
			_ds_pressed = false
			_ds_dragging = false
			return was
		return false

	if event is InputEventMouseMotion and _ds_pressed:
		var mm := event as InputEventMouseMotion
		if not _ds_dragging and absf(mm.position.y - _ds_start_y) > DRAG_SCROLL_THRESHOLD:
			_ds_dragging = true
		if not _ds_dragging:
			return false
		var sc := scroll_container()
		if sc == null:
			return false
		sc.scroll_vertical = int(round(float(sc.scroll_vertical) - (mm.position.y - _ds_last_y)))
		_ds_last_y = mm.position.y
		# 拖曳捲頁時不要讓下面的池塘／礦格同時收到移動事件。
		get_viewport().set_input_as_handled()
		return true
	return false


## 目前的指標位置是不是「空白處」。
## 由目前滑鼠所在的 Control 往上找，碰到互動元件就回 false。
func _ds_is_blank() -> bool:
	var node: Node = get_viewport().gui_get_hovered_control()
	while node != null and node != self:
		if node is BaseButton or node is ScrollBar or node is LineEdit or node is TextEdit:
			return false
		if node is Control and bool((node as Control).get_meta("no_drag_scroll", false)):
			return false
		node = node.get_parent()
	return true



## 在標題列與內容之間插入（例如資源列）。
## slot：指定插入位置（1 = 緊接標題列）。省略時一律放到標題列正下方。
func add_below_header(node: Control, slot: int = -1) -> void:
	# 內嵌時外框的資源列已經固定在上方，內層不要再插一份。
	if embedded:
		node.free()
		return
	# 右上角的圓形快捷鍵浮在內容上層，會壓到資源列最右邊那幾項
	# （實際踩過：「愛心」被圓形鍵蓋掉）。這裡統一留白避開。
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_right", CORNER_RESERVE_W)
	wrap.add_child(node)
	_column.add_child(wrap)
	var at := slot if slot >= 0 else 1
	at = clampi(at, 1, _column.get_child_count() - 1)
	_column.move_child(wrap, at)


# ============================================================================
# 子類別覆寫點
# ============================================================================

## 建立頁面內容。_ready 時呼叫一次。
func _build_body() -> void:
	pass


## 重新從系統拉資料更新畫面。
func _refresh() -> void:
	pass


## 訂閱訊號。
func _connect_signals() -> void:
	pass


## 切到這一頁時呼叫（每次）。
func on_page_shown() -> void:
	_refresh()


## 離開這一頁時呼叫。
func on_page_hidden() -> void:
	pass


# ============================================================================
# 共用工具
# ============================================================================

func gm() -> Node:
	if _gm == null:
		_gm = get_node_or_null("/root/GameManager")
	return _gm


func toast(text: String, duration: float = 2.6) -> void:
	UIBridge.toast(self, text, duration)


func battle_result(
	title: String, lines: Array, tone: String = "win",
	action_label: String = "", action: Callable = Callable()
) -> void:
	UIBridge.battle_result(self, title, lines, tone, action_label, action)


func goto(page_id_to: String) -> void:
	UIBridge.goto_page(self, page_id_to)


func resource_name(key: String) -> String:
	return ResourceNames.short(key)


## 全遊戲「扣愛心幣」統一走這裡，避免每個頁面自己拼確認彈窗。
## 沒有外殼（單頁測試）時直接執行，不然測試會卡在等按鈕。
func confirm_hearts(title: String, lines: Array, cost: int, on_confirm: Callable) -> void:
	if not UIBridge.confirm_hearts(self, title, lines, cost, on_confirm):
		on_confirm.call()
