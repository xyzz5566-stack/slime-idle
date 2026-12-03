extends UIPage

## 飄字（獨立檔案，用 preload 不依賴 class_name 匯入順序）。
const FloatTextScript = preload("res://scripts/ui/shared/FloatText.gd")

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
var _crop_buttons: Dictionary = {}      ## crop_id -> Button
var _plant_all_btn: Button = null
var _seed_shop_box: VBoxContainer = null
var _seed_rows: Array[Dictionary] = []


func _build_body() -> void:
	_homestead = get_node_or_null("/root/HomesteadSystem")

	build_header()

	_build_status_card()
	_build_fever_bar()
	_build_plots_card()
	_build_seed_shop_card()
	# 建築升級搬到「掛機」子分頁：玩法頁只留需要手動操作的農地，
	# 同一份升級清單在兩個分頁各畫一次，玩家會不知道哪個才是最新的。
	enable_scroll()


## 黃金時間能量條：播種／收成／澆水累計，滿了整片田加速。
func _build_fever_bar() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	content().add_child(card)
	var bar: Control = load("res://scripts/ui/shared/FeverBar.gd").new()
	bar.call("setup", "homestead")
	card.add_child(bar)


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
	# 測試套件可能沒掛 HomesteadSystem：沒有系統就整張卡跳過，
	# 不要讓 _homestead.get() 在空值上爆錯（會把後面整頁建構拖垮）。
	if _homestead == null:
		return

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	# 種子列：直接點選「這次要種哪一種」，右側一鍵種滿。
	# 原本只能點空格 → 彈窗選作物，一鍵種滿就沒有「已選作物」可依據。
	# 八種作物塞一列會爆版（實測第 5 種之後被切掉、還壓到右側圓形鍵）。
	# 改成 4 欄網格，兩列剛好，每顆仍夠大好按。
	var pick_row := GridContainer.new()
	pick_row.columns = 4
	pick_row.add_theme_constant_override("h_separation", 8)
	pick_row.add_theme_constant_override("v_separation", 8)
	box.add_child(pick_row)
	for c: Variant in (_homestead.get("crops") as Array):
		var crop: Dictionary = c as Dictionary
		var cid := str(crop.get("id", ""))
		var chip := UIStyle.button(str(crop.get("name", cid)), UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.custom_minimum_size = Vector2(0, 66)
		chip.pressed.connect(func() -> void: _select_crop(cid))
		pick_row.add_child(chip)
		_crop_buttons[cid] = chip

	var seed_status := UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	seed_status.name = "SeedStatus"
	box.add_child(seed_status)

	_plant_all_btn = UIStyle.button("一鍵種滿", UIStyle.MINT, UIStyle.TEXT_DARK, 28)
	_plant_all_btn.custom_minimum_size = Vector2(0, 82)
	_plant_all_btn.pressed.connect(_on_plant_all)
	box.add_child(_plant_all_btn)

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
	_refresh_seed_row()
	_refresh_plots()
	_refresh_seed_shop()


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
	var output_text := str(_homestead.call("get_crop_output_text", crop_id)) if not crop_id.is_empty() else ""

	# 整格就是一顆大按鈕：色塊同時包住作物名、時間與動作，
	# 不再分成「標題列 + 按鈕」兩塊（原本看起來像上下斷開的兩個元件）。
	var btn := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	btn.custom_minimum_size = Vector2(0, 150)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_on_plot_pressed.bind(index))

	# 一眼乾淨：空地就寫「空地」，其餘只寫作物名 + 倒數，加速價格點開才看。
	if state == empty_state:
		var sel := str((crops_by_id.get(_selected_crop, {}) as Dictionary).get("name", ""))
		btn.text = "空地\n種「%s」" % sel if not sel.is_empty() else "空地\n播種"
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED)
	elif state == int(_homestead.get("PLOT_GROWING")):
		var secs := int(_homestead.call("seconds_to_ready", index))
		btn.text = "%s %s\n%s" % [crop_name, output_text, UIStyle.fmt_clock(float(secs))]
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


