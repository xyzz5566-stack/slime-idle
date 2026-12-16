extends UIPage

const PageHelpModalScript := preload("res://scripts/ui/modals/PageHelpModal.gd")

## 飄字（獨立檔案，用 preload 不依賴 class_name 匯入順序）。
const SeedShopModalScript = preload("res://scripts/ui/modals/SeedShopModal.gd")
const ConfirmModalScript = preload("res://scripts/ui/modals/ConfirmModal.gd")

## ============================================================================
## home_stead/page.gd — 農莊頁（原「家園」）
##
## 兩區：建築（被動產出、升級）與農地（種植、收成、金幣／愛心幣擴地、變異研究社）。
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
var _seed_btn: Button = null
var _seed_info_row: Control = null
var _seed_info_label: Label = null
var _seed_info_visible: bool = false
var _crop_buttons: Dictionary = {}      ## crop_id -> Button
var _plant_all_btn: Button = null
var _harvest_all_btn: Button = null
var _mutation_lab_label: Label = null
var _mutation_lab_btn: Button = null


func _build_body() -> void:
	_homestead = get_node_or_null("/root/HomesteadSystem")

	build_header()

	_build_status_card()
	_build_fever_bar()
	_build_plots_card()
	# 建築升級搬到「掛機」子分頁：玩法頁只留需要手動操作的農地，
	# 同一份升級清單在兩個分頁各畫一次，玩家會不知道哪個才是最新的。
	enable_scroll()
	# 農莊頁：按住卡片／標籤／空白處都能上下拖曳捲頁。
	enable_blank_drag_scroll()
	_soften_mouse(content())


## 標題列右側的圓形「種子商店」鍵。
## 種子商店原本是農莊下半部一長串列表，把農田擠出畫面外；
## 收成圓形鍵之後，主畫面只剩農地，玩家一眼看得到自己的田。
## 標題列右側的圓形「種子」鍵：直接寫出目前選中作物的種子庫存。
## 兩段式互動（owner 指定）：
##   第一次點 → 切換下方資訊列（成熟時間／產量）
##   資訊列已開時，再點 0 庫存的種子鍵 → 開商店並定位到該作物
##   任何時候都能按資訊列右側「購買」進商店。
func make_header_action() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var help := UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	help.custom_minimum_size = Vector2(56, 56)
	help.pressed.connect(func() -> void:
		var modal: Control = PageHelpModalScript.new()
		modal.setup("homestead", "農莊", [
			"點農地選作物，再按種植。",
			"成熟後點農地收成，會自動補種。",
			"種子不足時點「種子」鍵購買。",
		])
		var root := get_node_or_null("/root/UIRoot")
		if root != null and root.has_method("show_modal"):
			root.call("show_modal", modal)
	)
	row.add_child(help)
	_seed_btn = UIStyle.button("種子", UIStyle.ACTION_ON, UIStyle.TEXT_DARK, 20)
	_seed_btn.custom_minimum_size = Vector2(108, 108)
	_seed_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_seed_btn.pressed.connect(_on_seed_btn_pressed)
	_refresh_seed_btn()
	row.add_child(_seed_btn)
	return row


## 庫存 > 0 亮薄荷、0 庫存轉深灰（圓形鍵自己上色，不走 apply_button_style）。
func _refresh_seed_btn() -> void:
	if _seed_btn == null or _homestead == null:
		return
	var stock := _seed_stock()
	var bg := UIStyle.ACTION_ON if stock > 0 else UIStyle.ACTION_OFF
	var fg := UIStyle.TEXT_DARK if stock > 0 else UIStyle.TEXT_MUTED
	_seed_btn.text = "種子\n×%d" % stock
	_seed_btn.add_theme_color_override("font_color", fg)
	_seed_btn.add_theme_color_override("font_hover_color", fg)
	_seed_btn.add_theme_color_override("font_pressed_color", fg)
	_seed_btn.add_theme_color_override("font_disabled_color", fg)
	_seed_btn.add_theme_stylebox_override("normal", UIStyle.panel(bg, 54))
	_seed_btn.add_theme_stylebox_override("hover", UIStyle.panel(bg.lightened(0.1), 54))
	_seed_btn.add_theme_stylebox_override("pressed", UIStyle.panel(bg.darkened(0.15), 54))


