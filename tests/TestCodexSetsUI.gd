extends Node

## ============================================================================
## TestCodexSetsUI.gd — 任務 4-2：圖鑑套裝 UI（進度條＋加成總覽面板）
##
## 驗畫面上真的長出什麼：
##   1 套裝面板列出「這一分頁」的套裝，不會把別分類的混進來
##   2 進度條數值 = have/need，且與 set_progress() 同一份資料
##   3 達標後進度文字與「已啟動」字樣出現
##   4 加成總覽面板顯示總加成與各套裝明細
## ============================================================================

var failures := 0
var passes := 0

var codex: Node
var page: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	codex = get_node_or_null("/root/CodexSystem")
	check("CodexSystem 存在", codex != null)
	if codex == null:
		_finish()
		return
	var script: Script = load("res://scripts/ui/modules/codex/page.gd")
	page = Control.new()
	page.set_script(script)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	await get_tree().process_frame
	await get_tree().process_frame

	_test_progress_api()
	await _test_panel_rows()
	await _test_active_state()
	await _test_bonus_modal()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _clear_all() -> void:
	for category: String in ["fish", "ore", "recipe", "seed"]:
		var block: Dictionary = codex.call("category_entries", category) as Dictionary
		var unlocked: Dictionary = codex.get("unlocked") as Dictionary
		for item: Variant in (block.get("entries", []) as Array):
			unlocked.erase(str((item as Dictionary).get("id", "")))
	codex.call("refresh")


func _first_ids(category: String, count: int) -> Array[String]:
	var block: Dictionary = codex.call("category_entries", category) as Dictionary
	var out: Array[String] = []
	for item: Variant in (block.get("entries", []) as Array):
		if out.size() >= count:
			break
		out.append(str((item as Dictionary).get("id", "")))
	return out


func _unlock(ids: Array[String]) -> void:
	var unlocked: Dictionary = codex.get("unlocked") as Dictionary
	for id: String in ids:
		unlocked[id] = true
	codex.call("refresh")


func _progress_of(set_id: String) -> Dictionary:
	for raw: Variant in (codex.call("set_progress") as Array):
		var st: Dictionary = raw as Dictionary
		if str(st.get("id", "")) == set_id:
			return st
	return {}


func _test_progress_api() -> void:
	_clear_all()
	var all_sets: Array = codex.call("set_progress") as Array
	check("set_progress 回傳所有套裝", all_sets.size() >= 8, str(all_sets.size()))
	var need_ok := true
	var ratio_ok := true
	for raw: Variant in all_sets:
		var st: Dictionary = raw as Dictionary
		if int(st.get("need", 0)) <= 0:
			need_ok = false
		var ratio := float(st.get("ratio", -1.0))
		if ratio < 0.0 or ratio > 1.0:
			ratio_ok = false
	check("每組套裝都有 need > 0", need_ok)
	check("ratio 都在 0..1", ratio_ok)


func _rows() -> Array:
	var box: VBoxContainer = page.get("_sets_box") as VBoxContainer
	if box == null:
		return []
	var out: Array = []
	for child in box.get_children():
		if child is VBoxContainer:
			out.append(child)
	return out


func _parts(row: Control) -> Dictionary:
	var out := {"name": "", "progress": "", "bonus": "", "bar": null, "active": false}
	for node in _walk(row):
		match str(node.name):
			"SetName":
				out["name"] = (node as Label).text
			"SetProgress":
				out["progress"] = (node as Label).text
			"SetBonus":
				out["bonus"] = (node as Label).text
				out["active"] = String((node as Label).text).begins_with("已啟動")
			"SetBar":
				out["bar"] = node as ProgressBar
	return out


func _walk(node: Node) -> Array:
	var out: Array = [node]
	for child in node.get_children():
		out.append_array(_walk(child))
	return out


