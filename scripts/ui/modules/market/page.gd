extends UIPage

## ============================================================================
## market/page.gd — 市集頁（把區塊產物換成金幣）
##
## 經濟規則是「金幣只有在戰鬥中掉」：其他區塊（礦坑／釣魚／家園／烹飪）
## 產的是各自的實物，玩家要換錢只能拿來這裡賣。沒有這一頁，那些資源
## 就只能屯在背包裡，等於沒有價值。
##
## 價目表由 data/resources.json 的 sell_price 決定；市集等級（家園建築）
## 每級 +5% 賣價。本頁不自己算價格，一律問 GameManager。
## ============================================================================

var _db: Node = null

var _rows: Dictionary = {}   ## resource_key -> {amount_label, gold_label, buttons}

var _bonus_label: Label = null
var _hint_label: Label = null


func _build_body() -> void:
	# _gm 由 UIPage 基底在 _ready 時設好，這裡只補 ResourceDB。
	_db = get_node_or_null("/root/ResourceDB")

	build_header()

	_build_top_card()

	# 整頁捲動：市集 6 種資源 × 2 顆按鈕在 1080×1920 一定超長，
	# 只捲清單會讓「加成卡」跟著被推走，改成一整頁捲最直覺。
	var list := VBoxContainer.new()
	list.name = "MarketList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	content().add_child(list)
	enable_scroll()

	if _db == null:
		list.add_child(UIStyle.label("資源表未就緒", 30, UIStyle.CORAL))
		return

	for key: String in _db.call("sellable_ids") as Array:
		list.add_child(_build_row(str(key)))


## 停用中的按鈕文字：深灰底 + 低透明度會整塊看不見，改用淡白。
const DISABLED_TEXT: Color = Color(1, 1, 1, 0.55)


func _build_top_card() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)

	_bonus_label = UIStyle.label("", 26, UIStyle.GOLD)
	_bonus_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_bonus_label)

	var sell_all := UIStyle.button("全部賣出", UIStyle.GOLD, UIStyle.TEXT_DARK, 26)
	sell_all.custom_minimum_size = Vector2(200, 0)
	sell_all.pressed.connect(_on_sell_all)
	row.add_child(sell_all)

	_hint_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_hint_label)


func _build_row(key: String) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	var name_text := str(_db.call("name_of", key))
	var price := int(_db.call("sell_price_of", key))
	var actual := 0
	if gm() != null and gm().has_method("_sell_price_with_bonus"):
		actual = int(gm().call("_sell_price_with_bonus", price))
	if actual <= 0:
		actual = price
	info.add_child(UIStyle.label("%s　·　每單位 %d 金幣" % [name_text, actual], 26, UIStyle.TEXT_LIGHT))

	var amount_label := UIStyle.label("庫存 0", 22, UIStyle.TEXT_MUTED)
	info.add_child(amount_label)

	var gold_label := UIStyle.label("", 22, UIStyle.MINT)
	info.add_child(gold_label)

	# 兩顆賣出鍵並排：直式堆疊時每張卡片被拉高到 230px，五種素材就要
	# 滑三下才看完（實際截圖確認）。橫放後一頁能看到全部。
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	col.add_child(btn_row)

	var b_all := UIStyle.button("全賣", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
	b_all.custom_minimum_size = Vector2(104, 64)
	b_all.pressed.connect(_on_sell.bind(key, -1))
	btn_row.add_child(b_all)

	var b_ten := UIStyle.button("賣 10", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
	b_ten.custom_minimum_size = Vector2(104, 64)
	b_ten.pressed.connect(_on_sell.bind(key, 10))
	btn_row.add_child(b_ten)

	_rows[key] = {
		"amount": amount_label,
		"gold": gold_label,
		"all": b_all,
		"ten": b_ten,
	}
	return card


# ---------------------------------------------------------------------------

func on_page_shown() -> void:
	_refresh()


func _connect_signals() -> void:
	var _gm := gm()
	if _gm != null and _gm.has_signal("inventory_changed"):
		_gm.connect("inventory_changed", _on_inventory_changed)


func _on_inventory_changed(_inv: Dictionary) -> void:
	_refresh()


func _refresh() -> void:
	if gm() == null or _db == null:
		return

	var inv: Dictionary = gm().get("inventory") as Dictionary
	var bonus := 0.0
	if gm().has_method("get_sell_bonus"):
		bonus = float(gm().call("get_sell_bonus"))

	if _bonus_label != null:
		_bonus_label.text = "市集加成 +%d%%" % int(round(bonus * 100.0))

	var total_gold := 0
	for key: Variant in _rows.keys():
		var id := str(key)
		var have := int(inv.get(id, 0))
		var price := int(_db.call("sell_price_of", id))
		var actual := price
		if gm().has_method("_sell_price_with_bonus"):
			actual = int(gm().call("_sell_price_with_bonus", price))
		var widget: Dictionary = _rows[id] as Dictionary

		var amount_label: Label = widget["amount"]
		amount_label.text = "庫存 %s" % UIStyle.fmt_num(have)

		var gold_label: Label = widget["gold"]
		gold_label.text = "可換 %s 金幣" % UIStyle.fmt_num(actual * have) if have > 0 else ""

		var b_all: Button = widget["all"]
		var b_ten: Button = widget["ten"]
		b_all.disabled = have <= 0
		b_ten.disabled = have <= 0
		# 禁用態別用 TEXT_MUTED：它在 LOCKED 灰底上幾乎看不見，
		# 整塊會變成沒有字的灰方塊（玩家會以為按鈕壞了）。
		UIStyle.apply_button_style(
			b_all,
			UIStyle.MINT if have > 0 else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if have > 0 else DISABLED_TEXT,
			true
		)
		UIStyle.apply_button_style(
			b_ten,
			UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_LIGHT if have > 0 else DISABLED_TEXT,
			true
		)

		if have > 0:
			total_gold += actual * have

	if _hint_label != null:
		if total_gold > 0:
			_hint_label.text = "全賣可換 %s 金幣。金幣只能靠戰鬥取得，其他東西都拿來這裡換。" % UIStyle.fmt_num(total_gold)
		else:
			_hint_label.text = "背包沒有可賣的產物。去挖礦、釣魚、種田或戰鬥再回來。"


func _on_sell(key: String, amount: int) -> void:
	if gm() == null:
		return
	var inv: Dictionary = gm().get("inventory") as Dictionary
	var want := amount
	if want < 0:
		want = int(inv.get(key, 0))
	var result: Dictionary = gm().call("sell_resource", key, want) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法賣出")))
		return
	toast("賣出 %s　+%s 金幣" % [
		str(_db.call("name_of", key)),
		UIStyle.fmt_num(int(result.get("gold", 0))),
	])


func _on_sell_all() -> void:
	if gm() == null:
		return
	var result: Dictionary = gm().call("sell_all_sellable") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "沒有可賣的資源")))
		return
	var sold: Dictionary = result.get("sold", {}) as Dictionary
	toast("賣出 %d 種產物　+%s 金幣" % [sold.size(), UIStyle.fmt_num(int(result.get("gold", 0)))])
