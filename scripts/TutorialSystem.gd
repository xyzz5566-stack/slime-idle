extends Node

## ============================================================================
## TutorialSystem.gd — 階段性新手教學
##
## 為什麼要這個：一開場就同時出現出海、探勘、料理、農莊、爭奪、圖鑑六個入口，
## 新手只會愣在那裡不知道點哪個。這裡改成「一次只開一個系統」：
## 完成當前步驟才解鎖下一個，底部導覽列與右上圓形鍵上的未解鎖入口顯示鎖頭。
##
## 設計原則：
##   1. 步驟順序與目標全部在 data/tutorial.json，程式不寫死。
##   2. 進度不靠 UI 回報，而是「每秒去問各系統的既有計數」。
##      這樣玩家用哪條路徑完成（手動、掛機、離線）都算數，
##      也不會出現「UI 忘了通報 → 教學卡死」的經典 bug。
##   3. 只發愛心幣。金幣的唯一來源是戰鬥，教學獎勵不能破壞經濟。
##   4. 老存檔會自動補完：載入後第一次 refresh 會把所有已達標的步驟一次跑完，
##      不會叫已經在打第 30 關的玩家重打第 1 關。
## ============================================================================

signal tutorial_changed()
## 某一步完成（含自動補完）。UI 可用來跳 toast／跳字。
signal step_completed(step: Dictionary)
## 目前步驟換人（解鎖了新系統）。UI 可用來提示「新功能解鎖」。
signal step_unlocked(step: Dictionary)

const CONFIG_PATH: String = "res://data/tutorial.json"
const SAVE_SECTION_ID: String = "tutorial"

## 檢查間隔（秒）。全部查詢都是 O(1)～O(少量)，1 秒一次不會有感。
const CHECK_INTERVAL: float = 1.0

## 自由探索（owner 2026-12-25 定案）：分頁不再被鎖。
## 教學步驟照舊記錄與給獎，但入口全部開放；玩家可自行中斷探索，
## 要複習時按左上 ↻ 叫出當前頁的操作教學。
## 要恢復「必須照順序解鎖」時，把這個改成 false。
const FREE_ROAM: bool = true

var enabled: bool = true
var steps: Array[Dictionary] = []
## 已通關這麼多場的帳號直接視為教學完成（老存檔不強迫重跑）。
var veteran_skip_clears: int = 3

## step_id -> true
var completed: Dictionary = {}
## step_id -> 起始計數（delta 步驟用：地盤起始就有 4 格，不能拿絕對值當門檻）
var baselines: Dictionary = {}
## 教學開場說明看過了沒
var intro_seen: bool = false

var _gm: Node = null
var _loaded: bool = false
var _check_accum: float = 0.0
var _veteran_checked: bool = false
## 上一次回報的「目前步驟」，用來判斷是不是換人了。
var _last_current_id: String = ""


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
	_last_current_id = str(current_step().get("id", ""))
	# 老存檔：一載入就把已達標的步驟補完（不重複發獎，靠 completed 去重）。
	refresh()


func _process(delta: float) -> void:
	if not enabled or steps.is_empty():
		return
	_check_accum += delta
	if _check_accum < CHECK_INTERVAL:
		return
	_check_accum = 0.0
	refresh()


# ============================================================================
# 設定
# ============================================================================

