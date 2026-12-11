extends Node2D

signal projectile_fired(from: Vector2, direction: Vector2, target_id: String)
signal enemy_damaged(enemy_id: String, damage: float, remaining: float)
signal enemy_killed(enemy_id: String)
signal field_cleared
signal player_died
## 玩家在場中央傳送門內站滿 1.5 秒（讀條完成）時發出。
signal portal_charged
## 首領寶箱倒數結束、自動開啟時發出。
signal chest_opened

const ConfigLoaderScript := preload("res://scripts/battle/BattleConfigLoader.gd")
const PortalChestHelperScript := preload("res://scripts/battle/BattlePortalChestHelper.gd")
const VfxHelperScript := preload("res://scripts/battle/BattleVfxHelper.gd")
const WaveSpawnerScript := preload("res://scripts/battle/BattleWaveSpawner.gd")
const CombatHelperScript := preload("res://scripts/battle/BattleCombatHelper.gd")

const FALLBACK_ARENA := Rect2(72.0, 520.0, 936.0, 1040.0)
const FALLBACK_PLAYER_SPEED := 260.0
const FALLBACK_PLAYER_RADIUS := 46.0
const FALLBACK_ENEMY_RADIUS := 60.0
const FALLBACK_PROJECTILE_SPEED := 760.0
const FALLBACK_PROJECTILE_RADIUS := 18.0
const FALLBACK_COOLDOWN := 0.45
const FALLBACK_LIFE := 2.5
const FALLBACK_MAX_ALIVE := 32

var stage_id: String = ""
var arena: Rect2 = FALLBACK_ARENA
var player_pos: Vector2 = Vector2.ZERO
var player_radius: float = FALLBACK_PLAYER_RADIUS
var move_speed: float = FALLBACK_PLAYER_SPEED
var joystick_radius: float = 150.0
var lock_range: float = 950.0

var player_max_hp: float = 100.0
var player_hp: float = 100.0
## 玩家防禦值：首領混合傷害公式用（無此屬性時為 0，公式退化為純攻擊傷害）。
var player_def: float = 0.0

var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []

## 首領死亡位置，供 ManualBattleView 在該處掉寶箱。
var last_boss_death_pos: Vector2 = Vector2.ZERO

## 子模組：設定讀取、傳送門／寶箱、視覺特效、波次生成、戰鬥判定。
var _cfg: Variant = null
var _portal: Variant = null
var _vfx: Variant = null
var _waves: Variant = null
var _combat: Variant = null

var _joystick: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _auto_battle: bool = false
var _sweep_mode: bool = false
var _cooldown: float = 0.0
var _invuln_timer: float = 0.0

var _stat_atk: float = 1.0
var _stat_max_hp: float = 100.0
var _stat_atk_speed: float = 1.0
var _stat_crit_rate: float = 0.0
var _stat_crit_dmg: float = 2.0

var _base_atk: float = 1.0
var _crit_rate: float = 0.0
var _crit_mult: float = 2.0
var _enemy_radius: float = FALLBACK_ENEMY_RADIUS
var _proj_speed: float = FALLBACK_PROJECTILE_SPEED
var _proj_radius: float = FALLBACK_PROJECTILE_RADIUS
var _proj_life: float = FALLBACK_LIFE
var _proj_damage_ratio: float = 1.0
var _max_alive: int = FALLBACK_MAX_ALIVE
var _cooldown_base: float = FALLBACK_COOLDOWN
var _config_cooldown: float = FALLBACK_COOLDOWN

var _atk_pct: float = 0.0
var _atk_spd_pct: float = 0.0
var _max_hp_pct: float = 0.0
var _dmg_red: float = 0.0
var _lifesteal: float = 0.0
var _front_arrows: int = 0
var _diagonal_arrows: int = 0
var _ricochet: int = 0
var _extra_projectiles: int = 0
var _spread_deg: float = 0.0
var _pierce: int = 0
var _skill_cooldown_mult: float = 1.0
var _skill_crit_rate: float = 0.0
var _skill_crit_dmg: float = 0.0

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_cfg = ConfigLoaderScript.new(self)
	_portal = PortalChestHelperScript.new(self)
	_vfx = VfxHelperScript.new(self)
	_waves = WaveSpawnerScript.new(self)
	_combat = CombatHelperScript.new(self)
	_rng.randomize()
	enemy_damaged.connect(_on_enemy_damaged_vulnerable)
	_load_config()
	if player_pos == Vector2.ZERO:
		player_pos = arena.get_center()


