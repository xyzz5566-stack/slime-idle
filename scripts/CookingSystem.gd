extends Node

## ============================================================================
## CookingSystem.gd — 料理系統（資料層）
## 建議 Autoload 名稱：CookingSystem（必須排在 GameManager 之後）
##
## 職責：
## 1. 由 res://data/recipes.json 讀取配方，不把任何數值寫死在程式裡。
## 2. 管理料理欄位、計時、材料消耗、解鎖條件。
## 3. 完成後結算時，呼叫 GameManager.calculate_cooking_gain() 取得「含後追加成」的
##    最終屬性獲得量，再交由 GameManager 套用。
##
## 依賴：GameManager（必須存在）、可選 StageSystem（提供關卡進度以解鎖配方）。
## 不含 UI；UI 只需接 signal 與查詢函式。
## ============================================================================

signal recipes_changed(recipe_ids: Array)
signal slot_started(slot_index: int, recipe_id: String, finish_at: float)
signal slot_ready(slot_index: int, recipe_id: String)
signal slot_collected(slot_index: int, report: Dictionary)
signal rank_updated(player_rank: int)
signal kitchen_changed(level: int, interval_seconds: float)
signal auto_progress_changed(pending: Dictionary, rate_per_hour: Dictionary)
signal recipe_level_changed(recipe_id: String, level: int)
signal recipe_mastery_changed(recipe_id: String, mastery: int)
## 餵食完成：UI 用來飄屬性浮字。report 含 gain / count / recipe_id。
signal slime_fed(report: Dictionary)

## 循環排程：某格自動收成並重煮時通知 UI（含缺料暫停）。
signal slot_cycle_changed(slot_index: int, state: Dictionary)

const RECIPES_PATH: String = "res://data/recipes.json"
const RANK_SNAPSHOT_PATH: String = "res://data/rank_snapshot.json"
const BALANCE_PATH: String = "res://data/balance_config.json"
const SAVE_SECTION_ID: String = "cooking"

## 未提供排名資料時，後追一律不啟用（視為排名在門檻內）。
const DEFAULT_RANK_PLACEHOLDER: int = 1

## 單格「循環排程」永久解鎖價（愛心幣）。
const CYCLE_UNLOCK_COST: int = 50

var recipes: Dictionary = {}          ## recipe_id -> recipe Dictionary
var recipe_order: Array[String] = []  ## 保持 JSON 宣告順序，供 UI 列表使用

## 配方風格（快炒／慢燉）顯示資料，一律由 data/recipes.json 的 styles 讀取。
var recipe_styles: Dictionary = {}

var unlocked_recipes: Array[String] = []
var slots: Array[Dictionary] = []      ## 每格：{recipe_id, finish_at, ready, cycle, cycle_unlocked, cycle_paused}

var player_rank: int = DEFAULT_RANK_PLACEHOLDER

## 排名是否由「戰力相對進度」自動推算（預設開）。
## 剛開始 player_rank 永遠停在 1，後追條件 rank > 50 根本不可能成立，
## 等於整套後追程式寫了但實戰不會跑。這裡改成依戰力估算名次，
## 讓落後的玩家真的會被判定在 50 名外。
## 關掉後排名完全由 update_rank_data() 指定（測試 / 接真排行榜時用）。
var rank_auto: bool = true
## 期望戰力對應的名次：戰力等於當前進度應有水準時，排名就落在這裡（< 50）。
var rank_anchor: int = 40
## 進度每 +1，期望戰力乘以 2^(rank_decay)；0.25 ≈ 每 4 點進度翻倍。
var rank_decay: float = 0.25
## 名次上限（超出視為吊車尾，避免無限大）。
var max_rank: int = 200

## 後追加成的「軟上限」：不是硬煞車，而是超過後開始指數遞減。
## 目的：不煮東西、故意卡進度讓排名掉出去，然後靠後追補回——這條路原本是划算的。
## 做法：加成分量 × exp(-本週已用 / 軟上限 × decay_rate)。
## 所以永遠「還能吃」，但吃到後面每一口只剩殘渣；大課長硬要刷也擋不住，
## 只是效率低到不划算，不必用硬上限弄出「這週不能再煮」的難堪體驗。
## 軟上限 = rank50_stats[屬性] × _catchup_ratio × soft_cap_ratio，每周重置。
var soft_cap_ratio: float = 0.25
## 遞減速度：1.0 = 用滿軟上限時只剩 37%；2.0 = 只剩 13.5%。
var catchup_decay_rate: float = 1.0
## 當前週識別碼與本周已用掉的後追加成（屬性 -> 累計值）。
var catchup_week_id: String = ""
var catchup_used: Dictionary = {}

var _catchup_ratio: float = 0.8

var _rank_timer: float = 0.0
var top10_avg_stats: Dictionary = {}
var rank50_stats: Dictionary = {}
var rank_snapshot_season: int = 0

## 料理台格數：3 格免費，愛心幣擴到 9 格（價格表在 data/timers.json）。
var base_slot_count: int = 3
var max_slot_count: int = 9
## 已購買的擴充格數（存檔）。實際格數 = base + 已擴充。
var slot_bought: int = 0
## 每道料理累計做過幾份。突破要吃指定料理（slime_level.json 的 dish.count），
## 所以不能只記「有沒有做過」，必須逐道計數。
var cooked_counts: Dictionary = {}
## 歷史累計做過幾份料理（不因突破吃掉而減少，純成就數字）。
var cooked_total: int = 0
## 料理庫存：完成的料理先存這裡（收取只入庫），等玩家在史萊姆頁餵食
## 才會套用屬性。cooked_counts 是「歷史做過幾份」（突破需求用），
## 兩者刻意分開：改吃庫存不能讓突破進度倒退。
var dish_stock: Dictionary = {}

## --- 配方等級（雙軌制）-----------------------------------------------------
## 一般升級：做滿指定份數（熟練度）自動升級；每 5 級要節點突破。
## 等級越高，餵史萊姆的永久屬性與體型經驗越多。
var recipe_levels: Dictionary = {}      ## recipe_id -> level（1 起算）
var recipe_mastery: Dictionary = {}     ## recipe_id -> 本級累計份數
var recipe_max_level: int = 20
var recipe_masteries: Array[int] = []
var recipe_per_level_percent: float = 0.06
var recipe_breakthrough_every: int = 5
var recipe_breakthroughs: Array[Dictionary] = []
var recipe_base_shape_exp: float = 4.0

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _loaded: bool = false

## --- 自動料理（廚房）------------------------------------------------------
var auto_enabled: bool = true
var auto_cap_hours: float = 8.0
var kitchen_level: int = 1
var kitchen_max_level: int = 15
var kitchen_base_interval: float = 300.0
var kitchen_interval_decay: float = 0.92
var kitchen_min_interval: float = 60.0
var kitchen_base_cost: Dictionary = {"gold": 300, "crops": 40}
var kitchen_cost_growth: float = 1.6
var auto_preferred_order: Array[String] = []
var auto_last_ts: float = 0.0


# ============================================================================
# 生命週期
# ============================================================================

func _ready() -> void:
	_gm = _resolve_game_manager()
	if _gm == null:
		push_error("CookingSystem: 找不到 GameManager，料理系統停用。")
		set_process(false)
		return

	_rng.randomize()
	_load_recipes()
	_load_rank_snapshot()

	# 黃金時間觸發瞬間：台上所有製作中的料理剩餘時間減半。
	var fever := get_node_or_null("/root/FeverSystem")
	if fever != null and fever.has_signal("fever_triggered"):
		fever.connect("fever_triggered", _on_fever_triggered)

	# GameManager 載入存檔後會發出 game_loaded，屆時再還原狀態。
	_gm.game_loaded.connect(_on_game_loaded)
	_gm.game_saving.connect(_on_game_saving)

	_loaded = true
	if _gm.has_method("is_game_ready") and bool(_gm.call("is_game_ready")):
		_restore_from_save()

	# 關卡通關會推進進度，但配方解鎖原本只在載入存檔時補齊，
	# 所以剛打贏一關、進度達標的配方要重開遊戲才會解鎖——實測時這就是
	# 「明明寫進度 3 解鎖，都打到第 2 關了還是鎖著」的原因。
	var stage_system := get_node_or_null("/root/StageSystem")
	if stage_system != null and stage_system.has_signal("progress_changed"):
		stage_system.connect("progress_changed", _on_stage_progress_changed)

	# 連敗累計：每 5 敗記一張線索紙條進研究筆記。
	var battle := get_node_or_null("/root/BattleSystem")
	if battle != null and battle.has_signal("battle_finished"):
		battle.connect("battle_finished", _on_battle_finished_notes)


