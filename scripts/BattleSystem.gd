extends Node

## ============================================================================
## BattleSystem.gd — 戰鬥系統（資料層，無 UI）｜Facade
## 建議 Autoload 名稱：BattleSystem（排在 GameManager / StageSystem 之後）
##
## 設計重點：
## 1. 採「固定步長模擬 + 種子化 RNG」，同一份輸入必得同一份結果。
##    好處：掛機遊戲需要離線／背景結算，若用 _process 逐幀跑，結果會隨裝置
##    效能與幀率漂移，玩家會看到「同樣陣容偶爾打輸」。
## 2. 戰鬥採「事件流」輸出（`log`），UI 只要照時間重播就能做動畫。
## 3. 勝負判定同時考慮「能不能打死」與「時間內打完」（關卡的 clear_seconds）。
##
## 重構說明（外觀模式）：本檔只保留生命週期、體力、存檔與公開介面；
##   - 技能效果／戰鬥狀態計算 → BattleSkillHelper.gd
##   - 波次掉落／保底／結算發放 → BattleRewardHelper.gd
## 所有公開函式名稱、參數、回傳型別與訊號維持不變，外部呼叫端零改動。
## ============================================================================

signal battle_started(stage_id: String, preview: Dictionary)
signal battle_finished(stage_id: String, result: Dictionary)
## 戰鬥屬性（局外 + 局內加成）變動時發出，供角色面板即時刷新。
signal combat_stats_updated(stats: Dictionary)
## 戰鬥體力變動時發出（每場消耗／藥水回復）。
signal battle_energy_changed(current: int, maximum: int)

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

const SKILL_HELPER_PATH: String = "res://scripts/BattleSkillHelper.gd"
const REWARD_HELPER_PATH: String = "res://scripts/BattleRewardHelper.gd"

var enemies: Dictionary = {}        ## enemy_id -> enemy Dictionary
var crit_multiplier: float = DEFAULT_CRIT_MULTIPLIER
var player_hp_factor: float = DEFAULT_PLAYER_HP_FACTOR
## 玩家承受傷害倍率：用於調整難度曲線（1.0 = 原始）。
var incoming_damage_factor: float = 1.0

var battle_energy_max: float = 30.0
var battle_energy: float = 30.0
var battle_energy_per_second: float = 30.0 / (8.0 * 3600.0)

## 掃蕩額外獎勵：每場勝利有機率掉體力藥水（立即回能量）。
var sweep_potion_chance: float = 0.12
var sweep_potion_energy: int = 5
var battle_fight_cost: int = 1
var _battle_energy_ts: float = 0.0

var _gm: Node = null
var _stage: Node = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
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

var _skill: RefCounted = null
var _reward: RefCounted = null


# ============================================================================
# 生命週期
# ============================================================================

func _ready() -> void:
	_gm = _resolve("/root/GameManager")
	_stage = _resolve("/root/StageSystem")

	_skill = load(SKILL_HELPER_PATH).new()
	_skill.call("setup", self, SIM_STEP, SIM_MAX_SECONDS, MIN_DAMAGE)
	_reward = load(REWARD_HELPER_PATH).new()
	_reward.call("setup", self)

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
		var enemy_id: String = str(enemy.get("id", ""))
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
	var hours: float = maxf(0.1, _number(b, "refill_hours", 8.0))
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
	var elapsed: float = _now() - _battle_energy_ts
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
	var now: float = _now()
	var elapsed: float = now - _battle_energy_ts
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
func seconds_to_energy_point() -> int:
	_tick_battle_energy()
	if battle_energy >= battle_energy_max or battle_energy_per_second <= 0.0:
		return 0
	var missing: float = battle_energy_max - battle_energy
	var into_point: float = fmod(missing, 1.0)
	var need: float = missing if into_point <= 0.0001 else into_point
	if int(floor(battle_energy)) < battle_fight_cost:
		need = float(battle_fight_cost) - fmod(battle_energy, float(battle_fight_cost))
		if need <= 0.0001:
			need = 1.0
	return int(ceil(need / battle_energy_per_second))


## 距離「體力回滿」還要幾秒；已滿回 0。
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
# 公開介面：技能／戰力（轉呼叫 BattleSkillHelper）
# ============================================================================

func get_player_dps() -> float:
	return float(_skill.call("get_player_dps"))


func get_player_max_hp() -> float:
	return float(_skill.call("get_player_max_hp"))


func get_player_hit_damage() -> float:
	return float(_skill.call("get_player_hit_damage"))


func get_combat_stats() -> Dictionary:
	return _skill.call("get_combat_stats") as Dictionary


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


# 舊私有介面保留（外部若有直接呼叫，行為不變）。
func _record_job_progress() -> void:
	_reward.call("record_job_progress")


func _record_run_skills() -> void:
	_reward.call("record_run_skills")


func _record_achievements(battle: Dictionary) -> void:
	_reward.call("record_achievements", battle)


func _read_number_local(source: Dictionary, key: String, fallback: float = 0.0) -> float:
	return float(_skill.call("_read_number_local", source, key, fallback))


func _read_dict(source: Dictionary, key: String) -> Dictionary:
	return _skill.call("_read_dict", source, key) as Dictionary


func _num_local(source: Dictionary, key: String, fallback: float = 0.0) -> float:
	return float(_skill.call("_num_local", source, key, fallback))


