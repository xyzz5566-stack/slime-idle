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
signal job_changed(job_id: String)
signal job_prompt_requested()
signal run_skills_changed(skills: Dictionary)

const CONFIG_PATH: String = "res://data/slime_level.json"
const SAVE_SECTION_ID: String = "slime_level"
## 轉職資料（Lv.10 突破後解鎖）。職業本身不改存檔結構，只多一個 job_id。
const JOBS_PATH: String = "res://data/jobs.json"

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

## --- 轉職（Lv.10 突破後）-----------------------------------------------------
## "none" = 未轉職。只存 id，數值一律從 data/jobs.json 現查，
## 這樣調平衡不必改存檔，也不會出現「舊存檔帶著舊倍率」的鬼故事。
var job_id: String = "none"
## 曾經轉職過的職業（圖鑑永久解鎖靠這份）。重置職業不會刪，
## 這正是 owner 要求的「重置絕不清圖鑑」的資料基礎。
var job_history: Array[String] = []
var jobs: Dictionary = {}          ## id -> 職業設定
var job_order: Array[String] = []
var job_unlock_level: int = 10
var job_reset_cost: int = 50
var skill_max_level: int = 5
var draft_choices: int = 3
var job_weight_bonus: float = 0.4
## 已經選過職業、該次的轉職彈窗要不要彈。存檔會記，避免每次登入都擋畫面。
var job_prompt_pending: bool = false
## 本場戰鬥抽到的技能等級：skill_id -> level（1..5）。戰鬥結束清空。
var run_skills: Dictionary = {}

var _rng := RandomNumberGenerator.new()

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
	_rng.randomize()
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	_load_jobs()
	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", Callable(self, "_on_game_loaded"))
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", Callable(self, "_on_game_saving"))
		# GameManager 若已載入完（正常開機順序），先還原一次。
		# 注意方法名是 is_game_ready()：原本寫成不存在的 is_save_loaded()，
		# 導致 has_method 永遠 false，而 game_loaded 早在 GameManager._ready()
		# 就發完了（那時這支還沒 connect）——結果等級／經驗／職業每次重開都歸零。
		if _gm.has_method("is_game_ready") and bool(_gm.call("is_game_ready")):
			_restore_from_save()


