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

const FALLBACK_ARENA := Rect2(72.0, 520.0, 936.0, 1040.0)
const FALLBACK_PLAYER_SPEED := 260.0
const FALLBACK_PLAYER_RADIUS := 46.0
const FALLBACK_ENEMY_RADIUS := 60.0
const FALLBACK_PROJECTILE_SPEED := 760.0
const FALLBACK_PROJECTILE_RADIUS := 18.0
const FALLBACK_COOLDOWN := 0.45
const FALLBACK_LIFE := 2.5
const FALLBACK_MAX_ALIVE := 32

## 場中央傳送門：半徑與需停留時間（秒）。
const PORTAL_RADIUS := 110.0
const PORTAL_HOLD := 1.5
## 首領寶箱自動開啟倒數（秒）。
const CHEST_COUNTDOWN := 2.0

var stage_id: String = ""
var arena: Rect2 = FALLBACK_ARENA
var player_pos: Vector2 = Vector2.ZERO
var player_radius: float = FALLBACK_PLAYER_RADIUS
var move_speed: float = FALLBACK_PLAYER_SPEED
var joystick_radius: float = 150.0
var lock_range: float = 950.0

var player_max_hp: float = 100.0
var player_hp: float = 100.0

var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []

var _portal_active: bool = false
var _portal_progress: float = 0.0
var _chest_active: bool = false
var _chest_pos: Vector2 = Vector2.ZERO
var _chest_timer: float = 0.0
## 開箱光效殘留時間（秒），只影響繪製。
var _chest_flash: float = 0.0
## 首領死亡位置，供 ManualBattleView 在該處掉寶箱。
var last_boss_death_pos: Vector2 = Vector2.ZERO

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
	_rng.randomize()
	_load_config()
	if player_pos == Vector2.ZERO:
		player_pos = arena.get_center()


func _load_config() -> void:
	var path := "res://data/battle_field.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var cfg: Dictionary = parsed as Dictionary

	var a: Dictionary = _dict(cfg, "arena")
	if not a.is_empty():
		arena = Rect2(
			float(a.get("left", FALLBACK_ARENA.position.x)),
			float(a.get("top", FALLBACK_ARENA.position.y)),
			float(a.get("right", FALLBACK_ARENA.end.x)) - float(a.get("left", FALLBACK_ARENA.position.x)),
			float(a.get("bottom", FALLBACK_ARENA.end.y)) - float(a.get("top", FALLBACK_ARENA.position.y))
		)
	var p: Dictionary = _dict(cfg, "player")
	player_radius = float(p.get("radius", FALLBACK_PLAYER_RADIUS))
	move_speed = float(p.get("move_speed", FALLBACK_PLAYER_SPEED))
	joystick_radius = float(_dict(cfg, "joystick").get("radius", joystick_radius))
	lock_range = float(_dict(cfg, "auto_target").get("lock_range", lock_range))
	_enemy_radius = float(_dict(cfg, "enemy").get("radius", FALLBACK_ENEMY_RADIUS))

	var pr: Dictionary = _dict(cfg, "projectile")
	_proj_speed = float(pr.get("speed", FALLBACK_PROJECTILE_SPEED))
	_proj_radius = float(pr.get("radius", FALLBACK_PROJECTILE_RADIUS))
	_proj_life = float(pr.get("life", FALLBACK_LIFE))
	_proj_damage_ratio = float(pr.get("damage_ratio", 1.0))
	_max_alive = maxi(1, int(pr.get("max_alive", FALLBACK_MAX_ALIVE)))
	_config_cooldown = maxf(0.05, float(pr.get("cooldown", FALLBACK_COOLDOWN)))
	_cooldown_base = _config_cooldown

	var ab: Dictionary = _dict(cfg, "auto_battle")
	if bool(ab.get("enabled_by_default", false)):
		_auto_battle = true


func setup(new_stage_id: String, options: Dictionary = {}) -> void:
	stage_id = new_stage_id
	_load_config()
	_load_base_combat_stats()
	_recalc_derived_stats(true)
	_spawn_wave_internal(options)


