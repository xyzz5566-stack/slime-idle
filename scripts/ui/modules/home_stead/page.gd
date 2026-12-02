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

var _plot_grid: GridContainer = null
var _plot_info: Label = null
var _plot_widgets: Array[Dictionary] = []   ## {root, title, sub, btn}

var _selected_crop: String = ""


func _build_body() -> void:
	_homestead = get_node_or_null("/root/HomesteadSystem")

	build_header()

	_build_status_card()
	_build_plots_card()
	# 建築升級搬到「掛機」子分頁：玩法頁只留需要手動操作的農地，
	# 同一份升級清單在兩個分頁各畫一次，玩家會不知道哪個才是最新的。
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

	_plot_info = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_plot_info)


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

	# 沒買的地也畫出來（灰框、不可點）：只看得到 3 格時玩家不會知道
	# 「上限是 9 格、擴地是往哪長」，補上佔位格才看得出 3×3 的目標。
	var max_plots := int(_homestead.get("plot_max"))
	for i in range(count, max_plots):
		_plot_grid.add_child(_build_locked_plot_cell(i))

	_refresh_plot_expand()


## 尚未開墾的農地格子：直接寫出開墾價，點一下就能買。
##
## 原本是「未開墾 + 第 X 格」的灰格子 + 下面一顆共用的「擴地」鈕。
## 但玩家看著第 7 格時，心裡問的是「這格多少錢」，不是「第幾格」；
## 而且擴地鈕永遠只買得到下一格，看不出哪格對應哪個價格。
## 所以改成每格自己帶價錢、自己可點。
func _build_locked_plot_cell(index: int) -> Control:
	# Panel + Button 疊在同一個容器：Panel 負責底色（禁用 Button 的灰底
	# 會蓋掉自訂色），Button 透明蓋在上面負責點擊。
	var box := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	box.custom_minimum_size = Vector2(0, 150)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var cost := int(_homestead.call("get_plot_upgrade_cost"))
	var next_index := int(_homestead.call("get_plot_count"))
	var is_next := index == next_index
	var affordable := is_next and cost >= 0 and gm() != null \
		and bool(gm().call("has_resources", {"heart_coins": cost}))

	var label := UIStyle.label("", 22, UIStyle.LOCKED)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(label)

	if is_next and cost >= 0:
		# 買得起才標金色；買不起也照樣可點，點了直接說「還差多少」，
		# 比做成死格子好——玩家會一直戳它，沒反應會以為壞了。
		label.text = "未開墾\n消耗 %d 愛心幣" % cost
		if affordable:
			label.add_theme_color_override("font_color", UIStyle.GOLD)
		var btn := Button.new()
		btn.flat = true
		btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		btn.pressed.connect(_on_expand_plots)
		box.add_child(btn)
	else:
		# 後面的格子還沒輪到，價格還不確定（每格不同），只寫「未開墾」。
		label.text = "未開墾"
	return box


## 擴地列：只顯示目前農地格數（價格已經寫在每一格上）。
func _refresh_plot_expand() -> void:
	if _plot_info == null or _homestead == null:
		return
	var cur := int(_homestead.call("get_plot_count"))
	var max_plots := int(_homestead.get("plot_max"))
	if cur >= max_plots:
		_plot_info.text = "農地 %d / %d 格（已全開）" % [cur, max_plots]
		return
	var cost := int(_homestead.call("get_plot_upgrade_cost"))
	_plot_info.text = "農地 %d / %d 格　·　點「未開墾」格子開墾（下一格 %d 愛心幣）" % [
		cur, max_plots, cost
	]


## 開墾下一塊農地。愛心幣要先過二次確認——這是本作最貴的單筆支出之一。
func _on_expand_plots() -> void:
	if _homestead == null:
		return
	var cost := int(_homestead.call("get_plot_upgrade_cost"))
	if cost < 0:
		toast("農地已經全開了")
		return
	if gm() == null:
		return
	if not bool(gm().call("has_resources", {"heart_coins": cost})):
		var have := int((gm().get("inventory") as Dictionary).get("heart_coins", 0))
		toast("愛心幣不足：需要 %d，目前 %d" % [cost, have])
		return
	var next_index := int(_homestead.call("get_plot_count")) + 1
	confirm_hearts(
		"開墾農地",
		["第 %d 格農地" % next_index, "開墾後可種植作物，永久保留。"],
		cost,
		_do_expand_plots
	)


func _do_expand_plots() -> void:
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

	# 一眼乾淨：空地就寫「空地」，其餘只寫作物名 + 倒數，加速價格點開才看。
	if state == empty_state:
		btn.text = "空地\n播種"
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED)
	elif state == int(_homestead.get("PLOT_GROWING")):
		var secs := int(_homestead.call("seconds_to_ready", index))
		btn.text = "%s\n%s" % [crop_name, UIStyle.fmt_clock(float(secs))]
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT)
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
			var secs := int(_homestead.call("seconds_to_ready", index))
			btn.text = "%s\n%s" % [crop_name, UIStyle.fmt_clock(float(secs))]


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
	# 格子只顯示狀態；材料、成本、加速價全部在彈窗裡，畫面才乾淨。
	var modal := FarmPlotModal.new()
	modal.setup(_homestead, index)
	modal.closed.connect(_refresh)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
