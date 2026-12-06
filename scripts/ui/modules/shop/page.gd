extends UIPage

## ============================================================================
## shop/page.gd — 商店
##
## 兩種幣別：
##   gold        金幣（唯一來源是戰鬥）→ 換素材
##   heart_coins 愛心幣 → 加速／擴充／換素材
##   twd         新台幣（愛心幣包）。金流未開通前一律 status=soon，
##               按鈕鎖住但價格照列，玩家才知道未來怎麼買。
##
## 商品表在 data/shop.json：改價格、加商品都不必碰這支程式。
## ============================================================================

const SHOP_PATH: String = "res://data/shop.json"
const AutoPrivilegeHelpModalScript = preload("res://scripts/ui/modals/AutoPrivilegeHelpModal.gd")

var _sections: Array = []
var _heart_label: Label = null
var _gold_label: Label = null
var _priv_label: Label = null


func _build_body() -> void:
	_sections = _load_sections()

	build_header()

	content().add_child(_build_balance_card())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", UIStyle.GAP)
	scroll.add_child(column)

	for section: Variant in _sections:
		if typeof(section) != TYPE_DICTIONARY:
			continue
		column.add_child(_build_section(section as Dictionary))

	# 捲到底時最後一張卡片若貼著導覽列，看起來就像被切一半（也按不到按鈕）。
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(0, UIStyle.SAFE_BOTTOM)
	column.add_child(pad)


func _load_sections() -> Array:
	var file := FileAccess.open(SHOP_PATH, FileAccess.READ)
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var list: Variant = (parsed as Dictionary).get("sections", [])
	return list if typeof(list) == TYPE_ARRAY else []


func _build_balance_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	box.add_child(UIStyle.label("我的錢包", 26, UIStyle.TEXT_MUTED))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)

	_gold_label = UIStyle.label("", 32, UIStyle.GOLD)
	row.add_child(_gold_label)

	_heart_label = UIStyle.label("", 32, UIStyle.CORAL)
	row.add_child(_heart_label)

	box.add_child(UIStyle.label("金幣只能靠戰鬥取得；愛心幣用於加速與擴充。", 22, UIStyle.TEXT_MUTED))
	return card