func setup_wave(new_stage_id: String, wave: int, is_boss: bool, options: Dictionary = {}) -> void:
	# 跨小關血量繼承：先把目前血量／上限記下來。
	# 第 2～7 小關開戰時絕對不能重置回滿，只能沿用上一關結束時的 player_hp；
	# 若三選一拿到「增加最大生命」或治療類效果（已由 apply_run_skills 先算完），
	# 才依最大生命的差額補血。
	var carried_hp := player_hp
	var carried_max := player_max_hp
	stage_id = new_stage_id
	if wave <= 1:
		_load_config()
		_load_base_combat_stats()
		_recalc_derived_stats(true)
	var opts := options.duplicate()
	opts["wave"] = wave
	opts["is_boss"] = is_boss
	_spawn_wave_internal(opts)
	# 第 2 關以後（或呼叫端明確要求 preserve_hp）繼承血量。
	if wave > 1 or bool(options.get("preserve_hp", false)):
		if player_max_hp > carried_max:
			# 最大生命變高：補上差額（等同治療），但不得超過新上限。
			player_hp = minf(player_max_hp, carried_hp + (player_max_hp - carried_max))
		else:
			player_hp = clampf(carried_hp, 0.0, player_max_hp)
	queue_redraw()


func _spawn_wave_internal(options: Dictionary) -> void:
	enemies.clear()
	projectiles.clear()
	_portal_active = false
	_portal_progress = 0.0
	_chest_active = false
	_chest_timer = 0.0
	_chest_flash = 0.0
	_joystick = Vector2.ZERO
	_dragging = false
	_cooldown = 0.12
	_invuln_timer = 0.0
	player_pos = _clamp_player(Vector2(arena.position.x + arena.size.x * 0.24, arena.get_center().y))

	var wave := maxi(1, int(options.get("wave", 1)))
	var is_boss := bool(options.get("is_boss", false))
	var wave_mult := 1.0 + float(wave - 1) * 0.16

	var battle := get_node_or_null("/root/BattleSystem")
	var stage_sys := get_node_or_null("/root/StageSystem")
	if battle != null and stage_sys != null and not stage_id.is_empty():
		var stage: Dictionary = stage_sys.call("get_stage_by_id", stage_id) as Dictionary
		if not stage.is_empty():
			var built: Array = battle.call("build_enemies", stage) as Array
			if not built.is_empty():
				if is_boss:
					var base_d: Dictionary = built[built.size() - 1] as Dictionary
					var boss_hp := maxf(10.0, float(base_d.get("max_hp", 10.0)) * wave_mult * 3.4)
					var boss_atk := maxf(1.0, float(base_d.get("attack", 2.0)) * wave_mult * 1.45)
					enemies.append({
						"id": str(base_d.get("id", "boss")) + "_boss",
						"name": "首領 · " + str(base_d.get("name", "頭目")),
						"max_hp": boss_hp,
						"hp": boss_hp,
						"attack": boss_atk,
						"speed": 92.0,
						"radius": _enemy_radius * 1.45,
						"is_boss": true,
						"pos": Vector2(arena.position.x + arena.size.x * 0.78, arena.get_center().y),
					})
				else:
					var count := clampi(2 + (wave / 2), 2, 5)
					for slot in range(count):
						var raw_d: Dictionary = built[slot % built.size()] as Dictionary
						var hp := maxf(1.0, float(raw_d.get("max_hp", 1.0)) * wave_mult * 0.65)
						var atk := maxf(1.0, float(raw_d.get("attack", 1.0)) * wave_mult * 0.75)
						enemies.append({
							"id": "%s_w%d_%d" % [str(raw_d.get("id", "enemy")), wave, slot],
							"name": str(raw_d.get("name", "敵人")),
							"max_hp": hp,
							"hp": hp,
							"attack": atk,
							"speed": 75.0 + float(wave) * 5.0,
							"radius": _enemy_radius,
							"is_boss": false,
							"pos": _spawn_pos(slot),
						})
	if enemies.is_empty():
		var given: Variant = options.get("enemies", [])
		if typeof(given) == TYPE_ARRAY:
			var slot2 := 0
			for raw2: Variant in (given as Array):
				if typeof(raw2) != TYPE_DICTIONARY:
					continue
				var g: Dictionary = raw2
				var hp2 := maxf(1.0, float(g.get("max_hp", g.get("hp", 1.0))))
				enemies.append({
					"id": str(g.get("id", "dummy_%d" % slot2)),
					"name": str(g.get("name", "假人")),
					"max_hp": hp2,
					"hp": hp2,
					"attack": float(g.get("attack", 0.0)),
					"speed": 70.0,
					"radius": _enemy_radius,
					"is_boss": false,
					"pos": _spawn_pos(slot2),
				})
				slot2 += 1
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
	var ms := float(stats.get("move_speed", 0.0))
	if ms > 0.0:
		move_speed = ms