## 目前選中作物的種子庫存（沒有選作物時回 0）。
func _seed_stock(crop_id: String = "") -> int:
	if _homestead == null:
		return 0
	var cid := crop_id if not crop_id.is_empty() else _selected_crop
	if cid.is_empty():
		return 0
	var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(cid, {}) as Dictionary
	var inv: Dictionary = {}
	if gm() != null:
		inv = gm().get("inventory") as Dictionary
	return int(inv.get(str(crop.get("seed_id", "")), 0))


func _on_seed_btn_pressed() -> void:
	if not _seed_info_visible:
		_set_seed_info_visible(true)
		return
	# 資訊列已開：0 庫存才進商店（有庫存時玩家多半只是想看一下）。
	if _seed_stock() <= 0:
		_open_seed_modal("shop")


## 種子商店要放標題列最右（不是緊貼標題）：owner 指定「右上角圓形鍵」。
func header_action_at_right() -> bool:
	return true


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

	_collect_btn = UIStyle.button("收成", UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, 24)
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

	# 種子資訊列（第一次點右上種子鍵才展開）：成熟時間、產量與右側「購買」。
	_seed_info_row = _build_seed_info_row()
	_seed_info_row.visible = _seed_info_visible
	box.add_child(_seed_info_row)

	# 農莊工具列：一鍵種滿／一鍵收成並列，兩顆寬高完全一致、文字不裁切。
	var tool_row := HBoxContainer.new()
	tool_row.add_theme_constant_override("separation", 12)
	box.add_child(tool_row)

	_plant_all_btn = UIStyle.button("一鍵種滿", UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, 26)
	_plant_all_btn.custom_minimum_size = Vector2(148, 52)
	_plant_all_btn.clip_text = false
	_plant_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plant_all_btn.pressed.connect(_on_plant_all)
	tool_row.add_child(_plant_all_btn)

	_harvest_all_btn = UIStyle.button("一鍵收成", UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, 26)
	_harvest_all_btn.custom_minimum_size = Vector2(148, 52)
	_harvest_all_btn.clip_text = false
	_harvest_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_harvest_all_btn.pressed.connect(_on_harvest_all)
	tool_row.add_child(_harvest_all_btn)

	box.add_child(UIStyle.label("農地", 26, UIStyle.TEXT_MUTED))

	# 農地一多就放不下一排 → 改成自動換行的格狀排列。
	_plot_grid = GridContainer.new()
	# 盤面 3x3（前 9 格）→ 4x4（第 10 格起），欄數跟著 HomesteadSystem 的格網走。
	_plot_grid.columns = 3
	_plot_grid.add_theme_constant_override("h_separation", 8)
	_plot_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_plot_grid)

	_plot_info = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_plot_info)

	_build_mutation_lab(box)


## 變異研究社：愛心幣升級，每級 +1.2%，滿 15 級 +18%（總變異上限 40%）。
func _build_mutation_lab(parent_box: VBoxContainer) -> void:
	if _homestead == null or not _homestead.has_method("get_mutation_lab_level"):
		return
	var panel := UIStyle.card_container(UIStyle.BG_DEEP, 10)
	parent_box.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	_mutation_lab_label = UIStyle.label("", 22, UIStyle.TEXT_LIGHT)
	_mutation_lab_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_mutation_lab_label)

	_mutation_lab_btn = UIStyle.button("升級", UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, 22)
	_mutation_lab_btn.custom_minimum_size = Vector2(150, 52)
	_mutation_lab_btn.pressed.connect(_on_mutation_lab_pressed)
	row.add_child(_mutation_lab_btn)


