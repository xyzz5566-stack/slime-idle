extends RefCounted

## ============================================================================
## BattleRewardHelper.gd — BattleSystem 的獎勵／結算子模組（Facade 內部）
##
## 只被 BattleSystem.gd 持有；對外一律經由 BattleSystem 的公開函式轉呼叫。
## 本檔負責：完整出戰流程（入場費、體力、掉落發放）、掃蕩結算、Boss 判定、
## 中途陣亡的波次保底比例掉落、成就／職業／技能進度回報、每週 BOSS 獎勵。
## 需要主系統資料（體力、RNG、StageSystem、訊號）時，一律透過 system 實例。
## ============================================================================

var system: Node = null


func setup(owner_system: Node) -> void:
	system = owner_system


func _read(source: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = source.get(key, fallback)
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return fallback
	var number: float = float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number


func _number(source: Dictionary, key: Variant, fallback: float) -> float:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	var type: int = typeof(value)
	if type != TYPE_FLOAT and type != TYPE_INT:
		return fallback
	var number: float = float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number


# ----------------------------------------------------------------------------
# 進度／成就回報
# ----------------------------------------------------------------------------

## 職業里程碑計數：只用來累積成就進度，不影響戰鬥數值。
func record_job_progress() -> void:
	var ach: Node = system.get_node_or_null("/root/AchievementSystem")
	var slime: Node = system.get_node_or_null("/root/SlimeLevelSystem")
	if ach == null or slime == null:
		return
	var jid: String = str(slime.get("job_id"))
	if jid == "none":
		return
	ach.call("bump", "job_%s_wins" % jid, 1)


## 戰鬥結束後把本場技能等級併進圖鑑（歷史最高），並檢查職業三招滿等里程碑。
func record_run_skills() -> void:
	var codex: Node = system.get_node_or_null("/root/CodexSystem")
	var slime: Node = system.get_node_or_null("/root/SlimeLevelSystem")
	if codex == null or slime == null:
		return
	var run: Variant = slime.get("run_skills")
	if typeof(run) != TYPE_DICTIONARY:
		return
	var skills: Dictionary = (run as Dictionary).duplicate()
	if skills.is_empty():
		return
	codex.call("report_run_skills", skills)

	var ach: Node = system.get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return
	var jid: String = str(slime.get("job_id"))
	var groups: Dictionary = {
		"knight": ["spinning_shield", "thorns_nova", "vampiric_cleave"],
		"mage": ["chain_lightning", "frost_nova", "explosive_fireball"],
		"artisan": ["auto_turret", "time_bomb", "alchemy_bounty"],
	}
	if not groups.has(jid):
		return
	var all_max: bool = true
	for sid: Variant in (groups[jid] as Array):
		if int(skills.get(str(sid), 0)) < 5:
			all_max = false
			break
	if all_max:
		ach.call("bump", "%s_triple_max" % jid, 1)

	# 工匠【戰場工程師】的「累計部署砲台」：本場有自動小砲台就依等級計數。
	if jid == "artisan":
		var turrets: int = int(skills.get("auto_turret", 0))
		if turrets > 0:
			ach.call("bump", "artisan_turrets_deployed", turrets)


## 戰鬥成就：毫髮無傷通關、殘血反殺 Boss。
func record_achievements(battle: Dictionary) -> void:
	var ach: Node = system.get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return
	if float(battle.get("damage_taken", 0.0)) <= 0.01:
		ach.call("bump", "no_damage_clears", 1)

	var slime: Node = system.get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	var jid: String = str(slime.get("job_id"))
	match jid:
		"knight":
			var guard: int = int(battle.get("enemy_hits", 0))
			if guard > 0:
				ach.call("bump", "knight_guard_triggered", guard)
		"mage":
			var kills: int = int(battle.get("enemies_killed", 0))
			if kills > 0:
				ach.call("bump", "mage_skill_kills", kills)
	# 殘血 <10% 擊敗 Boss。
	var hp_ratio: float = float(battle.get("hp_ratio", 1.0))
	if hp_ratio > 0.0 and hp_ratio < 0.1:
		ach.call("bump", "clutch_wins", 1)


# ----------------------------------------------------------------------------
# 完整流程（含入場費與掉落）
# ----------------------------------------------------------------------------

## 打一場關卡：檢查解鎖 → 扣入場費 → 模擬 → 勝利則結算掉落與進度。
## options.is_grind=true 表示這是掃蕩內部呼叫：不計入「今日手動出戰」。
func fight_stage(stage_id: String, options: Dictionary = {}) -> Dictionary:
	var stage: Node = system.get("_stage") as Node
	if stage == null:
		return {"ok": false, "reason": "StageSystem 未就緒"}

	# 掃蕩只驗「是否曾首通」（can_grind）；手動挑戰才走 can_challenge。
	var is_grind: bool = bool(options.get("is_grind", false))
	var check: Dictionary = stage.call("can_grind" if is_grind else "can_challenge", stage_id) as Dictionary
	if not bool(check.get("ok", false)):
		return {"ok": false, "reason": str(check.get("reason", "無法挑戰"))}

	# 戰鬥體力：先確認還有場次，再進入（掃蕩也吃同一份體力）。
	if not bool(system.call("has_battle_energy")):
		return {"ok": false, "reason": "戰鬥體力不足，等它回復"}

	# 每日出戰鎖：掃蕩要先手動打過一場。
	if not is_grind:
		stage.call("mark_manual_fight")

	# 先模擬再扣費：避免「付了錢卻因參數錯誤沒打成」。
	var preview: Dictionary = system.call("preview_battle", stage_id) as Dictionary
	system.emit_signal("battle_started", stage_id, preview)

	if not is_grind and not bool(stage.call("consume_entry_cost", stage_id)):
		return {"ok": false, "reason": "入場資源不足"}

	if not bool(system.call("consume_battle_energy")):
		return {"ok": false, "reason": "戰鬥體力不足，等它回復"}

	var battle: Dictionary = system.call("resolve_battle", stage_id, options) as Dictionary
	if not bool(battle.get("ok", false)):
		return battle

	var result: Dictionary = {
		"ok": true,
		"stage_id": stage_id,
		"battle": battle,
		"cleared": false,
		"drops": {},
	}

	if bool(battle.get("victory", false)):
		record_achievements(battle)
		record_job_progress()
		# 每日首勝加成：今天前 2 次「手動」通關，掉落與經驗 +50%。掃蕩不吃。
		var bonus_mult: float = 1.0
		if not is_grind and bool(stage.call("consume_daily_bonus")):
			bonus_mult = float(stage.get("daily_bonus_multiplier"))
		# 職業掉落加成（冒險工匠的尋寶直覺）也走同一次結算。
		var loot_mult: float = _read(system.call("get_combat_stats") as Dictionary, "loot_multiplier", 1.0)
		var cleared: Dictionary = stage.call(
			"complete_stage", stage_id, 1.0, bonus_mult, loot_mult
		) as Dictionary
		result["cleared"] = bool(cleared.get("ok", false))
		result["drops"] = cleared.get("drops", {})
		result["first_clear"] = bool(cleared.get("first_clear", false))
		result["progress"] = int(cleared.get("progress", 0))
		result["daily_bonus"] = bonus_mult > 1.0

		# 經驗只由戰鬥勝利提供；掃蕩要走 sweep 這條，所以兩邊給的數值不同。
		var slime: Node = system.get_node_or_null("/root/SlimeLevelSystem")
		if slime != null and slime.has_method("add_battle_exp"):
			var source: String = "sweep" if is_grind else "battle"
			result["exp"] = slime.call("add_battle_exp", source, bonus_mult)

	# 技能進度要在 UI 清空 run_skills 之前寫進圖鑑。
	record_run_skills()
	system.emit_signal("battle_finished", stage_id, result)
	return result


## 中途陣亡保底：依已清波次／總波次比例（10%~90%）發放關卡掉落表。
func grant_partial_wave_loot(stage_id: String, waves_cleared: int, max_waves: int) -> Dictionary:
	var granted: Dictionary = {}
	var stage: Node = system.get("_stage") as Node
	if stage == null or waves_cleared <= 0 or max_waves <= 0:
		return granted
	var stage_data: Dictionary = stage.call("get_stage_by_id", stage_id) as Dictionary
	if stage_data.is_empty():
		return granted
	var ratio: float = clampf(float(waves_cleared) / float(max_waves), 0.1, 0.9)
	var gm: Node = system.get_node_or_null("/root/GameManager")
	if gm == null or not gm.has_method("add_resource"):
		return granted
	var table: Variant = stage_data.get("drop_table", [])
	if typeof(table) == TYPE_ARRAY:
		for raw: Variant in (table as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw
			var id: String = str(entry.get("id", ""))
			if id.is_empty():
				continue
			var min_amt: int = int(entry.get("min", entry.get("amount", 1)))
			var max_amt: int = int(entry.get("max", min_amt))
			var base_amt: int = maxi(1, int(round(float(min_amt + max_amt) * 0.5 * ratio)))
			gm.call("add_resource", id, base_amt)
			granted[id] = int(granted.get(id, 0)) + base_amt
	return granted


## 掛機用：連續打同一關直到資源不足或次數用完。
func grind_stage(stage_id: String, runs: int, options: Dictionary = {}) -> Dictionary:
	var stage: Node = system.get("_stage") as Node
	if stage == null:
		return {"ok": false, "reason": "StageSystem 未就緒", "runs": 0, "wins": 0, "total_drops": {}}

	# 掃蕩解鎖：歷史曾經首通該關卡就永久開放。
	var gate: Dictionary = stage.call("can_grind", stage_id) as Dictionary
	if not bool(gate.get("ok", false)):
		return {
			"ok": false,
			"reason": str(gate.get("reason", "尚未通關此關卡")),
			"runs": 0,
			"wins": 0,
			"total_drops": {},
			"results": [],
		}

	# 體力判斷一律跟 UI 體力條同源：get_battle_energy()／battle_fight_cost。
	system.call("_tick_battle_energy")
	var per_fight: int = maxi(1, int(system.get("battle_fight_cost")))
	var battle_energy_now: float = float(system.get("battle_energy"))
	var affordable: float = float(int(floor(battle_energy_now))) / float(per_fight)
	if affordable <= 0.0:
		return {
			"ok": false,
			"reason": "戰鬥體力不足，等它回復",
			"runs": 0,
			"wins": 0,
			"total_drops": {},
			"results": [],
		}
	var requested: int = runs if runs > 0 else int(affordable)
	var max_runs: int = clampi(mini(requested, int(affordable)), 0, 100)
	var results: Array = []
	var wins: int = 0
	var total_drops: Dictionary = {}
	var potion_count: int = 0
	var potion_energy: int = 0
	var lost: bool = false
	var stopped_reason: String = ""

	# 掃蕩內部一律標記 is_grind，否則第一場會被記成「手動出戰」。
	var grind_options: Dictionary = options.duplicate(true)
	grind_options["is_grind"] = true

	var rng: RandomNumberGenerator = system.get("_rng") as RandomNumberGenerator
	var potion_chance: float = float(system.get("sweep_potion_chance"))
	var potion_gain: int = int(system.get("sweep_potion_energy"))
	var energy_max: float = float(system.get("battle_energy_max"))

	for _i in range(max_runs):
		var r: Dictionary = fight_stage(stage_id, grind_options)
		if not bool(r.get("ok", false)):
			stopped_reason = str(r.get("reason", ""))
			break

		results.append(r)
		if bool(r.get("cleared", false)):
			wins += 1
			# 體力藥水：每場勝利獨立擲骰，中了立刻回能量。
			if potion_chance > 0.0 and rng.randf() < potion_chance:
				potion_count += 1
				potion_energy += potion_gain
				var cur_energy: float = float(system.get("battle_energy"))
				system.set("battle_energy", minf(energy_max, cur_energy + float(potion_gain)))
				system.set("_battle_energy_ts", float(system.call("_now")))
				system.emit_signal(
					"battle_energy_changed",
					int(system.call("get_battle_energy")), int(system.call("get_battle_energy_max"))
				)
			var drops: Dictionary = r.get("drops", {})
			for key: Variant in drops.keys():
				var k: String = str(key)
				total_drops[k] = int(total_drops.get(k, 0)) + int(drops[key])

		# 打輸就不該無限重試（通常代表戰力不足）。
		if not bool((r.get("battle", {}) as Dictionary).get("victory", false)):
			lost = true
			break

	# Boss 關卡加成：掃蕩過程中有沒有打到第 5 / 10 的倍數關。
	var boss_hits: int = 0
	for r: Variant in results:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		if not bool((r as Dictionary).get("cleared", false)):
			continue
		var sid: String = str((r as Dictionary).get("stage_id", ""))
		if is_boss_stage(sid):
			boss_hits += 1

	return {
		"ok": true,
		"stage_id": stage_id,
		"runs": results.size(),
		"wins": wins,
		"total_drops": total_drops,
		"potions": potion_count,
		"potion_energy": potion_energy,
		"results": results,
		"lost": lost,
		"boss_runs": boss_hits,
		"stopped_reason": stopped_reason,
	}


## 這一關是不是 Boss 關（第 5、10、15… 關，或關卡資料有 boss 旗標）。
func is_boss_stage(stage_id: String) -> bool:
	var stage_sys: Node = system.get("_stage") as Node
	if stage_id.is_empty() or stage_sys == null:
		return false
	var stage: Dictionary = system.call("_get_stage", stage_id) as Dictionary
	if stage.is_empty():
		return false
	if bool(stage.get("boss", false)):
		return true
	var index: int = int(stage_sys.call("get_stage_index", stage_id)) if stage_sys.has_method("get_stage_index") else -1
	if index < 0:
		# 沒有索引查詢時，用 id 尾數的兩位數字判斷（stage_05 / 05 等寫法）。
		var digits: String = ""
		for i in range(stage_id.length() - 1, -1, -1):
			var ch: String = stage_id.substr(i, 1)
			if ch < "0" or ch > "9":
				break
			digits = ch + digits
		index = int(digits) - 1 if not digits.is_empty() else -1
	return index >= 0 and (index + 1) % 5 == 0


# ----------------------------------------------------------------------------
# 每週 BOSS 結算
# ----------------------------------------------------------------------------

## 打一次木樁：30 秒輸出即為傷害。免費、不扣體力、不影響關卡進度。
func run_weekly_boss(options: Dictionary = {}) -> Dictionary:
	var gm: Node = system.get("_gm") as Node
	if gm == null:
		return {"ok": false, "reason": "GameManager 未就緒"}
	system.call("_ensure_weekly_boss_week")
	var dummy: Dictionary = system.get("_wb_dummy") as Dictionary
	if dummy.is_empty():
		return {"ok": false, "reason": "每週 BOSS 設定缺失"}

	var stage: Dictionary = system.call("_weekly_boss_stage") as Dictionary
	var battle: Dictionary = system.call("simulate_stage", stage, options) as Dictionary
	if not bool(battle.get("ok", false)):
		return battle

	var damage: int = maxi(0, int(round(float(battle.get("damage_dealt", 0.0)))))
	var best: int = maxi(int(system.get("_wb_best_damage")), damage)
	system.set("_wb_best_damage", best)
	system.set("_wb_total_damage", int(system.get("_wb_total_damage")) + damage)
	gm.call("mark_dirty")

	return {
		"ok": true,
		"damage": damage,
		"best_damage": int(system.get("_wb_best_damage")),
		"total_damage": int(system.get("_wb_total_damage")),
		"duration": float(battle.get("duration", 0.0)),
		"battle": battle,
	}


## UI 讀取用：本週進度、門檻與可領狀態。
func get_weekly_boss_state() -> Dictionary:
	system.call("_ensure_weekly_boss_week")
	var total_damage: int = int(system.get("_wb_total_damage"))
	var claimed: Dictionary = system.get("_wb_claimed") as Dictionary
	var tiers: Array = []
	for item: Variant in (system.get("_wb_tiers") as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var tier: Dictionary = item
		var tier_id: String = str(tier.get("id", ""))
		var need: int = int(round(_number(tier, "damage", 0.0)))
		tiers.append({
			"id": tier_id,
			"damage": need,
			"label": str(tier.get("label", "")),
			"rewards": (tier.get("rewards", {}) as Dictionary).duplicate(),
			"reached": total_damage >= need,
			"claimed": claimed.has(tier_id),
			"claimable": total_damage >= need and not claimed.has(tier_id),
		})
	var dummy: Dictionary = system.get("_wb_dummy") as Dictionary
	return {
		"week_id": str(system.get("_wb_week_id")),
		"best_damage": int(system.get("_wb_best_damage")),
		"total_damage": total_damage,
		"tiers": tiers,
		"seconds_to_reset": int(system.call("seconds_to_week_reset")),
		"duration": int(_number(dummy, "seconds", 30.0)),
	}


## 領取某一階獎勵：只發該階 rewards，且同一階每週僅一次。
func claim_weekly_boss_tier(tier_id: String) -> Dictionary:
	system.call("_ensure_weekly_boss_week")
	if tier_id.is_empty():
		return {"ok": false, "reason": "缺少階級"}
	var claimed: Dictionary = system.get("_wb_claimed") as Dictionary
	if claimed.has(tier_id):
		return {"ok": false, "reason": "本週已領取"}

	var tier: Dictionary = {}
	for item: Variant in (system.get("_wb_tiers") as Array):
		if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("id", "")) == tier_id:
			tier = item
			break
	if tier.is_empty():
		return {"ok": false, "reason": "階級不存在"}

	var need: int = int(round(_number(tier, "damage", 0.0)))
	var total_damage: int = int(system.get("_wb_total_damage"))
	if total_damage < need:
		return {"ok": false, "reason": "累計傷害不足"}

	var gm: Node = system.get("_gm") as Node
	var rewards: Dictionary = tier.get("rewards", {})
	var granted: Dictionary = {}
	for key: Variant in rewards.keys():
		var amount: int = int(_number(rewards, key, 0.0))
		if amount <= 0:
			continue
		var source: String = "meta" if str(key) == "heart_coins" else "battle"
		gm.call("add_resource_from", source, str(key), amount)
		granted[str(key)] = amount

	claimed[tier_id] = true
	system.set("_wb_claimed", claimed)
	gm.call("mark_dirty")
	return {"ok": true, "rewards": granted}