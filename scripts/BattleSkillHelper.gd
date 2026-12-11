extends RefCounted

## ============================================================================
## BattleSkillHelper.gd — BattleSystem 的技能／戰鬥狀態子模組（Facade 內部）
##
## 只被 BattleSystem.gd 持有；對外一律經由 BattleSystem 的公開函式轉呼叫。
## 本檔負責：三選一技能效果套用（run_bonus / SlimeLevelSystem 修正）、
## 被動護盾與回血等戰鬥狀態計算、敵人展開、戰鬥預覽、固定步長模擬。
## 需要主系統資料時一律透過 system 實例取得，不假設自身擁有那些欄位。
## ============================================================================

var system: Node = null

## 由 BattleSystem 注入的常數（Godot 的 Object.get() 取不到 const，故以欄位帶入）。
var sim_step: float = 0.02
var sim_max_seconds: float = 720.0
var min_damage: float = 1.0


func setup(owner_system: Node, step: float, max_seconds: float, min_dmg: float) -> void:
	system = owner_system
	sim_step = step
	sim_max_seconds = max_seconds
	min_damage = min_dmg


# ----------------------------------------------------------------------------
# 讀值工具（本地副本，不依賴外部實例）
# ----------------------------------------------------------------------------

func _read_number_local(source: Dictionary, key: String, fallback: float = 0.0) -> float:
	var value: Variant = source.get(key, fallback)
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return fallback
	return float(value)


