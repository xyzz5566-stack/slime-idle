extends Node

## ============================================================================
## CodexSystem.gd — 圖鑑（永久收集進度）
##
## 為什麼要獨立一支：
##   - 圖鑑是「橫跨所有系統」的橫向功能，塞進任何玩法系統都會變成上帝物件
##   - 它的解鎖狀態必須永久（owner：重置職業絕不能清圖鑑）
##
## 設計原則：
##   1. 條目清單不寫死：從各系統的資料現查（jobs.json / recipes.json /
##      homestead.json / fishing.json / ore_tiers.json）。新增內容自動進圖鑑。
##   2. 解鎖是「曾經達成」語意：一旦 true 就一直 true，存檔永久保存。
##   3. 屬性加成只在 get_stat_modifiers() 一處彙整，GameManager 呼叫它。
##   4. 套裝加成即時計算（不存檔），因為它完全由已解鎖條目推導出來——
##      存起來反而會出現「改了條件但舊存檔還帶著舊加成」的問題。
##
## 重置職業不會碰這支的任何資料：job_id 歸零不影響 unlocked。
## ============================================================================

signal codex_changed()
signal entry_unlocked(id: String)

const CONFIG_PATH: String = "res://data/codex.json"
const JOBS_PATH: String = "res://data/jobs.json"
const SAVE_SECTION_ID: String = "codex"

var config: Dictionary = {}
var sections: Array[Dictionary] = []

## 永久進度
var unlocked: Dictionary = {}          ## entry_id -> true
var claimed: Dictionary = {}           ## entry_id -> true（獎勵已領）
## 技能歷史最高等級（跨場保留，這是圖鑑的核心進度之一）
var skill_best: Dictionary = {}        ## skill_id -> 1..5

var _gm: Node = null
var _jobs: Dictionary = {}
var _job_order: Array[String] = []


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	_load_jobs()
	_restore_from_save()
	if _gm != null:
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _restore_from_save)
	# 各系統 ready 都跑完後再掃一次，避免「先載入圖鑑、後載入系統」漏解鎖。
	call_deferred("_scan_all")


