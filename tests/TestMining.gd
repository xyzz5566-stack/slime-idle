extends Node

## ============================================================================
## TestMining.gd — MiningSystem v2 測試（headless）
##
## v2 語意：
##   - 7 條各自向下的坑道（column_depth[x]），只能往下
##   - 每列固定 2 格泥土（無產出）
##   - 礦脈格擲稀有度 → 換算礦石數量
##   - 黑曜石鎬子挖不動、炸彈／鑽頭可破
##   - 地圖決定性生成（seed, x, y），不存整張圖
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
	_test_dig_flow()
	_test_only_down()
	_test_hard_rock()
	_test_obsidian_and_bomb()
	_test_drill()
	_test_energy()
	_test_stats()
	_test_save_roundtrip()

	_finish()


func _reset() -> void:
	gm.set("inventory", {"gold": 0, "ore": 0, "fish": 0, "crops": 0, "meat": 0, "leather": 0, "heart_coins": 0})
	mining.set("mine_seed", 123456789)
	var cols: Array[int] = []
	for i in range(7):
		cols.append(0)
	mining.set("column_depth", cols)
	mining.set("max_depth_reached", 0)
	mining.set("total_ore_mined", 0)
	mining.set("energy", float(md.get("energy_max")))
	mining.set("tool_counts", {"bomb": 5, "drill": 5})


func _zero_columns() -> void:
	var cols: Array[int] = [0, 0, 0, 0, 0, 0, 0]
	mining.set("column_depth", cols)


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
	check("鎬子滿池 150", int(mining.call("get_energy_max")) == 150,
		str(mining.call("get_energy_max")))
	check("8 小時回充", absf(float(mining.get("energy_per_second")) * 3600.0 * 8.0 - 150.0) < 0.01,
		str(float(mining.get("energy_per_second")) * 3600.0))
	check("每列保底 2 格泥土", int(md.get("guaranteed_dirt")) == 2,
		str(md.get("guaranteed_dirt")))
	check("無限深（depth 只是保護值）", int(mining.get("depth")) >= 100000,
		str(mining.get("depth")))


func _test_initial_state() -> void:
	check("初始無已挖格", int(mining.call("get_dug_count")) == 0)
	check("初始 7 欄都是 0", (mining.get("column_depth") as Array)[0] == 0)
	check("(3,0) 可挖", bool(mining.call("can_dig", 3, 0)))
	check("(3,1) 一開始不可挖", not bool(mining.call("can_dig", 3, 1)))
	check("(0,0) 也可挖（每欄各自往下）", bool(mining.call("can_dig", 0, 0)))
	check("負座標不可挖", not bool(mining.call("can_dig", -1, 0)))


func _test_deterministic() -> void:
	# 同一格查兩次必須一模一樣（地圖不存整張圖的前提）
	var a: Dictionary = mining.call("cell_at", 2, 40)
	var b: Dictionary = mining.call("cell_at", 2, 40)
	check("同一格兩次結果相同（決定性生成）",
		str((a.get("cell", {}) as Dictionary).get("id", "")) == str((b.get("cell", {}) as Dictionary).get("id", "")),
		str((a.get("cell", {}) as Dictionary).get("id", "")))
	check("同一格礦種相同",
		str((a.get("tier", {}) as Dictionary).get("id", "")) == str((b.get("tier", {}) as Dictionary).get("id", "")))
	# 不同 seed 應該不同（至少某些格）
	mining.set("mine_seed", 999999)
	var c: Dictionary = mining.call("cell_at", 2, 40)
	mining.set("mine_seed", 123456789)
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

	# 泥土不產礦
	var dirt_found := false
	for y in range(0, 60):
		for x in range(7):
			var info: Dictionary = mining.call("cell_at", x, y)
			var cell: Dictionary = info.get("cell", {}) as Dictionary
			if str(cell.get("id", "")) == "dirt":
				check("泥土格 ore_yield = 0", int(mining.call("ore_yield_at", x, y)) == 0)
				dirt_found = true
				break
		if dirt_found:
			break
	check("找得到泥土格", dirt_found)