## 戰鬥結束 → 更新連敗線索。
func _on_battle_finished_notes(_stage_id: String, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		return
	var battle_result: Dictionary = result.get("battle", {}) as Dictionary
	record_battle_outcome(bool(battle_result.get("victory", false)))


func _process(delta: float) -> void:
	# 戰力或進度變動後，排名也會變。每秒檢查一次就夠，不必每幀算 pow()。
	_rank_timer += delta
	if _rank_timer >= 1.0:
		_rank_timer = 0.0
		refresh_rank()

	# 料理以「絕對時間戳」計時，因此關閉 App 期間仍會持續，回來即可收成。
	var now := _now()
	for index in range(slots.size()):
		var slot: Dictionary = slots[index]
		if str(slot.get("recipe_id", "")).is_empty():
			continue
		if bool(slot.get("ready", false)):
			continue
		if now >= float(slot.get("finish_at", 0.0)):
			slot["ready"] = true
			# 循環格：完成即自動收成 + 重煮，不必等玩家點。
			if bool(slot.get("cycle", false)) and not bool(slot.get("cycle_paused", false)):
				_run_cycle(index)
				continue
			_notify_slot_ready(index)


## 循環排程：自動收成（入庫）→ 扣下一份材料重煮 → 缺料則暫停並保留成品。
## 回傳 {ok, collected, restarted, reason}。
func _run_cycle(slot_index: int) -> Dictionary:
	if slot_index < 0 or slot_index >= slots.size():
		return {"ok": false, "reason": "欄位不存在"}
	if not is_slot_ready(slot_index):
		return {"ok": false, "reason": "尚未完成"}

	var recipe_id := str(slots[slot_index].get("recipe_id", ""))
	var report: Dictionary = collect_slot(slot_index, true)
	if not bool(report.get("ok", false)):
		return {"ok": false, "reason": str(report.get("reason", "收取失敗"))}

	var out := {"ok": true, "collected": report, "restarted": false, "reason": ""}
	var check := can_start(recipe_id, slot_index)
	if bool(check.get("ok", false)):
		var started := start_cooking(recipe_id, slot_index)
		out["restarted"] = bool(started.get("ok", false))
		if not out["restarted"]:
			out["reason"] = str(started.get("reason", "無法重煮"))
	else:
		out["reason"] = str(check.get("reason", "材料不足"))

	if not out["restarted"]:
		# 缺料：暫停循環，把狀態留在格子上給 UI 顯示「缺料暫停」。
		if slot_index < slots.size():
			slots[slot_index]["cycle_paused"] = true
			slots[slot_index]["cycle"] = false
			_gm.call("mark_dirty")
			_emit_cycle(slot_index)
	slot_cycle_changed.emit(slot_index, {
		"collected": report, "restarted": out["restarted"], "reason": out["reason"],
	})
	return out


## 欄位完成時只發通知，不自動收成：收成需由玩家或 collect_slot() 觸發。
func _notify_slot_ready(index: int) -> void:
	slot_ready.emit(index, str(slots[index].get("recipe_id", "")))


## 通關後即時解鎖達標的配方（不用等下次載入存檔）。
## 進度前進也代表「應有戰力」提高，落後的玩家排名會被往後推，順便重算。
func _on_stage_progress_changed(_current: int, _highest: int) -> void:
	sync_unlocks_from_progress(true)
	refresh_rank()


# ============================================================================
# 初始化
# ============================================================================

func _resolve_game_manager() -> Node:
	if Engine.has_singleton("GameManager"):
		return Engine.get_singleton("GameManager")
	return get_node_or_null("/root/GameManager")


func _load_recipes() -> void:
	recipes.clear()
	recipe_order.clear()
	recipe_styles.clear()

	var config: Dictionary = _gm.call("read_json_file", RECIPES_PATH) as Dictionary
	if config.is_empty():
		push_error("CookingSystem: 無法載入 %s" % RECIPES_PATH)
		return

	var styles: Variant = config.get("styles", {})
	if typeof(styles) == TYPE_DICTIONARY:
		for key: Variant in (styles as Dictionary).keys():
			if str(key).begins_with("_"):
				continue
			var row: Variant = (styles as Dictionary)[key]
			if typeof(row) == TYPE_DICTIONARY:
				recipe_styles[str(key)] = (row as Dictionary).duplicate(true)

	# 格數與價格表統一由 TimerData（data/timers.json）提供，避免兩份設定打架。
	var timer_data := get_node_or_null("/root/TimerData")
	if timer_data != null:
		base_slot_count = maxi(1, int(timer_data.get("slots_free")))
		max_slot_count = maxi(base_slot_count, int(timer_data.get("slots_max")))

	var list: Variant = config.get("recipes", [])
	if typeof(list) != TYPE_ARRAY:
		push_error("CookingSystem: recipes 必須是陣列。")
		return

	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			push_warning("CookingSystem: 略過非物件的配方項目。")
			continue

		var recipe: Dictionary = item
		var recipe_id := str(recipe.get("id", ""))
		if recipe_id.is_empty():
			push_warning("CookingSystem: 略過缺少 id 的配方。")
			continue
		if recipes.has(recipe_id):
			push_warning("CookingSystem: 配方 id 重複，已略過：%s" % recipe_id)
			continue

		# 時程：配方只寫 tier（例如 t1h），實際秒數與效率由 TimerData 決定。
		var entry: Dictionary = recipe.duplicate(true)
		var tier_id := str(entry.get("tier", ""))
		var quick_minutes := float(entry.get("minutes", 0.0))
		if quick_minutes > 0.0:
			# 快炒：配方直接寫分鐘數（1~5 分），效率仍由 TimerData 依最接近時程換算。
			var timer_ref := get_node_or_null("/root/TimerData")
			var eff := 1.0
			if timer_ref != null:
				var near: Dictionary = timer_ref.call("tier_for_minutes", quick_minutes) as Dictionary
				eff = float(near.get("efficiency", 1.0))
			entry["duration_seconds"] = maxf(1.0, quick_minutes * 60.0)
			entry["efficiency"] = eff
		elif tier_id.is_empty():
			# 舊格式相容：直接寫 duration_seconds 的配方照舊。
			entry["duration_seconds"] = maxf(1.0, _number(entry, "duration_seconds", 60.0))
		else:
			var tier := {}
			var timer_node := get_node_or_null("/root/TimerData")
			if timer_node != null:
				tier = timer_node.call("tier_by_id", tier_id) as Dictionary
			var minutes := float(tier.get("minutes", 60.0))
			entry["duration_seconds"] = maxf(1.0, minutes * 60.0)
			entry["efficiency"] = float(tier.get("efficiency", 1.0))

		recipes[recipe_id] = entry
		recipe_order.append(recipe_id)

	_load_recipe_level_config(config)
	_load_auto_config(config)
	_rebuild_slots()


## 配方等級參數（data/recipes.json 的 recipe_levels 區塊）。
func _load_recipe_level_config(config: Dictionary) -> void:
	var c: Variant = config.get("recipe_levels", {})
	if typeof(c) != TYPE_DICTIONARY:
		return
	var cfg: Dictionary = c as Dictionary
	recipe_max_level = maxi(1, int(_number(cfg, "max_level", float(recipe_max_level))))
	recipe_per_level_percent = maxf(0.0, _number(cfg, "per_level_percent", recipe_per_level_percent))
	recipe_breakthrough_every = maxi(1, int(_number(cfg, "breakthrough_every", float(recipe_breakthrough_every))))
	recipe_base_shape_exp = maxf(0.0, _number(cfg, "base_shape_exp", recipe_base_shape_exp))

	recipe_masteries.clear()
	var raw: Variant = cfg.get("masteries", [])
	if typeof(raw) == TYPE_ARRAY:
		for item: Variant in (raw as Array):
			recipe_masteries.append(maxi(1, int(_number({"v": item}, "v", 3.0))))

	recipe_breakthroughs.clear()
	var list: Variant = cfg.get("breakthroughs", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = item as Dictionary
			var rare: Dictionary = {}
			var raw_rare: Variant = row.get("rare", {})
			if typeof(raw_rare) == TYPE_DICTIONARY:
				for key: Variant in (raw_rare as Dictionary).keys():
					rare[str(key)] = maxi(0, int(_number(raw_rare, key, 0.0)))
			recipe_breakthroughs.append({
				"level": maxi(1, int(_number(row, "level", 5.0))),
				"gold": maxi(0, int(_number(row, "gold", 0.0))),
				"rare": rare,
			})
	recipe_breakthroughs.sort_custom(func(a, b): return int(a["level"]) < int(b["level"]))


func _load_auto_config(config: Dictionary) -> void:
	var a: Dictionary = _number_dict(config, "auto")
	if a.is_empty():
		return
	auto_enabled = bool(a.get("enabled", auto_enabled))
	auto_cap_hours = maxf(0.1, _number(a, "cap_hours", auto_cap_hours))

	var kitchen: Dictionary = _number_dict(a, "kitchen")
	if not kitchen.is_empty():
		kitchen_max_level = maxi(1, int(_number(kitchen, "max_level", float(kitchen_max_level))))
		kitchen_base_interval = maxf(10.0, _number(kitchen, "base_interval_seconds", kitchen_base_interval))
		kitchen_interval_decay = clampf(_number(kitchen, "interval_decay", kitchen_interval_decay), 0.1, 1.0)
		kitchen_min_interval = maxf(5.0, _number(kitchen, "min_interval_seconds", kitchen_min_interval))
		kitchen_cost_growth = maxf(1.01, _number(kitchen, "cost_growth", kitchen_cost_growth))
		var base_cost: Variant = kitchen.get("base_upgrade_cost", {})
		if typeof(base_cost) == TYPE_DICTIONARY:
			kitchen_base_cost = (base_cost as Dictionary).duplicate(true)

	auto_preferred_order.clear()
	var order: Variant = a.get("preferred_order", [])
	if typeof(order) == TYPE_ARRAY:
		for item: Variant in (order as Array):
			auto_preferred_order.append(str(item))


func _load_rank_snapshot() -> void:
	# 後追參數先載入：即使沒有榜單快照，參數也有預設值可供公式使用。
	_load_catchup_config()

	var snapshot: Dictionary = _gm.call("read_json_file", RANK_SNAPSHOT_PATH) as Dictionary
	if snapshot.is_empty():
		push_warning("CookingSystem: 找不到排名快照，後追機制將不會觸發。")
		top10_avg_stats = {}
		rank50_stats = {}
		return

	rank_snapshot_season = int(_number(snapshot, "season", 0.0))
	var top10: Variant = snapshot.get("top10_avg_stats", {})
	var rank50: Variant = snapshot.get("rank50_stats", {})
	top10_avg_stats = (top10 as Dictionary).duplicate(true) if typeof(top10) == TYPE_DICTIONARY else {}
	rank50_stats = (rank50 as Dictionary).duplicate(true) if typeof(rank50) == TYPE_DICTIONARY else {}


## 後追參數：門檻、上限係數、每週預算比例都讀 balance_config.json。
func _load_catchup_config() -> void:
	var balance: Dictionary = _gm.call("read_json_file", BALANCE_PATH) as Dictionary
	var catchup: Variant = balance.get("catchup", {})
	if typeof(catchup) != TYPE_DICTIONARY:
		return

	var catchup_dict: Dictionary = catchup
	_catchup_ratio = clampf(_number(catchup_dict, "ratio", _catchup_ratio), 0.0, 1.0)
	soft_cap_ratio = maxf(0.0, _number(catchup_dict, "soft_cap_ratio", soft_cap_ratio))
	catchup_decay_rate = maxf(0.0, _number(catchup_dict, "decay_rate", catchup_decay_rate))


# ============================================================================
# 存檔整合
# ============================================================================

func _on_game_loaded() -> void:
	_restore_from_save()


func _on_game_saving() -> void:
	_push_save_section()


func _restore_from_save() -> void:
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary

	unlocked_recipes.clear()
	if section.has("unlocked") and typeof(section["unlocked"]) == TYPE_ARRAY:
		for item: Variant in (section["unlocked"] as Array):
			var recipe_id := str(item)
			if recipes.has(recipe_id) and not unlocked_recipes.has(recipe_id):
				unlocked_recipes.append(recipe_id)

	var saved_slots: Variant = section.get("slots", [])
	# 先還原「已購買的格數」，再重建 slots 陣列。
	# 原本是「先 _rebuild_slots() 再讀 slot_bought」——順序顛倒，
	# 陣列依舊值（0）只長到 3 格，之後 slot_bought 變 6 卻沒再重建，
	# 於是 UI 顯示「9 / 9 格」但第 4～9 格還是「未擴充」且不能點。
	slot_bought = clampi(int(_number(section, "slot_bought", 0.0)), 0, max_slot_count - base_slot_count)
	if not section.has("slot_bought") and typeof(saved_slots) == TYPE_ARRAY:
		# 舊存檔沒有 slot_bought：用存檔裡的格數換算。
		slot_bought = clampi((saved_slots as Array).size(), 0, max_slot_count - base_slot_count)
	_rebuild_slots()

	if typeof(saved_slots) == TYPE_ARRAY:
		var saved_list: Array = saved_slots
		var now := _now()
		for index in range(mini(saved_list.size(), slots.size())):
			var entry: Variant = saved_list[index]
			if typeof(entry) != TYPE_DICTIONARY:
				continue

			var entry_dict: Dictionary = entry
			var recipe_id := str(entry_dict.get("recipe_id", ""))
			if recipe_id.is_empty() or not recipes.has(recipe_id):
				continue

			var finish_at := _number(entry_dict, "finish_at", 0.0)
			slots[index] = {
				"recipe_id": recipe_id,
				"finish_at": finish_at,
				"ready": finish_at > 0.0 and now >= finish_at,
				"cycle": bool(entry_dict.get("cycle", false)),
				"cycle_unlocked": bool(entry_dict.get("cycle_unlocked", false)),
				"cycle_paused": bool(entry_dict.get("cycle_paused", false)),
			}

	# 格數已在讀 slots 之前還原並重建，這裡不再重算（避免又把陣列縮回去）。

	recipe_levels.clear()
	var saved_levels: Variant = section.get("recipe_levels", {})
	if typeof(saved_levels) == TYPE_DICTIONARY:
		for key: Variant in (saved_levels as Dictionary).keys():
			var rid := str(key)
			if recipes.has(rid):
				recipe_levels[rid] = clampi(int(_number(saved_levels, key, 1.0)), 1, recipe_max_level)

	recipe_mastery.clear()
	var saved_mastery: Variant = section.get("recipe_mastery", {})
	if typeof(saved_mastery) == TYPE_DICTIONARY:
		for key: Variant in (saved_mastery as Dictionary).keys():
			var rid := str(key)
			if recipes.has(rid):
				recipe_mastery[rid] = maxi(0, int(_number(saved_mastery, key, 0.0)))

	dish_stock.clear()
	var raw_stock: Variant = section.get("dish_stock", {})
	if typeof(raw_stock) == TYPE_DICTIONARY:
		for key: Variant in (raw_stock as Dictionary).keys():
			var n := int(_number(raw_stock, key, 0.0))
			if n > 0 and recipes.has(str(key)):
				dish_stock[str(key)] = n

	cooked_total = maxi(0, int(_number(section, "cooked_total", 0.0)))
	cooked_counts.clear()
	var raw_counts: Variant = section.get("cooked_counts", {})
	if typeof(raw_counts) == TYPE_DICTIONARY:
		for key: Variant in (raw_counts as Dictionary).keys():
			var n := int(_number(raw_counts, key, 0.0))
			if n > 0 and recipes.has(str(key)):
				cooked_counts[str(key)] = n

	# 研究筆記：舊存檔沒有此欄位就保留預設值。
	var saved_notes: Variant = section.get("mystery_notes", {})
	if typeof(saved_notes) == TYPE_DICTIONARY:
		var notes_dict: Dictionary = saved_notes as Dictionary
		mystery_notes["loss_streak_clues"] = (notes_dict.get("loss_streak_clues", []) as Array).duplicate()
		mystery_notes["last_direction_hint"] = str(notes_dict.get("last_direction_hint", ""))
		mystery_notes["has_unread_note"] = bool(notes_dict.get("has_unread_note", false))
		# 舊存檔沒有此清單：把目前解鎖的隱藏配方補進筆記（既有紀錄不覆蓋）。
		var saved_unlocked: Variant = notes_dict.get("unlocked_hidden_recipes", [])
		if typeof(saved_unlocked) == TYPE_ARRAY:
			var merged: Array = (saved_unlocked as Array).duplicate()
			for rid: String in get_unlocked_hidden_recipes():
				var r: Dictionary = recipes.get(rid, {}) as Dictionary
				var nm := str(r.get("name", rid))
				if not merged.has(nm):
					merged.append(nm)
			mystery_notes["unlocked_hidden_recipes"] = merged
	_consecutive_losses = maxi(0, int(_number(section, "consecutive_losses", 0.0)))

	# 存檔若無筆記清單（非常舊的版本），改由目前解鎖狀態建立。
	if not mystery_notes.has("unlocked_hidden_recipes"):
		mystery_notes["unlocked_hidden_recipes"] = []
	for rid2: String in get_unlocked_hidden_recipes():
		var r2: Dictionary = recipes.get(rid2, {}) as Dictionary
		record_unlocked_hidden_recipe(str(r2.get("name", rid2)))

	player_rank = maxi(1, int(_number(section, "rank", float(player_rank))))

	kitchen_level = clampi(int(_number(section, "kitchen_level", float(kitchen_level))), 1, kitchen_max_level)
	auto_last_ts = _number(section, "auto_ts", _now())
	if auto_last_ts <= 0.0:
		auto_last_ts = _now()
	kitchen_changed.emit(kitchen_level, get_kitchen_interval())

	# rank_pinned 只有 update_rank_data()（接真排行榜）會設為 true。
	# 舊存檔沒有這個欄位 → 一律視為自動估算：否則早期版本寫下的 rank_auto=false
	# 會永久黏住，玩家名次永遠停在 1，後追等於不存在。
	if section.has("rank_pinned"):
		rank_auto = not bool(section.get("rank_pinned", false))
	else:
		rank_auto = true

	# 戰力制的存檔才重新估算一次。
	if rank_auto:
		refresh_rank()

	# 後追周預算：舊存檔沒這欄位 → 當作本周還沒用任何額度。
	catchup_week_id = str(section.get("catchup_week_id", ""))
	catchup_used = {}
	var used_data: Variant = section.get("catchup_used", {})
	if typeof(used_data) == TYPE_DICTIONARY:
		for key: Variant in (used_data as Dictionary).keys():
			var amount := _number(used_data, key, 0.0)
			if amount > 0.0:
				catchup_used[str(key)] = amount
	_ensure_week()

	# 首次啟動（存檔無解鎖清單）或關卡進度已推進時，補齊應解鎖的配方。
	sync_unlocks_from_progress(false)

	recipes_changed.emit(unlocked_recipes.duplicate())


func _push_save_section() -> void:
	var packed_slots: Array = []
	for slot: Dictionary in slots:
		packed_slots.append({
			"recipe_id": str(slot.get("recipe_id", "")),
			"finish_at": float(slot.get("finish_at", 0.0)),
			"cycle": bool(slot.get("cycle", false)),
			"cycle_unlocked": bool(slot.get("cycle_unlocked", false)),
			"cycle_paused": bool(slot.get("cycle_paused", false)),
		})

	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"unlocked": unlocked_recipes.duplicate(),
		"slots": packed_slots,
		"rank": player_rank,
		"rank_pinned": not rank_auto,
		"catchup_week_id": catchup_week_id,
		"catchup_used": catchup_used.duplicate(true),
		"kitchen_level": kitchen_level,
		"auto_ts": auto_last_ts,
		"slot_bought": slot_bought,
		"cooked_counts": cooked_counts.duplicate(true),
		"cooked_total": cooked_total,
		"dish_stock": dish_stock.duplicate(true),
		"recipe_levels": recipe_levels.duplicate(),
		"recipe_mastery": recipe_mastery.duplicate(),
		"mystery_notes": mystery_notes.duplicate(true),
		"consecutive_losses": _consecutive_losses,
	})


