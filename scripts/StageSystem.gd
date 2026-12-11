extends Node

## ============================================================================
## StageSystem.gd — 關卡與掉落系統（資料層）
## 建議 Autoload 名稱：StageSystem（排在 GameManager 之後，CookingSystem 之前）
##
## 職責：
## 1. 由 res://data/stages.json 讀取關卡、敵人、掉落表，數值不寫死。
## 2. 追蹤玩家關卡進度（最高通關關卡 + 累計通關次數），供烹飪欄位解鎖使用。
## 3. 提供掉落結算 `roll_drops()` 與「能否挑戰」查詢，供未來戰鬥系統呼叫。
##
## 不含戰鬥邏輯與 UI。
## ============================================================================

signal progress_changed(current_stage: int, highest_cleared: int)
signal stage_unlocked(stage_id: String)
signal stage_cleared(stage_id: String, drops: Dictionary)

const STAGES_PATH: String = "res://data/stages.json"
const SAVE_SECTION_ID: String = "stage"

## 清單分組標記：只有 main 會出現在一般關卡左右切換與預設清單。
const LIST_SCOPE_MAIN: String = "main"

var stages: Dictionary = {}       ## stage_id -> stage Dictionary
var stage_order: Array[String] = []

var current_stage_index: int = 0  ## 玩家目前所在（可挑戰）的關卡索引
var highest_cleared: int = -1     ## 已通關的最高索引；-1 表示尚未通關任何關卡
var total_clears: int = 0

## 每日手動出戰記錄（僅用於「每日首勝加成」的次數統計）。
## 存 YYYY-MM-DD 而非時間戳，玩家把時鐘往回調只會失去當日次數，不能重複領。
var last_manual_fight_date: String = ""
## 今天已經「手動進場」的次數。前 N 次手動通關吃 +50% 掉落與經驗。
var manual_fights_today: int = 0
## 每日加成次數：每天前 2 次手動通關有加成。
var daily_bonus_clears: int = 2
## 每日加成倍率（掉落與經驗都套用）。
var daily_bonus_multiplier: float = 1.5

## 進度分數公式參數（由 stages.json 的 progress 區塊覆寫）。
## progress = start + 已通關關數 * per_stage + 累積的重複通關進度
## 重複通關採「遞減」累積：第 n 次重複給 per_repeat / (1 + n*decay)，
## 避免後期靠刷舊關卡無限膨脹解鎖進度。
var progress_start: int = 1
var progress_per_stage: float = 1.0
var progress_per_repeat: float = 0.2
## 遞減係數：0 = 不遞減（舊行為）；0.05 = 第 20 次只剩一半。
var progress_repeat_decay: float = 0.05

## 已累積的重複通關進度（浮點，存檔保留）。
## 不快取成整數，否則小額遞減會被 floor 吃掉，導致進度永遠不動。
var repeat_progress: float = 0.0

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _loaded: bool = false


# ============================================================================
# 生命週期
# ============================================================================

func _ready() -> void:
	_gm = _resolve_game_manager()
	if _gm == null:
		push_error("StageSystem: 找不到 GameManager，關卡系統停用。")
		return

	_rng.randomize()
	_load_stages()

	_gm.game_loaded.connect(_on_game_loaded)
	_gm.game_saving.connect(_on_game_saving)

	_loaded = true
	if _gm.has_method("is_game_ready") and bool(_gm.call("is_game_ready")):
		_restore_from_save()


func _resolve_game_manager() -> Node:
	if Engine.has_singleton("GameManager"):
		return Engine.get_singleton("GameManager")
	return get_node_or_null("/root/GameManager")


# ============================================================================
# 初始化
# ============================================================================