func _select_crop(crop_id: String) -> void:
	_selected_crop = crop_id
	_refresh_seed_row()


## 種子列狀態：選中的作物亮薄荷色，其餘暗色；下方寫種子庫存與收成量。
func _refresh_seed_row() -> void:
	if _homestead == null:
		return
	var inv: Dictionary = {}
	if gm() != null:
		inv = gm().get("inventory") as Dictionary
	for cid: Variant in _crop_buttons.keys():
		var btn: Button = _crop_buttons[cid]
		var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(str(cid), {}) as Dictionary
		var unlocked := int(_homestead.call("get_level")) >= int(crop.get("unlock_level", 1))
		var active := str(cid) == _selected_crop
		if not unlocked:
			btn.text = "🔒%s" % str(crop.get("name", cid))
			UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
			continue
		btn.text = str(crop.get("name", cid))
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if active else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT,
			true
		)

	var status := content().find_child("SeedStatus", true, false) as Label
	if status != null and not _selected_crop.is_empty():
		var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(_selected_crop, {}) as Dictionary
		var seeds := int(inv.get(str(crop.get("seed_id", "")), 0))
		status.text = "已選「%s」　·　種子 %d 個　·　收成 %s" % [
			str(crop.get("name", "")), seeds,
			str(_homestead.call("get_crop_output_text", _selected_crop)),
		]


func _on_plant_all() -> void:
	if _homestead == null or _selected_crop.is_empty():
		toast("先選一種作物")
		return
	var result: Dictionary = _homestead.call("plant_all", _selected_crop) as Dictionary
	var planted := int(result.get("planted", 0))
	if planted <= 0:
		toast(str(result.get("reason", "沒有空地或資源不足")))
		_refresh()
		return
	toast("種下 %d 格「%s」" % [planted, str(result.get("crop", ""))])
	_refresh()


# ---------------------------------------------------------------------------
# 種子商店
# ---------------------------------------------------------------------------