# ============================================================================
# 欄位
# ============================================================================

func _rebuild_slots() -> void:
	var target := get_slot_count()
	while slots.size() < target:
		slots.append(_empty_slot())
	# 只增不減：縮減欄位會讓進行中的料理消失。
	if slots.size() > target and _has_active_cooking(target):
		target = slots.size()


## 空格預設值（含循環排程欄位，存檔與舊資料都補齊）。
func _empty_slot(prev: Dictionary = {}) -> Dictionary:
	return {
		"recipe_id": "",
		"finish_at": 0.0,
		"ready": false,
		"cycle": bool(prev.get("cycle", false)),
		"cycle_unlocked": bool(prev.get("cycle_unlocked", false)),
		"cycle_paused": bool(prev.get("cycle_paused", false)),
	}


## 欄位數 = 3 格基礎 + 已購買的擴充（上限 9）。
func get_slot_count() -> int:
	return clampi(base_slot_count + slot_bought, base_slot_count, max_slot_count)


## 下一格擴充價格（愛心幣）；已滿回 -1。
func get_slot_upgrade_cost() -> int:
	if get_slot_count() >= max_slot_count:
		return -1
	var td := get_node_or_null("/root/TimerData")
	if td == null:
		return -1
	return int(td.call("next_slot_cost", get_slot_count()))


