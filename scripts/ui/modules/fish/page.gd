extends UIPage

const DragToolChipScript = preload("res://scripts/ui/shared/DragToolChip.gd")
const ToolIconScript = preload("res://scripts/ui/shared/ToolIcon.gd")
const RefillShopPopupScript = preload("res://scripts/ui/modals/RefillShopPopup.gd")

## 未選中工具：低亮度灰藍。選中：圖示／數字轉亮並在底部畫細線（方案 A）。
const TOOL_IDLE := Color("#54708a")
const TOOL_BAR_H: float = 60.0
const TOOL_TOUCH_H: float = 52.0
const TOOL_ICON_SIZE: float = 42.0

## ============================================================================
## fish/page.gd — 漁港頁（無限池塘，v2）
##
## 版面：池塘（點水面就射）＋底部極簡工具列 → 升級 → 道具
## 沒有「開始／結束」：點水面就射魚叉，按「撒網」再點水面就是丟網。
## ============================================================================

var _fishing: Node = null
var _field: Control = null

var _spear_label: Label = null
var _net_label: Label = null
var _upgrade_box: VBoxContainer = null
var _item_box: VBoxContainer = null
var _help_btn: Button = null

## 工具列（方案 A）：kind -> {icon, label, line, plus, chip}
var _tools: Dictionary = {}

## 目前開著的購買浮窗（同時只允許一個）。
var _refill_popup: Control = null

## 升級列右側按鈕的固定尺寸（魚叉／漁網兩列共用，右緣才會完全切齊）。
const UPGRADE_BTN_WIDTH: float = 148.0
const UPGRADE_BTN_HEIGHT: float = 52.0


func _build_body() -> void:
	_fishing = get_node_or_null("/root/FishingSystem")

	# 內嵌在 ModuleHub（頁籤＝船塢／捕魚）時，標題與頁籤由外框提供；
	# 這裡不再建空的標題列，否則上方會多一條只有留白、沒有文字的列。
	if not embedded:
		build_header()

	# 版面（TASK 02-C）：池塘吃滿剩餘高度、工具列融合在池塘底部；
	# 升級／道具卡收進下方的獨立小捲動區（TASK 02-D 會搬到船塢）。
	_build_field_card()
	_build_side_cards()


## ? 緊貼「漁港」標題右側（同一行對齊）。
func make_header_action() -> Control:
	_help_btn = UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_help_btn.custom_minimum_size = Vector2(56, 56)
	_help_btn.pressed.connect(_on_help_pressed)
	return _help_btn


func _build_field_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	# 吃掉上下導覽之間剩下的高度；頁面本身不再整頁捲動（主操作不必滑）。
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(box)

	_field = load("res://scripts/ui/modules/fish/FishingField.gd").new()
	_field.set("system", _fishing)
	# 池塘自己處理點擊射魚與拖曳捲頁，不能被空白拖曳搶走。
	_field.set_meta("no_drag_scroll", true)
	# 下限只作防呆（小螢幕不塌成 0），實際高度由版面剩餘空間決定。
	_field.custom_minimum_size = Vector2(0, 320)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_field)

	_build_tool_bar(box)



# ---------------------------------------------------------------------------
# 極簡橫向工具列（方案 A）
#   [魚叉圖示 數量/上限 ＋] ｜ [漁網圖示 數量/上限 ＋]
#   - 融合在池塘卡片底部，不用大卡片／厚外框
#   - 點圖示或數字＝切換工具；＋＝購買浮窗入口（TASK 02-D）
#   - 漁網那半仍保留「按住拖到水面」的既有手勢
# ---------------------------------------------------------------------------

