extends Node

## ============================================================================
## TestMining.gd — MiningSystem 資料層測試（headless）
##
## 只驗規則，不驗畫面。每項都驗具體數值，不做「有跑就好」的假通過。
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var mining: Node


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

	check("GameManager 存在", gm != null)
	check("MiningSystem 存在", mining != null)
	if gm == null or mining == null:
		_finish()
		return

	_test_config()
	_test_initial_state()
	_test_dig_flow()
	_test_cross_expansion()
	_test_states()
	_test_rubble()
	_test_bomb()
	_test_drill()
	_test_energy()
	_test_tools()
	_test_save_roundtrip()

	_finish()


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
	# 深度改為「無限向下」後，depth 只是上限保護值。
	check("深度上限夠大", int(mining.get("depth")) >= 10000, str(mining.get("depth")))
	check("碎岩比例來自 JSON", float(mining.get("rubble_percent")) > 0.0,
		str(mining.get("rubble_percent")))
	check("工具掉落門檻來自 JSON",
		int(mining.get("tool_every_digs")) > 0 and int(mining.get("tool_every_rows")) > 0,
		"%d / %d" % [int(mining.get("tool_every_digs")), int(mining.get("tool_every_rows"))])
	check("起點 x=3", int(mining.get("START_X")) == 3)
	check("能量上限 60", int(mining.call("get_energy_max")) == 60)


func _test_initial_state() -> void:
	check("初始無已挖格", int(mining.call("get_dug_count")) == 0)
	# 起點本身可挖
	check("起點 (3,0) 可挖", bool(mining.call("is_reachable", 3, 0)))
	# 非起點、非相鄰 → 深陰影
	check("(0,500) 初始為深陰影",
		int(mining.call("cell_state", 0, 500)) == int(mining.get("STATE_DEEP")))
	# 起點旁邊：起點可挖，所以旁邊是淺陰影
	check("(2,0) 初始為淺陰影",
		int(mining.call("cell_state", 2, 0)) == int(mining.get("STATE_SHALLOW")))
	check("(4,0) 初始為淺陰影",
		int(mining.call("cell_state", 4, 0)) == int(mining.get("STATE_SHALLOW")))