func can_buy_slot() -> Dictionary:
	var cost := get_slot_upgrade_cost()
	if cost < 0:
		return {"ok": false, "reason": "料理台已滿（%d 格）" % max_slot_count}
	if _gm != null and not bool(_gm.call("has_resources", {"heart_coins": cost})):
		return {"ok": false, "reason": "愛心幣不足（需 %d）" % cost, "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


## 用愛心幣擴一格料理台。
func buy_slot() -> Dictionary:
	var check := can_buy_slot()
	if not bool(check.get("ok", false)):
		return check
	var cost := int(check.get("cost", 0))
	if not bool(_gm.call("spend_resource", "heart_coins", cost)):
		return {"ok": false, "reason": "愛心幣不足"}
	slot_bought += 1
	_rebuild_slots()
	_gm.call("mark_dirty")
	kitchen_changed.emit(kitchen_level, get_kitchen_interval())
	return {"ok": true, "slots": get_slot_count(), "spent": cost}


func _has_active_cooking(from_index: int) -> bool:
	for index in range(from_index, slots.size()):
		if not str(slots[index].get("recipe_id", "")).is_empty():
			return true
	return false


## 歷史累計做過幾份料理（成就數字，突破吃掉也不減）。
func get_cooked_lifetime() -> int:
	return cooked_total


## 某道料理目前累計幾份（突破條件用）。
## 圖鑑用：曾經做過的料理 id（cooked_counts 是歷史累計，扣材料不會歸零到不存在）。
func get_discovered_recipe_ids() -> Array[String]:
	var out: Array[String] = []
	for rid: Variant in cooked_counts.keys():
		if int(cooked_counts[rid]) > 0:
			out.append(str(rid))
	return out


func get_cooked_count(recipe_id: String) -> int:
	return maxi(0, int(cooked_counts.get(recipe_id, 0)))


## 扣除指定數量的料理（突破消耗）。數量不足回 false 且不扣。
func spend_cooked(recipe_id: String, amount: int) -> bool:
	if amount <= 0:
		return true
	var have := get_cooked_count(recipe_id)
	if have < amount:
		return false
	cooked_counts[recipe_id] = have - amount
	if int(cooked_counts[recipe_id]) <= 0:
		cooked_counts.erase(recipe_id)
	if _gm != null:
		_gm.call("mark_dirty")
	return true


# ---------------------------------------------------------------------------
# 配方等級（雙軌：熟練度自動升級 + 節點突破）
# ---------------------------------------------------------------------------

func get_recipe_level(recipe_id: String) -> int:
	return maxi(1, int(recipe_levels.get(recipe_id, 1)))


## 本級累計份數（突破進度條用）。
func get_recipe_mastery(recipe_id: String) -> int:
	return maxi(0, int(recipe_mastery.get(recipe_id, 0)))


## 升到下一級還差幾份；已滿級回 0。
func get_mastery_need(recipe_id: String) -> int:
	if get_recipe_level(recipe_id) >= recipe_max_level:
		return 0
	return get_mastery_required(get_recipe_level(recipe_id))


func get_mastery_required(level: int) -> int:
	if recipe_masteries.is_empty():
		return 3
	var index := clampi(level - 1, 0, recipe_masteries.size() - 1)
	return maxi(1, recipe_masteries[index])


## 等級加成倍率：1 級 = 1.0，每級 +6%。
func get_recipe_mult(recipe_id: String) -> float:
	return 1.0 + recipe_per_level_percent * float(get_recipe_level(recipe_id) - 1)


## 該等級是否需要先突破（每 5 級的節點）。
func is_breakthrough_gate(level: int) -> bool:
	return level > 1 and level % recipe_breakthrough_every == 1


## 下一級需要的突破條件（不需突破回空字典）。
func get_recipe_breakthrough(recipe_id: String) -> Dictionary:
	var next_level := get_recipe_level(recipe_id) + 1
	if get_recipe_level(recipe_id) >= recipe_max_level:
		return {}
	if not is_breakthrough_gate(next_level):
		return {}
	for row: Dictionary in recipe_breakthroughs:
		if int(row["level"]) == next_level - 1:
			return row.duplicate(true)
	return {}


## 是否能突破（材料夠、熟練度也滿）。
func can_breakthrough_recipe(recipe_id: String) -> Dictionary:
	var gate := get_recipe_breakthrough(recipe_id)
	if gate.is_empty():
		return {"ok": false, "reason": "這一級不需要突破"}
	if get_recipe_mastery(recipe_id) < get_mastery_need(recipe_id):
		return {"ok": false, "reason": "熟練度不足"}
	var costs: Dictionary = gate.get("rare", {}) as Dictionary
	costs = costs.duplicate()
	if int(gate.get("gold", 0)) > 0:
		costs["gold"] = int(gate["gold"])
	if _gm != null and not bool(_gm.call("has_resources", costs)):
		return {"ok": false, "reason": "材料不足", "cost": costs}
	return {"ok": true, "reason": "", "cost": costs}


func breakthrough_recipe(recipe_id: String) -> Dictionary:
	var check := can_breakthrough_recipe(recipe_id)
	if not bool(check.get("ok", false)):
		return check
	var costs: Dictionary = check.get("cost", {})
	for key: Variant in costs.keys():
		if not bool(_gm.call("spend_resource", str(key), int(costs[key]))):
			return {"ok": false, "reason": "材料不足"}
	var new_level := get_recipe_level(recipe_id) + 1
	recipe_levels[recipe_id] = new_level
	_gm.call("mark_dirty")
	recipe_level_changed.emit(recipe_id, new_level)
	return {"ok": true, "level": new_level}


## 做一份料理的熟練度推進（collect_slot 呼叫）。規則：
##   1. 熟練度 +1。
##   2. 若下一級是突破節點：熟練度滿了也不能升，等玩家突破。
##   3. 否則熟練度達標 → 升級、熟練度歸零；一次收成可連續升多級（防舊存檔堆積）。
func _advance_mastery(recipe_id: String) -> void:
	recipe_mastery[recipe_id] = get_recipe_mastery(recipe_id) + 1
	var leveled := false
	while get_recipe_level(recipe_id) < recipe_max_level:
		if is_breakthrough_gate(get_recipe_level(recipe_id) + 1):
			break
		var need := get_mastery_need(recipe_id)
		if need <= 0 or get_recipe_mastery(recipe_id) < need:
			break
		recipe_mastery[recipe_id] = get_recipe_mastery(recipe_id) - need
		recipe_levels[recipe_id] = get_recipe_level(recipe_id) + 1
		leveled = true

	recipe_mastery_changed.emit(recipe_id, get_recipe_mastery(recipe_id))
	if leveled:
		recipe_level_changed.emit(recipe_id, get_recipe_level(recipe_id))


func get_stage_progress() -> int:
	return _get_stage_progress()


func _get_stage_progress() -> int:
	var stage_system := get_node_or_null("/root/StageSystem")
	if stage_system != null and stage_system.has_method("get_progress_score"):
		return int(stage_system.call("get_progress_score"))
	return 0


# ============================================================================
# 配方查詢 / 解鎖
# ============================================================================

func get_recipe(recipe_id: String) -> Dictionary:
	var recipe: Variant = recipes.get(recipe_id, {})
	if typeof(recipe) != TYPE_DICTIONARY:
		return {}
	return (recipe as Dictionary).duplicate(true)


## 配方風格 id：快炒 = stir_fry、慢燉 = slow（舊配方沒寫就視為慢燉）。
func get_recipe_style_id(recipe_id: String) -> String:
	var recipe: Variant = recipes.get(recipe_id, {})
	if typeof(recipe) != TYPE_DICTIONARY:
		return ""
	var style := str((recipe as Dictionary).get("style", "slow"))
	return style if recipe_styles.has(style) else "slow"


## 給 UI 用的風格資訊：名稱（快炒（1~5分）／慢燉（長時高CP））、短標籤與顏色。
func get_recipe_style(recipe_id: String) -> Dictionary:
	var style_id := get_recipe_style_id(recipe_id)
	var row: Variant = recipe_styles.get(style_id, {})
	var info: Dictionary = (row as Dictionary).duplicate(true) if typeof(row) == TYPE_DICTIONARY else {}
	info["id"] = style_id
	if not info.has("name"):
		info["name"] = "慢燉（長時高CP）" if style_id == "slow" else "快炒（1~5分）"
	if not info.has("badge"):
		info["badge"] = "慢燉" if style_id == "slow" else "快炒"
	if not info.has("color"):
		info["color"] = "#6ee7b7" if style_id == "slow" else "#ff8a7a"
	info["quick"] = style_id != "slow"
	return info


func is_unlocked(recipe_id: String) -> bool:
	return unlocked_recipes.has(recipe_id)


func unlock_recipe(recipe_id: String) -> bool:
	if not recipes.has(recipe_id) or unlocked_recipes.has(recipe_id):
		return false

	unlocked_recipes.append(recipe_id)
	# 隱藏配方解鎖一併記進研究筆記（用配方名稱，便條紙才讀得懂）。
	var unlocked_def: Dictionary = recipes.get(recipe_id, {}) as Dictionary
	if bool(unlocked_def.get("hidden", false)) and not bool(unlocked_def.get("is_dark", false)):
		record_unlocked_hidden_recipe(str(unlocked_def.get("name", recipe_id)))
	_gm.call("mark_dirty")
	recipes_changed.emit(unlocked_recipes.duplicate())
	return true


## 依關卡進度自動解鎖；announce=false 時不重複發訊號。
func sync_unlocks_from_progress(announce: bool = true) -> void:
	var progress := _get_stage_progress()
	var changed := false

	for recipe_id: String in recipe_order:
		if unlocked_recipes.has(recipe_id):
			continue
		var recipe: Dictionary = recipes[recipe_id]
		var required := int(_number(recipe, "unlock_stage", 0.0))
		if progress >= required:
			unlocked_recipes.append(recipe_id)
			changed = true

	if changed:
		_gm.call("mark_dirty")
		if announce:
			recipes_changed.emit(unlocked_recipes.duplicate())


func get_unlocked_recipe_ids() -> Array[String]:
	return unlocked_recipes.duplicate()


# ============================================================================
# 排名估算（後追的前提）
# ============================================================================

## 戰力指數：與 BattleSystem 的 DPS 同源（但不依賴它，避免循環相依）。
## power = 生命/10 + 每秒期望傷害；初始 = 100/10 + 10×1×(1+0.05) = 20.5。
func get_power_score() -> float:
	if _gm == null:
		return 20.5

	var stats: Dictionary = _gm.get("base_stats")
	var max_hp := maxf(0.0, _number(stats, "max_hp", 0.0))
	var attack := maxf(0.0, _number(stats, "attack", 0.0))
	var speed := maxf(0.01, _number(stats, "attack_speed", 1.0))
	var crit := clampf(_number(stats, "crit_rate", 0.0), 0.0, 1.0)

	var crit_multiplier := 2.0
	var battle := get_node_or_null("/root/BattleSystem")
	if battle != null:
		crit_multiplier = maxf(1.0, float(battle.get("crit_multiplier")))

	var dps := attack * speed * (1.0 + crit * (crit_multiplier - 1.0))
	return maxf(0.001, max_hp / 10.0 + dps)


## 該進度「應該」有的戰力。低於這個值才代表玩家落後（不是看絕對強度）。
## 不這樣做的話，用賽季榜尾的絕對值當標準，新手一進場就被算成第 200 名，
## 直接領滿額後追加成，經濟會崩。
func get_expected_power() -> float:
	var progress := maxi(1, _get_stage_progress())
	return 20.5 * pow(2.0, float(progress - 1) * rank_decay)


## 依「實際戰力 / 應有戰力」換算名次。比例 1.0 → rank_anchor（預設 40，在門檻內）。
func estimate_rank() -> int:
	var expected := maxf(0.001, get_expected_power())
	var ratio := clampf(get_power_score() / expected, 0.01, 100.0)
	return clampi(int(round(float(rank_anchor) / ratio)), 1, max_rank)


## 重新推算排名；有變動才發訊號。回傳排名是否改變。
func refresh_rank() -> bool:
	if not rank_auto:
		return false

	var estimated := estimate_rank()
	if estimated == player_rank:
		return false

	player_rank = estimated
	rank_updated.emit(player_rank)
	if _gm != null:
		_gm.call("mark_dirty")
	return true


# ============================================================================
# 後追週預算（防「故意不煮」刷加成）
# ============================================================================

## 當前週識別碼。用 ISO 週（年 + 週序），跨週自然重置，不需排程。
func get_week_id() -> String:
	var date := Time.get_datetime_dict_from_unix_time(int(_now()))
	var year := int(date["year"])
	var month := int(date["month"])
	var day := int(date["day"])

	# 以「當年 1 月 1 日為第 1 週」的簡單週序，避免引入 ISO 曆法的邊界麻煩。
	# 目的只是分桶，不是給人看的日曆，差一週不影響經濟。
	var day_of_year := 0
	var month_days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if (year % 4 == 0 and year % 100 != 0) or year % 400 == 0:
		month_days[1] = 29
	for i in range(month - 1):
		day_of_year += int(month_days[i])
	day_of_year += day

	var week := int((day_of_year - 1) / 7) + 1
	return "%04d-W%02d" % [year, week]


## 每個屬性本周的「軟上限」：超過後加成開始指數遞減，但不是硬停。
func get_weekly_budget(stat_key: String) -> float:
	var r50: Dictionary = _catchup_context()["rank50"]
	var cap := _number(r50, stat_key, 0.0) * _catchup_ratio
	return maxf(0.0, cap * soft_cap_ratio)


## 本周該屬性目前的加成效率（1.0 = 全額，越接近 0 越剩殘渣）。
## 這才是「還能吃但指數型遞減」的核心：不夾總量，只乘上一個衰減係數。
func get_catchup_efficiency(stat_key: String) -> float:
	var budget := get_weekly_budget(stat_key)
	# 沒有 rank50 資料 → 沒有衰減概念，維持全額。
	if budget <= 0.0:
		return 1.0

	var used := maxf(0.0, _number(catchup_used, stat_key, 0.0))
	var ratio := used / budget
	var efficiency := exp(-ratio * catchup_decay_rate)
	if is_nan(efficiency) or is_inf(efficiency):
		return 1.0
	return clampf(efficiency, 0.0, 1.0)


## 本周該屬性「再吃下去大概還值多少」：用於 UI 顯示，不是硬限制。
## 回傳：以當前效率計算，想拿到 1 點加成需要消耗多少軟上限額度。
func get_weekly_remaining(stat_key: String) -> float:
	return maxf(0.0, get_weekly_budget(stat_key) - _number(catchup_used, stat_key, 0.0))


## 跨週時清空已用額度。
func _ensure_week() -> void:
	var current := get_week_id()
	if catchup_week_id == current:
		return

	catchup_week_id = current
	catchup_used = {}
	if _gm != null:
		_gm.call("mark_dirty")


## 把「後追加成部分」乘上指數遞減係數，並記帳已用量。
## 回傳調整後的 final_gain。base 部分永遠不受影響。
## commit=false 時只試算、不扣額度（預覽用）——否則看一下就白白消耗本週額度。
##
## 關鍵：不是「額度用完就停」，而是「越吃越不甜」。
## 每次加成先乘上當前效率，再把實際給予量記進已用額度。
func _clamp_by_weekly_budget(
	base_gain: Dictionary, final_gain: Dictionary, commit: bool = true
) -> Dictionary:
	_ensure_week()

	var result: Dictionary = final_gain.duplicate(true)
	for raw_key: Variant in final_gain.keys():
		var stat_key := str(raw_key)
		var before := _number(base_gain, raw_key, 0.0)
		var after := _number(final_gain, raw_key, 0.0)
		var bonus := after - before
		if bonus <= 0.0:
			continue

		# 沒有 rank50 資料 → 沒有遞減概念，維持原樣（測試 / 無榜單環境）。
		if get_weekly_budget(stat_key) <= 0.0:
			continue

		var efficiency := get_catchup_efficiency(stat_key)
		var allowed := maxf(0.0, bonus * efficiency)
		if commit:
			var used := maxf(0.0, _number(catchup_used, stat_key, 0.0))
			catchup_used[stat_key] = used + allowed
		result[raw_key] = before + allowed

	return result


# ============================================================================
# 開始料理
# ============================================================================

## 回傳 {ok: bool, reason: String}；reason 供 UI 直接顯示。
func can_start(recipe_id: String, slot_index: int = -1) -> Dictionary:
	if not recipes.has(recipe_id):
		return {"ok": false, "reason": "配方不存在"}

	if not unlocked_recipes.has(recipe_id):
		return {"ok": false, "reason": "配方尚未解鎖"}

	if slot_index >= 0:
		if slot_index >= slots.size():
			return {"ok": false, "reason": "欄位不存在"}
		if not str(slots[slot_index].get("recipe_id", "")).is_empty():
			return {"ok": false, "reason": "該欄位使用中"}
	else:
		if find_free_slot() < 0:
			return {"ok": false, "reason": "沒有空閒的料理欄位"}

	var recipe: Dictionary = recipes[recipe_id]
	var costs := _dictionary(recipe, "cost")
	if not bool(_gm.call("has_resources", costs)):
		return {"ok": false, "reason": "材料不足", "costs": costs}

	return {"ok": true, "reason": ""}


func find_free_slot() -> int:
	for index in range(slots.size()):
		if str(slots[index].get("recipe_id", "")).is_empty():
			return index
	return -1


func start_cooking(recipe_id: String, slot_index: int = -1) -> Dictionary:
	var check := can_start(recipe_id, slot_index)
	if not bool(check.get("ok", false)):
		return check

	var target := slot_index if slot_index >= 0 else find_free_slot()
	var recipe: Dictionary = recipes[recipe_id]
	var costs := _dictionary(recipe, "cost")

	# 扣材料：先全部驗證過，再逐項扣，避免扣一半失敗。
	if not bool(_gm.call("has_resources", costs)):
		return {"ok": false, "reason": "材料不足"}

	for key: Variant in costs.keys():
		var amount := int(_number(costs, key, 0.0))
		if amount <= 0:
			continue
		if not bool(_gm.call("spend_resource", str(key), amount)):
			# 理論上不會發生（前面已驗證），但仍保護。
			push_error("CookingSystem: 扣材料失敗 %s x%d" % [key, amount])
			return {"ok": false, "reason": "材料不足"}

	var duration := maxf(1.0, _number(recipe, "duration_seconds", 60.0))
	# 徽章加成：料理速度（縮短製作時間）。
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null:
		var speed_mult := float(ach.call("stat_multiplier", "cooking_speed"))
		if speed_mult > 1.0:
			duration /= speed_mult
	var finish_at := _now() + duration

	var keep := slots[target] if target < slots.size() else {}
	slots[target] = {
		"recipe_id": recipe_id,
		"finish_at": finish_at,
		"ready": false,
		"cycle": bool(keep.get("cycle", false)),
		"cycle_unlocked": bool(keep.get("cycle_unlocked", false)),
		"cycle_paused": false,
	}
	_gm.call("mark_dirty")

	slot_started.emit(target, recipe_id, finish_at)
	_charge_fever()
	return {"ok": true, "reason": "", "slot": target, "finish_at": finish_at}


## 這格加速要幾顆愛心幣（依剩餘時間，ceil(分鐘/5)）。
func get_rush_cost(slot_index: int) -> int:
	if slot_index < 0 or slot_index >= slots.size():
		return 0
	var slot: Dictionary = slots[slot_index]
	if str(slot.get("recipe_id", "")).is_empty():
		return 0
	var remaining := float(slot.get("finish_at", 0.0)) - _now()
	if remaining <= 0.0:
		return 0
	var td := get_node_or_null("/root/TimerData")
	if td == null:
		return 0
	return int(td.call("accelerate_cost", remaining))


## 加速：扣愛心幣換立即完成。材料在開始時就付過了，這裡不再扣。
## free=true 只給測試／除錯用（不扣幣），正式流程一律走免費以外。
func rush_slot(slot_index: int, free: bool = false) -> Dictionary:
	if slot_index < 0 or slot_index >= slots.size():
		return {"ok": false, "reason": "欄位不存在"}
	var slot: Dictionary = slots[slot_index]
	if str(slot.get("recipe_id", "")).is_empty():
		return {"ok": false, "reason": "這一格沒有在煮東西"}
	if is_slot_ready(slot_index):
		return {"ok": false, "reason": "已經完成了"}

	var cost := get_rush_cost(slot_index)
	# 加速烹飪扣款：低於 100 愛心幣直接扣（全域免二次確認），不另開彈窗。
	if cost > 0 and not free:
		if _gm == null or not bool(_gm.call("has_resources", {"heart_coins": cost})):
			return {"ok": false, "reason": "愛心幣不足（需 %d）" % cost}
		if not bool(_gm.call("spend_resource", "heart_coins", cost)):
			return {"ok": false, "reason": "愛心幣不足"}
	elif free:
		cost = 0

	slot["finish_at"] = _now()
	slot["ready"] = true
	# 循環格加速後直接走自動結算，玩家不必再點一次「收取」。
	var auto_report: Dictionary = {}
	if bool(slot.get("cycle", false)) and not bool(slot.get("cycle_paused", false)):
		auto_report = _run_cycle(slot_index)
	_gm.call("mark_dirty")
	_notify_slot_ready(slot_index)
	return {"ok": true, "spent": cost, "auto": auto_report}


## 這一格是否已永久解鎖循環排程。
func is_cycle_unlocked(slot_index: int) -> bool:
	if slot_index < 0 or slot_index >= slots.size():
		return false
	return bool(slots[slot_index].get("cycle_unlocked", false))


## 是否正開啟循環。
func is_cycle_on(slot_index: int) -> bool:
	if not is_cycle_unlocked(slot_index):
		return false
	return bool(slots[slot_index].get("cycle", false))


## 是否因缺料而暫停。
func is_cycle_paused(slot_index: int) -> bool:
	if slot_index < 0 or slot_index >= slots.size():
		return false
	return bool(slots[slot_index].get("cycle_paused", false))


## 永久解鎖某格的循環權限（50 愛心幣）。已解鎖回 ok=false/reason=已解鎖。
func unlock_cycle(slot_index: int) -> Dictionary:
	if slot_index < 0 or slot_index >= slots.size():
		return {"ok": false, "reason": "欄位不存在"}
	var slot: Dictionary = slots[slot_index]
	if bool(slot.get("cycle_unlocked", false)):
		return {"ok": false, "reason": "已解鎖"}
	if _gm == null or not bool(_gm.call("has_resources", {"heart_coins": CYCLE_UNLOCK_COST})):
		return {"ok": false, "reason": "愛心幣不足（需 %d）" % CYCLE_UNLOCK_COST}
	if not bool(_gm.call("spend_resource", "heart_coins", CYCLE_UNLOCK_COST)):
		return {"ok": false, "reason": "愛心幣不足"}
	slot["cycle_unlocked"] = true
	slot["cycle"] = true
	slot["cycle_paused"] = false
	_gm.call("mark_dirty")
	_emit_cycle(slot_index)
	return {"ok": true, "spent": CYCLE_UNLOCK_COST}


## 切換循環開關（需先解鎖）。
func set_cycle(slot_index: int, enabled: bool) -> Dictionary:
	if slot_index < 0 or slot_index >= slots.size():
		return {"ok": false, "reason": "欄位不存在"}
	if not is_cycle_unlocked(slot_index):
		return {"ok": false, "reason": "尚未解鎖循環"}
	var slot: Dictionary = slots[slot_index]
	slot["cycle"] = enabled
	if enabled:
		slot["cycle_paused"] = false
		# 重新開啟時若剛好已經煮好，立刻跑一次自動結算。
		if str(slot.get("recipe_id", "")).is_empty() or is_slot_ready(slot_index):
			_run_cycle(slot_index)
	_gm.call("mark_dirty")
	_emit_cycle(slot_index)
	return {"ok": true}


func _emit_cycle(slot_index: int) -> void:
	var slot: Dictionary = slots[slot_index] if slot_index < slots.size() else {}
	slot_cycle_changed.emit(slot_index, slot.duplicate(true))


# ============================================================================
# 收成 / 後追結算
# ============================================================================

func is_slot_ready(slot_index: int) -> bool:
	if slot_index < 0 or slot_index >= slots.size():
		return false
	var slot: Dictionary = slots[slot_index]
	if str(slot.get("recipe_id", "")).is_empty():
		return false
	return bool(slot.get("ready", false)) or _now() >= float(slot.get("finish_at", 0.0))


## 收取。store_only=true 時「只入庫」：屬性與體型經驗留到玩家在史萊姆頁
## 餵食時才套用（owner 2026-12-04 的流程）。預設 false 保留舊行為給測試。
func collect_slot(slot_index: int, store_only: bool = false) -> Dictionary:
	if not is_slot_ready(slot_index):
		return {"ok": false, "reason": "尚未完成"}

	var slot: Dictionary = slots[slot_index]
	var recipe_id := str(slot.get("recipe_id", ""))
	var recipe: Dictionary = get_recipe(recipe_id)
	if recipe.is_empty():
		# 配方被下架：清掉欄位，避免卡死（循環設定保留）。
		slots[slot_index] = _empty_slot(slots[slot_index])
		return {"ok": false, "reason": "配方已不存在"}

	var base_gain := _dictionary(recipe, "base_gain")
	# 黃金時間：完成／領取時 25% 機率大成功（份數翻倍）。
	# 標記要在等級倍率之前，屬性、獎勵、體型經驗才會一起翻倍。
	var fever_on := _fever_active()
	var grand_success := fever_on and _rng.randf() < 0.25
	var portion_mult := 2.0 if grand_success else 1.0

	# 配方等級：這道料理做越多次越強，屬性與體型經驗等比提升。
	# 在進後追計算前就先乘上，後追才不會把等級加成當成「憑空多給」。
	var level_mult := get_recipe_mult(recipe_id) * portion_mult
	# 圖鑑套裝【料理大師】：所有料理的永久屬性效果 +5%。
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("get_stat_modifiers"):
		var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		level_mult *= 1.0 + _number(cm, "cooking_gain_percent", 0.0)
	for key: Variant in base_gain.keys():
		base_gain[key] = float(base_gain[key]) * level_mult

	# --- 後追核心 -----------------------------------------------------------
	# 由 GameManager 依「玩家排名 + top10 平均 + rank50 資料」計算實際獲得量。
	# 排名 <= 50 時原樣回傳 base_gain；排名 > 50 且某屬性低於 rank50*0.8 時，
	# 額外加上 top10_avg*0.005，且不得突破 rank50*0.8 的追趕上限。
	var ctx := _catchup_context()
	var final_gain: Dictionary = _gm.call(
		"calculate_cooking_gain", base_gain, int(ctx["rank"]), ctx["top10"], ctx["rank50"]
	) as Dictionary

	# 周預算：後追加成每周有上限，避免「故意不煮、卡進度」把後追當成長主路徑。
	final_gain = _clamp_by_weekly_budget(base_gain, final_gain)

	# 後追爐火：依配方階級決定要吃多少爐火、加成打幾折。
	# 低階料理只能吃到 5%，高階 100% —— 想追進度就得煮得起高階料理。
	var furnace := _apply_furnace_catchup(recipe_id, base_gain, final_gain)
	final_gain = furnace["gain"] as Dictionary

	# 屬性類獲得量套用到 base_stats（GameManager 會再做型別上限夾制）。
	# 只入庫時不套用 —— 這正是「廚房不收菜、餵食才算」的關鍵差別。
	if not store_only:
		_gm.call("apply_cooking_gain", final_gain)
	else:
		dish_stock[recipe_id] = int(dish_stock.get(recipe_id, 0)) + int(portion_mult)

	# 非屬性獎勵（金幣、礦石…）直接進背包。
	var bonus_rewards := _dictionary(recipe, "bonus_rewards")
	for key: Variant in bonus_rewards.keys():
		var amount := int(_number(bonus_rewards, key, 0.0))
		if amount != 0:
			_gm.call("add_resource_from", "cooking", str(key), amount)

	# 成就計數：完成的份數（大成功算兩份）。
	var ach_cook := get_node_or_null("/root/AchievementSystem")
	if ach_cook != null:
		ach_cook.call("bump", "dishes_cooked", int(portion_mult))

	var report := {
		"ok": true,
		"recipe_id": recipe_id,
		"base_gain": base_gain.duplicate(true),
		"final_gain": final_gain.duplicate(true),
		"catchup_applied": _gain_differs(base_gain, final_gain),
		"bonus_rewards": bonus_rewards.duplicate(true),
		"player_rank": player_rank,
		"collected_at": _now(),
	}

	cooked_counts[recipe_id] = int(cooked_counts.get(recipe_id, 0)) + 1
	cooked_total += 1
	report["cooked_total"] = int(cooked_counts[recipe_id])
	report["cooked_lifetime"] = cooked_total
	report["count"] = int(portion_mult)
	report["recipe_level"] = get_recipe_level(recipe_id)
	report["recipe_mult"] = level_mult

	# 餵史萊姆吃料理：體型成長經驗（等級越高，一份飯長得越快）。
	# 同樣只在「真的吃掉」時給；入庫階段不算成長。
	if not store_only:
		var slime := get_node_or_null("/root/SlimeLevelSystem")
		if slime != null and slime.has_method("add_shape_exp"):
			var shape_gain := recipe_base_shape_exp * level_mult
			slime.call("add_shape_exp", shape_gain, recipe_id)
			report["shape_exp"] = shape_gain

	# 熟練度推進（可能升級，也可能卡在突破節點前）。
	_advance_mastery(recipe_id)
	report["level_after"] = get_recipe_level(recipe_id)
	report["mastery"] = get_recipe_mastery(recipe_id)
	report["mastery_need"] = get_mastery_need(recipe_id)
	report["store_only"] = store_only
	report["stock"] = int(dish_stock.get(recipe_id, 0))

	# 美食圖鑑：首次做出這道料理 → 永久屬性加成（由 GameManager 匯總）。
	if _gm.has_method("register_cooking_discovery"):
		report["new_discovery"] = bool(_gm.call("register_cooking_discovery", recipe_id))

	# 清空欄位（保留循環解鎖與開關，循環格才接得上下一輪）。
	slots[slot_index] = _empty_slot(slots[slot_index])
	_gm.call("mark_dirty")

	slot_collected.emit(slot_index, report)
	_charge_fever()
	return report


## 加速券：把所有進行中的料理往前推 seconds 秒（不扣材料、不扣愛心幣）。
func apply_speed_boost(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var changed := false
	for index in range(slots.size()):
		var slot: Dictionary = slots[index]
		if str(slot.get("recipe_id", "")).is_empty():
			continue
		if bool(slot.get("ready", false)):
			continue
		slot["finish_at"] = float(slot.get("finish_at", 0.0)) - seconds
		changed = true
		if _now() >= float(slot["finish_at"]):
			slot["ready"] = true
			_notify_slot_ready(index)
	if changed:
		_gm.call("mark_dirty")


## 一次收成所有已完成欄位，回傳報告陣列。
func collect_all_ready() -> Array:
	var reports: Array = []
	for index in range(slots.size()):
		if is_slot_ready(index):
			var report := collect_slot(index)
			if bool(report.get("ok", false)):
				reports.append(report)
	return reports


# ============================================================================
# 料理庫存與餵食（史萊姆頁）
# ============================================================================

## 目前庫存的料理：{recipe_id: count}。只回還有貨的。
func get_dish_stock() -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in dish_stock.keys():
		var n := int(dish_stock[key])
		if n > 0 and recipes.has(str(key)):
			out[str(key)] = n
	return out


## 這道配方「做完之後」的預估戰力。公式與 get_power_score 同源，
## 只把 base_gain（含配方等級倍率）先加進去再算一次。
## 用同一支公式而不是另寫一份，才不會出現「預估 105 實際 98」的落差。
func preview_power(recipe_id: String) -> Dictionary:
	if _gm == null:
		return {"now": 0.0, "after": 0.0, "delta": 0.0}
	var recipe := get_recipe(recipe_id)
	if recipe.is_empty():
		return {"now": 0.0, "after": 0.0, "delta": 0.0}

	var now := get_power_score()
	var mult := get_recipe_mult(recipe_id)
	var gain: Dictionary = recipe.get("base_gain", {}) as Dictionary
	var stats: Dictionary = _gm.get("base_stats") as Dictionary
	var max_hp := maxf(0.0, _number(stats, "max_hp", 0.0))
	var attack := maxf(0.0, _number(stats, "attack", 0.0))
	for key: Variant in gain.keys():
		var add := _number(gain, key, 0.0) * mult
		if add <= 0.0:
			continue
		match str(key):
			"max_hp":
				max_hp += add
			"attack":
				attack += add
			_:
				pass

	var speed := maxf(0.01, _number(stats, "attack_speed", 1.0))
	var crit := clampf(_number(stats, "crit_rate", 0.0), 0.0, 1.0)
	var crit_multiplier := 2.0
	var battle := get_node_or_null("/root/BattleSystem")
	if battle != null:
		crit_multiplier = maxf(1.0, float(battle.get("crit_multiplier")))
	var after := maxf(0.001, max_hp / 10.0 + attack * speed * (1.0 + crit * (crit_multiplier - 1.0)))
	return {"now": now, "after": after, "delta": after - now}


## 一鍵收成：把所有完成的欄位收進食物欄（只入庫，不套屬性）。
func collect_all_to_stock() -> Dictionary:
	var total := 0
	var names: Array[String] = []
	for i in range(slots.size()):
		if not is_slot_ready(i):
			continue
		var r: Dictionary = collect_slot(i, true)
		if not bool(r.get("ok", false)):
			continue
		total += int(r.get("count", 0))
		var rid := str(r.get("recipe_id", ""))
		var recipe := get_recipe(rid)
		names.append("%s×%d" % [str(recipe.get("name", rid)), int(r.get("count", 0))])
	if total <= 0:
		return {"ok": false, "reason": "沒有煮好的料理"}
	return {"ok": true, "count": total, "summary": "　".join(names)}


## 推薦配方：符合突破需求優先，其次是「能最快提升當前最高屬性」。
func recommended_recipe() -> String:
	var unlocked := get_unlocked_recipe_ids()
	if unlocked.is_empty():
		return ""

	# 1) 突破需要的那道料理
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("get_breakthrough_dish_need"):
		var need: Dictionary = slime.call("get_breakthrough_dish_need") as Dictionary
		var rid := str(need.get("recipe_id", ""))
		if not rid.is_empty() and unlocked.has(rid):
			if int(need.get("have", 0)) < int(need.get("need", 0)):
				return rid

	# 2) 能最快提升最高屬性：單份 gain / 製作秒數 最大者。
	var stats: Dictionary = {}
	if _gm != null:
		stats = _gm.get("base_stats") as Dictionary
	var best := ""
	var best_score := 0.0
	for rid: String in unlocked:
		var recipe := get_recipe(rid)
		if recipe.is_empty():
			continue
		var check: Dictionary = can_start(rid, -1) as Dictionary
		if not bool(check.get("ok", false)):
			continue
		var duration := maxf(1.0, _number(recipe, "duration_seconds", 60.0))
		var mult := get_recipe_mult(rid)
		var gain: Dictionary = recipe.get("base_gain", {}) as Dictionary
		var score := 0.0
		for key: Variant in gain.keys():
			var k := str(key)
			if not stats.has(k):
				continue
			# 只看「目前最高的那一項」，避免低階屬性把分數墊高。
			score += _number(gain, key, 0.0) * mult
		score /= duration
		if score > best_score:
			best_score = score
			best = rid
	return best


## 幾個欄位已經煮好、等玩家收（下一步推薦用）。
func count_ready_slots() -> int:
	var n := 0
	for i in range(slots.size()):
		if is_slot_ready(i):
			n += 1
	return n


## 有沒有「空欄位 + 至少一道配方材料足夠」。
## 這是「現在就能開始煮」的判斷，不含欄位全滿的情況。
func has_cookable_free_slot() -> bool:
	if _find_free_slot_index() < 0:
		return false
	for recipe_id: String in recipe_order:
		if not unlocked_recipes.has(recipe_id):
			continue
		var check: Dictionary = can_start(recipe_id, -1) as Dictionary
		if bool(check.get("ok", false)):
			return true
	return false


## 第一個空欄位索引；沒有回 -1。
func _find_free_slot_index() -> int:
	for i in range(slots.size()):
		if str((slots[i] as Dictionary).get("recipe_id", "")).is_empty():
			return i
	return -1


func get_dish_amount(recipe_id: String) -> int:
	return maxi(0, int(dish_stock.get(recipe_id, 0)))


## 突破保護：某道料理「至少」要留幾份不能餵。
## 直接向 SlimeLevelSystem 問，不在這裡存一份 —— 存副本就得處理
## 「升級了但沒同步」「讀檔後忘了重建」這些失效情況，反而容易出錯。
func get_feed_reserve(recipe_id: String) -> int:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null or not slime.has_method("get_breakthrough_dish_need"):
		return 0
	var need: Dictionary = slime.call("get_breakthrough_dish_need") as Dictionary
	if need.is_empty():
		return 0
	if str(need.get("recipe_id", "")) != recipe_id:
		return 0
	return maxi(0, int(need.get("need", 0)))


## 還能餵幾份（扣掉突破保留量）。
func get_feedable_amount(recipe_id: String) -> int:
	return maxi(0, get_dish_amount(recipe_id) - get_feed_reserve(recipe_id))


## 餵史萊姆吃 count 份。回傳本次總共拿到的屬性，UI 用來飄字。
## 一次算總和而不是逐份結算：連餵 30 份時逐份 apply 會產生 30 次
## stats_changed 訊號，整個 UI 會卡住（實測）。
func feed_slime(recipe_id: String, count: int) -> Dictionary:
	if count <= 0:
		return {"ok": false, "reason": "數量必須大於 0"}
	var have := get_feedable_amount(recipe_id)
	if have <= 0:
		return {"ok": false, "reason": "沒有可餵的料理（或已被突破預留）"}
	var use := mini(count, have)

	var recipe := get_recipe(recipe_id)
	if recipe.is_empty():
		return {"ok": false, "reason": "配方不存在"}

	dish_stock[recipe_id] = int(dish_stock.get(recipe_id, 0)) - use
	if int(dish_stock[recipe_id]) <= 0:
		dish_stock.erase(recipe_id)

	# 屬性：base_gain × 配方等級倍率 × 份數。
	var level_mult := get_recipe_mult(recipe_id)
	var base_gain := _dictionary(recipe, "base_gain")
	var total_gain: Dictionary = {}
	for key: Variant in base_gain.keys():
		var per := float(base_gain[key]) * level_mult
		total_gain[str(key)] = per * float(use)
	_gm.call("apply_cooking_gain", total_gain)

	# 體型經驗：同樣 × 份數。
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	var shape_gain := recipe_base_shape_exp * level_mult * float(use)
	if slime != null and slime.has_method("add_shape_exp"):
		slime.call("add_shape_exp", shape_gain, recipe_id)

	_gm.call("mark_dirty")
	var report := {
		"ok": true,
		"recipe_id": recipe_id,
		"count": use,
		"gain": total_gain,
		"shape_exp": shape_gain,
		"stock_left": get_dish_amount(recipe_id),
	}
	slime_fed.emit(report)
	return report


## 一鍵餵全部：把所有庫存（扣掉突破保留）餵掉，回傳彙總。
func feed_all() -> Dictionary:
	var total_gain: Dictionary = {}
	var total_count := 0
	var total_shape := 0.0
	## 特寫用的代表色：取第一道有顏色的料理，沒有就退回料理金。
	var color := "#ffb86b"
	for recipe_id: Variant in get_dish_stock().keys():
		var rid := str(recipe_id)
		var n := get_feedable_amount(rid)
		if n <= 0:
			continue
		var r := feed_slime(rid, n)
		if not bool(r.get("ok", false)):
			continue
		if color == "#ffb86b":
			var hex := str(get_recipe(rid).get("color", ""))
			if not hex.is_empty():
				color = hex
		total_count += int(r.get("count", 0))
		total_shape += float(r.get("shape_exp", 0.0))
		var g: Dictionary = r.get("gain", {}) as Dictionary
		for key: Variant in g.keys():
			total_gain[str(key)] = float(total_gain.get(str(key), 0.0)) + float(g[key])
	if total_count <= 0:
		return {"ok": false, "reason": "沒有可餵的料理"}
	var report := {
		"ok": true,
		"count": total_count,
		"gain": total_gain,
		"shape_exp": total_shape,
		# 一鍵餵食沒有單一 recipe_id，UI 靠這個旗標改播「一次吞入」特寫。
		"all": true,
		"color": str(color),
	}
	slime_fed.emit(report)
	return report


# ============================================================================
# 排名 / 後追資料
# ============================================================================

## 任務 5-2：後追的排名與榜單資料一律由賽季榜提供。
##   賽季前 catchup_gate_days 天（預設 3）暫停後追，直接把 rank 壓回門檻內。
##   SeasonSystem 缺席時退回本系統自己的估算值（舊行為）。
func _catchup_context() -> Dictionary:
	var season := get_node_or_null("/root/SeasonSystem")
	if season == null or not season.has_method("get_catchup_snapshot"):
		return {"rank": player_rank, "top10": top10_avg_stats, "rank50": rank50_stats}
	var snap: Dictionary = season.call("get_catchup_snapshot") as Dictionary
	if snap.is_empty():
		return {"rank": 1, "top10": {}, "rank50": {}}
	var top10: Dictionary = {}
	var r50: Dictionary = {}
	var t: Variant = snap.get("top10_avg_stats", null)
	if typeof(t) == TYPE_DICTIONARY:
		top10 = (t as Dictionary).duplicate(true)
	var r: Variant = snap.get("rank50_stats", null)
	if typeof(r) == TYPE_DICTIONARY:
		r50 = (r as Dictionary).duplicate(true)
	var rank_now := player_rank
	if season.has_method("player_rank"):
		rank_now = maxi(1, int(season.call("player_rank")))
	return {"rank": rank_now, "top10": top10, "rank50": r50}

## 由排行榜或其他系統推入最新排名與榜單資料。
## 呼叫後會自動關閉戰力估算，以外部資料為準。
func update_rank_data(new_rank: int, top10: Dictionary, rank50: Dictionary) -> void:
	rank_auto = false
	player_rank = maxi(1, new_rank)
	if not top10.is_empty():
		top10_avg_stats = top10.duplicate(true)
	if not rank50.is_empty():
		rank50_stats = rank50.duplicate(true)
	rank_updated.emit(player_rank)
	_gm.call("mark_dirty")


# ============================================================================
# 後追爐火（任務 6-4）
# ============================================================================

## 配方在「目前解鎖清單」裡的相對階級：
##   0 = 當前解鎖最高階（解鎖關卡最深的配方）
##   1 = 次一階
##   2+ = 其餘低階
## 用 unlock_stage 排序而不是 tier 字串，因為快速料理沒有 tier 欄位。
func get_recipe_tier_rank(recipe_id: String) -> int:
	if unlocked_recipes.is_empty():
		return 2
	var order: Array[String] = []
	for raw: Variant in unlocked_recipes:
		var rid := str(raw)
		if recipes.has(rid):
			order.append(rid)
	if order.is_empty():
		return 2
	var pairs: Array = []
	for rid in order:
		pairs.append({"id": rid, "stage": int(_number(recipes[rid], "unlock_stage", 0.0))})
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["stage"]) == int(b["stage"]):
			return str(a["id"]) < str(b["id"])
		return int(a["stage"]) > int(b["stage"])
	)
	order.clear()
	for row: Dictionary in pairs:
		order.append(str(row["id"]))
	var idx := order.find(recipe_id)
	if idx < 0:
		return 2
	return mini(idx, 2)