func _load_stages() -> void:
	stages.clear()
	stage_order.clear()

	var config: Dictionary = _gm.call("read_json_file", STAGES_PATH) as Dictionary
	if config.is_empty():
		push_error("StageSystem: 無法載入 %s" % STAGES_PATH)
		return

	var progress_config: Variant = config.get("progress", {})
	if typeof(progress_config) == TYPE_DICTIONARY:
		var progress_dict: Dictionary = progress_config
		progress_start = maxi(1, int(_number(progress_dict, "start", float(progress_start))))
		progress_per_stage = maxf(0.0, _number(progress_dict, "per_stage", progress_per_stage))
		progress_per_repeat = maxf(0.0, _number(progress_dict, "per_repeat_clear", progress_per_repeat))
		progress_repeat_decay = maxf(0.0, _number(progress_dict, "repeat_decay", progress_repeat_decay))

	var list: Variant = config.get("stages", [])
	if typeof(list) != TYPE_ARRAY:
		push_error("StageSystem: stages 必須是陣列。")
		return

	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			push_warning("StageSystem: 略過非物件的關卡項目。")
			continue

		var stage: Dictionary = item
		var stage_id := str(stage.get("id", ""))
		if stage_id.is_empty():
			push_warning("StageSystem: 略過缺少 id 的關卡。")
			continue
		if stages.has(stage_id):
			push_warning("StageSystem: 關卡 id 重複，已略過：%s" % stage_id)
			continue

		stages[stage_id] = stage.duplicate(true)
		stage_order.append(stage_id)


# ============================================================================
# 存檔整合
# ============================================================================

func _on_game_loaded() -> void:
	_restore_from_save()


func _on_game_saving() -> void:
	_push_save_section()


func _restore_from_save() -> void:
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary

	highest_cleared = int(_number(section, "highest_cleared", -1.0))
	total_clears = maxi(0, int(_number(section, "total_clears", 0.0)))
	last_manual_fight_date = str(section.get("last_manual_fight_date", ""))
	manual_fights_today = maxi(0, int(_number(section, "manual_fights_today", 0.0)))
	if last_manual_fight_date != today_string():
		# 跨日：舊存檔的次數不算今天的。
		manual_fights_today = 0

	if section.has("repeat_progress"):
		repeat_progress = maxf(0.0, _number(section, "repeat_progress", 0.0))
	else:
		# 舊存檔沒有這個欄位：依既有重複次數重算一次，避免進度倒退。
		repeat_progress = _recompute_repeat_progress(get_repeat_clear_count())
	current_stage_index = clampi(
		int(_number(section, "current_stage_index", 0.0)),
		0,
		maxi(0, stage_order.size() - 1)
	)
	# 舊存檔若停在測試關，回到最近的上一關主線關卡。
	if not is_main_stage_index(current_stage_index):
		var back := get_closest_main_stage_index(current_stage_index)
		if back < 0:
			var list := get_main_stage_indices()
			back = int(list[list.size() - 1]) if not list.is_empty() else 0
		current_stage_index = back

	# 舊存檔或資料更新後，補正進度不超出實際關卡數。
	highest_cleared = clampi(highest_cleared, -1, maxi(-1, stage_order.size() - 1))

	progress_changed.emit(current_stage_index, highest_cleared)


func _push_save_section() -> void:
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"current_stage_index": current_stage_index,
		"highest_cleared": highest_cleared,
		"total_clears": total_clears,
		"repeat_progress": repeat_progress,
		"last_manual_fight_date": last_manual_fight_date,
		"manual_fights_today": manual_fights_today,
	})


## 依重複次數回推累積進度（用於舊存檔遷移）。
func _recompute_repeat_progress(repeat_count: int) -> float:
	var total := 0.0
	for n in range(maxi(0, repeat_count)):
		total += progress_per_repeat / (1.0 + float(n) * progress_repeat_decay)
	return total


# ============================================================================
# 進度查詢
# ============================================================================

## 供烹飪／其他系統使用的單一進度分數。
## 未通關任何關卡 = start（預設 1）；每通一關 +per_stage；
## 重複通關則以遞減方式累積，讓後期仍能推進但不至於無限膨脹。
func get_progress_score() -> int:
	var cleared_stages := highest_cleared + 1
	var score := float(progress_start)
	score += float(cleared_stages) * progress_per_stage
	score += repeat_progress
	return int(floor(score))


