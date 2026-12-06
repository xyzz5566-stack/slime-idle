extends UIPage

## ============================================================================
## daily/page.gd — 每日任務頁
##
## 分數制：四項任務各 25 分，總分 100。里程碑 20 / 40 / 60 各給一個
## 「自選材料寶箱」（玩家挑一種材料），100 分才給愛心幣。
## 任務本身不再逐項領取 —— 進度一到就自動算分，少一次點擊也少一次疑惑。
##
## 只呼叫 DailySystem：分數、里程碑、寶箱選項都由系統判斷，頁面不自己算。
## ============================================================================

var _daily: Node = null

## quest_id -> {bar, progress_label, points_label}
var _rows: Dictionary = {}
## milestone_id -> {button, pick_button, pick_label}
var _ms_rows: Dictionary = {}
## 每個寶箱目前選到的材料 id（預設第一種）。
var _pick: Dictionary = {}

var _score_label: Label = null
var _score_bar: ProgressBar = null
var _hint_label: Label = null
var _login_label: Label = null
var _card_label: Label = null
var _card_button: Button = null
var _list_box: VBoxContainer = null
var _ms_box: VBoxContainer = null


func _build_body() -> void:
	_daily = get_node_or_null("/root/DailySystem")

	build_header()

	if _daily == null:
		content().add_child(UIStyle.label("每日任務系統未就緒", 30, UIStyle.CORAL))
		return

	content().add_child(_build_summary_card())
	content().add_child(_build_milestone_card())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 12)
	scroll.add_child(_list_box)

	_rebuild_rows()
	_rebuild_milestones()


# ============================================================================
# 上方摘要（分數 + 登入 + 月卡）
# ============================================================================

func _build_summary_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	_score_label = UIStyle.label("今日任務　0 / 100 分", 32, UIStyle.GOLD)
	box.add_child(_score_label)

	_score_bar = ProgressBar.new()
	_score_bar.min_value = 0.0
	_score_bar.max_value = 100.0
	_score_bar.value = 0.0
	_score_bar.show_percentage = false
	_score_bar.custom_minimum_size = Vector2(0, 18)
	box.add_child(_score_bar)

	_hint_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_hint_label)

	_login_label = UIStyle.label("", 22, UIStyle.MINT)
	_login_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_login_label)

	# 月卡：一列顯示狀態 + 購買按鈕。
	var card_row := HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 12)
	box.add_child(card_row)

	_card_label = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	_card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_row.add_child(_card_label)

	# 月卡是需現金（或大量愛心幣）的特權商品：依 owner 規則統一在「商店」購買，
	# 每日頁只顯示狀態與一顆「去商店」的導引鍵。
	_card_button = UIStyle.button("去商店", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	_card_button.custom_minimum_size = Vector2(150, 68)
	_card_button.pressed.connect(_on_go_shop)
	card_row.add_child(_card_button)

	return card


# ============================================================================
# 里程碑（20 / 40 / 60 寶箱、100 愛心幣）
# ============================================================================

func _build_milestone_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 18)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	box.add_child(UIStyle.title("分數獎勵", 30, UIStyle.GOLD))

	_ms_box = VBoxContainer.new()
	_ms_box.add_theme_constant_override("separation", 10)
	box.add_child(_ms_box)

	return card


