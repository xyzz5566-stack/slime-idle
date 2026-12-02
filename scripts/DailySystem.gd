extends Node

## ============================================================================
## DailySystem.gd — 每日任務
## 建議 Autoload 名稱：DailySystem（排在 GameManager 之後即可）
##
## 為什麼需要：掛機遊戲最怕「上線 2 分鐘就沒事做」。離線獎勵領完、掃蕩按完，
## 玩家就下線了。每日任務給的是「今天為什麼要再打開一次」。
##
## 設計取捨：
##   1. 只發愛心幣。金幣已經由戰鬥／市集控制，再從任務發金幣會直接破壞經濟。
##   2. 進度只增不減，重置靠「日期字串變了」判斷，不寫計時器。
##   3. 系統自己訂閱各子系統的訊號（挖礦／釣魚／戰鬥／烹飪），
##      不叫那些系統反過來知道每日任務存在——單向依賴才不會糾纏。
##   4. 日期用 GameManager.now_unix()，開發時鐘（dev clock）才能快轉測試。
##
## 存檔區塊：daily = { date, progress: {quest_id: int}, milestones: [id], login_streak, login_date }
## 舊存檔的 claimed / all_clear_claimed 會被忽略（任務不再需要逐項領取）。
## ============================================================================

signal daily_changed()
signal quest_completed(quest_id: String, title: String)
signal quest_claimed(quest_id: String, reward: Dictionary)
signal login_reward(reward: Dictionary, streak_days: int)

const CONFIG_PATH: String = "res://data/daily.json"
const SAVE_SECTION_ID: String = "daily"

## 冒號後接的 event 名稱。
const EVENT_DIG: String = "dig"
const EVENT_FISH: String = "fish"
const EVENT_BATTLE: String = "battle"
const EVENT_COOK: String = "cook"

var quests: Array[Dictionary] = []
## 材料寶箱可以選的材料（只放可量產的一般材料）。
var box_choices: Array[Dictionary] = []
var box_amount: int = 12
## 分數里程碑（20/40/60 給寶箱、100 給愛心幣）。
var milestones: Array[Dictionary] = []
## 已領取的里程碑 id。
var milestone_claimed: Dictionary = {}

## 每日登入禮（見 data/daily.json 的 login 區塊）。
var login_base: Dictionary = {}
var login_streak_bonus: int = 1
var login_streak_cap: int = 7
## 連續登入天數，以及最後一次發登入禮的日期字串。
var login_streak: int = 0
var login_claimed_date: String = ""
## 連續登入週期獎勵（第 30 天）。
var login_cycle_days: int = 30
var login_cycle_bonus: Dictionary = {}

## 月卡：用愛心幣買 30 天，期間內每日愛心幣獎勵加倍。
var card_price: int = 200
var card_duration_days: int = 30
var card_multiplier: float = 2.5
var card_daily_heart: int = 4
## 新台幣售價（0 = 未定價）。遊戲內仍可用愛心幣買，這個數字是給商店頁顯示的。
var card_price_twd: int = 0
## 月卡到期時間（unix 秒）。0 = 沒買過。
var card_expires_ts: float = 0.0

## 今天（本地日期字串）。跨日時整份進度清空。
var today: String = ""
var progress: Dictionary = {}   ## quest_id -> int


var _gm: Node = null
var _initialized: bool = false


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	if _gm == null:
		push_error("DailySystem: 找不到 GameManager，每日任務停用。")
		return

	_load_config()
	_gm.game_loaded.connect(_on_game_loaded)
	_gm.game_saving.connect(_on_game_saving)
	_connect_sources()

	_initialized = true
	if _gm.has_method("is_game_ready") and bool(_gm.call("is_game_ready")):
		_restore_from_save()


# ============================================================================
# 資料載入
# ============================================================================