func _refresh_mutation_lab() -> void:
	if _homestead == null or _mutation_lab_label == null:
		return
	var level := int(_homestead.call("get_mutation_lab_level"))
	# 常數不是屬性，get() 讀不到；上限固定 15 級（與 HomesteadSystem 一致）。
	var max_level := 15
	var bonus := float(_homestead.call("get_mutation_lab_bonus")) * 100.0
	var cost := int(_homestead.call("get_mutation_lab_upgrade_cost"))
	var cost_text := "已滿級" if cost < 0 else "%d 愛心幣" % cost
	_mutation_lab_label.text = "變異研究社 %d/%d　+%.1f%%　·　%s" % [level, max_level, bonus, cost_text]
	var can_up := cost >= 0 and gm() != null and bool(gm().call("has_resources", {"heart_coins": cost}))
	_mutation_lab_btn.disabled = cost < 0
	if can_up:
		UIStyle.apply_button_style(_mutation_lab_btn, UIStyle.GOLD, UIStyle.TEXT_DARK, true)
	else:
		UIStyle.apply_button_style(_mutation_lab_btn, UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, true)


func _on_mutation_lab_pressed() -> void:
	if _homestead == null:
		return
	var cost := int(_homestead.call("get_mutation_lab_upgrade_cost"))
	if cost < 0:
		toast("變異研究社已滿級")
		return
	var level := int(_homestead.call("get_mutation_lab_level"))
	confirm_hearts(
		"升級變異研究社",
		["等級 %d → %d" % [level, level + 1],
		 "每級 +1.2% 變異率（滿 15 級 +18%）"],
		cost,
		_do_upgrade_mutation_lab
	)


func _do_upgrade_mutation_lab() -> void:
	var result: Dictionary = _homestead.call("upgrade_mutation_lab") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "升級失敗")))
		return
	toast("變異研究社 Lv.%d（+%.1f%%）" % [int(result.get("level", 0)), float(result.get("bonus", 0.0)) * 100.0])
	_refresh()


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
	_refresh_action_buttons()
	_refresh_mutation_lab()


## 一鍵種滿：有空地＋種子足夠才亮亮色塊，否則維持深灰（冷卻／不可按）。
func _refresh_action_buttons() -> void:
	if _homestead == null:
		return
	var can_plant := false
	var can_harvest := false
	if not _selected_crop.is_empty() and _seed_stock() > 0:
		for i in range(int(_homestead.call("get_plot_count"))):
			if int(_homestead.call("get_plot_state", i)) == int(_homestead.get("PLOT_EMPTY")):
				can_plant = true
				break
	var ready_state := int(_homestead.get("PLOT_READY"))
	for i in range(int(_homestead.call("get_plot_count"))):
		if int(_homestead.call("get_plot_state", i)) == ready_state:
			can_harvest = true
			break
	if _plant_all_btn != null:
		_plant_all_btn.disabled = not can_plant
		if can_plant:
			UIStyle.apply_button_style(_plant_all_btn, UIStyle.ACTION_ON, UIStyle.TEXT_DARK, true)
		else:
			UIStyle.apply_button_style(_plant_all_btn, UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, true)
	if _harvest_all_btn != null:
		_harvest_all_btn.disabled = not can_harvest
		if can_harvest:
			UIStyle.apply_button_style(_harvest_all_btn, UIStyle.GOLD, UIStyle.TEXT_DARK, true)
		else:
			UIStyle.apply_button_style(_harvest_all_btn, UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, true)


## 農地四態高對比色塊（深藍背景上仍看得清楚每一格狀態）。
func _plot_state_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _apply_plot_state_style(btn: Button, bg: Color, border: Color, fg: Color) -> void:
	btn.add_theme_stylebox_override("normal", _plot_state_style(bg, border))
	btn.add_theme_stylebox_override("hover", _plot_state_style(bg.lightened(0.08), border))
	btn.add_theme_stylebox_override("pressed", _plot_state_style(bg.darkened(0.12), border))
	btn.add_theme_stylebox_override("disabled", _plot_state_style(bg, border))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]:
		btn.add_theme_color_override(key, fg)


