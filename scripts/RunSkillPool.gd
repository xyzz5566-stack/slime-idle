extends RefCounted

## ============================================================================
## RunSkillPool.gd — 任務 6-2：局內升級三選一 Roguelite 技能池
##
## 為什麼獨立一支：
##   職業技能（data/jobs.json，SlimeLevelSystem）管的是「流派」，
##   這裡管的是「弓箭傳說式局內成長」：多重射擊、攻速、穿透、暴擊。
##   兩者互不覆蓋，BattleSystem 把職業技能折算 DPS，這裡的加成由
##   BattleField 直接作用在投射物上。
##
## 數值全部在 data/run_skills.json，這支只負責抽牌、升級、折算。
## 單場狀態，不寫存檔；戰鬥結束呼叫 clear()。
## ============================================================================

const DATA_PATH := "res://data/run_skills.json"
const FALLBACK_DRAFT := 3
const FALLBACK_MAX_LEVEL := 5

var draft_choices: int = FALLBACK_DRAFT
var max_level: int = FALLBACK_MAX_LEVEL
var skills: Array[Dictionary] = []
var levels: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_load()


func _load() -> void:
	skills.clear()
	if not FileAccess.file_exists(DATA_PATH):
		return
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var root: Dictionary = parsed as Dictionary
	var rules: Dictionary = _dict(root, "rules")
	draft_choices = maxi(1, int(rules.get("draft_choices", FALLBACK_DRAFT)))
	max_level = maxi(1, int(rules.get("max_level", FALLBACK_MAX_LEVEL)))
	var raw: Variant = root.get("skills", [])
	if typeof(raw) != TYPE_ARRAY:
		return
	for item: Variant in (raw as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item
		if str(d.get("id", "")).is_empty():
			continue
		skills.append(d.duplicate(true))


## 抽出本次升級的候選（不重複、已滿級不再出現）。
func draft(count: int = -1) -> Array[Dictionary]:
	var want := count if count > 0 else draft_choices
	var pool: Array[Dictionary] = []
	for entry: Dictionary in skills:
		var sid := str(entry.get("id", ""))
		if int(levels.get(sid, 0)) >= max_level:
			continue
		pool.append(entry)
	if pool.is_empty():
		return []
	var out: Array[Dictionary] = []
	while out.size() < want and not pool.is_empty():
		var idx := _rng.randi_range(0, pool.size() - 1)
		var entry: Dictionary = pool[idx]
		pool.remove_at(idx)
		var sid := str(entry.get("id", ""))
		var next := int(levels.get(sid, 0)) + 1
		out.append({
			"id": sid,
			"name": str(entry.get("name", sid)),
			"tag": str(entry.get("tag", "")),
			"desc": str(entry.get("desc", "")),
			"level": mini(next, max_level),
			"is_new": next == 1,
			"max_level": max_level,
		})
	return out


func pick(skill_id: String) -> Dictionary:
	if _entry(skill_id).is_empty():
		return {"ok": false, "reason": "沒有這個技能"}
	var current := int(levels.get(skill_id, 0))
	if current >= max_level:
		return {"ok": false, "reason": "已滿級", "level": current}
	levels[skill_id] = current + 1
	return {"ok": true, "id": skill_id, "level": current + 1}


func level_of(skill_id: String) -> int:
	return int(levels.get(skill_id, 0))


func is_maxed(skill_id: String) -> bool:
	return level_of(skill_id) >= max_level


func clear() -> void:
	levels.clear()


func get_learned() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sid: Variant in levels.keys():
		var id := str(sid)
		var entry := _entry(id)
		if entry.is_empty():
			continue
		out.append({
			"id": id,
			"name": str(entry.get("name", id)),
			"tag": str(entry.get("tag", "")),
			"level": level_of(id),
			"max_level": max_level,
		})
	return out


## 本場技能折算成 BattleField 直接可用的戰鬥參數。
##   extra_projectiles  每次射擊額外箭數
##   spread_deg         額外箭的扇形夾角（總角）
##   atk_speed_percent  射擊間隔縮短比例（0.12 = 快 12%）
##   pierce             每發可額外貫穿的敵人數
##   crit_rate / crit_dmg_percent  疊加到玩家基礎暴擊
func get_modifiers() -> Dictionary:
	var out: Dictionary = {
		"extra_projectiles": 0,
		"spread_deg": 0.0,
		"atk_speed_percent": 0.0,
		"pierce": 0,
		"crit_rate": 0.0,
		"crit_dmg_percent": 0.0,
	}
	for sid: Variant in levels.keys():
		var id := str(sid)
		var entry := _entry(id)
		if entry.is_empty():
			continue
		var data := _level_data(entry, level_of(id))
		if data.is_empty():
			continue
		out["extra_projectiles"] = int(out["extra_projectiles"]) + int(data.get("extra_projectiles", 0))
		out["spread_deg"] = maxf(float(out["spread_deg"]), float(data.get("spread_deg", 0.0)))
		out["atk_speed_percent"] = float(out["atk_speed_percent"]) + float(data.get("atk_speed_percent", 0.0))
		out["pierce"] = int(out["pierce"]) + int(data.get("pierce", 0))
		out["crit_rate"] = float(out["crit_rate"]) + float(data.get("crit_rate", 0.0))
		out["crit_dmg_percent"] = float(out["crit_dmg_percent"]) + float(data.get("crit_dmg_percent", 0.0))
	return out


## 射擊間隔倍率：攻速 +12% → 間隔 ×(1/1.12)。夾在合理下限避免 0 間隔。
func cooldown_multiplier() -> float:
	var spd := maxf(0.0, float(get_modifiers().get("atk_speed_percent", 0.0)))
	return 1.0 / (1.0 + spd)


func _level_data(entry: Dictionary, level: int) -> Dictionary:
	var arr: Variant = entry.get("levels", [])
	if typeof(arr) != TYPE_ARRAY:
		return {}
	var list: Array = arr as Array
	if list.is_empty():
		return {}
	var idx := clampi(level - 1, 0, list.size() - 1)
	if typeof(list[idx]) != TYPE_DICTIONARY:
		return {}
	return (list[idx] as Dictionary).duplicate(true)


func _entry(skill_id: String) -> Dictionary:
	for entry: Dictionary in skills:
		if str(entry.get("id", "")) == skill_id:
			return entry
	return {}


func _dict(source: Dictionary, key: String) -> Dictionary:
	var v: Variant = source.get(key, {})
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v as Dictionary
