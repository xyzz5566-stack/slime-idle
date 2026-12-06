extends Node

## ============================================================================
## TestMining.gd — MiningSystem v2.1 測試（headless）
##
## v2.1 語意（全場統一深度）：
##   - 7 欄 × 8 列視窗；map_top 是視窗最上面那一列
##   - 視窗內可自由探索（挖開的格子上下相鄰就能挖）
##   - 挖到「最下面那一列（推進列）」→ 整個視窗往下推一列
##   - 炸彈／鑽頭碰到推進列也一樣往下推
##   - 礦脈格擲稀有度 → 換算礦石
##   - 黑曜石鎬子挖不動、炸彈／鑽頭可破
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var mining: Node
var md: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	mining = get_node_or_null("/root/MiningSystem")
	md = get_node_or_null("/root/MineData")

	check("GameManager 存在", gm != null)
	check("MiningSystem 存在", mining != null)
	check("MineData 存在", md != null)
	if gm == null or mining == null or md == null:
		_finish()
		return

	_reset()
	_test_config()
	_test_initial_state()
	_test_deterministic()
	_test_dirt_guarantee()
	_test_local_explore()
	_test_bottom_row_advance()
	_test_energy()
	_test_hard_rock()
	_test_obsidian_and_bomb()
	_test_drill()
	_test_stats()
	_test_save_roundtrip()
	_test_stage_gate()
	_test_surprise_cells()
	_test_depth_gates()

	_finish()


## 深度階梯淘汰：100m 起只出 R 以上（去 N）、250m 起只出 SR 以上（去 N/R）。
func _test_depth_gates() -> void:
	print("--- 深度階梯淘汰 ---")
	# 解鎖全部礦種，否則高階礦被戰鬥進度擋住、權重本來就是 0。
	var stage := get_node_or_null("/root/StageSystem")
	var kept: int = int(stage.get("highest_cleared")) if stage != null else -1
	if stage != null:
		stage.set("highest_cleared", 8)
	check("淘汰規則有 2 段", (md.get("depth_gates") as Array).size() == 2,
		str((md.get("depth_gates") as Array).size()))

	var w99: Array = md.call("tier_weights", 99) as Array
	check("99m 仍有 N 礦", float(w99[0]) > 0.0, str(w99[0]))

	var w100: Array = md.call("tier_weights", 100) as Array
	check("100m 起 N 礦權重 0", float(w100[0]) == 0.0, str(w100[0]))
	var w250: Array = md.call("tier_weights", 250) as Array
	check("250m 起 R 礦（藍晶）權重 0", float(w250[1]) == 0.0, str(w250[1]))
	check("250m 起仍有 SR 以上（金礦）", float(w250[2]) > 0.0, str(w250[2]))

	# 抽樣：150m 不該再抽到煤炭；300m 不該抽到煤炭或藍晶。
	var rng := RandomNumberGenerator.new()
	rng.seed = 987654
	var bad := 0
	for i: int in range(2000):
		var t: Dictionary = md.call("roll_tier", 150, rng) as Dictionary
		if str(t.get("rarity", "")) == "N":
			bad += 1
	check("150m 抽 2000 次沒有 N 礦", bad == 0, str(bad))
	bad = 0
	for i: int in range(2000):
		var t: Dictionary = md.call("roll_tier", 300, rng) as Dictionary
		var r := str(t.get("rarity", ""))
		if r == "N" or r == "R":
			bad += 1
	check("300m 抽 2000 次沒有 N/R 礦", bad == 0, str(bad))
	if stage != null:
		stage.set("highest_cleared", kept)


func _reset() -> void:
	gm.set("inventory", {"gold": 0, "ore": 0, "fish": 0, "crops": 0, "meat": 0, "leather": 0, "heart_coins": 0})
	mining.set("mine_seed", 123456789)
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("max_depth_reached", 0)
	mining.set("total_ore_mined", 0)
	mining.set("energy", 150.0)
	mining.set("tool_counts", {"bomb": 5, "drill": 5})


