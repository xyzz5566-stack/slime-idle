class_name CookingSlotModal
extends UIModal

## ============================================================================
## CookingSlotModal.gd — 餐廳格詳情
##
## 為什麼需要：九宮格只留「菜名 + 倒數」，一眼乾淨；
## 材料、收益、加速價錢全部收進這個彈窗，點開才看。
## 空格 → 直接列配方；餐廳中 → 顯示進度與加速；完成 → 收取。
## ============================================================================

## 菜名膠囊固定深灰藍底＋亮白字（owner 2026-12-07）：原本跟著風格換色，
## 遇到暖橘底時深色字容易糊在一起，改成一種底色最穩。
const CHIP_BG := Color("#22303f")
const CHIP_TEXT := Color("#ffffff")

var _cooking: Node = null
var _slot_index: int = -1
var _pending_recipe: String = ""
var _inner: VBoxContainer = null


func setup(cooking: Node, slot_index: int) -> CookingSlotModal:
	_cooking = cooking
	_slot_index = slot_index
	return self


func _build_content(box: VBoxContainer) -> void:
	_inner = box
	_render()


## 每次操作後重畫內容（彈窗不重建，只清內層）。
func _render() -> void:
	for child in _inner.get_children():
		_inner.remove_child(child)
		child.queue_free()

	if _cooking == null:
		return

	var slot: Dictionary = _slot_dict()
	var recipe_id := str(slot.get("recipe_id", ""))

	if not recipe_id.is_empty():
		if bool(_cooking.call("is_slot_ready", _slot_index)):
			_render_ready(recipe_id)
		else:
			_render_cooking(recipe_id)
		return

	if _pending_recipe.is_empty():
		_render_picker()
	else:
		_render_recipe_confirm(_pending_recipe)


func _slot_dict() -> Dictionary:
	var slots: Array = _cooking.get("slots") as Array
	if _slot_index < 0 or _slot_index >= slots.size():
		return {}
	return slots[_slot_index] as Dictionary


## 選好食譜 → 立刻開煮並關掉彈窗，回到餐廳主畫面。
## 為什麼不再多一層「確認」：選菜本身就已經看得到材料與收益，
## 再多按一次只是拖慢節奏（owner 2026-12-04 要求的流程）。
## 材料不足時留在原地把原因寫出來，不要關窗讓玩家一頭霧水。
func _start_and_close(recipe_id: String) -> void:
	var result: Dictionary = _cooking.call("start_cooking", recipe_id, _slot_index) as Dictionary
	if not bool(result.get("ok", false)):
		var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
		UIBridge.toast(self, "%s：%s" % [
			str(recipe.get("name", "餐廳")), str(result.get("reason", "無法開始煮")),
		])
		return
	close()


# ---------------------------------------------------------------------------
# 空格：選配方
# ---------------------------------------------------------------------------

