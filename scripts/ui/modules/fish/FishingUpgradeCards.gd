extends VBoxContainer

## ============================================================================
## FishingUpgradeCards.gd — 魚叉／漁網升級列 ＋ 永久道具卡（共用元件）
##
## TASK 02-E：原本長在捕魚頁（fish/page.gd）下方的「升級＋道具」捲動區
## 整段搬到這裡，捕魚頁只留池塘＋極簡工具列＋購買浮窗；船塢
## （FishingPanel.gd）直接掛同一份元件，不重寫第二套 UI。
##
## 規則：升級走 FishingSystem.upgrade_spear / upgrade_net，道具走 buy_item，
## 價格、幣別、持有上限一律由系統與資料檔決定，本檔不寫任何數值。
## ============================================================================

const UPGRADE_BTN_WIDTH: float = 148.0
const UPGRADE_BTN_HEIGHT: float = 52.0

var _host: Node = null
var _fishing: Node = null
var _gm: Node = null
var _upgrade_box: VBoxContainer = null
var _item_box: VBoxContainer = null


## host 只拿來當 toast／確認彈窗的來源節點（任何在樹上的 Control 都可以）。
func setup(host: Node, fishing: Node) -> void:
	_host = host
	_fishing = fishing
	add_theme_constant_override("separation", UIStyle.GAP)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 還沒進樹時 get_node_or_null("/root/...") 拿不到 GameManager，延後到進樹後再建。
	if is_inside_tree():
		_setup_now()
	else:
		call_deferred("_setup_now")


func _setup_now() -> void:
	if _upgrade_box != null:
		return
	_gm = get_node_or_null("/root/GameManager")
	_build()
	_soften_mouse(self)
	_connect_signals()
	refresh()


## 卡片容器預設是 MOUSE_FILTER_STOP；放行後船塢的「按住拖曳捲頁」才滑得動，
## 按鈕仍是 BaseButton，不受影響。（與 AutoPanel._soften_mouse 同規則）
func _soften_mouse(node: Node) -> void:
	if node is Control and not (node is BaseButton):
		var c := node as Control
		if c is PanelContainer or c is BoxContainer or c is MarginContainer \
				or c is ColorRect or c is TextureRect or c is CenterContainer:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in node.get_children():
		_soften_mouse(child)


func _build() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	box.add_child(UIStyle.label("升級魚叉／漁網", 32, UIStyle.TEXT_LIGHT))
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 10)
	box.add_child(_upgrade_box)

	var item_card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 20)
	add_child(item_card)
	var item_outer := VBoxContainer.new()
	item_outer.add_theme_constant_override("separation", 10)
	item_card.add_child(item_outer)
	item_outer.add_child(UIStyle.title("道具（愛心幣・買一次永久生效）", 30, UIStyle.GOLD))
	_item_box = VBoxContainer.new()
	_item_box.add_theme_constant_override("separation", 10)
	item_outer.add_child(_item_box)


func _connect_signals() -> void:
	if _fishing == null:
		return
	# 三個訊號的參數個數不同（spear_changed 3、net_changed 2、item_changed 2），
	# 各自接對應 arity 的處理器；共用一個 2 參數 callable 會在 emit 時參數不符而噴錯，
	# 連帶讓升級列不刷新。
	if _fishing.has_signal("spear_changed"):
		_fishing.connect("spear_changed", _on_spear_changed)
	if _fishing.has_signal("net_changed"):
		_fishing.connect("net_changed", _on_net_changed)
	if _fishing.has_signal("item_changed"):
		_fishing.connect("item_changed", _on_item_changed)


func _on_spear_changed(_level: int, _radius: float, _speed: float) -> void:
	refresh()


func _on_net_changed(_level: int, _radius: float) -> void:
	refresh()


func _on_item_changed(_item_id: String, _owned: int) -> void:
	refresh()


# ---------------------------------------------------------------------------
# 刷新
# ---------------------------------------------------------------------------

func refresh() -> void:
	_refresh_upgrades()
	_refresh_items()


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
	btn.custom_minimum_size = Vector2(UPGRADE_BTN_WIDTH, UPGRADE_BTN_HEIGHT)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.clip_text = false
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

	var defs: Variant = _fishing.get("item_defs")
	if typeof(defs) != TYPE_ARRAY:
		return
	for item: Variant in (defs as Array):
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
		parts.append("%d%s" % [int(cost[key]), ResourceNames.short(str(key))])
	return "／".join(parts)


# ---------------------------------------------------------------------------
# 互動（全部呼叫 FishingSystem 既有 API）
# ---------------------------------------------------------------------------

func _toast(text: String) -> void:
	UIBridge.toast(_host if _host != null else self, text)


func _on_upgrade_spear() -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("upgrade_spear") as Dictionary
	if bool(result.get("ok", false)):
		_toast("%s Lv.%d" % [str(_fishing.call("get_spear_name")), int(result.get("level", 0))])
	else:
		_toast(str(result.get("reason", "無法升級")))
	refresh()


func _on_upgrade_net() -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("upgrade_net") as Dictionary
	if bool(result.get("ok", false)):
		_toast("%s Lv.%d" % [str(_fishing.call("get_net_name")), int(result.get("level", 0))])
	else:
		_toast(str(result.get("reason", "無法升級")))
	refresh()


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
	if _gm == null or not bool(_gm.call("has_resources", {cur: price})):
		_toast("%s不足（需要 %d）" % [RefillShop.currency_name(cur), price])
		return
	if cur == "gold":
		# 金幣道具不跳愛心幣確認框（那是給要花真鑽的項目用的）。
		_do_buy_item(item_id)
		return
	if not UIBridge.confirm_hearts(
			_host if _host != null else self, "購買道具", [item_name], price,
			Callable(self, "_do_buy_item").bind(item_id)):
		_do_buy_item(item_id)


func _item_def(item_id: String) -> Dictionary:
	if _fishing == null:
		return {}
	var list: Variant = _fishing.get("item_defs")
	if typeof(list) != TYPE_ARRAY:
		return {}
	for item: Variant in (list as Array):
		if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("id", "")) == item_id:
			return item as Dictionary
	return {}


func _do_buy_item(item_id: String) -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("buy_item", item_id) as Dictionary
	if not bool(result.get("ok", false)):
		_toast(str(result.get("reason", "無法購買")))
		return
	_toast("已永久解鎖：%s" % str(_item_def(item_id).get("name", item_id)))
	refresh()