func _build_tool_bar(parent: VBoxContainer) -> void:
	var style := UIStyle.panel(UIStyle.BG_PANEL, 0)
	style.set_content_margin_all(6.0)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", style)
	# 工具列自己吃點擊，避免穿透到池塘變成誤射魚叉。
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.custom_minimum_size = Vector2(0, TOOL_BAR_H)
	bar.set_meta("no_drag_scroll", true)
	parent.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.add_child(row)

	row.add_child(_tool_half("spear"))

	var divider := ColorRect.new()
	divider.color = Color(1, 1, 1, 0.10)
	divider.custom_minimum_size = Vector2(2, 30)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(divider)

	row.add_child(_tool_half("net"))


## 半邊工具：[圖示 數量/上限] ＋ [＋]；底部細線代表選中。
func _tool_half(kind: String) -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size = Vector2(0, TOOL_TOUCH_H)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(row)

	# 切換區：只包住「圖示＋數字」，不與右側＋號重疊。
	var touch := Control.new()
	touch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	touch.custom_minimum_size = Vector2(0, TOOL_TOUCH_H)
	touch.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(touch)

	var inner := HBoxContainer.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.add_theme_constant_override("separation", 8)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch.add_child(inner)

	var icon: Control = ToolIconScript.new()
	icon.custom_minimum_size = Vector2(TOOL_ICON_SIZE, TOOL_ICON_SIZE)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 走 set_icon_key() 才會嘗試載入 assets/ui/tools/<key>.png|svg，缺檔才畫線稿。
	if icon.has_method("set_icon_key"):
		icon.call("set_icon_key", kind)
	inner.add_child(icon)

	var label := UIStyle.label("0/0", 22, UIStyle.TEXT_LIGHT)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(label)

	var chip: Control = null
	if kind == "net":
		# 保留既有「按住拖到水面撒網」：晶片只蓋住切換區，不含＋號。
		var c: PanelContainer = DragToolChipScript.new()
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		c.connect("tapped", Callable(self, "_on_net_chip_tapped"))
		c.connect("drag_started", Callable(self, "_on_net_drag_started"))
		c.connect("drag_released", Callable(self, "_on_net_drag_released"))
		touch.add_child(c)
		chip = c
	else:
		var tap := Button.new()
		tap.flat = true
		tap.focus_mode = Control.FOCUS_NONE
		tap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for key: String in ["normal", "hover", "pressed"]:
			tap.add_theme_stylebox_override(key, StyleBoxEmpty.new())
		tap.pressed.connect(_select_tool.bind(kind))
		touch.add_child(tap)

	# ＋：視覺小、觸控範圍撐到 52 高，且獨立於切換區之外。
	var plus := UIStyle.button("＋", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 20)
	plus.custom_minimum_size = Vector2(52, TOOL_TOUCH_H)
	plus.focus_mode = Control.FOCUS_NONE
	var plus_style := UIStyle.panel(UIStyle.BG_PANEL_HI, 12)
	plus_style.set_content_margin_all(4.0)
	for key: String in ["normal", "hover", "pressed", "disabled"]:
		plus.add_theme_stylebox_override(key, plus_style)
	plus.pressed.connect(_on_plus_pressed.bind(kind))
	row.add_child(plus)

	var line := ColorRect.new()
	line.color = UIStyle.GOLD
	line.custom_minimum_size = Vector2(0, 3)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.visible = false
	col.add_child(line)

	_tools[str(kind)] = {
		"icon": icon,
		"label": label,
		"line": line,
		"plus": plus,
		"chip": chip,
	}
	if kind == "spear":
		_spear_label = label
	else:
		_net_label = label
	return col


## 切換工具：魚叉＝一般模式；漁網＝下一次點水面丟網（沿用既有 net_mode）。
func _select_tool(kind: String) -> void:
	if _fishing == null or _field == null:
		return
	if kind == "net":
		var check: Dictionary = _fishing.call("can_throw_net") as Dictionary
		if not bool(check.get("ok", false)):
			toast(str(check.get("reason", "現在不能撒網")))
			return
		_field.set("net_mode", true)
	else:
		_field.set("net_mode", false)
		_field.call("clear_aim")
	_refresh_tool_styles()


