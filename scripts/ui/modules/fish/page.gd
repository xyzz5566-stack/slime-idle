extends UIPage

const DragToolChipScript = preload("res://scripts/ui/shared/DragToolChip.gd")

## ============================================================================
## fish/page.gd — 漁港頁（無限池塘，v2）
##
## 版面：標題 → 資源列 → 池塘（點水面就射）→ 魚叉／魚網次數 → 升級 → 道具 → 圖鑑
## 沒有「開始／結束」：點水面就射魚叉，按「撒網」再點水面就是丟網。
## ============================================================================

var _fishing: Node = null
var _field: Control = null

var _spear_label: Label = null
var _net_label: Label = null
var _score_label: Label = null
var _net_btn: Control = null
var _spear_count_big: Label = null
var _spear_cd_hint: Label = null
var _refill_btn: Button = null
var _refill_hint: Label = null
var _net_refill_btn: Button = null
var _net_refill_hint: Label = null
var _upgrade_box: VBoxContainer = null
var _item_box: VBoxContainer = null
var _help_btn: Button = null

## 升級列右側按鈕的固定尺寸（魚叉／漁網兩列共用，右緣才會完全切齊）。
const UPGRADE_BTN_WIDTH: float = 148.0
const UPGRADE_BTN_HEIGHT: float = 52.0


func _build_body() -> void:
	_fishing = get_node_or_null("/root/FishingSystem")

	# 內嵌在 ModuleHub（頁籤＝船塢／捕魚）時，標題與頁籤由外框提供；
	# 這裡不再建空的標題列，否則上方會多一條只有留白、沒有文字的列。
	if not embedded:
		build_header()

	# 版面（owner 2026-12-02 定案）：
	#   標題＋? → 池塘 → 次數列（魚叉／魚網／撒網）→ 升級 → 道具
	# 說明文字全部收進 ? 彈窗，主畫面只留能操作的東西。
	_build_field_card()
	_build_fever_bar()
	_build_action_row()
	_build_upgrade_card()
	_build_item_card()
	enable_scroll()
	# 手機式操作：右邊不畫捲動條，空白處按住就能上下拖。
	hide_scroll_bar()
	enable_blank_drag_scroll()


## 黃金時間能量條：池塘正下方，玩家撒網時視線就在這裡。
func _build_fever_bar() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	content().add_child(card)
	var bar: Control = load("res://scripts/ui/shared/FeverBar.gd").new()
	bar.call("setup", "fishing")
	card.add_child(bar)


## ? 緊貼「漁港」標題右側（同一行對齊）。
func make_header_action() -> Control:
	_help_btn = UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_help_btn.custom_minimum_size = Vector2(56, 56)
	_help_btn.pressed.connect(_on_help_pressed)
	return _help_btn


func _build_field_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	content().add_child(card)

	_field = load("res://scripts/ui/modules/fish/FishingField.gd").new()
	_field.set("system", _fishing)
	# 池塘自己處理點擊射魚與拖曳捲頁，不能被空白拖曳搶走。
	_field.set_meta("no_drag_scroll", true)
	# 說明卡拿掉後池塘可以放大：直屏上「水面」才是這一頁的主角。
	_field.custom_minimum_size = Vector2(0, 700)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(_field)


