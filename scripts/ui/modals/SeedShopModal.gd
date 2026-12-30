class_name SeedShopModal
extends UIModal

## ============================================================================
## SeedShopModal.gd — 種子商店／選種彈窗
##
## 兩種模式：
##   shop  → 金幣直購、低換高（3:1）、高換低（1:2，折損 1 個防刷）
##   plant → 點空農地時選種子，每列顯示背包剩餘（×17）與成熟時間
##
## 原本種子商店是農場頁下半部一長串列表，把農田擠到看不見；
## 選種則是另一個獨立彈窗、看不到庫存。兩者其實是同一張表，合併。
## ============================================================================

var _homestead: Node = null
var _mode: String = "shop"
var _plot_index: int = -1
var _inner: VBoxContainer = null


func setup(homestead: Node, mode: String = "shop", plot_index: int = -1) -> SeedShopModal:
	_homestead = homestead
	_mode = mode
	_plot_index = plot_index
	return self


func _build_content(box: VBoxContainer) -> void:
	_inner = box
	_render()


func _render() -> void:
	for child in _inner.get_children():
		_inner.remove_child(child)
		child.queue_free()
	if _homestead == null:
		return

	var title := UIStyle.label("種子商店" if _mode == "shop" else "選一種作物", 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)

	var up_in := int(_homestead.get("seed_exchange_in"))
	var up_out := int(_homestead.get("seed_exchange_out"))
	var down_out := int(_homestead.get("seed_exchange_down_out"))
	var hint_text := "金幣直購種子　·　%d 個低階換 %d 個高階　·　1 個高階換 %d 個低階" % [
		up_in, up_out, down_out]
	if _mode == "plant":
		hint_text = "選一種種子種下這格　·　也可在這裡換種子"
	var hint := UIStyle.label(hint_text, 21, UIStyle.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inner.add_child(hint)
	_inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 760 if _mode == "plant" else 820)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inner.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	# 右邊留 18px：垂直滾動條會壓在最後一顆按鈕上（實測會被切掉一角）。
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_right", 18)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pad)
	pad.add_child(list)

	var inv: Dictionary = {}
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		inv = gm.get("inventory") as Dictionary
	var level := int(_homestead.call("get_level"))

	for c: Variant in (_homestead.get("crops") as Array):
		var crop: Dictionary = c as Dictionary
		var cid := str(crop.get("id", ""))
		var unlocked := level >= int(crop.get("unlock_level", 1))
		list.add_child(_build_row(crop, cid, unlocked, inv))

	add_secondary_button(_inner, "關閉", func() -> void: pass)


