extends Node

## ============================================================================
## BattleSystem.gd — 戰鬥系統（資料層，無 UI）
## 建議 Autoload 名稱：BattleSystem（排在 GameManager / StageSystem 之後）
##
## 設計重點：
## 1. 採「固定步長模擬 + 種子化 RNG」，同一份輸入必得同一份結果。
##    好處：掛機遊戲需要離線／背景結算，若用 _process 逐幀跑，結果會隨裝置
##    效能與幀率漂移，玩家會看到「同樣陣容偶爾打輸」。
## 2. 戰鬥採「事件流」輸出（`log`），UI 只要照時間重播就能做動畫，
##    不必把戰鬥邏輯寫進場景腳本。
## 3. 勝負判定同時考慮「能不能打死」與「時間內打完」（關卡的 clear_seconds）。
##    這樣關卡才有戰力檢定的意義，而不是無限磨。
##
## 不含 UI、不含動畫、不含輸入。
## ============================================================================

signal battle_started(stage_id: String, preview: Dictionary)
signal battle_finished(stage_id: String, result: Dictionary)
## 戰鬥屬性（局外 + 局內加成）變動時發出，供角色面板即時刷新。
signal combat_stats_updated(stats: Dictionary)

const ENEMIES_PATH: String = "res://data/enemies.json"
const BALANCE_PATH: String = "res://data/balance_config.json"
const WEEKLY_BOSS_PATH: String = "res://data/weekly_boss.json"

## 模擬步長（秒）。0.02 = 每秒 50 步，精度足夠且成本可忽略。
const SIM_STEP: float = 0.02
## 單場模擬的硬上限，避免極端數值造成無限迴圈（12 分鐘）。
const SIM_MAX_SECONDS: float = 720.0

## 預設戰鬥常數；可由 balance_config.json 的 battle 區塊覆寫。
const DEFAULT_CRIT_MULTIPLIER: float = 2.0
const DEFAULT_PLAYER_HP_FACTOR: float = 1.0
## 每擊最低傷害，避免高防／低攻造成「永遠打不死」的鎖死。
const MIN_DAMAGE: float = 1.0

var enemies: Dictionary = {}        ## enemy_id -> enemy Dictionary
var crit_multiplier: float = DEFAULT_CRIT_MULTIPLIER
var player_hp_factor: float = DEFAULT_PLAYER_HP_FACTOR
## 玩家承受傷害倍率：用於調整難度曲線（1.0 = 原始）。
var incoming_damage_factor: float = 1.0

# --- 戰鬥體力（8 小時回滿）--------------------------------------------------
# 為什麼獨立於 StageSystem：入場費是「金幣／礦石」，體力是「今天還能打幾場」，
# 兩者是不同的節流。玩家在戰鬥頁要一眼看到「還有幾場、多久回」，不能埋在
# 關卡詳情卡裡。
signal battle_energy_changed(current: int, maximum: int)

var battle_energy_max: float = 30.0
var battle_energy: float = 30.0
var battle_energy_per_second: float = 30.0 / (8.0 * 3600.0)

## 掃蕩額外獎勵：每場勝利有機率掉體力藥水（立即回能量）。數字在 balance_config.json 的 sweep。
var sweep_potion_chance: float = 0.12
var sweep_potion_energy: int = 5
var battle_fight_cost: int = 1
var _battle_energy_ts: float = 0.0

var _gm: Node = null
var _stage: Node = null
var _rng := RandomNumberGenerator.new()
var _loaded: bool = false

## 局內 Roguelike 加成（三選一）。flat 為加法，percent 為乘算比例（0.15 = +15%）。
var run_bonus_flat: Dictionary = {}
var run_bonus_percent: Dictionary = {}

## 每週 BOSS（訓練木樁）狀態。以「週識別碼」分桶，跨週自動重置。
var _wb_week_id: String = ""
var _wb_best_damage: int = 0
var _wb_total_damage: int = 0
var _wb_claimed: Dictionary = {}   ## tier_id -> true（本週已領）
var _wb_tiers: Array = []          ## 由 data/weekly_boss.json 讀入
var _wb_dummy: Dictionary = {}     ## 木樁設定（hp / seconds / energy_cost）


# ============================================================================
# 生命週期
# ============================================================================

func _ready() -> void:
	_gm = _resolve("/root/GameManager")
	_stage = _resolve("/root/StageSystem")

	if _gm == null:
		push_error("BattleSystem: 找不到 GameManager，戰鬥系統停用。")
		return

	_rng.randomize()
	_load_enemies()
	_load_battle_config()
	_load_energy_config()
	_load_weekly_boss_config()
	if _gm.has_signal("game_loaded"):
		_gm.connect("game_loaded", _on_game_loaded)
	if _gm.has_signal("game_saving"):
		_gm.connect("game_saving", _on_game_saving)
	_loaded = true


func _resolve(path: String) -> Node:
	return get_node_or_null(path)


func _load_enemies() -> void:
	enemies.clear()

	var config: Dictionary = _gm.call("read_json_file", ENEMIES_PATH) as Dictionary
	if config.is_empty():
		push_error("BattleSystem: 無法載入 %s" % ENEMIES_PATH)
		return

	var list: Variant = config.get("enemies", [])
	if typeof(list) != TYPE_ARRAY:
		push_error("BattleSystem: enemies 必須是陣列。")
		return

	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var enemy: Dictionary = item
		var enemy_id := str(enemy.get("id", ""))
		if enemy_id.is_empty() or enemies.has(enemy_id):
			push_warning("BattleSystem: 略過無效或重複的敵人 id：%s" % enemy_id)
			continue
		enemies[enemy_id] = enemy.duplicate(true)


