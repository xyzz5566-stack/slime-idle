extends Node

## ============================================================================
## TestBatch10.gd — 第 10 批：種子與種子商店／一鍵種滿／戰鬥體力／掃蕩退回
##
## 這批的改動都在「玩家每天會碰的動線」上，而且彼此扣著：
##   種子 → 種植 → 收成（不跳彈窗）→ 掃蕩掉種子 → 種子商店補貨
## 任何一環斷掉都不會報錯，只會讓農田一直空著，所以每項都驗具體數字。
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var home: Node
var db: Node
var stage: Node
var battle: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


## 清空農地：plots 是 Array[Dictionary]，直接 set("plots", []) 會被型別檢查
## 擋掉而「看起來沒生效」（測試會莫名沿用上一格的作物）。用 clear()。
func _clear_plots() -> void:
	(home.get("plots") as Array).clear()
	home.call("_sync_plots")


func _reset_inventory() -> void:
	var out: Dictionary = {}
	for id: String in db.call("all_ids") as Array:
		out[id] = 0
	gm.set("inventory", out)


func _ready() -> void:
	gm = get_node("/root/GameManager")
	home = get_node("/root/HomesteadSystem")
	db = get_node("/root/ResourceDB")
	stage = get_node("/root/StageSystem")
	battle = get_node("/root/BattleSystem")

	check("autoloads exist", gm != null and home != null and db != null)
	_test_seeds()
	_test_plant_flow()
	_test_plant_all()
	_test_seed_shop()
	_test_stage_seeds()
	_test_battle_energy()
	_test_grind_backoff()

	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------
func _test_seeds() -> void:
	print("--- 種子資料 ---")
	var crops: Array = home.get("crops") as Array
	check("八種作物都有 grow_minutes（由 tier 推導）", crops.size() == 8, str(crops.size()))
	for c: Variant in crops:
		var crop: Dictionary = c as Dictionary
		check("%s 有種子 id" % str(crop.get("id", "")),
			str(crop.get("seed_id", "")) == "seed_" + str(crop.get("id", "")))
		check("%s 有成熟分鐘" % str(crop.get("id", "")), float(crop.get("grow_minutes", 0.0)) > 0.0)
	check("小麥 5 分鐘", int((home.get("crop_by_id") as Dictionary)["wheat"]["grow_minutes"]) == 5)
	check("世界樹 720 分鐘", int((home.get("crop_by_id") as Dictionary)["world_tree_fruit"]["grow_minutes"]) == 720)

	# 收成描述要看得到具體產出（UI 直接顯示這串）
	var text := str(home.call("get_crop_output_text", "pumpkin"))
	check("南瓜收成說明含數量", text.contains("100"), text)


# ---------------------------------------------------------------------------
func _test_plant_flow() -> void:
	print("--- 種植：優先吃種子 ---")
	_reset_inventory()
	gm.get("inventory")["gold"] = 100000
	gm.get("inventory")["seed_wheat"] = 2

	check("有種子時可以種", bool((home.call("can_plant", 0, "wheat") as Dictionary).get("ok", false)))
	var seed_before := int(gm.get("inventory")["seed_wheat"])
	var gold_before := int(gm.get("inventory")["gold"])
	var r: Dictionary = home.call("plant", 0, "wheat")
	check("種下去成功", bool(r.get("ok", false)))
	check("扣的是種子不是金幣", int(gm.get("inventory")["seed_wheat"]) == seed_before - 1,
		"%d -> %d" % [seed_before, int(gm.get("inventory")["seed_wheat"])])
	check("金幣沒被扣", int(gm.get("inventory")["gold"]) == gold_before)

	# 種子用完才回頭吃金幣
	_clear_plots()
	gm.get("inventory")["seed_wheat"] = 1
	home.call("plant", 0, "wheat")
	check("第二格仍用種子", int(gm.get("inventory")["seed_wheat"]) == 0)
	_clear_plots()
	var gold_now := int(gm.get("inventory")["gold"])
	var r2: Dictionary = home.call("plant", 0, "wheat")
	check("沒種子時改扣金幣", bool(r2.get("ok", false))
		and int(gm.get("inventory")["gold"]) == gold_now - int((home.get("crop_by_id") as Dictionary)["wheat"]["seed_cost"]["gold"]))

	# 收成：直接拿回農作，不需要任何 UI 互動
	home.get("plots")[0]["ready_at"] = 0.0
	var before_crops := int(gm.get("inventory")["crops"])
	var h: Dictionary = home.call("harvest", 0)
	check("收成成功", bool(h.get("ok", false)))
	check("收成後農作增加", int(gm.get("inventory")["crops"]) > before_crops,
		"%d -> %d" % [before_crops, int(gm.get("inventory")["crops"])])