func get_recipe_unlock_stage(recipe_id: String) -> int:
	var recipe: Dictionary = get_recipe(recipe_id)
	if recipe.is_empty():
		return -1
	return int(_number(recipe, "unlock_stage", 0.0))


## 後追爐火：把 GameManager 算好的後追加成，依配方階級打折並扣爐火。
##   - 沒有 SeasonSystem（舊測試）→ 原樣回傳，行為與以前相同
##   - 後追未開啟 / 名次在門檻內 → 原樣回傳
##   - 爐火不足 → 不給加成（不是給一半，避免零碎數字）
## 回傳 {gain, applied, discount, cost, tier_rank}
func _apply_furnace_catchup(
	recipe_id: String, base_gain: Dictionary, final_gain: Dictionary, commit: bool = true
) -> Dictionary:
	var out := {
		"gain": final_gain,
		"applied": false,
		"discount": 1.0,
		"cost": 0.0,
		"tier_rank": get_recipe_tier_rank(recipe_id),
	}
	var season := get_node_or_null("/root/SeasonSystem")
	if season == null or not season.has_method("consume_furnace"):
		return out
	if not bool(season.call("is_catchup_active")):
		return out
	# 沒有任何屬性加成 → 不必碰爐火。
	if not _gain_differs_for_stats(base_gain, final_gain):
		return out

	var tier_rank := int(out["tier_rank"])
	var discount := float(season.call("tier_discount", tier_rank))
	var per_cook: Variant = season.get("furnace_cost_per_cook")
	var cost := float(per_cook) if per_cook != null else 1.0
	cost *= discount
	if cost > 0.0:
		var available := float(season.call("get_furnace_available"))
		if available + 0.0001 < cost:
			# 爐火不足：退回只拿基礎值（後追不生效，也不給半套）。
			out["gain"] = base_gain.duplicate(true)
			return out
		if commit:
			season.call("consume_furnace", cost)

	# 加成部分 × 折扣；基礎部分不動。
	var adjusted: Dictionary = final_gain.duplicate(true)
	for raw_key: Variant in final_gain.keys():
		var key := str(raw_key)
		var before := _number(base_gain, key, 0.0)
		var after := _number(final_gain, key, 0.0)
		var bonus := after - before
		if bonus <= 0.0:
			continue
		adjusted[key] = before + bonus * discount

	out["gain"] = adjusted
	out["applied"] = true
	out["discount"] = discount
	out["cost"] = cost
	return out


