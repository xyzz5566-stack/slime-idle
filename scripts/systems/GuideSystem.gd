extends Node

## ============================================================================
## GuideSystem.gd — 新手主線引導（8 步）
##
## 為什麼要這個：TutorialSystem 只負責「解鎖系統」，玩家解鎖完還是不知道
## 下一步該做什麼。這裡給一條明確主線：出海 → 農莊 → 料理 → 強化 →
## 戰鬥 → 探勘 → 圖鑑 → 養成，每一步都顯示標題、進度、獎勵與目標分頁。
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
## 教程模式或分頁解鎖狀態改變（UI 用來重畫底部導覽列）。
signal tabs_changed()

const CONFIG_PATH: String = "res://data/guide.json"
const SAVE_SECTION_ID: String = "guide"

## 教程模式："" 尚未選擇 / "newbie" 新手引導 / "skip" 跳過教程。
const MODE_UNSET: String = ""
const MODE_NEWBIE: String = "newbie"
const MODE_SKIP: String = "skip"

## 五個玩法分頁（home 視為主頁，永遠開放，不計入這五個）。
## key = 對外語意名稱，value = UIRoot 實際頁面 id。
const GAMEPLAY_TABS: Dictionary = {
	"battle": "stage",
	"fishing": "fish",
	"farm": "homestead",
	"cooking": "cook",
	"mining": "mine",
}
const TAB_TITLES: Dictionary = {
	"stage": "戰鬥",
	"fish": "出海",
	"homestead": "農莊",
	"cook": "料理",
	"mine": "探勘",
}
const HOME_TAB: String = "home"

## 自由探索（owner 2026-12-25 定案）：新手不再被鎖分頁。
## 教學仍然存在、仍然記錄進度，但「鎖住入口」改成「只提示」——
## 玩家可以自己中斷引導去亂逛，想回來再按左上 ↻ 叫出當前頁教學。
## 要恢復舊的強制解鎖流程時，把這個改成 false 即可（其餘程式不用動）。
const FREE_ROAM: bool = true

## 跳過教程的起步禮包。
const STARTER_PACK: Dictionary = {
	"gold": 300,
	"seed_wheat": 5,
}
const STARTER_BOMBS: int = 2
const STARTER_SPEARS: int = 5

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

## 教程模式（MODE_UNSET / MODE_NEWBIE / MODE_SKIP）。
var tutorial_mode: String = MODE_UNSET
## 已解鎖的分頁 id 集合（含 home）；跳過教程＝全部開放。
var unlocked_tabs: Dictionary = {}
## 最近一次新解鎖的分頁標題（給 UI 漸淡橫幅用，讀完即清）。
var _just_unlocked: Array[String] = []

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
		"tutorial_mode": tutorial_mode,
		"unlocked_tabs": unlocked_tabs.duplicate(),
	})


func _on_game_loaded() -> void:
	_restore_from_save()
	refresh()


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary
	if not section.is_empty():
		var done: Variant = section.get("completed", {})
		if typeof(done) == TYPE_DICTIONARY:
			completed = (done as Dictionary).duplicate()
		manual_battles = maxi(0, int(section.get("manual_battles", 0)))

	var mode := str(section.get("tutorial_mode", ""))
	var has_prior_progress := section.has("completed") or section.has("manual_battles") \
		or FileAccess.file_exists("user://savegame.dat")
	if mode != MODE_NEWBIE and mode != MODE_SKIP:
		# 舊存檔（或已存在存檔但沒有分流欄位）：視為跳過教程，全分頁解鎖。
		mode = MODE_SKIP if has_prior_progress else MODE_UNSET
	tutorial_mode = mode

	unlocked_tabs.clear()
	var tabs: Variant = section.get("unlocked_tabs", {})
	if typeof(tabs) == TYPE_DICTIONARY:
		for key: Variant in (tabs as Dictionary).keys():
			if bool((tabs as Dictionary)[key]):
				unlocked_tabs[str(key)] = true

	if tutorial_mode == MODE_SKIP:
		_unlock_all_tabs(false)
	elif tutorial_mode == MODE_NEWBIE:
		if unlocked_tabs.is_empty():
			unlocked_tabs[HOME_TAB] = true
			unlocked_tabs[GAMEPLAY_TABS["battle"]] = true
	else:
		# 還沒選模式：先只開主頁，讓開場選擇窗決定。
		unlocked_tabs[HOME_TAB] = true


