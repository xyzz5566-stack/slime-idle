extends Node

## ============================================================================
## GuideSystem.gd — 新手主線引導（8 步）
##
## 為什麼要這個：TutorialSystem 只負責「解鎖系統」，玩家解鎖完還是不知道
## 下一步該做什麼。這裡給一條明確主線：釣魚 → 農場 → 烹飪 → 強化 →
## 戰鬥 → 挖礦 → 圖鑑 → 養成，每一步都顯示標題、進度、獎勵與目標分頁。
##
## 設計原則：
##   1. 步驟全部在 data/guide.json，程式不寫死數字。
##   2. 進度直接問各系統既有計數，不靠 UI 回報（手動／掛機／離線都算）。
##   3. 領取獎勵才推進下一步；獎勵只給愛心幣（金幣只能由戰鬥產出）。
##   4. 舊存檔：載入後第一次 refresh 會把已達標的步驟一次補完並補發獎勵，
##      不叫老玩家回頭重釣 3 條魚。
## ============================================================================

signal guide_changed()
signal step_completed(step: Dictionary)
signal step_advanced(step: Dictionary)

const CONFIG_PATH: String = "res://data/guide.json"
const SAVE_SECTION_ID: String = "guide"

## 目標分頁 ID 對照：步驟資料用語意名稱，UI 用實際頁面 id。
const PAGE_IDS: Dictionary = {
	"fishing": "fish",
	"farm": "homestead",
	"cooking": "cook",
	"battle": "stage",
	"mining": "mine",
	"home": "home",
}

var steps: Array[Dictionary] = []
## step_id -> true（已領獎並推進）
var completed: Dictionary = {}
## 歷史手動出戰場數（StageSystem 只記「今天」，跨日會歸零，這裡存累計）
var manual_battles: int = 0
## 上次看到的今日手動場數，用來偵測跨日與增量
var _last_manual_today: int = 0

var _gm: Node = null
var _loaded: bool = false


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	_restore_from_save()
	if _gm != null:
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _on_game_loaded)
	_loaded = true
	# 舊存檔：一載入就把已達標的步驟補完（不重複發獎，靠 completed 去重）。
	refresh()


# ============================================================================
# 設定／存檔
# ============================================================================

func _load_config() -> void:
	steps.clear()
	var config: Dictionary = {}
	if FileAccess.file_exists(CONFIG_PATH):
		var text := FileAccess.get_file_as_string(CONFIG_PATH)
		var parsed: Variant = JSON.parse_string(text)
		if typeof(parsed) == TYPE_DICTIONARY:
			config = parsed
	var raw_steps: Variant = config.get("steps", [])
	if typeof(raw_steps) != TYPE_ARRAY:
		return
	for raw: Variant in (raw_steps as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var step: Dictionary = (raw as Dictionary).duplicate(true)
		if str(step.get("id", "")).is_empty():
			continue
		steps.append(step)


func _on_game_saving() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"completed": completed.duplicate(),
		"manual_battles": manual_battles,
	})


func _on_game_loaded() -> void:
	_restore_from_save()
	refresh()


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary
	if section.is_empty():
		return
	var done: Variant = section.get("completed", {})
	if typeof(done) == TYPE_DICTIONARY:
		completed = (done as Dictionary).duplicate()
	manual_battles = maxi(0, int(section.get("manual_battles", 0)))


# ============================================================================
# 查詢 API
# ============================================================================

## 當前步驟；全部領完回傳空字典。
func current_step() -> Dictionary:
	for step: Dictionary in steps:
		if not bool(completed.get(str(step.get("id", "")), false)):
			return step
	return {}


func current_title() -> String:
	var step := current_step()
	if step.is_empty():
		return "主線全部完成"
	return str(step.get("title", ""))


## 目標分頁 ID（fishing / farm / cooking / home / battle / mining）。
func current_page() -> String:
	return target_page_of(current_step())


func target_page_of(step: Dictionary) -> String:
	return str(step.get("page", ""))


## UI 實際頁面 id（fish / homestead / cook / stage / mine / home）。
func target_page_id_of(step: Dictionary) -> String:
	var page := target_page_of(step)
	return str(PAGE_IDS.get(page, page))


## {have, need, title, reward, page, done}
func current_progress() -> Dictionary:
	var step := current_step()
	if step.is_empty():
		return {"have": 1, "need": 1, "title": current_title(), "reward": {}, "page": "", "done": true}
	var need := maxi(1, int(step.get("target", 1)))
	var have := mini(_metric_value(str(step.get("metric", ""))), need)
	return {
		"have": have,
		"need": need,
		"title": str(step.get("title", "")),
		"reward": (step.get("reward", {}) as Dictionary).duplicate(true),
		"page": target_page_of(step),
		"done": bool(completed.get(str(step.get("id", "")), false)) or have >= need,
	}


func current_reward() -> Dictionary:
	var step := current_step()
	if step.is_empty():
		return {}
	return (step.get("reward", {}) as Dictionary).duplicate(true)


func progress_text() -> String:
	var p := current_progress()
	return "%d/%d" % [int(p["have"]), int(p["need"])]


func current_index() -> int:
	for i in range(steps.size()):
		if not bool(completed.get(str(steps[i].get("id", "")), false)):
			return i
	return steps.size()