func _build_row(crop: Dictionary, cid: String, unlocked: bool, inv: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	# 庫存寫在名稱後面（×17）：選種時最常問的就是「我還剩幾包」。
	var stock := int(inv.get(str(crop.get("seed_id", "")), 0))
	# 選種模式下種子 0 顆＝不能種：名稱、×0、成熟時間一起轉紅字。
	var out_of_seed := _mode == "plant" and unlocked and stock < 1
	var name_text := "%s　×%d" % [str(crop.get("name", cid)), stock]
	if not unlocked:
		name_text += "（Lv.%d）" % int(crop.get("unlock_level", 1))
	var name_color := UIStyle.TEXT_MUTED
	if unlocked:
		name_color = UIStyle.CORAL if out_of_seed else UIStyle.TEXT_DARK
	info.add_child(UIStyle.label(name_text, 26, name_color))

	var minutes := float(int(crop.get("grow_minutes", 0)))
	var detail := "成熟 %s　·　產出 %s" % [
		UIStyle.fmt_clock(minutes * 60.0),
		str(_homestead.call("get_crop_output_text", cid)),
	]
	var detail_label := UIStyle.label(detail, 20,
		UIStyle.CORAL if out_of_seed else UIStyle.TEXT_MUTED)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(detail_label)

	if not unlocked:
		# 鎖住的作物也要看得到價格，才知道「升到 Lv.X 能買什麼」。
		var locked_price := int(_homestead.call("get_seed_gold_price", cid))
		var locked := UIStyle.button("Lv.%d" % int(crop.get("unlock_level", 1)),
			UIStyle.LOCKED, UIStyle.TEXT_MUTED, 20)
		locked.custom_minimum_size = Vector2(112, 70)
		locked.disabled = true
		locked.tooltip_text = "解鎖後可買（%d 金幣）" % locked_price
		row.add_child(locked)
		return row

	if _mode == "plant":
		var check: Dictionary = _homestead.call("can_plant", _plot_index, cid) as Dictionary
		# 種子 0 顆就禁用：改版後不再自動用金幣代墊，避免玩家莫名被扣錢。
		var can := bool(check.get("ok", false)) and stock >= 1
		var go := UIStyle.button("種" if can else ("缺種" if stock < 1 else "不足"),
			UIStyle.MINT if can else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 24)
		go.custom_minimum_size = Vector2(96, 76)
		go.disabled = not can
		go.pressed.connect(func() -> void:
			var result: Dictionary = _homestead.call("plant", _plot_index, cid) as Dictionary
			if not bool(result.get("ok", false)):
				UIBridge.toast(self, str(result.get("reason", "無法種植")))
				return
			close()
		)
		row.add_child(go)
	else:
		var price := int(_homestead.call("get_seed_gold_price", cid))
		var buy := UIStyle.button("金幣 %d" % price, UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
		buy.custom_minimum_size = Vector2(112, 70)
		buy.pressed.connect(func() -> void: _buy(cid))
		row.add_child(buy)

		# 低換高：橫向箭頭寫清楚「3小麥 → 1胡蘿蔔」，
		# 原本的「↑」看不出方向也看不出換的是什麼種子。
		var next_id := str(_homestead.call("get_next_crop_id", cid))
		if not next_id.is_empty():
			var need := int(_homestead.get("seed_exchange_in"))
			var up := UIStyle.button("%d%s → %d%s" % [
				need, str(crop.get("name", cid)),
				int(_homestead.get("seed_exchange_out")), _crop_name(next_id),
			], UIStyle.MINT if stock >= need else UIStyle.LOCKED,
				UIStyle.TEXT_DARK if stock >= need else UIStyle.TEXT_MUTED, 20)
			up.custom_minimum_size = Vector2(210, 70)
			up.tooltip_text = "低階換高階：%d 個換 %d 個" % [need, int(_homestead.get("seed_exchange_out"))]
			up.pressed.connect(func() -> void: _exchange_up(cid))
			row.add_child(up)

		# 高換低：1 個換 2 個（折損，僅急救用），同樣寫成「1高 → 2低」。
		var prev_id := str(_homestead.call("get_prev_crop_id", cid))
		if not prev_id.is_empty():
			var down_out := int(_homestead.get("seed_exchange_down_out"))
			var down := UIStyle.button("%d%s → %d%s" % [
				int(_homestead.get("seed_exchange_out")), str(crop.get("name", cid)),
				down_out, _crop_name(prev_id),
			], UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 20)
			down.custom_minimum_size = Vector2(210, 70)
			down.tooltip_text = "高階換低階：1 個換 %d 個" % down_out
			down.pressed.connect(func() -> void: _exchange_down(cid))
			row.add_child(down)

	return row


## 作物 id → 顯示名稱（交換鍵要寫種子名才看得出換什麼）。
func _crop_name(crop_id: String) -> String:
	var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(crop_id, {}) as Dictionary
	return str(crop.get("name", crop_id))


func _buy(cid: String) -> void:
	var result: Dictionary = _homestead.call("buy_seed", cid, 1) as Dictionary
	if not bool(result.get("ok", false)):
		UIBridge.toast(self, str(result.get("reason", "無法購買")))
		return
	UIBridge.toast(self, "買到 1 個種子（%d 金幣）" % int(result.get("paid", 0)))
	_render()


func _exchange_up(cid: String) -> void:
	var result: Dictionary = _homestead.call("exchange_seeds", cid) as Dictionary
	if not bool(result.get("ok", false)):
		UIBridge.toast(self, str(result.get("reason", "無法兌換")))
		return
	var to_id := str(result.get("to", ""))
	var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(to_id, {}) as Dictionary
	UIBridge.toast(self, "換到「%s」種子 ×%d" % [
		str(crop.get("name", to_id)), int(_homestead.get("seed_exchange_out"))])
	_render()


func _exchange_down(cid: String) -> void:
	var result: Dictionary = _homestead.call("exchange_seeds_down", cid) as Dictionary
	if not bool(result.get("ok", false)):
		UIBridge.toast(self, str(result.get("reason", "無法兌換")))
		return
	var to_id := str(result.get("to", ""))
	var crop: Dictionary = (_homestead.get("crop_by_id") as Dictionary).get(to_id, {}) as Dictionary
	UIBridge.toast(self, "換回「%s」種子 ×%d（折損 1 個）" % [
		str(crop.get("name", to_id)), int(result.get("gained", 0))])
	_render()