# ============================================================================
# 查詢 API
# ============================================================================

# ============================================================================
# 教程分流／分頁解鎖
# ============================================================================

## 是否已選過教程模式（開場選擇窗是否還需要彈）。
func has_chosen_mode() -> bool:
	return tutorial_mode == MODE_NEWBIE or tutorial_mode == MODE_SKIP


func is_newbie_mode() -> bool:
	return tutorial_mode == MODE_NEWBIE


## 分頁是否開放。home 永遠開放；未選模式時只開 home。
func is_tab_unlocked(page_id: String) -> bool:
	if FREE_ROAM:
		return true
	if page_id == HOME_TAB:
		return true
	# 還沒選教程（開場選擇框還在）時不鎖任何分頁，避免玩家被鎖在門外。
	if tutorial_mode == MODE_UNSET or tutorial_mode == MODE_SKIP:
		return true
	return bool(unlocked_tabs.get(page_id, false))


func unlocked_tab_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in GAMEPLAY_TABS.keys():
		if is_tab_unlocked(str(GAMEPLAY_TABS[key])):
			out.append(str(GAMEPLAY_TABS[key]))
	return out


## 分頁的解鎖條件文字（給導覽列鎖頭提示／toast 用）。
func tab_unlock_hint(page_id: String) -> String:
	match page_id:
		"stage":
			return "主頁永遠開放"
		"fish":
			return "先完成第一場戰鬥"
		"homestead":
			return "先釣到第一條魚"
		"cook":
			return "先完成第一次收成"
		"mine":
			return "先餵食史萊姆一次"
	return "先完成新手引導"


## 導覽列顯示文字：未解鎖時加鎖頭。
func nav_label_of(page_id: String, title: String) -> String:
	return title if is_tab_unlocked(page_id) else "🔒 " + title


## 選擇教程：skip=true 跳過（全解鎖＋起步禮包），false 新手（漸進解鎖）。
func choose_tutorial(skip: bool) -> Dictionary:
	if skip:
		tutorial_mode = MODE_SKIP
		_unlock_all_tabs(true)
		var gift := _grant_starter_pack()
		_after_tabs_changed()
		return {"ok": true, "mode": tutorial_mode, "unlocked": unlocked_tab_ids(), "gift": gift}

	tutorial_mode = MODE_NEWBIE
	unlocked_tabs.clear()
	unlocked_tabs[HOME_TAB] = true
	unlocked_tabs[GAMEPLAY_TABS["battle"]] = true
	_after_tabs_changed()
	return {"ok": true, "mode": tutorial_mode, "unlocked": unlocked_tab_ids(), "gift": {}}


## 依主線里程碑自動解鎖：首戰→fishing、首釣→farm、首收成→cooking、首餵食→mining。
## 回傳這次新解鎖的分頁 id 陣列。
func refresh_tab_unlocks() -> Array[String]:
	if tutorial_mode != MODE_NEWBIE:
		return []
	var unlocked_now: Array[String] = []
	var gates: Array = [
		["fishing", _first_battle_done()],
		["farm", _first_fish_done()],
		["cooking", _first_harvest_done()],
		["mining", _first_feed_done()],
	]
	for gate: Array in gates:
		var key := str(gate[0])
		var page := str(GAMEPLAY_TABS[key])
		if not bool(gate[1]) or bool(unlocked_tabs.get(page, false)):
			continue
		unlocked_tabs[page] = true
		unlocked_now.append(page)
		_just_unlocked.append(str(TAB_TITLES.get(page, page)))
	if not unlocked_now.is_empty():
		_after_tabs_changed()
	return unlocked_now