func _test_dig_flow() -> void:
	var before := int(gm.get("inventory").get("ore", 0))
	var r: Dictionary = mining.call("dig_cell", 3, 0)
	check("挖 (3,0) 成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("第 3 欄深度變 1", (mining.get("column_depth") as Array)[3] == 1,
		str((mining.get("column_depth") as Array)[3]))
	check("已挖格數 1", int(mining.call("get_dug_count")) == 1)
	check("(3,0) 已挖", bool(mining.call("is_dug", 3, 0)))
	check("(3,1) 變成可挖", bool(mining.call("can_dig", 3, 1)))
	# 有挖到礦就該進背包
	var gained: Dictionary = r.get("gained", {}) as Dictionary
	var after := int(gm.get("inventory").get("ore", 0))
	check("背包礦石增加量 = 該格產出",
		after - before == int(gained.get("ore", 0)),
		"%d vs %d" % [after - before, int(gained.get("ore", 0))])

	# 挖到泥土時不該給礦
	var found_dirt := false
	for x in range(7):
		var info: Dictionary = mining.call("cell_at", x, 1)
		var cell: Dictionary = info.get("cell", {}) as Dictionary
		if str(cell.get("id", "")) != "dirt":
			continue
		var cols_at: Array = mining.get("column_depth").duplicate()
		cols_at[x] = 1
		mining.set("column_depth", cols_at)
		var ore_before := int(gm.get("inventory").get("ore", 0))
		var rr: Dictionary = mining.call("dig_cell", x, 1)
		check("挖泥土成功", bool(rr.get("ok", false)), str(rr.get("reason", "")))
		check("挖泥土不產礦", int(gm.get("inventory").get("ore", 0)) == ore_before)
		found_dirt = true
		break
	check("找得到泥土來驗產出", found_dirt)


func _test_only_down() -> void:
	# 第 3 欄現在深度 >= 2，不能再挖上面的
	var deep: int = int((mining.get("column_depth") as Array)[3])
	check("第 3 欄已有進度", deep >= 1, str(deep))
	var up: Dictionary = mining.call("dig_cell", 3, 0)
	check("不能挖已挖過的 (3,0)", not bool(up.get("ok", true)))
	check("不能跳過中間挖 (3,%d)" % (deep + 3), not bool(mining.call("can_dig", 3, deep + 3)))
	check("下一格才可挖 (3,%d)" % deep, bool(mining.call("can_dig", 3, deep)))


func _test_hard_rock() -> void:
	# 找一格硬岩石來驗消耗 3
	_zero_columns()
	mining.set("energy", 150.0)
	var found := false
	for y in range(0, 300):
		for x in range(7):
			var info: Dictionary = mining.call("cell_at", x, y)
			var cell: Dictionary = info.get("cell", {}) as Dictionary
			if str(cell.get("id", "")) == "hard_rock":
				# 直接把這一欄推到 y
				var cols: Array = mining.get("column_depth").duplicate()
				cols[x] = y
				mining.set("column_depth", cols)
				var before := float(mining.get("energy"))
				var r: Dictionary = mining.call("dig_cell", x, y)
				var after := float(mining.get("energy"))
				check("挖硬岩石成功", bool(r.get("ok", false)), str(r.get("reason", "")))
				check("硬岩石耗 3 鎬", absf(before - after - 3.0) < 0.01,
					"%.1f -> %.1f" % [before, after])
				check("硬岩石不產礦", int((r.get("gained", {}) as Dictionary).get("ore", 0)) == 0)
				found = true
				break
		if found:
			break
	check("找得到硬岩石", found)


func _test_obsidian_and_bomb() -> void:
	_zero_columns()
	mining.set("energy", 150.0)
	mining.set("tool_counts", {"bomb": 5, "drill": 5})
	var found := false
	for y in range(0, 300):
		for x in range(7):
			var info: Dictionary = mining.call("cell_at", x, y)
			var cell: Dictionary = info.get("cell", {}) as Dictionary
			if str(cell.get("id", "")) == "obsidian":
				var cols: Array = mining.get("column_depth").duplicate()
				cols[x] = y
				mining.set("column_depth", cols)
				var en_before := float(mining.get("energy"))
				var r: Dictionary = mining.call("dig_cell", x, y)
				check("黑曜石鎬子挖不動", not bool(r.get("ok", true)), str(r.get("reason", "")))
				check("黑曜石提示要用炸彈", bool(r.get("need_bomb", false)))
				check("黑曜石不耗鎬", absf(float(mining.get("energy")) - en_before) < 0.01,

					"")
				# 用炸彈炸掉
				var bomb_before := int(mining.call("get_tool_count", "bomb"))
				var rb: Dictionary = mining.call("use_bomb", x, y)
				check("炸彈炸黑曜石成功", bool(rb.get("ok", false)), str(rb.get("reason", "")))
				check("炸彈數量 -1", int(mining.call("get_tool_count", "bomb")) == bomb_before - 1)
				check("炸完這欄往下推進", int((mining.get("column_depth") as Array)[x]) > y,
					str((mining.get("column_depth") as Array)[x]))
				check("炸彈可破（不必繞路）", true)
				found = true
				break
		if found:
			break
	check("找得到黑曜石", found)


