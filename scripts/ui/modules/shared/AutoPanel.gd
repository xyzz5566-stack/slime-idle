class_name AutoPanel
extends Control

## ============================================================================
## AutoPanel.gd — 自動掛機面板基底（純 GDScript，1080×1920 直屏）
##
## 為什麼要抽基底：FishingPanel / CookingPanel / HomesteadPanel 的版面結構
## 與 MiningPanel 完全同型——資源列、自動產出卡、升級卡、底部導覽。
## 若三份各抄一遍，之後調間距或加「離線中」提示就得改四個地方。
##
## 子類別只需：
##   1. 覆寫 _panel_title()
##   2. 覆寫 _systems()（要訂閱哪些系統的訊號）
##   3. 覆寫 _build_cards(body) 塞自己的卡片
##   4. 覆寫 _refresh_all() 更新數值
## ============================================================================

signal navigate_requested(page_id: String)

const TABS: Array[Dictionary] = [
	{"id": "stage", "title": "出戰"},
	{"id": "market", "title": "市集"},
	{"id": "mine", "title": "採礦"},
	{"id": "fish", "title": "釣魚"},
	{"id": "cook", "title": "烹飪"},
	{"id": "home_stead", "title": "農場"},
	{"id": "territory", "title": "領地"},
]

var _gm: Node = null
var _resource_labels: Dictionary = {}   ## resource_key -> Label
var _nav_buttons: Dictionary = {}

var _body: VBoxContainer = null

## embedded=true 時不畫背景／資源列／導覽列（由外層 AutoHubPanel 提供），
## 這樣同一份面板可以當獨立頁、也可以當分頁內容，不必維護兩套版面。
var embedded: bool = false


## UIRoot 建立頁面時會呼叫（有 setup 才會叫）。
func setup(_id: String, _title: String) -> void:
	pass


## UIRoot 切到這一頁時呼叫。
func on_page_shown() -> void:
	refresh()


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_shell()
	_build_cards(_body)
	_connect_signals()
	refresh()
	# 首次解鎖這個生活系統：自動發一次 24 小時全自動體驗券（每 7 天可再領）。
	# 放在進頁面時發，玩家一打開就真的在「體驗」，不必自己找按鈕。
	_maybe_grant_trial()


## 體驗券自動發放：每個生活系統「第一次被打開」時發一次。
## 冷卻（168 小時）與是否已是特權由 AutoPrivilegeSystem 判斷；
## 已在體驗中再開另一個系統不會重複跳提示，只會延長到期時間。
func _maybe_grant_trial() -> void:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return
	if str(priv.call("current_tier")) == "premium":
		return
	# system_id 用頁面 id（fish／mine／cook／home_stead），不用顯示標題：
	# 標題之後改字才不會把「已經領過的體驗券」認成新的生活系統。
	var system_id := str(get_meta("current_page", _panel_title()))
	var r: Dictionary = priv.call("grant_trial_for", system_id) as Dictionary
	if bool(r.get("granted", false)):
		_refresh_privilege()


# --- 子類別覆寫點 -----------------------------------------------------------

func _panel_title() -> String:
	return "掛機"


## 要訂閱訊號的系統路徑（ex: "/root/FishingSystem"）。
func _systems() -> Array[String]:
	return []


func _build_cards(_container: VBoxContainer) -> void:
	pass


func _refresh_all() -> void:
	pass


# --- 骨架 -------------------------------------------------------------------

func _build_shell() -> void:
	if not embedded:
		var bg := ColorRect.new()
		bg.color = UIStyle.BG_DEEP
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", UIStyle.PAD)
	margin.add_theme_constant_override("margin_right", UIStyle.PAD)
	margin.add_theme_constant_override("margin_top", 12 if embedded else UIStyle.SAFE_TOP / 2)
	margin.add_theme_constant_override("margin_bottom", 8 if embedded else UIStyle.SAFE_BOTTOM)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", UIStyle.GAP)
	margin.add_child(column)

	if not embedded:
		column.add_child(UIStyle.label(_panel_title(), 46, UIStyle.TEXT_LIGHT))
		column.add_child(_build_resource_bar())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", UIStyle.GAP)
	scroll.add_child(_body)

	# 自動作業分級卡：每個掛機頁都看得到自己現在是「30 秒／次」還是
	# 「5 秒／次全自動」，玩家才知道特權買了差在哪。
	_body.add_child(_build_privilege_card())

	if not embedded:
		column.add_child(_build_nav_bar())


var _priv_status: Label = null
var _trial_btn: Button = null
var _priv_hint: Label = null