## 種子資訊列：左邊寫成熟時間與產量，右側一顆「購買」直達種子商店。
func _build_seed_info_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	_seed_info_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_seed_info_label.name = "SeedStatus"
	_seed_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_seed_info_label)

	var buy := UIStyle.button("購買", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	buy.custom_minimum_size = Vector2(130, 68)
	buy.pressed.connect(func() -> void: _open_seed_modal("shop"))
	row.add_child(buy)
	return row


## 展開／收起種子資訊列（點種子鍵的第一段）。
func _set_seed_info_visible(on: bool) -> void:
	_seed_info_visible = on
	if _seed_info_row != null:
		_seed_info_row.visible = on
	if on:
		_refresh_seed_row()


func _refresh_status() -> void:
	if _homestead == null:
		return
	var lv := int(_homestead.call("get_level"))
	var plots := int(_homestead.call("get_plot_count"))
	_level_label.text = "農莊 Lv.%d　·　農地 %d 格　·　累計收成 %d 次" % [
		lv, plots, int(_homestead.get("harvest_total"))
	]

	var pending: Dictionary = _homestead.call("get_pending_output") as Dictionary
	if pending.is_empty():
		_pending_label.text = "建築還沒有可收成的產出"
		_collect_btn.disabled = true
		UIStyle.apply_button_style(_collect_btn, UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, true)
	else:
		var parts: Array[String] = []
		for key: Variant in pending.keys():
			parts.append("%s +%d" % [resource_name(str(key)), int(pending[key])])
		_pending_label.text = "待收成：" + "　".join(parts)
		_collect_btn.disabled = false
		UIStyle.apply_button_style(_collect_btn, UIStyle.ACTION_ON, UIStyle.TEXT_DARK, true)


func _refresh_plots() -> void:
	if _plot_grid == null or _homestead == null:
		return

	for child in _plot_grid.get_children():
		_plot_grid.remove_child(child)
		child.queue_free()
	_plot_widgets.clear()

	if _homestead.has_method("get_grid_dimension"):
		_plot_grid.columns = int(_homestead.call("get_grid_dimension"))

	var count := int(_homestead.call("get_plot_count"))
	for i in range(count):
		var cell := _build_plot_cell(i)
		_plot_grid.add_child(cell["root"])
		_plot_widgets.append(cell)

	# 沒買的地也畫出來（灰框、不可點）：只看得到 3 格時玩家不會知道
	# 「上限是 16 格、擴地是往哪長」，補上佔位格才看得出 3x3 → 4x4 的目標。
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
	# 每一格自己帶價格：前 9 格吃金幣，第 10 格起吃愛心幣。
	var slot: Dictionary = _homestead.call("get_slot_unlock_info", index) as Dictionary
	var currency := str(slot.get("currency", "free"))

	# 未解鎖底框分兩區，玩家一眼看出「過了這裡就開始吃愛心幣」：
	# 金幣區低透明度暖黃、愛心幣區低透明度玫瑰紅。已購買的格子走 _build_plot_cell，
	# 維持正常農田底色，不受影響。
	var locked_sb := StyleBoxFlat.new()
	if currency == "heart_coins":
		locked_sb.bg_color = Color(0.86, 0.32, 0.42, 0.14)
		locked_sb.border_color = Color(0.94, 0.45, 0.56, 0.55)
	else:
		locked_sb.bg_color = Color(0.94, 0.72, 0.32, 0.13)
		locked_sb.border_color = Color(0.98, 0.80, 0.40, 0.50)
	locked_sb.set_border_width_all(3)
	locked_sb.set_corner_radius_all(12)
	box.add_theme_stylebox_override("panel", locked_sb)
	var cost := int(slot.get("cost", -1))
	var next_index := int(_homestead.call("get_plot_count"))
	var is_next := index == next_index
	var affordable := is_next and cost >= 0 and gm() != null \
		and bool(gm().call("has_resources", _resource_cost(currency, cost)))

	var label := UIStyle.label("", 22, UIStyle.LOCKED)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(label)

	if is_next and cost >= 0:
		# 買得起才標金色；買不起也照樣可點，點了直接說「還差多少」，
		# 比做成死格子好——玩家會一直戳它，沒反應會以為壞了。
		var price_label := "愛心幣" if currency == "heart_coins" else "金幣"
		label.text = "未開墾\n消耗 %d %s" % [cost, price_label]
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
	var info: Dictionary = _homestead.call("get_next_plot_unlock") as Dictionary
	var cost := int(info.get("cost", -1))
	var price_label := "愛心幣" if str(info.get("currency", "")) == "heart_coins" else "金幣"
	_plot_info.text = "農地 %d / %d 格　·　點「未開墾」格子開墾（下一格 %d %s）" % [
		cur, max_plots, cost, price_label
	]


## 開墾下一塊農地。愛心幣要先過二次確認——這是本作最貴的單筆支出之一。
## 資源價格字典（currency 是變數，避免把變數當字面 key 寫死）。
func _resource_cost(currency: String, cost: int) -> Dictionary:
	var out: Dictionary = {}
	out[currency] = cost
	return out


func _on_expand_plots() -> void:
	if _homestead == null:
		return
	var info: Dictionary = _homestead.call("get_next_plot_unlock") as Dictionary
	var cost := int(info.get("cost", -1))
	var currency := str(info.get("currency", "gold"))
	if cost < 0:
		toast("農地已經全開了")
		return
	if gm() == null:
		return
	if not bool(gm().call("has_resources", _resource_cost(currency, cost))):
		var have := int((gm().get("inventory") as Dictionary).get(currency, 0))
		var label := "愛心幣" if currency == "heart_coins" else "金幣"
		toast("%s不足：需要 %d，目前 %d" % [label, cost, have])
		return
	var next_index := int(_homestead.call("get_plot_count")) + 1
	# 金幣擴地是日常支出，直接買；愛心幣才走二次確認。
	if currency != "heart_coins":
		_do_expand_plots()
		return
	# 第 9 格 → 第 10 格是金幣轉愛心幣的分界，提示要講清楚。
	var lines := ["第 %d 格農地" % next_index, "開墾後可種植作物，永久保留。"]
	if bool(info.get("is_first_heart", false)):
		lines.append("此格起改以愛心幣開墾，金幣不再適用。")
	confirm_hearts("開墾農地", lines, cost, _do_expand_plots)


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
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 4)

	var btn := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	btn.custom_minimum_size = Vector2(0, 132)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_on_plot_pressed.bind(index))
	root.add_child(btn)

	# 一眼乾淨：空地就寫「空地」，其餘只寫作物名 + 倒數，加速價格點開才看。
	if state == empty_state:
		var sel := str((crops_by_id.get(_selected_crop, {}) as Dictionary).get("name", ""))
		btn.text = "空地\n種「%s」" % sel if not sel.is_empty() else "空地\n播種"
		_apply_plot_state_style(btn, Color("#173B30"), Color("#34D399"), Color("#A7F3D0"))
	elif state == int(_homestead.get("PLOT_GROWING")):
		var secs := int(_homestead.call("seconds_to_ready", index))
		btn.text = "%s %s\n%s\n%s" % [
			crop_name, output_text, UIStyle.fmt_clock(float(secs)), _adjacency_line(index)
		]
		_apply_plot_state_style(btn, Color("#3D2A10"), Color("#FBBF24"), Color("#FDE68A"))
	else:
		btn.text = "%s\n收成\n%s" % [crop_name, _adjacency_line(index)]
		_apply_plot_state_style(btn, Color("#3B1D5E"), Color("#C084FC"), Color("#E9D5FF"))

	# 循環播種開關：未解鎖顯示價錢，解鎖後可切換；缺種暫停顯示紅字。
	var cycle := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 18)
	cycle.custom_minimum_size = Vector2(0, 46)
	cycle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cycle.pressed.connect(_on_cycle_pressed.bind(index))
	root.add_child(cycle)

	if state == empty_state:
		cycle.visible = true
	return {"root": root, "title": null, "sub": null, "btn": btn,
		"cycle_btn": cycle, "index": index}