## 目前的重複通關次數（總通關數扣除每關的首次通關）。
func get_repeat_clear_count() -> int:
	return maxi(0, total_clears - (highest_cleared + 1))


## 下一次重複通關可獲得的進度（遞減後）。供 UI 顯示「+0.13」這種提示。
func get_next_repeat_gain() -> float:
	var n := get_repeat_clear_count()
	return progress_per_repeat / (1.0 + float(n) * progress_repeat_decay)


func get_stage_count() -> int:
	return stage_order.size()


## 一般（主線）關卡數量。測試／活動關卡標記 list_scope=test 或 always_unlocked 排除。
func get_main_stage_count() -> int:
	var out := 0
	for id: Variant in stage_order:
		if _is_main_stage(str(id)):
			out += 1
	return out


## 一般（主線）關卡的 stage_order 索引清單，供左右切換與選關清單使用。
func get_main_stage_indices() -> Array:
	var out: Array = []
	for i in range(stage_order.size()):
		if _is_main_stage(str(stage_order[i])):
			out.append(i)
	return out


## 指定的主線索引前／後一個主線索引；找不到回 -1。
func get_adjacent_main_stage_index(index: int, delta: int) -> int:
	var list := get_main_stage_indices()
	var pos := list.find(index)
	if pos < 0:
		return -1
	var target := pos + delta
	if target < 0 or target >= list.size():
		return -1
	return int(list[target])


## 最近的（規定方向內）主線索引；用於把非主線索引夾回主線。
func get_closest_main_stage_index(index: int) -> int:
	var list := get_main_stage_indices()
	if list.is_empty():
		return -1
	for raw: Variant in list:
		if int(raw) >= index:
			return int(raw)
	return int(list[list.size() - 1])


## 只保留 / 檢查主線：always_unlocked 或標記 list_scope=test 的測試關不列入清單。
func is_main_stage_index(index: int) -> bool:
	if index < 0 or index >= stage_order.size():
		return false
	return _is_main_stage(str(stage_order[index]))


## 指定索引之後的下一個主線索引；沒有則 -1。
func _next_main_index_after(index: int) -> int:
	for i in range(index + 1, stage_order.size()):
		if _is_main_stage(str(stage_order[i])):
			return i
	return -1


func _is_main_stage(stage_id: String) -> bool:
	var stage: Variant = stages.get(stage_id, {})
	if typeof(stage) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = stage
	if str(d.get("list_scope", LIST_SCOPE_MAIN)) != LIST_SCOPE_MAIN:
		return false
	if bool(d.get("always_unlocked", false)):
		return false
	return true


# ============================================================================
# 每日出戰 / 掃蕩解鎖
# ============================================================================

## 本地日期字串（YYYY-MM-DD）。用裝置本地時間，跨時區旅行不會卡死。
func today_string() -> String:
	var stamp := Time.get_unix_time_from_system()
	if _gm != null and _gm.has_method("now_unix"):
		stamp = float(_gm.call("now_unix"))
	var date := Time.get_datetime_dict_from_unix_time(int(stamp))
	return "%04d-%02d-%02d" % [int(date["year"]), int(date["month"]), int(date["day"])]


## 今天是否已經手動出戰過（不論勝負，只要真的進場就算）。
func has_fought_today() -> bool:
	return last_manual_fight_date == today_string() and manual_fights_today > 0


## 記錄今天已手動出戰。由 BattleSystem 在成功進場後呼叫。
func mark_manual_fight() -> void:
	var today := today_string()
	if last_manual_fight_date != today:
		last_manual_fight_date = today
		manual_fights_today = 0
	manual_fights_today += 1
	_gm.call("mark_dirty")
	progress_changed.emit(current_stage_index, highest_cleared)


