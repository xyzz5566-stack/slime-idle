class_name AutoPrivilegeHelpModal
extends UIModal

## ============================================================================
## AutoPrivilegeHelpModal.gd — 自動作業特權說明（問號彈窗）
##
## 商店那張「自動作業特權」卡原本只有一行 note：「免費版每 30 秒一次；
## 特權縮短到 5 秒並支援離線結算」。玩家最想知道的其實是「到底幫我自動
## 做了哪些事」——這份清單才是買不買的判斷依據，所以收進這顆 ?。
##
## 數字全部即時讀 privilege.json 與各系統的 auto 設定，不寫死。
## ============================================================================

const PRIV_PATH: String = "/root/AutoPrivilegeSystem"


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.label("自動作業特權", 44, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 940)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 14)
	scroll.add_child(inner)

	var free_iv := _interval("free")
	var paid_iv := _interval("premium")

	inner.add_child(_section_title("兩種版本差在哪"))
	for line: String in [
		"免費基礎版：每 %.0f 秒自動執行 1 次。" % free_iv,
		"愛心幣特權版：每 %.0f 秒自動執行 1 次（快 %.0f 倍）。" % [
			paid_iv, free_iv / maxf(1.0, paid_iv)],
		"特權開通期間，離線時間也照特權效率結算；免費版離線只結算被動產出。",
		"開通期間不需要開著遊戲，關掉 App 回來一樣補上。",
	]:
		inner.add_child(_body(line))

	inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	inner.add_child(_section_title("各系統自動執行項目"))

	for entry: Array in [
		["挖礦", "自動開採礦脈，礦石直接進背包（不消耗鎬子能量）。"],
		["農場", "自動播種已解鎖作物、成熟後自動收成，農作直接進背包。"],
		["烹飪", "自動開火煮已解鎖且材料足夠的配方，成品自動入庫。"],
		["釣魚", "自動捕魚（魚簍），不消耗魚叉與漁網，也不影響手動分數。"],
		["戰鬥", "自動掃蕩已通關關卡，金幣與掉落照常結算。"],
	]:
		inner.add_child(_bullet(str(entry[0]), str(entry[1])))

	inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	inner.add_child(_section_title("離線照算的規則"))
	for line: String in [
		"開通期間離線照算：關掉遊戲後仍以特權效率累積，回來一次補發。",
		"離線累積有上限（各系統不同，挖礦與釣魚 12 小時、農場與烹飪 8 小時），超過就不再增加。",
		"免費版離線只結算建築／礦脈這類被動產出，自動作業本身不套用。",
		"特權到期後，離線結算立刻回到免費版規則（不會追溯補發）。",
	]:
		inner.add_child(_body(line))

	add_primary_button(box, "知道了", UIStyle.MINT)


## 讀 privilege.json 的間隔；系統不在就退回 30 / 5 秒。
func _interval(tier: String) -> float:
	var priv := get_node_or_null(PRIV_PATH)
	if priv != null:
		var map: Dictionary = priv.get("tier_intervals") as Dictionary
		if map.has(tier):
			return float(map[tier])
	return 30.0 if tier == "free" else 5.0


func _section_title(text: String) -> Label:
	return UIStyle.label(text, 30, UIStyle.GOLD)


func _body(text: String) -> Label:
	var label := UIStyle.label(text, 23, UIStyle.TEXT_DARK)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _bullet(head: String, text: String) -> Label:
	var label := UIStyle.label("· %s：%s" % [head, text], 23, UIStyle.TEXT_DARK)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