## 首領硬直（衝刺後 1.5 秒）受擊增傷 25%：在既有傷害管線外補上這 25%，
## 不侵入 BattleCombatHelper 的傷害公式。
func _on_enemy_damaged_vulnerable(enemy_id: String, damage: float, _remaining: float) -> void:
	if damage <= 0.0:
		return
	for e: Dictionary in enemies:
		if str(e.get("id", "")) != enemy_id:
			continue
		if not bool(e.get("vulnerable", false)):
			return
		var hp: float = float(e.get("hp", 0.0))
		if hp <= 0.0:
			return
		e["hp"] = maxf(0.0, hp - damage * 0.25)
		if float(e["hp"]) <= 0.0:
			if bool(e.get("is_boss", false)):
				last_boss_death_pos = e.get("pos", arena.get_center())
			emit_signal("enemy_killed", enemy_id)
			if _waves.is_cleared(enemies):
				emit_signal("field_cleared")
		return


func _load_config() -> void:
	_cfg.load_config()


func setup(new_stage_id: String, options: Dictionary = {}) -> void:
	stage_id = new_stage_id
	_load_config()
	_load_base_combat_stats()
	_recalc_derived_stats(true)
	_spawn_wave_internal(options)


func setup_wave(new_stage_id: String, wave: int, is_boss: bool, options: Dictionary = {}) -> void:
	# 跨小關血量繼承：先把目前血量／上限記下來。
	var carried_hp: float = player_hp
	var carried_max: float = player_max_hp
	stage_id = new_stage_id
	if wave <= 1:
		_load_config()
		_load_base_combat_stats()
		_recalc_derived_stats(true)
	var opts := options.duplicate()
	opts["wave"] = wave
	opts["is_boss"] = is_boss
	_spawn_wave_internal(opts)
	if wave > 1 or bool(options.get("preserve_hp", false)):
		if player_max_hp > carried_max:
			player_hp = minf(player_max_hp, carried_hp + (player_max_hp - carried_max))
		else:
			player_hp = clampf(carried_hp, 0.0, player_max_hp)
	queue_redraw()


func _spawn_wave_internal(options: Dictionary) -> void:
	enemies.clear()
	projectiles.clear()
	_portal.reset()
	_vfx.reset()
	_joystick = Vector2.ZERO
	_dragging = false
	_cooldown = 0.12
	_invuln_timer = 0.0
	player_pos = _clamp_player(Vector2(arena.position.x + arena.size.x * 0.24, arena.get_center().y))
	enemies = _waves.build_wave(options)
	if bool(options.get("auto_battle", false)):
		_auto_battle = true
	queue_redraw()


func _load_base_combat_stats() -> void:
	var battle := get_node_or_null("/root/BattleSystem")
	if battle == null or not battle.has_method("get_combat_stats"):
		return
	var stats: Dictionary = battle.call("get_combat_stats") as Dictionary
	_stat_atk = maxf(1.0, float(stats.get("atk", 1.0)))
	_stat_max_hp = maxf(20.0, float(stats.get("max_hp", 100.0)))
	_stat_atk_speed = maxf(0.01, float(stats.get("atk_speed", 1.0)))
	_stat_crit_rate = float(stats.get("crit_rate", 0.0))
	_stat_crit_dmg = float(stats.get("crit_dmg", 2.0))
	player_def = maxf(0.0, float(stats.get("defense", 0.0)))
	var ms := float(stats.get("move_speed", 0.0))
	if ms > 0.0:
		move_speed = ms


func _recalc_derived_stats(reset_hp: bool) -> void:
	_base_atk = maxf(1.0, _stat_atk * (1.0 + _atk_pct))
	var old_max: float = player_max_hp
	player_max_hp = maxf(20.0, _stat_max_hp * (1.0 + _max_hp_pct))
	if reset_hp:
		player_hp = player_max_hp
	elif player_max_hp > old_max:
		player_hp = minf(player_max_hp, player_hp + (player_max_hp - old_max))
	_crit_rate = clampf(_stat_crit_rate + _skill_crit_rate, 0.0, 1.0)
	_crit_mult = maxf(1.0, _stat_crit_dmg + _skill_crit_dmg)
	var total_spd := maxf(0.05, _stat_atk_speed * (1.0 + _atk_spd_pct))
	_cooldown_base = maxf(0.05, _config_cooldown / total_spd * _skill_cooldown_mult)