## ＋號：開啟購買浮窗（TASK 02-D）。
func _on_plus_pressed(kind: String) -> void:
	if _fishing == null:
		return
	var entry: Dictionary = _tools.get(kind, {})
	var anchor: Control = entry.get("plus") as Control
	_open_refill_popup(kind, anchor)


# ---------------------------------------------------------------------------
# 購買浮窗（TASK 02-D）：小型、錨在＋號上方、同時只開一個
# ---------------------------------------------------------------------------

func _open_refill_popup(kind: String, anchor: Control) -> void:
	_close_refill_popup()
	var popup: Control = RefillShopPopupScript.new()
	popup.call("setup", kind, _fishing, anchor)
	popup.connect("buy_requested", _on_refill_buy_requested)
	popup.connect("closed", func() -> void:
		if _refill_popup == popup:
			_refill_popup = null
	)
	# 開在彈窗層：蓋在工具列之上但不會推擠版面，導覽列與魚群照常運作。
	if not UIBridge.open_modal(self, popup):
		add_child(popup)
	_refill_popup = popup


func _close_refill_popup() -> void:
	if _refill_popup != null and is_instance_valid(_refill_popup):
		_refill_popup.queue_free()
	_refill_popup = null


## 連續買 groups 組：每一組各自走系統既有的一次購買（價格階梯由 RefillShop 決定）。
func _on_refill_buy_requested(kind: String, groups: int) -> void:
	if _fishing == null:
		return
	var bought := 0
	var added := 0
	var gold_paid := 0
	var heart_paid := 0
	var reason := ""
	for _i in range(maxi(1, groups)):
		var result: Dictionary = _fishing.call(
			"buy_net_refill" if kind == "net" else "buy_refill") as Dictionary
		if not bool(result.get("ok", false)):
			reason = str(result.get("reason", "購買失敗"))
			break
		bought += 1
		if str(result.get("currency", "gold")) == "gold":
			gold_paid += int(result.get("paid", 0))
		else:
			heart_paid += int(result.get("paid", 0))
		if kind == "net":
			added += int(result.get("amount", 0))
		else:
			added += int(_fishing.call("get_refill_amount"))

	_refresh()
	if _refill_popup != null and is_instance_valid(_refill_popup):
		_refill_popup.call("refresh_content")
	if bought <= 0:
		toast(reason if reason != "" else "購買失敗")
		return

	var parts := PackedStringArray()
	if gold_paid > 0:
		parts.append("金幣 %d" % gold_paid)
	if heart_paid > 0:
		parts.append("愛心幣 %d" % heart_paid)
	var paid_text := " ＋ ".join(parts) if parts.size() > 0 else "免費"
	var what := "漁網" if kind == "net" else "魚叉"
	var done := bought >= maxi(1, groups)
	var text := "%s +%d（付 %s）" % [what, added, paid_text]
	if not done:
		text += "，本次只買到 %d 組：%s" % [bought, reason]
	toast(text)
	# 全部成功就自動收起；中途失敗時保留浮窗，玩家還看得到剩餘次數與價錢。
	if done:
		_close_refill_popup()


## 下方的升級／道具卡：獨立小捲動區，不影響池塘吃滿高度。
func _build_side_cards() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 400)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	content().add_child(scroll)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", UIStyle.GAP)
	scroll.add_child(box)

	_build_upgrade_card(box)
	_build_item_card(box)



func _build_upgrade_card(parent: VBoxContainer) -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	parent.add_child(card)
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 10)
	card.add_child(_upgrade_box)


func _build_item_card(parent: VBoxContainer) -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 20)
	parent.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	box.add_child(UIStyle.title("道具（愛心幣・買一次永久生效）", 30, UIStyle.GOLD))

	_item_box = VBoxContainer.new()
	_item_box.add_theme_constant_override("separation", 10)
	box.add_child(_item_box)


# ---------------------------------------------------------------------------
# 生命週期
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()


