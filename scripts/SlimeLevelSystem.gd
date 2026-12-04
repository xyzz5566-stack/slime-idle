extends Node

## ============================================================================
## SlimeLevelSystem.gd — 史萊姆全域等級與突破（Autoload）
##
## 為什麼要這個系統：
##   原本六個子系統各自有等級（鍛造／廚房／魚槍／建築），但沒有一條「主線」。
##   玩家不知道為什麼要打戰鬥 —— 戰鬥只給金幣，其他系統自己玩自己的。
##   這個系統把戰鬥設為唯一推進軸：經驗只由戰鬥勝利提供，突破要吃「戰鬥素材
##   ＋ 指定料理」，於是六個系統被迫串成一張網。
##
## 設計重點：
##   1. 經驗只由戰鬥給（per_battle_win / per_battle_sweep），不吃其他系統。
##   2. 每 5 級一個節點：奇數 5 級是小節點（只吃戰鬥素材），10 的倍數是大突破
##      （多一道指定料理），需求全來自 data/slime_level.json（資料驅動）。
##   3. Lv.3 起就顯示下一個節點的預告清單，避免突然卡關。
##   4. 突破獎勵是永久屬性，透過 get_breakthrough_bonus() 給 GameManager 疊加。
## ============================================================================

signal level_changed(level: int, exp: int, exp_to_next: int)
signal breakthrough_ready(level: int)
signal breakthrough_done(level: int, reward: Dictionary)
signal breakthrough_preview_changed(info: Dictionary)
signal shape_changed(scale: float, weight_kg: float, shape_exp: float)
signal looks_changed(looks: Array)

const CONFIG_PATH: String = "res://data/slime_level.json"
const SAVE_SECTION_ID: String = "slime_level"

var level: int = 1
var exp: int = 0
var max_level: int = 60
var preview_from_level: int = 8
var curve_base: float = 12.0
var curve_pow: float = 1.35
var per_battle_win: int = 16
var per_battle_sweep: int = 4

var breakthroughs: Array[Dictionary] = []
## 已完成的突破等級（避免重複領）。
var claimed: Dictionary = {}
## 突破累積的永久屬性加成。
var bonus_stats: Dictionary = {}

## --- 體型成長 ---------------------------------------------------------------
## 立繪放大倍率 = 1.0 + 等級貢獻 + 餵食經驗貢獻，上限 scale_max。
var shape_exp: float = 0.0
var scale_min: float = 1.0
var scale_max: float = 1.8
var level_scale_span: float = 0.60
var feed_scale_span: float = 0.20
var shape_exp_full: float = 6000.0
var base_weight_kg: float = 1.2
## 已解鎖的進階外觀特徵（例如 aura / crown）。
var looks: Array[String] = []
## 外觀 id → 顯示名稱（data/slime_level.json 的 looks 區塊）。
var look_names: Dictionary = {}

var _gm: Node = null
var _config_loaded: bool = false


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", Callable(self, "_on_game_loaded"))
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", Callable(self, "_on_game_saving"))
		# GameManager 若已載入完（正常開機順序），先還原一次。
		if _gm.has_method("is_save_loaded") and bool(_gm.call("is_save_loaded")):
			_restore_from_save()


