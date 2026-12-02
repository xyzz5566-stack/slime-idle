extends UIPage

## ============================================================================
## cook/page.gd — 烹飪頁模組：欄位狀態 + 配方清單
##
## 倒數由本頁自己用 _process 更新（只改 Label 文字），
## 不依賴 CookingSystem 每幀發訊號——那是效能陷阱。
## ============================================================================

var _cooking: Node = null

var _slot_grid: GridContainer = null
var _recipe_box: VBoxContainer = null
var _rank_label: Label = null
var _slot_widgets: Array[Dictionary] = []   ## 每格 {root, recipe_label, time_label, btn}
var _slot_info: Label = null
var _expand_btn: Button = null
var _recipe_level_box: VBoxContainer = null


func _build_body() -> void:
	_cooking = get_node_or_null("/root/CookingSystem")

	var header := build_header()
	_rank_label = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	_rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_rank_label)

	# 配方材料看不見就得憑記憶猜，直接在頁面上給資源列。

	# 烹飪欄位
	var slot_card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(slot_card)

	# PanelContainer 只吃一個子節點，內容要先包一層 VBox 才不會互相覆蓋。
	var slot_stack := VBoxContainer.new()
	slot_stack.add_theme_constant_override("separation", 12)
	slot_card.add_child(slot_stack)

	# 3 欄九宮格：跟農場用同一種框，玩家不必為了「第幾格」四處找按鈕。
	_slot_grid = GridContainer.new()
	_slot_grid.columns = 3
	_slot_grid.add_theme_constant_override("h_separation", 10)
	_slot_grid.add_theme_constant_override("v_separation", 10)
	slot_stack.add_child(_slot_grid)

	# 烹飪台格數：3 格免費，愛心幣擴到 9 格。
	var expand_row := HBoxContainer.new()
	expand_row.add_theme_constant_override("separation", 12)
	slot_stack.add_child(expand_row)

	_slot_info = UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	_slot_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	expand_row.add_child(_slot_info)

	_expand_btn = UIStyle.button("擴充", UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
	_expand_btn.custom_minimum_size = Vector2(190, 76)
	_expand_btn.pressed.connect(_on_expand_slots)
	expand_row.add_child(_expand_btn)

	# 配方等級：每道料理各自的熟練度與節點突破，收在一張卡裡。
	content().add_child(_build_recipe_level_card())

	content().add_child(UIStyle.label("配方", 32, UIStyle.TEXT_MUTED))

	# 整頁捲動就好：卡片內再嵌一層 ScrollContainer 會讓內層高度塌掉，
	# 擴充列被裁在卡片邊界外（實際踩過的畫面）。
	_recipe_box = VBoxContainer.new()
	_recipe_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipe_box.add_theme_constant_override("separation", 12)
	content().add_child(_recipe_box)

	enable_scroll()


## 配方等級卡：每道已解鎖的料理一列（等級、熟練度、突破鈕）。
func _build_recipe_level_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 20)
	_recipe_level_box = VBoxContainer.new()
	_recipe_level_box.add_theme_constant_override("separation", 8)
	card.add_child(_recipe_level_box)
	return card


func _refresh_recipe_levels() -> void:
	if _recipe_level_box == null or _cooking == null:
		return
	for child in _recipe_level_box.get_children():
		_recipe_level_box.remove_child(child)
		child.queue_free()

	_recipe_level_box.add_child(UIStyle.label("配方等級", 30, UIStyle.TEXT_LIGHT))
	var ids: Array = _cooking.call("get_unlocked_recipe_ids")
	if ids.is_empty():
		_recipe_level_box.add_child(UIStyle.label("解鎖配方後，做滿指定份數就會自動升級。", 22, UIStyle.TEXT_MUTED))
		return

	var any_gate := false
	for recipe_id: Variant in ids:
		var rid := str(recipe_id)
		var recipe: Dictionary = _cooking.call("get_recipe", rid) as Dictionary
		var level := int(_cooking.call("get_recipe_level", rid))
		var max_level := int(_cooking.get("recipe_max_level"))
		var mastery := int(_cooking.call("get_recipe_mastery", rid))
		var need := int(_cooking.call("get_mastery_need", rid))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var text := "%s　Lv.%d/%d" % [str(recipe.get("name", rid)), level, max_level]
		if need > 0:
			text += "　·　%d/%d 份" % [mastery, need]
		else:
			text += "　·　滿級"
		var label := UIStyle.label(text, 24, UIStyle.TEXT_LIGHT)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)

		var gate: Dictionary = _cooking.call("get_recipe_breakthrough", rid) as Dictionary
		if not gate.is_empty():
			any_gate = true
			var check: Dictionary = _cooking.call("can_breakthrough_recipe", rid) as Dictionary
			var can := bool(check.get("ok", false))
			var btn := UIStyle.button("突破",
				UIStyle.GOLD if can else UIStyle.LOCKED,
				UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 22)
			btn.custom_minimum_size = Vector2(150, 66)
			btn.disabled = not can
			btn.pressed.connect(_on_recipe_breakthrough.bind(rid))
			row.add_child(btn)

		_recipe_level_box.add_child(row)

		# 突破要吃的素材直接寫出來。只給一顆灰掉的「突破」鈕，
		# 玩家會不知道到底缺什麼（實際被問過）。
		if not gate.is_empty():
			_recipe_level_box.add_child(_build_gate_materials(gate))

	if any_gate:
		var hint := UIStyle.label("每 5 級需節點突破，突破材料來自其他玩法。", 22, UIStyle.TEXT_MUTED)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_recipe_level_box.add_child(hint)