func _render_picker() -> void:
	var title := UIStyle.label("選一道菜", 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)

	_inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 820)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inner.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	var unlocked: Array = _cooking.call("get_unlocked_recipe_ids") as Array
	for rid: Variant in (_cooking.get("recipe_order") as Array):
		var id := str(rid)
		var recipe: Dictionary = _cooking.call("get_recipe", id) as Dictionary
		if recipe.is_empty():
			continue
		var is_unlocked := unlocked.has(id)
		# 整列外框：材料足夠 → 鮮綠描邊；不足或未解鎖 → 深灰描邊。
		var row_card := PanelContainer.new()
		var row_box := UIStyle.panel(UIStyle.BG_PANEL, 16,
			UIStyle.MINT if is_unlocked else UIStyle.LOCKED, 3)
		row_box.set_content_margin_all(12.0)
		row_card.add_theme_stylebox_override("panel", row_box)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_card.add_child(row)

		var check: Dictionary = _cooking.call("can_start", id, _slot_index) as Dictionary
		var can := is_unlocked and bool(check.get("ok", false))
		# 缺料：菜名與時間轉紅字，按鈕禁用（玩家一眼看到是哪一道煮不了）。
		var name_color := CHIP_TEXT
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		# 菜名標題底色＝風格（快炒暖橘／慢燉深青），不再掛膠囊標籤。
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		info.add_child(name_row)
		name_row.add_child(_title_chip(id, "%s　%s" % [
			str(recipe.get("name", id)),
			UIStyle.fmt_clock(float(recipe.get("duration_seconds", 0.0)))
		], name_color, CHIP_BG))

		# 材料「現有/需求」，缺料整行紅字（沿用餐廳列表規範）。
		var cost: Dictionary = recipe.get("cost", {})
		var inv := {}
		var gm_node := get_node_or_null("/root/GameManager")
		if gm_node != null:
			inv = gm_node.get("inventory") as Dictionary
		var cost_parts: Array[String] = []
		var short := false
		for key: Variant in cost.keys():
			var need := int(cost[key])
			var have := int(inv.get(str(key), 0))
			cost_parts.append("%s %d/%d" % [ResourceNames.short(str(key)), have, need])
			if have < need:
				short = true
		if not cost_parts.is_empty():
			var cost_label := UIStyle.label("　".join(cost_parts), 20,
				UIStyle.CORAL if (is_unlocked and short) else UIStyle.TEXT_MUTED)
			cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(cost_label)

		# 外框顏色跟著「現在是否能煮」變：可煮＝鮮綠，不可煮＝深灰。
		row_box.border_color = UIStyle.MINT if can else UIStyle.LOCKED
		row_box.set_border_width_all(3 if can else 2)

		if is_unlocked:
			var go := UIStyle.button("煮", UIStyle.MINT if can else UIStyle.LOCKED,
				UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 24)
			go.custom_minimum_size = Vector2(96, 76)
			go.disabled = not can
			if can:
				go.pressed.connect(func() -> void: _start_and_close(id))
			row.add_child(go)
		else:
			var req := int(recipe.get("unlock_stage", 0))
			row.add_child(UIStyle.label("進度 %d" % req, 22, UIStyle.TEXT_MUTED))
		list.add_child(row_card)

	add_secondary_button(_inner, "關閉", func() -> void: pass)


## 食譜標題底色：快炒暖橘／慢燉深青，色碼來自 data/recipes.json 的 title_bg。
func _title_chip(recipe_id: String, text: String, text_color: Color,
		bg_override: Variant = null) -> Control:
	var style: Dictionary = _cooking.call("get_recipe_style", recipe_id) as Dictionary
	var bg: Color = bg_override if bg_override != null else Color(str(style.get("title_bg", "#0f4c4c")))
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var box := UIStyle.panel(bg, 10)
	box.set_content_margin_all(8.0)
	chip.add_theme_stylebox_override("panel", box)
	chip.add_child(UIStyle.label(text, 26, text_color))
	return chip


## 風格標籤：快炒／慢燉，文字顏色由 data/recipes.json 的 styles 決定。
func _style_tag(recipe_id: String) -> Control:
	var style: Dictionary = _cooking.call("get_recipe_style", recipe_id) as Dictionary
	var col := Color(str(style.get("color", "#6ee7b7")))
	var tag := PanelContainer.new()
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := UIStyle.panel(col.darkened(0.6), 8)
	box.set_content_margin_all(6.0)
	tag.add_theme_stylebox_override("panel", box)
	tag.add_child(UIStyle.label(str(style.get("badge", "慢燉")), 18, col.darkened(0.35)))
	return tag


# ---------------------------------------------------------------------------
# 選好配方：確認（材料／收益／開始）
# ---------------------------------------------------------------------------

func _render_recipe_confirm(recipe_id: String) -> void:
	var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary

	var title := UIStyle.label(str(recipe.get("name", recipe_id)), 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)

	_inner.add_child(UIStyle.label("時間 " + UIStyle.fmt_clock(float(recipe.get("duration_seconds", 0.0))),
		26, UIStyle.TEXT_MUTED))
	_inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	var cost: Dictionary = recipe.get("cost", {})
	var cost_parts: Array[String] = []
	for key: Variant in cost.keys():
		cost_parts.append("%s×%d" % [UIStyle.stat_display_name(str(key)), int(cost[key])])
	_inner.add_child(UIStyle.label(
		"材料　" + ("　".join(cost_parts) if not cost_parts.is_empty() else "無"), 26, UIStyle.TEXT_DARK))

	var preview: Dictionary = _cooking.call("preview_gain", recipe_id) as Dictionary
	var gain: Dictionary = preview.get("final_gain", {})
	var gain_parts: Array[String] = []
	for key: Variant in gain.keys():
		var amount := float(gain[key])
		if amount <= 0.0:
			continue
		gain_parts.append("%s +%s" % [UIStyle.stat_display_name(str(key)), UIStyle.fmt_stat(str(key), amount)])
	_inner.add_child(UIStyle.label("產出　" + ("　".join(gain_parts) if not gain_parts.is_empty() else "—"),
		26, UIStyle.MINT_DARK))

	var check: Dictionary = _cooking.call("can_start", recipe_id, _slot_index) as Dictionary
	if not bool(check.get("ok", false)):
		_inner.add_child(UIStyle.label(str(check.get("reason", "")), 24, UIStyle.CORAL))

	var go := UIStyle.button("開始餐廳", UIStyle.MINT, UIStyle.TEXT_DARK, 34)
	go.custom_minimum_size = Vector2(0, 96)
	go.disabled = not bool(check.get("ok", false))
	go.pressed.connect(func() -> void:
		var result: Dictionary = _cooking.call("start_cooking", recipe_id, _slot_index) as Dictionary
		if not bool(result.get("ok", false)):
			UIBridge.toast(self, str(result.get("reason", "無法開始煮")))
			return
		_pending_recipe = ""
		close()
	)
	_inner.add_child(go)

	add_secondary_button(_inner, "返回", func() -> void:
		_pending_recipe = ""
		_render()
	)