func _load_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		push_error("SlimeLevelSystem: 找不到 %s" % CONFIG_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("SlimeLevelSystem: %s 解析失敗" % CONFIG_PATH)
		return
	var data: Dictionary = parsed

	var exp_cfg: Variant = data.get("exp", {})
	if typeof(exp_cfg) == TYPE_DICTIONARY:
		var e: Dictionary = exp_cfg
		curve_base = maxf(1.0, _num(e, "curve_base", curve_base))
		curve_pow = maxf(1.0, _num(e, "curve_pow", curve_pow))
		per_battle_win = maxi(1, int(_num(e, "per_battle_win", float(per_battle_win))))
		per_battle_sweep = maxi(0, int(_num(e, "per_battle_sweep", float(per_battle_sweep))))

	max_level = maxi(1, int(_num(data, "max_level", float(max_level))))
	preview_from_level = maxi(1, int(_num(data, "preview_from_level", float(preview_from_level))))

	var body_cfg: Variant = data.get("body", {})
	if typeof(body_cfg) == TYPE_DICTIONARY:
		var body: Dictionary = body_cfg as Dictionary
		scale_min = maxf(0.1, _num(body, "scale_min", scale_min))
		scale_max = maxf(scale_min, _num(body, "scale_max", scale_max))
		level_scale_span = maxf(0.0, _num(body, "level_scale_span", level_scale_span))
		feed_scale_span = maxf(0.0, _num(body, "feed_scale_span", feed_scale_span))
		shape_exp_full = maxf(1.0, _num(body, "shape_exp_full", shape_exp_full))
		base_weight_kg = maxf(0.1, _num(body, "base_weight_kg", base_weight_kg))

	look_names.clear()
	var look_cfg: Variant = data.get("looks", {})
	if typeof(look_cfg) == TYPE_DICTIONARY:
		for key: Variant in (look_cfg as Dictionary).keys():
			var lid := str(key)
			if lid.begins_with("_"):
				continue
			var row: Variant = (look_cfg as Dictionary)[key]
			if typeof(row) == TYPE_DICTIONARY:
				look_names[lid] = str((row as Dictionary).get("name", lid))
			else:
				look_names[lid] = lid

	breakthroughs.clear()
	var list: Variant = data.get("breakthroughs", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = item
			var req: Dictionary = {}
			var raw_req: Variant = row.get("require", {})
			if typeof(raw_req) == TYPE_DICTIONARY:
				for k: Variant in (raw_req as Dictionary).keys():
					req[str(k)] = maxi(0, int(_num(raw_req, k, 0.0)))
			var dish: Dictionary = {}
			var raw_dish: Variant = row.get("dish", {})
			if typeof(raw_dish) == TYPE_DICTIONARY:
				dish = {
					"id": str((raw_dish as Dictionary).get("id", "")),
					"count": maxi(0, int(_num(raw_dish, "count", 0.0))),
				}
			var reward: Dictionary = {}
			var raw_reward: Variant = row.get("reward", {})
			if typeof(raw_reward) == TYPE_DICTIONARY:
				for k: Variant in (raw_reward as Dictionary).keys():
					reward[str(k)] = _num(raw_reward, k, 0.0)
			# kind：minor（每 5 級的小節點，只吃戰鬥素材）／major（10 的倍數，多一道料理）。
			# 舊存檔只有 major，沒寫 kind 時用「有沒有料理需求」回推，不必改存檔。
			var kind := str(row.get("kind", ""))
			if kind.is_empty():
				kind = "major" if not dish.is_empty() and int(dish.get("count", 0)) > 0 else "minor"
			breakthroughs.append({
				"level": maxi(1, int(_num(row, "level", 10.0))),
				"kind": kind,
				"require": req,
				"dish": dish,
				"reward": reward,
				"look": str(row.get("look", "")),
			})
	breakthroughs.sort_custom(func(a, b): return int(a["level"]) < int(b["level"]))
	_config_loaded = true


func _num(d: Dictionary, key: String, fallback: float) -> float:
	if not d.has(key):
		return fallback
	var v: Variant = d.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return fallback


# ---------------------------------------------------------------------------
# 經驗與升級
# ---------------------------------------------------------------------------

## 升到「下一級」需要的經驗。已滿級回傳 0。
func exp_to_next() -> int:
	if level >= max_level:
		return 0
	return int(round(curve_base * pow(float(level + 1), curve_pow)))


## 戰鬥勝利給經驗。source: "battle"（手動）或 "sweep"（掃蕩／離線）。
func add_battle_exp(source: String = "battle", multiplier: float = 1.0) -> Dictionary:
	var gain := per_battle_win if source != "sweep" else per_battle_sweep
	gain = int(round(float(gain) * maxf(0.0, multiplier)))
	if gain <= 0:
		return {"ok": false, "reason": "沒有經驗"}
	return add_exp(gain)


func add_exp(amount: int) -> Dictionary:
	if amount <= 0:
		return {"ok": false, "reason": "經驗必須大於 0"}
	if level >= max_level:
		return {"ok": false, "reason": "已達最高等級"}

	var old_level := level
	exp += amount
	var leveled := 0
	while level < max_level:
		var need := exp_to_next()
		if need <= 0 or exp < need:
			break
		exp -= need
		level += 1
		leveled += 1
		# 每到 10 的倍數（且有對應突破資料）就提示
		if _breakthrough_for(level) != null:
			breakthrough_ready.emit(level)

	_dirty()
	level_changed.emit(level, exp, exp_to_next())
	if level != old_level:
		_refresh_preview()
		_apply_bonus_to_gm()
	return {"ok": true, "gain": amount, "level": level, "leveled": leveled, "exp": exp}


# ---------------------------------------------------------------------------
# 突破
# ---------------------------------------------------------------------------

func _breakthrough_for(lvl: int) -> Variant:
	for b: Dictionary in breakthroughs:
		if int(b.get("level", 0)) == lvl:
			return b
	return null


## 下一個「還沒完成」的突破節點。
func next_breakthrough() -> Dictionary:
	for b: Dictionary in breakthroughs:
		var lvl := int(b.get("level", 0))
		if claimed.has(lvl):
			continue
		if level >= lvl:
			return b
		# 還沒到等級也要能預告（Lv.8 顯示 Lv.10）
		return b
	return {}


func has_pending_breakthrough() -> bool:
	var b := next_breakthrough()
	if b.is_empty():
		return false
	return level >= int(b.get("level", 999))


## 預告資訊：給 UI 顯示「Lv.10 突破需要什麼、目前有多少」。
## 只在 level >= preview_from_level 時回傳內容，其餘回傳空字典（UI 不顯示）。
func get_preview() -> Dictionary:
	var b := next_breakthrough()
	if b.is_empty():
		return {}
	# 顯示條件：等級到了預告門檻，或「距離該節點只剩 2 級」。
	# 後者是 owner 2026-12-04 指定的提前預告（Lv.8 看到 Lv.10 的料理需求），
	# 讓玩家有時間先去廚房備料，而不是升到 Lv.10 才發現沒飯可吃。
	var target := int(b.get("level", 0))
	if level < preview_from_level and level < target - 2:
		return {}

	var items: Array[Dictionary] = []
	var ready := true
	var req: Dictionary = b.get("require", {})
	for key: Variant in req.keys():
		var need := int(req[key])
		var have := _count_resource(str(key))
		if have < need:
			ready = false
		items.append({
			"kind": "resource",
			"id": str(key),
			"name": _resource_name(str(key)),
			"need": need,
			"have": have,
		})

	var dish: Dictionary = b.get("dish", {})
	if not dish.is_empty() and int(dish.get("count", 0)) > 0:
		var dish_id := str(dish.get("id", ""))
		var need := int(dish.get("count", 0))
		var have := _cooked_count(dish_id)
		if have < need:
			ready = false
		items.append({
			"kind": "dish",
			"id": dish_id,
			"name": _resource_name(dish_id),
			"need": need,
			"have": have,
		})

	return {
		"level": int(b.get("level", 0)),
		"current_level": level,
		"can_break": level >= int(b.get("level", 0)),
		"ready": ready and level >= int(b.get("level", 0)),
		"items": items,
		"look": str(b.get("look", "")),
	}


## 執行突破。沒到等級或材料不足都會失敗。
func do_breakthrough() -> Dictionary:
	var b := next_breakthrough()
	if b.is_empty():
		return {"ok": false, "reason": "沒有可突破的節點"}
	var need_level := int(b.get("level", 0))
	if level < need_level:
		return {"ok": false, "reason": "等級不足（需要 Lv.%d）" % need_level}
	if claimed.has(need_level):
		return {"ok": false, "reason": "已突破"}

	# 先檢查全部材料，避免扣一半
	var req: Dictionary = b.get("require", {})
	var costs: Dictionary = {}
	for key: Variant in req.keys():
		costs[str(key)] = int(req[key])
	# 料理不算背包資源（同一道菜做幾份記在 CookingSystem），
	# 所以材料和料理要分開檢查、分開扣。
	var dish: Dictionary = b.get("dish", {})
	var dish_id := str(dish.get("id", ""))
	var dish_count := int(dish.get("count", 0)) if not dish.is_empty() else 0

	if _gm == null:
		return {"ok": false, "reason": "GameManager 未就緒"}
	if not bool(_gm.call("has_resources", costs)):
		return {"ok": false, "reason": "材料不足"}
	if dish_count > 0 and _cooked_count(dish_id) < dish_count:
		return {"ok": false, "reason": "料理不足（%s 需要 %d 份）" % [_resource_name(dish_id), dish_count]}

	for key: Variant in costs.keys():
		if not bool(_gm.call("spend_resource", str(key), int(costs[key]))):
			return {"ok": false, "reason": "扣除 %s 失敗" % str(key)}
	if dish_count > 0:
		var cook := get_node_or_null("/root/CookingSystem")
		if cook == null or not bool(cook.call("spend_cooked", dish_id, dish_count)):
			return {"ok": false, "reason": "扣除料理失敗"}

	claimed[need_level] = true
	var reward: Dictionary = b.get("reward", {})
	for key: Variant in reward.keys():
		bonus_stats[str(key)] = float(bonus_stats.get(str(key), 0.0)) + float(reward[key])

	# 大突破解鎖進階外觀（王冠、光環之類）。純視覺，不影響戰力。
	var look := str(b.get("look", ""))
	if not look.is_empty() and not looks.has(look):
		looks.append(look)
		looks_changed.emit(looks.duplicate())

	_dirty()
	_apply_bonus_to_gm()
	_refresh_preview()
	breakthrough_done.emit(need_level, reward.duplicate(true))
	return {"ok": true, "level": need_level, "reward": reward}


## 突破累積的永久屬性（GameManager 會疊進戰鬥屬性）。
func get_breakthrough_bonus() -> Dictionary:
	return bonus_stats.duplicate(true)


func _apply_bonus_to_gm() -> void:
	if _gm == null:
		return
	# GameManager 沒有獨立的「重算」入口，屬性是每次查詢時現算；
	# 這裡只要發一次變更訊號，UI 就會拿到新的戰力。
	if _gm.has_signal("combat_stats_changed"):
		_gm.emit_signal("combat_stats_changed", _gm.call("get_player_combat_stats"))


func _refresh_preview() -> void:
	breakthrough_preview_changed.emit(get_preview())


## 預告中的突破料理需求（給「前往製作」跳轉用）。
## 回 {recipe_id, need, have, unlocked}；沒有料理需求時回空字典。
func get_breakthrough_dish_need() -> Dictionary:
	var b := next_breakthrough()
	if b.is_empty():
		return {}
	# 只有在「預告已顯示」時才算保留量。還沒預告就把料理鎖住，
	# 玩家會在 Lv.3 發現食物欄突然餵不動，卻沒有任何畫面上的理由。
	if get_preview().is_empty():
		return {}
	var dish: Dictionary = b.get("dish", {})
	if dish.is_empty():
		return {}
	var dish_id := str(dish.get("id", ""))
	var need := int(dish.get("count", 0))
	if dish_id.is_empty() or need <= 0:
		return {}
	var cook := get_node_or_null("/root/CookingSystem")
	var unlocked := false
	var have := 0
	if cook != null:
		unlocked = bool(cook.call("is_unlocked", dish_id))
		have = int(cook.call("get_cooked_count", dish_id))
	return {
		"recipe_id": dish_id,
		"need": need,
		"have": have,
		"unlocked": unlocked,
	}


# ---------------------------------------------------------------------------
# 工具
# ---------------------------------------------------------------------------

func _count_resource(id: String) -> int:
	if _gm == null:
		return 0
	var inv: Dictionary = _gm.get("inventory") as Dictionary
	if inv.is_empty():
		return 0
	return maxi(0, int(inv.get(id, 0)))


## 已做出幾份某道料理（記在 CookingSystem，不是背包）。
func _cooked_count(recipe_id: String) -> int:
	var cook := get_node_or_null("/root/CookingSystem")
	if cook == null or not cook.has_method("get_cooked_count"):
		return 0
	return int(cook.call("get_cooked_count", recipe_id))


func _resource_name(id: String) -> String:
	# 料理不在 resources.json（它是「做過幾份」而不是背包資源），
	# 名字要向 CookingSystem 的配方表拿，否則會直接顯示 recipe_slime_jelly 這種 id。
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null and cook.has_method("get_recipe"):
		var recipe: Dictionary = cook.call("get_recipe", id) as Dictionary
		var rname := str(recipe.get("name", ""))
		if not rname.is_empty():
			return rname

	var db := get_node_or_null("/root/ResourceDB")
	if db != null and db.has_method("name_of"):
		var n := str(db.call("name_of", id))
		if not n.is_empty():
			return n
	return id


func _dirty() -> void:
	if _gm != null and _gm.has_method("mark_dirty"):
		_gm.call("mark_dirty")


# ---------------------------------------------------------------------------
# 體型成長
# ---------------------------------------------------------------------------

## 餵食料理給的體型經驗。被 CookingSystem.collect_slot() 呼叫。
func add_shape_exp(amount: float, _source: String = "") -> Dictionary:
	if amount <= 0.0:
		return {"ok": false, "reason": "沒有體型經驗"}
	var before := get_body_scale()
	shape_exp = minf(shape_exp_full, shape_exp + amount)
	var after := get_body_scale()
	_dirty()
	shape_changed.emit(after, get_weight_kg(), shape_exp)
	return {"ok": true, "scale": after, "grew": after > before + 0.0001, "exp": shape_exp,
		"gain": amount}


## 目前體型倍率：等級貢獻（滿級給 level_scale_span）＋餵食貢獻。
func get_body_scale() -> float:
	var level_ratio := 0.0
	if max_level > 1:
		level_ratio = clampf(float(level - 1) / float(max_level - 1), 0.0, 1.0)
	var feed_ratio := clampf(shape_exp / shape_exp_full, 0.0, 1.0)
	var scale := scale_min + level_scale_span * level_ratio + feed_scale_span * feed_ratio
	return clampf(scale, scale_min, scale_max)


## 給玩家看的體重（用體積感換算，不是真物理）。
func get_weight_kg() -> float:
	var s := get_body_scale()
	return base_weight_kg * s * s * s


## 體型資訊（史萊姆分頁顯示）。
func get_body_info() -> Dictionary:
	return {
		"scale": get_body_scale(),
		"scale_percent": int(round(get_body_scale() * 100.0)),
		"weight_kg": get_weight_kg(),
		"shape_exp": shape_exp,
		"shape_exp_full": shape_exp_full,
		"ratio": clampf(shape_exp / shape_exp_full, 0.0, 1.0),
		## 體型總進度（1.0 → 1.8 之間走了多少）：玩家看的是「總共多大」，
		## 只看餵食比例會出現「條滿了但倍率只有 1.6x」的矛盾。
		"scale_ratio": clampf(
			(get_body_scale() - scale_min) / maxf(0.001, scale_max - scale_min), 0.0, 1.0),
		"scale_min": scale_min,
		"scale_max": scale_max,
		"looks": looks.duplicate(),
	}


func has_look(look_id: String) -> bool:
	return looks.has(look_id)


## 外觀顯示名稱；資料沒寫就回 id，UI 不會出現空字串。
func look_name(look_id: String) -> String:
	if look_id.is_empty():
		return ""
	return str(look_names.get(look_id, look_id))


# ---------------------------------------------------------------------------
# 存檔
# ---------------------------------------------------------------------------

func _on_game_loaded() -> void:
	_restore_from_save()


func _on_game_saving() -> void:
	_push_save_section()


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary

	level = clampi(int(_num(section, "level", 1.0)), 1, max_level)
	exp = maxi(0, int(_num(section, "exp", 0.0)))

	claimed.clear()
	var raw_claimed: Variant = section.get("claimed", [])
	if typeof(raw_claimed) == TYPE_ARRAY:
		for item: Variant in (raw_claimed as Array):
			claimed[int(float(item))] = true

	bonus_stats.clear()
	var raw_bonus: Variant = section.get("bonus", {})
	if typeof(raw_bonus) == TYPE_DICTIONARY:
		for key: Variant in (raw_bonus as Dictionary).keys():
			bonus_stats[str(key)] = _num(raw_bonus, key, 0.0)

	shape_exp = clampf(_num(section, "shape_exp", 0.0), 0.0, shape_exp_full)
	looks.clear()
	var raw_looks: Variant = section.get("looks", [])
	if typeof(raw_looks) == TYPE_ARRAY:
		for item: Variant in (raw_looks as Array):
			var look := str(item)
			if not look.is_empty() and not looks.has(look):
				looks.append(look)

	_apply_bonus_to_gm()
	shape_changed.emit(get_body_scale(), get_weight_kg(), shape_exp)
	looks_changed.emit(looks.duplicate())
	level_changed.emit(level, exp, exp_to_next())
	_refresh_preview()


func _push_save_section() -> void:
	if _gm == null:
		return
	var claimed_list: Array = []
	for k: Variant in claimed.keys():
		claimed_list.append(int(k))
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"level": level,
		"exp": exp,
		"claimed": claimed_list,
		"bonus": bonus_stats.duplicate(true),
		"shape_exp": shape_exp,
		"looks": looks.duplicate(),
	})