## 突破素材明細（金幣 + 稀有物：「名稱 有/需」，夠了變綠）。
func _build_gate_materials(gate: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var db := get_node_or_null("/root/ResourceDB")
	var lines: Array[String] = []
	var costs: Dictionary = (gate.get("rare", {}) as Dictionary).duplicate()
	var gold := int(gate.get("gold", 0))
	if gold > 0:
		costs["gold"] = gold
	for key: Variant in costs.keys():
		var id := str(key)
		var need := int(costs[key])
		var have := 0
		var gm_node := gm()
		if gm_node != null:
			have = int((gm_node.get("inventory") as Dictionary).get(id, 0))
		var res_name := id
		if db != null:
			res_name = str(db.call("short_name", id))
		lines.append("%s %d/%d" % [res_name, have, need])

	if lines.is_empty():
		return box
	var label := UIStyle.label("　·　".join(lines), 22, UIStyle.TEXT_MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(label)
	return box


func _on_recipe_breakthrough(recipe_id: String) -> void:
	if _cooking == null:
		return
	var result: Dictionary = _cooking.call("breakthrough_recipe", recipe_id) as Dictionary
	if bool(result.get("ok", false)):
		toast("配方突破到 Lv.%d" % int(result.get("level", 0)))
	else:
		toast(str(result.get("reason", "無法突破")))
	_refresh_recipe_levels()


func _process(_delta: float) -> void:
	_update_slot_timers()


# ============================================================================
# 資料綁定
# ============================================================================

func _connect_signals() -> void:
	if _cooking == null:
		return

	if _cooking.has_signal("slot_started"):
		_cooking.connect("slot_started", _on_slot_changed)
	if _cooking.has_signal("slot_ready"):
		_cooking.connect("slot_ready", _on_slot_ready)
	if _cooking.has_signal("slot_collected"):
		_cooking.connect("slot_collected", _on_slot_collected)
	if _cooking.has_signal("recipes_changed"):
		_cooking.connect("recipes_changed", _on_recipes_changed)
	if _cooking.has_signal("rank_updated"):
		_cooking.connect("rank_updated", _on_rank_updated)
	if _cooking.has_signal("recipe_level_changed"):
		_cooking.connect("recipe_level_changed", _on_recipe_level_changed)

	if _gm != null and _gm.has_signal("inventory_changed"):
		_gm.connect("inventory_changed", _on_inventory_changed)


func _refresh() -> void:
	_rebuild_slots()
	_refresh_slot_expand()
	_rebuild_recipes()
	_refresh_rank()
	_refresh_recipe_levels()


## 擴充列：顯示目前格數與下一格價格。
func _refresh_slot_expand() -> void:
	if _slot_info == null or _expand_btn == null or _cooking == null:
		return
	var cur := int(_cooking.call("get_slot_count"))
	var max_slots := int(_cooking.get("max_slot_count"))
	_slot_info.text = "烹飪台 %d / %d 格　·　累計 %d 份" % [
		cur, max_slots, int(_cooking.call("get_cooked_lifetime"))
	]

	var cost := int(_cooking.call("get_slot_upgrade_cost"))
	if cost < 0:
		_expand_btn.text = "已滿"
		_expand_btn.disabled = true
		UIStyle.apply_button_style(_expand_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, false)
		return

	var affordable := _gm != null and bool(_gm.call("has_resources", {"heart_coins": cost}))
	_expand_btn.text = "%d 心擴充" % cost
	_expand_btn.disabled = not affordable
	UIStyle.apply_button_style(
		_expand_btn,
		UIStyle.GOLD if affordable else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
		false
	)


func _on_expand_slots() -> void:
	if _cooking == null:
		return
	var cost := int(_cooking.call("get_slot_upgrade_cost"))
	if cost < 0:
		toast("烹飪台已經全開了")
		return
	if gm() == null or not bool(gm().call("has_resources", {"heart_coins": cost})):
		toast("愛心幣不足（需要 %d）" % cost)
		return
	var next_slot := int(_cooking.call("get_slot_count")) + 1
	confirm_hearts(
		"擴充烹飪台",
		["第 %d 個烹飪格" % next_slot, "擴充後可同時多煮一道料理，永久保留。"],
		cost,
		_do_expand_slots
	)


func _do_expand_slots() -> void:
	var result: Dictionary = _cooking.call("buy_slot") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法擴充")))
		return
	toast("烹飪台擴充到 %d 格" % int(result.get("slots", 0)))
	_refresh()


func _refresh_rank() -> void:
	if _rank_label == null or _cooking == null:
		return
	var rank := int(_cooking.get("player_rank"))
	var threshold := 50
	var gm_node := gm()
	if gm_node != null and gm_node.has_method("get_rank_threshold"):
		threshold = int(gm_node.call("get_rank_threshold"))

	if rank > threshold:
		# 追趕會邊吃邊遞減，不講的話玩家會以為「怎麼煮到後來沒加成了」。
		var efficiency := float(_cooking.call("get_catchup_efficiency", "max_hp"))
		_rank_label.text = "排名 %d　·　追趕加成 %d%%" % [rank, int(round(efficiency * 100.0))]
		_rank_label.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		_rank_label.text = "排名 %d" % rank
		_rank_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func _on_rank_updated(_rank: int) -> void:
	_refresh_rank()
	_rebuild_recipes()


func _on_recipe_level_changed(_recipe_id: String, _level: int) -> void:
	_refresh_recipe_levels()
	_rebuild_recipes()


# ============================================================================
# 欄位
# ============================================================================

func _rebuild_slots() -> void:
	for child in _slot_grid.get_children():
		_slot_grid.remove_child(child)
		child.queue_free()
	_slot_widgets.clear()

	if _cooking == null:
		_slot_grid.add_child(UIStyle.label("CookingSystem 未就緒", 28, UIStyle.CORAL))
		return

	var slots: Array = _cooking.get("slots")
	for index in range(slots.size()):
		var cell := _build_slot_cell(index)
		_slot_grid.add_child(cell["root"])
		_slot_widgets.append(cell)

	# 未購買的欄位也畫成灰格：只看得到 3 格時，玩家不會知道
	# 「上限 9 格、擴充格往哪長」（農場頁同理，兩邊保持一致）。
	var max_slots := int(_cooking.get("max_slot_count"))
	for index in range(slots.size(), max_slots):
		_slot_grid.add_child(_build_locked_slot(index))


func _build_locked_slot(index: int) -> Control:
	# 用 Panel + Label 而不是 disabled Button：Button 的 disabled 樣式是引擎
	# 預設的亮灰，會蓋掉自訂色，六格擺起來反而比可用的空格更搶眼（實測）。
	var box := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	box.custom_minimum_size = Vector2(0, 150)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var label := UIStyle.label("未擴充\n第 %d 格" % (index + 1), 22, UIStyle.LOCKED)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(label)
	return box


## 一格＝一顆大按鈕：只顯示菜名與倒數，其餘一律點開才看。
## 玩家掃一眼就知道哪格空著、哪格快好了，不必逐格讀小字。
func _build_slot_cell(index: int) -> Dictionary:
	var btn := UIStyle.button("", UIStyle.BG_DEEP, UIStyle.TEXT_MUTED, 24)
	btn.custom_minimum_size = Vector2(0, 150)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_on_slot_action.bind(index))

	var recipe_label := UIStyle.label("空閒", 22, UIStyle.TEXT_MUTED)
	recipe_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	recipe_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	recipe_label.offset_top = 60.0
	recipe_label.offset_bottom = 100.0
	recipe_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(recipe_label)

	var time_label := UIStyle.label("—", 26, UIStyle.TEXT_MUTED)
	time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	time_label.offset_top = 24.0
	time_label.offset_bottom = 60.0
	time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(time_label)

	return {"root": btn, "recipe_label": recipe_label, "time_label": time_label, "btn": btn}


func _on_slot_changed(_slot_index: int = -1, _recipe_id: String = "", _finish_at: float = 0.0) -> void:
	_rebuild_slots()
	_update_slot_timers()


func _on_slot_ready(slot_index: int, _recipe_id: String) -> void:
	_update_slot_timers()
	if slot_index >= 0 and slot_index < _slot_widgets.size():
		var widget: Dictionary = _slot_widgets[slot_index]
		(widget["time_label"] as Label).text = "完成"


func _on_slot_collected(slot_index: int, report: Dictionary) -> void:
	var gain: Dictionary = report.get("final_gain", {})
	var parts: Array[String] = []
	for key: String in gain.keys():
		var amount := float(gain[key])
		if amount <= 0.0:
			continue
		parts.append("%s +%s" % [UIStyle.stat_display_name(key), UIStyle.fmt_stat(key, amount)])

	var catchup := "（含追趕加成）" if bool(report.get("catchup_applied", false)) else ""
	toast("收成%s  %s" % [catchup, ", ".join(parts)])

	# 史萊姆吃了會長大；升級時額外講一句，不然玩家不知道熟練度在做什麼。
	var after := int(report.get("level_after", 0))
	var before := int(report.get("recipe_level", 0))
	if after > before:
		toast("%s 升到 Lv.%d！餵食加成變高" % [
			str((_cooking.call("get_recipe", str(report.get("recipe_id", ""))) as Dictionary).get("name", "配方")),
			after
		])

	if _slot_widgets.size() > slot_index and _slot_widgets[slot_index].has("root"):
		var root: Control = _slot_widgets[slot_index]["root"]
		if is_instance_valid(root):
			var slime := _find_slime()
			if slime != null:
				slime.play_bounce(1.2)

	_rebuild_slots()
	_rebuild_recipes()
	_refresh_rank()
	_refresh_recipe_levels()


func _update_slot_timers() -> void:
	if _cooking == null:
		return

	var slots: Array = _cooking.get("slots")
	var now := Time.get_unix_time_from_system()
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("now_unix"):
		now = float(gm.call("now_unix"))

	for index in range(mini(slots.size(), _slot_widgets.size())):
		var slot: Dictionary = slots[index]
		var widget: Dictionary = _slot_widgets[index]
		var recipe_label: Label = widget["recipe_label"]
		var time_label: Label = widget["time_label"]

		var btn: Button = widget["btn"]

		var recipe_id := str(slot.get("recipe_id", ""))
		if recipe_id.is_empty():
			recipe_label.text = "空閒"
			recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			time_label.text = "—"
			time_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			UIStyle.apply_button_style(btn, UIStyle.BG_DEEP, UIStyle.TEXT_MUTED)
			continue

		var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
		recipe_label.text = str(recipe.get("name", recipe_id))
		recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)

		if bool(_cooking.call("is_slot_ready", index)):
			time_label.text = "完成"
			time_label.add_theme_color_override("font_color", UIStyle.TEXT_DARK)
			recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_DARK)
			UIStyle.apply_button_style(btn, UIStyle.MINT, UIStyle.TEXT_DARK)
		else:
			var remaining := float(slot.get("finish_at", 0.0)) - now
			time_label.text = UIStyle.fmt_clock(remaining)
			time_label.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)
			recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT)