func total_steps() -> int:
	return steps.size()


func is_done() -> bool:
	return not steps.is_empty() and current_step().is_empty()


# ============================================================================
# 推進 API
# ============================================================================

## 領取當前步驟獎勵並推進下一步。
## 條件未達或已全部完成都回 {ok:false, reason}。
func claim_and_advance() -> Dictionary:
	var step := current_step()
	if step.is_empty():
		return {"ok": false, "reason": "主線已全部完成"}
	var need := maxi(1, int(step.get("target", 1)))
	if _metric_value(str(step.get("metric", ""))) < need:
		return {"ok": false, "reason": "進度尚未達成"}

	var reward := _grant_reward(step)
	completed[str(step.get("id", ""))] = true
	if _gm != null:
		_gm.call("mark_dirty")
	step_completed.emit(step)
	var next := current_step()
	if not next.is_empty():
		step_advanced.emit(next)
	guide_changed.emit()
	return {
		"ok": true,
		"reward": reward,
		"next": next,
		"next_title": str(next.get("title", "")),
		"page": target_page_of(next),
		"finished": next.is_empty(),
	}


## 檢查並自動補完已達標的步驟（舊存檔載入時用；也會補發獎勵）。
func refresh() -> void:
	if steps.is_empty():
		return
	_sync_manual_battles()

	var changed := false
	for step: Dictionary in steps:
		var id := str(step.get("id", ""))
		if bool(completed.get(id, false)):
			continue
		var need := maxi(1, int(step.get("target", 1)))
		if _metric_value(str(step.get("metric", ""))) < need:
			break
		completed[id] = true
		_grant_reward(step)
		changed = true
		step_completed.emit(step)

	if changed:
		if _gm != null:
			_gm.call("mark_dirty")
		guide_changed.emit()


func _grant_reward(step: Dictionary) -> Dictionary:
	var reward: Dictionary = (step.get("reward", {}) as Dictionary).duplicate(true)
	if reward.is_empty() or _gm == null:
		return reward
	for key: Variant in reward.keys():
		var amount := int(reward[key])
		if amount > 0:
			_gm.call("add_resource", str(key), amount)
	return reward


## 測試／除錯用：全部標記完成（不發獎）。
func complete_all() -> void:
	for step: Dictionary in steps:
		completed[str(step.get("id", ""))] = true
	if _gm != null:
		_gm.call("mark_dirty")
	guide_changed.emit()


func reset_all() -> void:
	completed.clear()
	manual_battles = 0
	_last_manual_today = 0
	if _gm != null:
		_gm.call("mark_dirty")
	guide_changed.emit()


# ============================================================================
# 進度來源
# ============================================================================

## 手動出戰場數：StageSystem 只記當日，這裡累計。
func _sync_manual_battles() -> void:
	var stage := get_node_or_null("/root/StageSystem")
	if stage == null:
		return
	var today := maxi(0, int(stage.get("manual_fights_today")))
	if today > _last_manual_today:
		manual_battles += today - _last_manual_today
	elif today < _last_manual_today:
		# 跨日歸零：不算增量，只更新基準。
		pass
	_last_manual_today = today
	# 舊存檔：先前沒累計過，至少把今天打過的算進來。
	if manual_battles == 0 and today > 0:
		manual_battles = today


func _metric_value(metric: String) -> int:
	match metric:
		"fish_caught":
			var fishing := get_node_or_null("/root/FishingSystem")
			if fishing != null and fishing.has_method("get_total_fish_caught"):
				return int(fishing.call("get_total_fish_caught"))
			return 0
		"harvest_total":
			var farm := get_node_or_null("/root/HomesteadSystem")
			if farm != null:
				return int(farm.get("harvest_total"))
			return 0
		"cooked_lifetime":
			var cook := get_node_or_null("/root/CookingSystem")
			if cook != null and cook.has_method("get_cooked_lifetime"):
				return int(cook.call("get_cooked_lifetime"))
			return 0
		"breakthrough_count":
			var slime := get_node_or_null("/root/SlimeLevelSystem")
			if slime != null:
				var claimed: Variant = slime.get("claimed")
				if typeof(claimed) == TYPE_DICTIONARY:
					return (claimed as Dictionary).size()
			return 0
		"manual_battle":
			_sync_manual_battles()
			return manual_battles
		"max_depth":
			var mining := get_node_or_null("/root/MiningSystem")
			if mining != null and mining.has_method("get_max_depth_reached"):
				return int(mining.call("get_max_depth_reached"))
			return 0
		"food_codex":
			return _food_codex_count()
		"slime_level":
			var level_sys := get_node_or_null("/root/SlimeLevelSystem")
			if level_sys != null:
				return int(level_sys.get("level"))
			return 0
	return 0


## 美食圖鑑：只算已解鎖的「recipe:」條目（料理＝美食）。
func _food_codex_count() -> int:
	var codex := get_node_or_null("/root/CodexSystem")
	if codex == null:
		return 0
	var unlocked: Variant = codex.get("unlocked")
	if typeof(unlocked) != TYPE_DICTIONARY:
		return 0
	var n := 0
	for key: Variant in (unlocked as Dictionary).keys():
		if str(key).begins_with("recipe:") and bool((unlocked as Dictionary)[key]):
			n += 1
	return n