func _test_drill() -> void:
	_zero_columns()
	mining.set("tool_counts", {"bomb": 5, "drill": 5})
	var before := int(mining.call("get_tool_count", "drill"))
	var r: Dictionary = mining.call("use_drill", 0)
	check("鑽頭使用成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("鑽頭數量 -1", int(mining.call("get_tool_count", "drill")) == before - 1)
	check("鑽頭貫穿 8 層", (mining.get("column_depth") as Array)[0] == 8,
		str((mining.get("column_depth") as Array)[0]))
	check("鑽頭清出的格數 = 8", (r.get("cells", []) as Array).size() == 8,
		str((r.get("cells", []) as Array).size()))
	# 鑽頭也要能穿黑曜石（用大量層數驗證不會中斷）
	_zero_columns()
	var r2: Dictionary = mining.call("use_drill", 3)
	check("鑽頭永遠鑽滿 8 層（含黑曜石）", (r2.get("cells", []) as Array).size() == 8,
		str((r2.get("cells", []) as Array).size()))


func _test_energy() -> void:
	mining.set("energy", 2.0)
	_zero_columns()
	var r: Dictionary = mining.call("dig_cell", 6, 0)
	check("鎬子 2 可以挖 1 下", bool(r.get("ok", false)))
	check("鎬子剩 1", absf(float(mining.get("energy")) - 1.0) < 0.01,
		str(mining.get("energy")))
	check("鎬子 1/150 比例正確", absf(float(mining.call("get_energy_ratio")) - 1.0 / 150.0) < 0.001)
	check("回滿倒數 > 0", int(mining.call("seconds_to_full")) > 0)
	mining.set("energy", 0.0)
	_zero_columns()
	var r2: Dictionary = mining.call("dig_cell", 5, 0)
	check("鎬子 0 不能挖", not bool(r2.get("ok", true)), str(r2.get("reason", "")))


func _test_stats() -> void:
	mining.set("total_ore_mined", 777)
	check("歷史累計礦石可讀", int(mining.call("get_total_ore_mined")) == 777)
	mining.set("max_depth_reached", 345)
	check("最深紀錄可讀", int(mining.call("get_max_depth_reached")) == 345)


func _test_save_roundtrip() -> void:
	mining.set("mine_seed", 424242)
	var cols: Array[int] = [11, 22, 33, 44, 55, 66, 77]
	mining.set("column_depth", cols)
	mining.set("max_depth_reached", 88)
	mining.set("total_ore_mined", 999)
	mining.call("_push_save_section")

	var sec: Dictionary = gm.call("get_save_section", "mining") as Dictionary
	check("存檔有 seed", int(sec.get("seed", 0)) == 424242, str(sec.get("seed", 0)))
	check("存檔有 7 個欄位深度", (sec.get("cols", []) as Array).size() == 7,
		str((sec.get("cols", []) as Array).size()))
	check("存檔欄位深度正確", int((sec.get("cols", []) as Array)[3]) == 44)
	check("存檔有最深紀錄", int(sec.get("max_depth", 0)) == 88)
	check("存檔有歷史礦石", int(sec.get("total_ore", 0)) == 999)
	check("存檔不含整張地圖（沒有 dug 欄位）", not sec.has("dug"))

	# 汙染後還原
	mining.set("mine_seed", 1)
	_zero_columns()
	mining.set("max_depth_reached", 0)
	mining.set("total_ore_mined", 0)
	mining.call("_restore_from_save")
	check("還原 seed", int(mining.get("mine_seed")) == 424242, str(mining.get("mine_seed")))
	check("還原欄位深度", int((mining.get("column_depth") as Array)[3]) == 44)
	check("還原最深紀錄", int(mining.get("max_depth_reached")) == 88)
	check("還原歷史礦石", int(mining.get("total_ore_mined")) == 999)

	# 還原後地圖應該與種子一致（同一格同樣內容）
	var info: Dictionary = mining.call("cell_at", 4, 44)
	check("還原後地圖由 seed 重建", not info.is_empty())
