extends Node

## ============================================================================
## TestGuideUI.gd — 主頁最上方的新手主線任務條（冒煙測試）
##
## 驗畫面上真的長出什麼：
##   1 首頁最上面有主線任務條，顯示步驟編號、名稱、進度與獎勵
##   2 未完成時按鈕是「前往」，點擊會帶到目標分頁
##   3 達標後按鈕變「領取獎勵」，點擊領獎並推進下一步
##   4 8 步全部領完，任務條自動隱藏
## ============================================================================

var failures := 0
var passes := 0

var guide: Node
var page: Control
var banner: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	guide = get_node_or_null("/root/GuideSystem")
	check("GuideSystem 存在", guide != null)
	if guide == null:
		_finish()
		return

	guide.call("reset_all")
	page = Control.new()
	page.set_script(load("res://scripts/ui/modules/home/page.gd"))
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	await get_tree().process_frame
	await get_tree().process_frame

	_test_banner_exists()
	await _test_claim_and_advance()
	_test_hide_when_finished()
	_finish()


func _finish() -> void:
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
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


func _test_banner_exists() -> void:
	print("--- 任務條顯示 ---")
	banner = page.get("_guide_banner") as Control
	check("首頁有主線任務條", banner != null)
	if banner == null:
		return
	check("任務條可見", banner.visible)

	var step: Dictionary = guide.call("current_step") as Dictionary
	var title := str(step.get("title", ""))
	check("顯示第一步名稱", _contains(banner, title), title)
	check("顯示步數 1/8", _contains(banner, "1/8"))
	check("顯示獎勵", _contains(banner, "獎勵"))
	check("顯示進度 0/3", _contains(banner, "0/3"))

	var bar := _find_progress(banner)
	check("有進度條", bar != null)

	# 最上方：任務條必須是內容欄第一個子節點。
	var column := page.call("content") as Control
	var first: Node = column.get_child(0) if column != null and column.get_child_count() > 0 else null
	check("任務條在第一個位置", first == banner)

	check("未完成按鈕為前往", _find_button(banner, "前往") != null)


func _find_progress(root_node: Node) -> ProgressBar:
	if root_node is ProgressBar:
		return root_node as ProgressBar
	for child: Node in root_node.get_children():
		var hit := _find_progress(child)
		if hit != null:
			return hit
	return null


func _test_claim_and_advance() -> void:
	print("--- 領取獎勵 ---")
	var first: Dictionary = guide.call("current_step") as Dictionary
	check("第一步是釣魚", str(first.get("page", "")) == "fishing", str(first.get("page", "")))

	# 模擬釣滿 3 條魚。
	var fishing := get_node_or_null("/root/FishingSystem")
	fishing.set("total_fish_caught", 3)
	banner.call("refresh")
	await get_tree().process_frame

	var claim_btn := _find_button(banner, "領取獎勵")
	check("達標後按鈕變領取獎勵", claim_btn != null)
	check("進度條填滿", is_equal_approx(_find_progress(banner).value, 1.0))

	claim_btn.pressed.emit()
	await get_tree().process_frame

	var second: Dictionary = guide.call("current_step") as Dictionary
	check("領獎後推進到第二步", str(second.get("page", "")) == "farm", str(second.get("page", "")))
	check("第二步名稱已更新", _contains(banner, str(second.get("title", ""))))
	check("回到前往按鈕", _find_button(banner, "前往") != null)
	check("有漸淡提示節點", _find_fade_label() != null)


func _find_fade_label() -> Label:
	for child: Node in banner.get_children():
		if child is Label and child.get("text") != null and str((child as Label).text).contains("領取成功"):
			return child as Label
	return null


func _test_hide_when_finished() -> void:
	print("--- 全部完成隱藏 ---")
	guide.call("complete_all")
	banner.call("refresh")
	check("8 步全領完後任務條隱藏", not banner.visible)

	guide.call("reset_all")
	banner.call("refresh")
	check("重置後任務條回來", banner.visible)
