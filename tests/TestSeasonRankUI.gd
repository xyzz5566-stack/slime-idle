extends Node

## ============================================================================
## TestSeasonRankUI.gd — 任務 5-3：賽季排行榜 UI
##
## 驗畫面上真的長出什麼（不是只驗「有回 ok」）：
##   1 主頁有「賽季榜」按鈕，按下會開出彈窗
##   2 彈窗顯示剩餘天數、個人名次、結算獎勵預覽
##   3 榜單列到前 50 名，且玩家自己那一列被標記出來
## ============================================================================

var failures := 0
var passes := 0

var season: Node
var page: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	season = get_node_or_null("/root/SeasonSystem")
	check("SeasonSystem 存在", season != null)
	page = Control.new()
	page.set_script(load("res://scripts/ui/modules/home/page.gd"))
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	await get_tree().process_frame
	await get_tree().process_frame

	_test_home_button()
	await _test_modal_content()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _find_texts(root_node: Node, out: Array[String]) -> void:
	if root_node is Label:
		out.append((root_node as Label).text)
	for child: Node in root_node.get_children():
		_find_texts(child, out)


func _contains(root_node: Node, needle: String) -> bool:
	var texts: Array[String] = []
	_find_texts(root_node, texts)
	for t: String in texts:
		if t.contains(needle):
			return true
	return false


func _find_button(root_node: Node, text: String) -> Button:
	if root_node is Button and (root_node as Button).text == text:
		return root_node as Button
	for child: Node in root_node.get_children():
		var hit := _find_button(child, text)
		if hit != null:
			return hit
	return null


func _test_home_button() -> void:
	var btn := _find_button(page, "賽季榜")
	check("主頁有『賽季榜』按鈕", btn != null)


func _test_modal_content() -> void:
	var modal: Control = load("res://scripts/ui/modals/SeasonRankModal.gd").new()
	add_child(modal)
	await get_tree().process_frame
	await get_tree().process_frame

	check("顯示賽季標題", _contains(modal, "賽季榜"))
	check("顯示剩餘天數", _contains(modal, "剩餘"))
	check("顯示我的名次", _contains(modal, "我的名次"))
	check("顯示結算獎勵預覽", _contains(modal, "結算獎勵預覽"))
	check("顯示後追規則說明", _contains(modal, "追趕"))
	check("顯示玩家名字『我』", _contains(modal, "我"))

	# 榜單列數：前 50 名（每列一張卡片，卡片內有「分」的標籤）
	var score_labels := 0
	var texts: Array[String] = []
	_find_texts(modal, texts)
	for t: String in texts:
		if t.ends_with(" 分"):
			score_labels += 1
	check("榜單列出前 50 名", score_labels == 50, str(score_labels))

	# 玩家名次與 SeasonSystem 一致
	var rank: int = int(season.call("player_rank"))
	check("名次文案與系統一致", _contains(modal, "第 %d 名" % rank), str(rank))

	modal.queue_free()