## 這場手動戰鬥是否還在每日加成額度內（前 2 次）。
func consume_daily_bonus() -> bool:
	if last_manual_fight_date != today_string():
		return true
	return manual_fights_today <= daily_bonus_clears


## 今日剩餘加成場次（UI 顯示用）。
func daily_bonus_left() -> int:
	var today := today_string()
	var used := manual_fights_today if last_manual_fight_date == today else 0
	return maxi(0, daily_bonus_clears - used)


## 掃蕩是否可用：只要「歷史上曾經首通」該關卡就永久開放，不再要求當日出戰。
## 不帶 stage_id 時回傳「是否有任何已通關關卡」，供舊呼叫端判斷。
func can_grind(stage_id: String = "") -> Dictionary:
	if highest_cleared < 0:
		return {"ok": false, "reason": "尚未通關任何關卡"}
	if stage_id.is_empty():
		return {"ok": true, "reason": ""}
	var index := stage_order.find(stage_id)
	if index < 0:
		return {"ok": false, "reason": "關卡不存在"}
	if index > highest_cleared:
		return {"ok": false, "reason": "尚未通關此關卡"}
	return {"ok": true, "reason": ""}


## 關卡在清單中的索引（0 起算）；找不到回 -1。
## Boss 判定（每 5 關一個）需要它，呼叫端才不必自己 parse id。
func get_stage_index(stage_id: String) -> int:
	return stage_order.find(stage_id)


func get_stage_by_id(stage_id: String) -> Dictionary:
	var stage: Variant = stages.get(stage_id, {})
	if typeof(stage) != TYPE_DICTIONARY:
		return {}
	return (stage as Dictionary).duplicate(true)


func get_stage_by_index(index: int) -> Dictionary:
	if index < 0 or index >= stage_order.size():
		return {}
	return get_stage_by_id(stage_order[index])


func get_current_stage_id() -> String:
	if current_stage_index < 0 or current_stage_index >= stage_order.size():
		return ""
	return stage_order[current_stage_index]


func get_current_stage() -> Dictionary:
	return get_stage_by_index(current_stage_index)


## 關卡是否已解鎖：第一關永遠解鎖，其餘需先通關前一關。
## 標記 always_unlocked 的關卡（測試關卡）不列入進度主線，永遠可挑戰。
func is_stage_unlocked(index: int) -> bool:
	if index < 0 or index >= stage_order.size():
		return false
	if bool(stages[stage_order[index]].get("always_unlocked", false)):
		return true
	return index == 0 or index <= highest_cleared + 1


func get_max_unlocked_index() -> int:
	# 主線最高解鎖索引；always_unlocked 的測試關卡不推進這個上限。
	var limit := mini(highest_cleared + 1, stage_order.size() - 1)
	while limit >= 0 and bool(stages[stage_order[limit]].get("always_unlocked", false)):
		limit -= 1
	return limit


# ============================================================================
# 挑戰與結算
# ============================================================================

## 未來戰鬥系統呼叫：玩家是否可挑戰指定關卡。
func can_challenge(stage_id: String) -> Dictionary:
	var index := stage_order.find(stage_id)
	if index < 0:
		return {"ok": false, "reason": "關卡不存在"}

	if not is_stage_unlocked(index):
		return {"ok": false, "reason": "尚未解鎖，請先通關前一關"}

	# 統一出場規則：所有關卡（含未來新增）只看「已解鎖」與「戰鬥體力」，
	# 不再檢查 enter_cost 資源（體力由 BattleSystem 統一扣除）。
	return {"ok": true, "reason": ""}


## 扣除入場成本；成功回傳 true。
## 關卡統一只消耗戰鬥體力，這裡不再扣任何入場資源。
func consume_entry_cost(stage_id: String) -> bool:
	var stage := get_stage_by_id(stage_id)
	if stage.is_empty():
		return false

	return true