func _load_battle_config() -> void:
	var config: Dictionary = _gm.call("read_json_file", BALANCE_PATH) as Dictionary
	_load_energy_config_from(config)
	var sweep: Variant = config.get("sweep", {})
	if typeof(sweep) == TYPE_DICTIONARY:
		var sw: Dictionary = sweep
		sweep_potion_chance = clampf(_number(sw, "potion_chance", sweep_potion_chance), 0.0, 1.0)
		sweep_potion_energy = maxi(1, int(_number(sw, "potion_energy", float(sweep_potion_energy))))
	var battle: Variant = config.get("battle", {})
	if typeof(battle) != TYPE_DICTIONARY:
		return

	var battle_dict: Dictionary = battle
	crit_multiplier = maxf(1.0, _number(battle_dict, "crit_multiplier", crit_multiplier))
	player_hp_factor = maxf(0.01, _number(battle_dict, "player_hp_factor", player_hp_factor))
	incoming_damage_factor = maxf(0.0, _number(battle_dict, "incoming_damage_factor", incoming_damage_factor))


func _load_energy_config() -> void:
	var config: Dictionary = _gm.call("read_json_file", BALANCE_PATH) as Dictionary
	_load_energy_config_from(config)


## 戰鬥體力參數（data/balance_config.json 的 battle_energy 區塊）。
func _load_energy_config_from(config: Dictionary) -> void:
	var block: Variant = config.get("battle_energy", {})
	if typeof(block) != TYPE_DICTIONARY:
		return
	var b: Dictionary = block
	battle_energy_max = maxf(1.0, _number(b, "max", battle_energy_max))
	var hours := maxf(0.1, _number(b, "refill_hours", 8.0))
	battle_energy_per_second = battle_energy_max / (hours * 3600.0)
	battle_fight_cost = maxi(1, int(_number(b, "cost_per_fight", float(battle_fight_cost))))
	battle_energy = battle_energy_max
	_battle_energy_ts = _now()


# ============================================================================
# 戰鬥體力
# ============================================================================

func _now() -> float:
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return Time.get_unix_time_from_system()


func _on_game_loaded() -> void:
	var section: Dictionary = _gm.call("get_save_section", "battle") as Dictionary
	battle_energy = clampf(_number(section, "energy", battle_energy_max), 0.0, battle_energy_max)
	_battle_energy_ts = _number(section, "energy_ts", _now())
	# 離線補回（上限 30 天防改機）。
	var elapsed := _now() - _battle_energy_ts
	if elapsed > 0.0:
		elapsed = minf(elapsed, 3600.0 * 24.0 * 30.0)
		battle_energy = minf(battle_energy_max, battle_energy + elapsed * battle_energy_per_second)
	_battle_energy_ts = _now()
	_load_weekly_boss()
	battle_energy_changed.emit(get_battle_energy(), get_battle_energy_max())


func _on_game_saving() -> void:
	_tick_battle_energy()
	_gm.call("set_save_section", "battle", {
		"energy": battle_energy,
		"energy_ts": _battle_energy_ts,
	})
	_gm.call("set_save_section", "weekly_boss", {
		"week_id": _wb_week_id,
		"best_damage": _wb_best_damage,
		"total_damage": _wb_total_damage,
		"claimed": _wb_claimed.duplicate(),
	})


func _tick_battle_energy() -> void:
	if battle_energy >= battle_energy_max:
		_battle_energy_ts = _now()
		return
	var now := _now()
	var elapsed := now - _battle_energy_ts
	if elapsed <= 0.0:
		_battle_energy_ts = now
		return
	elapsed = minf(elapsed, 3600.0 * 24.0 * 30.0)
	battle_energy = minf(battle_energy_max, battle_energy + elapsed * battle_energy_per_second)
	_battle_energy_ts = now


func get_battle_energy() -> int:
	return int(floor(battle_energy))


func get_battle_energy_max() -> int:
	return int(round(battle_energy_max))


func get_battle_energy_ratio() -> float:
	if battle_energy_max <= 0.0:
		return 0.0
	return clampf(battle_energy / battle_energy_max, 0.0, 1.0)


## 距離「可以再打一場」還要幾秒；滿了回 0。
func seconds_to_next_fight() -> int:
	_tick_battle_energy()
	if battle_energy >= battle_energy_max or battle_energy_per_second <= 0.0:
		return 0
	return int(ceil((battle_energy_max - battle_energy) / battle_energy_per_second))


## 距離「下 1 點」體力還要幾秒（給 UI 倒數用）。
## 注意 seconds_to_next_fight() 是「回到全滿」的時間，兩者語意不同，
## 混用會顯示成「下 1 點要 6 小時」這種看起來像壞掉的數字。
func seconds_to_energy_point() -> int:
	_tick_battle_energy()
	if battle_energy >= battle_energy_max or battle_energy_per_second <= 0.0:
		return 0
	var missing := battle_energy_max - battle_energy
	var into_point := fmod(missing, 1.0)
	# missing 是整數點時，下一點就是滿 1 點的時間；有小數則先補滿那一點。
	var need := missing if into_point <= 0.0001 else into_point
	if int(floor(battle_energy)) < battle_fight_cost:
		# 已經打不動：要等到湊滿一場的費用。
		need = float(battle_fight_cost) - fmod(battle_energy, float(battle_fight_cost))
		if need <= 0.0001:
			need = 1.0
	return int(ceil(need / battle_energy_per_second))


## 距離「體力回滿」還要幾秒；已滿回 0。
## 戰鬥頁體力數值旁的「距回滿 HH:MM:SS」用這個，語意與下一點不同。
func seconds_to_full_energy() -> int:
	_tick_battle_energy()
	if battle_energy >= battle_energy_max or battle_energy_per_second <= 0.0:
		return 0
	return int(ceil((battle_energy_max - battle_energy) / battle_energy_per_second))


func has_battle_energy() -> bool:
	_tick_battle_energy()
	return int(floor(battle_energy)) >= battle_fight_cost