func on_page_hidden() -> void:
	_close_refill_popup()
	if _net_dragging:
		_net_dragging = false
		_net_drag_valid = false
		_set_scroll_locked(false)
		if _field != null:
			_field.call("clear_aim")


func _connect_signals() -> void:
	if _fishing == null:
		return
	if _fishing.has_signal("fish_shot"):
		_fishing.connect("fish_shot", _on_fish_shot)
	if _fishing.has_signal("spears_changed"):
		_fishing.connect("spears_changed", _on_pool_changed)
	if _fishing.has_signal("nets_changed"):
		_fishing.connect("nets_changed", _on_pool_changed)
	if _fishing.has_signal("score_changed"):
		_fishing.connect("score_changed", _on_score_changed)
	if _fishing.has_signal("spear_changed"):
		_fishing.connect("spear_changed", _on_upgrade_changed)
	if _fishing.has_signal("net_changed"):
		_fishing.connect("net_changed", _on_upgrade_changed)
	if _fishing.has_signal("item_changed"):
		_fishing.connect("item_changed", _on_item_changed)
	if _fishing.has_signal("net_resolved"):
		_fishing.connect("net_resolved", _on_net_resolved)


func _process(_delta: float) -> void:
	if _lock_scroll != null:
		_lock_scroll.scroll_vertical = _lock_scroll_y
	_refresh_status()


# ---------------------------------------------------------------------------
# 顯示
# ---------------------------------------------------------------------------

func _refresh() -> void:
	_refresh_status()
	_refresh_tool_styles()
	_refresh_upgrades()
	_refresh_items()


## 目前選中的工具：漁網模式＝net，其餘＝spear。
func _active_tool() -> String:
	return "net" if (_field != null and bool(_field.get("net_mode"))) else "spear"


## 工具列數字：魚叉／漁網一律「目前 / 上限」；
## 未選中＝灰藍低亮，選中＝亮白，魚叉不到 1/3 轉紅（選中時才紅）。
func _refresh_status() -> void:
	if _fishing == null:
		return
	_refresh_tool_half("spear",
		int(_fishing.call("get_spear_count")), int(_fishing.call("get_spear_max")))
	_refresh_tool_half("net",
		int(_fishing.call("get_net_count")), int(_fishing.call("get_net_max")))


func _refresh_tool_half(kind: String, cur: int, cap: int) -> void:
	var entry: Dictionary = _tools.get(kind, {})
	if entry.is_empty():
		return
	# 選中態的底色／底線放這裡一起更新：選中瞬間就亮，不等下一次訊號。
	var on := kind == _active_tool()
	var line: ColorRect = entry.get("line") as ColorRect
	if line != null:
		line.visible = on
	var icon: Control = entry.get("icon") as Control
	if icon != null and icon.has_method("set_tint"):
		icon.call("set_tint", UIStyle.TEXT_LIGHT if on else TOOL_IDLE)
	var label: Label = entry.get("label") as Label
	if label == null:
		return
	label.text = "%d/%d" % [cur, cap]
	var low := kind == "spear" and cap > 0 and float(cur) <= float(cap) * 0.34
	var color := UIStyle.TEXT_LIGHT
	if low:
		color = UIStyle.CORAL
	elif not on:
		color = TOOL_IDLE
	label.add_theme_color_override("font_color", color)


## 選中狀態：選中＝亮白圖示＋底部金線；未選中＝灰藍低亮、無底線。
## 數字顏色交給 _refresh_status（每幀更新，避免選中後被下一幀蓋掉）。
func _refresh_tool_styles() -> void:
	var active := _active_tool()
	for kind: Variant in _tools.keys():
		var entry: Dictionary = _tools[kind]
		var on := str(kind) == active
		var icon: Control = entry.get("icon") as Control
		if icon != null and icon.has_method("set_tint"):
			icon.call("set_tint", UIStyle.TEXT_LIGHT if on else TOOL_IDLE)
		var line: ColorRect = entry.get("line") as ColorRect
		if line != null:
			line.visible = on
	_refresh_status()