func _on_slot_action(slot_index: int) -> void:
	if _cooking == null:
		return
	if bool(_cooking.call("is_slot_ready", slot_index)):
		var report: Dictionary = _cooking.call("collect_slot", slot_index) as Dictionary
		if not bool(report.get("ok", false)):
			toast(str(report.get("reason", "收取失敗")))
		return

	var modal := CookingSlotModal.new()
	modal.setup(_cooking, slot_index)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)


# ============================================================================
# 配方清單
# ============================================================================

func _on_recipes_changed(_ids: Array) -> void:
	_rebuild_recipes()


func _on_inventory_changed(_inv: Dictionary) -> void:
	_rebuild_recipes()


func _rebuild_recipes() -> void:
	for child in _recipe_box.get_children():
		child.queue_free()

	if _cooking == null:
		return

	var free_slot := _find_free_slot()
	var ids: Array = _cooking.call("get_unlocked_recipe_ids")
	var all_order: Array = _cooking.get("recipe_order")

	for recipe_id: String in all_order:
		var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
		if recipe.is_empty():
			continue
		var unlocked := ids.has(recipe_id)
		_recipe_box.add_child(_build_recipe_card(recipe_id, recipe, unlocked, free_slot))


func _find_free_slot() -> int:
	if _cooking == null:
		return -1
	var slots: Array = _cooking.get("slots")
	for index in range(slots.size()):
		if str((slots[index] as Dictionary).get("recipe_id", "")).is_empty():
			return index
	return -1