## 扣一場體力；不足回 false。
func consume_battle_energy() -> bool:
	_tick_battle_energy()
	if int(floor(battle_energy)) < battle_fight_cost:
		return false
	battle_energy = maxf(0.0, battle_energy - float(battle_fight_cost))
	battle_energy_changed.emit(get_battle_energy(), get_battle_energy_max())
	_gm.call("mark_dirty")
	return true


# ============================================================================
# 戰力估算
# ============================================================================

## 玩家每秒平均傷害（期望值）。
## DPS = 攻擊 × 攻速 × (1 + 爆擊率 × (爆擊傷害倍率 - 1))
func get_player_dps() -> float:
	var stats := get_combat_stats()
	var attack := maxf(0.0, _read(stats, "atk", 0.0))
	var speed := maxf(0.01, _read(stats, "atk_speed", 1.0))
	var crit := clampf(_read(stats, "crit_rate", 0.0), 0.0, 1.0)
	# crit_dmg 來自 GameManager（含鍛造加成）；沒有時退回 balance_config 的倍率。
	var crit_mult := maxf(1.0, _read(stats, "crit_dmg", crit_multiplier))
	var crit_bonus := 1.0 + crit * (crit_mult - 1.0)
	return attack * speed * crit_bonus


func get_player_max_hp() -> float:
	var stats := get_combat_stats()
	return maxf(1.0, _read(stats, "max_hp", 1.0) * player_hp_factor)


## 每擊傷害（不含爆擊，用於顯示）。
func get_player_hit_damage() -> float:
	return maxf(MIN_DAMAGE, _read(get_combat_stats(), "atk", 0.0))


## 局外養成 + 局內加成的唯一入口。
## 局外：GameManager.get_player_combat_stats()（烹飪/鍛造/圖鑑/建築）。
## 局內：run_bonus（Roguelike 三選一），每次戰鬥開始時清空重算。
func get_combat_stats() -> Dictionary:
	var stats: Dictionary = {}
	if _gm != null and _gm.has_method("get_player_combat_stats"):
		stats = (_gm.call("get_player_combat_stats") as Dictionary).duplicate(true)
	else:
		stats = {
			"max_hp": 1.0, "atk": 0.0, "atk_speed": 1.0, "move_speed": 100.0,
			"crit_rate": 0.0, "crit_dmg": crit_multiplier,
			"damage_reduction": 0.0, "hp_regen": 0.0,
		}

	# 局內加成：加法疊基礎，百分比最後乘。
	for key: Variant in run_bonus_flat.keys():
		var k := str(key)
		stats[k] = _read(stats, k, 0.0) + float(run_bonus_flat[key])
	for key: Variant in run_bonus_percent.keys():
		var k := str(key)
		stats[k] = _read(stats, k, 0.0) * (1.0 + float(run_bonus_percent[key]))

	# 本場肉鴿技能（三選一）：折算成額外 DPS／減傷／攻速／掉落。
	# 技能只在本場有效，戰鬥結束由 UI 呼叫 clear_run_skills()。
	var slime_skills := get_node_or_null("/root/SlimeLevelSystem")
	if slime_skills != null and slime_skills.has_method("get_run_skill_modifiers"):
		var sm: Dictionary = slime_skills.call(
			"get_run_skill_modifiers", _read(stats, "atk", 0.0), _read(stats, "atk_speed", 1.0)
		) as Dictionary
		var dps_bonus := _read_number_local(sm, "dps_bonus")
		if dps_bonus > 0.0:
			stats["atk"] = _read(stats, "atk", 0.0) * (1.0 + dps_bonus)
		var spd := _read_number_local(sm, "atk_speed_percent")
		if spd > 0.0:
			stats["atk_speed"] = _read(stats, "atk_speed", 1.0) * (1.0 + spd)
		var dr := _read_number_local(sm, "damage_reduction")
		if dr > 0.0:
			stats["damage_reduction"] = _read(stats, "damage_reduction", 0.0) + dr
		var ls := _read_number_local(sm, "lifesteal_percent")
		if ls > 0.0:
			# 嗜血重斬的回血：以 hp_regen（每場回血量）折算，避免新增欄位。
			stats["hp_regen"] = _read(stats, "hp_regen", 0.0) 				+ _read(stats, "max_hp", 0.0) * ls * 3.0
		var skill_loot := _read_number_local(sm, "loot_mult", 1.0)
		if skill_loot > 1.0:
			stats["loot_multiplier"] = _read(stats, "loot_multiplier", 1.0) * skill_loot

	# 冒險工匠的被動走這裡：金幣與戰鬥素材掉落率乘算。
	# 放在職業被動的唯一入口（SlimeLevelSystem）之外的另一半是「戰鬥掉落」，
	# 掉落是由 BattleSystem 算的，所以倍率在這裡套用一次。
	if _gm != null:
		var slime_job := get_node_or_null("/root/SlimeLevelSystem")
		if slime_job != null and slime_job.has_method("get_job_modifiers"):
			var jm: Dictionary = slime_job.call("get_job_modifiers") as Dictionary
			var loot := _read_number_local(jm, "battle_material_percent", 0.0)
			var codex := get_node_or_null("/root/CodexSystem")
			if codex != null and codex.has_method("get_stat_modifiers"):
				var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
				loot += _read_number_local(cm, "battle_loot_percent", 0.0)
			if loot > 0.0:
				# 乘算，不能覆蓋前面的技能掉落（alchemy_bounty）。
				stats["loot_multiplier"] = _read(stats, "loot_multiplier", 1.0) * (1.0 + loot)

	stats["crit_rate"] = clampf(_read(stats, "crit_rate", 0.0), 0.0, 1.0)
	stats["damage_reduction"] = clampf(_read(stats, "damage_reduction", 0.0), 0.0, 0.95)

	# 徽章加成：攻擊與生命走乘法，讓徽章在後期也還有感覺。
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null:
		var atk_mult := float(ach.call("stat_multiplier", "battle_atk"))
		if atk_mult > 1.0:
			stats["atk"] = _read(stats, "atk", 0.0) * atk_mult
		var hp_mult := float(ach.call("stat_multiplier", "battle_hp"))
		if hp_mult > 1.0:
			stats["max_hp"] = _read(stats, "max_hp", 0.0) * hp_mult
	return stats