## 相鄰連動與變異率的一行摘要（空地不顯示）。
func _adjacency_line(index: int) -> String:
	if _homestead == null or not _homestead.has_method("get_plot_adjacency_info"):
		return ""
	var info: Dictionary = _homestead.call("get_plot_adjacency_info", index) as Dictionary
	var tags: Array[String] = []
	var tag := str(info.get("short_tag", ""))
	if not tag.is_empty():
		tags.append(tag)
	if _homestead.has_method("get_plot_mutation_chance"):
		var chance := float(_homestead.call("get_plot_mutation_chance", index)) * 100.0
		if chance > 0.0:
			tags.append("變異 %.1f%%" % chance)
	return "　".join(tags)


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
			# 每秒更新只換倒數，格式要跟 _build_plot_cell 一致：
			# 少了產量與 _adjacency_line，相鄰加成／變異率會在第一次 tick 後消失。
			var output_text := str(_homestead.call("get_crop_output_text", crop_id))
			btn.text = "%s %s\n%s\n%s" % [
				crop_name, output_text, UIStyle.fmt_clock(float(secs)), _adjacency_line(index)
			]

	_refresh_cycle_buttons()


func _select_crop(crop_id: String) -> void:
	_selected_crop = crop_id
	_refresh_seed_row()
	_refresh_action_buttons()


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

	_refresh_seed_btn()
	if _seed_info_label == null or _selected_crop.is_empty():
		return
	var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(_selected_crop, {}) as Dictionary
	var seeds := int(inv.get(str(crop.get("seed_id", "")), 0))
	var minutes := float(int(crop.get("grow_minutes", 0)))
	_seed_info_label.text = "已選「%s」　·　成熟 %s　·　%s　·　庫存 %d" % [
		str(crop.get("name", "")),
		UIStyle.fmt_clock(minutes * 60.0),
		str(_homestead.call("get_crop_output_text", _selected_crop)),
		seeds,
	]
	var enough := seeds > 0
	_seed_info_label.add_theme_color_override(
		"font_color", UIStyle.TEXT_MUTED if enough else UIStyle.CORAL)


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


