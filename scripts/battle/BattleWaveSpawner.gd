extends RefCounted
## BattleWaveSpawner — 各波次敵人生成座標、小怪／首領數值套用與波次清空狀態判定。

var field: Variant = null

## 是否有敵人的追蹤游標（給 _draw 判斷用，純查詢）。
var cursor_pos: Vector2 = Vector2.ZERO

## 治癒薩滿施法間隔與治療比例。
const SHAMAN_INTERVAL: float = 2.5
const SHAMAN_HEAL_RATIO: float = 0.12

## 首領機制：紅圈蓄力重錘（第 5、15、25… 關）。
const SLAM_INTERVAL: float = 6.0
const SLAM_CAST: float = 1.5
const SLAM_RADIUS: float = 140.0
## 首領機制：紅色長條衝鋒（第 10、20、30… 關與深淵）。
const DASH_INTERVAL: float = 7.0
const DASH_CAST: float = 1.2
const DASH_SPEED: float = 980.0
const DASH_RECOVER: float = 1.5

## 機制計時狀態（由 build_wave 重置）。
var _slam_timer: float = SLAM_INTERVAL
var _slam_pending: Dictionary = {}
var _dash_timer: float = DASH_INTERVAL
var _dash_pending: Dictionary = {}
var _dash_active: Dictionary = {}
var _dash_recover: float = 0.0


func _init(owner_field: Variant) -> void:
	field = owner_field


## 生成座標：沿用原本的 4 列、3 欄分布。
func spawn_pos(slot: int) -> Vector2:
	var arena: Rect2 = field.arena
	var enemy_radius: float = field._enemy_radius
	var rows: int = 4
	var col: int = slot / rows
	var row: int = slot % rows
	var x: float = arena.position.x + arena.size.x * (0.68 + 0.08 * float(col % 3))
	var y: float = arena.position.y + arena.size.y * (0.20 + 0.20 * float(row))
	return Vector2(minf(x, arena.end.x - enemy_radius), minf(y, arena.end.y - enemy_radius))


## 產生整波敵人，回傳 Array[Dictionary]。不動 field 狀態，只計算。
func build_wave(options: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var arena: Rect2 = field.arena
	var enemy_radius: float = field._enemy_radius
	var stage_id: String = field.stage_id
	var wave: int = maxi(1, int(options.get("wave", 1)))
	var is_boss: bool = bool(options.get("is_boss", false))
	var wave_mult: float = 1.0 + float(wave - 1) * 0.16

	var battle: Node = field.get_node_or_null("/root/BattleSystem")
	var stage_sys: Node = field.get_node_or_null("/root/StageSystem")
	if battle != null and stage_sys != null and not stage_id.is_empty():
		var stage: Dictionary = stage_sys.call("get_stage_by_id", stage_id) as Dictionary
		if not stage.is_empty():
			var built: Array = battle.call("build_enemies", stage) as Array
			if not built.is_empty():
				if is_boss:
					var base_d: Dictionary = built[built.size() - 1] as Dictionary
					var boss_hp: float = maxf(10.0, float(base_d.get("max_hp", 10.0)) * wave_mult * 3.4)
					var boss_atk: float = maxf(1.0, float(base_d.get("attack", 2.0)) * wave_mult * 1.45)
					out.append({
						"id": str(base_d.get("id", "boss")) + "_boss",
						"name": "首領 · " + str(base_d.get("name", "頭目")),
						"max_hp": boss_hp,
						"hp": boss_hp,
						"attack": boss_atk,
						"speed": 92.0,
						"radius": enemy_radius * 1.45,
						"is_boss": true,
						"pos": Vector2(arena.position.x + arena.size.x * 0.78, arena.get_center().y),
					})
				else:
					var count: int = clampi(2 + (wave / 2), 2, 5)
					for slot in range(count):
						var raw_d: Dictionary = built[slot % built.size()] as Dictionary
						var hp: float = maxf(1.0, float(raw_d.get("max_hp", 1.0)) * wave_mult * 0.65)
						var atk: float = maxf(1.0, float(raw_d.get("attack", 1.0)) * wave_mult * 0.75)
						out.append({
							"id": "%s_w%d_%d" % [str(raw_d.get("id", "enemy")), wave, slot],
							"name": str(raw_d.get("name", "敵人")),
							"max_hp": hp,
							"hp": hp,
							"attack": atk,
							"speed": 75.0 + float(wave) * 5.0,
							"radius": enemy_radius,
							"is_boss": false,
							"pos": spawn_pos(slot),
						})
	if out.is_empty():
		var given: Variant = options.get("enemies", [])
		if typeof(given) == TYPE_ARRAY:
			var slot2: int = 0
			for raw2: Variant in (given as Array):
				if typeof(raw2) != TYPE_DICTIONARY:
					continue
				var g: Dictionary = raw2
				var hp2: float = maxf(1.0, float(g.get("max_hp", g.get("hp", 1.0))))
				out.append({
					"id": str(g.get("id", "dummy_%d" % slot2)),
					"name": str(g.get("name", "假人")),
					"max_hp": hp2,
					"hp": hp2,
					"attack": float(g.get("attack", 0.0)),
					"speed": 70.0,
					"radius": enemy_radius,
					"is_boss": false,
					"pos": spawn_pos(slot2),
				})
				slot2 += 1

	# 第 3 小關菁英考驗：額外生成 1 隻治癒薩滿（血量較低、持續施法）。
	if wave == 3 and not is_boss:
		out.append(_make_shaman(wave))
	reset_mechanics()
	return out


## 治癒薩滿：血量偏低、攻擊低，替最重傷友軍回血。
func _make_shaman(wave: int) -> Dictionary:
	var arena: Rect2 = field.arena
	var enemy_radius: float = field._enemy_radius
	var hp: float = maxf(8.0, float(field.player_max_hp) * 0.18 + float(wave) * 4.0)
	return {
		"id": "healer_shaman_w%d" % wave,
		"name": "治癒薩滿",
		"max_hp": hp,
		"hp": hp,
		"attack": 3.0,
		"speed": 42.0,
		"radius": enemy_radius * 0.9,
		"is_boss": false,
		"role": "healer",
		"heal_interval": SHAMAN_INTERVAL,
		"heal_ratio": SHAMAN_HEAL_RATIO,
		"cast_timer": SHAMAN_INTERVAL,
		"pos": Vector2(arena.position.x + arena.size.x * 0.86, arena.position.y + arena.size.y * 0.30),
	}


## 波次清空狀態判定。
func alive_count(enemies: Array[Dictionary]) -> int:
	var n: int = 0
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) > 0.0:
			n += 1
	return n