func _load_config() -> void:
	sections.clear()
	config = {}
	if not FileAccess.file_exists(CONFIG_PATH):
		push_warning("CodexSystem: 找不到 %s" % CONFIG_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("CodexSystem: %s 解析失敗" % CONFIG_PATH)
		return
	config = parsed as Dictionary
	for raw: Variant in (config.get("sections", []) as Array):
		if typeof(raw) == TYPE_DICTIONARY:
			sections.append((raw as Dictionary).duplicate(true))
	_merge_default_permanent_sections()


## core／clothes／accessories 的測試條目：即使 codex.json 還沒補，
## 這裡也保證圖鑑有資料，且永久加成可以實際被加總。
## 條目一律帶 bonus={max_hp, attack}，get_permanent_codex_bonuses() 直接吃。
const DEFAULT_PERMANENT_SECTIONS: Array = [
	{
		"id": "core",
		"name": "核心",
		"entries": [
			{"id": "lava_core", "name": "熔岩核心", "desc": "熔岩淬鍊的熾熱核心", "rarity": "UR", "bonus": {"max_hp": 500, "attack": 50}},
			{"id": "frost_core", "name": "寒冰核心", "desc": "千年不化的極寒結晶", "rarity": "UR", "bonus": {"max_hp": 400, "attack": 60}},
		],
	},
	{
		"id": "clothes",
		"name": "衣服",
		"entries": [
			{"id": "apprentice_cloak", "name": "見習披風", "desc": "見習者的第一件披風", "rarity": "R", "bonus": {"max_hp": 300, "attack": 30}},
			{"id": "knight_armor", "name": "騎士重鎧", "desc": "厚重卻可靠的騎士鎧甲", "rarity": "SR", "bonus": {"max_hp": 800, "attack": 40}},
		],
	},
	{
		"id": "accessories",
		"name": "飾品",
		"entries": [
			{"id": "leaf_hat", "name": "Leaf Hat 葉片帽", "desc": "森林氣息的小帽", "rarity": "N", "bonus": {"max_hp": 150}},
			{"id": "small_crown", "name": "Small Crown 小皇冠", "desc": "迷你的王者象徵", "rarity": "R", "bonus": {"max_hp": 400, "attack": 45}},
		],
	},
]


## 把預設測試條目併進 sections；已存在的 section 只補缺少的 entry id。
func _merge_default_permanent_sections() -> void:
	for raw_def: Variant in DEFAULT_PERMANENT_SECTIONS:
		if typeof(raw_def) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = raw_def as Dictionary
		var sid := str(def.get("id", ""))
		if sid.is_empty():
			continue
		var target: Dictionary = {}
		for s: Dictionary in sections:
			if str(s.get("id", "")) == sid:
				target = s
				break
		if target.is_empty():
			target = {"id": sid, "name": str(def.get("name", sid)), "entries": []}
			sections.append(target)
		var raw_list: Variant = target.get("entries", null)
		var list: Array = []
		if typeof(raw_list) == TYPE_ARRAY:
			list = raw_list as Array
		else:
			target["entries"] = list
		for raw_entry: Variant in (def.get("entries", []) as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var eid := str((raw_entry as Dictionary).get("id", ""))
			var exists := false
			for existing: Variant in list:
				if typeof(existing) == TYPE_DICTIONARY and str((existing as Dictionary).get("id", "")) == eid:
					exists = true
					break
			if not exists:
				list.append((raw_entry as Dictionary).duplicate(true))


func _load_jobs() -> void:
	_jobs.clear()
	_job_order.clear()
	if not FileAccess.file_exists(JOBS_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(JOBS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	for raw: Variant in ((parsed as Dictionary).get("jobs", []) as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var job: Dictionary = raw as Dictionary
		var jid := str(job.get("id", ""))
		if jid.is_empty():
			continue
		_jobs[jid] = job
		_job_order.append(jid)


# ============================================================================
# 條目清單（現查各系統）
# ============================================================================

## 回傳該分頁的所有條目，每筆：
## {id, name, desc, rarity, icon, unlocked, claimed, reward, progress, max_progress, extra}
func entries_of(section_id: String) -> Array[Dictionary]:
	match section_id:
		"jobs":
			return _job_entries()
		"skills":
			return _skill_entries()
		"recipes":
			return _recipe_entries()
		"gathering":
			return _gathering_entries()
	return []


func _job_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	var seen: Dictionary = {}
	# 已解鎖的職業來自圖鑑自己的 unlocked（永久），
	# 不讀 SlimeLevelSystem.job_id——重置職業後圖鑑必須還亮著。
	for jid: String in _job_order:
		var job: Dictionary = _jobs[jid] as Dictionary
		var eid := "job:" + jid
		var is_unlocked := bool(unlocked.get(eid, false))
		out.append({
			"id": eid,
			"name": str(job.get("name", jid)),
			"desc": str(job.get("title", "")),
			"rarity": "UR",
			"unlock_hint": "達成 Lv.10 突破後轉職為此職業",
			"icon": str(job.get("headgear", "")),
			"unlocked": is_unlocked,
			"claimed": bool(claimed.get(eid, false)),
			"reward": _entry_reward("jobs"),
			"progress": 1 if is_unlocked else 0,
			"max_progress": 1,
			"extra": job,
		})
		seen[jid] = true
	return out


func _skill_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for jid: String in _job_order:
		var job: Dictionary = _jobs[jid] as Dictionary
		for raw: Variant in (job.get("skills", []) as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var skill: Dictionary = raw as Dictionary
			var sid := str(skill.get("id", ""))
			if sid.is_empty():
				continue
			var base_id := "skill:" + sid
			var best := int(skill_best.get(sid, 0))
			out.append({
				"id": base_id,
				"name": str(skill.get("name", sid)),
				"desc": str(skill.get("desc", "")),
				"rarity": "R",
				"unlock_hint": "在戰鬥三選一中取得此技能",
				"icon": str(job.get("name", "")),
				"unlocked": bool(unlocked.get(base_id, false)),
				"claimed": bool(claimed.get(base_id, false)),
				"reward": _section_number("skills", "entry_reward", 10),
				"progress": best,
				"max_progress": 1,
				"extra": {"job_id": jid, "best": best},
			})
			# Lv.5 里程碑（獨立獎勵）
			var max_id := "%s:5" % base_id
			out.append({
				"id": max_id,
				"name": "%s Lv.5" % str(skill.get("name", sid)),
				"desc": "將「%s」升到 Lv.5" % str(skill.get("name", sid)),
				"rarity": "SR",
				"unlock_hint": "在單場戰鬥中將此技能升到 Lv.5",
				"icon": str(job.get("name", "")),
				"unlocked": bool(unlocked.get(max_id, false)),
				"claimed": bool(claimed.get(max_id, false)),
				"reward": _section_number("skills", "max_level_reward", 20),
				"progress": 1 if bool(unlocked.get(max_id, false)) else 0,
				"max_progress": 1,
				"extra": {"job_id": jid, "best": best, "milestone": true},
			})
	return out


func _recipe_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cook := get_node_or_null("/root/CookingSystem")
	if cook == null:
		return out
	var recipes: Dictionary = cook.get("recipes") as Dictionary
	var order: Array = cook.get("recipe_order") as Array
	if typeof(order) != TYPE_ARRAY:
		return out
	for rid_raw: Variant in order:
		var rid := str(rid_raw)
		var recipe: Dictionary = recipes.get(rid, {}) as Dictionary
		if recipe.is_empty():
			continue
		var eid := "recipe:" + rid
		var lv := int(cook.call("get_recipe_level", rid))
		var unlocked_entry := bool(unlocked.get(eid, false))
		# 星級：食譜等級（1..5）→ 1..5 顆星，未解鎖 0。
		out.append({
			"id": eid,
			"name": str(recipe.get("name", rid)),
			"desc": "食譜 Lv.%d" % lv,
			"unlock_hint": "通關第 %d 關後解鎖食譜" % int(recipe.get("unlock_stage", 0)),
			"rarity": _recipe_rarity(str(recipe.get("tier", ""))),
			"icon": str(recipe.get("icon", "")),
			"unlocked": unlocked_entry,
			"claimed": bool(claimed.get(eid, false)),
			"reward": _section_number("recipes", "entry_reward", 10),
			"progress": lv if unlocked_entry else 0,
			"max_progress": 5,
			"extra": {"recipe_id": rid, "level": lv},
		})
	return out


func _gathering_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var crop_rarity: Dictionary = config.get("crop_rarity", {}) as Dictionary
	var ore_rarity: Dictionary = config.get("ore_rarity", {}) as Dictionary
	var fish_rarity_map: Dictionary = config.get("fish_rarity", {}) as Dictionary

	# 農莊
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead != null:
		for raw: Variant in (homestead.get("crops") as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var crop: Dictionary = raw as Dictionary
			var cid := str(crop.get("id", ""))
			if cid.is_empty():
				continue
			var eid := "crop:" + cid
			out.append(_gather_entry(eid, str(crop.get("name", cid)), "farm",
				str(crop_rarity.get(cid, "N")), "Lv.%d 解鎖" % int(crop.get("unlock_level", 1))))

	# 漁場
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		for raw2: Variant in (fishing.get("fish_types") as Array):
			if typeof(raw2) != TYPE_DICTIONARY:
				continue
			var fish: Dictionary = raw2 as Dictionary
			var fid := str(fish.get("id", ""))
			if fid.is_empty():
				continue
			var eid2 := "fish:" + fid
			var rarity_word := str(fish.get("rarity", "common"))
			out.append(_gather_entry(eid2, str(fish.get("name", fid)), "fish",
				str(fish_rarity_map.get(rarity_word, "N")), rarity_word))

	# 礦場
	var mine_data := get_node_or_null("/root/MineData")
	if mine_data != null:
		for raw3: Variant in (mine_data.get("tiers") as Array):
			if typeof(raw3) != TYPE_DICTIONARY:
				continue
			var tier: Dictionary = raw3 as Dictionary
			var tid := str(tier.get("id", ""))
			if tid.is_empty():
				continue
			var eid3 := "ore:" + tid
			out.append(_gather_entry(eid3, str(tier.get("name", tid)), "mine",
				str(ore_rarity.get(tid, "N")), "深度相關"))
	return out


func _gather_entry(eid: String, item_name: String, domain: String, rarity: String, hint: String) -> Dictionary:
	var is_unlocked := bool(unlocked.get(eid, false))
	return {
		"id": eid,
		"name": item_name,
		"desc": "已收藏",
		"unlock_hint": "尚未發現（%s）" % hint,
		"rarity": rarity,
		"icon": "",
		"unlocked": is_unlocked,
		"claimed": bool(claimed.get(eid, false)),
		"reward": _rarity_reward(rarity),
		"progress": 1 if is_unlocked else 0,
		"max_progress": 1,
		"extra": {"domain": domain},
	}


func _recipe_rarity(tier: String) -> String:
	# 食譜用 tier 字串（t5m / t1h …）推稀有度：時間越長越稀有。
	match tier:
		"t5m", "t15m":
			return "N"
		"t30m", "t1h":
			return "R"
		"t2h", "t4h":
			return "SR"
		"t8h":
			return "SSR"
		_:
			return "UR"


func _rarity_reward(rarity: String) -> int:
	var table: Dictionary = {}
	for s: Dictionary in sections:
		if str(s.get("id", "")) == "gathering":
			table = s.get("rarity_rewards", {}) as Dictionary
	return int(table.get(rarity, 5))


func _entry_reward(section_id: String) -> int:
	return _section_number(section_id, "entry_reward", 10)


func _section_number(section_id: String, key: String, fallback: int) -> int:
	for s: Dictionary in sections:
		if str(s.get("id", "")) == section_id:
			var v: Variant = s.get(key, fallback)
			if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				return int(v)
	return fallback


# ============================================================================
# 掃描解鎖（唯一寫入點）
# ============================================================================

func _scan_all() -> void:
	var changed := false
	changed = _scan_jobs() or changed
	changed = _scan_skills() or changed
	changed = _scan_recipes() or changed
	changed = _scan_gathering() or changed
	changed = _scan_seeds() or changed
	changed = _scan_permanent() or changed
	if changed:
		_emit_changed()


func _mark(id: String) -> bool:
	if id.is_empty() or bool(unlocked.get(id, false)):
		return false
	unlocked[id] = true
	entry_unlocked.emit(id)
	return true


## core／clothes／accessories：目前為測試內容，取得即永久解鎖，
## 這樣 get_permanent_codex_bonuses() 才會把生命／攻擊加成真的算進去。
func _scan_permanent() -> bool:
	var changed := false
	for s: Dictionary in sections:
		var sid := str(s.get("id", ""))
		if not PERMANENT_CODEX_SECTIONS.has(sid):
			continue
		for raw: Variant in (s.get("entries", []) as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var iid := str((raw as Dictionary).get("id", ""))
			if iid.is_empty():
				continue
			changed = _mark("%s:%s" % [sid, iid]) or changed
	return changed


## 職業：SlimeLevelSystem 有轉職歷史就解鎖。
func _scan_jobs() -> bool:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return false
	var changed := false
	# job_id 是「現在」的職業；但圖鑑要永久，所以另外看一個歷史清單。
	var history: Variant = slime.get("job_history")
	var ids: Array = []
	if typeof(history) == TYPE_ARRAY:
		ids = history as Array
	elif bool(slime.call("has_job")):
		ids = [str(slime.get("job_id"))]
	for raw: Variant in ids:
		changed = _mark("job:" + str(raw)) or changed
	return changed


## 技能：每次戰鬥結束把當場技能等級回報進來（report_run_skills）。
func _scan_skills() -> bool:
	var changed := false
	for sid: Variant in skill_best.keys():
		var best := int(skill_best[sid])
		if best <= 0:
			continue
		changed = _mark("skill:" + str(sid)) or changed
		if best >= 5:
			changed = _mark("skill:%s:5" % str(sid)) or changed
	return changed


## 戰鬥結束時由 UI/BattleSystem 呼叫：把本場技能等級併入歷史最高。
func report_run_skills(skills: Dictionary) -> void:
	var changed := false
	for sid: Variant in skills.keys():
		var id := str(sid)
		var lv := int(skills[sid])
		if lv <= int(skill_best.get(id, 0)):
			continue
		skill_best[id] = lv
		changed = true
	if changed:
		changed = _scan_skills() or changed
		_emit_changed()


func _scan_recipes() -> bool:
	var cook := get_node_or_null("/root/CookingSystem")
	if cook == null:
		return false
	var changed := false
	if cook.has_method("get_discovered_recipe_ids"):
		for rid: Variant in (cook.call("get_discovered_recipe_ids") as Array):
			changed = _mark("recipe:" + str(rid)) or changed
	var unlocked_recipes: Variant = cook.get("unlocked_recipes")
	if typeof(unlocked_recipes) == TYPE_ARRAY:
		for rid2: Variant in (unlocked_recipes as Array):
			changed = _mark("recipe:" + str(rid2)) or changed
	return changed


func _scan_gathering() -> bool:
	var changed := false
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead != null and homestead.has_method("get_harvested_crops"):
		for raw: Variant in (homestead.call("get_harvested_crops") as Array):
			changed = _mark("crop:" + str(raw)) or changed

	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		var progress: Dictionary = fishing.call("get_species_progress") as Dictionary
		for raw2: Variant in (progress.get("ids", []) as Array):
			changed = _mark("fish:" + str(raw2)) or changed

	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null and mining.has_method("get_mined_tiers"):
		for raw3: Variant in (mining.call("get_mined_tiers") as Array):
			changed = _mark("ore:" + str(raw3)) or changed
	return changed


func refresh() -> void:
	_scan_all()


# ============================================================================
# 四大圖鑑分頁（魚／礦／料理／農作種子）
# ============================================================================

## 圖鑑分頁定義。順序即 UI 顯示順序；資料一律現查，不寫死條目。
const CATEGORY_TABS: Array[String] = ["fish", "ore", "recipe", "seed"]

## 單一作物是否已解鎖「種子」條目。
## 語意與其他條目一致：曾經種過或收成過就永久解鎖。
func _scan_seeds() -> bool:
	var changed := false
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead == null:
		return false
	var known: Array = []
	if homestead.has_method("get_planted_seeds"):
		known = homestead.call("get_planted_seeds") as Array
	for raw: Variant in (homestead.call("get_harvested_crops") as Array):
		if not known.has(raw):
			known.append(raw)
	for raw2: Variant in known:
		changed = _mark("seed:" + str(raw2)) or changed
	return changed


func _seed_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var crop_rarity: Dictionary = config.get("crop_rarity", {}) as Dictionary
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead == null:
		return out
	for raw: Variant in (homestead.get("crops") as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var crop: Dictionary = raw as Dictionary
		var cid := str(crop.get("id", ""))
		if cid.is_empty():
			continue
		var eid := "seed:" + cid
		var is_unlocked := bool(unlocked.get(eid, false))
		out.append({
			"id": eid,
			"name": "%s種子" % str(crop.get("name", cid)),
			"desc": "已收藏",
			"unlock_hint": "種植此作物（Lv.%d 解鎖）" % int(crop.get("unlock_level", 1)),
			"rarity": str(crop_rarity.get(cid, "N")),
			"icon": "",
			"unlocked": is_unlocked,
			"claimed": bool(claimed.get(eid, false)),
			"reward": _rarity_reward(str(crop_rarity.get(cid, "N"))),
			"progress": 1 if is_unlocked else 0,
			"max_progress": 1,
			"extra": {"domain": "seed", "crop_id": cid},
		})
	return out


## 四大圖鑑分頁的統一查詢入口（UI 與測試都走這裡）。
## 回傳：{id, name, total, unlocked, entries:[...]}
func category_entries(category_id: String) -> Dictionary:
	var entries: Array[Dictionary] = []
	var tab_name := ""
	match category_id:
		"fish":
			tab_name = "魚類"
			for e: Dictionary in _gathering_entries():
				if str(e.get("id", "")).begins_with("fish:"):
					entries.append(e)
		"ore":
			tab_name = "礦石"
			for e: Dictionary in _gathering_entries():
				if str(e.get("id", "")).begins_with("ore:"):
					entries.append(e)
		"recipe":
			tab_name = "料理"
			entries = _recipe_entries()
		"seed":
			tab_name = "農作種子"
			entries = _seed_entries()
		_:
			return {"id": category_id, "name": category_id, "total": 0, "unlocked": 0, "entries": []}

	var count := 0
	for e2: Dictionary in entries:
		if bool(e2.get("unlocked", false)):
			count += 1
	return {
		"id": category_id,
		"name": tab_name,
		"total": entries.size(),
		"unlocked": count,
		"entries": entries,
	}


## 四大分頁各自的收集進度摘要（給主頁與測試一眼看）。
func category_summary() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cid: String in CATEGORY_TABS:
		var block := category_entries(cid)
		out.append({
			"id": str(block.get("id", cid)),
			"name": str(block.get("name", cid)),
			"total": int(block.get("total", 0)),
			"unlocked": int(block.get("unlocked", 0)),
		})
	return out


# ============================================================================
# 領取獎勵
# ============================================================================

func is_unlocked(entry_id: String) -> bool:
	return bool(unlocked.get(entry_id, false))


func can_claim(entry_id: String) -> bool:
	return bool(unlocked.get(entry_id, false)) and not bool(claimed.get(entry_id, false))


func claim(entry_id: String) -> Dictionary:
	if not bool(unlocked.get(entry_id, false)):
		return {"ok": false, "reason": "尚未解鎖"}
	if bool(claimed.get(entry_id, false)):
		return {"ok": false, "reason": "已領取"}
	var reward := _reward_of(entry_id)
	if reward <= 0:
		return {"ok": false, "reason": "這項沒有獎勵"}
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}

	_gm.call("add_resource", "heart_coins", reward)
	claimed[entry_id] = true
	_gm.call("mark_dirty")
	_emit_changed()
	return {"ok": true, "reward": reward}


func _reward_of(entry_id: String) -> int:
	if entry_id.begins_with("job:"):
		return _section_number("jobs", "entry_reward", 30)
	if entry_id.begins_with("recipe:"):
		return _section_number("recipes", "entry_reward", 10)
	if entry_id.begins_with("skill:"):
		# "skill:<id>:5" 是 Lv.5 里程碑；"skill:<id>" 是首次獲得。
		return _section_number("skills", "max_level_reward", 20) if entry_id.ends_with(":5") 			else _section_number("skills", "entry_reward", 10)
	if entry_id.begins_with("crop:") or entry_id.begins_with("fish:") \
			or entry_id.begins_with("ore:") or entry_id.begins_with("seed:"):
		return _rarity_reward(_rarity_of(entry_id))
	return 0


func _rarity_of(entry_id: String) -> String:
	var parts := entry_id.split(":")
	if parts.size() < 2:
		return "N"
	var kind := parts[0]
	var item_id := parts[1]
	if kind == "crop":
		return str((config.get("crop_rarity", {}) as Dictionary).get(item_id, "N"))
	if kind == "seed":
		return str((config.get("crop_rarity", {}) as Dictionary).get(item_id, "N"))
	if kind == "ore":
		return str((config.get("ore_rarity", {}) as Dictionary).get(item_id, "N"))
	if kind == "fish":
		return str(_fish_rarity_letter(item_id))
	return "N"


func _fish_rarity_letter(fish_id: String) -> String:
	var map: Dictionary = config.get("fish_rarity", {}) as Dictionary
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing == null:
		return "N"
	for raw: Variant in (fishing.get("fish_types") as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var f: Dictionary = raw as Dictionary
		if str(f.get("id", "")) == fish_id:
			return str(map.get(str(f.get("rarity", "common")), "N"))
	return "N"


## 有可領獎勵的條目數（UI 紅點用）。
func claimable_count(section_id: String = "") -> int:
	var n := 0
	for s: Dictionary in sections:
		var sid := str(s.get("id", ""))
		if not section_id.is_empty() and sid != section_id:
			continue
		for entry: Dictionary in entries_of(sid):
			if bool(entry.get("unlocked", false)) and not bool(entry.get("claimed", false)):
				n += 1
	return n


# ============================================================================
# 套裝加成
# ============================================================================

## 哪些套裝已啟動（給 UI 與屬性計算共用同一份判斷）。
func active_sets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Dictionary in sections:
		for raw: Variant in (s.get("sets", []) as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var set_def: Dictionary = raw as Dictionary
			set_def["_section_id"] = str(s.get("id", ""))
			if _set_active(set_def):
				out.append(set_def.duplicate(true))
	return out


func _set_active(set_def: Dictionary) -> bool:
	# 1) 明確清單
	var require_ids: Variant = set_def.get("require_ids", [])
	if typeof(require_ids) == TYPE_ARRAY and not (require_ids as Array).is_empty():
		for raw: Variant in (require_ids as Array):
			if not bool(unlocked.get(str(raw), false)):
				return false
		return true

	# 2) 單一系統全收集
	var domain := str(set_def.get("require_domain", ""))
	if not domain.is_empty():
		var prefix := "crop:" if domain == "farm" else ("fish:" if domain == "fish" else "ore:")
		var entries := _gathering_entries()
		var total := 0
		var got := 0
		for e: Dictionary in entries:
			if not str(e.get("id", "")).begins_with(prefix):
				continue
			total += 1
			if bool(e.get("unlocked", false)):
				got += 1
		return total > 0 and got >= total

	# 3) 分類門檻：四大圖鑑（魚／礦／料理／種子）各自收滿 N 條
	# min_unlocked 用「現查條目數」判定，新增內容時門檻自動跟著走，
	# 不會出現「資料加了、套裝差一項」這種沉默的壞掉。
	var category := str(set_def.get("require_category", ""))
	if not category.is_empty():
		var min_unlocked := int(set_def.get("min_unlocked", 0))
		var block := category_entries(category)
		var need := maxi(min_unlocked, 1)
		return int(block.get("unlocked", 0)) >= need

	# 4) 整段全收集（例如「料理大師」= 全部食譜）
	if bool(set_def.get("require_all_section", false)):
		var section_id := str(set_def.get("_section_id", ""))
		if section_id.is_empty():
			return false
		var entries := entries_of(section_id)
		if entries.is_empty():
			return false
		for e: Dictionary in entries:
			if not bool(e.get("unlocked", false)):
				return false
		return true
	return false


## 圖鑑永久屬性總和。GameManager 只在這裡讀，避免多處重複計算。
func get_stat_modifiers() -> Dictionary:
	var out: Dictionary = {
		"attack_percent": 0.0,
		"max_hp_percent": 0.0,
		"defense_percent": 0.0,
		"battle_exp_percent": 0.0,
		"battle_loot_percent": 0.0,
		"cooking_gain_percent": 0.0,
		"farm_yield_percent": 0.0,
		"fish_yield_percent": 0.0,
		"mine_yield_percent": 0.0,
	}
	for set_def: Dictionary in active_sets():
		var bonus: Dictionary = set_def.get("bonus", {}) as Dictionary
		for key: Variant in bonus.keys():
			var k := str(key)
			if not out.has(k):
				continue
			out[k] = float(out[k]) + float(bonus[key])
	return out


# ============================================================================
# 圖鑑永久加成（core／clothes／accessories）
# ============================================================================

## 這三類條目屬「取得即永久生效」：只要解鎖過就一直算加成，
## 與目前是否穿戴／裝配完全無關，所以這裡只讀 unlocked。
const PERMANENT_CODEX_SECTIONS: Array[String] = ["core", "clothes", "accessories"]

## 加總已解鎖的 core（核心）／clothes（衣服）／accessories（飾品）條目，
## 回傳永久生命值與基礎屬性加成的 Dictionary（只含實際出現的鍵）。
## 例：{"max_hp": 120, "attack": 8, "defense_percent": 0.05}
func get_permanent_codex_bonuses() -> Dictionary:
	var out: Dictionary = {}
	for s: Dictionary in sections:
		var sid := str(s.get("id", ""))
		if not PERMANENT_CODEX_SECTIONS.has(sid):
			continue
		for raw: Variant in (s.get("entries", []) as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw as Dictionary
			if not _permanent_entry_unlocked(sid, entry):
				continue
			var block: Variant = entry.get("bonus", null)
			if typeof(block) != TYPE_DICTIONARY:
				block = entry.get("stats", null)
			if typeof(block) == TYPE_DICTIONARY:
				for key: Variant in (block as Dictionary).keys():
					_add_bonus_value(out, str(key), (block as Dictionary)[key])
			else:
				# 條目也可以直接把生命值／屬性寫在頂層。
				for key2: String in ["max_hp", "hp", "attack", "defense", "speed"]:
					_add_bonus_value(out, key2, entry.get(key2, null))
	return out


func _permanent_entry_unlocked(section_id: String, entry: Dictionary) -> bool:
	var explicit := str(entry.get("codex_id", ""))
	if not explicit.is_empty() and bool(unlocked.get(explicit, false)):
		return true
	var iid := str(entry.get("id", ""))
	if iid.is_empty():
		return false
	return bool(unlocked.get("%s:%s" % [section_id, iid], false))


func _add_bonus_value(out: Dictionary, key: String, value: Variant) -> void:
	if key.is_empty() or (typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT):
		return
	if not out.has(key):
		out[key] = value
		return
	var prev: Variant = out[key]
	if typeof(prev) == TYPE_INT and typeof(value) == TYPE_INT:
		out[key] = int(prev) + int(value)
	else:
		out[key] = float(prev) + float(value)


## 每組套裝的進度（UI 進度條與總覽面板共用這一份計算）。
## 回傳 [{id,name,desc,category,section_id,have,need,ratio,active,bonus_text,bonus}]。
## 為什麼不放在 UI：套裝的 have／need 跟 _set_active() 是同一套規則，
## 放兩份一定會出現「進度條滿了但沒亮」這種對不上的 bug。
func set_progress() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Dictionary in sections:
		var sid := str(s.get("id", ""))
		for raw: Variant in (s.get("sets", []) as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var set_def: Dictionary = raw as Dictionary
			var pair := _set_have_need(set_def, sid)
			var need := int(pair.get("need", 0))
			var have := mini(int(pair.get("have", 0)), need)
			out.append({
				"id": str(set_def.get("id", "")),
				"name": str(set_def.get("name", "")),
				"desc": str(set_def.get("desc", "")),
				"category": str(set_def.get("require_category", "")),
				"domain": str(set_def.get("require_domain", "")),
				"section_id": sid,
				"have": have,
				"need": need,
				"ratio": 1.0 if need <= 0 else float(have) / float(need),
				"active": _set_active(set_def.duplicate(true)),
				"bonus": (set_def.get("bonus", {}) as Dictionary).duplicate(true),
				"bonus_text": _bonus_text(set_def.get("bonus", {})),
			})
	return out


## 一組套裝的 (have, need)。need=0 表示條件不是「數量型」（例如 require_ids 已展開）。
func _set_have_need(set_def: Dictionary, section_id: String) -> Dictionary:
	var require_ids: Variant = set_def.get("require_ids", [])
	if typeof(require_ids) == TYPE_ARRAY and not (require_ids as Array).is_empty():
		var ids := require_ids as Array
		var got := 0
		for raw: Variant in ids:
			if bool(unlocked.get(str(raw), false)):
				got += 1
		return {"have": got, "need": ids.size()}

	var domain := str(set_def.get("require_domain", ""))
	if not domain.is_empty():
		var prefix := "crop:" if domain == "farm" else ("fish:" if domain == "fish" else "ore:")
		var total := 0
		var got2 := 0
		for e: Dictionary in _gathering_entries():
			if not str(e.get("id", "")).begins_with(prefix):
				continue
			total += 1
			if bool(e.get("unlocked", false)):
				got2 += 1
		return {"have": got2, "need": total}

	var category := str(set_def.get("require_category", ""))
	if not category.is_empty():
		var block := category_entries(category)
		return {
			"have": int(block.get("unlocked", 0)),
			"need": maxi(int(set_def.get("min_unlocked", 1)), 1),
		}

	if bool(set_def.get("require_all_section", false)):
		var entries := entries_of(section_id)
		var got3 := 0
		for e2: Dictionary in entries:
			if bool(e2.get("unlocked", false)):
				got3 += 1
		return {"have": got3, "need": entries.size()}
	return {"have": 0, "need": 0}


func summary_lines() -> Array[String]:
	var lines: Array[String] = []
	for set_def: Dictionary in active_sets():
		lines.append("【%s】%s" % [str(set_def.get("name", "")), _bonus_text(set_def.get("bonus", {}))])
	return lines


func _bonus_text(bonus: Variant) -> String:
	if typeof(bonus) != TYPE_DICTIONARY:
		return ""
	var names: Dictionary = {
		"attack_percent": "攻擊",
		"max_hp_percent": "最大生命",
		"defense_percent": "防禦",
		"battle_exp_percent": "戰鬥經驗",
		"battle_loot_percent": "戰鬥掉落",
		"cooking_gain_percent": "料理效果",
		"farm_yield_percent": "農莊產出",
		"fish_yield_percent": "漁場產出",
		"mine_yield_percent": "礦場產出",
	}
	var parts: Array[String] = []
	for key: Variant in (bonus as Dictionary).keys():
		var pct := float((bonus as Dictionary)[key]) * 100.0
		parts.append("%s +%d%%" % [str(names.get(str(key), str(key))), int(round(pct))])
	return "　".join(parts)


# ============================================================================
# 存檔
# ============================================================================

func _on_game_saving() -> void:
	if _gm == null:
		return
	var unlocked_ids: Array[String] = []
	for id: String in unlocked.keys():
		if bool(unlocked[id]):
			unlocked_ids.append(id)
	var claimed_ids: Array[String] = []
	for id2: String in claimed.keys():
		if bool(claimed[id2]):
			claimed_ids.append(id2)
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"unlocked": unlocked_ids,
		"claimed": claimed_ids,
		"skill_best": skill_best.duplicate(),
	})


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary
	if section.is_empty():
		return
	unlocked.clear()
	for raw: Variant in (section.get("unlocked", []) as Array):
		unlocked[str(raw)] = true
	claimed.clear()
	for raw2: Variant in (section.get("claimed", []) as Array):
		claimed[str(raw2)] = true
	var raw_best: Variant = section.get("skill_best", {})
	if typeof(raw_best) == TYPE_DICTIONARY:
		skill_best = (raw_best as Dictionary).duplicate()
	call_deferred("_scan_all")


func _emit_changed() -> void:
	if _gm != null:
		_gm.call("mark_dirty")
	codex_changed.emit()