## 一鍵收成：把所有成熟農田一次收完並更新庫存。
func _on_harvest_all() -> void:
	if _homestead == null:
		return
	var ready_state := int(_homestead.get("PLOT_READY"))
	var harvested := 0
	var total: Dictionary = {}
	var mutated_count := 0
	for i in range(int(_homestead.call("get_plot_count"))):
		if int(_homestead.call("get_plot_state", i)) != ready_state:
			continue
		var res: Dictionary = _homestead.call("harvest", i) as Dictionary
		if not bool(res.get("ok", false)):
			continue
		harvested += 1
		if bool(res.get("mutated", false)):
			mutated_count += 1
		var gained: Dictionary = res.get("gained", {}) as Dictionary
		for key: Variant in gained.keys():
			total[key] = int(total.get(key, 0)) + int(gained[key])
	if harvested <= 0:
		toast("沒有成熟作物")
		_refresh()
		return
	var parts: Array[String] = []
	for key: Variant in total.keys():
		parts.append("%s +%d" % [resource_name(str(key)), int(total[key])])
	if mutated_count > 0:
		parts.append("變異 ×%d" % mutated_count)
	if parts.is_empty():
		toast("一鍵收成 %d 格" % harvested)
	else:
		toast("一鍵收成 %d 格　%s" % [harvested, "　".join(parts)])
	_refresh()