## 讀取「剛解鎖」的頁面標題（讀完即清，避免橫幅重複彈）。
func just_unlocked_titles() -> Array:
	var out: Array = []
	for title: String in _just_unlocked:
		out.append(title)
	_just_unlocked.clear()
	return out


func _unlock_all_tabs(mark_dirty: bool) -> void:
	unlocked_tabs[HOME_TAB] = true
	for key: Variant in GAMEPLAY_TABS.keys():
		unlocked_tabs[str(GAMEPLAY_TABS[key])] = true
	if mark_dirty and _gm != null:
		_gm.call("mark_dirty")


func _after_tabs_changed() -> void:
	if _gm != null:
		_gm.call("mark_dirty")
	tabs_changed.emit()
	guide_changed.emit()


## 起步禮包：金幣300、小麥種子5、炸彈2、魚叉5。
func _grant_starter_pack() -> Dictionary:
	var granted: Dictionary = {}
	for key: Variant in STARTER_PACK.keys():
		var amount := int(STARTER_PACK[key])
		if _grant_resource(str(key), amount):
			granted[str(key)] = amount
	if STARTER_BOMBS > 0:
		var mining := get_node_or_null("/root/MiningSystem")
		if mining != null:
			mining.set("tool_counts", _dict_plus(mining.get("tool_counts"), "bomb", STARTER_BOMBS))
			if mining.has_signal("tools_changed"):
				mining.emit_signal("tools_changed", (mining.get("tool_counts") as Dictionary).duplicate())
			granted["bomb"] = STARTER_BOMBS
	if STARTER_SPEARS > 0:
		var fishing := get_node_or_null("/root/FishingSystem")
		if fishing != null:
			var cap := 0
			if fishing.has_method("get_spear_max"):
				cap = int(fishing.call("get_spear_max"))
			var cur := float(fishing.get("spear_count"))
			var target := float(STARTER_SPEARS) if cap <= 0 else minf(float(cap), cur + float(STARTER_SPEARS))
			fishing.set("spear_count", target)
			if fishing.has_signal("spears_changed"):
				fishing.emit_signal("spears_changed", int(floor(target)), cap)
			granted["spear"] = STARTER_SPEARS
	if _gm != null:
		_gm.call("mark_dirty")
	return granted


func _grant_resource(key: String, amount: int) -> bool:
	if amount <= 0 or _gm == null:
		return false
	if not _gm.has_method("add_resource"):
		return false
	_gm.call("add_resource", key, amount)
	return true


func _dict_plus(source: Variant, key: String, amount: int) -> Dictionary:
	var out: Dictionary = (source as Dictionary).duplicate(true) if typeof(source) == TYPE_DICTIONARY else {}
	out[key] = int(out.get(key, 0)) + amount
	if key == "bomb" or key == "drill":
		if not out.has("drill"):
			out["drill"] = 0
		if not out.has("bomb"):
			out["bomb"] = 0
	return out


# --- 里程碑判定（任一來源達標即算） -----------------------------------------

func _first_battle_done() -> bool:
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null:
		if int(stage.get("total_clears")) > 0 or int(stage.get("highest_cleared")) >= 0:
			return true
	return manual_battles > 0


func _first_fish_done() -> bool:
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		if fishing.has_method("get_total_fish_caught"):
			return int(fishing.call("get_total_fish_caught")) > 0
		return int(fishing.get("total_fish_caught")) > 0
	return false


func _first_harvest_done() -> bool:
	var farm := get_node_or_null("/root/HomesteadSystem")
	return farm != null and int(farm.get("harvest_total")) > 0


func _first_feed_done() -> bool:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	return slime != null and float(slime.get("shape_exp")) > 0.0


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
	refresh_tab_unlocks()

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


## 測試用：把教程分流退回「還沒選」，下次啟動會重新彈開場選擇框。
func reset_tutorial_mode() -> void:
	tutorial_mode = MODE_UNSET
	unlocked_tabs.clear()
	unlocked_tabs[HOME_TAB] = true
	if _gm != null:
		_gm.call("mark_dirty")
	tabs_changed.emit()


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