## 職業里程碑計數：只用來累積成就進度，不影響戰鬥數值。
## 分開寫是因為「哪個職業打的」是戰鬥系統才知道的事。
func _record_job_progress() -> void:
	var ach := get_node_or_null("/root/AchievementSystem")
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if ach == null or slime == null:
		return
	var jid := str(slime.get("job_id"))
	if jid == "none":
		return
	ach.call("bump", "job_%s_wins" % jid, 1)
	# 工匠要另外記「收成後場」的次數，這裡只處理戰鬥的部分。


## 戰鬥結束後把本場技能等級併進圖鑑（歷史最高）。
## 同時檢查職業的「三招同時 Lv.5」里程碑。
func _record_run_skills() -> void:
	var codex := get_node_or_null("/root/CodexSystem")
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if codex == null or slime == null:
		return
	var run: Variant = slime.get("run_skills")
	if typeof(run) != TYPE_DICTIONARY:
		return
	var skills: Dictionary = (run as Dictionary).duplicate()
	if skills.is_empty():
		return
	codex.call("report_run_skills", skills)

	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return
	var jid := str(slime.get("job_id"))
	var groups: Dictionary = {
		"knight": ["spinning_shield", "thorns_nova", "vampiric_cleave"],
		"mage": ["chain_lightning", "frost_nova", "explosive_fireball"],
		"artisan": ["auto_turret", "time_bomb", "alchemy_bounty"],
	}
	if not groups.has(jid):
		return
	var all_max := true
	for sid: Variant in (groups[jid] as Array):
		if int(skills.get(str(sid), 0)) < 5:
			all_max = false
			break
	if all_max:
		ach.call("bump", "%s_triple_max" % jid, 1)

	# 工匠【戰場工程師】的「累計部署砲台」：本場有自動小砲台就依等級計數。
	# 這是唯一能從戰鬥端觀察到的部分；「收成後場產物」由 HomesteadSystem 補。
	if jid == "artisan":
		var turrets := int(skills.get("auto_turret", 0))
		if turrets > 0:
			ach.call("bump", "artisan_turrets_deployed", turrets)


## 戰鬥成就：毫髮無傷通關、殘血反殺 Boss。
## 判定放在結算，因為只有打完才知道傷害與剩餘血量。
func _record_achievements(battle: Dictionary) -> void:
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return
	if float(battle.get("damage_taken", 0.0)) <= 0.01:
		ach.call("bump", "no_damage_clears", 1)

	# 職業里程碑（owner 定義的計數）：
	#   騎士【不屈壁壘】= 狀態下觸發護盾／反傷。護盾是「每次受擊」判定，
	#   所以用本場 enemy_hits 當觸發次數（有盾才有反彈，近似且單調）。
	#   法師【災厄詠唱者】= 用技能擊殺數，本場擊殺數在技能流派成立時全算。
	# 兩者都只在「當前職業符合」時累加，切職業不清進度。
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	var jid := str(slime.get("job_id"))
	match jid:
		"knight":
			var guard := int(battle.get("enemy_hits", 0))
			if guard > 0:
				ach.call("bump", "knight_guard_triggered", guard)
		"mage":
			var kills := int(battle.get("enemies_killed", 0))
			if kills > 0:
				ach.call("bump", "mage_skill_kills", kills)
	# 殘血 <10% 擊敗 Boss（最後一隻敵人 id 含 boss 或關卡標記 boss）。
	var hp_ratio := float(battle.get("hp_ratio", 1.0))
	if hp_ratio > 0.0 and hp_ratio < 0.1:
		ach.call("bump", "clutch_wins", 1)


## 局內 Roguelike 加成（三選一）。戰鬥結束後由 UI/流程呼叫 clear_run_bonus()。
func add_run_bonus_flat(stat_key: String, amount: float) -> void:
	run_bonus_flat[stat_key] = float(run_bonus_flat.get(stat_key, 0.0)) + amount
	combat_stats_updated.emit(get_combat_stats())


func add_run_bonus_percent(stat_key: String, ratio: float) -> void:
	run_bonus_percent[stat_key] = float(run_bonus_percent.get(stat_key, 0.0)) + ratio
	combat_stats_updated.emit(get_combat_stats())


func clear_run_bonus() -> void:
	run_bonus_flat.clear()
	run_bonus_percent.clear()
	combat_stats_updated.emit(get_combat_stats())


func _read_number_local(source: Dictionary, key: String, fallback: float = 0.0) -> float:
	var value: Variant = source.get(key, fallback)
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return fallback
	return float(value)


## 字典欄位保險讀取：型別不符一律回空字典（護盾設定可能缺漏）。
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
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number


## 舊介面保留：單一屬性查詢，現在一律走含局外/局內加成的完整屬性表。
func _stat(key: String) -> float:
	return _read(get_combat_stats(), key, 0.0)


# ============================================================================
# 敵人生成
# ============================================================================