func _build_recipe_card(
	recipe_id: String, recipe: Dictionary, unlocked: bool, free_slot: int
) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	info.add_child(UIStyle.label(str(recipe.get("name", recipe_id)), 30, UIStyle.TEXT_LIGHT))

	var duration := float(recipe.get("duration_seconds", 0.0))
	var cost: Dictionary = recipe.get("cost", {})
	var cost_parts: Array[String] = []
	for key: String in cost.keys():
		cost_parts.append("%s×%d" % [resource_name(key), int(cost[key])])

	var detail_text := "%s　·　%s" % [
		UIStyle.fmt_clock(duration),
		("　".join(cost_parts) if not cost_parts.is_empty() else "無需材料"),
	]
	var made := int(_cooking.call("get_cooked_count", recipe_id)) if _cooking.has_method("get_cooked_count") else 0
	if made > 0:
		detail_text += "　·　已做 %d 份" % made
	if unlocked:
		detail_text += "　·　Lv.%d" % int(_cooking.call("get_recipe_level", recipe_id))
	info.add_child(UIStyle.label(detail_text, 22, UIStyle.TEXT_MUTED))

	# 獲得預覽（含追趕加成）
	if unlocked:
		var preview: Dictionary = _cooking.call("preview_gain", recipe_id) as Dictionary
		var gain: Dictionary = preview.get("final_gain", {})
		var gain_parts: Array[String] = []
		for key: String in gain.keys():
			var amount := float(gain[key])
			if amount <= 0.0:
				continue
			gain_parts.append("%s+%s" % [UIStyle.stat_display_name(key), UIStyle.fmt_stat(key, amount)])

		var gain_text := "　".join(gain_parts)
		if bool(preview.get("catchup_applied", false)):
			gain_text += "　★追趕"
		info.add_child(UIStyle.label(gain_text, 22,
			UIStyle.GOLD if bool(preview.get("catchup_applied", false)) else UIStyle.MINT))
	else:
		var req := int(recipe.get("unlock_stage", 0))
		info.add_child(UIStyle.label("進度 %d 解鎖" % req, 22, UIStyle.LOCKED.lightened(0.45)))

	# 按鈕
	var btn: Button
	if not unlocked:
		btn = UIStyle.button("未解鎖", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 26)
		btn.disabled = true
	elif free_slot < 0:
		btn = UIStyle.button("欄位滿", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 26)
		btn.disabled = true
	else:
		var check: Dictionary = _cooking.call("can_start", recipe_id, -1) as Dictionary
		var can := bool(check.get("ok", false))
		btn = UIStyle.button("烹飪" if can else str(check.get("reason", "無法烹飪")),
			UIStyle.MINT if can else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 26)
		btn.disabled = not can
		if can:
			btn.pressed.connect(_on_cook_pressed.bind(recipe_id))

	btn.custom_minimum_size = Vector2(180, 0)
	row.add_child(btn)

	return card


func _on_cook_pressed(recipe_id: String) -> void:
	if _cooking == null:
		return

	var result: Dictionary = _cooking.call("start_cooking", recipe_id, -1) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法烹飪")))
		return

	var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
	toast("開始烹飪：%s" % str(recipe.get("name", recipe_id)))
	_rebuild_slots()
	_rebuild_recipes()


# ============================================================================
# 工具
# ============================================================================

## 收成時讓首頁那隻史萊姆跳一下。跨頁找節點本來就不該是常態，
## 所以整段包在 has_method 檢查裡，找不到就安靜跳過。
func _find_slime() -> SlimeView:
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null or not shell.has_method("find_slime_view"):
		return null
	return shell.call("find_slime_view") as SlimeView
