extends RefCounted
## BattleWaveSpawner — 各波次敵人生成座標、小怪／首領數值套用與波次清空狀態判定。

var field: Variant = null

## 是否有敵人的追蹤游標（給 _draw 判斷用，純查詢）。
var cursor_pos: Vector2 = Vector2.ZERO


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
	return out


## 波次清空狀態判定。
func alive_count(enemies: Array[Dictionary]) -> int:
	var n: int = 0
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) > 0.0:
			n += 1
	return n


func is_cleared(enemies: Array[Dictionary]) -> bool:
	return alive_count(enemies) == 0
