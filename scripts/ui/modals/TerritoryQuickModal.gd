class_name TerritoryQuickModal
extends UIModal

## ============================================================================
## TerritoryQuickModal.gd — 戰鬥頁的「地盤」輕量子入口
##
## 目的：不用離開戰鬥頁就能看一眼地盤狀態，並直接做 1～2 步操作
## （搶最近的空地／收成／跳去完整地盤頁）。
## 判定全部在 TerritorySystem，這裡只挑目標格與派發點擊，不重寫規則。
## ============================================================================

var _territory: Node = null
var _status_label: Label = null
var _claim_label: Label = null
var _claim_btn: Button = null
var _collect_btn: Button = null


func _build_content(box: VBoxContainer) -> void:
	_territory = get_node_or_null("/root/TerritorySystem")
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.title("地盤", 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_status_label = UIStyle.label("", 26, UIStyle.TEXT_DARK)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_status_label)

	_claim_label = UIStyle.label("", 26, UIStyle.TEXT_DARK)
	_claim_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_claim_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_claim_label)

	_claim_btn = UIStyle.button("搶最近的空地", UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	_claim_btn.pressed.connect(_on_claim_pressed)
	box.add_child(_claim_btn)

	_collect_btn = UIStyle.button("收成", UIStyle.GOLD, UIStyle.TEXT_DARK, 30)
	_collect_btn.pressed.connect(_on_collect_pressed)
	box.add_child(_collect_btn)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	add_secondary_button(box, "前往完整地盤", func() -> void:
		var root := get_node_or_null("/root/UIRoot")
		if root != null and root.has_method("goto_page"):
			root.call("goto_page", "territory")
	)

	_refresh()


func _nearest_claimable() -> Vector2i:
	if _territory == null:
		return Vector2i(-1, -1)
	var w := int(_territory.get("width"))
	var h := int(_territory.get("height"))
	var ox := int(_territory.get("start_x"))
	var oy := int(_territory.get("start_y"))
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y: int in range(h):
		for x: int in range(w):
			if not bool(_territory.call("is_claimable", x, y)):
				continue
			var d := absi(x - ox) + absi(y - oy)
			if d < best_d:
				best_d = d
				best = Vector2i(x, y)
	return best


func _refresh() -> void:
	if _territory == null:
		_status_label.text = "地盤系統尚未就緒。"
		return

	var seconds := int(_territory.call("seconds_left_in_season"))
	var owned := int(_territory.call("get_owned_count"))
	var total := int(_territory.call("get_total_cells"))
	_status_label.text = "第 %d 季　剩餘 %s　已有 %d / %d 格" % [
		int((_territory.call("get_season_info") as Dictionary).get("index", 0)) + 1,
		_fmt_time(seconds), owned, total,
	]

	var cell := _nearest_claimable()
	if cell.x < 0:
		_claim_label.text = "目前沒有相鄰可佔領的空地。"
		_claim_btn.disabled = true
		UIStyle.apply_button_style(_claim_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)
	else:
		var check: Dictionary = _territory.call("can_claim", cell.x, cell.y) as Dictionary
		if bool(check.get("ok", false)):
			_claim_label.text = "最近空地：(%d, %d)　金幣 %d" % [cell.x, cell.y, int(check.get("cost", 0))]
			_claim_btn.disabled = false
			UIStyle.apply_button_style(_claim_btn, UIStyle.MINT, UIStyle.TEXT_DARK, true)
		else:
			_claim_label.text = "最近空地：(%d, %d)　%s" % [
				cell.x, cell.y, str(check.get("reason", "目前無法佔領"))]
			_claim_btn.disabled = true
			UIStyle.apply_button_style(_claim_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, true)

	var pending: Dictionary = _territory.call("get_pending_output") as Dictionary
	var collectible := false
	for key: Variant in pending.keys():
		if int(pending[key]) > 0:
			collectible = true
			break
	_collect_btn.disabled = not collectible
	UIStyle.apply_button_style(_collect_btn,
		UIStyle.GOLD if collectible else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if collectible else UIStyle.TEXT_MUTED, true)


func _on_claim_pressed() -> void:
	if _territory == null:
		return
	var cell := _nearest_claimable()
	if cell.x < 0:
		return
	var result: Dictionary = _territory.call("claim", cell.x, cell.y) as Dictionary
	if not bool(result.get("ok", false)):
		toast_center(str(result.get("reason", "無法佔領")))
		_refresh()
		return
	toast_center("佔領 (%d, %d) 成功（金幣 -%d）" % [cell.x, cell.y, int(result.get("cost", 0))])
	_refresh()


func _on_collect_pressed() -> void:
	if _territory == null:
		return
	var result: Dictionary = _territory.call("collect_passive") as Dictionary
	if not bool(result.get("ok", false)):
		toast_center(str(result.get("reason", "無法收成")))
		_refresh()
		return
	var parts: Array[String] = []
	var gained: Dictionary = result.get("gained", {}) as Dictionary
	for key: Variant in gained.keys():
		parts.append("%s +%d" % [ResourceNames.short(str(key)), int(gained[key])])
	toast_center("收成　" + "　".join(parts))
	_refresh()


func toast_center(text: String) -> void:
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_toast"):
		root.call("show_toast", text)


func _fmt_time(seconds: int) -> String:
	var s := maxi(0, seconds)
	var h := s / 3600
	var m := (s % 3600) / 60
	return "%d 小時 %d 分" % [h, m] if h > 0 else "%d 分" % m
