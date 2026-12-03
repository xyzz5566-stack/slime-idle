extends Node

var failures := 0
var gm: Node
var stage: Node
var cooking: Node
var battle: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func set_stats(hp: float, atk: float, spd: float, crit: float) -> void:
	gm.base_stats["max_hp"] = hp
	gm.base_stats["attack"] = atk
	gm.base_stats["attack_speed"] = spd
	gm.base_stats["crit_rate"] = crit


func _ready() -> void:
	gm = get_node("/root/GameManager")
	stage = get_node("/root/StageSystem")
	cooking = get_node("/root/CookingSystem")
	battle = get_node("/root/BattleSystem")

	check("autoloads exist", gm != null and stage != null and cooking != null and battle != null)
	check("enemies loaded", battle.enemies.size() >= 6, str(battle.enemies.size()))
	check("battle config loaded", is_equal_approx(battle.crit_multiplier, 2.0), str(battle.crit_multiplier))

	# =====================================================================
	# 一、遞減進度系統
	# =====================================================================
	print("--- 遞減進度 ---")
	check("decay configured", is_equal_approx(stage.progress_repeat_decay, 0.05), str(stage.progress_repeat_decay))
	check("per_repeat configured", is_equal_approx(stage.progress_per_repeat, 0.25), str(stage.progress_per_repeat))

	# 全部關卡通關 = 1 + 關卡數*2（關卡數會隨內容增加，不寫死）
	var stage_total := int(stage.get_stage_count())
	var all_cleared_expect := 1 + stage_total * 2
	stage.debug_set_progress(stage_total - 1, 0)
	check("all stages cleared", stage.get_progress_score() == all_cleared_expect,
		"%d expected %d" % [stage.get_progress_score(), all_cleared_expect])
	check("no repeats yet", stage.get_repeat_clear_count() == 0, str(stage.get_repeat_clear_count()))

	# 第一次重複：+0.25 → 11.25 → floor 11
	check("next gain at n=0 is 0.25", is_equal_approx(stage.get_next_repeat_gain(), 0.25), str(stage.get_next_repeat_gain()))
	stage.total_clears += 1
	stage.repeat_progress += 0.25
	check("after 1 repeat still floored", stage.get_progress_score() == all_cleared_expect,
		str(stage.get_progress_score()))
	check("next gain at n=1 decays", is_equal_approx(stage.get_next_repeat_gain(), 0.25 / 1.05), str(stage.get_next_repeat_gain()))

	# 第 20 次重複的單次收益應約為一半
	stage.debug_set_progress(stage_total - 1, 20)
	var g20: float = float(stage.get_next_repeat_gain())
	check("20th repeat gain ~half", is_equal_approx(g20, 0.25 / (1.0 + 20.0 * 0.05)), str(g20))
	check("20th repeat < half of first", g20 < 0.125 + 0.0001, str(g20))

	# 遞減收斂：100 次重複的總量遠小於線性 100*0.25=25
	var p100: float = float(stage._recompute_repeat_progress(100))
	check("100 repeats sublinear", p100 < 25.0 * 0.5, "%.2f vs linear 25" % p100)
	print("  (100 repeats -> %.2f 分，線性會是 25)" % p100)

	# 進度不回退：反覆 debug_set_progress 應為累加結果
	stage.debug_set_progress(4, 10)
	var a: int = int(stage.get_progress_score())
	stage.debug_set_progress(4, 10)
	check("recompute deterministic", stage.get_progress_score() == a, str(stage.get_progress_score()))

	# =====================================================================
	# 二、敵人與戰力
	# =====================================================================
	print("--- 戰鬥數值 ---")
	set_stats(1000.0, 100.0, 1.0, 0.0)
	check("dps = atk*spd", is_equal_approx(battle.get_player_dps(), 100.0), str(battle.get_player_dps()))

	set_stats(1000.0, 100.0, 1.0, 0.5)
	# 100 * 1 * (1 + 0.5*(2-1)) = 150
	check("dps with crit", is_equal_approx(battle.get_player_dps(), 150.0), str(battle.get_player_dps()))

	set_stats(500.0, 100.0, 1.0, 0.0)
	check("player max hp", is_equal_approx(battle.get_player_max_hp(), 500.0), str(battle.get_player_max_hp()))

	# 敵人實例展開
	var s1: Dictionary = stage.get_stage_by_id("stage_01_meadow")
	var inst: Array = battle.build_enemies(s1)
	check("stage1 enemy instances", inst.size() == 3, str(inst.size()))
	check("stage1 first is green slime", str(inst[0]["id"]) == "slime_green", str(inst[0]["id"]))
	check("stage1 enemy hp = 60", is_equal_approx(float(inst[0]["max_hp"]), 60.0), str(inst[0]["max_hp"]))

	# 關卡倍率
	var s3: Dictionary = stage.get_stage_by_id("stage_03_cave")
	var inst3: Array = battle.build_enemies(s3)
	# rock base 240 * 1.8 = 432
	check("stage3 rock hp scaled", is_equal_approx(float(inst3[0]["max_hp"]), 432.0), str(inst3[0]["max_hp"]))
	# atk 11 * 1.45 = 15.95
	check("stage3 atk scaled", is_equal_approx(float(inst3[0]["attack"]), 15.95), str(inst3[0]["attack"]))

	# =====================================================================
	# 三、戰鬥模擬
	# =====================================================================
	print("--- 戰鬥模擬 ---")

	# 3a. 壓倒性戰力 → 必勝，且時間很短
	set_stats(99999.0, 5000.0, 5.0, 0.0)
	var win: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 12345})
	check("strong player wins", bool(win.get("victory", false)) , str(win.get("reason", "")))
	check("all enemies killed", int(win.get("enemies_killed", 0)) == 3, str(win.get("enemies_killed")))
	check("win is fast", float(win.get("duration", 999.0)) < 1.0, str(win.get("duration")))
	check("no damage taken", is_equal_approx(float(win.get("damage_taken", -1.0)), 0.0), str(win.get("damage_taken")))

	# 3b. 戰鬥力不足 → 時間到
	set_stats(99999.0, 0.5, 0.5, 0.0)
	var lose_time: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 1, "max_seconds": 5.0})
	check("weak player does not win", bool(lose_time.get("victory", true)) == false)
	check("reason timeout", str(lose_time.get("reason", "")) == "timeout", str(lose_time.get("reason")))

	# 3c. 血量不足 → 陣亡
	set_stats(10.0, 0.5, 0.5, 0.0)
	var dead: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 1, "max_seconds": 60.0})
	check("low hp dies", bool(dead.get("victory", true)) == false)
	check("reason player_dead", str(dead.get("reason", "")) == "player_dead", str(dead.get("reason")))
	check("hp is 0", is_equal_approx(float(dead.get("player_hp", -1.0)), 0.0), str(dead.get("player_hp")))

	# 3d. 同 seed 必得同結果（可重現性 — 掛機結算的關鍵）
	set_stats(300.0, 40.0, 1.2, 0.2)
	var r1: Dictionary = battle.resolve_battle("stage_02_forest", {"seed": 42})
	var r2: Dictionary = battle.resolve_battle("stage_02_forest", {"seed": 42})
	check("same seed -> same duration", is_equal_approx(float(r1["duration"]), float(r2["duration"])), "%s vs %s" % [r1["duration"], r2["duration"]])
	check("same seed -> same damage", is_equal_approx(float(r1["damage_dealt"]), float(r2["damage_dealt"])), "%s vs %s" % [r1["damage_dealt"], r2["damage_dealt"]])
	check("same seed -> same crits", int(r1["crits"]) == int(r2["crits"]), "%s vs %s" % [r1["crits"], r2["crits"]])

	# 不同 seed 通常會不同（避免 RNG 沒接上）
	var r3: Dictionary = battle.resolve_battle("stage_02_forest", {"seed": 43})
	var different := not is_equal_approx(float(r1["damage_dealt"]), float(r3["damage_dealt"])) or int(r1["crits"]) != int(r3["crits"])
	check("different seed -> different outcome", different, "%s vs %s" % [r1["crits"], r3["crits"]])

	# 3e. 事件流
	var ev: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 7, "record_events": true})
	var events: Array = ev.get("events", [])
	check("events recorded", events.size() > 0, str(events.size()))
	var first_event: Dictionary = events[0]
	check("first event is player_hit", str(first_event.get("type", "")) == "player_hit", str(first_event.get("type")))
	var last_event: Dictionary = events[events.size() - 1]
	check("last event is enemy_died", str(last_event.get("type", "")) == "enemy_died", str(last_event.get("type")))
	# 事件時間必須遞增
	var monotonic := true
	var prev := -1.0
	for e: Variant in events:
		var tt := float((e as Dictionary).get("t", 0.0))
		if tt < prev:
			monotonic = false
			break
		prev = tt
	check("events monotonic in time", monotonic)

	# 3f. 爆擊統計合理
	set_stats(99999.0, 10.0, 20.0, 1.0)  # 100% 爆擊
	var always_crit: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 9})
	check("100% crit rate -> all crits", int(always_crit["crits"]) == int(always_crit["hits"]), "%s/%s" % [always_crit["crits"], always_crit["hits"]])

	set_stats(99999.0, 10.0, 20.0, 0.0)
	var no_crit: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 9})
	check("0% crit rate -> no crits", int(no_crit["crits"]) == 0, str(no_crit["crits"]))

	# =====================================================================
	# 四、戰鬥前預覽
	# =====================================================================
	print("--- 戰前預覽 ---")
	set_stats(1000.0, 100.0, 1.0, 0.0)
	var pv: Dictionary = battle.preview_battle("stage_01_meadow")
	check("preview ok", bool(pv.get("ok", false)) == true)
	check("preview enemy count", int(pv.get("enemy_count", 0)) == 3, str(pv.get("enemy_count")))
	check("preview total hp", is_equal_approx(float(pv.get("total_enemy_hp", 0.0)), 205.0), str(pv.get("total_enemy_hp")))
	# 205 hp / 100 dps = 2.05s，限時 60s → 可通關
	check("preview clearable", bool(pv.get("likely_clearable", false)) == true)
	check("preview estimated", is_equal_approx(float(pv.get("estimated_clear_seconds", 0.0)), 2.05), str(pv.get("estimated_clear_seconds")))

	set_stats(1000.0, 1.0, 0.1, 0.0)
	var pv2: Dictionary = battle.preview_battle("stage_01_meadow")
	check("preview not clearable when weak", bool(pv2.get("likely_clearable", true)) == false, str(pv2.get("estimated_clear_seconds")))

	var pv_bad: Dictionary = battle.preview_battle("stage_does_not_exist")
	check("preview invalid stage", bool(pv_bad.get("ok", true)) == false)

	# =====================================================================
	# 五、完整流程：fight_stage
	# =====================================================================
	print("--- 完整戰鬥流程 ---")
	set_stats(99999.0, 5000.0, 5.0, 0.0)
	gm.inventory["gold"] = 10000
	gm.inventory["ore"] = 1000
	stage.debug_set_progress(-1, 0)

	# stage_02 尚未解鎖，必須被擋下（這是防護正確的行為）
	var locked: Dictionary = battle.fight_stage("stage_02_forest", {"seed": 100})
	check("locked stage rejected", bool(locked.get("ok", true)) == false, str(locked.get("reason", "")))
	check("locked stage costs nothing", int(gm.inventory["gold"]) == 10000, str(gm.inventory["gold"]))

	# 解鎖並通關 stage_01，才前進到 stage_02
	var pre: Dictionary = battle.fight_stage("stage_01_meadow", {"seed": 99})
	check("stage1 cleared to unlock stage2", bool(pre.get("cleared", false)) == true)
	check("stage2 unlocked now", bool((stage.can_challenge("stage_02_forest") as Dictionary).get("ok", false)) == true)

	var gold_before := int(gm.inventory["gold"])
	var fight: Dictionary = battle.fight_stage("stage_02_forest", {"seed": 100})
	# stage_02 需要 gold 50 入場費
	check("fight ok", bool(fight.get("ok", false)) , str(fight.get("reason", "")))
	check("fight cleared", bool(fight.get("cleared", false)) == true)
	check("drops given", not (fight.get("drops", {}) as Dictionary).is_empty(), str(fight.get("drops", {})))
	check("entry cost charged", int(gm.inventory["gold"]) != gold_before, "before=%d after=%d" % [gold_before, int(gm.inventory["gold"])])

	# 進度推進：stage_02 是 index 1，但 stage_01 沒打過 → highest_cleared 應變成 1
	check("progress advanced to stage2", stage.highest_cleared == 1, str(stage.highest_cleared))

	# 重複通關累積 repeat_progress
	var repeat_before: float = float(stage.repeat_progress)
	var fight2: Dictionary = battle.fight_stage("stage_02_forest", {"seed": 101})
	check("repeat fight ok", bool(fight2.get("ok", false)) == true)
	check("repeat not first clear", bool(fight2.get("first_clear", true)) == false)
	check("repeat_progress increased", stage.repeat_progress > repeat_before, "%.4f -> %.4f" % [repeat_before, stage.repeat_progress])

	# 打輸不推進度
	set_stats(1.0, 0.1, 0.1, 0.0)
	gm.inventory["gold"] = 10000
	var lose: Dictionary = battle.fight_stage("stage_01_meadow", {"seed": 5})
	check("lose fight returns ok", bool(lose.get("ok", false)) , str(lose.get("reason", "")))
	check("lose not cleared", bool(lose.get("cleared", true)) == false)
	check("lose gives no drops", (lose.get("drops", {}) as Dictionary).is_empty(), str(lose.get("drops", {})))

	# =====================================================================
	# 六、掛機掃蕩
	# =====================================================================
	print("--- 掛機掃蕩 ---")
	set_stats(99999.0, 5000.0, 5.0, 0.0)
	gm.inventory["gold"] = 10000
	var grind: Dictionary = battle.grind_stage("stage_01_meadow", 5)
	check("grind ran", int(grind.get("runs", 0)) == 5, str(grind.get("runs")))
	check("grind all wins", int(grind.get("wins", 0)) == 5, str(grind.get("wins")))
	check("grind accumulated drops", not (grind.get("total_drops", {}) as Dictionary).is_empty(), str(grind.get("total_drops")))
	check("grind gold > single run", int((grind.get("total_drops", {}) as Dictionary).get("gold", 0)) > 0, str((grind.get("total_drops", {}) as Dictionary)))

	# =====================================================================
	# 六之二、掃蕩解鎖：歷史曾首通即永久開放（不再要求當日出戰）
	# =====================================================================
	print("--- 掃蕩永久解鎖 ---")
	stage.last_manual_fight_date = ""
	check("no manual fight today", stage.has_fought_today() == false, stage.last_manual_fight_date)
	check("grind open after historic clear", bool((stage.can_grind() as Dictionary).get("ok", false)) == true)

	# 沒首通過的關卡仍然要擋：掃蕩只開放「已經打贏過」的進度。
	var future_id := str(stage.stage_order[stage.stage_order.size() - 1])
	var future_gate: Dictionary = stage.can_grind(future_id) as Dictionary
	check("grind still blocked for uncleared stage", bool(future_gate.get("ok", true)) == false,
		str(future_gate.get("reason", "")))
	var blocked: Dictionary = battle.grind_stage(future_id, 5)
	check("blocked grind returns ok=false", bool(blocked.get("ok", true)) == false)
	check("blocked grind did nothing", int(blocked.get("runs", -1)) == 0, str(blocked.get("runs")))

	# 手動出戰仍會記錄「今天打過」（每日首勝加成需要這個計數）。
	gm.inventory["gold"] = 10000
	var manual: Dictionary = battle.fight_stage("stage_01_meadow", {"seed": 7})
	check("manual fight ok", bool(manual.get("ok", false)) , str(manual.get("reason", "")))
	check("manual fight marks today", stage.has_fought_today() == true, stage.last_manual_fight_date)

	# 打輸也算「今天出戰過」：資格看的是有沒有進場，不是成績。
	stage.last_manual_fight_date = ""
	set_stats(1.0, 0.1, 0.1, 0.0)
	var lost_manual: Dictionary = battle.fight_stage("stage_01_meadow", {"seed": 5})
	check("losing fight still counts as daily fight",
		bool(lost_manual.get("cleared", true)) == false and stage.has_fought_today() == true,
		stage.last_manual_fight_date)

	# 掃蕩內部呼叫不該被記成手動出戰（否則掃蕩會偷吃每日手動名額）。
	stage.last_manual_fight_date = ""
	set_stats(99999.0, 5000.0, 5.0, 0.0)
	var self_unlock: Dictionary = battle.fight_stage("stage_01_meadow", {"seed": 8, "is_grind": true})
	check("is_grind fight does not claim daily slot",
		bool(self_unlock.get("ok", false)) == true and stage.has_fought_today() == false,
		stage.last_manual_fight_date)

	# 每日首勝加成：前 2 次手動通關 +50% 掉落與經驗，掃蕩不吃。
	print("--- 每日首勝加成 ---")
	stage.last_manual_fight_date = ""
	stage.manual_fights_today = 0
	check("daily bonus full at day start", int(stage.call("daily_bonus_left")) == 2,
		str(stage.call("daily_bonus_left")))
	set_stats(99999.0, 5000.0, 5.0, 0.0)
	gm.inventory["gold"] = 10000
	var bonus_first: Dictionary = battle.fight_stage("stage_01_meadow", {"seed": 11})
	check("first manual clear takes bonus", bool(bonus_first.get("daily_bonus", false)) == true
		and int(stage.call("daily_bonus_left")) == 1, str(stage.call("daily_bonus_left")))
	var sweep_no_bonus: Dictionary = battle.grind_stage("stage_01_meadow", 1)
	var sweep_results: Array = sweep_no_bonus.get("results", []) as Array
	check("sweep never takes daily bonus", sweep_results.is_empty()
		or bool((sweep_results[0] as Dictionary).get("daily_bonus", false)) == false)
	check("daily bonus left unchanged by sweep", int(stage.call("daily_bonus_left")) == 1,
		str(stage.call("daily_bonus_left")))

	# 存檔往返要保留今日次數
	stage.last_manual_fight_date = "2031-05-05"
	gm.save_game()
	stage.last_manual_fight_date = ""
	gm.load_game()
	check("daily fight date survives save", stage.last_manual_fight_date == "2031-05-05", stage.last_manual_fight_date)

	# =====================================================================
	# 七、數值極端情況
	# =====================================================================
	print("--- 邊界條件 ---")
	# 0 攻速不應除以零
	set_stats(100.0, 100.0, 0.0, 0.0)
	var zero_spd: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 3, "max_seconds": 3.0})
	check("zero attack speed no crash", bool(zero_spd.get("ok", false)) , str(zero_spd.get("reason", "")))

	# 0 攻擊力仍能靠最低傷害慢慢打
	set_stats(99999.0, 0.0, 10.0, 0.0)
	var zero_atk: Dictionary = battle.resolve_battle("stage_01_meadow", {"seed": 3})
	check("zero attack still deals min damage", float(zero_atk.get("damage_dealt", 0.0)) > 0.0, str(zero_atk.get("damage_dealt")))

	# 關卡不存在
	var bad: Dictionary = battle.resolve_battle("nope")
	check("invalid stage rejected", bool(bad.get("ok", true)) == false)

	# 空敵人池
	var empty_stage := {"id": "empty", "enemy_pool": [], "clear_seconds": 10}
	check("empty pool -> no instances", battle.build_enemies(empty_stage).is_empty())

	print("=== FAILURES: ", failures, " ===")
	get_tree().quit(0 if failures == 0 else 1)
