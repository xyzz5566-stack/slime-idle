extends RefCounted
## BattleCombatHelper — 彈道發射、命中判定、傷害套用、敵人移動與接觸傷害。
## 純搬移原本 BattleField 的戰鬥邏輯，數值與判定完全不變。

var field: Variant = null


func _init(owner_field: Variant) -> void:
	field = owner_field


func tick_enemies(delta: float) -> void:
	if bool(field._sweep_mode):
		return
	var arena: Rect2 = field.arena
	var player_radius: float = field.player_radius
	var enemy_radius: float = field._enemy_radius
	for e: Dictionary in field.enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var epos: Vector2 = e.get("pos", Vector2.ZERO)
		var spd := float(e.get("speed", 75.0))
		var erad := float(e.get("radius", enemy_radius))
		var player_pos: Vector2 = field.player_pos
		var to_p := player_pos - epos
		var dist := to_p.length()
		if dist > 1.0:
			epos += to_p.normalized() * spd * delta
			epos.x = clampf(epos.x, arena.position.x + erad, arena.end.x - erad)
			epos.y = clampf(epos.y, arena.position.y + erad, arena.end.y - erad)
			e["pos"] = epos
		if dist <= player_radius + erad * 0.85 and float(field._invuln_timer) <= 0.0:
			var raw_atk := maxf(1.0, float(e.get("attack", 2.0)))
			var taken := maxf(1.0, raw_atk * (1.0 - float(field._dmg_red)))
			field.player_hp = maxf(0.0, float(field.player_hp) - taken)
			field._invuln_timer = 0.65
			if dist > 1.0:
				field.player_pos = field._clamp_player(player_pos + to_p.normalized() * 44.0)
			if float(field.player_hp) <= 0.0:
				field.emit_signal("player_died")
				return


func tick_cooldown(delta: float) -> void:
	field._cooldown = maxf(0.0, float(field._cooldown) - delta)
	if bool(field._sweep_mode):
		return
	if field.is_moving() and not bool(field._auto_battle):
		return
	if float(field._cooldown) > 0.0:
		return
	fire_at_nearest()


func fire_at_nearest() -> Dictionary:
	var target := get_nearest_enemy()
	if target.is_empty():
		return {}
	return fire_at(str(target.get("id", "")))


func fire_at(enemy_id: String) -> Dictionary:
	if float(field._cooldown) > 0.0 or field.projectiles.size() >= int(field._max_alive):
		return {}
	var enemy := enemy_by_id(enemy_id)
	if enemy.is_empty():
		return {}
	var player_pos: Vector2 = field.player_pos
	var target_pos: Vector2 = enemy.get("pos", Vector2.ZERO)
	var dir := (target_pos - player_pos).normalized()
	if dir == Vector2.ZERO:
		return {}

	var proj_speed: float = field._proj_speed
	var proj_life: float = field._proj_life
	var front_arrows: int = field._front_arrows
	var diagonal_arrows: int = field._diagonal_arrows
	var extra_projectiles: int = field._extra_projectiles
	var shots_spec: Array[Dictionary] = []
	var front_count := 1 + front_arrows
	var perp := Vector2(-dir.y, dir.x)
	for f_idx in range(front_count):
		var lat := (float(f_idx) - float(front_count - 1) * 0.5) * 24.0
		shots_spec.append({"dir": dir, "offset": perp * lat})

	for d_tier in range(1, diagonal_arrows + 1):
		var ang := deg_to_rad(26.0 * float(d_tier))
		shots_spec.append({"dir": dir.rotated(ang), "offset": Vector2.ZERO})
		shots_spec.append({"dir": dir.rotated(-ang), "offset": Vector2.ZERO})

	if extra_projectiles > 0:
		var spread := deg_to_rad(maxf(12.0, float(field._spread_deg)))
		for i in range(1, extra_projectiles + 1):
			var step := float((i + 1) / 2) * (spread / float(maxi(1, extra_projectiles)))
			var offset_ang := step if i % 2 == 1 else -step
			shots_spec.append({"dir": dir.rotated(offset_ang), "offset": Vector2.ZERO})

	var first_dmg := 0.0
	for i in range(shots_spec.size()):
		var spec: Dictionary = shots_spec[i]
		var sdir: Vector2 = spec["dir"]
		var soff: Vector2 = spec["offset"]
		var dmg := roll_damage()
		if i == 0:
			first_dmg = dmg
		field.projectiles.append({
			"pos": player_pos + soff,
			"vel": sdir * proj_speed,
			"damage": dmg,
			"life": proj_life,
			"target": enemy_id,
			"pierce": int(field._pierce),
			"ricochet": int(field._ricochet),
			"hit": [],
		})
	field._cooldown = float(field._cooldown_base)
	field.emit_signal("projectile_fired", player_pos, dir, enemy_id)
	return {"ok": true, "damage": first_dmg, "direction": dir, "target": enemy_id, "shots": shots_spec.size()}