func _read_dict(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return value as Dictionary


func _num_local(source: Dictionary, key: String, fallback: float = 0.0) -> float:
	return _read_number_local(source, key, fallback)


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
# 戰力估算（含局內三選一技能與被動）
# ----------------------------------------------------------------------------

## 玩家每秒平均傷害（期望值）。
## DPS = 攻擊 × 攻速 × (1 + 爆擊率 × (爆擊傷害倍率 - 1))
func get_player_dps() -> float:
	var stats: Dictionary = system.call("get_combat_stats")
	var attack: float = maxf(0.0, _read(stats, "atk", 0.0))
	var speed: float = maxf(0.01, _read(stats, "atk_speed", 1.0))
	var crit: float = clampf(_read(stats, "crit_rate", 0.0), 0.0, 1.0)
	var crit_mult: float = maxf(1.0, _read(stats, "crit_dmg", float(system.get("crit_multiplier"))))
	var crit_bonus: float = 1.0 + crit * (crit_mult - 1.0)
	return attack * speed * crit_bonus


func get_player_max_hp() -> float:
	var stats: Dictionary = system.call("get_combat_stats")
	return maxf(1.0, _read(stats, "max_hp", 1.0) * float(system.get("player_hp_factor")))


## 每擊傷害（不含爆擊，用於顯示）。
func get_player_hit_damage() -> float:
	var stats: Dictionary = system.call("get_combat_stats")
	return maxf(min_damage, _read(stats, "atk", 0.0))


## 局外養成 + 局內加成的唯一入口。
## 局外：GameManager.get_player_combat_stats()（烹飪/鍛造/圖鑑/建築）。
## 局內：run_bonus（Roguelike 三選一），每次戰鬥開始時清空重算。
func get_combat_stats() -> Dictionary:
	var gm: Node = system.get("_gm") as Node
	var crit_multiplier: float = float(system.get("crit_multiplier"))
	var stats: Dictionary = {}
	if gm != null and gm.has_method("get_player_combat_stats"):
		stats = (gm.call("get_player_combat_stats") as Dictionary).duplicate(true)
	else:
		stats = {
			"max_hp": 1.0, "atk": 0.0, "atk_speed": 1.0, "move_speed": 100.0,
			"crit_rate": 0.0, "crit_dmg": crit_multiplier,
			"damage_reduction": 0.0, "hp_regen": 0.0,
		}

	# 局內加成：加法疊基礎，百分比最後乘。
	var flat: Dictionary = system.get("run_bonus_flat") as Dictionary
	for key: Variant in flat.keys():
		var k: String = str(key)
		stats[k] = _read(stats, k, 0.0) + float(flat[key])
	var percent: Dictionary = system.get("run_bonus_percent") as Dictionary
	for key: Variant in percent.keys():
		var k: String = str(key)
		stats[k] = _read(stats, k, 0.0) * (1.0 + float(percent[key]))

	# 本場肉鴿技能（三選一）：折算成額外 DPS／減傷／攻速／掉落。
	# 技能只在本場有效，戰鬥結束由 UI 呼叫 clear_run_skills()。
	var slime_skills: Node = system.get_node_or_null("/root/SlimeLevelSystem")
	if slime_skills != null and slime_skills.has_method("get_run_skill_modifiers"):
		var sm: Dictionary = slime_skills.call(
			"get_run_skill_modifiers", _read(stats, "atk", 0.0), _read(stats, "atk_speed", 1.0)
		) as Dictionary
		var dps_bonus: float = _read_number_local(sm, "dps_bonus")
		if dps_bonus > 0.0:
			stats["atk"] = _read(stats, "atk", 0.0) * (1.0 + dps_bonus)
		var spd: float = _read_number_local(sm, "atk_speed_percent")
		if spd > 0.0:
			stats["atk_speed"] = _read(stats, "atk_speed", 1.0) * (1.0 + spd)
		var dr: float = _read_number_local(sm, "damage_reduction")
		if dr > 0.0:
			stats["damage_reduction"] = _read(stats, "damage_reduction", 0.0) + dr
		var ls: float = _read_number_local(sm, "lifesteal_percent")
		if ls > 0.0:
			# 嗜血重斬的回血：以 hp_regen（每場回血量）折算，避免新增欄位。
			stats["hp_regen"] = _read(stats, "hp_regen", 0.0) + _read(stats, "max_hp", 0.0) * ls * 3.0
		var skill_loot: float = _read_number_local(sm, "loot_mult", 1.0)
		if skill_loot > 1.0:
			stats["loot_multiplier"] = _read(stats, "loot_multiplier", 1.0) * skill_loot

	# 冒險工匠的被動走這裡：金幣與戰鬥素材掉落率乘算。
	if gm != null:
		var slime_job: Node = system.get_node_or_null("/root/SlimeLevelSystem")
		if slime_job != null and slime_job.has_method("get_job_modifiers"):
			var jm: Dictionary = slime_job.call("get_job_modifiers") as Dictionary
			var loot: float = _read_number_local(jm, "battle_material_percent", 0.0)
			var codex: Node = system.get_node_or_null("/root/CodexSystem")
			if codex != null and codex.has_method("get_stat_modifiers"):
				var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
				loot += _read_number_local(cm, "battle_loot_percent", 0.0)
			if loot > 0.0:
				# 乘算，不能覆蓋前面的技能掉落（alchemy_bounty）。
				stats["loot_multiplier"] = _read(stats, "loot_multiplier", 1.0) * (1.0 + loot)

	stats["crit_rate"] = clampf(_read(stats, "crit_rate", 0.0), 0.0, 1.0)
	stats["damage_reduction"] = clampf(_read(stats, "damage_reduction", 0.0), 0.0, 0.95)

	# 徽章加成：攻擊與生命走乘法，讓徽章在後期也還有感覺。
	var ach: Node = system.get_node_or_null("/root/AchievementSystem")
	if ach != null:
		var atk_mult: float = float(ach.call("stat_multiplier", "battle_atk"))
		if atk_mult > 1.0:
			stats["atk"] = _read(stats, "atk", 0.0) * atk_mult
		var hp_mult: float = float(ach.call("stat_multiplier", "battle_hp"))
		if hp_mult > 1.0:
			stats["max_hp"] = _read(stats, "max_hp", 0.0) * hp_mult
	return stats


## 舊介面保留：單一屬性查詢，一律走含局外/局內加成的完整屬性表。
func stat(key: String) -> float:
	return _read(system.call("get_combat_stats") as Dictionary, key, 0.0)


# ----------------------------------------------------------------------------
# 敵人生成
# ----------------------------------------------------------------------------

## 依關卡把 enemy_pool 展開成實際敵人實例（含關卡倍率）。
## 回傳 Array[Dictionary]，每筆：{id, name, max_hp, hp, attack, interval}
func build_enemies(stage: Dictionary) -> Array:
	var result: Array = []
	var pool: Variant = stage.get("enemy_pool", [])
	if typeof(pool) != TYPE_ARRAY:
		return result

	var source_enemies: Dictionary = system.get("enemies") as Dictionary
	var hp_scale: float = _number(stage, "enemy_hp_scale", 1.0)
	var atk_scale: float = _number(stage, "enemy_atk_scale", 1.0)
	# 同一隻敵人重複幾輪（讓後期關卡有足夠長度）。
	var repeat: int = maxi(1, int(_number(stage, "enemy_repeat", 1.0)))

	for _round in range(repeat):
		for entry: Variant in (pool as Array):
			var enemy_id: String = str(entry)
			if not source_enemies.has(enemy_id):
				push_warning("BattleSystem: 關卡引用了不存在的敵人 %s" % enemy_id)
				continue

			var base: Dictionary = source_enemies[enemy_id]
			var max_hp: float = maxf(1.0, _number(base, "base_hp", 10.0) * hp_scale)
			var attack: float = maxf(0.0, _number(base, "base_attack", 1.0) * atk_scale)
			var interval: float = maxf(0.2, _number(base, "attack_interval", 2.0))

			result.append({
				"id": enemy_id,
				"name": str(base.get("name", enemy_id)),
				"max_hp": max_hp,
				"hp": max_hp,
				"attack": attack,
				"interval": interval,
			})

	return result


## 給 UI 的戰鬥前預覽：預估 DPS、每隻敵人的估計秒數、能否在時限內打完。
func preview_battle(stage_id: String) -> Dictionary:
	var stage: Dictionary = system.call("_get_stage", stage_id) as Dictionary
	if stage.is_empty():
		return {"ok": false, "reason": "關卡不存在"}

	var instances: Array = build_enemies(stage)
	if instances.is_empty():
		return {"ok": false, "reason": "關卡沒有設定敵人"}

	var dps: float = get_player_dps()
	var limit: float = float(stage.get("clear_seconds", 60.0))
	var player_max_hp: float = get_player_max_hp()
	var incoming_factor: float = float(system.get("incoming_damage_factor"))

	var total_hp: float = 0.0
	var incoming_total: float = 0.0
	var per_enemy: Array = []
	for enemy: Dictionary in instances:
		var hp: float = float(enemy["max_hp"])
		total_hp += hp
		var enemy_seconds: float = (hp / dps) if dps > 0.0 else INF
		# 敵人活著的時候才會打人：這段時間內牠造成的傷害期望值。
		var enemy_dps: float = maxf(0.0, float(enemy["attack"])) / maxf(0.2, float(enemy["interval"]))
		var taken: float = enemy_dps * enemy_seconds * incoming_factor
		if not is_inf(taken) and not is_nan(taken):
			incoming_total += taken
		per_enemy.append({
			"id": enemy["id"],
			"name": enemy["name"],
			"hp": hp,
			"estimated_seconds": enemy_seconds,
			"damage_taken": taken,
		})

	var estimated: float = (total_hp / dps) if dps > 0.0 else INF
	var can_survive: bool = incoming_total < player_max_hp
	var dps_in: float = (incoming_total / estimated) if estimated > 0.0 and not is_inf(estimated) else 0.0
	var survive_seconds: float = (player_max_hp / dps_in) if dps_in > 0.0 else INF

	return {
		"ok": true,
		"stage_id": stage_id,
		"dps": dps,
		"player_max_hp": player_max_hp,
		"enemy_count": instances.size(),
		"total_enemy_hp": total_hp,
		"estimated_clear_seconds": estimated,
		"estimated_damage_taken": incoming_total,
		"estimated_survive_seconds": survive_seconds,
		"time_limit": limit,
		"likely_clearable": estimated <= limit and can_survive,
		"will_survive": can_survive,
		"enemies": per_enemy,
	}


# ----------------------------------------------------------------------------
# 戰鬥模擬
# ----------------------------------------------------------------------------

## 用「關卡資料」直接跑一場模擬。options 說明見 BattleSystem.resolve_battle。
func simulate_stage(stage: Dictionary, options: Dictionary = {}) -> Dictionary:
	if stage.is_empty():
		return {"ok": false, "reason": "關卡不存在"}
	var stage_id: String = str(stage.get("id", ""))
	var instances: Array = build_enemies(stage)
	if instances.is_empty():
		return {"ok": false, "reason": "關卡沒有設定敵人"}

	var rng: RandomNumberGenerator = system.call("_make_rng", options) as RandomNumberGenerator

	var time_limit: float = float(options.get("max_seconds", stage.get("clear_seconds", 60.0)))
	time_limit = clampf(time_limit, sim_step, sim_max_seconds)

	var record_events: bool = bool(options.get("record_events", false))
	var events: Array = []

	var player_max_hp: float = get_player_max_hp()
	var player_hp: float = player_max_hp

	var stats: Dictionary = get_combat_stats()
	var attack: float = maxf(min_damage, _read(stats, "atk", 0.0))
	var attack_interval: float = 1.0 / maxf(0.01, _read(stats, "atk_speed", 1.0))
	var crit: float = clampf(_read(stats, "crit_rate", 0.0), 0.0, 1.0)
	var crit_mult: float = maxf(1.0, _read(stats, "crit_dmg", float(system.get("crit_multiplier"))))
	var reduction: float = clampf(_read(stats, "damage_reduction", 0.0), 0.0, 0.95)
	# hp_regen = 每完成一場關卡的回血量（百分比與固定值並用，這裡以固定值計）。
	var hp_regen: float = maxf(0.0, _read(stats, "hp_regen", 0.0))
	var incoming_factor: float = float(system.get("incoming_damage_factor"))

	# 重裝騎士被動【史萊姆硬化】：受擊後有機率獲得護盾。
	# 護盾是本場獨立的一條吸收值，不寫回 stats、也不計入 player_hp；
	# 戰鬥結束就消失（restart 不累積），否則重刷關卡會越打越硬。
	var shield_cfg: Dictionary = _read_dict(stats, "shield")
	var shield_chance: float = clampf(_num_local(shield_cfg, "chance", 0.0), 0.0, 1.0)
	var shield_percent: float = maxf(0.0, _num_local(shield_cfg, "percent", 0.0))
	var shield_cooldown: float = maxf(0.0, _num_local(shield_cfg, "cooldown", 0.0))
	var shield_pool: float = 0.0
	var shield_cd: float = 0.0
	var shield_triggers: int = 0

	var atk_timer: float = attack_interval
	var enemy_timer: float = 0.0
	var t: float = 0.0
	var enemy_index: int = 0
	var killed: int = 0
	var damage_dealt: float = 0.0
	var damage_taken: float = 0.0
	var hits: int = 0
	var crits: int = 0
	# 敵人成功打到玩家的次數：騎士的護盾／反傷是「每次受擊」觸發。
	var enemy_hits: int = 0

	var current: Dictionary = instances[0]
	enemy_timer = float(current["interval"])

	while t < time_limit:
		# --- 玩家出手 ---
		atk_timer -= sim_step
		if atk_timer <= 0.0:
			atk_timer += attack_interval

			var is_crit: bool = rng.randf() < crit
			var dmg: float = attack * (crit_mult if is_crit else 1.0)
			dmg = maxf(min_damage, dmg)

			var hp_before: float = float(current["hp"])
			current["hp"] = maxf(0.0, hp_before - dmg)
			var applied: float = hp_before - float(current["hp"])
			damage_dealt += applied
			hits += 1
			if is_crit:
				crits += 1

			if record_events:
				events.append({
					"t": snappedf(t, 0.01),
					"type": "player_hit",
					"enemy_index": enemy_index,
					"damage": snappedf(applied, 0.01),
					"crit": is_crit,
					"enemy_hp": snappedf(float(current["hp"]), 0.01),
				})

			if float(current["hp"]) <= 0.0:
				killed += 1
				enemy_index += 1

				if record_events:
					events.append({
						"t": snappedf(t, 0.01),
						"type": "enemy_died",
						"enemy_index": enemy_index - 1,
						"enemy_id": current["id"],
					})

				if enemy_index >= instances.size():
					# 全殲 → 勝利
					return _build_result(true, t, player_hp, player_max_hp, killed,
						instances.size(), damage_dealt, damage_taken, hits, crits, "", events,
						stage_id, enemy_hits)

				current = instances[enemy_index]
				enemy_timer = float(current["interval"])

		# --- 敵人出手 ---
		enemy_timer -= sim_step
		if enemy_timer <= 0.0:
			enemy_timer += float(current["interval"])

			var incoming: float = maxf(0.0, float(current["attack"])) * incoming_factor
			incoming *= (1.0 - reduction)

			# 護盾先吸，剩下的才扣血。
			if shield_pool > 0.0 and incoming > 0.0:
				var absorbed: float = minf(shield_pool, incoming)
				shield_pool -= absorbed
				incoming -= absorbed

			player_hp = maxf(0.0, player_hp - incoming)
			damage_taken += incoming
			enemy_hits += 1

			# 受擊後判定是否觸發護盾（盾還在或冷卻中就不重抽）。
			if shield_chance > 0.0 and shield_pool <= 0.0 and shield_cd <= 0.0 \
					and rng.randf() < shield_chance:
				shield_pool = player_max_hp * shield_percent
				shield_cd = shield_cooldown
				shield_triggers += 1
				if record_events:
					events.append({
						"t": snappedf(t, 0.01),
						"type": "shield_gain",
						"shield": snappedf(shield_pool, 0.01),
					})

			if record_events:
				events.append({
					"t": snappedf(t, 0.01),
					"type": "enemy_hit",
					"enemy_index": enemy_index,
					"damage": snappedf(incoming, 0.01),
					"player_hp": snappedf(player_hp, 0.01),
				})

			if player_hp <= 0.0:
				# 陣亡 → 失敗
				return _build_result(false, t, 0.0, player_max_hp, killed,
					instances.size(), damage_dealt, damage_taken, hits, crits, "player_dead",
					events, stage_id, enemy_hits)

		# --- 回血（hp_regen 每秒固定回復）---
		if hp_regen > 0.0 and player_hp > 0.0 and player_hp < player_max_hp:
			player_hp = minf(player_max_hp, player_hp + hp_regen * sim_step)

		if shield_cd > 0.0:
			shield_cd = maxf(0.0, shield_cd - sim_step)

		t += sim_step

	# 時間到仍沒打完
	var reason: String = "timeout" if killed < instances.size() else ""
	return _build_result(false, time_limit, player_hp, player_max_hp, killed,
		instances.size(), damage_dealt, damage_taken, hits, crits, reason, events,
		stage_id, enemy_hits)


func _build_result(
	victory: bool,
	duration: float,
	player_hp: float,
	player_max_hp: float,
	killed: int,
	total: int,
	damage_dealt: float,
	damage_taken: float,
	hits: int,
	crits: int,
	fail_reason: String,
	events: Array,
	stage_id: String,
	enemy_hits: int = 0
) -> Dictionary:
	return {
		"ok": true,
		"stage_id": stage_id,
		"victory": victory,
		"reason": "" if victory else (fail_reason if not fail_reason.is_empty() else "timeout"),
		"duration": snappedf(duration, 0.01),
		"player_hp": snappedf(player_hp, 0.01),
		"player_max_hp": snappedf(player_max_hp, 0.01),
		"hp_ratio": snappedf(player_hp / maxf(1.0, player_max_hp), 0.001),
		"enemies_killed": killed,
		"enemies_total": total,
		"damage_dealt": snappedf(damage_dealt, 0.01),
		"damage_taken": snappedf(damage_taken, 0.01),
		"hits": hits,
		"crits": crits,
		"enemy_hits": enemy_hits,
		"events": events,
	}