## 依關卡把 enemy_pool 展開成實際敵人實例（含關卡倍率）。
## 回傳 Array[Dictionary]，每筆：{id, name, max_hp, hp, attack, interval}
func build_enemies(stage: Dictionary) -> Array:
	var result: Array = []

	var pool: Variant = stage.get("enemy_pool", [])
	if typeof(pool) != TYPE_ARRAY:
		return result

	var hp_scale := _number(stage, "enemy_hp_scale", 1.0)
	var atk_scale := _number(stage, "enemy_atk_scale", 1.0)
	# 同一隻敵人重複幾輪（讓後期關卡有足夠長度）。
	var repeat := maxi(1, int(_number(stage, "enemy_repeat", 1.0)))

	for _round in range(repeat):
		for entry: Variant in (pool as Array):
			var enemy_id := str(entry)
			if not enemies.has(enemy_id):
				push_warning("BattleSystem: 關卡引用了不存在的敵人 %s" % enemy_id)
				continue

			var base: Dictionary = enemies[enemy_id]
			var max_hp := maxf(1.0, _number(base, "base_hp", 10.0) * hp_scale)
			var attack := maxf(0.0, _number(base, "base_attack", 1.0) * atk_scale)
			var interval := maxf(0.2, _number(base, "attack_interval", 2.0))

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
	var stage := _get_stage(stage_id)
	if stage.is_empty():
		return {"ok": false, "reason": "關卡不存在"}

	var instances := build_enemies(stage)
	if instances.is_empty():
		return {"ok": false, "reason": "關卡沒有設定敵人"}

	var dps := get_player_dps()
	var limit := float(stage.get("clear_seconds", 60.0))
	var player_max_hp := get_player_max_hp()

	var total_hp := 0.0
	var incoming_total := 0.0
	var per_enemy: Array = []
	for enemy: Dictionary in instances:
		var hp := float(enemy["max_hp"])
		total_hp += hp
		var enemy_seconds := (hp / dps) if dps > 0.0 else INF
		# 敵人活著的時候才會打人：這段時間內牠造成的傷害期望值。
		var enemy_dps := maxf(0.0, float(enemy["attack"])) / maxf(0.2, float(enemy["interval"]))
		var taken := enemy_dps * enemy_seconds * incoming_damage_factor
		if not is_inf(taken) and not is_nan(taken):
			incoming_total += taken
		per_enemy.append({
			"id": enemy["id"],
			"name": enemy["name"],
			"hp": hp,
			"estimated_seconds": enemy_seconds,
			"damage_taken": taken,
		})

	# 清怪時間 = 總血量 / DPS；爆擊與攻擊間隔造成的離散誤差由模擬吸收，
	# 這裡只做粗略估計供 UI 顯示。
	var estimated := (total_hp / dps) if dps > 0.0 else INF

	# 舊版只看「打得完嗎」，沒看「會不會先死」，所以會出現預覽說可通關、
	# 實際打下去玩家陣亡的回饋落差。這裡把預期受傷也算進去。
	var can_survive := incoming_total < player_max_hp
	var dps_in := (incoming_total / estimated) if estimated > 0.0 and not is_inf(estimated) else 0.0
	var survive_seconds := (player_max_hp / dps_in) if dps_in > 0.0 else INF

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


# ============================================================================
# 戰鬥模擬
# ============================================================================

## 執行一場戰鬥，回傳完整結果。不扣入場費、不推進度——那是 fight_stage() 的事。
##
## options:
##   seed           : int   指定隨機種子（測試用；未給則用遊戲 RNG）
##   max_seconds    : float 覆寫時限
##   record_events  : bool  是否輸出逐擊事件（預設 false，省記憶體）
func resolve_battle(stage_id: String, options: Dictionary = {}) -> Dictionary:
	var stage := _get_stage(stage_id)
	if stage.is_empty():
		return {"ok": false, "reason": "關卡不存在"}
	return simulate_stage(stage, options)


## 用「關卡資料」直接跑一場模擬（不經 StageSystem）。
## 每週 BOSS 木樁用的虛擬關卡也走同一條路徑，數值與正式戰鬥完全一致。
func simulate_stage(stage: Dictionary, options: Dictionary = {}) -> Dictionary:
	if stage.is_empty():
		return {"ok": false, "reason": "關卡不存在"}
	var stage_id := str(stage.get("id", ""))

	var instances := build_enemies(stage)
	if instances.is_empty():
		return {"ok": false, "reason": "關卡沒有設定敵人"}

	var rng := _make_rng(options)

	var time_limit := float(options.get("max_seconds", stage.get("clear_seconds", 60.0)))
	time_limit = clampf(time_limit, SIM_STEP, SIM_MAX_SECONDS)

	var record_events := bool(options.get("record_events", false))
	var events: Array = []

	var player_max_hp := get_player_max_hp()
	var player_hp := player_max_hp
	var dps := get_player_dps()

	var stats := get_combat_stats()
	var attack := maxf(MIN_DAMAGE, _read(stats, "atk", 0.0))
	var attack_interval := 1.0 / maxf(0.01, _read(stats, "atk_speed", 1.0))
	var crit := clampf(_read(stats, "crit_rate", 0.0), 0.0, 1.0)
	var crit_mult := maxf(1.0, _read(stats, "crit_dmg", crit_multiplier))
	var reduction := clampf(_read(stats, "damage_reduction", 0.0), 0.0, 0.95)
	# hp_regen = 每完成一場關卡的回血量（百分比與固定值並用，這裡以固定值計）。
	var hp_regen := maxf(0.0, _read(stats, "hp_regen", 0.0))

	# 重裝騎士被動【史萊姆硬化】：受擊後有機率獲得護盾。
	# 護盾是本場獨立的一條吸收值，不寫回 stats、也不計入 player_hp；
	# 戰鬥結束就消失（restart 不累積），否則重刷關卡會越打越硬。
	var shield_cfg: Dictionary = _read_dict(stats, "shield")
	var shield_chance := clampf(_num_local(shield_cfg, "chance", 0.0), 0.0, 1.0)
	var shield_percent := maxf(0.0, _num_local(shield_cfg, "percent", 0.0))
	var shield_cooldown := maxf(0.0, _num_local(shield_cfg, "cooldown", 0.0))
	var shield_pool := 0.0
	var shield_cd := 0.0
	var shield_triggers := 0

	var atk_timer := attack_interval
	var enemy_timer := 0.0
	var t := 0.0
	var enemy_index := 0
	var killed := 0
	var damage_dealt := 0.0
	var damage_taken := 0.0
	var hits := 0
	var crits := 0
	# 敵人成功打到玩家的次數：騎士的護盾／反傷是「每次受擊」觸發，
	# 沒有這個計數就無法推進【不屈壁壘】。
	var enemy_hits := 0

	var current: Dictionary = instances[0]
	enemy_timer = float(current["interval"])

	while t < time_limit:
		# --- 玩家出手 ---
		atk_timer -= SIM_STEP
		if atk_timer <= 0.0:
			atk_timer += attack_interval

			var is_crit := rng.randf() < crit
			var dmg := attack * (crit_mult if is_crit else 1.0)
			dmg = maxf(MIN_DAMAGE, dmg)

			var hp_before := float(current["hp"])
			current["hp"] = maxf(0.0, hp_before - dmg)
			var applied := hp_before - float(current["hp"])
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
		enemy_timer -= SIM_STEP
		if enemy_timer <= 0.0:
			enemy_timer += float(current["interval"])

			var incoming := maxf(0.0, float(current["attack"])) * incoming_damage_factor
			incoming *= (1.0 - reduction)

			# 護盾先吸，剩下的才扣血。
			if shield_pool > 0.0 and incoming > 0.0:
				var absorbed := minf(shield_pool, incoming)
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
			player_hp = minf(player_max_hp, player_hp + hp_regen * SIM_STEP)

		if shield_cd > 0.0:
			shield_cd = maxf(0.0, shield_cd - SIM_STEP)

		t += SIM_STEP

	# 時間到仍沒打完
	var reason := "timeout" if killed < instances.size() else ""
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