func heal_player_ratio(ratio: float) -> void:
	if ratio <= 0.0 or player_hp <= 0.0:
		return
	player_hp = minf(player_max_hp, player_hp + player_max_hp * ratio)
	queue_redraw()


# --- 場中央傳送門／首領寶箱（委派 BattlePortalChestHelper）-----------------
func open_portal() -> void: _portal.open_portal()
func close_portal() -> void: _portal.close_portal()
func is_portal_active() -> bool: return bool(_portal.active)
func portal_center() -> Vector2: return _portal.center()
func get_portal_progress() -> float: return _portal.progress_ratio()
func spawn_chest(pos: Vector2) -> void: _portal.spawn_chest(pos)
func is_chest_active() -> bool: return _portal.is_chest_active()
func get_chest_remaining() -> float: return _portal.get_chest_remaining()


# --- 技能加成 -------------------------------------------------------------
func _mod_num(mods: Dictionary, long_key: String, short_key: String) -> float:
	if mods.has(long_key):
		return float(mods.get(long_key, 0.0))
	return float(mods.get(short_key, 0.0))


func apply_run_skills(mods: Dictionary) -> void:
	_atk_pct = maxf(0.0, _mod_num(mods, "atk_percent", "atk_pct"))
	_atk_spd_pct = maxf(0.0, _mod_num(mods, "atk_speed_percent", "atk_spd_pct"))
	_max_hp_pct = maxf(0.0, _mod_num(mods, "max_hp_percent", "max_hp_pct"))
	_dmg_red = clampf(_mod_num(mods, "damage_reduction", "dmg_red"), 0.0, 0.75)
	_lifesteal = maxf(0.0, float(mods.get("lifesteal", 0.0)))
	_front_arrows = maxi(0, int(mods.get("front_arrows", 0)))
	_diagonal_arrows = maxi(0, int(mods.get("diagonal_arrows", 0)))
	_ricochet = maxi(0, int(mods.get("ricochet", 0)))
	_extra_projectiles = maxi(0, int(mods.get("extra_projectiles", 0)))
	_spread_deg = maxf(0.0, float(mods.get("spread_deg", 0.0)))
	_pierce = maxi(0, int(mods.get("pierce", 0)))
	_skill_crit_rate = maxf(0.0, float(mods.get("crit_rate", 0.0)))
	_skill_crit_dmg = maxf(0.0, float(mods.get("crit_dmg", mods.get("crit_dmg_percent", 0.0))))
	_skill_cooldown_mult = 1.0
	_recalc_derived_stats(false)


func get_extra_projectiles() -> int:
	return _extra_projectiles + _front_arrows + _diagonal_arrows * 2

func get_pierce() -> int:
	return _pierce


# --- 輸入 -----------------------------------------------------------------
func set_joystick(offset: Vector2) -> void:
	if offset.length() <= 1.0:
		release_joystick()
		return
	_dragging = true
	_joystick = (offset / maxf(1.0, joystick_radius)).limit_length(1.0)

func release_joystick() -> void:
	_dragging = false
	_joystick = Vector2.ZERO

func is_moving() -> bool: return _joystick.length() > 0.01
func get_joystick() -> Vector2: return _joystick
func set_auto_battle(enabled: bool) -> void: _auto_battle = enabled
func is_auto_battle() -> bool: return _auto_battle

func set_sweep_mode(enabled: bool) -> void:
	_sweep_mode = enabled
	if enabled:
		_auto_battle = true
		release_joystick()

func is_sweep_mode() -> bool: return _sweep_mode


# --- 主迴圈 ---------------------------------------------------------------
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	# 寶箱倒數不受死亡影響：首領已死、結算要照跑。
	_portal.tick_chest(delta)
	_vfx.tick(delta)
	if player_hp <= 0.0:
		queue_redraw()
		return
	if _invuln_timer > 0.0:
		_invuln_timer = maxf(0.0, _invuln_timer - delta)
	_move_player(delta)
	_combat.tick_enemies(delta)
	_waves.tick_mechanics(delta, enemies)
	_portal.tick_portal(delta)
	if player_hp <= 0.0:
		queue_redraw()
		return
	_combat.tick_cooldown(delta)
	_combat.tick_projectiles(delta)
	queue_redraw()


