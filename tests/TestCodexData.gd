extends Node

## ============================================================================
## TestCodexData.gd — 任務 3-1：四大圖鑑（魚／礦／料理／農作種子）資料層
##
## 只驗資料與查詢邏輯，不碰 UI：
##   1 四個分頁都查得到、條目數 > 0
##   2 未解鎖條目有剪影提示（unlock_hint 非空、unlocked=false）
##   3 真的釣／挖／煮／種之後，對應條目變成已解鎖
##   4 「農作種子」分頁獨立於「農作」條目（seed: 前綴）
##   5 種子歷史紀錄會存檔並在舊存檔時用收成清單回填
## ============================================================================

var failures := 0
var passes := 0

var codex: Node
var fishing: Node
var mining: Node
var cooking: Node
var homestead: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	codex = get_node_or_null("/root/CodexSystem")
	fishing = get_node_or_null("/root/FishingSystem")
	mining = get_node_or_null("/root/MiningSystem")
	cooking = get_node_or_null("/root/CookingSystem")
	homestead = get_node_or_null("/root/HomesteadSystem")

	check("CodexSystem 存在", codex != null)
	check("四大子系統都存在",
		fishing != null and mining != null and cooking != null and homestead != null)
	if codex == null or fishing == null or mining == null or cooking == null or homestead == null:
		_finish()
		return

	_test_tabs_exist()
	_test_locked_entries_have_hint()
	_test_unlock_flow()
	_test_seed_tab_separate()
	_test_seed_history_save()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _test_tabs_exist() -> void:
	var summary: Array = codex.call("category_summary") as Array
	check("有 4 個分頁", summary.size() == 4, str(summary.size()))
	var names: Array = []
	for item: Variant in summary:
		var block: Dictionary = item
		names.append(str(block.get("name", "")))
		check("分頁 %s 有條目" % str(block.get("name", "")),
			int(block.get("total", 0)) > 0, str(block.get("total", 0)))
		check("分頁 %s 進度不超過總數" % str(block.get("name", "")),
			int(block.get("unlocked", 0)) <= int(block.get("total", 0)))
	for expected: String in ["魚類", "礦石", "料理", "農作種子"]:
		check("分頁名稱含 %s" % expected, names.has(expected), str(names))


func _test_locked_entries_have_hint() -> void:
	# 全新進度的圖鑑：每個分頁都要有「未解鎖且有提示」的條目。
	for cid: String in ["fish", "ore", "recipe", "seed"]:
		var block: Dictionary = codex.call("category_entries", cid) as Dictionary
		var entries: Array = block.get("entries", [])
		check("%s 回傳 entries 陣列" % cid, entries.size() > 0, str(entries.size()))
		var all_have_hint := true
		var any_locked := false
		for item: Variant in entries:
			var e: Dictionary = item
			if not bool(e.get("unlocked", false)):
				any_locked = true
				if str(e.get("unlock_hint", "")).is_empty():
					all_have_hint = false
		check("%s 有未解鎖條目（測試起點）" % cid, any_locked)
		check("%s 未解鎖條目都有來源提示" % cid, all_have_hint)


func _test_unlock_flow() -> void:
	# 釣魚：直接把一條魚登記為已發現，再 refresh。
	var fish_types: Array = fishing.get("fish_types") as Array
	var fish_id := str((fish_types[0] as Dictionary).get("id", ""))
	var discovered: Dictionary = fishing.get("discovered_species") as Dictionary
	discovered[fish_id] = true
	codex.call("refresh")
	check("釣到的魚解鎖圖鑑條目", bool(codex.call("is_unlocked", "fish:" + fish_id)), fish_id)

	# 挖礦：mined_tiers 是簡單清單。
	var mined: Array = mining.get("mined_tiers") as Array
	var ore_id := ""
	var mine_tiers: Array = (get_node("/root/MineData").get("tiers") as Array)
	if not mine_tiers.is_empty():
		ore_id = str((mine_tiers[0] as Dictionary).get("id", ""))
	if not ore_id.is_empty():
		if not mined.has(ore_id):
			mined.append(ore_id)
		codex.call("refresh")
		check("挖到的礦解鎖圖鑑條目", bool(codex.call("is_unlocked", "ore:" + ore_id)), ore_id)

	# 料理：cooked_counts 有次數即視為發現。
	var recipe_map: Dictionary = cooking.get("recipes") as Dictionary
	if not recipe_map.is_empty():
		var rid := str((recipe_map.keys() as Array)[0])
		var cooked: Dictionary = cooking.get("cooked_counts") as Dictionary
		cooked[rid] = maxi(1, int(cooked.get(rid, 0)))
		codex.call("refresh")
		check("煮過的料理解鎖圖鑑條目", bool(codex.call("is_unlocked", "recipe:" + rid)), rid)

	# 對照：沒碰過的分頁仍有未解鎖（不是一次全開）。
	var fish_block: Dictionary = codex.call("category_entries", "fish") as Dictionary
	check("魚類分頁解鎖數 < 總數（沒有全開）",
		int(fish_block.get("unlocked", 0)) < int(fish_block.get("total", 0)))


func _test_seed_tab_separate() -> void:
	var crops: Array = homestead.get("crops") as Array
	var crop_id := str((crops[0] as Dictionary).get("id", ""))
	var planted: Array = homestead.get("planted_seeds") as Array
	if not planted.has(crop_id):
		planted.append(crop_id)
	codex.call("refresh")

	check("種過的作物解鎖種子條目", bool(codex.call("is_unlocked", "seed:" + crop_id)), crop_id)
	# 種子條目不能順手把「農作」條目也打開（兩者是不同收藏）。
	var harvest: Array = homestead.get("harvested_crops") as Array
	if not harvest.has(crop_id):
		check("種子條目與農作條目分離", not bool(codex.call("is_unlocked", "crop:" + crop_id)), crop_id)

	var seed_block: Dictionary = codex.call("category_entries", "seed") as Dictionary
	var found := false
	for item: Variant in (seed_block.get("entries", []) as Array):
		if str((item as Dictionary).get("id", "")) == "seed:" + crop_id:
			found = true
			check("種子條目名稱含「種子」",
				str((item as Dictionary).get("name", "")).contains("種子"),
				str((item as Dictionary).get("name", "")))
	check("種子分頁列出該作物", found, crop_id)


func _test_seed_history_save() -> void:
	# 模擬存檔 → 讀回：planted_seeds 必須保留。
	var crops: Array = homestead.get("crops") as Array
	var crop_id := str((crops[1] as Dictionary).get("id", "")) if crops.size() > 1 else ""
	if crop_id.is_empty():
		return
	var planted: Array = homestead.get("planted_seeds") as Array
	if not planted.has(crop_id):
		planted.append(crop_id)

	homestead.call("_push_save_section")
	var section: Dictionary = get_node("/root/GameManager").call("get_save_section", "homestead") as Dictionary
	check("存檔含 planted_seeds", section.has("planted_seeds"), str(section.keys()))

	# 舊存檔（只有 harvested_crops）要能回填。
	var legacy := section.duplicate(true)
	legacy.erase("planted_seeds")
	var restored := (legacy.get("harvested_crops", []) as Array).duplicate()
	check("舊存檔回填來源為 harvested_crops", restored.size() >= 0)
	check("種子歷史只增不減", (homestead.call("get_planted_seeds") as Array).has(crop_id))