func _rebuild_milestones() -> void:
	if _ms_box == null or _daily == null:
		return
	for child in _ms_box.get_children():
		_ms_box.remove_child(child)
		child.queue_free()
	_ms_rows.clear()

	var list: Array = _daily.call("get_milestones") as Array
	var choices: Array = _daily.call("get_box_choices") as Array
	var amount := int(_daily.call("get_box_amount"))

	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var ms: Dictionary = item as Dictionary
		var mid := str(ms.get("id", ""))
		var is_box := str(ms.get("kind", "")) == "material_box"

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		info.add_child(UIStyle.label(str(ms.get("title", mid)), 24, UIStyle.TEXT_LIGHT))
		var sub := str(ms.get("desc", ""))
		if is_box:
			var boxes := maxi(1, int(ms.get("boxes", 1)))
			# 第三個數字是「總共拿幾個」，原本誤用了單箱數量 amount，
			# 40 分那列會顯示成「10 個 × 2 箱 = 10」，跟實際入袋的 20 不符。
			sub += "　（每箱 %d 個 × %d 箱 = 共 %d）" % [amount, boxes, amount * boxes]
		info.add_child(UIStyle.label(sub, 20, UIStyle.TEXT_MUTED))

		var entry: Dictionary = {}

		if is_box:
			# 材料自選鈕：點一下循環切換，買之前就決定要哪一種。
			var pick := ""
			if _pick.has(mid):
				pick = str(_pick[mid])
			elif not choices.is_empty():
				pick = str((choices[0] as Dictionary).get("id", ""))
			_pick[mid] = pick

			var pick_btn := UIStyle.button(_choice_name(pick), UIStyle.BG_PANEL, UIStyle.TEXT_LIGHT, 20)
			pick_btn.custom_minimum_size = Vector2(150, 68)
			pick_btn.pressed.connect(_on_cycle_pick.bind(mid))
			row.add_child(pick_btn)
			entry["pick_button"] = pick_btn

		var btn := UIStyle.button("領取", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
		btn.custom_minimum_size = Vector2(120, 68)
		btn.pressed.connect(_on_claim_milestone.bind(mid))
		row.add_child(btn)
		entry["button"] = btn

		_ms_box.add_child(row)
		_ms_rows[mid] = entry


func _choice_name(material_id: String) -> String:
	var db := get_node_or_null("/root/ResourceDB")
	if db != null and db.has_method("has") and bool(db.call("has", material_id)):
		return ResourceNames.short(material_id)
	return material_id


func _on_cycle_pick(milestone_id: String) -> void:
	var choices: Array = _daily.call("get_box_choices") as Array
	if choices.is_empty():
		return
	var cur := str(_pick.get(milestone_id, ""))
	var idx := 0
	for i in range(choices.size()):
		if str((choices[i] as Dictionary).get("id", "")) == cur:
			idx = i
			break
	idx = (idx + 1) % choices.size()
	var next_id := str((choices[idx] as Dictionary).get("id", ""))
	_pick[milestone_id] = next_id
	var row: Dictionary = _ms_rows.get(milestone_id, {})
	if row.has("pick_button"):
		var b: Button = row["pick_button"]
		b.text = _choice_name(next_id)


# ============================================================================
# 任務列
# ============================================================================

func _rebuild_rows() -> void:
	if _list_box == null:
		return
	# remove_child 再 queue_free：queue_free 是延後的，直接排隊會讓下一輪
	# 的 get_child_count() 還看到舊節點（重建時數量對不上）。
	for child in _list_box.get_children():
		_list_box.remove_child(child)
		child.queue_free()
	_rows.clear()

	if _daily == null:
		return

	var states: Array = _daily.call("get_all_states") as Array
	for item: Variant in states:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var state: Dictionary = item as Dictionary
		_list_box.add_child(_build_row(state))


func _build_row(state: Dictionary) -> Control:
	var quest_id := str(state.get("id", ""))
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	info.add_child(UIStyle.label(str(state.get("title", quest_id)), 26, UIStyle.TEXT_LIGHT))

	var desc := str(state.get("desc", ""))
	if not desc.is_empty():
		var desc_label := UIStyle.label(desc, 20, UIStyle.TEXT_MUTED)
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc_label)

	var progress_label := UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	info.add_child(progress_label)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = float(maxi(1, int(state.get("target", 1))))
	bar.value = float(int(state.get("current", 0)))
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	info.add_child(bar)

	var points_label := UIStyle.label("", 22, UIStyle.MINT)
	points_label.custom_minimum_size = Vector2(120, 0)
	points_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(points_label)

	_rows[quest_id] = {
		"bar": bar,
		"progress": progress_label,
		"points": points_label,
	}

	return card


# ============================================================================
# 互動
# ============================================================================

func _on_claim_milestone(milestone_id: String) -> void:
	if _daily == null:
		return
	var pick := str(_pick.get(milestone_id, ""))
	var result: Dictionary
	if pick.is_empty():
		result = _daily.call("claim_milestone", milestone_id) as Dictionary
	else:
		result = _daily.call("claim_milestone", milestone_id, pick) as Dictionary

	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法領取")))
		return
	toast("已領取：%s" % _summary_of(result.get("reward", {})))
	_refresh()