func _refresh_upgrades() -> void:
	if _upgrade_box == null or _fishing == null:
		return
	for child in _upgrade_box.get_children():
		_upgrade_box.remove_child(child)
		child.queue_free()

	var spear_level := int(_fishing.get("spear_level"))
	var spear_max := int(_fishing.get("spear_max_level"))
	_upgrade_box.add_child(_upgrade_row(
		"%s Lv.%d / %d" % [str(_fishing.call("get_spear_name")), spear_level, spear_max],
		"命中半徑 %d px（升級只加大小）" % int(round(float(_fishing.call("get_spear_radius")))),
		_fishing.call("get_spear_upgrade_cost") as Dictionary,
		spear_level >= spear_max, _on_upgrade_spear
	))

	var net_level := int(_fishing.get("net_level"))
	var net_max := int(_fishing.get("net_max_level"))
	_upgrade_box.add_child(_upgrade_row(
		"%s Lv.%d / %d" % [str(_fishing.call("get_net_name")), net_level, net_max],
		"張網半徑 %d px（升級只加大小）" % int(round(float(_fishing.call("get_net_radius")))),
		_fishing.call("get_net_upgrade_cost") as Dictionary,
		net_level >= net_max, _on_upgrade_net
	))


func _upgrade_row(title_text: String, stat_text: String, cost: Dictionary, maxed: bool, on_press: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	info.add_child(UIStyle.label(title_text, 26, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label(stat_text, 20, UIStyle.TEXT_MUTED))
	if not maxed:
		info.add_child(UIStyle.label("升級需　" + _cost_text(cost), 20, UIStyle.GOLD))
	row.add_child(info)

	var btn := UIStyle.button("已滿級" if maxed else "升級", UIStyle.MINT, UIStyle.TEXT_DARK, 26)
	# 兩列按鈕寬高完全一致：不管文字是「升級」還是「已滿級」，右緣都切齊。
	btn.custom_minimum_size = Vector2(UPGRADE_BTN_WIDTH, UPGRADE_BTN_HEIGHT)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.clip_text = false
	# 垂直不隨列高拉伸：升級列有 3 行說明、已滿列只有 2 行，
	# 按鈕若跟著列撐高就會「一高一扁」。固定尺寸＋垂直置中，兩列完全同寬同高。
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if maxed:
		UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	else:
		var affordable := _gm != null and bool(_gm.call("has_resources", cost))
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if affordable else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
			true
		)
		btn.pressed.connect(on_press)
	row.add_child(btn)
	return row


func _refresh_items() -> void:
	if _item_box == null or _fishing == null:
		return
	for child in _item_box.get_children():
		_item_box.remove_child(child)
		child.queue_free()

	for item: Variant in (_fishing.get("item_defs") as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = item as Dictionary
		var id := str(def.get("id", ""))
		if id.is_empty():
			continue
		var owned := int(_fishing.call("get_item_owned", id))
		var cap := int(def.get("max_stack", 1))
		var price := int(def.get("price", 0))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)
		info.add_child(UIStyle.label("%s　%d / %d" % [str(def.get("name", id)), owned, cap], 26, UIStyle.TEXT_LIGHT))
		var desc := UIStyle.label(str(def.get("desc", "")), 20, UIStyle.TEXT_MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)

		var btn := UIStyle.button("", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
		btn.custom_minimum_size = Vector2(150, 72)
		if owned >= cap:
			btn.text = "已擁有"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, false)
		else:
			var cur := str(_fishing.get("item_currency"))
			var affordable := _gm != null and bool(_gm.call("has_resources", {cur: price}))
			btn.text = "%d %s" % [price, "金" if cur == "gold" else "心"]
			UIStyle.apply_button_style(
				btn,
				UIStyle.GOLD if affordable else UIStyle.BG_PANEL_HI,
				UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
				false
			)
			btn.pressed.connect(_on_buy_item.bind(id))
		row.add_child(btn)
		_item_box.add_child(row)


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: Variant in cost.keys():
		parts.append("%d%s" % [int(cost[key]), resource_name(str(key))])
	return "／".join(parts)


# ---------------------------------------------------------------------------
# 訊號
# ---------------------------------------------------------------------------

func _on_fish_shot(fish: Dictionary, _gained: Dictionary) -> void:
	var rarity := str(fish.get("rarity", "common"))
	var color := Color(str(_fishing.call("get_rarity_color", rarity)))
	if _field != null and _field.has_method("add_pop"):
		_field.call("add_pop", fish.get("popup_pos", Vector2.ZERO), int(fish.get("popup_score", 0)), color)
	# 幸運魚（黃金錦鯉／深海巨魷）：中央金色飄字，跟掃蕩藥水、寶箱能量同一套回饋。
	if bool(fish.get("lucky", false)):
		var bonus: Dictionary = fish.get("lucky_bonus", {}) as Dictionary
		var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
		FloatingText.spawn_center_top(shell, "★ %s　愛心幣 +%d　魚叉 +%d" % [
			str(fish.get("name", "幸運魚")),
			int(bonus.get("heart_coins", 0)),
			int(bonus.get("spears", 0)),
		], UIStyle.GOLD)
	_refresh_status()


## 撒網結算：畫網花 + 在網心飄「撈到 N 條  +合計」。
func _on_net_resolved(center: Vector2, radius: float, caught: int, score: int) -> void:
	if _field == null:
		return
	if _field.has_method("add_net_burst"):
		_field.call("add_net_burst", center, radius)
	if caught > 0 and _field.has_method("add_pop"):
		_field.call("add_pop", center, score, Color("#7ee0b0"), "撈到 %d 條  +%d" % [caught, score])


func _on_pool_changed(_cur: int, _max: int) -> void:
	_refresh_status()
	_refresh_tool_styles()


func _on_score_changed(_score: int) -> void:
	_refresh_status()


func _on_upgrade_changed(_a: Variant = null, _b: Variant = null) -> void:
	_refresh_upgrades()


func _on_item_changed(_id: String, _owned: int) -> void:
	_refresh_items()


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_help_pressed() -> void:
	var modal := FishingHelpModal.new()
	# 掛在 UIRoot 的 ModalLayer 上，才會蓋住底部導覽列。
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var layer := get_tree().current_scene
		if layer != null:
			layer.add_child(modal)


func _on_net_pressed() -> void:
	if _fishing == null:
		return
	var check: Dictionary = _fishing.call("can_throw_net") as Dictionary
	if not bool(check.get("ok", false)):
		toast(str(check.get("reason", "現在不能撒網")))
		return
	if _field != null:
		_field.set("net_mode", not bool(_field.get("net_mode")))
		_refresh_tool_styles()


# ---------------------------------------------------------------------------
# 撒網拖曳（按住晶片 → 拖到水面看張網圈 → 放開就丟）
# ---------------------------------------------------------------------------

var _net_dragging: bool = false
var _net_drag_local: Vector2 = Vector2.ZERO
var _net_drag_valid: bool = false
var _lock_scroll: ScrollContainer = null
var _lock_scroll_y: int = 0


func _on_net_refill_pressed() -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("buy_net_refill") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "購買失敗")))
		return
	toast("漁網 +%d（付 %s %d）" % [
		int(result.get("amount", 0)),
		RefillShop.currency_name(str(result.get("currency", "gold"))),
		int(result.get("paid", 0)),
	])
	_refresh_status()