func _recalc_derived_stats(reset_hp: bool) -> void:
	_base_atk = maxf(1.0, _stat_atk * (1.0 + _atk_pct))
	var old_max := player_max_hp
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


# --- 場中央傳送門 ---------------------------------------------------------

## 清完一波並完成三選一後呼叫：在戰場正中央開啟傳送門。
func open_portal() -> void:
	_portal_active = true
	_portal_progress = 0.0
	queue_redraw()


func close_portal() -> void:
	_portal_active = false
	_portal_progress = 0.0
	queue_redraw()


func is_portal_active() -> bool:
	return _portal_active


func portal_center() -> Vector2:
	return arena.get_center()


## 0.0～1.0 的蓄力進度（供 HUD 顯示）。
func get_portal_progress() -> float:
	return clampf(_portal_progress / PORTAL_HOLD, 0.0, 1.0)


func _tick_portal(delta: float) -> void:
	if not _portal_active:
		return
	var inside := player_pos.distance_to(portal_center()) <= PORTAL_RADIUS
	if not inside:
		# 離開範圍立刻歸零（不是慢慢消退）。
		_portal_progress = 0.0
		return
	_portal_progress += delta
	if _portal_progress >= PORTAL_HOLD:
		_portal_progress = PORTAL_HOLD
		_portal_active = false
		portal_charged.emit()


# --- 首領寶箱 -------------------------------------------------------------

## 在指定位置掉落寶箱並開始自動開啟倒數。
func spawn_chest(pos: Vector2) -> void:
	_chest_pos = pos
	_chest_active = true
	_chest_timer = CHEST_COUNTDOWN
	_chest_flash = 0.0
	queue_redraw()


func is_chest_active() -> bool:
	return _chest_active or _chest_flash > 0.0


## 剩餘倒數秒數（供 HUD 顯示）。
func get_chest_remaining() -> float:
	return maxf(0.0, _chest_timer)


func _tick_chest(delta: float) -> void:
	if _chest_flash > 0.0:
		_chest_flash = maxf(0.0, _chest_flash - delta)
	if not _chest_active:
		return
	_chest_timer -= delta
	if _chest_timer <= 0.0:
		_chest_timer = 0.0
		_chest_active = false
		_chest_flash = 0.6
		chest_opened.emit()
	queue_redraw()


## run_skills.json 用 long 名稱（atk_percent…），舊呼叫端用短名（atk_pct…）。
## 兩種都吃，長名優先。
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
	var cdmg := float(mods.get("crit_dmg", mods.get("crit_dmg_percent", 0.0)))
	_skill_crit_dmg = maxf(0.0, cdmg)
	# 攻速只透過 _atk_spd_pct 生效；這裡保持中性，避免重複套用。
	_skill_cooldown_mult = 1.0
	_recalc_derived_stats(false)


func get_extra_projectiles() -> int:
	return _extra_projectiles + _front_arrows + _diagonal_arrows * 2


func get_pierce() -> int:
	return _pierce


func _spawn_pos(slot: int) -> Vector2:
	var rows := 4
	var col := slot / rows
	var row := slot % rows
	var x := arena.position.x + arena.size.x * (0.68 + 0.08 * float(col % 3))
	var y := arena.position.y + arena.size.y * (0.20 + 0.20 * float(row))
	return Vector2(minf(x, arena.end.x - _enemy_radius), minf(y, arena.end.y - _enemy_radius))


func set_joystick(offset: Vector2) -> void:
	if offset.length() <= 1.0:
		release_joystick()
		return
	_dragging = true
	_joystick = (offset / maxf(1.0, joystick_radius)).limit_length(1.0)


func release_joystick() -> void:
	_dragging = false
	_joystick = Vector2.ZERO


func is_moving() -> bool:
	return _joystick.length() > 0.01


func get_joystick() -> Vector2:
	return _joystick


func set_auto_battle(enabled: bool) -> void:
	_auto_battle = enabled


func is_auto_battle() -> bool:
	return _auto_battle


func set_sweep_mode(enabled: bool) -> void:
	_sweep_mode = enabled
	if enabled:
		_auto_battle = true
		release_joystick()


