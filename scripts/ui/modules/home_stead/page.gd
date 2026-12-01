extends UIPage

## ============================================================================
## home_stead/page.gd — 農場頁（原「家園」）
##
## 兩區：建築（被動產出、升級）與農地（種植、收成、愛心幣擴地／加速）。
## 所有數值來自 HomesteadSystem，本頁不自己算成本或產出。
## ============================================================================

var _homestead: Node = null

var _level_label: Label = null
var _pending_label: Label = null
var _collect_btn: Button = null

var _building_box: VBoxContainer = null
var _plot_grid: GridContainer = null
var _plot_info: Label = null
var _plot_expand_btn: Button = null
var _plot_widgets: Array[Dictionary] = []   ## {root, title, sub, btn}

var _selected_crop: String = ""


func _build_body() -> void:
	_homestead = get_node_or_null("/root/HomesteadSystem")

	build_header()
	add_below_header(ResourceBar.new())

	_build_status_card()
	_build_plots_card()
	_build_buildings_card()
	# 建築清單（5 棟）在 1080×1920 會超出可視高度，
	# 沒有捲動就永遠看不到最後一棟，也按不到它的建造鈕。
	enable_scroll()


func _build_status_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)

	_level_label = UIStyle.label("", 28, UIStyle.MINT)
	row.add_child(_level_label)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)

	_collect_btn = UIStyle.button("收成", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	_collect_btn.pressed.connect(_on_collect_pressed)
	_collect_btn.custom_minimum_size = Vector2(160, 0)
	row.add_child(_collect_btn)

	_pending_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_pending_label)


func _build_plots_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	box.add_child(UIStyle.label("農地", 26, UIStyle.TEXT_MUTED))

	# 農地一多就放不下一排 → 改成自動換行的格狀排列。
	_plot_grid = GridContainer.new()
	_plot_grid.columns = 3
	_plot_grid.add_theme_constant_override("h_separation", 8)
	_plot_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_plot_grid)

	var expand_row := HBoxContainer.new()
	expand_row.add_theme_constant_override("separation", 12)
	box.add_child(expand_row)

	_plot_info = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_plot_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	expand_row.add_child(_plot_info)

	_plot_expand_btn = UIStyle.button("擴地", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	_plot_expand_btn.custom_minimum_size = Vector2(170, 72)
	_plot_expand_btn.pressed.connect(_on_expand_plots)
	expand_row.add_child(_plot_expand_btn)


func _build_buildings_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	box.add_child(UIStyle.label("建築（每小時產出）", 26, UIStyle.TEXT_MUTED))

	# 不要在這裡再塞一層固定高度的 ScrollContainer：外層已經整頁捲動，
	# 內層固定 480px 只會把第 4、5 棟建築關在自己的小框裡看不到。
	_building_box = VBoxContainer.new()
	_building_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_building_box.add_theme_constant_override("separation", 10)
	box.add_child(_building_box)


# ---------------------------------------------------------------------------
# 生命週期
# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	if _selected_crop.is_empty() and _homestead != null:
		var crops: Array = _homestead.get("crops") as Array
		if not crops.is_empty():
			_selected_crop = str((crops[0] as Dictionary)["id"])
	_refresh()


func _connect_signals() -> void:
	if _homestead == null:
		return
	for sig in ["homestead_changed", "crops_changed", "buildings_changed", "level_changed"]:
		if _homestead.has_signal(sig):
			_homestead.connect(sig, _on_any_changed)


func _on_any_changed(_a: Variant = null, _b: Variant = null) -> void:
	_refresh()


func _process(_delta: float) -> void:
	_update_plot_timers()


# ---------------------------------------------------------------------------
# 更新
# ---------------------------------------------------------------------------

func _refresh() -> void:
	_refresh_status()
	_refresh_plots()
	_refresh_buildings()


func _refresh_status() -> void:
	if _homestead == null:
		return
	var lv := int(_homestead.call("get_level"))
	var plots := int(_homestead.call("get_plot_count"))
	_level_label.text = "農場 Lv.%d　·　農地 %d 格　·　累計收成 %d 次" % [
		lv, plots, int(_homestead.get("harvest_total"))
	]

	var pending: Dictionary = _homestead.call("get_pending_output") as Dictionary
	if pending.is_empty():
		_pending_label.text = "建築還沒有可收成的產出"
		_collect_btn.disabled = true
		UIStyle.apply_button_style(_collect_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	else:
		var parts: Array[String] = []
		for key: Variant in pending.keys():
			parts.append("%s +%d" % [resource_name(str(key)), int(pending[key])])
		_pending_label.text = "待收成：" + "　".join(parts)
		_collect_btn.disabled = false
		UIStyle.apply_button_style(_collect_btn, UIStyle.MINT, UIStyle.TEXT_DARK, true)


func _refresh_plots() -> void:
	if _plot_grid == null or _homestead == null:
		return

	for child in _plot_grid.get_children():
		_plot_grid.remove_child(child)
		child.queue_free()
	_plot_widgets.clear()

	var count := int(_homestead.call("get_plot_count"))
	for i in range(count):
		var cell := _build_plot_cell(i)
		_plot_grid.add_child(cell["root"])
		_plot_widgets.append(cell)

	_refresh_plot_expand()


## 擴地列：顯示目前農地格數與下一塊價格。
func _refresh_plot_expand() -> void:
	if _plot_info == null or _plot_expand_btn == null or _homestead == null:
		return
	var cur := int(_homestead.call("get_plot_count"))
	var max_plots := int(_homestead.get("plot_max"))
	_plot_info.text = "農地 %d / %d 格" % [cur, max_plots]

	var cost := int(_homestead.call("get_plot_upgrade_cost"))
	if cost < 0:
		_plot_expand_btn.text = "已滿"
		_plot_expand_btn.disabled = true
		UIStyle.apply_button_style(_plot_expand_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, false)
		return
	var affordable := _gm != null and bool(_gm.call("has_resources", {"heart_coins": cost}))
	_plot_expand_btn.text = "%d 心擴地" % cost
	_plot_expand_btn.disabled = not affordable
	UIStyle.apply_button_style(
		_plot_expand_btn,
		UIStyle.GOLD if affordable else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
		false
	)


func _on_expand_plots() -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("buy_plot") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法擴地")))
		return
	toast("農地擴充到 %d 格" % int(result.get("plots", 0)))
	_refresh()


func _build_plot_cell(index: int) -> Dictionary:
	var state := int(_homestead.call("get_plot_state", index))
	var plot: Dictionary = _homestead.call("get_plot", index) as Dictionary
	var crop_id := str(plot.get("crop_id", ""))

	var empty_state := int(_homestead.get("PLOT_EMPTY"))
	var crops_by_id: Dictionary = _homestead.get("crop_by_id") as Dictionary
	var crop: Dictionary = crops_by_id.get(crop_id, {}) as Dictionary
	var crop_name := str(crop.get("name", crop_id))

	# 整格就是一顆大按鈕：色塊同時包住作物名、時間與動作，
	# 不再分成「標題列 + 按鈕」兩塊（原本看起來像上下斷開的兩個元件）。
	var btn := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	btn.custom_minimum_size = Vector2(0, 150)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_on_plot_pressed.bind(index))

	if state == empty_state:
		btn.text = "空地\n播種"
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED)
	elif state == int(_homestead.get("PLOT_GROWING")):
		var rush_cost := int(_homestead.call("get_rush_cost", index))
		var secs := int(_homestead.call("seconds_to_ready", index))
		btn.text = "%s\n%s\n%d 心" % [crop_name, UIStyle.fmt_clock(float(secs)) if rush_cost > 0 else "生長中", rush_cost]
		UIStyle.apply_button_style(btn, UIStyle.GOLD, UIStyle.TEXT_DARK)
	else:
		btn.text = "%s\n收成" % crop_name
		UIStyle.apply_button_style(btn, UIStyle.MINT, UIStyle.TEXT_DARK)

	return {"root": btn, "title": null, "sub": null, "btn": btn, "index": index}