## 只比對「基礎屬性」的差異：資源類 key（金幣…）不算後追。
func _gain_differs_for_stats(a: Dictionary, b: Dictionary) -> bool:
	for raw_key: Variant in b.keys():
		var key := str(raw_key)
		if not _gm.get("base_stats").has(key):
			continue
		if absf(_number(b, key, 0.0) - _number(a, key, 0.0)) > 0.0001:
			return true
	return false


## 供 UI 預覽「這次收成會拿到多少」，不實際扣除或套用。
func preview_gain(recipe_id: String) -> Dictionary:
	var recipe := get_recipe(recipe_id)
	if recipe.is_empty():
		return {}

	var base_gain := _dictionary(recipe, "base_gain")
	# 預覽不做隨機抽取（大成功是收成當下才決定），只標示目前是否在黃金時間。
	var fever_on := _fever_active()
	var level_mult := get_recipe_mult(recipe_id)
	for key: Variant in base_gain.keys():
		base_gain[key] = float(base_gain[key]) * level_mult
	var ctx := _catchup_context()
	var final_gain: Dictionary = _gm.call(
		"calculate_cooking_gain", base_gain, int(ctx["rank"]), ctx["top10"], ctx["rank50"]
	) as Dictionary

	# 預覽也要算周預算，否則玩家看到的數字和實際收成不一樣。
	final_gain = _clamp_by_weekly_budget(base_gain, final_gain, false)
	# 爐火折扣同樣要預覽（commit=false 不扣，否則看一眼就燒爐火）。
	var furnace := _apply_furnace_catchup(recipe_id, base_gain, final_gain, false)
	final_gain = furnace["gain"] as Dictionary

	return {
		"base_gain": base_gain,
		"final_gain": final_gain,
		"furnace": furnace,
		"catchup_applied": _gain_differs(base_gain, final_gain),
		"recipe_level": get_recipe_level(recipe_id),
		"recipe_mult": level_mult,
		"fever": fever_on,
	}


