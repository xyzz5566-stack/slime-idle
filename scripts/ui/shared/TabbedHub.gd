class_name TabbedHub
extends UIPage

## ============================================================================
## TabbedHub.gd — 「一頁多分頁」外框
##
## 為什麼要這一層：史萊姆頁要同時放 主頁／能力值／外觀／圖鑑 四塊，
## 但這四塊原本都是獨立的 UIPage，各自有自己的標題列與資源列。
## 直接疊在一起會出現四份標題、四份資源列。
##
## 做法：
##   - 外框只畫一次標題列 + 資源列，並在最上方加一排分頁按鈕
##   - 每個分頁的頁面用 embedded=true 實例化（不再畫自己的標題／資源列）
##   - 全部實例化一次，之後只切 visibility（切回去不會重置輸入狀態）
##
## 與 ModuleHub 的差別：ModuleHub 固定是「玩法／掛機」兩頁，
## 這裡的分頁清單由子類別的 tabs() 決定，數量與順序都不寫死。
## ============================================================================

## 單一分頁的設定：{"key": "stats", "title": "能力值", "script": "res://..."}
var _tabs: Array[Dictionary] = []
var _pages: Dictionary = {}        ## key -> Control
var _buttons: Dictionary = {}      ## key -> Button
var _holders: Dictionary = {}      ## key -> Control（visibility 容器）
var _current: String = ""
var _tab_row: HBoxContainer = null
var _show_resources: bool = true
## 資源列（若有建立）。子類別可覆寫 resource_bar_visible_for()。
var _resource_bar: ResourceBar = null



## 子類別覆寫：回傳分頁清單。
func tabs() -> Array[Dictionary]:
	return []


## 子類別覆寫：預設顯示哪一個分頁（空字串 = 第一個）。
func default_tab() -> String:
	return ""


## 子類別覆寫：要不要畫分頁按鈕列。預設要。
func wants_tab_row() -> bool:
	return true


## 子類別覆寫：要不要顯示資源列。
func wants_resource_bar() -> bool:
	return true


## 子類別覆寫：切到某個分頁時，上方資源列要不要顯示。
## 產品規則：只有主頁顯示，其他分頁（能力值／外觀／圖鑑）一律隱藏。
func resource_bar_visible_for(_key: String) -> bool:
	return true


## 子類別覆寫：這個分頁現在能不能點（教學鎖、等級鎖…）。
## 預設全開；被鎖住的分頁按鈕會壓暗並在標題後加「鎖」。
func tab_locked(_key: String) -> bool:
	return false


func _build_body() -> void:
	_tabs = tabs()

	var header := build_header()

	# 分頁按鈕直接放在標題列右側，跟 ModuleHub 的「玩法／掛機」同一個位置，
	# 這樣視線高度一致，玩家不用重新學一次。
	if wants_tab_row():
		_tab_row = HBoxContainer.new()
		_tab_row.add_theme_constant_override("separation", 8)
		_tab_row.size_flags_horizontal = Control.SIZE_SHRINK_END
		header.add_child(_tab_row)

	if wants_resource_bar():
		_resource_bar = ResourceBar.new()
		add_below_header(_resource_bar)

	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content().add_child(stack)

	for entry: Dictionary in _tabs:
		var key := str(entry.get("key", ""))
		if key.is_empty():
			continue

		var holder := Control.new()
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.visible = false
		stack.add_child(holder)
		_holders[key] = holder

		var path := str(entry.get("script", ""))
		if path.is_empty():
			continue
		var script: Script = load(path)
		if script == null:
			push_warning("TabbedHub: 無法載入分頁 %s" % path)
			continue

		var page: Control = Control.new()
		page.set_script(script)
		# 外框已提供標題與資源列，內嵌頁不再重複畫。
		page.set("embedded", true)
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if page.has_method("setup"):
			page.call("setup", key, str(entry.get("title", key)))
		holder.add_child(page)
		_pages[key] = page

		# 按鈕要在頁面建立後才加，確保點擊時 pages 已就緒。
		var btn := UIStyle.button(str(entry.get("title", key)), UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
		btn.custom_minimum_size = Vector2(104, 0)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.pressed.connect(switch_to.bind(key))
		if _tab_row != null:
			_tab_row.add_child(btn)
		_buttons[key] = btn

	_refresh_tab_locks()

	var start := default_tab()
	if start.is_empty() and not _tabs.is_empty():
		start = str((_tabs[0] as Dictionary).get("key", ""))
	switch_to(start)

	# 教學推進時分頁鎖要即時更新（不然「圖鑑 鎖」會一直掛著）。
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_signal("tutorial_changed"):
		tutorial.connect("tutorial_changed", _refresh_tab_locks)


func switch_to(key: String) -> void:
	if key.is_empty() or not _holders.has(key):
		return
	# 教學鎖：點到鎖住的分頁不切頁，只提示要先完成哪一步。
	if tab_locked(key):
		var tutorial := get_node_or_null("/root/TutorialSystem")
		var reason := "尚未解鎖"
		if tutorial != null and tutorial.has_method("lock_reason"):
			reason = str(tutorial.call("lock_reason", page_id))
		UIBridge.toast(self, reason)
		return
	_current = key

	for k: String in _holders.keys():
		(_holders[k] as Control).visible = (k == key)

	for k: String in _buttons.keys():
		var btn: Button = _buttons[k]
		var active := k == key
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if active else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT,
			true
		)

	if _resource_bar != null:
		_resource_bar.visible = resource_bar_visible_for(key)

	if _pages.has(key):
		var page: Control = _pages[key]
		if page.has_method("on_page_shown"):
			page.call("on_page_shown")


## 供外部（測試／截圖／deep link）切換分頁。
func show_tab(key: String) -> void:
	switch_to(key)


## 重算每個分頁的鎖定狀態（教學推進後呼叫）。
func _refresh_tab_locks() -> void:
	for key: String in _buttons.keys():
		var btn: Button = _buttons[key]
		var title := str((_title_map().get(key, key)))
		if tab_locked(key):
			btn.text = title + " 鎖"
			btn.add_theme_color_override("font_color", UIStyle.LOCKED)
		elif key != _current:
			btn.text = title
			btn.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)
		else:
			btn.text = title


func _title_map() -> Dictionary:
	var out := {}
	for entry: Dictionary in _tabs:
		out[str(entry.get("key", ""))] = str(entry.get("title", ""))
	return out


func current_tab() -> String:
	return _current


func tab_page(key: String) -> Control:
	return _pages.get(key, null) as Control


func tab_keys() -> Array:
	return _pages.keys()


func on_page_shown() -> void:
	switch_to(_current)


func on_page_hidden() -> void:
	for page: Control in _pages.values():
		if page.has_method("on_page_hidden"):
			page.call("on_page_hidden")