## 農地網格下方的種子商店：金幣直購 + 3 個低階換 1 個高階。
func _build_seed_shop_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_DEEP, 16)
	content().add_child(card)
	if _homestead == null:
		return

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	box.add_child(UIStyle.label("種子商店", 28, UIStyle.MINT))

	var hint := UIStyle.label(
		"金幣直購補充種子；也可以把 %d 個低階種子換成 1 個下一階。" % int(_homestead.get("seed_exchange_in")),
		22, UIStyle.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	_seed_shop_box = VBoxContainer.new()
	_seed_shop_box.add_theme_constant_override("separation", 6)
	box.add_child(_seed_shop_box)


func _refresh_seed_shop() -> void:
	if _seed_shop_box == null or _homestead == null:
		return
	for child in _seed_shop_box.get_children():
		_seed_shop_box.remove_child(child)
		child.queue_free()

	var inv: Dictionary = {}
	if gm() != null:
		inv = gm().get("inventory") as Dictionary
	var level := int(_homestead.call("get_level"))
	for c: Variant in (_homestead.get("crops") as Array):
		var crop: Dictionary = c as Dictionary
		var cid := str(crop.get("id", ""))
		var unlocked := level >= int(crop.get("unlock_level", 1))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var name_label := UIStyle.label(
			"%s%s" % [str(crop.get("name", cid)), "" if unlocked else "（Lv.%d）" % int(crop.get("unlock_level", 1))],
			22, UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED)
		name_label.custom_minimum_size = Vector2(200, 0)
		row.add_child(name_label)

		var stock := UIStyle.label("×%d" % int(inv.get(str(crop.get("seed_id", "")), 0)), 22, UIStyle.GOLD)
		stock.custom_minimum_size = Vector2(70, 0)
		row.add_child(stock)

		var price := int(_homestead.call("get_seed_gold_price", cid))
		var buy := UIStyle.button(
			"買 %d" % price if price > 0 else "—",
			UIStyle.BG_PANEL_HI if unlocked else UIStyle.LOCKED,
			UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED, 22)
		buy.custom_minimum_size = Vector2(150, 64)
		buy.disabled = not unlocked
		buy.pressed.connect(_on_buy_seed.bind(cid))
		row.add_child(buy)

		var next_id := str(_homestead.call("get_next_crop_id", cid))
		if not next_id.is_empty():
			var need := int(_homestead.get("seed_exchange_in"))
			var from_seed := str(crop.get("seed_id", ""))
			var enough := int(inv.get(from_seed, 0)) >= need
			var ex := UIStyle.button("換上階", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
			ex.custom_minimum_size = Vector2(150, 64)
			if not enough:
				UIStyle.apply_button_style(ex, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
				ex.disabled = false   # 點了會 toast 說還差多少
			ex.pressed.connect(_on_exchange_seed.bind(cid))
			row.add_child(ex)

		_seed_shop_box.add_child(row)


func _on_buy_seed(crop_id: String) -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("buy_seed", crop_id, 1) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法購買")))
		return
	toast("買到 1 個種子（%d 金幣）" % int(result.get("paid", 0)))
	_refresh()


func _on_exchange_seed(crop_id: String) -> void:
	if _homestead == null:
		return
	var result: Dictionary = _homestead.call("exchange_seeds", crop_id) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法兌換")))
		return
	var to_id := str(result.get("to", ""))
	var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(to_id, {}) as Dictionary
	toast("換到「%s」種子 ×%d" % [str(crop.get("name", to_id)), int(_homestead.get("seed_exchange_out"))])
	_refresh()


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

	# 可收成 → 直接收，不跳任何彈窗；在格子上方飄「+3 南瓜」。
	if state == int(_homestead.get("PLOT_READY")):
		var result: Dictionary = _homestead.call("harvest", index) as Dictionary
		if not bool(result.get("ok", false)):
			toast(str(result.get("reason", "無法收成")))
			return
		var crop: Dictionary = result.get("crop", {}) as Dictionary
		var gained: Dictionary = result.get("gained", {}) as Dictionary
		var spare := 0
		for key: Variant in gained.keys():
			var amount := int(gained[key])
			if amount <= 0:
				continue
			# 農作薄荷、稀有伴生金色：一眼分辨「正常收成」與「噴到稀有物」。
			var color := UIStyle.MINT_DARK if str(key) == "crops" else UIStyle.GOLD
			_float_on(index, "+%d %s" % [amount, resource_name(str(key))], color, 30, spare)
			spare += 1
		if gained.is_empty():
			_float_on(index, "收成", UIStyle.MINT, 26, 0)
		_refresh()
		return

	# 空地 → 直接種「目前已選作物」；沒選或資源不足才開彈窗選。
	if state == int(_homestead.get("PLOT_EMPTY")) and not _selected_crop.is_empty():
		var check: Dictionary = _homestead.call("can_plant", index, _selected_crop) as Dictionary
		if bool(check.get("ok", false)):
			var planted: Dictionary = _homestead.call("plant", index, _selected_crop) as Dictionary
			if bool(planted.get("ok", false)):
				var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(_selected_crop, {}) as Dictionary
				_float_on(index, "種下 %s" % str(crop.get("name", "")), UIStyle.MINT, 24, 0)
				_refresh()
				return

	# 其餘（生長中／想換作物）才開彈窗：加速、看成本都在裡面。
	var modal := FarmPlotModal.new()
	modal.setup(_homestead, index)
	modal.closed.connect(_refresh)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)


## 在第 index 格的上方飄字（stack 讓一次收多種資源不會疊在一起）。
func _float_on(index: int, text: String, color: Color, size: int = 26, stack: int = 0) -> void:
	var btn: Button = null
	for widget: Dictionary in _plot_widgets:
		if int(widget.get("index", -1)) == index:
			btn = widget.get("btn") as Button
			break
	if btn == null:
		return
	var host := content()
	var local := host.get_global_transform().affine_inverse() * (btn.get_global_transform().origin + btn.size * 0.5)
	FloatTextScript.spawn(host, local + Vector2(0, -float(stack) * 34.0), text, color, size)