## 讀 data/jobs.json。讀不到就讓 jobs 維持空：所有職業查詢都會安全回空值，
## 遊戲其餘部分照常運作（寧可沒轉職，也不要整個存檔載不進來）。
func _load_jobs() -> void:
	jobs.clear()
	job_order.clear()
	if not FileAccess.file_exists(JOBS_PATH):
		push_warning("SlimeLevelSystem: 找不到 %s，轉職功能停用" % JOBS_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(JOBS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SlimeLevelSystem: %s 解析失敗" % JOBS_PATH)
		return
	var data: Dictionary = parsed

	var rules: Variant = data.get("_rules", {})
	if typeof(rules) == TYPE_DICTIONARY:
		var r: Dictionary = rules as Dictionary
		job_unlock_level = maxi(1, int(_num(r, "unlock_level", float(job_unlock_level))))
		job_reset_cost = maxi(0, int(_num(r, "reset_cost_hearts", float(job_reset_cost))))
		skill_max_level = maxi(1, int(_num(r, "skill_max_level", float(skill_max_level))))
		draft_choices = maxi(1, int(_num(r, "draft_choices", float(draft_choices))))
		job_weight_bonus = maxf(0.0, _num(r, "job_weight_bonus", job_weight_bonus))

	var list: Variant = data.get("jobs", [])
	if typeof(list) != TYPE_ARRAY:
		return
	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var job: Dictionary = item as Dictionary
		var jid := str(job.get("id", ""))
		if jid.is_empty() or jobs.has(jid):
			continue
		jobs[jid] = job.duplicate(true)
		job_order.append(jid)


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
	# 圖鑑套裝【全職制霸】：戰鬥經驗 +10%。
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("get_stat_modifiers"):
		var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		var exp_pct := _num(cm, "battle_exp_percent", 0.0)
		if exp_pct > 0.0:
			gain = int(round(float(gain) * (1.0 + exp_pct)))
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

	# Lv.10 大突破完成 → 該問轉職了。旗標存檔，重登不會重複問，
	# 但還沒選職業時主頁會一直掛著「選擇職業」提示（不會消失無蹤）。
	if need_level == job_unlock_level and not has_job():
		job_prompt_pending = true
		_dirty()

	_apply_bonus_to_gm()
	_refresh_preview()
	breakthrough_done.emit(need_level, reward.duplicate(true))
	# 讓 UI 在同一幀就知道「該彈轉職視窗了」，不必自己去輪詢旗標。
	if job_prompt_pending:
		job_prompt_requested.emit()
	return {"ok": true, "level": need_level, "reward": reward, "job_prompt": job_prompt_pending}


## 突破累積的永久屬性（GameManager 會疊進戰鬥屬性）。
func get_breakthrough_bonus() -> Dictionary:
	return bonus_stats.duplicate(true)


# ============================================================================
# 轉職（Lv.10 突破）
# ============================================================================

func get_job(job_id_filter: String = "") -> Dictionary:
	var jid := job_id_filter if not job_id_filter.is_empty() else job_id
	var job: Variant = jobs.get(jid, {})
	if typeof(job) != TYPE_DICTIONARY:
		return {}
	return (job as Dictionary).duplicate(true)


func get_jobs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for jid: String in job_order:
		var job: Variant = jobs.get(jid, {})
		if typeof(job) == TYPE_DICTIONARY:
			out.append((job as Dictionary).duplicate(true))
	return out


func has_job() -> bool:
	return job_id != "none" and jobs.has(job_id)


## 能不能轉職：要過 Lv.10 那道突破，而且目前還是 none。
func can_choose_job() -> Dictionary:
	if has_job():
		return {"ok": false, "reason": "已經轉職過了"}
	if level < job_unlock_level:
		return {"ok": false, "reason": "需要 Lv.%d" % job_unlock_level}
	if not bool(claimed.get(job_unlock_level, false)):
		return {"ok": false, "reason": "需要先完成 Lv.%d 突破" % job_unlock_level}
	if jobs.is_empty():
		return {"ok": false, "reason": "職業資料未載入"}
	return {"ok": true, "reason": ""}


## 選職業。數值不寫進角色身上，只換 job_id：
## 屬性一律由 GameManager.get_player_combat_stats() 現查職業被動，
## 這樣切職業／重置都不會出現「加兩次」或「沒清掉」的疊加問題。
func choose_job(new_job_id: String) -> Dictionary:
	if not jobs.has(new_job_id):
		return {"ok": false, "reason": "沒有這個職業"}
	var gate := can_choose_job()
	# 重置後是「none → 新職業」，同樣走這條；已轉職時只有 reset_job 能換。
	if not bool(gate.get("ok", false)):
		return {"ok": false, "reason": str(gate.get("reason", "現在不能轉職"))}

	job_id = new_job_id
	if not job_history.has(new_job_id):
		job_history.append(new_job_id)
	job_prompt_pending = false
	_grant_job_headgear(new_job_id)
	_apply_bonus_to_gm()
	if _gm != null:
		_gm.call("mark_dirty")
	job_changed.emit(job_id)
	return {"ok": true, "job_id": job_id, "job": get_job()}


## 轉職時發放該職業的專屬頭飾。
## 為什麼一定要做：`jobs.json` 的 `headgear` 是「中文品名」，
## 佩戴要的是 `cosmetics.json` 的外觀 id。只寫在資料裡等於
## 「職業說明寫著送頭盔，玩家卻在徽章頁找不到」——實際踩過的 bug。
## 舊存檔在 _restore_from_save() 補發，不必等玩家重轉一次。
func _grant_job_headgear(jid: String) -> void:
	if _gm == null or jid.is_empty():
		return
	var job: Variant = jobs.get(jid, {})
	if typeof(job) != TYPE_DICTIONARY:
		return
	var hat := str((job as Dictionary).get("headgear_id", ""))
	if hat.is_empty():
		return
	if _gm.has_method("unlock_cosmetic"):
		_gm.call("unlock_cosmetic", hat)


## 重置職業：扣愛心幣後把 job_id 設回 none，等玩家重新選。
## 這裡不直接開彈窗（那是 UI 的事），只回結果讓 UI 接著開。
func reset_job() -> Dictionary:
	if not has_job():
		return {"ok": false, "reason": "目前沒有職業可重置"}
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var cost := effective_reset_cost()
	if not bool(_gm.call("has_resources", {"heart_coins": cost})):
		return {"ok": false, "reason": "愛心幣不足（需要 %d）" % cost}
	if not bool(_gm.call("spend_resource", "heart_coins", cost)):
		return {"ok": false, "reason": "扣款失敗"}

	job_id = "none"
	_apply_bonus_to_gm()
	_gm.call("mark_dirty")
	job_changed.emit(job_id)
	return {"ok": true, "spent": cost}


# ----------------------------------------------------------------------------
# 戰鬥三選一技能池（肉鴿式，單場內升級）
# ----------------------------------------------------------------------------

## 抽出本次升級的候選技能（1～3 個）。
## 規則：
##   - 已在場上的技能再抽到 → 自動 +1 級（由 pick_skill 處理）
##   - 已滿級（skill_max_level）的不再出現
##   - 當前職業的 3 個專屬技能權重 ×(1 + job_weight_bonus)
func draft_skills(count: int = -1) -> Array[Dictionary]:
	var pool := _skill_pool()
	if pool.is_empty():
		return []
	var want := count if count > 0 else draft_choices
	var picked: Array[Dictionary] = []

	# 用「複製一份權重表、抽掉就刪」的方式做無重複加權抽樣，
	# 比「抽到重複就重抽」穩定：池子很小時後者會退化成無限迴圈。
	var weights: Dictionary = {}
	for entry: Dictionary in pool:
		var sid := str(entry.get("id", ""))
		var lvl := int(run_skills.get(sid, 0))
		if lvl >= skill_max_level:
			continue
		weights[sid] = float(entry.get("weight", 1.0))

	while picked.size() < want and not weights.is_empty():
		var total := 0.0
		for key: Variant in weights.keys():
			total += float(weights[key])
		if total <= 0.0:
			break
		var roll := _rng.randf() * total
		var chosen := ""
		for key: Variant in weights.keys():
			roll -= float(weights[key])
			if roll <= 0.0:
				chosen = str(key)
				break
		if chosen.is_empty():
			# 浮點誤差導致沒取到：退而拿最後一個，避免卡住。
			chosen = str(weights.keys()[weights.size() - 1])
		weights.erase(chosen)

		var entry := _skill_entry(chosen)
		if entry.is_empty():
			continue
		var next_level := int(run_skills.get(chosen, 0)) + 1
		picked.append({
			"id": chosen,
			"name": str(entry.get("name", chosen)),
			"tag": str(entry.get("tag", "")),
			"desc": str(entry.get("desc", "")),
			"job_id": str(entry.get("job_id", "")),
			"level": mini(next_level, skill_max_level),
			"is_new": next_level == 1,
			"is_job_skill": not str(entry.get("job_id", "")).is_empty() 				and str(entry.get("job_id", "")) == job_id,
			"levels": (entry.get("levels", []) as Array).duplicate(true),
		})
	return picked


## 選一個技能：沒學過 → Lv.1；學過 → +1（上限 skill_max_level）。
func pick_skill(skill_id: String) -> Dictionary:
	if skill_id.is_empty():
		return {"ok": false, "reason": "沒有指定技能"}
	var entry := _skill_entry(skill_id)
	if entry.is_empty():
		return {"ok": false, "reason": "沒有這個技能"}
	var current := int(run_skills.get(skill_id, 0))
	if current >= skill_max_level:
		return {"ok": false, "reason": "已滿級", "level": current}
	run_skills[skill_id] = current + 1
	run_skills_changed.emit(run_skills.duplicate(true))
	return {"ok": true, "id": skill_id, "level": current + 1}


## 本場已學技能的完整數值（給 UI 顯示與戰鬥折算用）。
func get_run_skills() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sid: Variant in run_skills.keys():
		var id := str(sid)
		var entry := _skill_entry(id)
		if entry.is_empty():
			continue
		var lvl := clampi(int(run_skills[id]), 1, skill_max_level)
		var levels: Array = entry.get("levels", []) as Array
		var data: Dictionary = {}
		if lvl - 1 < levels.size() and typeof(levels[lvl - 1]) == TYPE_DICTIONARY:
			data = (levels[lvl - 1] as Dictionary).duplicate(true)
		out.append({
			"id": id,
			"name": str(entry.get("name", id)),
			"tag": str(entry.get("tag", "")),
			"job_id": str(entry.get("job_id", "")),
			"level": lvl,
			"max_level": skill_max_level,
			"data": data,
		})
	return out


## 本場技能折算成戰鬥數值。現有戰鬥是「逐秒模擬、以 DPS 為主」的模型，
## 沒有實體彈道與敵人座標，所以這裡把每個技能的實際效果換算成等效的
## DPS／減傷／攻速／掉落倍率：
##   dps        每秒額外傷害（以攻擊力倍率表示，最後乘上 atk）
##   damage_reduction  等效減傷（冰緩、擊退、暈眩換算）
##   atk_speed  攻速加成（含金幣光環）
##   loot_mult  掉落倍率（含煉金賞金）
## 這樣技能在戰鬥裡「真的有作用」，而不是只躺在面板上。
func get_run_skill_modifiers(atk: float = 0.0, atk_speed: float = 1.0) -> Dictionary:
	var out: Dictionary = {
		"dps_bonus": 0.0,
		"damage_reduction": 0.0,
		"atk_speed_percent": 0.0,
		"loot_mult": 1.0,
		"lifesteal_percent": 0.0,
	}
	if run_skills.is_empty():
		return out

	# 魔力共鳴：元素技能冷卻 −15%、元素傷害 +20%。只有法師吃到。
	var mods := get_job_modifiers()
	var elem_bonus := 1.0 + maxf(0.0, _num(mods, "element_damage_percent", 0.0))
	var cdr := clampf(_num(mods, "cooldown_reduction", 0.0), 0.0, 0.9)
	var attack := maxf(0.001, atk if atk > 0.0 else 1.0)
	var speed := maxf(0.01, atk_speed)

	for item: Dictionary in get_run_skills():
		var data: Dictionary = item.get("data", {}) as Dictionary
		var lvl := int(item.get("level", 1))
		var raw_id := str(item.get("id", ""))

		match raw_id:
			"spinning_shield":
				# 盾牌環繞：每 0.5 秒一次接觸傷害 × 盾牌數量。
				var shields := float(_num(data, "shields", 1.0))
				var pct := _num(data, "atk_percent", 0.6)
				out["dps_bonus"] += float(_num(data, "shields", 1.0)) * pct * 2.0
				out["damage_reduction"] = minf(0.4,
					_read_num(out, "damage_reduction") + 0.03 * shields)
			"thorns_nova":
				var pct2 := _num(data, "atk_percent", 0.8) * elem_bonus
				var cd := maxf(0.2, _num(data, "cooldown", 1.5) * (1.0 - cdr))
				out["dps_bonus"] += pct2 / cd
				if _num(data, "stun", 0.0) > 0.0:
					out["damage_reduction"] = minf(0.5,
						_read_num(out, "damage_reduction") + 0.05)
			"vampiric_cleave":
				var pct3 := _num(data, "atk_percent", 1.5)
				var itv := maxf(0.2, _num(data, "interval", 3.5))
				out["dps_bonus"] += pct3 / itv
				out["lifesteal_percent"] = _read_num(out, "lifesteal_percent") 					+ _num(data, "heal_percent", 0.015)
			"chain_lightning":
				# 每 3 次普攻一發，彈跳次數 × 每次傷害。
				var bounces := float(_num(data, "bounces", 3.0))
				var per := _num(data, "atk_percent", 0.9) * elem_bonus
				out["dps_bonus"] += bounces * per * speed / 3.0
			"frost_nova":
				var pct4 := _num(data, "atk_percent", 1.2) * elem_bonus
				var cd2 := maxf(0.2, _num(data, "cooldown", 6.0) * (1.0 - cdr))
				out["dps_bonus"] += pct4 / cd2
				# 減速 → 敵人打得更慢 → 等效減傷。
				out["damage_reduction"] = minf(0.5,
					_read_num(out, "damage_reduction") + _num(data, "slow", 0.3) * 0.2)
			"explosive_fireball", "time_bomb", "auto_turret":
				var pct5 := _num(data, "atk_percent", 1.4) * elem_bonus
				var cd3 := maxf(0.2, _num(data, "cooldown", 3.0) * (1.0 - cdr))
				if raw_id == "time_bomb":
					cd3 = maxf(0.2, _num(data, "interval", 4.0))
					pct5 *= float(_num(data, "bombs", 1.0))
				elif raw_id == "auto_turret":
					# 砲台：數量 × 射速 × 每發傷害。
					out["dps_bonus"] += float(_num(data, "turrets", 1.0)) 						* _num(data, "rate", 2.0) * pct5
					continue
				out["dps_bonus"] += pct5 / cd3
			"alchemy_bounty":
				out["atk_speed_percent"] = _read_num(out, "atk_speed_percent") 					+ _num(data, "atk_speed", 0.0)
				out["loot_mult"] *= 1.0 + _num(data, "drop_bonus", 0.0)
			_:
				pass
	return out


func _read_num(source: Dictionary, key: String, fallback: float = 0.0) -> float:
	return _num(source, key, fallback)


func clear_run_skills() -> void:
	if run_skills.is_empty():
		return
	run_skills.clear()
	run_skills_changed.emit({})


## 攤平成一份 {id: {..., weight}}，附上職業標記與最終權重。
func _skill_pool() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in _skill_entries():
		var sid := str(entry.get("id", ""))
		if sid.is_empty():
			continue
		var owner_job := str(entry.get("job_id", ""))
		var weight := 1.0
		# 只有「當前職業」的專屬技能吃加成；其他職業的技能仍抽得到，
		# 但維持 1.0 權重（owner 明確要求「流派混搭可以，但不該被主導」）。
		if not owner_job.is_empty() and owner_job == job_id:
			weight *= (1.0 + job_weight_bonus)
		var copy := entry.duplicate(true)
		copy["weight"] = weight
		out.append(copy)
	return out


func _skill_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for jid: String in job_order:
		var job: Variant = jobs.get(jid, {})
		if typeof(job) != TYPE_DICTIONARY:
			continue
		var skills: Variant = (job as Dictionary).get("skills", [])
		if typeof(skills) != TYPE_ARRAY:
			continue
		for item: Variant in (skills as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = (item as Dictionary).duplicate(true)
			entry["job_id"] = jid
			out.append(entry)
	return out


func _skill_entry(skill_id: String) -> Dictionary:
	for entry: Dictionary in _skill_entries():
		if str(entry.get("id", "")) == skill_id:
			return entry
	return {}


## 重置費用（實際要扣的金額）。成就「三冠王冠」會永久減半，
## UI 與扣款都必須呼叫這支，否則按鈕顯示 50 實際扣 25 會被告。
func effective_reset_cost() -> int:
	var base := job_reset_cost
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null and ach.has_method("has_perk"):
		if bool(ach.call("has_perk", "job_reset_half")):
			return int(ceil(float(base) * 0.5))
	return base


## 後場產出倍率（冒險工匠的尋寶直覺）。三系統共用這一個函式，
## 不各自複製一份判斷，才不會哪天改平衡只改到一半。
func get_backfield_mult() -> float:
	var mods := get_job_modifiers()
	var mult := 1.0 + maxf(0.0, _num(mods, "backfield_percent", 0.0))
	# 成就【機械新星】永久後場 +2%。
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null and ach.has_method("has_perk") and bool(ach.call("has_perk", "backfield_2")):
		mult += 0.02
	return mult


## 職業被動 → 屬性換算。這是唯一入口：GameManager 呼叫，UI 不自己算。
## 回傳 {max_hp_percent, battle_material_percent, backfield_percent,
##       cooldown_reduction, element_damage_percent, shield: {...}}
func get_job_modifiers() -> Dictionary:
	var out: Dictionary = {
		"max_hp_percent": 0.0,
		"battle_material_percent": 0.0,
		"backfield_percent": 0.0,
		"cooldown_reduction": 0.0,
		"element_damage_percent": 0.0,
		"shield": {},
	}
	if not has_job():
		return out
	var passive: Variant = (jobs[job_id] as Dictionary).get("passive", {})
	if typeof(passive) != TYPE_DICTIONARY:
		return out
	var p: Dictionary = passive as Dictionary

	out["max_hp_percent"] = maxf(0.0, _num(p, "max_hp_percent", 0.0))
	out["battle_material_percent"] = maxf(0.0, _num(p, "battle_material_percent", 0.0))
	out["backfield_percent"] = maxf(0.0, _num(p, "backfield_percent", 0.0))
	out["cooldown_reduction"] = clampf(_num(p, "cooldown_reduction", 0.0), 0.0, 0.9)
	out["element_damage_percent"] = maxf(0.0, _num(p, "element_damage_percent", 0.0))

	var chance := _num(p, "shield_chance", 0.0)
	if chance > 0.0:
		out["shield"] = {
			"chance": clampf(chance, 0.0, 1.0),
			"percent": maxf(0.0, _num(p, "shield_percent", 0.0)),
			"cooldown": maxf(0.0, _num(p, "shield_cooldown", 0.0)),
		}
	return out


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

	# 職業：存檔只信「這個 id 還在資料檔裡」，否則退回 none。
	# 舊存檔沒有這個欄位 → none，玩家下次突破 Lv.10 才會被問。
	var saved_job := str(section.get("job_id", "none"))
	job_id = saved_job if jobs.has(saved_job) else "none"
	job_history.clear()
	var raw_history: Variant = section.get("job_history", [])
	if typeof(raw_history) == TYPE_ARRAY:
		for item: Variant in (raw_history as Array):
			var hid := str(item)
			if jobs.has(hid) and not job_history.has(hid):
				job_history.append(hid)
	# 舊存檔沒有歷史欄位：至少把「現在的職業」補進去，不讓圖鑑突然變空。
	if job_id != "none" and not job_history.has(job_id):
		job_history.append(job_id)
	# 舊存檔（職業系統上線前就轉過職）不會有頭飾：讀檔時補發一次。
	if job_id != "none":
		_grant_job_headgear(job_id)
	job_prompt_pending = bool(section.get("job_prompt_pending", false)) and job_id == "none"
	run_skills.clear()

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
		"job_id": job_id,
		"job_history": job_history.duplicate(),
		"job_prompt_pending": job_prompt_pending,
		"claimed": claimed_list,
		"bonus": bonus_stats.duplicate(true),
		"shape_exp": shape_exp,
		"looks": looks.duplicate(),
	})