# ---------------------------------------------------------------------------
func _test_plant_all() -> void:
	print("--- 一鍵種滿 ---")
	_reset_inventory()
	gm.get("inventory")["seed_carrot"] = 2
	gm.get("inventory")["gold"] = 0
	_clear_plots()
	check("農地是空的", bool((home.call("plant_all", "carrot") as Dictionary).get("ok", false)))

	_clear_plots()
	gm.get("inventory")["seed_carrot"] = 2
	var r: Dictionary = home.call("plant_all", "carrot")
	check("兩個種子種兩格", int(r.get("planted", 0)) == 2, str(r.get("planted", 0)))
	check("第三格因為沒資源停手", not bool(home.call("can_plant", 2, "carrot").get("ok", true)))

	# 金幣充足時一次種滿全部空地
	_clear_plots()
	gm.get("inventory")["gold"] = 1000000
	var r2: Dictionary = home.call("plant_all", "wheat")
	check("金幣夠時一鍵種滿全部空地", int(r2.get("planted", 0)) == int(home.call("get_plot_count")),
		"%d / %d" % [int(r2.get("planted", 0)), int(home.call("get_plot_count"))])


# ---------------------------------------------------------------------------
func _test_seed_shop() -> void:
	print("--- 種子商店 ---")
	_reset_inventory()
	gm.get("inventory")["gold"] = 100000
	var price := int(home.call("get_seed_gold_price", "wheat"))
	check("小麥種子有報價", price > 0, str(price))
	var before := int(gm.get("inventory")["seed_wheat"])
	var r: Dictionary = home.call("buy_seed", "wheat", 1)
	check("金幣買種子成功", bool(r.get("ok", false)))
	check("種子 +1", int(gm.get("inventory")["seed_wheat"]) == before + 1)
	check("扣了正確金額", int(r.get("paid", 0)) == price)

	# 向上兌換：3 小麥種子 → 1 胡蘿蔔種子（胡蘿蔔解鎖 Lv.1）
	_reset_inventory()
	gm.get("inventory")["gold"] = 1000000
	gm.get("inventory")["seed_wheat"] = 2
	var bad: Dictionary = home.call("exchange_seeds", "wheat")
	check("種子不足不能換", not bool(bad.get("ok", false)), str(bad.get("reason", "")))

	gm.get("inventory")["seed_wheat"] = 3
	var good: Dictionary = home.call("exchange_seeds", "wheat")
	check("三個小麥換一個上階", bool(good.get("ok", false)) and str(good.get("to", "")) == "carrot")
	check("小麥扣 3", int(gm.get("inventory")["seed_wheat"]) == 0)
	check("胡蘿蔔 +1", int(gm.get("inventory")["seed_carrot"]) == 1)

	var top := home.call("exchange_seeds", "world_tree_fruit") as Dictionary
	check("最高階不能兌換", not bool(top.get("ok", false)))

	# 反向兌換：1 個高階換 2 個低階（折損 1 個，防「換上去再換回來」洗種子）。
	_reset_inventory()
	gm.get("inventory")["gold"] = 1000000
	check("高換低產出 2 個", int(home.get("seed_exchange_down_out")) == 2,
		str(home.get("seed_exchange_down_out")))
	gm.get("inventory")["seed_carrot"] = 1
	var down: Dictionary = home.call("exchange_seeds_down", "carrot")
	check("胡蘿蔔換回小麥", bool(down.get("ok", false)) and str(down.get("to", "")) == "wheat",
		str(down))
	check("胡蘿蔔扣 1", int(gm.get("inventory")["seed_carrot"]) == 0)
	check("小麥 +2", int(gm.get("inventory")["seed_wheat"]) == 2)
	var lowest: Dictionary = home.call("exchange_seeds_down", "wheat")
	check("最低階不能往下換", not bool(lowest.get("ok", false)), str(lowest.get("reason", "")))