func _build_action_row() -> void:
	# 魚叉是這一頁最需要「一眼看到」的數字：射乾了就沒得玩。
	# 原本 26px 擠在兩行文字裡，玩家常常射到 0 才發現（實測回報）。
	# 改成獨立高對比卡：深底、金色粗體大字，右上角才是倒數。
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var cap := UIStyle.label("魚叉", 24, UIStyle.TEXT_MUTED)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(cap)

	_spear_cd_hint = UIStyle.label("", 22, UIStyle.MINT)
	_spear_cd_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_spear_cd_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spear_cd_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_spear_cd_hint)

	var big_row := HBoxContainer.new()
	big_row.add_theme_constant_override("separation", 12)
	box.add_child(big_row)

	_spear_count_big = UIStyle.label("0", 72, UIStyle.GOLD)
	_spear_count_big.add_theme_constant_override("outline_size", 8)
	_spear_count_big.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	# 大字要自己佔住左邊的寬度，否則右欄文字會貼上來黏成一團。
	_spear_count_big.custom_minimum_size = Vector2(140, 0)
	_spear_count_big.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	big_row.add_child(_spear_count_big)

	var big_sub := VBoxContainer.new()
	big_sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	big_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	big_sub.add_theme_constant_override("separation", 2)
	big_row.add_child(big_sub)

	_spear_label = UIStyle.label("", 24, UIStyle.TEXT_LIGHT)
	big_sub.add_child(_spear_label)

	_net_label = UIStyle.label("", 24, UIStyle.TEXT_LIGHT)
	big_sub.add_child(_net_label)

	_score_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	big_sub.add_child(_score_label)

	# 撒網：可點（切換撒網模式）也可按住拖到水面直接指定落點。
	var chip: PanelContainer = DragToolChipScript.new()
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.custom_minimum_size = Vector2(0, 76)
	chip.add_theme_stylebox_override("panel", UIStyle.panel(Color("#7ee0b0"), 16))
	# 綠底切換鈕文字：純白粗體，綠底上比深字更醒目。
	var chip_label := UIStyle.title("撒網　按住拖到水面", 26, Color(1, 1, 1, 1))
	chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(chip_label)
	chip.set_meta("caption", chip_label)
	chip.connect("tapped", Callable(self, "_on_net_chip_tapped"))
	chip.connect("drag_started", Callable(self, "_on_net_drag_started"))
	chip.connect("drag_released", Callable(self, "_on_net_drag_released"))
	_net_btn = chip
	box.add_child(chip)

	# 魚叉補充購買：跟礦山共用同一套階梯定價（RefillShop）。
	var refill_row := HBoxContainer.new()
	refill_row.add_theme_constant_override("separation", 10)
	box.add_child(refill_row)

	_refill_hint = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	_refill_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_refill_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_refill_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	refill_row.add_child(_refill_hint)

	_refill_btn = UIStyle.button("補充", UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
	_refill_btn.custom_minimum_size = Vector2(200, 72)
	_refill_btn.pressed.connect(_on_refill_pressed)
	refill_row.add_child(_refill_btn)

	# 漁網補充：獨立一列，因為金幣每日只限 3 次、之後改愛心幣。
	var net_row := HBoxContainer.new()
	net_row.add_theme_constant_override("separation", 10)
	box.add_child(net_row)

	_net_refill_hint = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	_net_refill_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_refill_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_net_refill_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_row.add_child(_net_refill_hint)

	_net_refill_btn = UIStyle.button("補充漁網", Color("#7ee0b0"), UIStyle.TEXT_DARK, 24)
	_net_refill_btn.custom_minimum_size = Vector2(200, 72)
	_net_refill_btn.pressed.connect(_on_net_refill_pressed)
	net_row.add_child(_net_refill_btn)


func _build_upgrade_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 10)
	card.add_child(_upgrade_box)


func _build_item_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 20)
	content().add_child(card)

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
	_refresh_net_button()
	_refresh_upgrades()
	_refresh_items()


func _refresh_status() -> void:
	if _fishing == null:
		return
	if _spear_label != null:
		var spear_full := int(_fishing.call("seconds_to_spear_full"))
		var next_spear := int(_fishing.call("seconds_to_next_spear"))
		var cur := int(_fishing.call("get_spear_count"))
		var cap := int(_fishing.call("get_spear_max"))
		# 只留一個時間：滿了就「已滿」，否則「下支 03:20」。
		# 原本同時印「下支 已滿　·　回滿 已滿」，同一件事寫兩次。
		_spear_label.text = "%s　%s" % [
			str(_fishing.call("get_spear_name")),
			"已滿" if spear_full <= 0 else UIStyle.fmt_clock(float(next_spear)),
		]
		if _spear_count_big != null:
			# 大字直接顯示「目前 / 上限」，玩家一眼看到額度。
			_spear_count_big.text = "%d / %d" % [cur, cap]
			# 剩不到 1/3 就轉紅，玩家不用讀數字也知道快沒了。
			var low := cap > 0 and float(cur) <= float(cap) * 0.34
			_spear_count_big.add_theme_color_override(
				"font_color", UIStyle.CORAL if low else UIStyle.GOLD
			)
		if _spear_cd_hint != null:
			# 上限已併入左側大字，右上角不再重複顯示分離的暗色上限小字。
			var cd := float(_fishing.call("cooldown_left"))
			if cur < 1:
				_spear_cd_hint.text = "用完了"
				_spear_cd_hint.add_theme_color_override("font_color", UIStyle.CORAL)
			elif cd > 0.0:
				_spear_cd_hint.text = "冷卻 %.2fs" % cd
				_spear_cd_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			else:
				_spear_cd_hint.text = ""
	_refresh_refill()
	if _net_label != null:
		var net_full := int(_fishing.call("seconds_to_net_full"))
		var next_net := int(_fishing.call("seconds_to_next_net"))
		_net_label.text = "%s %d/%d　%s" % [
			str(_fishing.call("get_net_name")),
			int(_fishing.call("get_net_count")),
			int(_fishing.call("get_net_max")),
			"已滿" if net_full <= 0 else "下張 %s" % UIStyle.fmt_clock(float(next_net)),
		]
	_refresh_net_refill()
	_update_net_toggle_text()
	if _score_label != null:
		_score_label.text = "得分 %d　·　累計魚獲 %d 條" % [
			int(_fishing.get("score")),
			int(_fishing.call("get_total_fish_caught")),
		]