func is_sweep_mode() -> bool:
	return _sweep_mode


func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	# 寶箱倒數不受死亡影響：首領已死、結算要照跑。
	_tick_chest(delta)
	if player_hp <= 0.0:
		queue_redraw()
		return
	if _invuln_timer > 0.0:
		_invuln_timer = maxf(0.0, _invuln_timer - delta)
	_move_player(delta)
	_tick_enemies(delta)
	_tick_portal(delta)
	if player_hp <= 0.0:
		queue_redraw()
		return
	_tick_cooldown(delta)
	_tick_projectiles(delta)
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


func _tick_enemies(delta: float) -> void:
	if _sweep_mode:
		return
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var epos: Vector2 = e.get("pos", Vector2.ZERO)
		var spd := float(e.get("speed", 75.0))
		var erad := float(e.get("radius", _enemy_radius))
		var to_p := player_pos - epos
		var dist := to_p.length()
		if dist > 1.0:
			epos += to_p.normalized() * spd * delta
			epos.x = clampf(epos.x, arena.position.x + erad, arena.end.x - erad)
			epos.y = clampf(epos.y, arena.position.y + erad, arena.end.y - erad)
			e["pos"] = epos
		if dist <= player_radius + erad * 0.85 and _invuln_timer <= 0.0:
			var raw_atk := maxf(1.0, float(e.get("attack", 2.0)))
			var taken := maxf(1.0, raw_atk * (1.0 - _dmg_red))
			player_hp = maxf(0.0, player_hp - taken)
			_invuln_timer = 0.65
			if dist > 1.0:
				player_pos = _clamp_player(player_pos + to_p.normalized() * 44.0)
			if player_hp <= 0.0:
				player_died.emit()
				return


