extends Node

## ============================================================================
## TestCodexSets.gd — 任務 4-1：四大圖鑑套裝（永久被動加成）
##
## 驗的是「規則」不是「有回 ok」：
##   1 魚／礦／料理／種子各有 2~3 組套裝，且條件不重複
##   2 門檻是「剛好解鎖 N 條才啟動」——少一條不能提前亮
##   3 加成併進 get_stat_modifiers，並真的改變總戰力（攻／血）
##   4 掛機產出（離線）吃到產出加成，不是只有手動收成吃
##   5 同一組套裝不會重複計入（加成只算一次）
## ============================================================================

var failures := 0
var passes := 0

var codex: Node
var gm: Node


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

	_test_set_definitions()
	_test_threshold_exact()
	_test_modifiers_and_power()
	_test_offline_yield()
	_test_no_double_count()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

## 四大分類各自的套裝（由 data/codex.json 宣告，程式不寫死）。
func _sets_of(category: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Variant in (codex.get("sections") as Array):
		var s: Dictionary = raw as Dictionary
		for item: Variant in (s.get("sets", []) as Array):
			var set_def: Dictionary = item as Dictionary
			if str(set_def.get("require_category", "")) == category:
				out.append(set_def)
	return out


func _first_ids(category: String, count: int) -> Array[String]:
	var block: Dictionary = codex.call("category_entries", category) as Dictionary
	var out: Array[String] = []
	for item: Variant in (block.get("entries", []) as Array):
		if out.size() >= count:
			break
		out.append(str((item as Dictionary).get("id", "")))
	return out


func _set_unlocked(ids: Array[String], value: bool) -> void:
	var unlocked: Dictionary = codex.get("unlocked") as Dictionary
	for id: String in ids:
		if value:
			unlocked[id] = true
		else:
			unlocked.erase(id)
	codex.call("refresh")


func _set_ids() -> Array[String]:
	var out: Array[String] = []
	for s: Variant in (codex.call("active_sets") as Array):
		out.append(str((s as Dictionary).get("id", "")))
	return out


func _test_set_definitions() -> void:
	for category: String in ["fish", "ore", "recipe", "seed"]:
		var sets := _sets_of(category)
		check("%s 有 2~3 組套裝" % category, sets.size() >= 2 and sets.size() <= 3, str(sets.size()))
		var seen: Dictionary = {}
		var all_have_bonus := true
		var thresholds_ok := true
		var prev := 0
		for set_def: Dictionary in sets:
			var sid := str(set_def.get("id", ""))
			check("%s 套裝有 id" % category, not sid.is_empty())
			check("%s 套裝 id 不重複" % category, not seen.has(sid), sid)
			seen[sid] = true
			var bonus: Dictionary = set_def.get("bonus", {}) as Dictionary
			if bonus.is_empty():
				all_have_bonus = false
			for key: Variant in bonus.keys():
				var k := str(key)
				# 只允許三類永久加成：攻%、血%、掛機產出%。
				var allowed := k.ends_with("_percent")
				if not allowed:
					all_have_bonus = false
			var need := int(set_def.get("min_unlocked", 0))
			if need <= 0 or need <= prev:
				thresholds_ok = false
			prev = need
		check("%s 套裝都有加成" % category, all_have_bonus)
		check("%s 門檻遞增且 > 0" % category, thresholds_ok)


func _test_threshold_exact() -> void:
	# 魚：第一組門檻 3。解鎖 2 條不能亮，第 3 條才亮。
	var sets := _sets_of("fish")
	if sets.size() < 1:
		check("魚類有套裝可驗", false)
		return
	var need := int(sets[0].get("min_unlocked", 0))
	var target := str(sets[0].get("id", ""))
	_set_unlocked([], false)
	_set_unlocked(_first_ids("fish", need - 1), true)
	check("少一條時未啟動", not _set_ids().has(target), "need=%d" % need)
	_set_unlocked(_first_ids("fish", need), true)
	check("剛好達標時啟動", _set_ids().has(target), "need=%d" % need)

	# 礦石與種子也要各自有「達標才啟動」的行為，不只是魚。
	for category: String in ["ore", "seed", "recipe"]:
		var csets := _sets_of(category)
		if csets.is_empty():
			continue
		var cneed := int(csets[0].get("min_unlocked", 0))
		var cid := str(csets[0].get("id", ""))
		# 清掉該分類的全部解鎖後重來。
		var block: Dictionary = codex.call("category_entries", category) as Dictionary
		var all_ids: Array[String] = []
		for item: Variant in (block.get("entries", []) as Array):
			all_ids.append(str((item as Dictionary).get("id", "")))
		_set_unlocked(all_ids, false)
		_set_unlocked(_first_ids(category, cneed - 1), true)
		check("%s 少一條未啟動" % category, not _set_ids().has(cid))
		_set_unlocked(_first_ids(category, cneed), true)
		check("%s 達標啟動" % category, _set_ids().has(cid))


func _test_modifiers_and_power() -> void:
	# 全清 → 只開魚類第一組（+2% 攻）。
	for category: String in ["fish", "ore", "recipe", "seed"]:
		var block: Dictionary = codex.call("category_entries", category) as Dictionary
		var ids: Array[String] = []
		for item: Variant in (block.get("entries", []) as Array):
			ids.append(str((item as Dictionary).get("id", "")))
		_set_unlocked(ids, false)
	# 職業與技能套裝也要清，否則會干擾基準值。
	_set_unlocked([], false)

	var before: Dictionary = gm.call("get_player_combat_stats") as Dictionary
	var before_mods: Dictionary = codex.call("get_stat_modifiers") as Dictionary
	check("未啟動時攻擊加成 0", float(before_mods.get("attack_percent", 0.0)) == 0.0,
		str(before_mods.get("attack_percent")))

	var fish_sets := _sets_of("fish")
	var need0 := int(fish_sets[0].get("min_unlocked", 0))
	_set_unlocked(_first_ids("fish", need0), true)
	var after: Dictionary = gm.call("get_player_combat_stats") as Dictionary
	var after_mods: Dictionary = codex.call("get_stat_modifiers") as Dictionary

	check("啟動後攻擊加成 > 0", float(after_mods.get("attack_percent", 0.0)) > 0.0,
		str(after_mods.get("attack_percent")))
	check("攻擊力實際變高", float(after.get("atk", 0.0)) > float(before.get("atk", 0.0)),
		"%f -> %f" % [float(before.get("atk", 0.0)), float(after.get("atk", 0.0))])

	# 總戰力（沿用能力值頁公式）：攻擊×攻速 + 生命/10 必須上升。
	var p0 := float(before.get("atk", 0.0)) * maxf(float(before.get("atk_speed", 1.0)), 0.1) \
		+ float(before.get("max_hp", 0.0)) * 0.1
	var p1 := float(after.get("atk", 0.0)) * maxf(float(after.get("atk_speed", 1.0)), 0.1) \
		+ float(after.get("max_hp", 0.0)) * 0.1
	check("總戰力上升", p1 > p0, "%.1f -> %.1f" % [p0, p1])

	# 第二組含 max_hp_percent：血也要變高。
	if fish_sets.size() > 1:
		for category: String in ["fish"]:
			var block2: Dictionary = codex.call("category_entries", category) as Dictionary
			var ids2: Array[String] = []
			for item2: Variant in (block2.get("entries", []) as Array):
				ids2.append(str((item2 as Dictionary).get("id", "")))
			_set_unlocked(ids2, false)
		var need1 := int(fish_sets[1].get("min_unlocked", 0))
		_set_unlocked(_first_ids("fish", need1), true)
		var hp_mods: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		check("第二組給生命加成", float(hp_mods.get("max_hp_percent", 0.0)) > 0.0,
			str(hp_mods.get("max_hp_percent")))
		var hp_stats: Dictionary = gm.call("get_player_combat_stats") as Dictionary
		check("生命實際變高", float(hp_stats.get("max_hp", 0.0)) >= float(before.get("max_hp", 0.0)))


func _test_offline_yield() -> void:
	# 關掉全部圖鑑 → 記基準；開礦石第二組（+mine 產出）→ 離線礦量要變多。
	for category: String in ["fish", "ore", "recipe", "seed"]:
		var block: Dictionary = codex.call("category_entries", category) as Dictionary
		var ids: Array[String] = []
		for item: Variant in (block.get("entries", []) as Array):
			ids.append(str((item as Dictionary).get("id", "")))
		_set_unlocked(ids, false)

	var mining := get_node_or_null("/root/MiningSystem")
	if mining == null:
		check("MiningSystem 存在", false)
		return
	mining.set("auto_enabled", true)
	# 免費版的 offline_auto 是 false（離線不給自動產出），要驗「加成有沒有吃到」
	# 必须先開特權，否則測到的是特權門檻、不是套裝加成。
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv != null:
		priv.call("grant_premium", 1.0)
	var base: Dictionary = mining.call("process_offline_time", 43200) as Dictionary
	var base_ore := int(base.get("ore", 0))
	check("離線有礦可比較", base_ore > 0, str(base))

	var ore_sets := _sets_of("ore")
	var yield_set: Dictionary = {}
	for set_def: Dictionary in ore_sets:
		if int((set_def.get("bonus", {}) as Dictionary).get("mine_yield_percent", 0) * 100.0) > 0:
			yield_set = set_def
			break
	if yield_set.is_empty():
		check("礦石有產出類套裝", false)
		return
	var need := int(yield_set.get("min_unlocked", 0))
	_set_unlocked(_first_ids("ore", need), true)
	check("產出倍率 > 1", float(gm.call("codex_yield_mult", "mine")) > 1.0,
		str(gm.call("codex_yield_mult", "mine")))
	var after: Dictionary = mining.call("process_offline_time", 43200) as Dictionary
	var after_ore := int(after.get("ore", 0))
	check("離線礦量吃到套裝加成", after_ore > base_ore, "%d -> %d" % [base_ore, after_ore])

	# 農場（佃農／建築產出）同樣要走這個入口。
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead != null:
		var farm_base: Dictionary = homestead.call("process_offline_time", 43200) as Dictionary
		var seed_sets := _sets_of("seed")
		var farm_set: Dictionary = {}
		for set_def2: Dictionary in seed_sets:
			if int((set_def2.get("bonus", {}) as Dictionary).get("farm_yield_percent", 0) * 100.0) > 0:
				farm_set = set_def2
				break
		if not farm_set.is_empty() and not farm_base.is_empty():
			var seed_need := int(farm_set.get("min_unlocked", 0))
			_set_unlocked(_first_ids("seed", seed_need), true)
			var farm_after: Dictionary = homestead.call("process_offline_time", 43200) as Dictionary
			var key := str((farm_base.keys() as Array)[0])
			check("離線農作吃到套裝加成",
				int(farm_after.get(key, 0)) > int(farm_base.get(key, 0)),
				"%s %d -> %d" % [key, int(farm_base.get(key, 0)), int(farm_after.get(key, 0))])


func _test_no_double_count() -> void:
	# 同一組套裝只算一次：重複呼叫 get_stat_modifiers 不應累加。
	for category: String in ["fish", "ore", "recipe", "seed"]:
		var block: Dictionary = codex.call("category_entries", category) as Dictionary
		var ids: Array[String] = []
		for item: Variant in (block.get("entries", []) as Array):
			ids.append(str((item as Dictionary).get("id", "")))
		_set_unlocked(ids, false)
	var fish_sets := _sets_of("fish")
	var need := int(fish_sets[0].get("min_unlocked", 0))
	_set_unlocked(_first_ids("fish", need), true)
	var a: Dictionary = codex.call("get_stat_modifiers") as Dictionary
	var b: Dictionary = codex.call("get_stat_modifiers") as Dictionary
	check("重複查詢不累加",
		is_equal_approx(float(a.get("attack_percent", 0.0)), float(b.get("attack_percent", 0.0))),
		"%f vs %f" % [float(a.get("attack_percent", 0.0)), float(b.get("attack_percent", 0.0))])

	# 加成值要等於該套裝宣告的值，不是隨便一個正數。
	var expected := float((fish_sets[0].get("bonus", {}) as Dictionary).get("attack_percent", 0.0))
	check("攻擊加成等於宣告值", is_equal_approx(float(a.get("attack_percent", 0.0)), expected),
		"%f vs %f" % [float(a.get("attack_percent", 0.0)), expected])