func _update_plot_timers() -> void:
	if _homestead == null or _plot_widgets.is_empty():
		return
	var empty_state := int(_homestead.get("PLOT_EMPTY"))
	for widget: Dictionary in _plot_widgets:
		var index := int(widget["index"])
		var btn: Button = widget["btn"]
		var state := int(_homestead.call("get_plot_state", index))
		if state == empty_state:
			continue
		var plot: Dictionary = _homestead.call("get_plot", index) as Dictionary
		var crop_id := str(plot.get("crop_id", ""))
		var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(crop_id, {}) as Dictionary
		var crop_name := str(crop.get("name", crop_id))
		if state == int(_homestead.get("PLOT_GROWING")):
			var rush_cost := int(_homestead.call("get_rush_cost", index))
			var secs := int(_homestead.call("seconds_to_ready", index))
			btn.text = "%s\n%s\n%d 心" % [
				crop_name, UIStyle.fmt_clock(float(secs)) if rush_cost > 0 else "生長中", rush_cost,
			]


func _refresh_buildings() -> void:
	if _building_box == null or _homestead == null:
		return

	for child in _building_box.get_children():
		child.queue_free()

	var list: Array = _homestead.get("buildings") as Array
	for b: Dictionary in list:
		_building_box.add_child(_build_building_row(b))