func _build_privilege_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)

	var title := UIStyle.label("自動作業", 24, UIStyle.TEXT_MUTED)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_priv_status = UIStyle.label("", 24, UIStyle.MINT)
	_priv_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_priv_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_priv_status)

	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		card.visible = false
		return card

	_priv_status.text = str(priv.call("status_text"))

	# 一行講清楚「差在哪」：間隔幾秒 + 離線會不會繼續跑。
	# 玩家買特權是買這兩個差別，不寫出來就只剩一句「全自動」看心酸的。
	_priv_hint = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_priv_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_priv_hint)
	_refresh_priv_hint()

	# 免費版放一顆「體驗全自動」：就是首次解鎖的 24 小時體驗券入口，
	# 沒得領時按鈕自己隱藏（不顯示灰鍵，避免玩家一直點不動的東西）。
	var tier := str(priv.call("current_tier"))
	if tier == "free":
		_trial_btn = UIStyle.button("領 24 小時全自動體驗", UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
		_trial_btn.custom_minimum_size = Vector2(0, 56)
		_trial_btn.pressed.connect(func() -> void:
			var sid := str(get_meta("current_page", _panel_title()))
			var r: Dictionary = priv.call("grant_trial_for", sid) as Dictionary
			if bool(r.get("granted", false)):
				UIBridge.toast(self, "全自動體驗已開啟 24 小時")
			else:
				UIBridge.toast(self, "體驗券還在冷卻中")
			_refresh_privilege()
		)
		box.add_child(_trial_btn)
	return card


func _refresh_privilege() -> void:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null or _priv_status == null:
		return
	_priv_status.text = str(priv.call("status_text"))
	# 已經是體驗／特權時，那顆「領體驗券」的鍵要收起來（不重建整張卡）。
	if _trial_btn != null:
		_trial_btn.visible = str(priv.call("current_tier")) == "free"
	_refresh_priv_hint()


func _refresh_priv_hint() -> void:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null or _priv_hint == null:
		return
	var interval := float(priv.call("auto_interval"))
	var offline_ok := bool(priv.call("supports_offline_auto"))
	var parts: Array[String] = ["每 %.0f 秒自動一次" % interval]
	parts.append("離線也照此結算" if offline_ok else "離線不累積")
	if str(priv.call("current_tier")) == "free":
		parts.append("特權縮短到 5 秒並支援離線")
	_priv_hint.text = "　·　".join(parts)


## 這一頁的資源列要顯示哪些 key。預設「金幣 + 本頁產出」：
## 掛機面板只有在打自己那區時才該看到自己的資源，不要把 8 種全塞上去。
func _resource_keys() -> Array[String]:
	var out: Array[String] = ["gold"]
	var db := get_node_or_null("/root/ResourceDB")
	if db == null:
		return out
	for key: String in _panel_resource_keys():
		if not out.has(key):
			out.append(key)
	return out


## 子類別覆寫：本面板關心的資源（例：挖礦 → ["ore"]）。
func _panel_resource_keys() -> Array[String]:
	return []


func _build_resource_bar() -> Control:
	var bar := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 22)
	row.add_theme_constant_override("v_separation", 8)
	bar.add_child(row)

	for key: String in _resource_keys():
		_resource_chip(row, key)
	return bar


func _resource_chip(row: HFlowContainer, key: String) -> void:
	var color := UIStyle.TEXT_LIGHT
	var name_text := key
	var db := get_node_or_null("/root/ResourceDB")
	if db != null:
		color = Color(str(db.call("color_of", key)))
		name_text = str(db.call("short_name", key))
	if key == "gold":
		color = UIStyle.GOLD

	var chip := HBoxContainer.new()
	chip.add_theme_constant_override("separation", 6)
	row.add_child(chip)
	chip.add_child(UIStyle.label(name_text, 24, UIStyle.TEXT_MUTED))
	var value := UIStyle.label("0", 28, color)
	chip.add_child(value)
	_resource_labels[key] = value


func _build_nav_bar() -> Control:
	var bar := UIStyle.card_container(UIStyle.BG_PANEL, 10)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)

	# 分頁變多（現在 7 個）時 22px 會讓「家園」「領地」擠成兩行，降一級字。
	var tab_font := 22 if TABS.size() <= 6 else 20
	for entry: Dictionary in TABS:
		var page_id := str(entry["id"])
		var btn := UIStyle.button(str(entry["title"]), UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, tab_font)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void: UIBridge.goto_page(self, page_id))
		row.add_child(btn)
		_nav_buttons[page_id] = btn
	_restyle_nav()
	return bar


func _restyle_nav() -> void:
	var current := str(get_meta("current_page", ""))
	for page_id: Variant in _nav_buttons.keys():
		var btn: Button = _nav_buttons[page_id]
		var active := str(page_id) == current
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if active else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT,
			true
		)


func _connect_signals() -> void:
	if _gm != null and _gm.has_signal("inventory_changed"):
		_gm.connect("inventory_changed", _on_inventory_changed)
	for path in _systems():
		var node := get_node_or_null(path)
		if node == null:
			continue
		for sig in ["net_changed", "kitchen_changed", "farmer_changed", "species_discovered",
				"homestead_changed", "crops_changed", "buildings_changed", "crop_level_changed"]:
			if node.has_signal(sig):
				node.connect(sig, _on_system_event)


func _on_inventory_changed(_inv: Dictionary) -> void:
	_refresh_resources()