func _process(delta: float) -> void:
	tick(delta)


func _move_player(delta: float) -> void:
	if not is_moving():
		return
	player_pos = _clamp_player(player_pos + _joystick * move_speed * delta)


func _clamp_player(pos: Vector2) -> Vector2:
	var min_x := arena.position.x + player_radius
	var max_x := arena.end.x - player_radius
	var min_y := arena.position.y + player_radius
	var max_y := arena.end.y - player_radius
	return Vector2(clampf(pos.x, min_x, max_x), clampf(pos.y, min_y, max_y))


# --- 戰鬥對外 API（委派 BattleCombatHelper）--------------------------------
func fire_at_nearest() -> Dictionary: return _combat.fire_at_nearest()
func fire_at(enemy_id: String) -> Dictionary: return _combat.fire_at(enemy_id)
func get_nearest_enemy() -> Dictionary: return _combat.get_nearest_enemy()
func get_alive_count() -> int: return _waves.alive_count(enemies)
func is_cleared() -> bool: return _waves.is_cleared(enemies)


func simulate_sweep(runs: int = 5) -> Dictionary:
	var battle := get_node_or_null("/root/BattleSystem")
	if battle == null or not battle.has_method("grind_stage"):
		return {"ok": false, "reason": "BattleSystem 未就緒", "runs": 0, "wins": 0}
	return battle.call("grind_stage", stage_id, runs) as Dictionary


# --- 繪製 -----------------------------------------------------------------
func _draw() -> void:
	if arena.size.x <= 0.0:
		return
	draw_rect(arena, Color("#12222f"), true)
	draw_rect(arena, Color("#1b3446"), false, 2.0)
	_vfx.draw_telegraphs(self)
	var target := get_nearest_enemy()
	if not target.is_empty() and not is_moving():
		draw_dashed_line(player_pos, target.get("pos", Vector2.ZERO), Color("#ffd166"), 3.0, 12.0)
	_vfx.draw_projectiles(self, projectiles, _proj_radius)
	_vfx.draw_heal_links(self)
	_vfx.draw_heal_pops(self)
	for e: Dictionary in enemies:
		_draw_enemy(e)
	var p_col := Color("#fca5a5") if _invuln_timer > 0.0 else Color("#6ee7b7")
	draw_circle(player_pos, player_radius, p_col)
	if is_moving():
		draw_circle(player_pos, joystick_radius, Color(1, 1, 1, 0.10))
		draw_circle(player_pos + _joystick * joystick_radius, 44.0, Color(1, 1, 1, 0.35))
	_portal.draw_portal(self)
	_vfx.draw_chest(self, _portal)


func _draw_enemy(e: Dictionary) -> void:
	var hp := float(e.get("hp", 0.0))
	var erad := float(e.get("radius", _enemy_radius))
	var is_boss := bool(e.get("is_boss", false))
	var base_col := Color("#f59e0b") if is_boss else Color("#7fd18d")
	if str(e.get("role", "")) == "healer":
		base_col = Color("#4ade80")
	if bool(e.get("vulnerable", false)) and hp > 0.0:
		# 首領硬直：受擊增傷提示（紅紫外框）。
		base_col = base_col.lerp(Color("#c084fc"), 0.35)
	var col := base_col if hp > 0.0 else Color("#42566b")
	draw_circle(e.get("pos", Vector2.ZERO), erad, col)
	if str(e.get("role", "")) == "healer" and hp > 0.0:
		# 治療薩滿：外圈光環提示優先集火。
		var pulse: float = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
		draw_arc(e.get("pos", Vector2.ZERO), erad + 10.0 + 6.0 * pulse, 0.0, TAU, 32,
			Color(0.35, 1.0, 0.55, 0.45 + 0.35 * pulse), 3.0, true)
	if hp > 0.0 and float(e.get("max_hp", 1.0)) > 0.0:
		var ratio := clampf(hp / float(e["max_hp"]), 0.0, 1.0)
		var bar := Rect2((e.get("pos", Vector2.ZERO) as Vector2) + Vector2(-erad, -erad - 22.0),
			Vector2(erad * 2.0, 10.0))
		draw_rect(bar, Color("#0b1620"), true)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#ef4444"), true)