func _build_building_row(b: Dictionary) -> Control:
	var id := str(b["id"])
	var level := int(_homestead.call("get_building_level", id))
	var max_level := int(b["max_level"])
	var locked := int(_homestead.call("get_level")) < int(b["unlock_level"])

	var card := UIStyle.card_container(UIStyle.BG_DEEP, 14)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	row.add_child(info)

	var name_text := str(b["name"])
	if locked:
		name_text += "（Lv.%d 解鎖）" % int(b["unlock_level"])
	info.add_child(UIStyle.label(name_text, 24, UIStyle.TEXT_LIGHT if not locked else UIStyle.TEXT_MUTED))

	if level <= 0:
		info.add_child(UIStyle.label("尚未建造", 18, UIStyle.TEXT_MUTED))
	else:
		var per_hour: Dictionary = b["per_hour"] as Dictionary
		var parts: Array[String] = []
		for key: Variant in per_hour.keys():
			parts.append("%s %d/h" % [resource_name(str(key)), int(per_hour[key]) * level])
		# 市集這類建築是「加成型」：per_hour 為空但 sell_bonus_per_level > 0。
		var sell_bonus := float(b.get("sell_bonus_per_level", 0.0))
		if sell_bonus > 0.0:
			parts.append("賣價 +%d%%" % int(round(sell_bonus * float(level) * 100.0)))
		if parts.is_empty():
			parts.append("無被動產出")
		info.add_child(UIStyle.label("Lv.%d　%s" % [level, "　".join(parts)], 18, UIStyle.MINT))

	var btn := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 20)
	btn.custom_minimum_size = Vector2(180, 0)
	btn.pressed.connect(_on_building_pressed.bind(id))
	row.add_child(btn)

	if locked:
		btn.text = "未解鎖"
		btn.disabled = true
		UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	elif level >= max_level:
		btn.text = "已滿級"
		btn.disabled = true
		UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	else:
		var cost: Dictionary = _homestead.call("get_building_cost", id) as Dictionary
		var parts: Array[String] = []
		for key: Variant in cost.keys():
			parts.append("%s %d" % [resource_name(str(key)), int(cost[key])])
		btn.text = ("升級" if level > 0 else "建造") + "\n" + " ".join(parts)
		btn.disabled = false
		var can: Dictionary = _homestead.call("can_upgrade", id) as Dictionary
		var ok := bool(can.get("ok", false))
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if ok else UIStyle.BG_PANEL,
			UIStyle.TEXT_DARK if ok else UIStyle.TEXT_MUTED,
			true
		)

	return card


# ---------------------------------------------------------------------------
# 互動
# ---------------------------------------------------------------------------

func _on_collect_pressed() -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("collect_passive") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法收成")))
		return
	var gained: Dictionary = result.get("gained", {}) as Dictionary
	var parts: Array[String] = []
	for key: Variant in gained.keys():
		parts.append("%s +%d" % [resource_name(str(key)), int(gained[key])])
	toast("收成　" + "　".join(parts))


func _on_plot_pressed(index: int) -> void:
	if _homestead == null:
		return

	var state := int(_homestead.call("get_plot_state", index))

	if state == int(_homestead.get("PLOT_READY")):
		var result: Dictionary = _homestead.call("harvest", index) as Dictionary
		if not bool(result.get("ok", false)):
			toast(str(result.get("reason", "無法收成")))
			return
		var gained: Dictionary = result.get("gained", {}) as Dictionary
		var parts: Array[String] = []
		for key: Variant in gained.keys():
			parts.append("%s +%d" % [resource_name(str(key)), int(gained[key])])
		toast("收成　" + "　".join(parts))
		return

	if state == int(_homestead.get("PLOT_GROWING")):
		var rush: Dictionary = _homestead.call("rush_plot", index) as Dictionary
		if not bool(rush.get("ok", false)):
			toast(str(rush.get("reason", "無法加速")))
			return
		var spent := int(rush.get("spent", 0))
		toast("已加速成熟（%d 心）" % spent if spent > 0 else "已加速成熟")
		_refresh()
		return

	if state == int(_homestead.get("PLOT_EMPTY")):
		_open_crop_picker(index)


func _open_crop_picker(index: int) -> void:
	if _homestead == null:
		return
	var lv := int(_homestead.call("get_level"))
	var crops: Array = _homestead.get("crops") as Array

	# 用 toast 之外的簡單清單：直接種第一個可種的，並提示其他選項
	var available: Array[String] = []
	for c: Dictionary in crops:
		if lv < int(c["unlock_level"]):
			continue
		var check: Dictionary = _homestead.call("can_plant", index, str(c["id"])) as Dictionary
		available.append("%s%s" % [str(c["name"]), "" if bool(check.get("ok", false)) else "（資源不足）"])

	if available.is_empty():
		toast("目前沒有可種的作物")
		return

	# 依序嘗試：先種玩家選定的，再依序找可種的
	var order: Array[String] = []
	if not _selected_crop.is_empty():
		order.append(_selected_crop)
	for c: Dictionary in crops:
		var cid := str(c["id"])
		if cid != _selected_crop:
			order.append(cid)

	for cid: String in order:
		var check: Dictionary = _homestead.call("can_plant", index, cid) as Dictionary
		if not bool(check.get("ok", false)):
			continue
		var result: Dictionary = _homestead.call("plant", index, cid) as Dictionary
		if bool(result.get("ok", false)):
			var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(cid, {}) as Dictionary
			toast("種下 %s，%d 分鐘後成熟" % [str(crop.get("name", cid)), int(crop.get("grow_minutes", 0))])
			return

	toast("種子資源不足")


func _on_building_pressed(building_id: String) -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("upgrade_building", building_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法升級")))
		return
	var b: Dictionary = (_homestead.get("building_by_id") as Dictionary).get(building_id, {}) as Dictionary
	toast("%s 升到 Lv.%d" % [str(b.get("name", building_id)), int(result.get("level", 0))])