# ============================================================================
# 內部工具
# ============================================================================

func _now() -> float:
	# 一律走 GameManager 的 now_unix()：開發時的時間加速才會全系統一致。
	# GameManager 缺席（單獨測某系統）時退回系統時間。
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return Time.get_unix_time_from_system()


## 黃金時間狀態（測試專案沒有 FeverSystem 時一律 false）。
func _fever_active() -> bool:
	var fever := get_node_or_null("/root/FeverSystem")
	return fever != null and bool(fever.call("is_active", "cooking"))


func _charge_fever() -> void:
	var fever := get_node_or_null("/root/FeverSystem")
	if fever != null:
		fever.call("add_charge", "cooking", 1)


## 觸發瞬間：所有製作中的欄位剩餘時間減半（不是歸零，仍要看得到進度在跑）。
func _on_fever_triggered(domain: String, _duration: float = 0.0) -> void:
	if domain != "cooking":
		return
	var now := _now()
	var changed := false
	for i in range(slots.size()):
		var slot: Dictionary = slots[i]
		if str(slot.get("recipe_id", "")).is_empty():
			continue
		var finish_at := float(slot.get("finish_at", 0.0))
		if finish_at <= now:
			continue
		slot["finish_at"] = now + (finish_at - now) * 0.5
		changed = true
	if changed:
		_gm.call("mark_dirty")


# ============================================================================
# 自動料理（廚房）
# ============================================================================

func get_kitchen_interval() -> float:
	var interval := kitchen_base_interval * pow(kitchen_interval_decay, float(maxi(0, kitchen_level - 1)))
	return maxf(kitchen_min_interval, interval)