func _build_section(section: Dictionary) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 20)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	# 自動作業那一區的標題右側多一顆 ?：規則細節（兩版本差異、各系統
	# 自動做什麼、離線怎麼算）收進彈窗，卡片本身只留一行摘要。
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	box.add_child(title_row)
	var heading := UIStyle.title(str(section.get("title", "")), 32, UIStyle.GOLD)
	heading.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title_row.add_child(heading)
	if bool(section.get("privilege_status", false)):
		var help := UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
		help.custom_minimum_size = Vector2(56, 56)
		help.add_theme_stylebox_override("normal", UIStyle.panel(UIStyle.BG_PANEL_HI, 28))
		help.add_theme_stylebox_override("hover", UIStyle.panel(UIStyle.BG_PANEL_HI.lightened(0.1), 28))
		help.add_theme_stylebox_override("pressed", UIStyle.panel(UIStyle.BG_PANEL_HI.darkened(0.1), 28))
		help.pressed.connect(_on_auto_help_pressed)
		title_row.add_child(help)

	var note := str(section.get("note", ""))
	if not note.is_empty():
		var note_label := UIStyle.label(note, 22, UIStyle.TEXT_MUTED)
		note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(note_label)

	# 自動作業這一區要順便講「現在是什麼狀態」，不然玩家不知道
	# 自己買了沒、還剩多久，只能回去生活系統頁翻。
	if bool(section.get("privilege_status", false)):
		_priv_label = UIStyle.label("", 22, UIStyle.MINT)
		_priv_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_priv_label)
		_refresh_privilege_line()

	for item: Variant in (section.get("items", []) as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		box.add_child(_build_item_row(item as Dictionary))
	return card


## 自動作業狀態一行：基礎版／體驗中剩 N 小時／特權到某日。
func _refresh_privilege_line() -> void:
	if _priv_label == null:
		return
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		_priv_label.text = "自動作業狀態未就緒"
		return
	_priv_label.text = "目前：%s" % str(priv.call("status_text"))


func _build_item_row(item: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	info.add_child(UIStyle.label(str(item.get("name", "")), 28, UIStyle.TEXT_LIGHT))

	var desc := UIStyle.label(str(item.get("desc", "")), 22, UIStyle.TEXT_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(desc)

	var currency := str(item.get("currency", "gold"))
	var price := int(item.get("price", 0))
	var soon := str(item.get("status", "live")) != "live"

	# 按鈕與價格放在同一欄，價格才會貼在按鈕下緣；丟進 info 會落在文字塊中間，
	# 看起來像孤零零的浮字（實際截圖踩到）。
	var buy_col := VBoxContainer.new()
	buy_col.add_theme_constant_override("separation", 4)
	buy_col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(buy_col)

	var btn := UIStyle.button(_price_text(currency, price), UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
	btn.custom_minimum_size = Vector2(190, 78)
	buy_col.add_child(btn)
	if soon:
		btn.text = "即將開放"
		UIStyle.apply_button_style(btn, UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, false)
		btn.disabled = true
		# 價格照列在按鈕下方，玩家才知道未來多少錢。
		var price_hint := UIStyle.label(_price_text(currency, price), 20, UIStyle.TEXT_MUTED)
		price_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		buy_col.add_child(price_hint)
	else:
		var affordable := _can_afford(currency, price)
		UIStyle.apply_button_style(
			btn,
			UIStyle.GOLD if affordable else UIStyle.BG_PANEL,
			UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
			false
		)
		btn.disabled = not affordable
		var item_id := str(item.get("id", ""))
		btn.pressed.connect(_on_buy.bind(item_id))

	return row


func _price_text(currency: String, price: int) -> String:
	match currency:
		"gold":
			return "%d 金幣" % price
		"heart_coins":
			return "%d 愛心" % price
		"twd":
			return "NT$%d" % price
		_:
			return str(price)


func _can_afford(currency: String, price: int) -> bool:
	if gm() == null:
		return false
	if currency == "twd":
		return false
	return int((gm().get("inventory") as Dictionary).get(currency, 0)) >= price


func _refresh() -> void:
	if gm() == null:
		return
	var inv: Dictionary = gm().get("inventory")
	if _gold_label != null:
		_gold_label.text = "金幣 %s" % UIStyle.fmt_num(int(inv.get("gold", 0)))
	if _heart_label != null:
		# 測試模式愛心幣無限時寫 ∞，否則 999999 會被縮成 1000.0K 看起來像真有上限。
		if bool(gm().get("unlimited_hearts")):
			_heart_label.text = "愛心 ∞"
		else:
			_heart_label.text = "愛心 %s" % UIStyle.fmt_num(int(inv.get("heart_coins", 0)))


func _connect_signals() -> void:
	if gm() != null and gm().has_signal("inventory_changed"):
		gm().connect("inventory_changed", func(_inv: Dictionary) -> void: _refresh())
	# 特權到期／開通時，那一行狀態要自己變，不必重進頁面。
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv != null and priv.has_signal("privilege_changed"):
		priv.connect("privilege_changed", func(_tier: String, _until: float) -> void:
			_refresh_privilege_line()
			_refresh()
		)


## 自動作業特權的「?」說明彈窗。
func _on_auto_help_pressed() -> void:
	var modal := AutoPrivilegeHelpModalScript.new()
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		add_child(modal)


func _on_buy(item_id: String) -> void:
	if gm() == null:
		return
	var item := _find_item(item_id)
	if item.is_empty():
		return
	var currency := str(item.get("currency", "gold"))
	var price := int(item.get("price", 0))
	if str(item.get("status", "live")) != "live":
		toast("這個商品還沒開放")
		return
	if currency == "twd":
		toast("線上付款還沒開通")
		return
	if currency == "heart_coins":
		# 花愛心幣一律二次確認（全遊戲統一規則）。
		confirm_hearts(
			"商店兌換",
			[str(item.get("name", ""))],
			price,
			_do_buy.bind(item_id)
		)
		return
	_do_buy(item_id)


func _do_buy(item_id: String) -> void:
	if gm() == null:
		return
	var item := _find_item(item_id)
	if item.is_empty():
		return
	var currency := str(item.get("currency", "gold"))
	var price := int(item.get("price", 0))
	var grant: Dictionary = item.get("grant", {}) as Dictionary

	# 月卡是「天數」不是資源：走 DailySystem.buy_card（它自己扣愛心幣），
	# 不能在這裡先扣一次再呼叫，否則會被收兩次錢。
	var card_days := int(grant.get("month_card_days", 0))
	if card_days > 0:
		var daily := get_node_or_null("/root/DailySystem")
		if daily == null:
			toast("月卡系統未就緒")
			return
		var r: Dictionary = daily.call("buy_card") as Dictionary
		if not bool(r.get("ok", false)):
			toast(str(r.get("reason", "無法購買月卡")))
			return
		toast("月卡開通！每日愛心幣加倍")
		_refresh()
		return

	if not bool(gm().call("spend_resource", currency, price)):
		toast("餘額不足")
		return

	var parts: Array[String] = []

	# 特權是「時間」不是「資源」：走 AutoPrivilegeSystem，不能當一般資源加。
	var priv_hours := int(grant.get("privilege_hours", 0))
	if priv_hours > 0:
		var priv := get_node_or_null("/root/AutoPrivilegeSystem")
		if priv == null:
			toast("自動作業系統未就緒")
			return
		priv.call("grant_premium", float(priv_hours) / 24.0)
		parts.append("全自動 %d 小時" % priv_hours)

	for key: Variant in grant.keys():
		if str(key) == "privilege_hours":
			continue
		gm().call("add_resource", str(key), int(grant[key]))
		parts.append("%s +%d" % [resource_name(str(key)), int(grant[key])])

	toast("買到　%s" % "　".join(parts))
	_refresh_privilege_line()
	_refresh()


func _find_item(item_id: String) -> Dictionary:
	for section: Variant in _sections:
		if typeof(section) != TYPE_DICTIONARY:
			continue
		for item: Variant in ((section as Dictionary).get("items", []) as Array):
			if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("id", "")) == item_id:
				return item as Dictionary
	return {}