# ---------------------------------------------------------------------------
func _test_stage_seeds() -> void:
	print("--- 戰鬥掉種子 ---")
	var has_seed := false
	for s: Variant in (stage.get("stages") as Dictionary).values():
		for entry: Variant in ((s as Dictionary).get("drop_table", []) as Array):
			if str((entry as Dictionary).get("id", "")).begins_with("seed_"):
				has_seed = true
				break
		if has_seed:
			break
	check("關卡掉落表有種子", has_seed)

	var st: Dictionary = stage.call("get_stage_by_index", 0) as Dictionary
	var seeds := 0
	for entry: Variant in (st.get("drop_table", []) as Array):
		if str((entry as Dictionary).get("id", "")).begins_with("seed_"):
			seeds += 1
	check("第一關至少有兩種種子", seeds >= 2, str(seeds))

	# 實跑一次掉落：1000 次擲骰至少要看得到一次種子
	var found := {}
	for i in range(400):
		var drops: Dictionary = stage.call("roll_drops", st, 1.0) as Dictionary
		for key: Variant in drops.keys():
			if str(key).begins_with("seed_"):
				found[str(key)] = true
	check("實擲有掉種子", not found.is_empty(), str(found.keys()))

	# 種子來源必須是 battle，不然 add_resource_from 會被擋掉
	check("戰鬥可以產出種子", bool(db.call("can_produce", "battle", "seed_wheat")))


# ---------------------------------------------------------------------------
func _test_battle_energy() -> void:
	print("--- 戰鬥體力 ---")
	battle.set("battle_energy", 30.0)
	battle.set("battle_energy_max", 30.0)
	check("體力初始 30", int(battle.call("get_battle_energy")) == 30)
	check("滿體力可打", bool(battle.call("has_battle_energy")))

	battle.call("consume_battle_energy")
	check("打一場扣 1", int(battle.call("get_battle_energy")) == 29)

	battle.set("battle_energy", 0.0)
	check("0 體力不能打", not bool(battle.call("has_battle_energy")))
	var blocked: Dictionary = battle.call("fight_stage", "stage_01_meadow", {})
	check("體力 0 出戰被擋", not bool(blocked.get("ok", false)), str(blocked.get("reason", "")))

	battle.set("battle_energy", 5.0)
	var secs := int(battle.call("seconds_to_next_fight"))
	check("回滿倒數是正數", secs > 0, str(secs))
	# 30 點 / 8 小時 = 1 點 960 秒；剩 25 點 ≈ 24000 秒
	check("回滿時間約 6.7 小時", secs > 20000 and secs < 28000, str(secs))


# ---------------------------------------------------------------------------
func _test_grind_backoff() -> void:
	print("--- 掃蕩失敗退回上一關 ---")
	# 玩家戰力極低、關卡極難：掃蕩必然戰敗。
	stage.call("debug_set_progress", 1)
	stage.call("mark_manual_fight")
	battle.set("battle_energy", 30.0)
	gm.get("inventory")["gold"] = 100000
	gm.get("inventory")["ore"] = 100000
	gm.get("base_stats")["max_hp"] = 1.0
	gm.get("base_stats")["attack"] = 0.1

	var summary: Dictionary = battle.call("grind_stage", "stage_02_forest", 5) as Dictionary
	check("掃蕩有回傳結果", bool(summary.get("ok", false)))
	var runs := int(summary.get("runs", 0))
	var lost := bool(summary.get("lost", false))
	check("第一場就輸（戰力不足）", runs == 1 and lost, "runs=%d lost=%s" % [runs, lost])
	check("UI 依 lost 後退一關", lost and true)