## 通關結算：依掉落表擲骰，發放資源並推進進度。
## 獎勵資源的來源 id：愛心幣這類 meta 貨幣走 meta，其餘算戰鬥。
func _reward_source(key: String) -> String:
	var db := get_node_or_null("/root/ResourceDB")
	if db != null and db.has_method("domain_of") and str(db.call("domain_of", key)) == "meta":
		return "meta"
	return "battle"


## 回傳 {ok, stage_id, drops, first_clear, progress}。
## bonus_mult：每日首勝加成。只放大「已擲出的掉落量」，
## 不參與 rolls_multiplier（那個變數還被拿來判斷是不是掃蕩）。
## loot_mult：戰鬥素材（肉類／皮革／種子）的額外倍率，由職業被動提供。
## 刻意不含金幣——金幣是戰鬥唯一的產幣來源，讓職業直接放大金幣
## 等於繞過經濟設計（owner 只要求素材掉落率）。
func complete_stage(
	stage_id: String, rolls_multiplier: float = 1.0, bonus_mult: float = 1.0,
	loot_mult: float = 1.0
) -> Dictionary:
	var index := stage_order.find(stage_id)
	if index < 0:
		return {"ok": false, "reason": "關卡不存在"}

	var stage: Dictionary = stages[stage_id]
	var drops := roll_drops(stage, rolls_multiplier)
	if bonus_mult > 1.0:
		for key: Variant in drops.keys():
			drops[key] = int(round(float(int(drops[key])) * bonus_mult))
	if loot_mult > 1.0:
		for key: Variant in drops.keys():
			if str(key) == "gold":
				continue
			drops[key] = int(round(float(int(drops[key])) * loot_mult))

	# 發放掉落資源。戰鬥只掉金幣與狩獵素材（肉類／皮革），
	# 其他資源由各自的區塊產出——add_resource_from 會擋掉越界的掉寶。
	for key: Variant in drops.keys():
		var amount := int(_number(drops, key, 0.0))
		if amount > 0:
			_gm.call("add_resource_from", "battle", str(key), amount)

	# 稀有掉落（魔物精華／王冠碎片）：Boss 關加成、掃蕩打折。
	# 放在一般掉落之後、卻不寫進 drop_table，才能跟日常素材分流。
	var rare := _roll_rare_drops(stage, rolls_multiplier)
	for key: Variant in rare.keys():
		var amount := int(round(float(int(rare[key])) * bonus_mult)) if bonus_mult > 1.0 else int(rare[key])
		_gm.call("add_resource_from", "battle", str(key), amount)
		drops[str(key)] = int(drops.get(str(key), 0)) + amount

	var first_clear := index > highest_cleared

	# 戰令：戰鬥專屬資源，攻擊領地要消耗。
	# 首次通關給較多（含關卡序號加成），重複則給較少；都由 stages.json 決定。
	var token_block := _dictionary(stage, "war_token")
	var tokens := int(_number(token_block, "clear" if first_clear else "repeat", 0.0))
	if bonus_mult > 1.0:
		tokens = int(round(float(tokens) * bonus_mult))
	if tokens > 0:
		_gm.call("add_resource_from", "battle", "war_token", tokens)
		drops["war_token"] = int(drops.get("war_token", 0)) + tokens

	# 推進進度。測試關（always_unlocked／非主線）不推進主線進度。
	var is_main := _is_main_stage(stage_id)
	if first_clear and is_main:
		highest_cleared = index
		var next_main := _next_main_index_after(index)
		if next_main >= 0:
			current_stage_index = next_main
			stage_unlocked.emit(stage_order[next_main])
		else:
			current_stage_index = index

		# 首次通關獎勵（若有設定）。
		var first_clear_rewards := _dictionary(stage, "first_clear_rewards")
		for key: Variant in first_clear_rewards.keys():
			var amount := int(_number(first_clear_rewards, key, 0.0))
			if amount > 0:
				# 首次通關是里程碑獎勵，愛心幣屬 meta 貨幣，不算戰鬥掉落。
				_gm.call("add_resource_from", _reward_source(str(key)), str(key), amount)
				drops[str(key)] = int(drops.get(str(key), 0)) + amount

	if not first_clear and is_main:
		# 重複通關：以遞減方式累積進度。
		repeat_progress += get_next_repeat_gain()

	total_clears += 1
	_gm.call("mark_dirty")

	var result := {
		"ok": true,
		"stage_id": stage_id,
		"drops": drops,
		"first_clear": first_clear,
		"highest_cleared": highest_cleared,
		"progress": get_progress_score(),
	}

	progress_changed.emit(current_stage_index, highest_cleared)
	stage_cleared.emit(stage_id, drops)
	return result


