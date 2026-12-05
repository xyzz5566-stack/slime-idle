extends Node2D

## ============================================================================
## BattleField.gd — 任務 6-1：類弓箭傳說即時戰鬥場地（單指拖曳移動）
##
## 只做「場地層」：玩家位置、虛擬搖桿輸入、自動鎖敵、投射物飛行與命中。
## 真正的傷害來源仍走 BattleSystem.get_combat_stats()（吃局外養成＋局內技能），
## 這裡不重算戰力，也不寫任何存檔。
##
## 操作模型（弓箭傳說式）：
##   - 單指按住拖曳 → 虛擬搖桿方向移動，放開即停。
##   - 停止移動時自動鎖定「最近的敵人」並發射投射物。
##   - 相容兩種既有流程：
##       set_auto_battle(true)  → 自動戰鬥（不需手動，持續自動射擊）
##       set_sweep_mode(true)   → 掃蕩（不進場地，模擬批次結算，見 simulate_sweep）
## ============================================================================

signal projectile_fired(from: Vector2, direction: Vector2, target_id: String)
signal enemy_damaged(enemy_id: String, damage: float, remaining: float)
signal enemy_killed(enemy_id: String)
signal field_cleared

## 沒有 data/battle_field.json 時的明顯預設值（不是平衡數值來源）。
const FALLBACK_ARENA := Rect2(72.0, 520.0, 936.0, 1040.0)
const FALLBACK_PLAYER_SPEED := 260.0
const FALLBACK_PLAYER_RADIUS := 46.0
const FALLBACK_ENEMY_RADIUS := 60.0
const FALLBACK_PROJECTILE_SPEED := 760.0
const FALLBACK_PROJECTILE_RADIUS := 18.0
const FALLBACK_COOLDOWN := 0.45
const FALLBACK_LIFE := 2.5
const FALLBACK_MAX_ALIVE := 24

var stage_id: String = ""
var arena: Rect2 = FALLBACK_ARENA
var player_pos: Vector2 = Vector2.ZERO
var player_radius: float = FALLBACK_PLAYER_RADIUS
var move_speed: float = FALLBACK_PLAYER_SPEED
var joystick_radius: float = 150.0
var lock_range: float = 900.0

var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []

var _joystick: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _auto_battle: bool = false
var _sweep_mode: bool = false
var _cooldown: float = 0.0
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
## 任務 6-2：局內三選一技能的實際效果（多重射擊／攻速／穿透／暴擊）。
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


# ---------------------------------------------------------------------------
# 設定／輸入
# ---------------------------------------------------------------------------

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


## 載入指定關卡的敵人與玩家戰力，重置場地。
func setup(new_stage_id: String, options: Dictionary = {}) -> void:
	stage_id = new_stage_id
	_load_config()
	_refresh_combat_stats()
	enemies.clear()
	projectiles.clear()
	_joystick = Vector2.ZERO
	_dragging = false
	_cooldown = 0.0
	player_pos = _clamp_player(arena.get_center())

	var battle := get_node_or_null("/root/BattleSystem")
	var stage_sys := get_node_or_null("/root/StageSystem")
	if battle != null and stage_sys != null and not new_stage_id.is_empty():
		var stage: Dictionary = stage_sys.call("get_stage_by_id", new_stage_id) as Dictionary
		if not stage.is_empty():
			var built: Array = battle.call("build_enemies", stage) as Array
			var slot := 0
			for raw: Variant in built:
				if typeof(raw) != TYPE_DICTIONARY:
					continue
				var d: Dictionary = raw
				var hp := maxf(1.0, float(d.get("max_hp", 1.0)))
				enemies.append({
					"id": str(d.get("id", "enemy")),
					"name": str(d.get("name", "敵人")),
					"max_hp": hp,
					"hp": hp,
					"attack": float(d.get("attack", 0.0)),
					"interval": float(d.get("interval", 2.0)),
					"pos": _spawn_pos(slot),
				})
				slot += 1
	if enemies.is_empty():
		# options 可以直接餵假敵人（測試／木樁用），不依賴關卡表。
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
					"interval": float(g.get("interval", 2.0)),
					"pos": _spawn_pos(slot2),
				})
				slot2 += 1
	if bool(options.get("auto_battle", false)):
		_auto_battle = true
	queue_redraw()