func _read(source: Dictionary, key: String, fallback: float) -> float:
	return float(_skill.call("_read", source, key, fallback))


## 舊介面保留：單一屬性查詢，一律走含局外/局內加成的完整屬性表。
func _stat(key: String) -> float:
	return _read(get_combat_stats(), key, 0.0)


# ============================================================================
# 公開介面：敵人生成與戰鬥模擬（轉呼叫 BattleSkillHelper）
# ============================================================================

func build_enemies(stage: Dictionary) -> Array:
	return _skill.call("build_enemies", stage) as Array


func preview_battle(stage_id: String) -> Dictionary:
	return _skill.call("preview_battle", stage_id) as Dictionary


## 執行一場戰鬥，回傳完整結果。不扣入場費、不推進度——那是 fight_stage() 的事。
func resolve_battle(stage_id: String, options: Dictionary = {}) -> Dictionary:
	var stage: Dictionary = _get_stage(stage_id)
	if stage.is_empty():
		return {"ok": false, "reason": "關卡不存在"}
	return simulate_stage(stage, options)


## 用「關卡資料」直接跑一場模擬（不經 StageSystem）。每週 BOSS 木樁共用此路徑。
func simulate_stage(stage: Dictionary, options: Dictionary = {}) -> Dictionary:
	return _skill.call("simulate_stage", stage, options) as Dictionary


# ============================================================================
# 公開介面：完整流程與結算（轉呼叫 BattleRewardHelper）
# ============================================================================

## 打一場關卡：檢查解鎖 → 扣入場費 → 模擬 → 勝利則結算掉落與進度。
func fight_stage(stage_id: String, options: Dictionary = {}) -> Dictionary:
	return _reward.call("fight_stage", stage_id, options) as Dictionary


## 掛機用：連續打同一關直到資源不足或次數用完。
func grind_stage(stage_id: String, runs: int, options: Dictionary = {}) -> Dictionary:
	return _reward.call("grind_stage", stage_id, runs, options) as Dictionary


## 中途陣亡保底：依已清波次比例發放掉落（公開，供 UI 直接呼叫）。
func grant_partial_wave_loot(stage_id: String, waves_cleared: int, max_waves: int) -> Dictionary:
	return _reward.call("grant_partial_wave_loot", stage_id, waves_cleared, max_waves) as Dictionary


## 這一關是不是 Boss 關（第 5、10、15… 關，或關卡資料有 boss 旗標）。
func _is_boss_stage(stage_id: String) -> bool:
	return bool(_reward.call("is_boss_stage", stage_id))


# ============================================================================
# 每週 BOSS（狀態由本檔持有，結算轉呼叫 BattleRewardHelper）
# ============================================================================

## 每週 BOSS：週識別碼（以「本地時區的週一 00:00」為界）。
func get_week_id() -> String:
	var tz: Dictionary = Time.get_time_zone_from_system()
	var bias_seconds: int = int(tz.get("bias", 0)) * 60
	var days: int = int(floor((_now() + float(bias_seconds)) / 86400.0))
	# 1970-01-01 是週四；換算成「週一為 0」的索引。
	var weekday: int = (days + 3) % 7
	var monday: int = days - weekday
	return "W%d" % monday


## 距離本週重置（下週一 00:00）還有幾秒，供 UI 顯示。
func seconds_to_week_reset() -> int:
	var tz: Dictionary = Time.get_time_zone_from_system()
	var bias_seconds: int = int(tz.get("bias", 0)) * 60
	var now_local: float = _now() + float(bias_seconds)
	var days: int = int(floor(now_local / 86400.0))
	var weekday: int = (days + 3) % 7
	var next_monday: float = float(days - weekday + 7) * 86400.0 - bias_seconds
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
	var current: String = get_week_id()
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
	var enemy_id: String = str(_wb_dummy.get("enemy_id", "training_dummy"))
	var seconds: float = clampf(_number(_wb_dummy, "seconds", 30.0), 1.0, SIM_MAX_SECONDS)
	return {
		"id": "weekly_boss",
		"name": "每週 BOSS 木樁",
		"enemy_pool": [enemy_id],
		"enemy_hp_scale": 1.0,
		"enemy_atk_scale": 0.0,
		"clear_seconds": seconds,
	}


func run_weekly_boss(options: Dictionary = {}) -> Dictionary:
	return _reward.call("run_weekly_boss", options) as Dictionary


func get_weekly_boss_state() -> Dictionary:
	return _reward.call("get_weekly_boss_state") as Dictionary


func claim_weekly_boss_tier(tier_id: String) -> Dictionary:
	return _reward.call("claim_weekly_boss_tier", tier_id) as Dictionary


# ============================================================================
# 內部工具
# ============================================================================

func _get_stage(stage_id: String) -> Dictionary:
	if _stage == null:
		return {}
	return _stage.call("get_stage_by_id", stage_id) as Dictionary


## 指定 seed 時建立獨立 RNG（測試可重現）；否則用共用 RNG。
func _make_rng(options: Dictionary) -> RandomNumberGenerator:
	if options.has("seed"):
		var seeded: RandomNumberGenerator = RandomNumberGenerator.new()
		seeded.seed = int(options["seed"])
		return seeded
	return _rng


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