## 稀有礦綁戰鬥進度：通關數不足時權重必須是 0。
func _test_stage_gate() -> void:
	print("--- 稀有礦解鎖門檻 ---")
	var stage := get_node_or_null("/root/StageSystem")
	check("StageSystem 存在（解鎖判定用）", stage != null)
	if stage == null:
		return
	var mithril: Dictionary = md.call("tier_by_id", "mithril") as Dictionary
	check("秘銀需要戰鬥進度", int(mithril.get("unlock_stage", 0)) > 0,
		str(mithril.get("unlock_stage", 0)))

	stage.set("highest_cleared", -1)
	check("未通關時通關數 0", int(md.call("get_cleared_stages")) == 0)
	var w0: Array = md.call("tier_weights", 900) as Array
	var idx := -1
	for i: int in range((md.get("tiers") as Array).size()):
		if str(((md.get("tiers") as Array)[i] as Dictionary).get("id", "")) == "mithril":
			idx = i
	check("未達門檻時秘銀權重 0", idx >= 0 and float(w0[idx]) == 0.0, str(w0))
	check("未解鎖清單含秘銀",
		(md.call("locked_tiers") as Array).size() > 0, str((md.call("locked_tiers") as Array).size()))

	stage.set("highest_cleared", 8)
	check("通關 9 關", int(md.call("get_cleared_stages")) == 9)
	var w1: Array = md.call("tier_weights", 900) as Array
	check("達門檻後秘銀有權重", idx >= 0 and float(w1[idx]) > 0.0, str(w1[idx]))
	check("全部稀有礦已解鎖", (md.call("locked_tiers") as Array).is_empty(),
		str((md.call("locked_tiers") as Array).size()))
	stage.set("highest_cleared", -1)


## 驚喜方塊：金幣袋噴金幣、愛心結晶給 1~2 心、神秘寶箱至少給一種獎勵。
func _test_surprise_cells() -> void:
	print("--- 驚喜方塊 ---")
	gm.set("inventory", {"gold": 0, "ore": 0, "fish": 0, "crops": 0, "meat": 0,
		"leather": 0, "heart_coins": 0, "speed_ticket": 0})
	mining.set("energy", 150.0)

	var gold_before := int((gm.get("inventory") as Dictionary).get("gold", 0))
	var bag: Dictionary = mining.call("_grant_surprise", "gold_bag", 500) as Dictionary
	check("金幣袋有獎勵字串", not str(bag.get("label", "")).is_empty(), str(bag))
	check("金幣袋真的給金幣",
		int((gm.get("inventory") as Dictionary).get("gold", 0)) > gold_before,
		str((gm.get("inventory") as Dictionary).get("gold", 0)))

	var hearts_before := int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	var crystal: Dictionary = mining.call("_grant_surprise", "heart_crystal", 300) as Dictionary
	var hearts_gained := int((gm.get("inventory") as Dictionary).get("heart_coins", 0)) - hearts_before
	check("愛心結晶給 1~2 顆愛心幣", hearts_gained >= 1 and hearts_gained <= 2, str(hearts_gained))
	check("愛心結晶有獎勵字串", not str(crystal.get("label", "")).is_empty(), str(crystal))

	# 神秘寶箱：三種結果之一，至少要有飄字。
	var got_reward := false
	for i: int in range(12):
		var chest: Dictionary = mining.call("_grant_surprise", "mystery_chest", 300) as Dictionary
		if not str(chest.get("label", "")).is_empty():
			got_reward = true
			break
	check("神秘寶箱一定有獎勵", got_reward)

	# 格子資料要含三種驚喜方塊。
	var ids: Array = []
	for c: Variant in (md.get("cells") as Array):
		if typeof(c) == TYPE_DICTIONARY:
			ids.append(str((c as Dictionary).get("id", "")))
	check("礦層含金幣袋", ids.has("gold_bag"), str(ids))
	check("礦層含神秘寶箱", ids.has("mystery_chest"), str(ids))
	check("礦層含愛心結晶", ids.has("heart_crystal"), str(ids))
	# 驚喜格不能同時產礦（避免重複計算）。
	for c: Variant in (md.get("cells") as Array):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cell: Dictionary = c
		if not str(cell.get("special", "")).is_empty():
			check("%s 不產礦" % str(cell.get("id", "")), not bool(cell.get("yield", true)))