# ============================================================================
# 完整流程（含入場費與掉落）
# ============================================================================

## 打一場關卡：檢查解鎖 → 扣入場費 → 模擬 → 勝利則結算掉落與進度。
## 回傳 result 內含 battle 結果與（勝利時的）stage 結算。
##
## options.is_grind=true 表示這是掃蕩內部呼叫：不計入「今日手動出戰」。
func fight_stage(stage_id: String, options: Dictionary = {}) -> Dictionary:
	if _stage == null:
		return {"ok": false, "reason": "StageSystem 未就緒"}

	# 掃蕩只驗「是否曾首通」（can_grind），不驗當日挑戰資格；
	# 手動挑戰才走 can_challenge，否則已通關關卡會被入場條件卡住。
	var is_grind := bool(options.get("is_grind", false))
	var check: Dictionary = _stage.call("can_grind" if is_grind else "can_challenge", stage_id) as Dictionary
	if not bool(check.get("ok", false)):
		return {"ok": false, "reason": str(check.get("reason", "無法挑戰"))}

	# 戰鬥體力：先確認還有場次，再進入（掃蕩也吃同一份體力）。
	if not has_battle_energy():
		return {"ok": false, "reason": "戰鬥體力不足，等它回復"}

	# 每日出戰鎖：掃蕩要先手動打過一場，這裡記錄「今天真的進場了」。
	# 放在扣費之前——只要進場就算，成績好壞不影響掃蕩資格。
	if not is_grind:
		_stage.call("mark_manual_fight")

	# 先模擬再扣費：避免「付了錢卻因參數錯誤沒打成」。
	var preview := preview_battle(stage_id)
	battle_started.emit(stage_id, preview)

	if not is_grind and not bool(_stage.call("consume_entry_cost", stage_id)):
		return {"ok": false, "reason": "入場資源不足"}

	if not consume_battle_energy():
		return {"ok": false, "reason": "戰鬥體力不足，等它回復"}

	var battle := resolve_battle(stage_id, options)
	if not bool(battle.get("ok", false)):
		return battle

	var result := {
		"ok": true,
		"stage_id": stage_id,
		"battle": battle,
		"cleared": false,
		"drops": {},
	}

	if bool(battle.get("victory", false)):
		_record_achievements(battle)
		_record_job_progress()
		# 每日首勝加成：今天前 2 次「手動」通關，掉落與經驗 +50%。
		# 掃蕩不吃（它已經用 rolls_multiplier 打折，再乘上去會比手動還肥）。
		# 注意：is_grind 已在函式開頭宣告，這裡不可再宣告一次（會遮蔽同名變數而解析失敗）。
		var bonus_mult := 1.0
		if not is_grind and bool(_stage.call("consume_daily_bonus")):
			bonus_mult = float(_stage.get("daily_bonus_multiplier"))
		# 職業掉落加成（冒險工匠的尋寶直覺）也走同一次結算，
		# 否則「素材 +15%」只寫在說明裡卻沒生效。
		var loot_mult := _read(get_combat_stats(), "loot_multiplier", 1.0)
		var cleared: Dictionary = _stage.call(
			"complete_stage", stage_id, 1.0, bonus_mult, loot_mult
		) as Dictionary
		result["cleared"] = bool(cleared.get("ok", false))
		result["drops"] = cleared.get("drops", {})
		result["first_clear"] = bool(cleared.get("first_clear", false))
		result["progress"] = int(cleared.get("progress", 0))
		result["daily_bonus"] = bonus_mult > 1.0
		# 經驗只由戰鬥勝利提供（SlimeLevelSystem 的設計前提）；
		# 掃蕩要走 sweep 這條，所以兩邊給的數值不同。
		var slime := get_node_or_null("/root/SlimeLevelSystem")
		if slime != null and slime.has_method("add_battle_exp"):
			var source := "sweep" if is_grind else "battle"
			result["exp"] = slime.call("add_battle_exp", source, bonus_mult)

	# 技能進度要在 UI 清空 run_skills 之前寫進圖鑑。
	_record_run_skills()
	battle_finished.emit(stage_id, result)
	return result