# ---------------------------------------------------------------------------
# 餐廳中 / 已完成
# ---------------------------------------------------------------------------

func _render_cooking(recipe_id: String) -> void:
	var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary

	var title := UIStyle.label(str(recipe.get("name", recipe_id)), 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)

	var slot := _slot_dict()
	var now := Time.get_unix_time_from_system()
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("now_unix"):
		now = float(gm.call("now_unix"))
	var remaining := maxf(0.0, float(slot.get("finish_at", 0.0)) - now)

	_inner.add_child(UIStyle.label("剩餘 " + UIStyle.fmt_clock(remaining), 32, UIStyle.GOLD))
	_inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	var cost_parts: Array[String] = []
	var cost: Dictionary = recipe.get("cost", {})
	for key: Variant in cost.keys():
		cost_parts.append("%s×%d" % [UIStyle.stat_display_name(str(key)), int(cost[key])])
	_inner.add_child(UIStyle.label(
		"材料　" + ("　".join(cost_parts) if not cost_parts.is_empty() else "無"), 26, UIStyle.TEXT_DARK))

	var rush := int(_cooking.call("get_rush_cost", _slot_index))
	var rush_btn := UIStyle.button("加速 %d 心" % rush if rush > 0 else "加速", UIStyle.GOLD, UIStyle.TEXT_DARK, 32)
	rush_btn.custom_minimum_size = Vector2(0, 96)
	rush_btn.disabled = rush <= 0
	rush_btn.pressed.connect(func() -> void:
		var result: Dictionary = _cooking.call("rush_slot", _slot_index) as Dictionary
		if not bool(result.get("ok", false)):
			UIBridge.toast(self, str(result.get("reason", "無法加速")))
			return
		# 加速後直接入庫：不留「完成」狀態要玩家再點一次收取。
		var report: Dictionary = result.get("auto", {}) as Dictionary
		if not bool(report.get("ok", false)):
			report = _cooking.call("collect_slot", _slot_index, true) as Dictionary
		if bool(report.get("ok", false)):
			var dish: Dictionary = _cooking.call(
				"get_recipe", str(report.get("recipe_id", recipe_id))) as Dictionary
			UIBridge.reward(self,
				"%s ×%d" % [str(dish.get("name", "餐廳")), int(report.get("count", 1))],
				UIStyle.ACTION_ON)
		else:
			UIBridge.toast(self, str(report.get("reason", "加速完成")))
		close()
	)
	_inner.add_child(rush_btn)

	add_secondary_button(_inner, "關閉", func() -> void: pass)


func _render_ready(recipe_id: String) -> void:
	var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary

	var title := UIStyle.label(str(recipe.get("name", recipe_id)), 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)
	_inner.add_child(UIStyle.label("煮好了", 30, UIStyle.MINT_DARK))

	var take := UIStyle.button("收取", UIStyle.MINT, UIStyle.TEXT_DARK, 34)
	take.custom_minimum_size = Vector2(0, 100)
	take.pressed.connect(func() -> void:
		var report: Dictionary = _cooking.call("collect_slot", _slot_index) as Dictionary
		if not bool(report.get("ok", false)):
			UIBridge.toast(self, str(report.get("reason", "收取失敗")))
			return
		close()
	)
	_inner.add_child(take)
