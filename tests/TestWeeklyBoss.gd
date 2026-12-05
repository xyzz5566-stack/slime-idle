extends Node

## ============================================================================
## TestWeeklyBoss.gd — 任務 2：每週 BOSS（訓練木樁）
##
## 驗的重點（全部走真實 BattleSystem，不 mock）：
##   1. 打一次木樁真的有傷害，且「單次最高」與「累計」各自累加
##   2. 木樁不反擊、不扣體力、不推進度、不掉資源
##   3. 門檻未達不能領；達標可領；同一階每週只能領一次
##   4. 獎勵真的進背包（種子／愛心幣），且不產金幣
##   5. 跨週（換週識別碼）時累計與領取紀錄歸零
## ============================================================================

var failures := 0
var passes := 0
var battle: Node
var gm: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	battle = get_node_or_null("/root/BattleSystem")
	gm = get_node_or_null("/root/GameManager")
	check("BattleSystem 存在", battle != null)
	check("GameManager 存在", gm != null)
	if battle == null or gm == null:
		_finish()
		return

	_test_run_and_accumulate()
	_test_no_side_effects()
	_test_tiers_and_claim()
	_test_rewards_in_inventory()
	_test_week_reset()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _test_run_and_accumulate() -> void:
	var first: Dictionary = battle.call("run_weekly_boss", {"seed": 1234}) as Dictionary
	check("試打回 ok", bool(first.get("ok", false)), str(first.get("reason", "")))
	var dmg := int(first.get("damage", 0))
	check("木樁有傷害", dmg > 0, str(dmg))
	check("單次最高 = 第一次傷害", int(first.get("best_damage", 0)) == dmg, str(first.get("best_damage")))
	check("累計 = 第一次傷害", int(first.get("total_damage", 0)) == dmg, str(first.get("total_damage")))

	var second: Dictionary = battle.call("run_weekly_boss", {"seed": 999}) as Dictionary
	var dmg2 := int(second.get("damage", 0))
	var total2 := int(second.get("total_damage", 0))
	check("第二次累計 = 兩次相加", total2 == dmg + dmg2, "%d + %d = %d" % [dmg, dmg2, total2])
	check("單次最高取較大值", int(second.get("best_damage", 0)) == maxi(dmg, dmg2),
		str(second.get("best_damage")))


func _test_no_side_effects() -> void:
	var energy_before := int(battle.call("get_battle_energy"))
	var stage_before := int(get_node("/root/StageSystem").get("highest_cleared"))
	var gold_before := int((gm.get("inventory") as Dictionary).get("gold", 0))
	battle.call("run_weekly_boss", {"seed": 7})
	check("不扣戰鬥體力", int(battle.call("get_battle_energy")) == energy_before)
	check("不推進關卡進度", int(get_node("/root/StageSystem").get("highest_cleared")) == stage_before)
	check("不產金幣", int((gm.get("inventory") as Dictionary).get("gold", 0)) == gold_before)

	var state: Dictionary = battle.call("get_weekly_boss_state") as Dictionary
	var tiers: Array = state.get("tiers", [])
	check("設定至少 6 階", tiers.size() >= 6, str(tiers.size()))
	var sorted := true
	var prev := -1
	for item: Variant in tiers:
		var need := int((item as Dictionary).get("damage", 0))
		if need <= prev:
			sorted = false
		prev = need
	check("門檻由低到高排序", sorted)
	check("有重置倒數", int(state.get("seconds_to_reset", 0)) > 0)


func _test_tiers_and_claim() -> void:
	# 從乾淨狀態開始，確保「未達標不可領」。
	battle.call("_ensure_weekly_boss_week")
	battle.set("_wb_total_damage", 0)
	battle.set("_wb_best_damage", 0)
	battle.set("_wb_claimed", {})

	var state: Dictionary = battle.call("get_weekly_boss_state") as Dictionary
	var first_tier: Dictionary = (state.get("tiers", []) as Array)[0]
	var tier_id := str(first_tier.get("id", ""))
	var deny: Dictionary = battle.call("claim_weekly_boss_tier", tier_id) as Dictionary
	check("未達標不能領", not bool(deny.get("ok", false)), str(deny.get("reason", "")))

	battle.set("_wb_total_damage", int(first_tier.get("damage", 0)))
	var ok_claim: Dictionary = battle.call("claim_weekly_boss_tier", tier_id) as Dictionary
	check("達標可領", bool(ok_claim.get("ok", false)), str(ok_claim.get("reason", "")))
	var again: Dictionary = battle.call("claim_weekly_boss_tier", tier_id) as Dictionary
	check("同階級不能重複領", not bool(again.get("ok", false)), str(again.get("reason", "")))

	var state2: Dictionary = battle.call("get_weekly_boss_state") as Dictionary
	var marked := false
	for item: Variant in (state2.get("tiers", []) as Array):
		if str((item as Dictionary).get("id", "")) == tier_id:
			marked = bool((item as Dictionary).get("claimed", false))
	check("領取後標記已領", marked)


func _test_rewards_in_inventory() -> void:
	# 把累計拉到最高階門檻，逐一領取並比對背包。
	var state: Dictionary = battle.call("get_weekly_boss_state") as Dictionary
	var tiers: Array = state.get("tiers", [])
	var top: Dictionary = tiers[tiers.size() - 1]
	battle.set("_wb_total_damage", int(top.get("damage", 0)))
	battle.set("_wb_claimed", {})

	var inv: Dictionary = gm.get("inventory") as Dictionary
	var seed_before := int(inv.get("seed_starfruit", 0))
	var hearts_before := int(inv.get("heart_coins", 0))
	var gold_before := int(inv.get("gold", 0))

	var granted_total := {}
	for item: Variant in tiers:
		var r: Dictionary = battle.call("claim_weekly_boss_tier", str((item as Dictionary).get("id", ""))) as Dictionary
		check("領取 %s" % str((item as Dictionary).get("id", "")), bool(r.get("ok", false)))
		var granted: Dictionary = r.get("rewards", {})
		for key: Variant in granted.keys():
			granted_total[str(key)] = int(granted_total.get(str(key), 0)) + int(granted[key])

	inv = gm.get("inventory") as Dictionary
	check("星星果種子實際進背包",
		int(inv.get("seed_starfruit", 0)) - seed_before == int(granted_total.get("seed_starfruit", 0)),
		"%d" % (int(inv.get("seed_starfruit", 0)) - seed_before))
	check("愛心幣實際進背包",
		int(inv.get("heart_coins", 0)) - hearts_before == int(granted_total.get("heart_coins", 0)),
		"%d" % (int(inv.get("heart_coins", 0)) - hearts_before))
	check("獎勵不發金幣", int(inv.get("gold", 0)) == gold_before)


func _test_week_reset() -> void:
	# 模擬跨週：把已記錄的週識別碼改成舊值，下一次存取就應重置。
	battle.set("_wb_week_id", "W0")
	battle.set("_wb_total_damage", 99999)
	battle.set("_wb_best_damage", 5000)
	battle.set("_wb_claimed", {"tier_1": true})
	battle.call("_ensure_weekly_boss_week")
	check("跨週累計歸零", int(battle.get("_wb_total_damage")) == 0)
	check("跨週最高歸零", int(battle.get("_wb_best_damage")) == 0)
	check("跨週領取紀錄清空", (battle.get("_wb_claimed") as Dictionary).is_empty())
	check("週識別碼已更新", str(battle.get("_wb_week_id")) != "W0")