func roll_damage() -> float:
	var dmg := float(field._base_atk) * float(field._proj_damage_ratio)
	if field._rng.randf() < float(field._crit_rate):
		dmg *= float(field._crit_mult)
	return dmg


func get_nearest_enemy() -> Dictionary:
	var best: Dictionary = {}
	var best_d := float(field.lock_range)
	var player_pos: Vector2 = field.player_pos
	for e: Dictionary in field.enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var d: float = player_pos.distance_to(e.get("pos", Vector2.ZERO))
		if d <= best_d:
			best_d = d
			best = e
	return best


func enemy_by_id(enemy_id: String) -> Dictionary:
	for e: Dictionary in field.enemies:
		if str(e.get("id", "")) == enemy_id and float(e.get("hp", 0.0)) > 0.0:
			return e
	return {}


func find_nearest_other_enemy(from_pos: Vector2, exclude: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 520.0
	for e: Dictionary in field.enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		if exclude.has(str(e.get("id", ""))):
			continue
		var d := from_pos.distance_to(e.get("pos", Vector2.ZERO))
		if d < best_d:
			best_d = d
			best = e
	return best


func tick_projectiles(delta: float) -> void:
	var arena: Rect2 = field.arena
	var proj_speed: float = field._proj_speed
	var keep: Array[Dictionary] = []
	for pr: Dictionary in field.projectiles:
		pr["life"] = float(pr.get("life", 0.0)) - delta
		if float(pr["life"]) <= 0.0:
			continue
		var pos: Vector2 = pr.get("pos", Vector2.ZERO) + (pr.get("vel", Vector2.ZERO) as Vector2) * delta
		pr["pos"] = pos
		if not arena.grow(40.0).has_point(pos):
			continue
		var hit := find_hit(pos, pr.get("hit", []))
		if not hit.is_empty():
			apply_damage(hit, float(pr.get("damage", 1.0)))
			var hit_ids: Array = pr.get("hit", [])
			hit_ids.append(str(hit.get("id", "")))
			pr["hit"] = hit_ids
			if int(pr.get("ricochet", 0)) > 0:
				var nxt := find_nearest_other_enemy(pos, hit_ids)
				if not nxt.is_empty():
					pr["ricochet"] = int(pr["ricochet"]) - 1
					var ndir := ((nxt.get("pos", Vector2.ZERO) as Vector2) - pos).normalized()
					if ndir != Vector2.ZERO:
						pr["vel"] = ndir * proj_speed
						pr["life"] = maxf(float(pr["life"]), 0.9)
						keep.append(pr)
						continue
			if int(pr.get("pierce", 0)) > 0:
				pr["pierce"] = int(pr["pierce"]) - 1
				keep.append(pr)
				continue
			continue
		keep.append(pr)
	field.projectiles = keep


func find_hit(pos: Vector2, exclude: Array = []) -> Dictionary:
	var enemy_radius: float = field._enemy_radius
	var proj_radius: float = field._proj_radius
	for e: Dictionary in field.enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		if exclude.has(str(e.get("id", ""))):
			continue
		var erad := float(e.get("radius", enemy_radius))
		if pos.distance_to(e.get("pos", Vector2.ZERO)) <= proj_radius + erad:
			return e
	return {}


func apply_damage(enemy: Dictionary, damage: float) -> void:
	var hp := maxf(0.0, float(enemy.get("hp", 0.0)) - damage)
	enemy["hp"] = hp
	field.emit_signal("enemy_damaged", str(enemy.get("id", "")), damage, hp)
	if field._vfx != null:
		field._vfx.on_enemy_damaged(str(enemy.get("id", "")), damage, enemy.get("pos", field.arena.get_center()))
	if hp <= 0.0:
		if bool(enemy.get("is_boss", false)):
			field.last_boss_death_pos = enemy.get("pos", field.arena.get_center())
		if float(field._lifesteal) > 0.0:
			field.heal_player_ratio(float(field._lifesteal))
		field.emit_signal("enemy_killed", str(enemy.get("id", "")))
		if field._waves.is_cleared(field.enemies):
			field.emit_signal("field_cleared")