func _on_system_event(_a: Variant = null, _b: Variant = null) -> void:
	refresh()


func refresh() -> void:
	_refresh_resources()
	_refresh_all()


func _refresh_resources() -> void:
	if _gm == null:
		return
	var inv: Dictionary = _gm.get("inventory")
	for key: Variant in _resource_labels.keys():
		var label: Label = _resource_labels[key]
		label.text = UIStyle.fmt_num(int(inv.get(str(key), 0)))


# --- 共用小工具 -------------------------------------------------------------

## 一張「自動產出」卡：標題列 + 進度條 + 產出說明 + 領取鈕。
## 回傳 {bar, rate_label, pending_label, button} 讓子類別自己更新。
func build_auto_card(
	card_title: String, head_note: String = ""
) -> Dictionary:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	head.add_child(UIStyle.label(card_title, 32, UIStyle.TEXT_LIGHT))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	var note := UIStyle.label(head_note, 26, UIStyle.GOLD)
	head.add_child(note)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 26)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 0.0
	bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 13))
	bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT, 13))
	box.add_child(bar)

	var rate_label := UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	box.add_child(rate_label)

	var pending_label := UIStyle.label("", 28, UIStyle.TEXT_LIGHT)
	box.add_child(pending_label)

	var button := UIStyle.button("領取", UIStyle.MINT, UIStyle.TEXT_DARK, 32)
	box.add_child(button)

	return {
		"card": card,
		"note": note,
		"bar": bar,
		"rate_label": rate_label,
		"pending_label": pending_label,
		"button": button,
	}


## 一張「升級」卡：標題 + 資訊列 + 按鈕。
## 回傳 {card, info, button}。
func build_upgrade_card(card_title: String, button_text: String, button_bg: Color) -> Dictionary:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	box.add_child(UIStyle.label(card_title, 32, UIStyle.TEXT_LIGHT))

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 4)
	box.add_child(info)

	var button := UIStyle.button(button_text, button_bg, UIStyle.TEXT_DARK, 30)
	box.add_child(button)

	return {"card": card, "info": info, "button": button}


## 更新升級卡的資訊列與按鈕（等級 / 加成 / 消耗 / 可否按）。
func refresh_upgrade_card(
	card: Dictionary,
	level: int,
	max_level: int,
	lines: Array[String],
	check: Dictionary,
	button_text_prefix: String,
	enabled_bg: Color,
	maxed_text: String
) -> void:
	var info := card.get("info") as VBoxContainer
	var button := card.get("button") as Button
	if info == null or button == null:
		return

	clear_children(info)
	info.add_child(UIStyle.label("Lv.%d / %d" % [level, max_level], 28, UIStyle.TEXT_LIGHT))
	for line in lines:
		info.add_child(UIStyle.label(line, 24, UIStyle.TEXT_MUTED))

	if level >= max_level:
		button.text = maxed_text
		button.disabled = true
		UIStyle.apply_button_style(button, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, true)
		return

	var can := bool(check.get("ok", false))
	var cost: Dictionary = check.get("cost", {})
	button.text = "%s　%s" % [button_text_prefix, cost_text(cost)]
	button.disabled = not can
	UIStyle.apply_button_style(
		button,
		enabled_bg if can else UIStyle.BG_PANEL_HI,
		UIStyle.TEXT_DARK if can else UIStyle.TEXT_LIGHT,
		true
	)


func cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: Variant in cost.keys():
		parts.append("%s %s" % [UIStyle.fmt_num(int(cost[key])), ResourceNames.short(str(key))])
	return "、".join(parts)


func gains_text(gains: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: Variant in gains.keys():
		parts.append("%s +%s" % [ResourceNames.short(str(key)), UIStyle.fmt_num(int(gains[key]))])
	return "、".join(parts)


func clear_children(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()


## 更新自動產出卡（進度條 / 產出速率 / 可領量 / 領取鈕）。
func refresh_auto_card(
	card: Dictionary,
	rate: Dictionary,
	pending: Dictionary,
	cap_hours: float,
	rate_text: String
) -> void:
	var bar := card.get("bar") as ProgressBar
	var rate_label := card.get("rate_label") as Label
	var pending_label := card.get("pending_label") as Label
	var button := card.get("button") as Button

	if rate_label != null:
		rate_label.text = rate_text

	var pending_total := 0
	for key: Variant in pending.keys():
		pending_total += int(pending[key])
	if pending_label != null:
		pending_label.text = "可領取：%s" % (gains_text(pending) if pending_total > 0 else "—")

	if bar != null:
		var rate_sum := 0.0
		for key: Variant in rate.keys():
			rate_sum += float(rate[key])
		var cap_amount := maxf(1.0, rate_sum * cap_hours)
		bar.max_value = cap_amount
		bar.value = float(minf(float(pending_total), cap_amount))

	if button != null:
		button.disabled = pending_total <= 0
		UIStyle.apply_button_style(
			button,
			UIStyle.MINT if pending_total > 0 else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if pending_total > 0 else UIStyle.TEXT_LIGHT,
			true
		)