## 倍率顯示：2.0 印成 2、2.5 印成 2.5。
func _fmt_mult(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else ("%.1f" % v)


## 月卡購買移到商店頁：這裡只負責帶玩家過去。
func _on_go_shop() -> void:
	var root := get_tree().get_first_node_in_group("ui_root")
	if root != null and root.has_method("goto_page"):
		root.call("goto_page", "shop")
	else:
		toast("找不到商店頁")


## 月卡是愛心幣單筆最大支出，先確認再扣。
func _on_buy_card() -> void:
	if _daily == null:
		return
	var card: Dictionary = _daily.call("get_card_state") as Dictionary
	var price := int(card.get("price", 0))
	var days := int(card.get("duration_days", 30))
	if price <= 0:
		_do_buy_card()
		return
	if gm() == null or not bool(gm().call("has_resources", {"heart_coins": price})):
		toast("愛心幣不足（需要 %d）" % price)
		return
	confirm_hearts(
		"購買月卡",
		["%d 天份月卡" % days, "期間愛心幣加倍，每日再額外發放。"],
		price,
		_do_buy_card
	)


func _do_buy_card() -> void:
	if _daily == null:
		return
	var result: Dictionary = _daily.call("buy_card") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法購買")))
		return
	toast("月卡開通！每日愛心幣加倍")
	_refresh()


func _summary_of(reward: Variant) -> String:
	if typeof(reward) != TYPE_DICTIONARY:
		return "—"
	var dict: Dictionary = reward
	var parts: Array[String] = []
	for key: Variant in dict.keys():
		var amount := int(dict[key])
		if amount <= 0:
			continue
		parts.append("%d %s" % [amount, _resource_name(str(key))])
	if parts.is_empty():
		return "—"
	return "、".join(parts)


func _resource_name(key: String) -> String:
	if _db_has(key):
		return ResourceNames.short(key)
	return key


func _db_has(key: String) -> bool:
	var db := get_node_or_null("/root/ResourceDB")
	if db == null or not db.has_method("has"):
		return false
	return bool(db.call("has", key))


func _connect_signals() -> void:
	if _daily == null:
		return
	if _daily.has_signal("daily_changed"):
		_daily.connect("daily_changed", _on_daily_changed)
	if _daily.has_signal("quest_completed"):
		_daily.connect("quest_completed", _on_quest_completed)
	if _daily.has_signal("login_reward"):
		_daily.connect("login_reward", _on_login_reward)


func _on_daily_changed() -> void:
	_refresh()


func _on_quest_completed(_id: String, title: String) -> void:
	toast("任務完成：%s" % title)


func _on_login_reward(reward: Dictionary, streak: int) -> void:
	toast("登入禮（連續 %d 天）：%s" % [streak, _summary_of(reward)])


func _refresh() -> void:
	if _daily == null:
		return

	var states: Array = _daily.call("get_all_states") as Array

	# 任務數量可能隨資料改動，數量不符就直接重建。
	if states.size() != _rows.size():
		_rebuild_rows()
	# 里程碑同理。
	if _ms_rows.size() != (_daily.call("get_milestones") as Array).size():
		_rebuild_milestones()

	for item: Variant in states:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var state: Dictionary = item as Dictionary
		var quest_id := str(state.get("id", ""))
		if not _rows.has(quest_id):
			continue

		var row: Dictionary = _rows[quest_id]
		var target := maxi(1, int(state.get("target", 1)))
		var current := int(state.get("current", 0))
		var done := bool(state.get("done", false))
		var points := int(state.get("points", 0))
		var earned := int(round(float(points) * float(current) / float(target)))

		var bar: ProgressBar = row["bar"]
		bar.max_value = float(target)
		bar.value = float(current)
		# 完成後整條轉綠色，一眼看得出哪幾項結束了。
		bar.modulate = UIStyle.MINT if done else Color(1, 1, 1, 1)

		var progress_label: Label = row["progress"]
		progress_label.text = "%d / %d%s" % [current, target, "　已完成" if done else ""]
		progress_label.add_theme_color_override(
			"font_color", UIStyle.MINT if done else UIStyle.TEXT_MUTED
		)

		var points_label: Label = row["points"]
		points_label.text = "%d / %d 分" % [earned, points]
		points_label.add_theme_color_override(
			"font_color", UIStyle.GOLD if done else UIStyle.TEXT_MUTED
		)

	# 分數摘要
	var score := int(_daily.call("get_score"))
	var max_score := int(_daily.call("get_max_score"))
	if _score_label != null:
		_score_label.text = "今日任務　%d / %d 分" % [score, max_score]
	if _score_bar != null:
		_score_bar.max_value = float(maxi(1, max_score))
		_score_bar.value = float(score)

	var completed := int(_daily.call("completed_count"))
	var total := states.size()
	if _hint_label != null:
		if total > 0 and score >= max_score:
			_hint_label.text = "今天滿分了，明天 00:00 重置。"
		else:
			_hint_label.text = "20 / 40 / 60 分給 1 / 2 / 3 個材料寶箱，滿分 %d 給 8 心。目前 %d / %d 項。" % [
				max_score, completed, total,
			]

	# 登入禮
	if _login_label != null:
		var login: Dictionary = _daily.call("get_login_state") as Dictionary
		if login.is_empty():
			_login_label.visible = false
		else:
			_login_label.visible = true
			var streak := int(login.get("streak", 0))
			var cap := int(login.get("streak_cap", 1))
			var cycle := int(login.get("cycle_days", 30))
			var got := _summary_of(login.get("reward", {}))
			var card_txt := "（月卡加倍中）" if bool(login.get("card_active", false)) else ""
			if bool(login.get("claimed_today", false)):
				_login_label.text = "登入禮已發　連續 %d 天 / %d（上限 %d）　今天 %s%s" % [
					streak, cycle, cap, got, card_txt,
				]
			else:
				_login_label.text = "登入禮　連續 %d 天　今天可拿 %s%s" % [streak, got, card_txt]

	# 月卡
	if _card_label != null and _card_button != null:
		var card: Dictionary = _daily.call("get_card_state") as Dictionary
		var active := bool(card.get("active", false))
		var price := int(card.get("price", 0))
		var days := int(card.get("duration_days", 30))
		var mult := float(card.get("multiplier", 2.0))
		var daily := int(card.get("daily_heart_coins", 0))
		var twd := int(card.get("price_twd", 0))
		if active:
			var left := int(card.get("days_left", 0))
			_card_label.text = "月卡剩 %d 天　愛心幣 ×%s　每日再 +%d" % [left, _fmt_mult(mult), daily]
			_card_button.text = "去商店"
		else:
			# 標價以新台幣為主（商店售價）；下方括號才是遊戲內愛心幣價，
			# 讓不想花錢的玩家知道「不付錢也買得到」。
			if twd > 0:
				_card_label.text = "月卡　NT$%d / %d 天（或 %d 愛心幣）　愛心幣 ×%s、每日 +%d" % [
					twd, days, price, _fmt_mult(mult), daily,
				]
			else:
				_card_label.text = "月卡　%d 愛心幣 / %d 天　愛心幣 ×%s、每日 +%d" % [
					price, days, _fmt_mult(mult), daily,
				]
			_card_button.text = "去商店"
		# 導引鍵永遠可點（沒錢也該看得到商品與價格），不再依餘額壓暗。
		UIStyle.apply_button_style(_card_button, UIStyle.GOLD, UIStyle.TEXT_DARK, false)
		_card_button.disabled = false

	# 里程碑按鈕
	for item: Variant in (_daily.call("get_milestones") as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var ms: Dictionary = item as Dictionary
		var mid := str(ms.get("id", ""))
		if not _ms_rows.has(mid):
			continue
		var entry: Dictionary = _ms_rows[mid]
		var btn: Button = entry["button"]
		var reached := bool(ms.get("reached", false))
		var claimed := bool(ms.get("claimed", false))
		if claimed:
			btn.text = "已領取"
			btn.disabled = true
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED, false)
		elif reached:
			btn.text = "領取"
			btn.disabled = false
			UIStyle.apply_button_style(btn, UIStyle.MINT, UIStyle.TEXT_DARK, false)
		else:
			btn.text = "差 %d 分" % maxi(0, int(ms.get("at", 0)) - score)
			btn.disabled = true
			UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, false)
		if entry.has("pick_button"):
			var pb: Button = entry["pick_button"]
			pb.disabled = claimed


func _gm_has(key: String, amount: int) -> bool:
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not gm.has_method("has_resources"):
		return false
	return bool(gm.call("has_resources", {key: amount}))