func _refresh_combat_stats() -> void:
	var battle := get_node_or_null("/root/BattleSystem")
	if battle == null or not battle.has_method("get_combat_stats"):
		return
	var stats: Dictionary = battle.call("get_combat_stats") as Dictionary
	_base_atk = maxf(1.0, float(stats.get("atk", 1.0)))
	_crit_rate = clampf(float(stats.get("crit_rate", 0.0)) + _skill_crit_rate, 0.0, 1.0)
	_crit_mult = maxf(1.0, float(stats.get("crit_dmg", 2.0)) + _skill_crit_dmg)
	var speed := maxf(0.01, float(stats.get("atk_speed", 1.0)))
	_cooldown_base = maxf(0.05, _config_cooldown / speed * _skill_cooldown_mult)
	var ms := float(stats.get("move_speed", 0.0))
	if ms > 0.0:
		move_speed = ms


## 任務 6-2：套用局內技能（RunSkillPool.get_modifiers() 的回傳）。
## 可重複呼叫：每次三選一之後重新套一次，數值是「取最新」不是累加，
## 因為 RunSkillPool 已經把等級加總好了。
func apply_run_skills(mods: Dictionary) -> void:
	_extra_projectiles = maxi(0, int(mods.get("extra_projectiles", 0)))
	_spread_deg = maxf(0.0, float(mods.get("spread_deg", 0.0)))
	_pierce = maxi(0, int(mods.get("pierce", 0)))
	_skill_crit_rate = maxf(0.0, float(mods.get("crit_rate", 0.0)))
	_skill_crit_dmg = maxf(0.0, float(mods.get("crit_dmg_percent", 0.0)))
	_skill_cooldown_mult = 1.0 / (1.0 + maxf(0.0, float(mods.get("atk_speed_percent", 0.0))))
	_refresh_combat_stats()


func get_extra_projectiles() -> int:
	return _extra_projectiles


func get_pierce() -> int:
	return _pierce


func _spawn_pos(slot: int) -> Vector2:
	# 敵人平均排在場地右半，避免全部疊在同一個點。
	var rows := 4
	var col := slot / rows
	var row := slot % rows
	var x := arena.position.x + arena.size.x * (0.62 + 0.09 * float(col % 4))
	var y := arena.position.y + arena.size.y * (0.22 + 0.19 * float(row))
	return Vector2(minf(x, arena.end.x - _enemy_radius), minf(y, arena.end.y - _enemy_radius))


## 單指拖曳：傳入「搖桿中心 → 手指」的位移向量（像素），自動夾到半徑內。
func set_joystick(offset: Vector2) -> void:
	if offset.length() <= 1.0:
		release_joystick()
		return
	_dragging = true
	_joystick = (offset / maxf(1.0, joystick_radius)).limit_length(1.0)


## 放開手指：停止移動，並立刻嘗試自動鎖敵射擊。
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


## 掃蕩模式：不進場地打，沿用 BattleSystem.grind_stage 的批次結算。
func set_sweep_mode(enabled: bool) -> void:
	_sweep_mode = enabled
	if enabled:
		_auto_battle = true
		release_joystick()


func is_sweep_mode() -> bool:
	return _sweep_mode


# ---------------------------------------------------------------------------
# 每幀推進
# ---------------------------------------------------------------------------

func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	_move_player(delta)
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