func _on_refill_pressed() -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("buy_refill") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "購買失敗")))
		return
	toast("魚叉 +10（付 %s %d）" % [
		RefillShop.currency_name(str(result.get("currency", "gold"))),
		int(result.get("paid", 0)),
	])
	_refresh_status()


func _on_net_chip_tapped(_card: Control) -> void:
	# 純點一下＝原本的「切換撒網模式」，老玩家習慣不用改。
	_on_net_pressed()


func _on_net_drag_started(_card: Control) -> void:
	if _fishing == null:
		return
	var check: Dictionary = _fishing.call("can_throw_net") as Dictionary
	if not bool(check.get("ok", false)):
		toast(str(check.get("reason", "現在不能撒網")))
		return
	_net_dragging = true
	_net_drag_valid = false
	_set_scroll_locked(true)


func _extra_input(event: InputEvent) -> void:
	if not _net_dragging:
		return
	if not is_visible_in_tree():
		return
	if event is InputEventMouseMotion:
		_update_net_preview((event as InputEventMouseMotion).global_position)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT or mb.pressed:
			return
		_update_net_preview(mb.global_position)
		_finish_net_drag()
		get_viewport().set_input_as_handled()


func _on_net_drag_released(card: Control, global_pos: Vector2) -> void:
	if not _net_dragging:
		return
	_update_net_preview(global_pos)
	_finish_net_drag()