func is_cleared(enemies: Array[Dictionary]) -> bool:
	return alive_count(enemies) == 0


# ----------------------------------------------------------------------------
# 首領／菁英機制（Wave 3 治癒薩滿、尾數 5 紅圈重錘、10 倍數衝鋒）
# ----------------------------------------------------------------------------

func reset_mechanics() -> void:
	_slam_timer = SLAM_INTERVAL
	_slam_pending = {}
	_dash_timer = DASH_INTERVAL
	_dash_pending = {}
	_dash_active = {}
	_dash_recover = 0.0


## 從 stage_id 解析關卡序號（stage_05_ruins → 5）；深淵測試關視為 10 級首領。
func stage_level() -> int:
	var sid: String = str(field.stage_id)
	if sid.contains("abyss"):
		return 10
	var digits: String = ""
	for i in range(sid.length()):
		var ch: String = sid.substr(i, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	return int(digits) if not digits.is_empty() else 0


func _boss_enemy(enemies: Array[Dictionary]) -> Dictionary:
	for e: Dictionary in enemies:
		if bool(e.get("is_boss", false)) and float(e.get("hp", 0.0)) > 0.0:
			return e
	return {}


func _hit_player(amount: float) -> void:
	var dmg: float = maxf(1.0, amount * (1.0 - float(field._dmg_red)))
	field.player_hp = maxf(0.0, float(field.player_hp) - dmg)
	field._invuln_timer = maxf(float(field._invuln_timer), 0.35)
	if float(field.player_hp) <= 0.0:
		field.emit_signal("player_died")


## 每幀由 BattleField.tick 呼叫：處理薩滿治療、首領預警與引爆。
func tick_mechanics(delta: float, enemies: Array[Dictionary]) -> void:
	if bool(field._sweep_mode):
		return
	_tick_healers(delta, enemies)
	var boss: Dictionary = _boss_enemy(enemies)
	if boss.is_empty():
		_slam_pending = {}
		_dash_pending = {}
		_dash_active = {}
		return
	_tick_slam(delta, boss)
	_tick_dash(delta, boss)


func _tick_healers(delta: float, enemies: Array[Dictionary]) -> void:
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) <= 0.0 or str(e.get("role", "")) != "healer":
			continue
		e["cast_timer"] = float(e.get("cast_timer", SHAMAN_INTERVAL)) - delta
		if float(e["cast_timer"]) > 0.0:
			continue
		e["cast_timer"] = float(e.get("heal_interval", SHAMAN_INTERVAL))
		var target: Dictionary = {}
		var worst: float = 1.0
		for ally: Dictionary in enemies:
			if float(ally.get("hp", 0.0)) <= 0.0 or str(ally.get("id", "")) == str(e.get("id", "")):
				continue
			var ratio: float = float(ally.get("hp", 0.0)) / maxf(1.0, float(ally.get("max_hp", 1.0)))
			if ratio < worst:
				worst = ratio
				target = ally
		if target.is_empty():
			continue
		var amount: float = float(target.get("max_hp", 1.0)) * float(e.get("heal_ratio", SHAMAN_HEAL_RATIO))
		target["hp"] = minf(float(target.get("max_hp", 1.0)), float(target.get("hp", 0.0)) + amount)
		var vfx: Variant = field._vfx
		if vfx != null:
			vfx.call("add_heal_link", e.get("pos", Vector2.ZERO), target.get("pos", Vector2.ZERO))