## 戰鬥稀有掉落。is_grind 由 0.45 倍判定（掃蕩不能跟手動一樣好刷）。
func _roll_rare_drops(stage: Dictionary, rolls_multiplier: float) -> Dictionary:
	var table := get_node_or_null("/root/RareDropTable")
	if table == null:
		return {}
	var is_sweep := rolls_multiplier < 0.999
	var out: Dictionary = table.call("roll", "battle", {
		"boss": bool(stage.get("boss", false)),
		"sweep": is_sweep,
	}) as Dictionary
	return out


## 依掉落表擲骰；回傳 {resource_id: amount}。
## 掉落表格式（stages.json 內每關）：
##   "drop_table": [{"id": "gold", "min": 10, "max": 20, "chance": 1.0}, ...]
func roll_drops(stage: Dictionary, rolls_multiplier: float = 1.0) -> Dictionary:
	var result: Dictionary = {}
	var table: Variant = stage.get("drop_table", [])
	if typeof(table) != TYPE_ARRAY:
		return result

	var multiplier := clampf(rolls_multiplier, 0.0, 100.0)

	for entry: Variant in (table as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue

		var drop: Dictionary = entry
		var resource_id := str(drop.get("id", ""))
		if resource_id.is_empty():
			continue

		var chance := clampf(_number(drop, "chance", 1.0), 0.0, 1.0)
		if chance <= 0.0:
			continue

		# 掉落期望值直接乘上倍率：以「次數」概念處理，避免浮點數進背包。
		var expected_rolls := multiplier
		var whole_rolls := int(floor(expected_rolls))
		var fractional := expected_rolls - float(whole_rolls)
		if fractional > 0.0 and _rng.randf() < fractional:
			whole_rolls += 1

		var gained := 0
		for _i in range(whole_rolls):
			if _rng.randf() > chance:
				continue
			var min_amount := int(_number(drop, "min", 1.0))
			var max_amount := int(_number(drop, "max", float(min_amount)))
			if max_amount < min_amount:
				max_amount = min_amount
			gained += _rng.randi_range(min_amount, max_amount)

		if gained > 0:
			result[resource_id] = int(result.get(resource_id, 0)) + gained

	return result


## 測試／除錯用：直接設定進度。repeat_clears 為額外的重複通關次數。
func debug_set_progress(cleared_index: int, repeat_clears: int = 0) -> void:
	highest_cleared = clampi(cleared_index, -1, maxi(-1, stage_order.size() - 1))
	current_stage_index = clampi(highest_cleared + 1, 0, maxi(0, stage_order.size() - 1))
	total_clears = maxi(0, highest_cleared + 1) + maxi(0, repeat_clears)
	repeat_progress = _recompute_repeat_progress(get_repeat_clear_count())
	_gm.call("mark_dirty")
	progress_changed.emit(current_stage_index, highest_cleared)


# ============================================================================
# 內部工具
# ============================================================================

func _number(source: Dictionary, key: Variant, fallback: float) -> float:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	var type := typeof(value)
	if type != TYPE_FLOAT and type != TYPE_INT:
		return fallback
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number


func _dictionary(source: Dictionary, key: Variant) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return (value as Dictionary).duplicate(true)