func _update_net_preview(global_pos: Vector2) -> void:
	if _field == null:
		return
	_net_drag_local = _field.get_global_transform().affine_inverse() * global_pos
	_net_drag_valid = bool(_field.call("preview_aim", _net_drag_local))


func _finish_net_drag() -> void:
	_net_dragging = false
	_set_scroll_locked(false)
	if _field != null:
		_field.call("clear_aim")
	if not _net_drag_valid:
		# 拖回道具列或池塘外放開＝取消，不扣魚網。
		_net_drag_valid = false
		return
	_net_drag_valid = false
	var r: Dictionary = _fishing.call("throw_net", Vector2(_field.size.x * 0.5, _field.size.y - 26.0), _net_drag_local) as Dictionary
	if bool(r.get("ok", false)):
		var field := _field
		if field != null and field.has_method("add_ripple"):
			field.call("add_ripple", _net_drag_local)
	else:
		toast(str(r.get("reason", "無法撒網")))
	_refresh_status()
	_refresh_tool_styles()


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


func _on_upgrade_spear() -> void:
	var result: Dictionary = _fishing.call("upgrade_spear") as Dictionary
	toast("%s Lv.%d" % [str(_fishing.call("get_spear_name")), int(result.get("level", 0))] if bool(result.get("ok", false)) else str(result.get("reason", "無法升級")))
	_refresh()


func _on_upgrade_net() -> void:
	var result: Dictionary = _fishing.call("upgrade_net") as Dictionary
	toast("%s Lv.%d" % [str(_fishing.call("get_net_name")), int(result.get("level", 0))] if bool(result.get("ok", false)) else str(result.get("reason", "無法升級")))
	_refresh()


func _on_buy_item(item_id: String) -> void:
	if _fishing == null:
		return
	var def := _item_def(item_id)
	var price := int(def.get("price", 0))
	var item_name := str(def.get("name", item_id))
	if price <= 0:
		_do_buy_item(item_id)
		return
	var cur := str(_fishing.get("item_currency"))
	if gm() == null or not bool(gm().call("has_resources", {cur: price})):
		toast("%s不足（需要 %d）" % [RefillShop.currency_name(cur), price])
		return
	if cur == "gold":
		# 金幣道具不跳愛心幣確認框（那是給要花真鑽的項目用的）。
		_do_buy_item(item_id)
		return
	confirm_hearts("購買道具", [item_name], price, _do_buy_item.bind(item_id))


func _item_def(item_id: String) -> Dictionary:
	var list: Variant = _fishing.get("item_defs")
	if typeof(list) != TYPE_ARRAY:
		return {}
	for item: Variant in (list as Array):
		if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("id", "")) == item_id:
			return item as Dictionary
	return {}


func _do_buy_item(item_id: String) -> void:
	var result: Dictionary = _fishing.call("buy_item", item_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法購買")))
		return
	toast("已永久解鎖：%s" % str(_item_def(item_id).get("name", item_id)))
	_refresh()