func get_kitchen_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(kitchen_cost_growth, float(maxi(0, kitchen_level - 1)))
	for key: Variant in kitchen_base_cost.keys():
		cost[str(key)] = int(round(_number(kitchen_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_kitchen() -> Dictionary:
	if kitchen_level >= kitchen_max_level:
		return {"ok": false, "reason": "廚房已滿級"}
	var cost := get_kitchen_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_kitchen() -> Dictionary:
	var check := can_upgrade_kitchen()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}
	kitchen_level += 1
	_gm.call("mark_dirty")
	kitchen_changed.emit(kitchen_level, get_kitchen_interval())
	return {"ok": true, "level": kitchen_level}


## 自動料理目前會煮哪一道：偏好順序中第一個「已解鎖」的配方。
func get_auto_recipe() -> Dictionary:
	for recipe_id: String in auto_preferred_order:
		if unlocked_recipes.has(recipe_id) and recipes.has(recipe_id):
			return get_recipe(recipe_id)
	# 偏好清單失效時退回「最後解鎖」的一道。
	if not unlocked_recipes.is_empty():
		return get_recipe(unlocked_recipes[unlocked_recipes.size() - 1])
	return {}


## 自動作業分級倍率（免費 1.0／特權 6.0）。
func _auto_privilege_mult() -> float:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return 1.0
	return float(priv.call("auto_speed_multiplier"))


## 每小時產出：以「自動煮幾輪」換算獎勵資源（只算 bonus_rewards，屬性要靠玩家手動收成）。
func get_auto_rate_per_hour() -> Dictionary:
	if not auto_enabled:
		return {}
	var recipe := get_auto_recipe()
	if recipe.is_empty():
		return {}
	var interval := maxf(1.0, get_kitchen_interval())
	# 特權把「自動煮一輪」的間隔縮短，換算成每小時輪數。
	interval /= _auto_privilege_mult()
	var batches := 3600.0 / interval
	var out: Dictionary = {}
	var rewards: Dictionary = _dictionary(recipe, "bonus_rewards")
	for key: Variant in rewards.keys():
		var amount := int(floor(float(int(rewards[key])) * batches))
		if amount > 0:
			out[str(key)] = amount
	return out


func get_auto_pending() -> Dictionary:
	var rate := get_auto_rate_per_hour()
	if rate.is_empty():
		return {}
	var seconds := maxf(0.0, _now() - auto_last_ts)
	seconds = minf(seconds, auto_cap_hours * 3600.0)
	var hours := seconds / 3600.0
	var out: Dictionary = {}
	for key: Variant in rate.keys():
		var amount := int(floor(float(rate[key]) * hours))
		if amount > 0:
			out[str(key)] = amount
	return out


func collect_auto() -> Dictionary:
	var pending := get_auto_pending()
	if pending.is_empty():
		return {"ok": false, "reason": "廚房還沒有自動料理的成果"}
	if _gm != null:
		for key: Variant in pending.keys():
			_gm.call("add_resource_from", "cooking", str(key), int(pending[key]))
	auto_last_ts = _now()
	_gm.call("mark_dirty")
	auto_progress_changed.emit({}, get_auto_rate_per_hour())
	return {"ok": true, "gained": pending}


## 統一離線介面：廚房自動料理的資源獎勵（不含屬性成長）。
func process_offline_time(elapsed_seconds: float) -> Dictionary:
	if not auto_enabled or elapsed_seconds <= 0.0:
		return {}
	# 自動作業分級：離線套用與否由 privilege 決定（免費版預設仍給基礎產出）。
	if not _offline_auto_allowed():
		return {}
	var rate := get_auto_rate_per_hour()
	if rate.is_empty():
		return {}
	var hours := minf(elapsed_seconds / 3600.0, auto_cap_hours)
	var out: Dictionary = {}
	for key: Variant in rate.keys():
		var amount := int(floor(float(rate[key]) * hours))
		if amount > 0:
			out[str(key)] = amount
	return out


## 這一層特權能不能離線套用自動產出（沒有特權系統時視為可以）。
func _offline_auto_allowed() -> bool:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return true
	return bool(priv.call("supports_offline_auto"))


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


## Dictionary 的 == 在 Godot 中不可靠（逐值比較易誤判），改為逐屬性比對。
func _gain_differs(base_gain: Dictionary, final_gain: Dictionary) -> bool:
	for key: Variant in final_gain.keys():
		var before := _number(base_gain, key, 0.0)
		var after := _number(final_gain, key, 0.0)
		if not is_equal_approx(before, after):
			return true
	return false


func _dictionary(source: Dictionary, key: Variant) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return value as Dictionary


## 與 _dictionary 相同但吃 String key（給自動料理設定用）。
func _number_dict(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return value as Dictionary


# ============================================================================
# 三格神秘研究、暗黑料理餵食、圖鑑食補鍋與稀有素材貼補
# ============================================================================

var research_fail_streak: int = 0
var research_repeat_warn_date: String = ""
var dark_dish_eaten_count: int = 0
var essence_stew_used_total: int = 0
var essence_trade_date: String = ""
var essence_trade_count_today: int = 0

const RESEARCH_PITY_MAX: int = 5
const ESSENCE_STEW_TOTAL_CAP: int = 1000
const ESSENCE_TRADE_DAILY_CAP: int = 3
const ESSENCE_TRADE_COST: int = 5

## 研究筆記：持久化於 CookingSystem 存檔資料中的線索與筆記狀態。
var mystery_notes: Dictionary = {
	"unlocked_hidden_recipes": [],
	"loss_streak_clues": [],
	"last_direction_hint": "",
	"has_unread_note": false,
}
var _consecutive_losses: int = 0


## 戰鬥結果累計連敗：每滿 5 連敗記下一張線索紙條，不會被飄字洗掉。
func record_battle_outcome(won: bool) -> void:
	if won:
		_consecutive_losses = 0
		return
	_consecutive_losses += 1
	if _consecutive_losses % 5 == 0:
		var clue_text := "第 %d 連敗線索：試著混合不同產區或稀有素材激發共鳴。" % _consecutive_losses
		var clues: Array = mystery_notes.get("loss_streak_clues", [])
		clues.append(clue_text)
		mystery_notes["loss_streak_clues"] = clues
		mystery_notes["has_unread_note"] = true
		_gm.call("mark_dirty")


## 記錄最近一次研發方向提示，並標記筆記有未讀。
# 記錄已解鎖的隱藏食譜並同步至筆記（自動去重）
func record_unlocked_hidden_recipe(recipe_key: String) -> void:
	var cleaned := recipe_key.strip_edges()
	if cleaned.is_empty():
		return
	var unlocked: Array = mystery_notes.get("unlocked_hidden_recipes", [])
	if not unlocked.has(cleaned):
		unlocked.append(cleaned)
		mystery_notes["unlocked_hidden_recipes"] = unlocked
		mystery_notes["has_unread_note"] = true
		if _gm != null:
			_gm.call("mark_dirty")


## 記錄最近一次研發方向提示，並標記筆記有未讀。
func record_research_hint(hint: String) -> void:
	mystery_notes["last_direction_hint"] = hint
	mystery_notes["has_unread_note"] = true
	_gm.call("mark_dirty")


## 取得筆記資料（給便條紙彈窗讀取用；已解鎖清單即時由 recipes 推導）。
func get_mystery_notes() -> Dictionary:
	var unlocked_names: Array[String] = []
	var noted: Array = mystery_notes.get("unlocked_hidden_recipes", []) as Array
	for item: Variant in noted:
		var nm := str(item)
		if not nm.is_empty() and not unlocked_names.has(nm):
			unlocked_names.append(nm)
	# 筆記清單可能缺漏（舊存檔或直接改檔），用實際解鎖狀態補齊並去重。
	for rid: String in get_unlocked_hidden_recipes():
		var r: Dictionary = recipes.get(rid, {}) as Dictionary
		var live_name := str(r.get("name", rid))
		if not unlocked_names.has(live_name):
			unlocked_names.append(live_name)
	return {
		"unlocked_hidden_recipes": unlocked_names,
		"loss_streak_clues": (mystery_notes.get("loss_streak_clues", []) as Array).duplicate(),
		"last_direction_hint": str(mystery_notes.get("last_direction_hint", "")),
		"has_unread_note": bool(mystery_notes.get("has_unread_note", false)),
	}


## 已讀：清掉紅點。
func mark_mystery_notes_read() -> void:
	if not bool(mystery_notes.get("has_unread_note", false)):
		return
	mystery_notes["has_unread_note"] = false
	_gm.call("mark_dirty")


func get_unlocked_hidden_recipes() -> Array[String]:
	var out: Array[String] = []
	for rid: String in unlocked_recipes:
		var r: Dictionary = recipes.get(rid, {}) as Dictionary
		if bool(r.get("hidden", false)) and not bool(r.get("is_dark", false)):
			out.append(rid)
	return out


func get_total_hidden_recipe_count() -> int:
	var n := 0
	for rid: String in recipe_order:
		var r: Dictionary = recipes.get(rid, {}) as Dictionary
		if bool(r.get("hidden", false)) and not bool(r.get("is_dark", false)):
			n += 1
	return n


func is_all_hidden_unlocked() -> bool:
	var total := get_total_hidden_recipe_count()
	return total > 0 and get_unlocked_hidden_recipes().size() >= total


func should_warn_repeat_research() -> bool:
	var today := Time.get_date_string_from_system()
	return research_repeat_warn_date != today


func mark_repeat_research_warned() -> void:
	research_repeat_warn_date = Time.get_date_string_from_system()
	if _gm != null:
		_gm.call("mark_dirty")


## 匹配三格材料組合（忽略順序）：命中回傳 recipe_id，否則回傳 ""
func match_mystery_combo(items: Array[String]) -> String:
	var sorted_in := items.duplicate()
	sorted_in.sort()
	for rid: String in recipe_order:
		var r: Dictionary = recipes.get(rid, {}) as Dictionary
		if not bool(r.get("hidden", false)) or bool(r.get("is_dark", false)):
			continue
		var raw_combo: Variant = r.get("research_combo", [])
		if typeof(raw_combo) != TYPE_ARRAY or (raw_combo as Array).size() != sorted_in.size():
			continue
		var target: Array[String] = []
		for x: Variant in (raw_combo as Array):
			target.append(str(x))
		target.sort()
		if target == sorted_in:
			return rid
	return ""


## 執行三格神秘研究（inputs 為 {item_id: amount}，總共 3 格投入）
func research_mystery(slot_items: Array[String], amounts: Dictionary) -> Dictionary:
	if _gm == null or slot_items.size() != 3:
		return {"ok": false, "reason": "請放入 3 格研究食材"}
	if not bool(_gm.call("has_resources", amounts)):
		return {"ok": false, "reason": "投入素材不足"}

	var matched_id := match_mystery_combo(slot_items)
	# 若已解鎖過此隱藏配方，直接按常規配方開始烹飪
	if not matched_id.is_empty() and unlocked_recipes.has(matched_id):
		return start_cooking(matched_id, -1)

	for k: Variant in amounts.keys():
		var amt := int(amounts[k])
		if amt > 0:
			_gm.call("spend_resource", str(k), amt)

	if not matched_id.is_empty():
		unlock_recipe(matched_id)
		# 命中即記錄（unlock_recipe 內也會補一次，這裡保證筆記一定同步）。
		var hit_def: Dictionary = recipes.get(matched_id, {}) as Dictionary
		record_unlocked_hidden_recipe(str(hit_def.get("name", matched_id)))
		dish_stock[matched_id] = int(dish_stock.get(matched_id, 0)) + 1
		research_fail_streak = 0
		_gm.call("mark_dirty")
		return {"ok": true, "discovered": true, "recipe_id": matched_id}

	# 全為基礎產區素材（農作／魚／礦／肉／皮革）且未命中：改抽對應基礎料理，
	# 額外再吃 0.5 倍素材（合計 1.5 倍），且不加熟練度。
	var category_counts: Dictionary = {}
	var is_all_basic := true
	for item: String in slot_items:
		var cat := _basic_category_of(item)
		if cat.is_empty():
			is_all_basic = false
			break
		category_counts[cat] = int(category_counts.get(cat, 0)) + 1
	if is_all_basic:
		var top_cat := "crops"
		var top_count := -1
		for cat_key: Variant in category_counts.keys():
			if int(category_counts[cat_key]) > top_count:
				top_count = int(category_counts[cat_key])
				top_cat = str(cat_key)
		var picked_dish := _pick_basic_dish_by_category(top_cat)
		# 已先付 1 倍，這裡補扣剩下的 0.5 倍（不足就扣到 0，不擋流程）。
		for extra_key: Variant in amounts.keys():
			var ekey := str(extra_key)
			var half := int(ceil(float(int(amounts[extra_key])) * 0.5))
			if half > 0:
				_gm.call("spend_resource", ekey, half)
		if not picked_dish.is_empty():
			dish_stock[picked_dish] = int(dish_stock.get(picked_dish, 0)) + 1
		research_fail_streak = 0
		_gm.call("mark_dirty")
		return {
			"ok": true, "discovered": false, "basic_draw": true,
			"recipe_id": picked_dish, "category": top_cat,
			"notice": "基礎素材抽獎獲得【%s】×1" % _dish_display_name(picked_dish),
		}

	# 未命中：退還 90% 稀有素材/變異精華（最低保底 1 個，第 5 次連敗全額退還）
	research_fail_streak += 1
	var pity_triggered := research_fail_streak >= RESEARCH_PITY_MAX
	var refunded: Dictionary = {}
	var basic_keys := ["crops", "fish", "ore", "meat", "leather", "gold"]
	for k: Variant in amounts.keys():
		var key := str(k)
		var amt := int(amounts[k])
		if amt <= 0 or basic_keys.has(key):
			continue
		var ret := amt if pity_triggered else maxi(1, int(floor(float(amt) * 0.9)))
		_gm.call("add_resource_from", "cooking_refund", key, ret)
		refunded[key] = ret

	dish_stock["recipe_dark_dish"] = int(dish_stock.get("recipe_dark_dish", 0)) + 1
	var clue_text := ""
	if pity_triggered:
		research_fail_streak = 0
		for rid: String in recipe_order:
			var r: Dictionary = recipes.get(rid, {}) as Dictionary
			if bool(r.get("hidden", false)) and not bool(r.get("is_dark", false)) and not unlocked_recipes.has(rid):
				var combo: Array = r.get("research_combo", []) as Array
				if not combo.is_empty():
					clue_text = "史萊姆在鍋底翻到紙條：【%s】需要放入 %s！" % [str(r.get("name", rid)), str(combo[0])]
				break
		if clue_text.is_empty():
			clue_text = "史萊姆幫你撿回了全部稀有素材（100% 退還）！"

	# 方向提示寫進研究筆記，之後可從便條紙回看。
	var hint_text := "上次投入：%s" % "、".join(slot_items)
	record_research_hint(hint_text)

	_gm.call("mark_dirty")
	return {
		"ok": true, "discovered": false, "dark_dish": true,
		"refunded": refunded, "streak": research_fail_streak, "clue": clue_text
	}


## 基礎產區分類：把資源 domain 收斂成 農作／魚／礦／肉／皮革；非基礎素材回傳空字串。
const BASIC_CATEGORY_BY_DOMAIN: Dictionary = {
	"homestead": "crops",
	"fishing": "fish",
	"mining": "ore",
}


func _basic_category_of(item_id: String) -> String:
	if item_id.is_empty():
		return ""
	if item_id == "meat" or item_id == "leather":
		return item_id
	var db := get_node_or_null("/root/ResourceDB")
	if db == null:
		return ""
	return str(BASIC_CATEGORY_BY_DOMAIN.get(str(db.call("domain_of", item_id)), ""))


## 依分類挑一道只用該產區素材的基礎料理（優先已解鎖，其次 JSON 宣告順序最前者）。
func _pick_basic_dish_by_category(category: String) -> String:
	var fallback_id := ""
	var locked_pick := ""
	for rid: String in recipe_order:
		var r: Dictionary = recipes.get(rid, {}) as Dictionary
		if bool(r.get("hidden", false)) or bool(r.get("is_dark", false)):
			continue
		var cost: Dictionary = r.get("cost", {}) as Dictionary
		if cost.is_empty():
			continue
		var only_category := true
		for key: Variant in cost.keys():
			if _basic_category_of(str(key)) != category:
				only_category = false
				break
		if not only_category:
			continue
		if fallback_id.is_empty():
			fallback_id = rid
		if unlocked_recipes.has(rid):
			return rid
		if locked_pick.is_empty():
			locked_pick = rid
	if not fallback_id.is_empty():
		return fallback_id
	return locked_pick


func _dish_display_name(rid: String) -> String:
	if rid.is_empty():
		return "基礎料理"
	var r: Dictionary = recipes.get(rid, {}) as Dictionary
	return str(r.get("name", rid))


## 餵食暗黑料理：方案 A 雙段遞減永久屬性（1~30 次 +3，31~100 次 +1，100 次後給金幣）
## 註：base_stats 只認 max_hp / attack / attack_speed / crit_rate，"defense" 不在其中，
##     因此每次隨機挑一項，並按該屬性的量級縮放（+3 → HP 60 / 攻擊 3 / 攻速 0.03）。
func feed_dark_dish(count: int = 1) -> Dictionary:
	var have := get_dish_amount("recipe_dark_dish")
	if have <= 0 or count <= 0:
		return {"ok": false, "reason": "沒有暗黑料理"}
	var use := mini(count, have)
	dish_stock["recipe_dark_dish"] = have - use
	if int(dish_stock["recipe_dark_dish"]) <= 0:
		dish_stock.erase("recipe_dark_dish")

	var gain: Dictionary = {}
	var stat_keys := ["max_hp", "attack", "attack_speed"]
	for _i in range(use):
		dark_dish_eaten_count += 1
		var bonus := 3 if dark_dish_eaten_count <= 30 else (1 if dark_dish_eaten_count <= 100 else 0)
		if bonus > 0:
			var pick: String = stat_keys[_rng.randi() % stat_keys.size()]
			var add := float(bonus) * (20.0 if pick == "max_hp" else (1.0 if pick == "attack" else 0.01))
			gain[pick] = float(gain.get(pick, 0.0)) + add
		elif _gm != null:
			_gm.call("add_resource_from", "dark_dish", "gold", 50)

	if not gain.is_empty() and _gm != null:
		_gm.call("apply_cooking_gain", gain)
	_gm.call("mark_dirty")
	var report := {"ok": true, "recipe_id": "recipe_dark_dish", "count": use, "gain": gain, "dark_reaction": true, "total_eaten": dark_dish_eaten_count}
	slime_fed.emit(report)
	return report


## 圖鑑驅動・變異食補鍋參數：{ max_essence, efficiency, time_mult, remaining_cap }
func get_essence_stew_profile() -> Dictionary:
	var k := get_unlocked_hidden_recipes().size()
	var max_e := 2
	var eff := 1.0
	var t_mult := 1.0
	if is_all_hidden_unlocked():
		max_e = 20; eff = 1.6; t_mult = 0.5
	elif k >= 6:
		max_e = 10; eff = 1.4; t_mult = 0.7
	elif k >= 3:
		max_e = 5; eff = 1.2; t_mult = 0.85
	return {
		"unlocked_count": k,
		"max_essence": max_e,
		"efficiency": eff,
		"time_mult": t_mult,
		"remaining_cap": maxi(0, ESSENCE_STEW_TOTAL_CAP - essence_stew_used_total),
	}


## 一鍵製作圖鑑食補鍋（預設保留至少 3 顆變異精華給研究用，除非已全解鎖）
func cook_essence_stew(use_essence: int) -> Dictionary:
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var prof := get_essence_stew_profile()
	var inv := _gm.get("inventory") as Dictionary
	var owned := int(inv.get("mutation_essence", 0))
	var reserve := 0 if is_all_hidden_unlocked() else 3
	var avail := maxi(0, owned - reserve)
	var cap_left := int(prof["remaining_cap"])
	var spend := mini(use_essence, mini(int(prof["max_essence"]), mini(avail, cap_left)))
	if spend <= 0:
		return {"ok": false, "reason": "可用變異精華不足（未全解鎖前預設保留 3 顆研究用）"}
	if not bool(_gm.call("spend_resource", "mutation_essence", spend)):
		return {"ok": false, "reason": "變異精華不足"}

	essence_stew_used_total += spend
	var total_pts := int(ceil(float(spend) * 2.0 * float(prof["efficiency"])))
	var gain := {"max_hp": float(total_pts * 5), "attack": float(total_pts)}
	_gm.call("apply_cooking_gain", gain)
	_gm.call("mark_dirty")
	return {"ok": true, "spent": spend, "gain": gain, "remaining_cap": maxi(0, ESSENCE_STEW_TOTAL_CAP - essence_stew_used_total)}


## 全圖鑑解鎖後：每日限 3 次以 5 變異精華兌換 1 個指定稀有素材
func trade_essence_for_rare(target_item_id: String) -> Dictionary:
	if not is_all_hidden_unlocked():
		return {"ok": false, "reason": "需先 100% 解鎖隱藏食譜圖鑑"}
	var today := Time.get_date_string_from_system()
	if essence_trade_date != today:
		essence_trade_date = today
		essence_trade_count_today = 0
	if essence_trade_count_today >= ESSENCE_TRADE_DAILY_CAP:
		return {"ok": false, "reason": "今日兌換次數已達上限（3/3）"}
	if _gm == null or not bool(_gm.call("spend_resource", "mutation_essence", ESSENCE_TRADE_COST)):
		return {"ok": false, "reason": "變異精華不足（需 5 顆）"}
	essence_trade_count_today += 1
	_gm.call("add_resource_from", "essence_trade", target_item_id, 1)
	_gm.call("mark_dirty")
	return {"ok": true, "item_id": target_item_id, "remaining_today": ESSENCE_TRADE_DAILY_CAP - essence_trade_count_today}
