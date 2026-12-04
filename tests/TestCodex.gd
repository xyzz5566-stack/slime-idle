extends Node

## ============================================================================
## TestCodex.gd — 圖鑑與職業成就
##
## 驗的是「規則」不是「有回 ok」：
##   1 圖鑑解鎖永久（重置職業後仍在）
##   2 獎勵只能領一次，金額正確
##   3 套裝加成在條件滿足時才啟動，且加進戰鬥屬性
##   4 隱藏成就【全能史萊姆大師】與重置半價
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var slime: Node
var codex: Node
var ach: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	slime = get_node_or_null("/root/SlimeLevelSystem")
	codex = get_node_or_null("/root/CodexSystem")
	ach = get_node_or_null("/root/AchievementSystem")
	_run()


func _run() -> void:
	check("CodexSystem 存在", codex != null)
	check("AchievementSystem 存在", ach != null)
	if codex == null or slime == null:
		_finish()
		return

	# --- 轉職 → 圖鑑解鎖 ---
	# 直接把等級與突破狀態推到 Lv.10，模擬「已完成 Lv.10 突破」。
	slime.set("level", 10)
	var claimed: Dictionary = slime.get("claimed") as Dictionary
	claimed[10] = true
	check("可以轉職", bool((slime.call("can_choose_job") as Dictionary).get("ok", false)))

	var r1: Dictionary = slime.call("choose_job", "knight") as Dictionary
	check("轉職成功 knight", bool(r1.get("ok", false)), str(r1))
	check("job_id = knight", str(slime.get("job_id")) == "knight")
	check("job_history 有 knight", (slime.get("job_history") as Array).has("knight"))

	codex.call("refresh")
	check("圖鑑 job:knight 解鎖", bool(codex.call("is_unlocked", "job:knight")))
	check("圖鑑未解鎖 mage", not bool(codex.call("is_unlocked", "job:mage")))

	# 領取職業獎勵：30 愛心幣
	var hearts_before := int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	var claim1: Dictionary = codex.call("claim", "job:knight") as Dictionary
	check("領取職業獎勵成功", bool(claim1.get("ok", false)), str(claim1))
	var hearts_after := int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	check("愛心幣 +30", hearts_after - hearts_before == 30, "%d -> %d" % [hearts_before, hearts_after])
	var claim2: Dictionary = codex.call("claim", "job:knight") as Dictionary
	check("不能重複領取", not bool(claim2.get("ok", false)))
	check("重複領取理由", str(claim2.get("reason", "")).contains("已領取"))

	# --- 重置職業不影響圖鑑 ---
	var reset: Dictionary = slime.call("reset_job") as Dictionary
	check("重置職業成功", bool(reset.get("ok", false)), str(reset))
	check("job_id 回到 none", str(slime.get("job_id")) == "none")
	codex.call("refresh")
	check("重置後圖鑑仍解鎖 knight", bool(codex.call("is_unlocked", "job:knight")))
	check("重置後獎勵仍為已領", bool((codex.get("claimed") as Dictionary).get("job:knight", false)))

	# --- 第二、第三職業 → 全職制霸 ---
	for job_id: String in ["mage", "artisan"]:
		var rr: Dictionary = slime.call("choose_job", job_id) as Dictionary
		check("轉職 %s" % job_id, bool(rr.get("ok", false)), str(rr))
		if job_id != "artisan":
			slime.call("reset_job")
	codex.call("refresh")
	check("三個職業都解鎖", (codex.call("entries_of", "jobs") as Array).all(
		func(e: Dictionary) -> bool: return bool(e.get("unlocked", false))))

	var sets: Array = codex.call("active_sets") as Array
	var set_ids: Array[String] = []
	for s: Variant in sets:
		set_ids.append(str((s as Dictionary).get("id", "")))
	check("全職制霸已啟動", set_ids.has("set_all_jobs"), str(set_ids))

	var mods: Dictionary = codex.call("get_stat_modifiers") as Dictionary
	check("圖鑑攻擊 +5%", is_equal_approx(float(mods.get("attack_percent", 0.0)), 0.05),
		str(mods.get("attack_percent")))
	check("圖鑑戰鬥經驗 +10%", is_equal_approx(float(mods.get("battle_exp_percent", 0.0)), 0.10))

	# --- 圖鑑加成確實進戰鬥屬性 ---
	var stats: Dictionary = gm.call("get_player_combat_stats") as Dictionary
	var base_hp := float((gm.get("base_stats") as Dictionary).get("max_hp", 0.0))
	var expect_hp := base_hp * 1.05
	check("戰鬥最大生命吃到圖鑑 +5%", float(stats.get("max_hp", 0.0)) >= expect_hp - 0.01,
		"%.1f vs %.1f" % [float(stats.get("max_hp", 0.0)), expect_hp])

	# --- 技能里程碑與工匠/法師套裝 ---
	var skills: Dictionary = {
		"spinning_shield": 5, "thorns_nova": 5, "vampiric_cleave": 5,
		"chain_lightning": 5, "frost_nova": 5, "explosive_fireball": 5,
		"auto_turret": 5, "time_bomb": 5, "alchemy_bounty": 5,
	}
	codex.call("report_run_skills", skills)
	codex.call("refresh")
	var set_ids2: Array[String] = []
	for s2: Variant in (codex.call("active_sets") as Array):
		set_ids2.append(str((s2 as Dictionary).get("id", "")))
	check("騎士專精啟動", set_ids2.has("set_knight_mastery"), str(set_ids2))
	check("法師專精啟動", set_ids2.has("set_mage_mastery"))
	check("工匠專精啟動", set_ids2.has("set_artisan_mastery"))

	var mods2: Dictionary = codex.call("get_stat_modifiers") as Dictionary
	check("生命 +3% + 全職 5%", is_equal_approx(float(mods2.get("max_hp_percent", 0.0)), 0.08),
		str(mods2.get("max_hp_percent")))
	check("攻擊 +3% + 全職 5%", is_equal_approx(float(mods2.get("attack_percent", 0.0)), 0.08))
	check("掉落 +3%", is_equal_approx(float(mods2.get("battle_loot_percent", 0.0)), 0.03))

	# 技能解鎖獎勵（首次 10 / Lv.5 再 20）
	codex.call("refresh")
	var skill_entry_unlocked := false
	var skill_max_unlocked := false
	for e: Dictionary in (codex.call("entries_of", "skills") as Array):
		if str(e.get("id", "")) == "skill:spinning_shield" and bool(e.get("unlocked", false)):
			skill_entry_unlocked = true
		if str(e.get("id", "")) == "skill:spinning_shield:5" and bool(e.get("unlocked", false)):
			skill_max_unlocked = true
	check("技能首次解鎖條目", skill_entry_unlocked)
	check("技能 Lv.5 里程碑條目", skill_max_unlocked)

	# --- 職業成就與隱藏終極成就 ---
	# 見習鐵衛：職業=騎士 + 5 場勝利（requires_job 需當前職業，故先切回騎士）
	slime.call("reset_job")
	var ok_job: Dictionary = slime.call("choose_job", "knight") as Dictionary
	check("切回騎士", bool(ok_job.get("ok", false)), str(ok_job))

	# 真的走一次記錄流程，確認計數會累加（不是只有欄位存在）。
	# 計數來源沒接線的話，【不屈壁壘】永遠停在 0（實際發生過）。
	var battle_sys := get_node_or_null("/root/BattleSystem")
	if battle_sys != null:
		var guard_before := int(ach.call("value_of", "knight_guard_triggered"))
		battle_sys.call("_record_achievements", {
			"damage_taken": 10.0, "hp_ratio": 1.0,
			"enemy_hits": 7, "enemies_killed": 3,
		})
		check("騎士受擊累計護盾觸發",
			int(ach.call("value_of", "knight_guard_triggered")) == guard_before + 7,
			str(ach.call("value_of", "knight_guard_triggered")))
		var mage_before := int(ach.call("value_of", "mage_skill_kills"))
		slime.call("reset_job")
		slime.call("choose_job", "mage")
		battle_sys.call("_record_achievements", {
			"damage_taken": 10.0, "hp_ratio": 1.0,
			"enemy_hits": 2, "enemies_killed": 4,
		})
		check("法師擊殺累計",
			int(ach.call("value_of", "mage_skill_kills")) == mage_before + 4,
			str(ach.call("value_of", "mage_skill_kills")))
		slime.call("reset_job")
		slime.call("choose_job", "knight")
	for i in range(5):
		ach.call("bump_job", "job_knight_wins", "knight")
	check("見習鐵衛解鎖", bool(ach.call("is_unlocked", "job_knight_5")))

	var before_coins := int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	var claim_ach: Dictionary = ach.call("claim_reward", "job_knight_5") as Dictionary
	check("成就獎勵可領取", bool(claim_ach.get("ok", false)), str(claim_ach))
	check("成就愛心幣 +20",
		int((gm.get("inventory") as Dictionary).get("heart_coins", 0)) - before_coins == 20)
	check("成就永久生命 +50",
		is_equal_approx(float((ach.call("get_permanent_bonus") as Dictionary).get("max_hp", 0.0)), 50.0))

	# 三個進階成就 → 隱藏全能大師
	for m: String in ["knight_guard_triggered:100", "mage_skill_kills:500"]:
		var parts := m.split(":")
		ach.call("bump", parts[0], int(parts[1]), true)
	ach.call("bump", "artisan_turrets_deployed", 50, true)
	# 轉職回對應職業才能解鎖（requires_job）
	for jid: String in ["knight", "mage", "artisan"]:
		if str(slime.get("job_id")) != jid:
			slime.call("reset_job")
			slime.call("choose_job", jid)
		ach.call("_check_unlocks")
	check("不屈壁壘解鎖", bool(ach.call("is_unlocked", "job_knight_100")))
	check("災厄詠唱者解鎖", bool(ach.call("is_unlocked", "job_mage_500")))
	check("戰場工程師解鎖", bool(ach.call("is_unlocked", "job_artisan_engineering")))
	ach.call("_check_unlocks")
	check("全能史萊姆大師解鎖", bool(ach.call("is_unlocked", "all_job_master")))

	# 職業成就的計數來源：沒有接線就永遠解不開（實際發生過）。
	# 騎士：受擊次數 → 護盾觸發；法師：擊殺數；工匠：砲台 + 後場收成。
	if battle_sys != null:
		var battle_try: Dictionary = battle_sys.call(
			"resolve_battle", "stage_01_meadow") as Dictionary
		check("戰鬥結果帶 enemy_hits", battle_try.has("enemy_hits"), str(battle_try.get("reason", "")))

	# 職業頭飾：成就獎勵要真的解鎖外觀（不是只有文字寫著「解鎖」）。
	check("不屈壁壘頭飾已解鎖",
		bool(gm.call("is_cosmetic_unlocked", "headwear_id", "hat_royal_helm")))
	check("戰場工程師頭飾已解鎖",
		bool(gm.call("is_cosmetic_unlocked", "headwear_id", "hat_gear_goggle")))
	check("頭飾清單回傳外觀 id",
		(ach.call("unlocked_headgears") as Array).has("hat_royal_helm"),
		str(ach.call("unlocked_headgears")))
	check("可佩戴解鎖的頭飾",
		bool(gm.call("equip_cosmetic", "headwear_id", "hat_royal_helm")))
	check("未解鎖頭飾不可佩戴",
		not bool(gm.call("equip_cosmetic", "headwear_id", "hat_bow")))

	# 重置半價
	var cost := int(slime.call("effective_reset_cost"))
	check("重置費用減半 25", cost == 25, str(cost))

	# 三冠王冠全屬性 +2%
	ach.call("toggle_equip", "all_job_master")
	check("三冠王冠佩戴", (ach.get("equipped") as Array).has("all_job_master"))
	check("全屬性徽章作用於攻擊", float(ach.call("get_stat_bonus", "battle_atk")) > 0.0,
		str(ach.call("get_stat_bonus", "battle_atk")))
	check("all_stats 也給生命", float(ach.call("get_stat_bonus", "battle_hp")) > 0.0)

	_finish()


func _finish() -> void:
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	if failures > 0:
		print("=== FAILURES: %d ===" % failures)
	get_tree().quit(0 if failures == 0 else 1)