func _load_config() -> void:
	if _gm == null:
		return
	var config: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	quests.clear()

	var list: Variant = config.get("quests", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var q: Dictionary = item as Dictionary
			var id := str(q.get("id", ""))
			if id.is_empty():
				continue
			quests.append({
				"id": id,
				"title": str(q.get("title", id)),
				"desc": str(q.get("desc", "")),
				"event": str(q.get("event", "")),
				"target": maxi(1, int(q.get("target", 1))),
				"points": maxi(0, int(q.get("points", 0))),
			})

	# 材料寶箱：玩家自選一種材料。
	box_choices.clear()
	var boxes: Variant = config.get("material_boxes", {})
	if typeof(boxes) == TYPE_DICTIONARY:
		var mb: Dictionary = boxes as Dictionary
		box_amount = maxi(1, int(mb.get("amount_per_box", box_amount)))
		var raw_choices: Variant = mb.get("choices", [])
		if typeof(raw_choices) == TYPE_ARRAY:
			for item: Variant in (raw_choices as Array):
				if typeof(item) != TYPE_DICTIONARY:
					continue
				var choice: Dictionary = item as Dictionary
				var cid := str(choice.get("id", ""))
				if cid.is_empty():
					continue
				box_choices.append({"id": cid, "name": str(choice.get("name", cid))})

	# 里程碑
	milestones.clear()
	var raw_ms: Variant = config.get("milestones", [])
	if typeof(raw_ms) == TYPE_ARRAY:
		for item: Variant in (raw_ms as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var ms: Dictionary = item as Dictionary
			var mid := str(ms.get("id", ""))
			if mid.is_empty():
				continue
			var reward: Dictionary = {}
			var raw_reward: Variant = ms.get("reward", {})
			if typeof(raw_reward) == TYPE_DICTIONARY:
				for key: Variant in (raw_reward as Dictionary).keys():
					reward[str(key)] = int((raw_reward as Dictionary)[key])
			milestones.append({
				"id": mid,
				"at": maxi(1, int(ms.get("at", 1))),
				"kind": str(ms.get("kind", "reward")),
				"title": str(ms.get("title", mid)),
				"desc": str(ms.get("desc", "")),
				"reward": reward,
				# 20/40/60 分給 1/2/3 箱，所以每個里程碑要各自記箱數。
				"boxes": maxi(1, int(ms.get("boxes", 1))),
			})
	milestones.sort_custom(func(a, b): return int(a["at"]) < int(b["at"]))

	var login: Variant = config.get("login", {})
	login_base = {}
	if typeof(login) == TYPE_DICTIONARY:
		var l: Dictionary = login as Dictionary
		var base: Variant = l.get("base", {})
		if typeof(base) == TYPE_DICTIONARY:
			for key: Variant in (base as Dictionary).keys():
				login_base[str(key)] = int((base as Dictionary)[key])
		login_streak_bonus = maxi(0, int(l.get("streak_bonus_per_day", login_streak_bonus)))
		login_streak_cap = maxi(1, int(l.get("streak_cap_days", login_streak_cap)))
		login_cycle_days = maxi(2, int(l.get("cycle_days", login_cycle_days)))
		var cycle: Variant = l.get("cycle_bonus", {})
		login_cycle_bonus = {}
		if typeof(cycle) == TYPE_DICTIONARY:
			for key: Variant in (cycle as Dictionary).keys():
				login_cycle_bonus[str(key)] = int((cycle as Dictionary)[key])

	var card: Variant = config.get("monthly_card", {})
	if typeof(card) == TYPE_DICTIONARY:
		var mc: Dictionary = card as Dictionary
		card_price = maxi(1, int(mc.get("price", card_price)))
		card_duration_days = maxi(1, int(mc.get("duration_days", card_duration_days)))
		card_multiplier = maxf(1.0, float(mc.get("multiplier", card_multiplier)))
		card_daily_heart = maxi(0, int(mc.get("daily_heart_coins", card_daily_heart)))
		card_price_twd = maxi(0, int(mc.get("price_twd", card_price_twd)))


## 訂閱各子系統的訊號。用 has_signal 檢查，缺系統時安靜跳過（單頁測試常見）。
func _connect_sources() -> void:
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null and mining.has_signal("cell_dug"):
		mining.connect("cell_dug", _on_cells_dug)

	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null and fishing.has_signal("fish_shot"):
		fishing.connect("fish_shot", _on_fish_shot)

	var battle := get_node_or_null("/root/BattleSystem")
	if battle != null and battle.has_signal("battle_finished"):
		battle.connect("battle_finished", _on_battle_finished)

	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking != null and cooking.has_signal("slot_collected"):
		cooking.connect("slot_collected", _on_slot_collected)


# ============================================================================
# 事件來源
# ============================================================================

func _on_cells_dug(cells: Array) -> void:
	# 訊號帶的是「這一擊清掉的格子陣列」，所以數量就是 array 長度。
	_add_progress(EVENT_DIG, maxi(1, cells.size()))


func _on_fish_shot(_fish: Dictionary, gained: Dictionary) -> void:
	# 一次可能釣到 >1 條魚（體型加成），用魚獲量而非次數。
	var count := maxi(1, int(gained.get("fish", 1)))
	_add_progress(EVENT_FISH, count)


func _on_battle_finished(_stage_id: String, result: Dictionary) -> void:
	# 只算真的打完的場次（不論勝負），因為「出戰」本身就是任務目標。
	if bool(result.get("ok", false)):
		_add_progress(EVENT_BATTLE, 1)


func _on_slot_collected(_slot_index: int, report: Dictionary) -> void:
	if bool(report.get("ok", false)):
		_add_progress(EVENT_COOK, 1)


# ============================================================================
# 進度
# ============================================================================

## 回傳目前本地日期（YYYY-MM-DD）。
## 一律走 GameManager.now_unix()，開發時鐘快轉時任務也會跟著跨日。
func today_string() -> String:
	var stamp := 0.0
	if _gm != null and _gm.has_method("now_unix"):
		stamp = float(_gm.call("now_unix"))
	else:
		stamp = Time.get_unix_time_from_system()
	var date := Time.get_datetime_dict_from_unix_time(int(stamp))
	return "%04d-%02d-%02d" % [int(date["year"]), int(date["month"]), int(date["day"])]


## 確保進度是「今天」的。跨日就在這裡重置（不必排程）。
func _ensure_today() -> void:
	var now_day := today_string()
	if today == now_day:
		_maybe_grant_login(now_day)
		return
	today = now_day
	progress.clear()
	milestone_claimed.clear()
	for q: Dictionary in quests:
		progress[str(q["id"])] = 0
	if _gm != null:
		_gm.call("mark_dirty")
	daily_changed.emit()
	_maybe_grant_login(now_day)


# ============================================================================
# 每日登入禮
# ============================================================================

## 今天還沒發過就發。連續登入獎勵 +1/天（上限 streak_cap），斷登歸零重算。
## 走 meta 來源（愛心幣屬 meta），維持「資源只能由本產地產出」的規則。
func _maybe_grant_login(now_day: String) -> void:
	if now_day.is_empty() or login_base.is_empty():
		return
	if login_claimed_date == now_day:
		return
	# 連續判斷：昨天有登入就是連續，否則從 1 重新算。
	var yesterday := _day_offset(now_day, -1)
	if login_claimed_date == yesterday:
		login_streak = mini(login_streak_cap, login_streak + 1)
	elif login_claimed_date.is_empty():
		login_streak = 1
	else:
		login_streak = 1

	login_claimed_date = now_day

	var reward: Dictionary = login_base.duplicate(true)
	var bonus := login_streak_bonus * maxi(0, login_streak - 1)
	if bonus > 0:
		for key: Variant in reward.keys():
			if str(key) == "heart_coins":
				reward[key] = int(reward[key]) + bonus

	# 連續滿一個週期（預設 30 天）再給一筆大的，然後從第 1 天重算。
	var cycle_done := false
	if login_cycle_days > 0 and login_streak >= login_cycle_days and not login_cycle_bonus.is_empty():
		for key: Variant in login_cycle_bonus.keys():
			reward[str(key)] = int(reward.get(str(key), 0)) + int(login_cycle_bonus[key])
		login_streak = 1
		cycle_done = true

	reward = _apply_card(reward)
	# 月卡每日再加碼（不再乘倍率，否則等於 ×4）。
	if is_card_active() and card_daily_heart > 0:
		reward["heart_coins"] = int(reward.get("heart_coins", 0)) + card_daily_heart

	_grant(reward)
	if _gm != null:
		_gm.call("mark_dirty")
	login_reward.emit(reward, login_streak)
	if cycle_done:
		daily_changed.emit()


# ============================================================================
# 月卡
# ============================================================================

func is_card_active() -> bool:
	if card_expires_ts <= 0.0:
		return false
	return _now_unix() < card_expires_ts


func card_seconds_left() -> int:
	if not is_card_active():
		return 0
	return int(maxf(0.0, card_expires_ts - _now_unix()))


func get_card_state() -> Dictionary:
	return {
		"active": is_card_active(),
		"expires_ts": card_expires_ts,
		"days_left": int(ceil(float(card_seconds_left()) / 86400.0)),
		"price": card_price,
		"duration_days": card_duration_days,
		"multiplier": card_multiplier,
		"daily_heart_coins": card_daily_heart,
		"price_twd": card_price_twd,
	}


## 買月卡：重複購買只往後延，不疊倍率。
func buy_card() -> Dictionary:
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	if not bool(_gm.call("has_resources", {"heart_coins": card_price})):
		return {"ok": false, "reason": "愛心幣不足（需 %d）" % card_price}
	if not bool(_gm.call("spend_resource", "heart_coins", card_price)):
		return {"ok": false, "reason": "愛心幣不足"}

	var base := maxf(_now_unix(), card_expires_ts)
	card_expires_ts = base + float(card_duration_days) * 86400.0
	_gm.call("mark_dirty")
	daily_changed.emit()
	return {"ok": true, "expires_ts": card_expires_ts}


## 把月卡倍率套在一批愛心幣獎勵上（只影響 heart_coins）。
func _apply_card(reward: Dictionary) -> Dictionary:
	if not is_card_active() or card_multiplier <= 1.0:
		return reward
	var out := reward.duplicate(true)
	for key: Variant in out.keys():
		if str(key) == "heart_coins":
			out[key] = int(round(float(out[key]) * card_multiplier))
	return out


func _now_unix() -> float:
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return Time.get_unix_time_from_system()


## 存檔欄位可能是 int/float/字串，這裡統一轉 float 並給預設值。
func _num_or(source: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = source.get(key, null)
	match typeof(value):
		TYPE_INT, TYPE_FLOAT:
			return float(value)
		TYPE_STRING:
			return float(value) if (value as String).is_valid_float() else fallback
	return fallback


func _day_offset(day: String, delta: int) -> String:
	var parts := day.split("-")
	if parts.size() != 3:
		return ""
	var stamp := Time.get_unix_time_from_datetime_dict({
		"year": int(parts[0]), "month": int(parts[1]), "day": int(parts[2]),
		"hour": 12, "minute": 0, "second": 0,
	})
	var d := Time.get_datetime_dict_from_unix_time(int(stamp) + delta * 86400)
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]


## UI 用：今天登入禮的狀態（領過與否、連續天數、明天會拿到什麼）。
func get_login_state() -> Dictionary:
	_ensure_today()
	var reward: Dictionary = login_base.duplicate(true)
	var bonus := login_streak_bonus * maxi(0, login_streak - 1)
	if bonus > 0:
		for key: Variant in reward.keys():
			if str(key) == "heart_coins":
				reward[key] = int(reward[key]) + bonus
	reward = _apply_card(reward)
	if is_card_active() and card_daily_heart > 0:
		reward["heart_coins"] = int(reward.get("heart_coins", 0)) + card_daily_heart
	var next_day := login_streak + 1 if login_claimed_date == today else login_streak
	return {
		"claimed_today": login_claimed_date == today,
		"streak": login_streak,
		"streak_cap": login_streak_cap,
		"next_streak": next_day,
		"cycle_days": login_cycle_days,
		"cycle_bonus": login_cycle_bonus.duplicate(true),
		"card_active": is_card_active(),
		"reward": reward,
	}


func _add_progress(event: String, amount: int) -> void:
	if not _initialized or amount <= 0:
		return
	_ensure_today()

	var touched := false
	for q: Dictionary in quests:
		if str(q["event"]) != event:
			continue
		var id := str(q["id"])
		var target := int(q["target"])
		var before := int(progress.get(id, 0))
		if before >= target:
			continue
		var after := mini(target, before + amount)
		progress[id] = after
		touched = true
		if after >= target:
			quest_completed.emit(id, str(q["title"]))

	if touched:
		_gm.call("mark_dirty")
		daily_changed.emit()


## UI 用：某一項的 {id,title,desc,event,target,current,done,points}。
func get_quest_state(quest_id: String) -> Dictionary:
	_ensure_today()
	for q: Dictionary in quests:
		if str(q["id"]) != quest_id:
			continue
		var target := int(q["target"])
		var current := mini(target, int(progress.get(quest_id, 0)))
		return {
			"id": quest_id,
			"title": str(q["title"]),
			"desc": str(q["desc"]),
			"event": str(q["event"]),
			"target": target,
			"current": current,
			"done": current >= target,
			"points": int(q["points"]),
		}
	return {}


func get_all_states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for q: Dictionary in quests:
		var state := get_quest_state(str(q["id"]))
		if not state.is_empty():
			out.append(state)
	return out


func completed_count() -> int:
	_ensure_today()
	var count := 0
	for q: Dictionary in quests:
		if int(progress.get(str(q["id"]), 0)) >= int(q["target"]):
			count += 1
	return count


func all_completed() -> bool:
	return not quests.is_empty() and completed_count() == quests.size()


## 今天總分（各任務按完成比例給分，滿分 100）。
func get_score() -> int:
	_ensure_today()
	var total := 0
	for q: Dictionary in quests:
		var target := maxi(1, int(q["target"]))
		var current := mini(target, int(progress.get(str(q["id"]), 0)))
		total += int(round(float(q["points"]) * float(current) / float(target)))
	return total


func get_max_score() -> int:
	var total := 0
	for q: Dictionary in quests:
		total += int(q["points"])
	return total


## 里程碑清單（UI 用）：每筆附 reached / claimed / kind。
func get_milestones() -> Array[Dictionary]:
	_ensure_today()
	var out: Array[Dictionary] = []
	var score := get_score()
	for ms: Dictionary in milestones:
		out.append({
			"id": str(ms["id"]),
			"at": int(ms["at"]),
			"kind": str(ms["kind"]),
			"title": str(ms["title"]),
			"desc": str(ms["desc"]),
			"reward": (ms["reward"] as Dictionary).duplicate(true),
			# UI 要用「幾箱」算總量；不帶這個欄位時每一列都會退回 1 箱，
			# 40／60 分那兩列會顯示成跟 20 分一樣（實際踩過）。
			"boxes": maxi(1, int(ms.get("boxes", 1))),
			"reached": score >= int(ms["at"]),
			"claimed": milestone_claimed.has(str(ms["id"])),
		})
	return out


func get_box_choices() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in box_choices:
		out.append({"id": str(c["id"]), "name": str(c["name"])})
	return out


func get_box_amount() -> int:
	return box_amount


# ============================================================================
# 領取
# ============================================================================

## 領里程碑。material_box 要指定 material_id（玩家自選），reward 類型忽略它。
func claim_milestone(milestone_id: String, material_id: String = "") -> Dictionary:
	_ensure_today()
	var ms := _find_milestone(milestone_id)
	if ms.is_empty():
		return {"ok": false, "reason": "沒有這個里程碑"}
	if milestone_claimed.has(milestone_id):
		return {"ok": false, "reason": "已領取"}
	if get_score() < int(ms["at"]):
		return {"ok": false, "reason": "分數還沒到（%d 分）" % int(ms["at"])}

	if str(ms["kind"]) == "material_box":
		var pick := material_id
		if pick.is_empty() and not box_choices.is_empty():
			pick = str(box_choices[0]["id"])
		if not _is_box_choice(pick):
			return {"ok": false, "reason": "要選一種材料"}
		var boxes := maxi(1, int(ms.get("boxes", 1)))
		var total := box_amount * boxes
		_gm.call("add_resource_from", _domain_of(pick), pick, total)
		milestone_claimed[milestone_id] = true
		_gm.call("mark_dirty")
		var granted := {pick: total}
		quest_claimed.emit(milestone_id, granted)
		daily_changed.emit()
		return {"ok": true, "reward": granted}

	_grant(ms["reward"] as Dictionary)
	milestone_claimed[milestone_id] = true
	_gm.call("mark_dirty")
	quest_claimed.emit(milestone_id, (ms["reward"] as Dictionary).duplicate(true))
	daily_changed.emit()
	return {"ok": true, "reward": (ms["reward"] as Dictionary).duplicate(true)}


func _find_milestone(milestone_id: String) -> Dictionary:
	for ms: Dictionary in milestones:
		if str(ms["id"]) == milestone_id:
			return ms
	return {}


func _is_box_choice(material_id: String) -> bool:
	for c: Dictionary in box_choices:
		if str(c["id"]) == material_id:
			return true
	return false


## 寶箱材料屬於哪個產地。金幣／愛心幣不進寶箱，所以這裡只會遇到區域資源。
func _domain_of(resource_id: String) -> String:
	var db := get_node_or_null("/root/ResourceDB")
	if db != null and db.has_method("get_domain"):
		return str(db.call("get_domain", resource_id))
	match resource_id:
		"ore": return "mining"
		"fish": return "fishing"
		"crops": return "homestead"
		"meat", "leather": return "battle"
		_: return "meta"


## 一批獎勵發進背包。走 meta 來源（愛心幣屬於 meta），維持產地規則。
func _grant(reward: Dictionary) -> void:
	for key: Variant in reward.keys():
		var amount := int(reward[key])
		if amount <= 0:
			continue
		_gm.call("add_resource_from", "meta", str(key), amount)


# ============================================================================
# 存檔
# ============================================================================

func _on_game_loaded() -> void:
	_restore_from_save()


func _on_game_saving() -> void:
	_push_save_section()


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary

	var saved_day := str(section.get("date", ""))
	progress.clear()
	milestone_claimed.clear()
	var saved_ms: Variant = section.get("milestones", [])
	if typeof(saved_ms) == TYPE_ARRAY:
		for item: Variant in (saved_ms as Array):
			milestone_claimed[str(item)] = true
	login_streak = maxi(0, int(section.get("login_streak", 0)))
	login_claimed_date = str(section.get("login_date", ""))
	card_expires_ts = _num_or(section, "card_expires_ts", 0.0)

	var saved_progress: Variant = section.get("progress", {})
	if typeof(saved_progress) == TYPE_DICTIONARY and saved_day == today_string():
		for key: Variant in (saved_progress as Dictionary).keys():
			progress[str(key)] = maxi(0, int((saved_progress as Dictionary)[key]))

	else:
		# 存檔日不是今天 → 進度自然作廢（_ensure_today 會補齊 key）。
		milestone_claimed.clear()

	today = saved_day if saved_day == today_string() else ""
	_ensure_today()
	daily_changed.emit()


func _push_save_section() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"date": today if not today.is_empty() else today_string(),
		"progress": progress.duplicate(true),
		"milestones": milestone_claimed.keys(),
		"login_streak": login_streak,
		"login_date": login_claimed_date,
		"card_expires_ts": card_expires_ts,
	})