func _finish() -> void:
	print("")
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	if failures == 0:
		print("MINING ALL PASS")
	else:
		print("MINING FAILURES")
	get_tree().quit(0 if failures == 0 else 1)


# ---------------------------------------------------------------------------

func _test_config() -> void:
	check("寬度 7", int(mining.get("width")) == 7, str(mining.get("width")))
	check("視窗 8 列", int(mining.call("get_visible_rows")) == 8,
		str(mining.call("get_visible_rows")))
	check("鎬子滿池 150", int(mining.call("get_energy_max")) == 150,
		str(mining.call("get_energy_max")))
	check("8 小時回充", absf(float(mining.get("energy_per_second")) * 3600.0 * 8.0 - 150.0) < 0.01)
	check("每列保底 2 格泥土", int(md.get("guaranteed_dirt")) == 2, str(md.get("guaranteed_dirt")))
	check("無限深（depth 只是保護值）", int(mining.get("depth")) >= 100000, str(mining.get("depth")))


func _test_initial_state() -> void:
	check("初始無已挖格", int(mining.call("get_dug_count")) == 0)
	check("視窗從 0 開始", int(mining.get("map_top")) == 0)
	check("推進列 = 第 7 列", int(mining.call("bottom_row")) == 7,
		str(mining.call("bottom_row")))
	# 最上排全部可挖（沒有上面那格要開）
	check("(0,0) 可挖", bool(mining.call("can_dig", 0, 0)))
	check("(6,0) 可挖", bool(mining.call("can_dig", 6, 0)))
	# 第 2 列要等上面挖開
	check("(3,1) 一開始不可挖", not bool(mining.call("can_dig", 3, 1)))
	check("視窗外不可挖", not bool(mining.call("can_dig", 3, 8)))
	check("負座標不可挖", not bool(mining.call("can_dig", -1, 0)))


func _test_deterministic() -> void:
	var a: Dictionary = mining.call("cell_at", 2, 40)
	var b: Dictionary = mining.call("cell_at", 2, 40)
	check("同一格兩次結果相同（決定性生成）",
		str((a.get("cell", {}) as Dictionary).get("id", "")) == str((b.get("cell", {}) as Dictionary).get("id", "")),
		str((a.get("cell", {}) as Dictionary).get("id", "")))
	check("同一格礦種相同",
		str((a.get("tier", {}) as Dictionary).get("id", "")) == str((b.get("tier", {}) as Dictionary).get("id", "")))

	var varied := false
	for y in range(0, 200):
		var x1: Dictionary = mining.call("cell_at", 2, y)
		mining.set("mine_seed", 999999)
		var x2: Dictionary = mining.call("cell_at", 2, y)
		mining.set("mine_seed", 123456789)
		if str((x1.get("cell", {}) as Dictionary).get("id", "")) != str((x2.get("cell", {}) as Dictionary).get("id", "")):
			varied = true
			break
	check("換 seed 會長出不同地圖", varied)


func _test_dirt_guarantee() -> void:
	var ok_all := true
	for y in range(0, 60):
		var dirt := 0
		for x in range(7):
			var info: Dictionary = mining.call("cell_at", x, y)
			var cell: Dictionary = info.get("cell", {}) as Dictionary
			if str(cell.get("id", "")) == "dirt":
				dirt += 1
		if dirt != 2:
			ok_all = false
			check("第 %d 列泥土數 = 2（實際 %d）" % [y, dirt], false)
			break
	check("前 60 列每列都剛好 2 格泥土", ok_all)