func _load_config() -> void:
	steps.clear()
	if _gm == null or not _gm.has_method("read_json_file"):
		return
	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		push_warning("TutorialSystem: 讀不到 %s，教學停用。" % CONFIG_PATH)
		enabled = false
		return

	enabled = bool(cfg.get("enabled", true))
	veteran_skip_clears = maxi(0, int(cfg.get("veteran_skip_clears", veteran_skip_clears)))
	var list: Variant = cfg.get("steps", [])
	if typeof(list) != TYPE_ARRAY:
		enabled = false
		return

	for raw: Variant in (list as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw
		var id := str(entry.get("id", ""))
		if id.is_empty():
			continue
		steps.append({
			"id": id,
			"page": str(entry.get("page", "")),
			"tab": str(entry.get("tab", "")),
			"title": str(entry.get("title", id)),
			"goal": str(entry.get("goal", "")),
			"tip": str(entry.get("tip", "")),
			"metric": str(entry.get("metric", "")),
			"target": maxi(1, int(entry.get("target", 1))),
			"delta": bool(entry.get("delta", false)),
			"reward": (entry.get("reward", {}) as Dictionary).duplicate(true),
		})


func _now() -> float:
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return float(Time.get_unix_time_from_system())


# ============================================================================
# 存檔
# ============================================================================

func _on_game_saving() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"completed": completed.duplicate(),
		"baselines": baselines.duplicate(),
		"intro_seen": intro_seen,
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
	var base: Variant = section.get("baselines", {})
	if typeof(base) == TYPE_DICTIONARY:
		baselines = (base as Dictionary).duplicate()
	intro_seen = bool(section.get("intro_seen", false))


# ============================================================================
# 查詢
# ============================================================================

## 目前應該做的步驟；全部完成時回傳空字典。
func current_step() -> Dictionary:
	if not enabled:
		return {}
	for step: Dictionary in steps:
		if not bool(completed.get(str(step["id"]), false)):
			return step
	return {}


func current_index() -> int:
	if not enabled:
		return steps.size()
	for i in range(steps.size()):
		if not bool(completed.get(str(steps[i]["id"]), false)):
			return i
	return steps.size()


func total_steps() -> int:
	return steps.size()


func is_done() -> bool:
	return enabled and not steps.is_empty() and current_step().is_empty()


## 教學現在「還在跑」嗎（UI 用它決定要顯示引導卡還是下一步推薦）。
## 停用／全部完成都算 false，兩種情況都該回到正常的日常指引。
func is_active() -> bool:
	return enabled and not steps.is_empty() and not current_step().is_empty()


func step_of_page(page_id: String) -> Dictionary:
	for step: Dictionary in steps:
		if str(step.get("page", "")) == page_id:
			return step
	return {}


## 這個頁面現在能不能進。
##   1. 教學停用／全部完成 → 全開
##   2. 沒有被任何步驟管到的頁面（市集、商店、每日、外觀）→ 全開
##   3. 步驟本身已完成或就是「當前步驟」→ 開
func is_page_unlocked(page_id: String) -> bool:
	if FREE_ROAM:
		return true
	if not enabled or steps.is_empty():
		return true
	if page_id == "home":
		return true
	var step := step_of_page(page_id)
	if step.is_empty():
		return true
	return _step_open(step)


## 分頁鎖（圖鑑掛在「史萊姆」頁底下，不是獨立頁面）。
func is_tab_unlocked(page_id: String, tab: String) -> bool:
	if FREE_ROAM:
		return true
	if not enabled or steps.is_empty():
		return true
	for step: Dictionary in steps:
		if str(step.get("page", "")) == page_id and str(step.get("tab", "")) == tab:
			return _step_open(step)
	return true


func _step_open(step: Dictionary) -> bool:
	var id := str(step.get("id", ""))
	if bool(completed.get(id, false)):
		return true
	var cur := current_step()
	return not cur.is_empty() and str(cur.get("id", "")) == id


## 未解鎖時要跟玩家說什麼。
func lock_reason(page_id: String) -> String:
	var step := step_of_page(page_id)
	if step.is_empty():
		return "尚未解鎖"
	return "先完成「%s」教學" % str(step.get("title", "新手教學"))


## 某一步的進度 {have, need, done}
func progress_of(step: Dictionary) -> Dictionary:
	if step.is_empty():
		return {"have": 0, "need": 1, "done": true}
	var raw := _metric_value(str(step.get("metric", "")))
	var need := maxi(1, int(step.get("target", 1)))
	var have := raw
	if bool(step.get("delta", false)):
		# delta 步驟：地盤這類「本來就有起始值」的計數，
		# 要看的是「這一步之後又多了多少」，不是絕對值。
		var base := int(baselines.get(str(step.get("id", "")), raw))
		have = maxi(0, raw - base)
	return {
		"have": mini(have, need),
		"need": need,
		"done": bool(completed.get(str(step.get("id", "")), false)) or have >= need,
	}


## 目前步驟的進度（給 UI 顯示）。
func current_progress() -> Dictionary:
	return progress_of(current_step())


func should_show_intro() -> bool:
	return enabled and not intro_seen and not steps.is_empty() and not is_done()


func mark_intro_seen() -> void:
	if intro_seen:
		return
	intro_seen = true
	if _gm != null:
		_gm.call("mark_dirty")


# ============================================================================
# 進度判定
# ============================================================================

## 把 metric 名稱對到各系統的既有查詢。任何一個系統缺席都回 0，
## 不丟錯——單頁測試沒有那些 autoload 也要能跑。
func _metric_value(metric: String) -> int:
	match metric:
		"battle_clears":
			var stage := get_node_or_null("/root/StageSystem")
			if stage != null:
				# 首通或重複通關都算「打過一場」。
				return maxi(int(stage.get("total_clears")), int(stage.get("highest_cleared")) + 1)
			return 0
		"fish_caught":
			var fishing := get_node_or_null("/root/FishingSystem")
			if fishing != null and fishing.has_method("get_total_fish_caught"):
				return int(fishing.call("get_total_fish_caught"))
			return 0
		"mined_cells":
			var mining := get_node_or_null("/root/MiningSystem")
			if mining != null and mining.has_method("get_dug_count"):
				return int(mining.call("get_dug_count"))
			return 0
		"cooked_total":
			var cook := get_node_or_null("/root/CookingSystem")
			if cook != null and cook.has_method("get_cooked_lifetime"):
				return int(cook.call("get_cooked_lifetime"))
			return 0
		"harvest_total":
			var farm := get_node_or_null("/root/HomesteadSystem")
			if farm != null:
				return int(farm.get("harvest_total"))
			return 0
		"owned_parcels":
			var territory := get_node_or_null("/root/TerritorySystem")
			if territory != null and territory.has_method("get_owned_parcel_count"):
				return int(territory.call("get_owned_parcel_count"))
			return 0
		"codex_unlocked":
			return _codex_unlocked_count()
		"job_count":
			var slime := get_node_or_null("/root/SlimeLevelSystem")
			if slime != null:
				var history: Variant = slime.get("job_history")
				if typeof(history) == TYPE_ARRAY:
					return (history as Array).size()
			return 0
	return 0


func _codex_unlocked_count() -> int:
	var codex := get_node_or_null("/root/CodexSystem")
	if codex == null:
		return 0
	var unlocked: Variant = codex.get("unlocked")
	if typeof(unlocked) != TYPE_DICTIONARY:
		return 0
	var n := 0
	for key: Variant in (unlocked as Dictionary).keys():
		if bool((unlocked as Dictionary)[key]):
			n += 1
	return n


# ============================================================================
# 推進
# ============================================================================

## 檢查並完成所有已達標的步驟（一次可能連過好幾關，例如老存檔）。
func refresh() -> void:
	if not enabled or steps.is_empty():
		return

	_check_veteran_skip()
	_fill_baselines()

	var changed := false
	# 只往前推進：從頭掃，遇到第一個沒達標的就停。
	# 這樣「後面的步驟先達標」不會跳過中間，順序永遠一致。
	for step: Dictionary in steps:
		var id := str(step.get("id", ""))
		if bool(completed.get(id, false)):
			continue
		var need := maxi(1, int(step.get("target", 1)))
		if int(progress_of(step).get("have", 0)) < need:
			break
		completed[id] = true
		changed = true
		_grant_reward(step)
		step_completed.emit(step)

	if changed and _gm != null:
		_gm.call("mark_dirty")

	var cur_id := str(current_step().get("id", ""))
	if cur_id != _last_current_id:
		_last_current_id = cur_id
		var cur := current_step()
		if not cur.is_empty():
			step_unlocked.emit(cur)
		changed = true

	if changed:
		tutorial_changed.emit()


## 老帳號：已經打過很多場的人不該被迫重跑教學。
## 只在「教學完全沒進度」時判定一次，避免玩家打著打著被突然全開。
func _check_veteran_skip() -> void:
	if _veteran_checked or veteran_skip_clears <= 0:
		return
	_veteran_checked = true
	if not completed.is_empty():
		return
	var stage := get_node_or_null("/root/StageSystem")
	if stage == null:
		return
	if int(stage.get("total_clears")) < veteran_skip_clears:
		return
	for step: Dictionary in steps:
		completed[str(step["id"])] = true
	intro_seen = true
	if _gm != null:
		_gm.call("mark_dirty")
	print("TutorialSystem: 老帳號（已通關 %d 場），教學直接視為完成。" % int(stage.get("total_clears")))


## delta 步驟的起始值：第一次看到這一步時記下來（存檔保存，重開不會重置）。
func _fill_baselines() -> void:
	for step: Dictionary in steps:
		if not bool(step.get("delta", false)):
			continue
		var id := str(step.get("id", ""))
		if baselines.has(id):
			continue
		if bool(completed.get(id, false)):
			continue
		baselines[id] = _metric_value(str(step.get("metric", "")))


## 教學獎勵：只發 resources 裡真的存在的資源，其餘忽略。
func _grant_reward(step: Dictionary) -> void:
	var reward: Dictionary = step.get("reward", {}) as Dictionary
	if reward.is_empty() or _gm == null:
		return
	for key: Variant in reward.keys():
		var amount := int(reward[key])
		if amount > 0:
			_gm.call("add_resource", str(key), amount)


## 測試／除錯用：直接跳到全部完成。
func complete_all() -> void:
	for step: Dictionary in steps:
		completed[str(step["id"])] = true
	if _gm != null:
		_gm.call("mark_dirty")
	_last_current_id = ""
	tutorial_changed.emit()


## 測試用：重來一次（不發獎勵）。
func reset_all() -> void:
	completed.clear()
	baselines.clear()
	intro_seen = false
	_last_current_id = ""
	_veteran_checked = true   # 測試自己控制，不要被老帳號規則插手
	if _gm != null:
		_gm.call("mark_dirty")
	tutorial_changed.emit()


# ============================================================================
# UI 文案
# ============================================================================

## 導覽列上的鎖頭字樣。用文字而不是 emoji：中文字型一定有，emoji 不一定。
func nav_label(title: String) -> String:
	return title + " 鎖"


func progress_text() -> String:
	var cur := current_step()
	if cur.is_empty():
		return "教學全部完成"
	var p := progress_of(cur)
	return "%d/%d" % [int(p["have"]), int(p["need"])]