## 掛機用：連續打同一關直到資源不足或次數用完。
## runs 上限避免一次結算太多次造成卡頓。
func grind_stage(stage_id: String, runs: int, options: Dictionary = {}) -> Dictionary:
	if _stage == null:
		return {"ok": false, "reason": "StageSystem 未就緒", "runs": 0, "wins": 0, "total_drops": {}}

	# 掃蕩解鎖：歷史曾經首通該關卡就永久開放（不再要求當日出戰）。
	var gate: Dictionary = _stage.call("can_grind", stage_id) as Dictionary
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
	# 先補算回復再算「這份體力實際能打幾場」，避免 UI 算 5 場、這裡卻
	# 因體力不足只跑 0 場（或反過來多扣），造成兩邊顯示不同步。
	_tick_battle_energy()
	var per_fight := maxi(1, battle_fight_cost)
	var affordable := int(floor(battle_energy)) / per_fight
	if affordable <= 0:
		return {
			"ok": false,
			"reason": "戰鬥體力不足，等它回復",
			"runs": 0,
			"wins": 0,
			"total_drops": {},
			"results": [],
		}
	# runs <= 0 時視為「有幾點體力就打幾場」，不因呼叫端沒帶次數而誤判成 0 場。
	var requested := runs if runs > 0 else affordable
	var max_runs := clampi(mini(requested, affordable), 0, 100)
	var results: Array = []
	var wins := 0
	var total_drops: Dictionary = {}
	var potion_count := 0
	var potion_energy := 0
	var lost := false
	var stopped_reason := ""

	# 掃蕩內部一律標記 is_grind，否則第一場會被記成「手動出戰」。
	var grind_options := options.duplicate(true)
	grind_options["is_grind"] = true

	for _i in range(max_runs):
		var r := fight_stage(stage_id, grind_options)
		if not bool(r.get("ok", false)):
			stopped_reason = str(r.get("reason", ""))
			break

		results.append(r)
		if bool(r.get("cleared", false)):
			wins += 1
			# 體力藥水：每場勝利獨立擲骰，中了立刻回能量（金色飄字由 UI 播）。
			if sweep_potion_chance > 0.0 and _rng.randf() < sweep_potion_chance:
				potion_count += 1
				potion_energy += sweep_potion_energy
				battle_energy = minf(battle_energy_max, battle_energy + float(sweep_potion_energy))
				_battle_energy_ts = _now()
				battle_energy_changed.emit(get_battle_energy(), get_battle_energy_max())
			var drops: Dictionary = r.get("drops", {})
			for key: Variant in drops.keys():
				var k := str(key)
				total_drops[k] = int(total_drops.get(k, 0)) + int(drops[key])

		# 打輸就不該無限重試（通常代表戰力不足）。
		if not bool((r.get("battle", {}) as Dictionary).get("victory", false)):
			lost = true
			break

	# Boss 關卡加成：掃蕩過程中有沒有打到第 5 / 10 的倍數關。
	# 由關卡資料的 boss 標記判斷，沒有標記就退回「關卡序號是 5 的倍數」。
	var boss_hits := 0
	for r: Variant in results:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		if not bool((r as Dictionary).get("cleared", false)):
			continue
		var sid := str((r as Dictionary).get("stage_id", ""))
		if _is_boss_stage(sid):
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
func _is_boss_stage(stage_id: String) -> bool:
	if stage_id.is_empty() or _stage == null:
		return false
	var stage: Dictionary = _get_stage(stage_id)
	if stage.is_empty():
		return false
	if bool(stage.get("boss", false)):
		return true
	var index := int(_stage.call("get_stage_index", stage_id)) if _stage.has_method("get_stage_index") else -1
	if index < 0:
		# 沒有索引查詢時，用 id 尾數的兩位數字判斷（stage_05 / 05 等寫法）。
		var digits := ""
		for i in range(stage_id.length() - 1, -1, -1):
			var ch := stage_id.substr(i, 1)
			if ch < "0" or ch > "9":
				break
			digits = ch + digits
		index = int(digits) - 1 if not digits.is_empty() else -1
	return index >= 0 and (index + 1) % 5 == 0


# ============================================================================
# 內部工具
# ============================================================================

## 每週 BOSS：週識別碼（以「本地時區的週一 00:00」為界）。
## 只回傳一個可比較的字串，跨週自然重置，不需要排程。
func get_week_id() -> String:
	var tz := Time.get_time_zone_from_system()
	var bias_seconds := int(tz.get("bias", 0)) * 60
	var days := int(floor((_now() + float(bias_seconds)) / 86400.0))
	# 1970-01-01 是週四；換算成「週一為 0」的索引。
	var weekday := (days + 3) % 7
	var monday := days - weekday
	return "W%d" % monday


## 距離本週重置（下週一 00:00）還有幾秒，供 UI 顯示。
func seconds_to_week_reset() -> int:
	var tz := Time.get_time_zone_from_system()
	var bias_seconds := int(tz.get("bias", 0)) * 60
	var now_local := _now() + float(bias_seconds)
	var days := int(floor(now_local / 86400.0))
	var weekday := (days + 3) % 7
	var next_monday := float(days - weekday + 7) * 86400.0 - bias_seconds
	return maxi(0, int(next_monday - _now()))


func _load_weekly_boss_config() -> void:
	_wb_tiers.clear()
	_wb_dummy = {}
	var config: Dictionary = _gm.call("read_json_file", WEEKLY_BOSS_PATH) as Dictionary
	if config.is_empty():
		return
	var tiers: Variant = config.get("tiers", [])
	if typeof(tiers) == TYPE_ARRAY:
		for item: Variant in (tiers as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var tier: Dictionary = item
			if str(tier.get("id", "")).is_empty():
				continue
			_wb_tiers.append(tier.duplicate(true))
	_wb_tiers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _number(a, "damage", 0.0) < _number(b, "damage", 0.0))
	var dummy: Variant = config.get("dummy", {})
	if typeof(dummy) == TYPE_DICTIONARY:
		_wb_dummy = (dummy as Dictionary).duplicate(true)