## 視窗內自由探索：挖開 (3,0) 之後 (3,1) 就能挖；(0,1) 仍不行。
func _test_local_explore() -> void:
	var r: Dictionary = mining.call("dig_cell", 3, 0)
	check("挖 (3,0) 成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("(3,1) 變成可挖", bool(mining.call("can_dig", 3, 1)))
	# v2.2：十字相鄰判定 —— (3,1) 與挖開的 (3,0) 上下相連，所以可挖；
	# 但 (3,2) 與 (0,1) 四鄰都還沒通，仍然不行。
	check("(3,2) 尚未連通", not bool(mining.call("can_dig", 3, 2)))
	check("(0,1) 尚未連通", not bool(mining.call("can_dig", 0, 1)))
	check("(2,0) 同排可直接挖（不用等旁邊）", bool(mining.call("can_dig", 2, 0)))
	check("視窗沒有往下推（還沒碰推進列）", int(mining.get("map_top")) == 0,
		str(mining.get("map_top")))

	# 十字判定：挖開 (3,1) 後，(2,1) 的左鄰連通 → 可挖（舊版只能往下，這裡會是 false）
	var side: Dictionary = mining.call("dig_cell", 3, 1)
	check("挖 (3,1) 成功", bool(side.get("ok", false)), str(side.get("reason", "")))
	check("(2,1) 側面連通可挖", bool(mining.call("can_dig", 2, 1)))
	check("(4,1) 側面連通可挖", bool(mining.call("can_dig", 4, 1)))
	check("(2,3) 四鄰未通不可挖", not bool(mining.call("can_dig", 2, 3)))

	# 挖穿一整條到第 7 列（推進列）；遇到黑曜石就用炸彈破
	for y in range(1, 8):
		var rr: Dictionary = mining.call("dig_cell", 3, y)
		if bool(rr.get("need_bomb", false)):
			mining.call("use_bomb", 3, y)
			mining.call("dig_cell", 3, y)
	check("挖到推進列後視窗推下一列", int(mining.get("map_top")) == 1,
		str(mining.get("map_top")))
	check("推進列變成第 8 列", int(mining.call("bottom_row")) == 8,
		str(mining.call("bottom_row")))
	check("最上面那一列的紀錄被清掉", not bool(mining.call("is_dug", 3, 0)))
	check("視窗內的紀錄保留", bool(mining.call("is_dug", 3, 7)))


## 只挖到第 6 列不會推進
func _test_bottom_row_advance() -> void:
	mining.set("map_top", 10)
	mining.set("dug", {})
	var r: Dictionary = mining.call("dig_cell", 0, 10)
	check("挖最上排不推進", int(mining.get("map_top")) == 10)
	for y in range(11, 17):
		var rr: Dictionary = mining.call("dig_cell", 0, y)
		if bool(rr.get("need_bomb", false)):
			mining.call("use_bomb", 0, y)
			mining.call("dig_cell", 0, y)
	check("挖到第 16 列（推進列前一列）仍不推進", int(mining.get("map_top")) == 10,
		str(mining.get("map_top")))
	# 挖穿推進列（第 17 列）
	var r2: Dictionary = mining.call("dig_cell", 0, 17)
	if bool(r2.get("need_bomb", false)):
		mining.call("use_bomb", 0, 17)
		r2 = mining.call("dig_cell", 0, 17)
	check("挖穿推進列成功", bool(r2.get("ok", false)), str(r2.get("reason", "")))
	check("挖穿推進列後視窗推下一列", int(mining.get("map_top")) == 11,
		str(mining.get("map_top")))
	check("dig_cell 回報 scrolled", bool(r2.get("scrolled", false)))


func _test_energy() -> void:
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("energy", 2.0)
	var r: Dictionary = mining.call("dig_cell", 0, 0)
	check("鎬子 2 可以挖 1 下", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("鎬子剩 1", absf(float(mining.get("energy")) - 1.0) < 0.01, str(mining.get("energy")))
	check("鎬子 1/150 比例正確", absf(float(mining.call("get_energy_ratio")) - 1.0 / 150.0) < 0.001)

	mining.set("dug", {})
	mining.set("energy", 0.0)
	var r2: Dictionary = mining.call("dig_cell", 1, 0)
	check("鎬子 0 不能挖", not bool(r2.get("ok", true)), str(r2.get("reason", "")))


func _test_hard_rock() -> void:
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("energy", 150.0)
	var found := false
	for y in range(0, 300):
		for x in range(7):
			var info: Dictionary = mining.call("cell_at", x, y)
			var cell: Dictionary = info.get("cell", {}) as Dictionary
			if str(cell.get("id", "")) != "hard_rock":
				continue
			# 把視窗移到這一列，並挖開上面那一格
			mining.set("map_top", maxi(0, y))
			mining.set("dug", {})
			if y > 0:
				var d: Dictionary = mining.get("dug").duplicate()
				d["%d,%d" % [x, y - 1]] = true
				mining.set("dug", d)
			var before := float(mining.get("energy"))
			var r: Dictionary = mining.call("dig_cell", x, y)
			var after := float(mining.get("energy"))
			check("挖硬岩石成功", bool(r.get("ok", false)), str(r.get("reason", "")))
			check("硬岩石耗 3 鎬", absf(before - after - 3.0) < 0.01, "%.1f -> %.1f" % [before, after])
			check("硬岩石不產礦", int((r.get("gained", {}) as Dictionary).get("ore", 0)) == 0)
			found = true
			break
		if found:
			break
	check("找得到硬岩石", found)


func _test_obsidian_and_bomb() -> void:
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("energy", 150.0)
	mining.set("tool_counts", {"bomb": 5, "drill": 5})
	var found := false
	for y in range(0, 300):
		for x in range(7):
			var info: Dictionary = mining.call("cell_at", x, y)
			var cell: Dictionary = info.get("cell", {}) as Dictionary
			if str(cell.get("id", "")) != "obsidian":
				continue
			mining.set("map_top", maxi(0, y))
			mining.set("dug", {})
			if y > 0:
				var d: Dictionary = mining.get("dug").duplicate()
				d["%d,%d" % [x, y - 1]] = true
				mining.set("dug", d)
			var en_before := float(mining.get("energy"))
			var r: Dictionary = mining.call("dig_cell", x, y)
			check("黑曜石鎬子挖不動", not bool(r.get("ok", true)), str(r.get("reason", "")))
			check("黑曜石提示要用炸彈", bool(r.get("need_bomb", false)))
			check("黑曜石不耗鎬", absf(float(mining.get("energy")) - en_before) < 0.01)

			var bomb_before := int(mining.call("get_tool_count", "bomb"))
			var rb: Dictionary = mining.call("use_bomb", x, y)
			check("炸彈炸黑曜石成功", bool(rb.get("ok", false)), str(rb.get("reason", "")))
			check("炸彈數量 -1", int(mining.call("get_tool_count", "bomb")) == bomb_before - 1)
			check("黑曜石被炸開", bool(mining.call("is_dug", x, y)))
			found = true
			break
		if found:
			break
	check("找得到黑曜石", found)


## 炸彈碰到推進列也要往下推
func _test_bomb_on_bottom_row() -> void:
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("tool_counts", {"bomb": 5, "drill": 5})
	# 先挖到第 6 列，讓第 7 列是推進列
	for y in range(0, 7):
		var rr0: Dictionary = mining.call("dig_cell", 3, y)
		if bool(rr0.get("need_bomb", false)):
			mining.call("use_bomb", 3, y)
			mining.call("dig_cell", 3, y)
	check("先確認還在 map_top=0（第7列未挖）", int(mining.get("map_top")) == 0,
		str(mining.get("map_top")))
	var r: Dictionary = mining.call("use_bomb", 3, 7)
	check("炸彈在推進列使用成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("炸彈碰到推進列 → 視窗往下推", int(mining.get("map_top")) >= 1,
		str(mining.get("map_top")))


func _test_drill() -> void:
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("tool_counts", {"bomb": 5, "drill": 5})
	var before := int(mining.call("get_tool_count", "drill"))
	var r: Dictionary = mining.call("use_drill", 0)
	check("鑽頭使用成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("鑽頭數量 -1", int(mining.call("get_tool_count", "drill")) == before - 1)
	check("鑽頭貫穿 8 層", (r.get("cells", []) as Array).size() == 8,
		str((r.get("cells", []) as Array).size()))
	# 鑽頭鑽滿整欄（含推進列）→ 應該往下推
	check("鑽頭碰到推進列 → 視窗往下推", int(mining.get("map_top")) >= 1,
		str(mining.get("map_top")))


func _test_stats() -> void:
	mining.set("total_ore_mined", 777)
	check("歷史累計礦石可讀", int(mining.call("get_total_ore_mined")) == 777)
	mining.set("max_depth_reached", 345)
	check("最深紀錄可讀", int(mining.call("get_max_depth_reached")) == 345)

	# 鎬子命名跟著最深深度走（0→木鎬、50→銅鎬、150→鐵鎬…）。
	mining.set("max_depth_reached", 0)
	mining.call("_restore_from_save")
	check("深度 0 叫木鎬", str(mining.call("get_pickaxe_name")) == "木鎬",
		str(mining.call("get_pickaxe_name")))
	mining.set("max_depth_reached", 60)
	check("深度 60 叫銅鎬", str(mining.call("get_pickaxe_name")) == "銅鎬",
		str(mining.call("get_pickaxe_name")))
	mining.set("max_depth_reached", 160)
	check("深度 160 叫鐵鎬", str(mining.call("get_pickaxe_name")) == "鐵鎬",
		str(mining.call("get_pickaxe_name")))
	mining.set("max_depth_reached", 820)
	check("深度 820 叫星塵鎬", str(mining.call("get_pickaxe_name")) == "星塵鎬",
		str(mining.call("get_pickaxe_name")))


func _test_save_roundtrip() -> void:
	mining.set("mine_seed", 424242)
	mining.set("map_top", 55)
	mining.set("max_depth_reached", 88)
	mining.set("total_ore_mined", 999)
	var d: Dictionary = {}
	d["3,55"] = true
	d["4,56"] = true
	mining.set("dug", d)
	mining.call("_push_save_section")

	var sec: Dictionary = gm.call("get_save_section", "mining") as Dictionary
	check("存檔有 seed", int(sec.get("seed", 0)) == 424242, str(sec.get("seed", 0)))
	check("存檔有 map_top", int(sec.get("map_top", 0)) == 55, str(sec.get("map_top", 0)))
	check("存檔有已挖紀錄", (sec.get("dug", []) as Array).size() == 2,
		str((sec.get("dug", []) as Array).size()))
	check("存檔有最深紀錄", int(sec.get("max_depth", 0)) == 88)
	check("存檔有歷史礦石", int(sec.get("total_ore", 0)) == 999)

	mining.set("mine_seed", 1)
	mining.set("map_top", 0)
	mining.set("dug", {})
	mining.set("max_depth_reached", 0)
	mining.set("total_ore_mined", 0)
	mining.call("_restore_from_save")
	check("還原 seed", int(mining.get("mine_seed")) == 424242)
	check("還原 map_top", int(mining.get("map_top")) == 55, str(mining.get("map_top")))
	check("還原已挖紀錄", bool(mining.call("is_dug", 3, 55)))
	check("還原最深紀錄", int(mining.get("max_depth_reached")) == 88)
	check("還原歷史礦石", int(mining.get("total_ore_mined")) == 999)
	check("還原後地圖由 seed 重建", not (mining.call("cell_at", 4, 60) as Dictionary).is_empty())
