extends RefCounted
class_name ManualRunManager

const RUN_SKILLS_PATH := "res://data/run_skills.json"
const MAX_WAVES := 7
const DRAFT_CARD_COUNT := 3

var current_wave: int = 0
var max_waves: int = MAX_WAVES
var acquired_skills: Dictionary = {}
var skill_pool: Array = []
var rarity_weights: Dictionary = {}


func _init() -> void:
	_load_skill_pool()


func _load_skill_pool() -> void:
	skill_pool = []
	rarity_weights = {"N": 1.0, "R": 0.55, "SR": 0.25}
	if not FileAccess.file_exists(RUN_SKILLS_PATH):
		push_error("ManualRunManager: 找不到 %s" % RUN_SKILLS_PATH)
		return
	var file := FileAccess.open(RUN_SKILLS_PATH, FileAccess.READ)
	if file == null:
		push_error("ManualRunManager: 無法開啟 %s" % RUN_SKILLS_PATH)
		return
	var raw := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ManualRunManager: 技能表 JSON 格式錯誤")
		return
	var data: Dictionary = parsed
	var pool_value: Variant = data.get("skills", [])
	if typeof(pool_value) == TYPE_ARRAY:
		skill_pool = pool_value
	var weights_value: Variant = data.get("rarity_weights", {})
	if typeof(weights_value) == TYPE_DICTIONARY:
		rarity_weights = weights_value


# --- 單局流程 -------------------------------------------------------------

func start_run() -> void:
	current_wave = 1
	acquired_skills.clear()


func advance_wave() -> void:
	current_wave += 1


func is_boss_wave() -> bool:
	return current_wave == max_waves


func is_run_complete() -> bool:
	return current_wave > max_waves


# --- 技能抽取與套用 -------------------------------------------------------

func get_skill_stack(card_id: String) -> int:
	return int(acquired_skills.get(card_id, 0))


func _find_card(card_id: String) -> Dictionary:
	for card_value in skill_pool:
		if typeof(card_value) != TYPE_DICTIONARY:
			continue
		var card: Dictionary = card_value
		if str(card.get("id", "")) == card_id:
			return card
	return {}


func roll_three_cards() -> Array:
	var candidates: Array = []
	for card_value in skill_pool:
		if typeof(card_value) != TYPE_DICTIONARY:
			continue
		var card: Dictionary = card_value
		var card_id := str(card.get("id", ""))
		if card_id.is_empty():
			continue
		if get_skill_stack(card_id) >= int(card.get("max_stack", 1)):
			continue
		candidates.append(card)
	var result: Array = []
	while result.size() < DRAFT_CARD_COUNT and not candidates.is_empty():
		var picked_index := _weighted_pick_index(candidates)
		if picked_index < 0:
			break
		var picked: Dictionary = candidates[picked_index]
		var offered := picked.duplicate(true)
		var picked_id := str(picked.get("id", ""))
		offered["current_stack"] = get_skill_stack(picked_id)
		offered["max_stack"] = int(picked.get("max_stack", 1))
		result.append(offered)
		candidates.remove_at(picked_index)
	return result


func _weighted_pick_index(candidates: Array) -> int:
	if candidates.is_empty():
		return -1
	var total := 0.0
	for card_value in candidates:
		var card: Dictionary = card_value
		total += float(rarity_weights.get(str(card.get("rarity", "N")), 1.0))
	if total <= 0.0:
		return randi() % candidates.size()
	var roll := randf() * total
	for i in range(candidates.size()):
		var card: Dictionary = candidates[i]
		roll -= float(rarity_weights.get(str(card.get("rarity", "N")), 1.0))
		if roll <= 0.0:
			return i
	return candidates.size() - 1


func apply_card(card_id: String) -> Dictionary:
	var card := _find_card(card_id)
	if not card.is_empty():
		var max_stack := int(card.get("max_stack", 1))
		var stack := get_skill_stack(card_id)
		if stack < max_stack:
			acquired_skills[card_id] = stack + 1
	return get_aggregate_stats()


func get_aggregate_stats() -> Dictionary:
	var stats: Dictionary = {
		"atk_percent": 0.0,
		"atk_speed_percent": 0.0,
		"max_hp_percent": 0.0,
		"crit_rate": 0.0,
		"crit_dmg": 0.0,
		"damage_reduction": 0.0,
		"wave_heal": 0.0,
		"front_arrows": 0.0,
		"diagonal_arrows": 0.0,
		"ricochet": 0.0,
		"pierce": 0.0,
		"lifesteal": 0.0,
	}
	for key_value in acquired_skills.keys():
		var card_id := str(key_value)
		var card := _find_card(card_id)
		if card.is_empty():
			continue
		var stat_key := str(card.get("key", ""))
		if stat_key.is_empty():
			continue
		var stacks := int(acquired_skills.get(key_value, 0))
		var amount := float(card.get("value", 0.0)) * float(stacks)
		stats[stat_key] = float(stats.get(stat_key, 0.0)) + amount
	return stats