func _tick_cooldown(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	# 弓箭傳說規則：站定（放開搖桿）才自動射；自動戰鬥特權則持續射。
	if _sweep_mode:
		return
	if is_moving() and not _auto_battle:
		return
	if _cooldown > 0.0:
		return
	fire_at_nearest()


## 鎖定最近敵人並發射；找不到目標回空字典。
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
	# 多重射擊：主箭＋額外箭扇形散開（角度以度數計，正負對稱）。
	var shots := 1 + _extra_projectiles
	var angles: Array[float] = [0.0]
	if shots > 1:
		var spread := deg_to_rad(_spread_deg)
		for i in range(1, shots):
			var offset := spread * 0.5 if i % 2 == 1 else -spread * 0.5
			var step := float((i + 1) / 2) * (spread / float(maxi(1, shots - 1)))
			offset = step if i % 2 == 1 else -step
			angles.append(offset)
	var first_dmg := 0.0
	var dirs: Array[Vector2] = []
	for ang: float in angles:
		var d := dir.rotated(ang)
		var dmg := _roll_damage()
		if dirs.is_empty():
			first_dmg = dmg
		dirs.append(d)
		projectiles.append({
			"pos": player_pos,
			"vel": d * _proj_speed,
			"damage": dmg,
			"life": _proj_life,
			"target": enemy_id,
			"pierce": _pierce,
			"hit": [],
		})
	_cooldown = _cooldown_base
	projectile_fired.emit(player_pos, dir, enemy_id)
	return {"ok": true, "damage": first_dmg, "direction": dir, "target": enemy_id, "shots": dirs.size()}


func _roll_damage() -> float:
	var dmg := _base_atk * _proj_damage_ratio
	if _rng.randf() < _crit_rate:
		dmg *= _crit_mult
	return dmg


## 最近的存活敵人（超出 lock_range 視為沒有目標）。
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


func _tick_projectiles(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for pr: Dictionary in projectiles:
		pr["life"] = float(pr.get("life", 0.0)) - delta
		if float(pr["life"]) <= 0.0:
			continue
		pr["pos"] = pr.get("pos", Vector2.ZERO) + (pr.get("vel", Vector2.ZERO) as Vector2) * delta
		var hit := _find_hit(pr.get("pos", Vector2.ZERO), pr.get("hit", []))
		if not hit.is_empty():
			_apply_damage(hit, float(pr.get("damage", 1.0)))
			var hit_ids: Array = pr.get("hit", [])
			hit_ids.append(str(hit.get("id", "")))
			pr["hit"] = hit_ids
			# 穿透：還有剩餘貫穿數就繼續飛，否則消失。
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
		var reach := _proj_radius + _enemy_radius
		if pos.distance_to(e.get("pos", Vector2.ZERO)) <= reach:
			return e
	return {}


func _apply_damage(enemy: Dictionary, damage: float) -> void:
	var hp := maxf(0.0, float(enemy.get("hp", 0.0)) - damage)
	enemy["hp"] = hp
	enemy_damaged.emit(str(enemy.get("id", "")), damage, hp)
	if hp <= 0.0:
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


## 掃蕩／自動戰鬥相容入口：直接回傳 BattleSystem.grind_stage 的結果。
## 不改變任何掃蕩數值，只是讓戰鬥頁有一條統一的呼叫路徑。
func simulate_sweep(runs: int = 5) -> Dictionary:
	var battle := get_node_or_null("/root/BattleSystem")
	if battle == null or not battle.has_method("grind_stage"):
		return {"ok": false, "reason": "BattleSystem 未就緒", "runs": 0, "wins": 0}
	return battle.call("grind_stage", stage_id, runs) as Dictionary


# ---------------------------------------------------------------------------
# 繪製（虛擬搖桿＋自動瞄準指示）
# ---------------------------------------------------------------------------

func _draw() -> void:
	if arena.size.x <= 0.0:
		return
	draw_rect(arena, Color("#12222f"), true)
	draw_rect(arena, Color("#1b3446"), false, 2.0)
	# 自動瞄準線：站定鎖敵時才畫，避免移動中畫面閃爍。
	var target := get_nearest_enemy()
	if not target.is_empty() and not is_moving():
		draw_dashed_line(player_pos, target.get("pos", Vector2.ZERO), Color("#ffd166"), 3.0, 12.0)
	for pr: Dictionary in projectiles:
		draw_circle(pr.get("pos", Vector2.ZERO), _proj_radius, Color("#ffe08a"))
	for e: Dictionary in enemies:
		var hp := float(e.get("hp", 0.0))
		var col := Color("#7fd18d") if hp > 0.0 else Color("#42566b")
		draw_circle(e.get("pos", Vector2.ZERO), _enemy_radius, col)
		if hp > 0.0 and float(e.get("max_hp", 1.0)) > 0.0:
			var ratio := clampf(hp / float(e["max_hp"]), 0.0, 1.0)
			var bar := Rect2((e.get("pos", Vector2.ZERO) as Vector2) + Vector2(-_enemy_radius, -_enemy_radius - 22.0),
				Vector2(_enemy_radius * 2.0, 10.0))
			draw_rect(bar, Color("#0b1620"), true)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#ef4444"), true)
	draw_circle(player_pos, player_radius, Color("#6ee7b7"))
	if is_moving():
		draw_circle(player_pos, joystick_radius, Color(1, 1, 1, 0.10))
		draw_circle(player_pos + _joystick * joystick_radius, 44.0, Color(1, 1, 1, 0.35))


func _dict(source: Dictionary, key: String) -> Dictionary:
	var v: Variant = source.get(key, {})
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v as Dictionary
