extends Node

## ============================================================================
## TestCodexUI.gd — 任務 3-2：圖鑑 UI（四大收集分頁＋剪影＋來源提示）
##
## 只驗「畫面上真的出現什麼」，不驗資料層（那是 TestCodexData）：
##   1 六個分頁都建得出來，且按鈕顯示各自進度 x/y
##   2 未解鎖條目顯示「？？？」剪影與解鎖提示，且不洩漏描述
##   3 已解鎖條目顯示真名＋來源提示＋領取鍵
##   4 領取後愛心幣增加、按鈕變「已領取」
##   5 切分頁會換清單（魚／礦／料理／種子互不重複）
## ============================================================================

var failures := 0
var passes := 0

var codex: Node
var gm: Node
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
	gm = get_node_or_null("/root/GameManager")
	check("CodexSystem 存在", codex != null)
	check("GameManager 存在", gm != null)
	if codex == null or gm == null:
		_finish()
		return

	var script: Script = load("res://scripts/ui/modules/codex/page.gd")
	if script == null:
		check("圖鑑 page.gd 可載入", false)
		_finish()
		return
	page = Control.new()
	page.set_script(script)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	await get_tree().process_frame
	await get_tree().process_frame

	_test_tabs()
	_test_locked_rows()
	await _test_unlocked_row_and_claim()
	await _test_tab_switch()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _tab_buttons() -> Dictionary:
	return page.get("_tab_buttons") as Dictionary


func _rows() -> Array:
	var list_box: VBoxContainer = page.get("_list_box") as VBoxContainer
	if list_box == null:
		return []
	var out: Array = []
	for child in list_box.get_children():
		if child is PanelContainer:
			out.append(child)
	return out


func _row_parts(card: Control) -> Dictionary:
	var out := {"name": "", "desc": "", "source": "", "has_button": false, "button": null}
	for node in _walk(card):
		match str(node.name):
			"EntryName":
				out["name"] = (node as Label).text
			"EntryDesc":
				out["desc"] = (node as Label).text
			"EntrySource":
				out["source"] = (node as Label).text
	if _find_button(card, out):
		pass
	return out


func _walk(node: Node) -> Array:
	var out: Array = [node]
	for child in node.get_children():
		out.append_array(_walk(child))
	return out


func _find_button(card: Control, out: Dictionary) -> bool:
	for node in _walk(card):
		if node is Button:
			out["has_button"] = true
			out["button"] = node
			return true
	return false


func _test_tabs() -> void:
	var buttons := _tab_buttons()
	check("六個收集分頁都建立", buttons.size() == 7, str(buttons.keys()))
	for key: String in ["fish", "ore", "recipe", "seed", "crop", "jobs", "skills"]:
		check("有分頁 %s" % key, buttons.has(key))
	# 分頁按鈕要直接寫進度，玩家不必逐頁點。
	var fish_btn: Button = buttons.get("fish") as Button
	check("分頁顯示進度 x/y",
		fish_btn != null and fish_btn.text.contains("/"), "" if fish_btn == null else fish_btn.text)
	check("預設分頁是魚類", str(page.get("_active_tab")) == "fish", str(page.get("_active_tab")))


func _test_locked_rows() -> void:
	var rows := _rows()
	check("魚類分頁有列", rows.size() > 0, str(rows.size()))
	var locked_seen := false
	var name_hidden := true
	var hint_shown := true
	var has_source := true
	for card: Control in rows:
		var parts := _row_parts(card)
		if str(parts["name"]) == "？？？":
			locked_seen = true
			if str(parts["desc"]).is_empty():
				hint_shown = false
		else:
			name_hidden = false
		if not str(parts["source"]).contains("來源"):
			has_source = false
	check("未解鎖有剪影列", locked_seen)
	check("未解鎖名稱不外洩", name_hidden)
	check("未解鎖顯示解鎖提示", hint_shown)
	check("每列都有來源提示", has_source)


func _test_unlocked_row_and_claim() -> void:
	var block: Dictionary = codex.call("category_entries", "fish") as Dictionary
	var entries: Array = block.get("entries", [])
	var target_id := ""
	for item: Variant in entries:
		if not bool((item as Dictionary).get("unlocked", false)):
			target_id = str((item as Dictionary).get("id", ""))
			break
	if target_id.is_empty():
		check("有可解鎖的魚條目", false)
		return
	(codex.get("unlocked") as Dictionary)[target_id] = true
	codex.call("refresh")
	page.call("_refresh_all")
	await get_tree().process_frame

	var target_name := ""
	for item2: Variant in entries:
		if str((item2 as Dictionary).get("id", "")) == target_id:
			target_name = str((item2 as Dictionary).get("name", ""))
	var found := false
	var has_button := false
	var button: Button = null
	for card2: Control in _rows():
		var parts := _row_parts(card2)
		if str(parts["name"]) == target_name:
			found = true
			has_button = bool(parts["has_button"])
			button = parts["button"] as Button
	check("解鎖後顯示真名", found, target_name)
	check("解鎖後有領取鍵", has_button)
	check("領取鍵文字含領取", button != null and button.text.contains("領取"),
		"" if button == null else button.text)

	var before := int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	if button != null:
		button.emit_signal("pressed")
	await get_tree().process_frame
	var after := int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	check("領取後愛心幣增加", after > before, "%d -> %d" % [before, after])
	check("領取後標記 claimed", bool((codex.get("claimed") as Dictionary).has(target_id)))

	var claimed_seen := false
	for card3: Control in _rows():
		var parts3 := _row_parts(card3)
		if str(parts3["name"]) == target_name:
			claimed_seen = not bool(parts3["has_button"])
	check("領取後不再顯示領取鍵", claimed_seen)


func _test_tab_switch() -> void:
	page.call("_on_tab", "seed")
	await get_tree().process_frame
	check("切到種子分頁", str(page.get("_active_tab")) == "seed")
	var seed_rows := _rows()
	check("種子分頁有列", seed_rows.size() > 0, str(seed_rows.size()))
	var seed_block: Dictionary = codex.call("category_entries", "seed") as Dictionary
	check("種子分頁列數與資料一致",
		seed_rows.size() == (seed_block.get("entries", []) as Array).size(),
		"%d vs %d" % [seed_rows.size(), (seed_block.get("entries", []) as Array).size()])

	page.call("_on_tab", "recipe")
	await get_tree().process_frame
	var recipe_block: Dictionary = codex.call("category_entries", "recipe") as Dictionary
	check("料理分頁列數與資料一致",
		_rows().size() == (recipe_block.get("entries", []) as Array).size())

	# 種子清單不能出現魚／礦條目（分頁互斥）。
	page.call("_on_tab", "seed")
	await get_tree().process_frame
	var id_set: Dictionary = {}
	for item: Variant in (seed_block.get("entries", []) as Array):
		id_set[str((item as Dictionary).get("id", ""))] = true
	var all_seed := true
	for k: Variant in id_set.keys():
		if not str(k).begins_with("seed:"):
			all_seed = false
	check("種子分頁全是 seed: 條目",
		(seed_block.get("entries", []) as Array).size() > 0 and all_seed)