func _tick_cooldown(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if _sweep_mode:
		return
	if is_moving() and not _auto_battle:
		return
	if _cooldown > 0.0:
		return
	fire_at_nearest()


func fire_at_nearest() -> Dictionary:
	var target := get_nearest_enemy()
	if target.is_empty():
		return {}
	return fire_at(str(target.get("id", "")))


func fire_at(enemy_id: String) -> Dictionary:
	if _cooldown > 0.0 or projectiles.size() >= _max_alive:
		return {}
	var enemy := _enemy_by_id(enemy_id)
	if enemy.is_empty():
		return {}
	var target_pos: Vector2 = enemy.get("pos", Vector2.ZERO)
	var dir := (target_pos - player_pos).normalized()
	if dir == Vector2.ZERO:
		return {}

	var shots_spec: Array[Dictionary] = []
	var front_count := 1 + _front_arrows
	var perp := Vector2(-dir.y, dir.x)
	for f_idx in range(front_count):
		var lat := (float(f_idx) - float(front_count - 1) * 0.5) * 24.0
		shots_spec.append({"dir": dir, "offset": perp * lat})

	for d_tier in range(1, _diagonal_arrows + 1):
		var ang := deg_to_rad(26.0 * float(d_tier))
		shots_spec.append({"dir": dir.rotated(ang), "offset": Vector2.ZERO})
		shots_spec.append({"dir": dir.rotated(-ang), "offset": Vector2.ZERO})

	if _extra_projectiles > 0:
		var spread := deg_to_rad(maxf(12.0, _spread_deg))
		for i in range(1, _extra_projectiles + 1):
			var step := float((i + 1) / 2) * (spread / float(maxi(1, _extra_projectiles)))
			var offset_ang := step if i % 2 == 1 else -step
			shots_spec.append({"dir": dir.rotated(offset_ang), "offset": Vector2.ZERO})

	var first_dmg := 0.0
	for i in range(shots_spec.size()):
		var spec: Dictionary = shots_spec[i]
		var sdir: Vector2 = spec["dir"]
		var soff: Vector2 = spec["offset"]
		var dmg := _roll_damage()
		if i == 0:
			first_dmg = dmg
		projectiles.append({
			"pos": player_pos + soff,
			"vel": sdir * _proj_speed,
			"damage": dmg,
			"life": _proj_life,
			"target": enemy_id,
			"pierce": _pierce,
			"ricochet": _ricochet,
			"hit": [],
		})
	_cooldown = _cooldown_base
	projectile_fired.emit(player_pos, dir, enemy_id)
	return {"ok": true, "damage": first_dmg, "direction": dir, "target": enemy_id, "shots": shots_spec.size()}


func _roll_damage() -> float:
	var dmg := _base_atk * _proj_damage_ratio
	if _rng.randf() < _crit_rate:
		dmg *= _crit_mult
	return dmg


func get_nearest_enemy() -> Dictionary:
	var best: Dictionary = {}
	var best_d := lock_range
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var d: float = player_pos.distance_to(e.get("pos", Vector2.ZERO))
		if d <= best_d:
			best_d = d
			best = e
	return best


func _enemy_by_id(enemy_id: String) -> Dictionary:
	for e: Dictionary in enemies:
		if str(e.get("id", "")) == enemy_id and float(e.get("hp", 0.0)) > 0.0:
			return e
	return {}


func _find_nearest_other_enemy(from_pos: Vector2, exclude: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 520.0
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		if exclude.has(str(e.get("id", ""))):
			continue
		var d := from_pos.distance_to(e.get("pos", Vector2.ZERO))
		if d < best_d:
			best_d = d
			best = e
	return best


func _tick_projectiles(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for pr: Dictionary in projectiles:
		pr["life"] = float(pr.get("life", 0.0)) - delta
		if float(pr["life"]) <= 0.0:
			continue
		var pos: Vector2 = pr.get("pos", Vector2.ZERO) + (pr.get("vel", Vector2.ZERO) as Vector2) * delta
		pr["pos"] = pos
		if not arena.grow(40.0).has_point(pos):
			continue
		var hit := _find_hit(pos, pr.get("hit", []))
		if not hit.is_empty():
			_apply_damage(hit, float(pr.get("damage", 1.0)))
			var hit_ids: Array = pr.get("hit", [])
			hit_ids.append(str(hit.get("id", "")))
			pr["hit"] = hit_ids
			if int(pr.get("ricochet", 0)) > 0:
				var nxt := _find_nearest_other_enemy(pos, hit_ids)
				if not nxt.is_empty():
					pr["ricochet"] = int(pr["ricochet"]) - 1
					var ndir := ((nxt.get("pos", Vector2.ZERO) as Vector2) - pos).normalized()
					if ndir != Vector2.ZERO:
						pr["vel"] = ndir * _proj_speed
						pr["life"] = maxf(float(pr["life"]), 0.9)
						keep.append(pr)
						continue
			if int(pr.get("pierce", 0)) > 0:
				pr["pierce"] = int(pr["pierce"]) - 1
				keep.append(pr)
				continue
			continue
		keep.append(pr)
	projectiles = keep


func _find_hit(pos: Vector2, exclude: Array = []) -> Dictionary:
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		if exclude.has(str(e.get("id", ""))):
			continue
		var erad := float(e.get("radius", _enemy_radius))
		if pos.distance_to(e.get("pos", Vector2.ZERO)) <= _proj_radius + erad:
			return e
	return {}


func _apply_damage(enemy: Dictionary, damage: float) -> void:
	var hp := maxf(0.0, float(enemy.get("hp", 0.0)) - damage)
	enemy["hp"] = hp
	enemy_damaged.emit(str(enemy.get("id", "")), damage, hp)
	if hp <= 0.0:
		if bool(enemy.get("is_boss", false)):
			last_boss_death_pos = enemy.get("pos", arena.get_center())
		if _lifesteal > 0.0:
			heal_player_ratio(_lifesteal)
		enemy_killed.emit(str(enemy.get("id", "")))
		if _alive_count() == 0:
			field_cleared.emit()


func _alive_count() -> int:
	var n := 0
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) > 0.0:
			n += 1
	return n


func get_alive_count() -> int:
	return _alive_count()


func is_cleared() -> bool:
	return _alive_count() == 0


func simulate_sweep(runs: int = 5) -> Dictionary:
	var battle := get_node_or_null("/root/BattleSystem")
	if battle == null or not battle.has_method("grind_stage"):
		return {"ok": false, "reason": "BattleSystem 未就緒", "runs": 0, "wins": 0}
	return battle.call("grind_stage", stage_id, runs) as Dictionary


func _draw() -> void:
	if arena.size.x <= 0.0:
		return
	draw_rect(arena, Color("#12222f"), true)
	draw_rect(arena, Color("#1b3446"), false, 2.0)
	var target := get_nearest_enemy()
	if not target.is_empty() and not is_moving():
		draw_dashed_line(player_pos, target.get("pos", Vector2.ZERO), Color("#ffd166"), 3.0, 12.0)
	for pr: Dictionary in projectiles:
		draw_circle(pr.get("pos", Vector2.ZERO), _proj_radius, Color("#ffe08a"))
	for e: Dictionary in enemies:
		var hp := float(e.get("hp", 0.0))
		var erad := float(e.get("radius", _enemy_radius))
		var is_boss := bool(e.get("is_boss", false))
		var base_col := Color("#f59e0b") if is_boss else Color("#7fd18d")
		var col := base_col if hp > 0.0 else Color("#42566b")
		draw_circle(e.get("pos", Vector2.ZERO), erad, col)
		if hp > 0.0 and float(e.get("max_hp", 1.0)) > 0.0:
			var ratio := clampf(hp / float(e["max_hp"]), 0.0, 1.0)
			var bar := Rect2((e.get("pos", Vector2.ZERO) as Vector2) + Vector2(-erad, -erad - 22.0),
				Vector2(erad * 2.0, 10.0))
			draw_rect(bar, Color("#0b1620"), true)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#ef4444"), true)
	var p_col := Color("#fca5a5") if _invuln_timer > 0.0 else Color("#6ee7b7")
	draw_circle(player_pos, player_radius, p_col)
	if is_moving():
		draw_circle(player_pos, joystick_radius, Color(1, 1, 1, 0.10))
		draw_circle(player_pos + _joystick * joystick_radius, 44.0, Color(1, 1, 1, 0.35))
	_draw_portal()
	_draw_chest()


func _draw_portal() -> void:
	if not _portal_active:
		return
	var c := portal_center()
	var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
	# 外圈光暈
	draw_circle(c, PORTAL_RADIUS * 1.16, Color(0.42, 0.72, 1.0, 0.10 + 0.08 * pulse))
	draw_circle(c, PORTAL_RADIUS, Color(0.16, 0.30, 0.52, 0.55))
	# 圓環蓄力進度：以順時針扇段畫出。
	var ratio := get_portal_progress()
	if ratio > 0.001:
		var points := PackedVector2Array()
		var steps := maxi(6, int(48.0 * ratio))
		points.append(c)
		for i in range(steps + 1):
			var ang := -PI * 0.5 + TAU * ratio * (float(i) / float(steps))
			points.append(c + Vector2(cos(ang), sin(ang)) * PORTAL_RADIUS)
		if points.size() >= 3:
			draw_colored_polygon(points, Color(0.46, 0.94, 0.78, 0.62))
	draw_arc(c, PORTAL_RADIUS, 0.0, TAU, 64, Color(0.55, 0.85, 1.0, 0.95), 6.0, true)
	draw_arc(c, PORTAL_RADIUS * 0.86, 0.0, TAU, 64, Color(0.42, 0.72, 1.0, 0.45), 3.0, true)


func _draw_chest() -> void:
	if _chest_flash <= 0.0 and not _chest_active:
		return
	var c := _chest_pos
	var size := Vector2(96.0, 72.0)
	if _chest_flash > 0.0:
		# 開箱光效：一圈擴散光環。
		var t := 1.0 - (_chest_flash / 0.6)
		for i in range(3):
			var r := 60.0 + 150.0 * t + float(i) * 40.0
			draw_arc(c, r, 0.0, TAU, 48, Color(1.0, 0.85, 0.35, 0.55 * (1.0 - t)), 8.0, true)
		draw_circle(c, 40.0 + 60.0 * t, Color(1.0, 0.92, 0.55, 0.35 * (1.0 - t)))
		return
	var pulse2 := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.008)
	draw_circle(c, 86.0, Color(1.0, 0.82, 0.28, 0.16 + 0.12 * pulse2))
	var rect := Rect2(c - size * 0.5, size)
	draw_rect(rect, Color("#8a5a1e"), true)
	draw_rect(rect, Color("#ffd166"), false, 4.0)
	draw_rect(Rect2(rect.position, Vector2(size.x, size.y * 0.34)), Color("#a8702a"), true)
	draw_rect(Rect2(rect.position + Vector2(size.x * 0.44, size.y * 0.30), Vector2(size.x * 0.12, size.y * 0.28)),
		Color("#ffd166"), true)


func _dict(source: Dictionary, key: String) -> Dictionary:
	var v: Variant = source.get(key, {})
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v as Dictionary