func _test_panel_rows() -> void:
	_clear_all()
	page.call("_on_tab", "fish")
	await get_tree().process_frame
	var rows := _rows()
	check("魚類分頁有套裝列", rows.size() > 0, str(rows.size()))

	var fish_sets: Array = codex.call("set_progress") as Array
	var fish_ids: Dictionary = {}
	for raw: Variant in fish_sets:
		var st: Dictionary = raw as Dictionary
		# 魚類分頁 = 新式 require_category:fish 的階梯套裝
		# ＋舊式 require_domain:fish 的「生態全圖鑑・漁場」。
		if str(st.get("category", "")) == "fish" or str(st.get("domain", "")) == "fish":
			fish_ids[str(st.get("id", ""))] = st
	check("魚類有 2 組以上", fish_ids.size() >= 2, str(fish_ids.size()))
	check("面板列數等於魚類套裝數", rows.size() == fish_ids.size(),
		"%d vs %d" % [rows.size(), fish_ids.size()])

	var bars_ok := true
	var progress_ok := true
	for row: Control in rows:
		var parts := _parts(row)
		var bar: ProgressBar = parts["bar"] as ProgressBar
		if bar == null:
			bars_ok = false
			continue
		if not str(parts["progress"]).contains("/"):
			progress_ok = false
	check("每列都有進度條", bars_ok)
	check("每列都有 x/y 進度文字", progress_ok)

	# 別的分類不能混進魚類分頁。
	var all_fish := true
	for row2: Control in rows:
		var nm := str(_parts(row2)["name"])
		var matched := false
		for sid: Variant in fish_ids.keys():
			if str((fish_ids[sid] as Dictionary).get("name", "")) == nm:
				matched = true
		if not matched:
			all_fish = false
	check("魚類分頁不含其他分類套裝", all_fish)


func _test_active_state() -> void:
	_clear_all()
	# 取魚類第一組的門檻，解鎖到剛好達標。
	var first: Dictionary = {}
	for raw: Variant in (codex.call("set_progress") as Array):
		var st: Dictionary = raw as Dictionary
		if str(st.get("category", "")) == "fish":
			first = st
			break
	if first.is_empty():
		check("有魚類套裝可驗", false)
		return
	var need := int(first.get("need", 0))
	_unlock(_first_ids("fish", need))
	page.call("_on_tab", "fish")
	await get_tree().process_frame

	var found := false
	var shows_active := false
	var bar_full := false
	for row: Control in _rows():
		var parts := _parts(row)
		if str(parts["name"]) == str(first.get("name", "")):
			found = true
			shows_active = bool(parts["active"])
			var bar: ProgressBar = parts["bar"] as ProgressBar
			bar_full = bar != null and int(bar.value) == int(bar.max_value)
	check("達標後列仍存在", found, str(first.get("name", "")))
	check("達標後顯示已啟動", shows_active)
	check("達標後進度條滿格", bar_full)


func _test_bonus_modal() -> void:
	_clear_all()
	var first: Dictionary = {}
	for raw: Variant in (codex.call("set_progress") as Array):
		var st: Dictionary = raw as Dictionary
		if str(st.get("category", "")) == "fish":
			first = st
			break
	var need := int(first.get("need", 1))
	_unlock(_first_ids("fish", need))
	page.call("_open_bonus_modal")
	await get_tree().process_frame

	var texts: Array[String] = []
	for node in _walk(page):
		if node is Label:
			texts.append((node as Label).text)
	var joined := "\n".join(texts)
	check("加成面板有標題", joined.contains("圖鑑總加成"), "")
	check("加成面板列出攻擊加成", joined.contains("攻擊力"), "")
	var declared: float = float((first.get("bonus", {}) as Dictionary).get("attack_percent", 0.0))
	var pct := int(round(float(declared) * 100.0))
	check("加成百分比與宣告一致", joined.contains("+%d%%" % pct), "+%d%%" % pct)
	check("加成面板有套裝明細", joined.contains(str(first.get("name", ""))), "")
	check("加成面板有未啟動提示或明細行", joined.contains("將") or joined.contains("【"), "")