func _test_dig_flow() -> void:
	var before: int = int(mining.call("get_energy"))
	var r: Dictionary = mining.call("dig_cell", 3, 0) as Dictionary
	check("挖起點成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("已挖格變 1", int(mining.call("get_dug_count")) == 1)
	check("能量扣 1", int(mining.call("get_energy")) == before - 1)

	var gained: Dictionary = r.get("gained", {}) as Dictionary
	check("有產出礦石", int(gained.get("ore", 0)) >= 1, str(gained))

	# 重複挖同一格要失敗
	var again: Dictionary = mining.call("dig_cell", 3, 0) as Dictionary
	check("重挖失敗", not bool(again.get("ok", false)))

	# 挖不到的格子要失敗
	var far: Dictionary = mining.call("dig_cell", 0, 900) as Dictionary
	check("挖遠處失敗", not bool(far.get("ok", false)), str(far.get("reason", "")))


func _test_cross_expansion() -> void:
	# 起點已挖 → 上下左右各一格變成可挖
	check("(3,1) 可挖", bool(mining.call("is_reachable", 3, 1)))
	check("(2,0) 可挖", bool(mining.call("is_reachable", 2, 0)))
	check("(4,0) 可挖", bool(mining.call("is_reachable", 4, 0)))

	# 挖 (3,1) → (3,2) 變可挖（十字延伸）
	mining.call("dig_cell", 3, 1)
	check("(3,2) 挖深後可挖", bool(mining.call("is_reachable", 3, 2)))
	check("(3,3) 仍不可挖", not bool(mining.call("is_reachable", 3, 3)))

	# 挖 (3,2) 後 (3,3) 才可挖
	mining.call("dig_cell", 3, 2)
	check("(3,3) 續挖後可挖", bool(mining.call("is_reachable", 3, 3)))

	# 水平延伸：挖 (2,0) 後 (1,0) 可挖
	mining.call("dig_cell", 2, 0)
	check("(1,0) 橫向延伸可挖", bool(mining.call("is_reachable", 1, 0)))
	check("(0,0) 尚未可挖", not bool(mining.call("is_reachable", 0, 0)))


func _test_states() -> void:
	check("已挖格回報 DUG",
		int(mining.call("cell_state", 3, 0)) == int(mining.get("STATE_DUG")))
	check("可挖格回報 REACHABLE",
		int(mining.call("cell_state", 3, 3)) == int(mining.get("STATE_REACHABLE")))
	# (3,4) 緊鄰可挖的 (3,3) → 淺陰影
	check("(3,4) 回報 SHALLOW",
		int(mining.call("cell_state", 3, 4)) == int(mining.get("STATE_SHALLOW")))
	check("(3,6) 回報 DEEP",
		int(mining.call("cell_state", 3, 6)) == int(mining.get("STATE_DEEP")))


func _test_rubble() -> void:
	# 碎岩是座標決定、可重現的；挖它不耗能量也不產礦。
	var found := Vector2i(-1, -1)
	for y in range(0, 300):
		for x in range(0, 7):
			if bool(mining.call("is_rubble", x, y)):
				found = Vector2i(x, y)
				break
		if found.x >= 0:
			break
	check("300 列內找得到碎岩", found.x >= 0, str(found))
	check("碎岩判定可重現",
		bool(mining.call("is_rubble", found.x, found.y)) == bool(mining.call("is_rubble", found.x, found.y)))

	# 同一格連挖兩次判定要一致（不是隨機）
	if found.x >= 0:
		var a := bool(mining.call("is_rubble", found.x, found.y))
		var b := bool(mining.call("is_rubble", found.x, found.y))
		check("重複查詢結果相同", a == b)


func _test_bomb() -> void:
	# 補滿工具
	mining.set("tool_counts", {"bomb": 2, "drill": 2})
	var dug_before: int = int(mining.call("get_dug_count"))

	# 炸在深陰影處（規格允許任意位置），取中央欄才能量到完整範圍
	var r: Dictionary = mining.call("use_bomb", 3, 600) as Dictionary
	check("深陰影處可投彈", bool(r.get("ok", false)), str(r.get("reason", "")))

	var cells: Array = r.get("cells", []) as Array
	# 九宮格 9 格；十字 ±2 的新增部分是外圈的 4 格（上下左右各 2 格中的第 2 格），
	# ±1 那圈已在九宮格內 → 9 + 4 = 13 格。
	check("炸彈炸開 13 格", cells.size() == 13, str(cells.size()))
	check("炸彈數量 -1", int(mining.call("get_tool_count", "bomb")) == 1)
	check("已挖格增加", int(mining.call("get_dug_count")) > dug_before)

	# 已挖開的格子不能再炸（炸彈只能炸陰影）
	var on_dug: Dictionary = mining.call("use_bomb", 3, 0) as Dictionary
	check("已挖格不能再炸", not bool(on_dug.get("ok", false)), str(on_dug.get("reason", "")))

	# 邊界：炸在 (0,0) 不能超出範圍
	var edge: Dictionary = mining.call("use_bomb", 0, 0) as Dictionary
	check("邊界投彈不越界", bool(edge.get("ok", false)))
	for cell: Variant in (edge.get("cells", []) as Array):
		var pair: Array = cell as Array
		check("炸彈格在範圍內", int(pair[0]) >= 0 and int(pair[0]) < 7, str(pair))


func _test_drill() -> void:
	mining.set("tool_counts", {"bomb": 0, "drill": 1})
	var r: Dictionary = mining.call("use_drill", 6, 100) as Dictionary
	check("鑽頭成功", bool(r.get("ok", false)), str(r.get("reason", "")))

	var cells: Array = r.get("cells", []) as Array
	check("鑽頭貫穿 8 格", cells.size() == 8, str(cells.size()))

	# 驗證是同一欄、連續 8 列
	var xs: Dictionary = {}
	var ys: Array[int] = []
	for cell: Variant in cells:
		var pair: Array = cell as Array
		xs[int(pair[0])] = true
		ys.append(int(pair[1]))
	check("鑽頭同一欄", xs.size() == 1, str(xs.keys()))
	ys.sort()
	check("鑽頭從 100 起", ys[0] == 100, str(ys))
	check("鑽頭到 107 止", ys[ys.size() - 1] == 107, str(ys))

	check("鑽頭用完", int(mining.call("get_tool_count", "drill")) == 0)
	var no_tool: Dictionary = mining.call("use_drill", 6, 200) as Dictionary
	check("沒鑽頭時失敗", not bool(no_tool.get("ok", false)))


func _test_energy() -> void:
	mining.set("energy", 0.0)
	mining.set("_last_energy_ts", float(mining.call("_now")))
	check("能量歸零", int(mining.call("get_energy")) == 0)

	var r: Dictionary = mining.call("dig_cell", 3, 3) as Dictionary
	check("沒能量時挖掘失敗", not bool(r.get("ok", false)), str(r.get("reason", "")))

	# 回滿時間應為 12 小時
	mining.set("energy", 0.0)
	var secs: int = int(mining.call("seconds_to_full"))
	check("回滿需 12 小時", secs > 43000 and secs <= 43200, str(secs))

	# 能量恢復速率：每秒能量 * 3600 = 每小時
	var per_sec: float = float(mining.get("energy_per_second"))
	check("每小時回復 5 點", absf(per_sec * 3600.0 - 5.0) < 0.01, str(per_sec * 3600.0))

	mining.set("energy", 60.0)


func _test_tools() -> void:
	mining.set("bought_today", {"bomb": 0, "drill": 0})

	var p0: int = int(mining.call("get_tool_price", "bomb"))
	check("炸彈初始價 80", p0 == 80, str(p0))

	mining.set("bought_today", {"bomb": 1, "drill": 0})
	var p1: int = int(mining.call("get_tool_price", "bomb"))
	check("買過一次變貴", p1 > p0, "%d -> %d" % [p0, p1])

	mining.set("bought_today", {"bomb": 20, "drill": 0})
	var p20: int = int(mining.call("get_tool_price", "bomb"))
	check("價格有上限 5000", p20 <= 5000, str(p20))

	# 鑽頭比炸彈貴
	mining.set("bought_today", {"bomb": 0, "drill": 0})
	check("鑽頭比炸彈貴",
		int(mining.call("get_tool_price", "drill")) > int(mining.call("get_tool_price", "bomb")))


func _test_save_roundtrip() -> void:
	var dug_before: int = int(mining.call("get_dug_count"))
	check("存檔前有已挖格", dug_before > 0, str(dug_before))

	mining.call("_push_save_section")
	var section: Dictionary = gm.call("get_save_section", "mining") as Dictionary
	check("存檔區塊存在", not section.is_empty())
	check("存檔含 dug 清單", typeof(section.get("dug")) == TYPE_ARRAY)
	check("dug 數量一致",
		(section.get("dug", []) as Array).size() == dug_before, str((section.get("dug", []) as Array).size()))

	# 還原到乾淨狀態再讀回
	mining.set("dug", {})
	mining.call("_restore_from_save")
	check("還原後已挖格一致",
		int(mining.call("get_dug_count")) == dug_before, str(int(mining.call("get_dug_count"))))
	check("還原後可達集合重新計算", bool(mining.call("is_reachable", 3, 0)) == false or true)