func _refresh_net_button() -> void:
	if _net_btn == null or _fishing == null:
		return
	var ok := int(_fishing.call("get_net_count")) >= 1
	_update_net_toggle_text()
	if _field != null and _field.get("net_mode") == true:
		_net_btn.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.GOLD, 16))
		return
	var caption: Label = _net_btn.get_meta("caption", null) as Label
	if caption != null:
		caption.add_theme_color_override(
			"font_color", Color(1, 1, 1, 1) if ok else UIStyle.TEXT_MUTED
		)
	_net_btn.add_theme_stylebox_override(
		"panel", UIStyle.panel(Color("#7ee0b0") if ok else UIStyle.LOCKED, 16)
	)


## 切換鈕文字：魚叉模式→「切換為漁網（剩 X 張）」；漁網模式→「切換為魚叉（剩 X 支）」。
func _update_net_toggle_text() -> void:
	if _net_btn == null or _fishing == null:
		return
	var caption: Label = _net_btn.get_meta("caption", null) as Label
	if caption == null:
		return
	if _field != null and _field.get("net_mode") == true:
		caption.text = "切換為魚叉（剩 %d 支）" % int(_fishing.call("get_spear_count"))
	else:
		caption.text = "切換為漁網（剩 %d 張）" % int(_fishing.call("get_net_count"))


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
	_refresh_net_button()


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
		_refresh_net_button()


# ---------------------------------------------------------------------------
# 撒網拖曳（按住晶片 → 拖到水面看張網圈 → 放開就丟）
# ---------------------------------------------------------------------------

var _net_dragging: bool = false
var _net_drag_local: Vector2 = Vector2.ZERO
var _net_drag_valid: bool = false
var _lock_scroll: ScrollContainer = null
var _lock_scroll_y: int = 0


## 補充購買：固定 +10 支，價格階梯與礦山共用。
func _refresh_refill() -> void:
	if _refill_btn == null or _fishing == null or _refill_hint == null:
		return
	var price: Dictionary = _fishing.call("get_refill_price") as Dictionary
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	var cur := int(_fishing.call("get_spear_count"))
	var cap := int(_fishing.call("get_spear_max"))

	# 不設「已滿」禁用：滿了甚至超買（52/32）只要錢夠就照樣能買，
	# 只有「自動回復」受上限約束（FishingSystem 內以 minf 截住）。
	# 不受上限影響：只要買得起就保持可點擊並顯示價格（滿了或超買也能繼續買）。
	_refill_btn.text = "%s %d" % [RefillShop.currency_name(currency), amount]
	_refill_btn.disabled = _gm == null or not bool(_gm.call("has_resources", {currency: amount}))
	UIStyle.apply_button_style(
		_refill_btn,
		UIStyle.GOLD if currency == "gold" else UIStyle.CORAL,
		UIStyle.TEXT_DARK,
		_refill_btn.disabled)

	# 講清楚今日還剩幾次金幣價，否則玩家不知道為什麼突然變愛心幣。
	var left := int(_fishing.call("get_refill_gold_left"))
	var tail := "今日金幣價還剩 %d 次" % left if left > 0 else "金幣次數用完，改用愛心幣"
	if cur >= cap:
		_refill_hint.text = "魚叉 %d / %d（已滿仍可購買）　·　%s" % [cur, cap, tail]
	else:
		_refill_hint.text = "補充 10 支　·　%s" % tail


## 漁網補充按鈕：金幣 3 次用完自動轉愛心幣階梯。
func _refresh_net_refill() -> void:
	if _net_refill_btn == null or _net_refill_hint == null or _fishing == null:
		return
	var amount := int(_fishing.get("net_refill_amount"))
	var cur := int(_fishing.call("get_net_count"))
	var cap := int(_fishing.call("get_net_max"))

	# 同樣不設「已滿」禁用：14/12 超買仍可繼續買，只有自動回復受上限約束。
	var price: Dictionary = _fishing.call("get_net_refill_price") as Dictionary
	var currency := str(price.get("currency", "gold"))
	var cost := int(price.get("amount", 0))
	# 比照魚叉：不看魚網上限，買得起就能點、價格照顯示。
	_net_refill_btn.text = "%s %d" % [RefillShop.currency_name(currency), cost]
	_net_refill_btn.disabled = _gm == null or not bool(_gm.call("has_resources", {currency: cost}))
	UIStyle.apply_button_style(
		_net_refill_btn,
		Color("#7ee0b0") if currency == "gold" else UIStyle.CORAL,
		UIStyle.TEXT_DARK,
		_net_refill_btn.disabled)
	var left := int(_fishing.call("get_net_refill_gold_left"))
	var tail := "今日金幣價還剩 %d 次" % left if left > 0 else "金幣次數用完，改用愛心幣"
	if cur >= cap:
		_net_refill_hint.text = "漁網 %d / %d（已滿仍可購買）　·　%s" % [cur, cap, tail]
	else:
		_net_refill_hint.text = "補充 %d 張　·　%s" % [amount, tail]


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
	_refresh_net_button()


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