func _load_weekly_boss() -> void:
	_ensure_weekly_boss_week()
	var section: Dictionary = _gm.call("get_save_section", "weekly_boss") as Dictionary
	if str(section.get("week_id", "")) != _wb_week_id:
		return
	_wb_best_damage = maxi(0, int(_number(section, "best_damage", 0.0)))
	_wb_total_damage = maxi(0, int(_number(section, "total_damage", 0.0)))
	var claimed: Variant = section.get("claimed", {})
	_wb_claimed = (claimed as Dictionary).duplicate() if typeof(claimed) == TYPE_DICTIONARY else {}


## 跨週重置：只清本週進度，不動任何其他存檔區塊。
func _ensure_weekly_boss_week() -> void:
	var current := get_week_id()
	if _wb_week_id == current:
		return
	_wb_week_id = current
	_wb_best_damage = 0
	_wb_total_damage = 0
	_wb_claimed = {}
	if _gm != null:
		_gm.call("mark_dirty")


## 木樁虛擬關卡：不推進度、不掉落，只量傷害。
func _weekly_boss_stage() -> Dictionary:
	var enemy_id := str(_wb_dummy.get("enemy_id", "training_dummy"))
	var seconds := clampf(_number(_wb_dummy, "seconds", 30.0), 1.0, SIM_MAX_SECONDS)
	return {
		"id": "weekly_boss",
		"name": "每週 BOSS 木樁",
		"enemy_pool": [enemy_id],
		"enemy_hp_scale": 1.0,
		"enemy_atk_scale": 0.0,
		"clear_seconds": seconds,
	}


## 打一次木樁：30 秒輸出即為傷害。免費、不扣體力、不影響關卡進度。
func run_weekly_boss(options: Dictionary = {}) -> Dictionary:
	if _gm == null:
		return {"ok": false, "reason": "GameManager 未就緒"}
	_ensure_weekly_boss_week()
	if _wb_dummy.is_empty():
		return {"ok": false, "reason": "每週 BOSS 設定缺失"}

	var stage := _weekly_boss_stage()
	var battle := simulate_stage(stage, options)
	if not bool(battle.get("ok", false)):
		return battle

	var damage := maxi(0, int(round(float(battle.get("damage_dealt", 0.0)))))
	_wb_best_damage = maxi(_wb_best_damage, damage)
	_wb_total_damage += damage
	_gm.call("mark_dirty")

	return {
		"ok": true,
		"damage": damage,
		"best_damage": _wb_best_damage,
		"total_damage": _wb_total_damage,
		"duration": float(battle.get("duration", 0.0)),
		"battle": battle,
	}


## UI 讀取用：本週進度、門檻與可領狀態。
func get_weekly_boss_state() -> Dictionary:
	_ensure_weekly_boss_week()
	var tiers: Array = []
	for item: Variant in _wb_tiers:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var tier: Dictionary = item
		var tier_id := str(tier.get("id", ""))
		var need := int(round(_number(tier, "damage", 0.0)))
		tiers.append({
			"id": tier_id,
			"damage": need,
			"label": str(tier.get("label", "")),
			"rewards": (tier.get("rewards", {}) as Dictionary).duplicate(),
			"reached": _wb_total_damage >= need,
			"claimed": _wb_claimed.has(tier_id),
			"claimable": _wb_total_damage >= need and not _wb_claimed.has(tier_id),
		})
	return {
		"week_id": _wb_week_id,
		"best_damage": _wb_best_damage,
		"total_damage": _wb_total_damage,
		"tiers": tiers,
		"seconds_to_reset": seconds_to_week_reset(),
		"duration": int(_number(_wb_dummy, "seconds", 30.0)),
	}


## 領取某一階獎勵：只發該階 rewards，且同一階每週僅一次。
func claim_weekly_boss_tier(tier_id: String) -> Dictionary:
	_ensure_weekly_boss_week()
	if tier_id.is_empty():
		return {"ok": false, "reason": "缺少階級"}
	if _wb_claimed.has(tier_id):
		return {"ok": false, "reason": "本週已領取"}

	var tier: Dictionary = {}
	for item: Variant in _wb_tiers:
		if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("id", "")) == tier_id:
			tier = item
			break
	if tier.is_empty():
		return {"ok": false, "reason": "階級不存在"}

	var need := int(round(_number(tier, "damage", 0.0)))
	if _wb_total_damage < need:
		return {"ok": false, "reason": "累計傷害不足"}

	var rewards: Dictionary = tier.get("rewards", {})
	var granted: Dictionary = {}
	for key: Variant in rewards.keys():
		var amount := int(_number(rewards, key, 0.0))
		if amount <= 0:
			continue
		var source := "meta" if str(key) == "heart_coins" else "battle"
		_gm.call("add_resource_from", source, str(key), amount)
		granted[str(key)] = amount

	_wb_claimed[tier_id] = true
	_gm.call("mark_dirty")
	return {"ok": true, "rewards": granted}


func _get_stage(stage_id: String) -> Dictionary:
	if _stage == null:
		return {}
	return _stage.call("get_stage_by_id", stage_id) as Dictionary


## 指定 seed 時建立獨立 RNG（測試可重現）；否則用共用 RNG。
func _make_rng(options: Dictionary) -> RandomNumberGenerator:
	if options.has("seed"):
		var seeded := RandomNumberGenerator.new()
		seeded.seed = int(options["seed"])
		return seeded
	return _rng


func _number(source: Dictionary, key: Variant, fallback: float) -> float:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	var type := typeof(value)
	if type != TYPE_FLOAT and type != TYPE_INT:
		return fallback
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number