# ---------------------------------------------------------------------------
# 種子商店（已收進右上角圓形鍵彈窗 SeedShopModal）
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

	# 可收成 → 直接收，不跳任何彈窗；在格子上方飄「+3 南瓜」。
	if state == int(_homestead.get("PLOT_READY")):
		var result: Dictionary = _homestead.call("harvest", index) as Dictionary
		if not bool(result.get("ok", false)):
			toast(str(result.get("reason", "無法收成")))
			return
		var crop: Dictionary = result.get("crop", {}) as Dictionary
		var gained: Dictionary = result.get("gained", {}) as Dictionary
		# 獎勵改用固定位置的膠囊（連續收多格會自動合併數字），不再飄字。
		var parts: Array[String] = []
		for key: Variant in gained.keys():
			var amount := int(gained[key])
			if amount <= 0:
				continue
			parts.append("%s +%d" % [resource_name(str(key)), amount])
		if parts.is_empty():
			UIBridge.reward(self, "收成 %s" % str(crop.get("name", "")), UIStyle.ACTION_ON)
		else:
			UIBridge.reward(self, "　".join(parts), UIStyle.ACTION_ON)
		_refresh()
		return

	# 空地 → 一律開「選種子」彈窗：直接種目前選中的作物很容易種錯，
	# 而且玩家看不到自己還剩幾包種子。彈窗裡同時給庫存、成熟時間與兌換。
	if state == int(_homestead.get("PLOT_EMPTY")):
		_open_seed_modal("plant", index)
		return

	# 其餘（生長中／想換作物）才開彈窗：加速、看成本都在裡面。
	var modal := FarmPlotModal.new()
	modal.setup(_homestead, index)
	modal.closed.connect(_refresh)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)


## 循環播種開關：未解鎖 → 50 心確認解鎖；已解鎖 → 切換開關。
func _on_cycle_pressed(index: int) -> void:
	if _homestead == null:
		return
	if bool(_homestead.call("is_plot_cycle_unlocked", index)):
		var res: Dictionary = _homestead.call("set_plot_cycle", index,
			not bool(_homestead.call("is_plot_cycle_on", index))) as Dictionary
		if not bool(res.get("ok", false)):
			toast(str(res.get("reason", "無法切換循環")))
		_refresh()
		return
	var confirm: Control = ConfirmModalScript.new()
	confirm.setup("解鎖循環播種", [
		"第 %d 塊農地" % (index + 1),
		"成熟後自動收成並補種 1 顆種子",
		"種子不足時自動暫停",
	], int(_homestead.get("CYCLE_UNLOCK_COST")))
	confirm.confirmed.connect(func() -> void:
		var res: Dictionary = _homestead.call("unlock_plot_cycle", index) as Dictionary
		if not bool(res.get("ok", false)):
			toast(str(res.get("reason", "解鎖失敗")))
			return
		toast("已解鎖循環播種")
		_refresh()
	)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", confirm)


func _refresh_cycle_buttons() -> void:
	if _homestead == null:
		return
	for widget: Dictionary in _plot_widgets:
		var index := int(widget.get("index", -1))
		var btn: Button = widget.get("cycle_btn")
		if btn == null or index < 0:
			continue
		if not bool(_homestead.call("is_plot_cycle_unlocked", index)):
			btn.text = "循環 🔒 %d" % int(_homestead.get("CYCLE_UNLOCK_COST"))
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED)
		elif bool(_homestead.call("is_plot_cycle_paused", index)):
			btn.text = "缺種暫停"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.CORAL)
		elif bool(_homestead.call("is_plot_cycle_on", index)):
			btn.text = "循環 開"
			UIStyle.apply_button_style(btn, UIStyle.MINT, UIStyle.TEXT_DARK)
		else:
			btn.text = "循環 關"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT)


## 種子商店／選種彈窗共用入口。
func _open_seed_modal(mode: String, index: int = -1) -> void:
	if _homestead == null:
		return
	var modal := SeedShopModalScript.new()
	modal.setup(_homestead, mode, index)
	modal.closed.connect(_refresh)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)


## 純展示容器（面板、盒狀排版、背景、圖片）不吃滑鼠按住事件，
## 讓拖曳與觸控滑動穿過它們到達捲動層；按鈕等互動元件維持原樣。
func _soften_mouse(node: Node) -> void:
	if node is Control and not (node is BaseButton) and not bool(node.get_meta("no_drag_scroll", false)):
		var c := node as Control
		if c is PanelContainer or c is BoxContainer or c is MarginContainer or c is ColorRect or c is TextureRect or c is CenterContainer:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in node.get_children():
		_soften_mouse(child)
