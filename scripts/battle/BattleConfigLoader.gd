extends RefCounted
## BattleConfigLoader — 讀取 res://data/battle_field.json，套用場地／玩家／彈道參數。

const FALLBACK_ARENA := Rect2(72.0, 520.0, 936.0, 1040.0)
const FALLBACK_PLAYER_SPEED := 260.0
const FALLBACK_PLAYER_RADIUS := 46.0
const FALLBACK_ENEMY_RADIUS := 60.0
const FALLBACK_PROJECTILE_SPEED := 760.0
const FALLBACK_PROJECTILE_RADIUS := 18.0
const FALLBACK_COOLDOWN := 0.45
const FALLBACK_LIFE := 2.5
const FALLBACK_MAX_ALIVE := 32

var field: Variant = null


func _init(owner_field: Variant) -> void:
	field = owner_field


func load_config() -> void:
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
		field.arena = Rect2(
			float(a.get("left", FALLBACK_ARENA.position.x)),
			float(a.get("top", FALLBACK_ARENA.position.y)),
			float(a.get("right", FALLBACK_ARENA.end.x)) - float(a.get("left", FALLBACK_ARENA.position.x)),
			float(a.get("bottom", FALLBACK_ARENA.end.y)) - float(a.get("top", FALLBACK_ARENA.position.y))
		)
	var p: Dictionary = _dict(cfg, "player")
	field.player_radius = float(p.get("radius", FALLBACK_PLAYER_RADIUS))
	field.move_speed = float(p.get("move_speed", FALLBACK_PLAYER_SPEED))
	field.joystick_radius = float(_dict(cfg, "joystick").get("radius", field.joystick_radius))
	field.lock_range = float(_dict(cfg, "auto_target").get("lock_range", field.lock_range))
	field._enemy_radius = float(_dict(cfg, "enemy").get("radius", FALLBACK_ENEMY_RADIUS))

	var pr: Dictionary = _dict(cfg, "projectile")
	field._proj_speed = float(pr.get("speed", FALLBACK_PROJECTILE_SPEED))
	field._proj_radius = float(pr.get("radius", FALLBACK_PROJECTILE_RADIUS))
	field._proj_life = float(pr.get("life", FALLBACK_LIFE))
	field._proj_damage_ratio = float(pr.get("damage_ratio", 1.0))
	field._max_alive = maxi(1, int(pr.get("max_alive", FALLBACK_MAX_ALIVE)))
	field._config_cooldown = maxf(0.05, float(pr.get("cooldown", FALLBACK_COOLDOWN)))
	field._cooldown_base = float(field._config_cooldown)

	var ab: Dictionary = _dict(cfg, "auto_battle")
	if bool(ab.get("enabled_by_default", false)):
		field._auto_battle = true


func _dict(source: Dictionary, key: String) -> Dictionary:
	var v: Variant = source.get(key, {})
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v as Dictionary