func _tick_slam(delta: float, boss: Dictionary) -> void:
	var level: int = stage_level()
	if level <= 0 or level % 10 != 5:
		return
	if not _slam_pending.is_empty():
		_slam_pending["life"] = float(_slam_pending.get("life", 0.0)) - delta
		if float(_slam_pending["life"]) > 0.0:
			return
		var center: Vector2 = _slam_pending.get("pos", Vector2.ZERO)
		var radius: float = float(_slam_pending.get("radius", SLAM_RADIUS))
		var vfx: Variant = field._vfx
		if vfx != null:
			vfx.call("add_burst", center, radius)
		if field.player_pos.distance_to(center) <= radius + float(field.player_radius):
			_hit_player(float(boss.get("attack", 1.0)) * 3.2 + float(field.player_max_hp) * 0.18)
		_slam_pending = {}
		return
	_slam_timer -= delta
	if _slam_timer > 0.0:
		return
	_slam_timer = SLAM_INTERVAL
	_slam_pending = {"pos": field._clamp_player(field.player_pos), "radius": SLAM_RADIUS, "life": SLAM_CAST}
	var v: Variant = field._vfx
	if v != null:
		v.call("add_slam_telegraph", field.player_pos, SLAM_RADIUS, SLAM_CAST)


func _tick_dash(delta: float, boss: Dictionary) -> void:
	var level: int = stage_level()
	if level <= 0 or level % 10 != 0:
		return
	if _dash_recover > 0.0:
		_dash_recover = maxf(0.0, _dash_recover - delta)
		boss["speed"] = boss.get("_dash_saved_speed", boss.get("speed", 75.0))
		return
	if not _dash_active.is_empty():
		var dir: Vector2 = _dash_active.get("dir", Vector2.RIGHT)
		var dist: float = DASH_SPEED * delta
		var raw: Vector2 = boss.get("pos", Vector2.ZERO) + dir * dist
		var bpos: Vector2 = Vector2(
			clampf(raw.x, field.arena.position.x + float(boss.get("radius", 60.0)),
				field.arena.end.x - float(boss.get("radius", 60.0))),
			clampf(raw.y, field.arena.position.y + float(boss.get("radius", 60.0)),
				field.arena.end.y - float(boss.get("radius", 60.0))))
		var hit_wall: bool = bpos != raw
		boss["pos"] = bpos
		_dash_active["life"] = float(_dash_active.get("life", 0.0)) - delta
		var normal := Vector2(-dir.y, dir.x)
		var lateral: float = absf((field.player_pos - bpos).dot(normal))
		var along: float = (field.player_pos - bpos).dot(dir)
		if lateral <= float(boss.get("radius", 60.0)) + float(field.player_radius) \
				and absf(along) <= float(boss.get("radius", 60.0)) + float(field.player_radius):
			_hit_player(float(boss.get("attack", 1.0)) * 3.0 + float(field.player_max_hp) * 0.15)
		if float(_dash_active["life"]) <= 0.0 or hit_wall:
			_dash_active = {}
			_dash_recover = DASH_RECOVER
			boss["speed"] = 0.0
		return
	if not _dash_pending.is_empty():
		_dash_pending["life"] = float(_dash_pending.get("life", 0.0)) - delta
		if float(_dash_pending["life"]) > 0.0:
			boss["speed"] = 0.0
			return
		var pdir: Vector2 = _dash_pending.get("dir", Vector2.RIGHT)
		_dash_active = {"dir": pdir, "life": 1.6}
		_dash_pending = {}
		boss["_dash_saved_speed"] = boss.get("speed", 75.0)
		boss["speed"] = 0.0
		return
	_dash_timer -= delta
	if _dash_timer > 0.0:
		return
	_dash_timer = DASH_INTERVAL
	var to_p: Vector2 = field.player_pos - boss.get("pos", Vector2.ZERO)
	var aim: Vector2 = to_p.normalized() if to_p.length() > 1.0 else Vector2.RIGHT
	_dash_pending = {"dir": aim, "life": DASH_CAST}
	if not boss.has("_dash_saved_speed"):
		boss["_dash_saved_speed"] = boss.get("speed", 75.0)
	boss["speed"] = 0.0
	var v2: Variant = field._vfx
	if v2 != null:
		v2.call("add_dash_telegraph", boss.get("pos", Vector2.ZERO), aim, 1600.0,
			float(boss.get("radius", 60.0)) * 3.0, DASH_CAST)
