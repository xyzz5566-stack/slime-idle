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

## 工具列（方案 A）：kind -> {icon, label, line, plus, chip}
var _tools: Dictionary = {}

## 目前開著的購買浮窗（同時只允許一個）。
var _refill_popup: Control = null
## 捕魚音效去重（多魚只播一次）
var _last_catch_sfx_at: float = -999.0


func _build_body() -> void:
	_fishing = get_node_or_null("/root/FishingSystem")

	# TASK 02-F：音訊／教學入口已收進全域設定（⚙），捕魚頁不再有 ? 按鈕，
	# 因此連空白標題列都不建，池塘從最上面開始吃滿。
	# 版面：池塘吃滿剩餘高度、工具列融合在池塘底部。
	# TASK 02-E 起，升級／永久道具卡移到船塢（FishingUpgradeCards.gd），
	# 捕魚頁不再有下方捲動區，池塘直接吃滿。
	_build_field_card()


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


# ---------------------------------------------------------------------------
# 生命週期
# ---------------------------------------------------------------------------

## 黃金時間啟動：金色光暈＋水波＋粒子（各一次）＋「黃金時間」短暫字樣。
func _on_golden_started(_combo: int, _seconds: float) -> void:
	if _field == null:
		return
	if _field.has_method("play_golden_start"):
		_field.call("play_golden_start")
	_play_sfx("golden", 1.0)


## 刷新：只給輕量金環與輕提示音，不重播啟動動畫。
func _on_golden_refreshed(_seconds_left: float) -> void:
	if _field == null:
		return
	if _field.has_method("play_golden_refresh"):
		_field.call("play_golden_refresh")
	_play_sfx("golden_refresh", 1.0)


func _on_golden_ended(_max_combo: int) -> void:
	if _field != null and _field.has_method("play_golden_end"):
		_field.call("play_golden_end")


## 捕魚成功音效：連擊越高音調越高，上限 1.6（再高會刺耳、也不像同一件事）。
## fish_shot 是「每條魚」各發一次，一網八條會疊成噪音牆；
## 這裡用 60ms 的極短間隔去重，所以一次撒網只會聽到一聲（多魚不重複疊播）。
func _on_fish_shot_sfx(_fish: Dictionary, _gained: Dictionary) -> void:
	var now := float(Time.get_ticks_msec()) / 1000.0
	if now - _last_catch_sfx_at < 0.06:
		return
	_last_catch_sfx_at = now
	var combo := 0
	if _fishing != null and _fishing.has_method("get_combo"):
		combo = int(_fishing.call("get_combo"))
	var pitch := 1.0 + minf(0.6, float(maxi(0, combo - 1)) * 0.05)
	_play_sfx("catch", pitch)


## 統一的音效出口：缺 AudioSystem 或缺少該 id 時安靜跳過（不報錯、不擋遊戲）。
func _play_sfx(id: String, pitch: float = 1.0) -> void:
	var audio := get_node_or_null("/root/AudioSystem")
	if audio == null or not audio.has_method("play"):
		return
	audio.call("play", id, pitch)


func on_page_shown() -> void:
	# 回到頁面時同步黃金時間狀態：背景期間若已結束，柔光不會殘留。
	if _field != null and _fishing != null and _field.has_method("sync_golden"):
		var on := false
		if _fishing.has_method("is_golden_active"):
			on = bool(_fishing.call("is_golden_active"))
		_field.call("sync_golden", on)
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
	if _fishing.has_signal("net_resolved"):
		_fishing.connect("net_resolved", _on_net_resolved)
	if _fishing.has_signal("combo_changed"):
		_fishing.connect("combo_changed", _on_combo_changed)
	if _fishing.has_signal("golden_started"):
		_fishing.connect("golden_started", _on_golden_started)
	if _fishing.has_signal("golden_refreshed"):
		_fishing.connect("golden_refreshed", _on_golden_refreshed)
	if _fishing.has_signal("golden_ended"):
		_fishing.connect("golden_ended", _on_golden_ended)
	if _fishing.has_signal("fish_shot"):
		_fishing.connect("fish_shot", _on_fish_shot_sfx)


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


## 連擊視覺（TASK 04-A）：成功才有位置，失敗／歸零的位置是 Zero，直接不打特效。
## 同一次操作（含一網多魚）FishingSystem 只發一次，因此這裡也只播一次。
func _on_combo_changed(combo: int, _failures: int, pos: Vector2) -> void:
	if _field == null or combo <= 0:
		return
	if pos == Vector2.ZERO:
		return
	if _field.has_method("add_combo_splash"):
		_field.call("add_combo_splash", pos, combo)
	if _field.has_method("add_combo_pop"):
		_field.call("add_combo_pop", pos, combo)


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


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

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
