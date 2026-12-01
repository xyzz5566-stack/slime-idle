extends Node

## ============================================================================
## TerritorySystem.gd — 領地爭奪（賽季制，資料層）
## 建議 Autoload 名稱：TerritorySystem（必須排在 GameManager 之後）
##
## 玩法：
##   1. 地圖 10×10，玩家起始佔中心 2×2，四個 AI 對手各佔一角。
##   2. 空格：花金幣「佔領」（只能點與自己相鄰的格）。
##   3. 對手格：必須「進攻」。勝負看玩家戰力 vs 該對手的防禦，
##      贏了搶下那格並拿榮譽，輸了掉榮譽。
##   4. 每格每小時產「領地榮譽」，四鄰皆我方的核心格加倍。
##   5. 一季 5 天（data/territory.json 的 duration_hours）。
##      季末依佔領格數排名，發放賽季獎勵後地圖重開。
##
## 為什麼產出只有榮譽：每個區塊只產自己的東西。
##   礦坑產礦、釣魚產魚、農地產農作、戰鬥掉肉與皮革、領地產榮譽。
##   以前領地會噴金幣與礦石，等於讓玩家不必去挖礦，整個礦坑變成裝飾。
##
## 不含 UI。所有數值來自 res://data/territory.json。
## ============================================================================

signal territory_changed()
signal cell_claimed(x: int, y: int, cost: int)
signal cell_attacked(x: int, y: int, won: bool)
signal passive_collected(gained: Dictionary)
signal season_started(index: int)
signal season_settled(report: Dictionary)
signal rivals_changed()

const CONFIG_PATH: String = "res://data/territory.json"
const SAVE_SECTION_ID: String = "territory"
const PLAYER_ID: String = "player"

## --- 地圖 ---
var width: int = 10
var height: int = 10
var start_x: int = 4
var start_y: int = 4
var start_size: int = 2
var rival_starts: Array = []

## --- 佔領成本 ---
var base_cost_gold: int = 60
var cost_growth: float = 1.06
var max_cost: int = 4000

## --- 搶奪 ---
var contest_honor_win: int = 8
var contest_honor_lose: int = 4
var core_defense_bonus: float = 1.35
var power_variance: float = 0.15

## --- 對手 ---
var rival_count: int = 4
var rival_expansion_seconds: float = 900.0
var rival_max_cells: int = 30
var rival_defense_base: float = 40.0
var rival_defense_per_cell: float = 3.0
var rival_names: Array = []

## --- 產出 ---
var per_cell: Dictionary = {"honor": 1}
var core_multiplier: float = 2.0
var cap_hours: float = 12.0

## --- 賽季 ---
var season_duration_hours: float = 120.0
var season_epoch: float = 0.0
var season_grace_hours: float = 24.0
var season_rewards: Array = []
var participation_honor: int = 20

## --- 狀態 ---
## 格 key → 擁有者 id（"player" 或 rival id）
## 以「地盤塊」為單位：parcels[i] = {cells, rarity, honor_per_hour, owner, wild_hp, max_hp, palace, base}
var parcels: Array[Dictionary] = []
## 格 → parcel index
var cell_parcel: Dictionary = {}
## 地盤塊尺寸設定（來自 data/territory.json 的 parcels.sizes）
var parcel_sizes: Array[Dictionary] = []
var palace_income: int = 18
var palace_rect: Rect2i = Rect2i(5, 5, 3, 3)
## 不可佔領基地
var base_cells: Array[Vector2i] = []
var base_wild_hp: float = 900.0
var base_yield: int = 30
var base_decay: float = 0.93
var base_war_cost: int = 1
## 防刷：前 cost_free_runs 次維持基礎價，之後每 cost_every 次 +1 戰令（上限 cost_max）。
var cost_free_runs: int = 3
var cost_every: int = 2
var cost_max: int = 5
## 防刷：前 yield_soft_cap 次全額，之後 ×yield_soft_factor；破 yield_hard_cap 再 ×yield_hard_factor。
var yield_soft_cap: int = 6
var yield_soft_factor: float = 0.6
var yield_hard_cap: int = 12
var yield_hard_factor: float = 0.25
var yield_min_honor: int = 1
var base_runs_today: int = 0
var base_day: String = ""
## 進攻消耗的戰令
var contest_war_cost: int = 1

## 舊版 owners 相容：只在載入舊存檔時拿來推導 parcels。
var owners: Dictionary = {}
## 目前賽季索引（從 0 起算）
var season_index: int = 0
## 本季已結算（避免重複發獎）
var season_settled_flag: bool = false
## 上一季結算報告（UI 顯示用，領取後清空）
var last_season_report: Dictionary = {}
## 對手擴張計時
var rivals_last_expand_ts: float = 0.0
var rivals: Array[Dictionary] = []

var last_collect_ts: float = 0.0

## 對手反擊（見 data/territory.json 的 backlash 區塊）。
## 沒有這段，玩家佔完地圖就再也沒有張力——AI 只會被動被吃掉。
var backlash_enabled: bool = true
var backlash_interval_seconds: float = 10800.0
var backlash_chance: float = 0.35
var backlash_max_cells: int = 3
var backlash_honor_loss: int = 6
var backlash_notify_cooldown: float = 1800.0
var backlash_last_ts: float = 0.0
## 上次結算時「被搶了哪幾格」，給 UI 顯示（不寫進存檔，屬於提示用）。
var last_backlash_report: Dictionary = {}

## --- 每日活動輪替 ---
## 領地不只是打架：每天從 pool 抽幾個活動，用有限次數換榮譽。
## 不想打架的日子靠活動也能累積賽季榮譽，地圖爭奪變成選項。
var activities_pool: Array[Dictionary] = []
var activities_per_day: int = 2
var activities_salt: String = "territory-activities"
## 今天開放的活動（由 _ensure_activity_day 產生，不寫存檔，日期變了就重抽）。
var today_activities: Array[Dictionary] = []
var activity_day: String = ""
## 活動 id -> 今天已做次數
var activity_runs: Dictionary = {}

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _initialized: bool = false


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_rng.randomize()
	_load_config()

	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _on_game_loaded)
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)

	_ensure_season()
	if _gm != null and bool(_gm.call("is_game_ready")):
		_restore_from_save()

	if owners.is_empty():
		_seed_start_area()

	_initialized = true


# ============================================================================
# 設定
# ============================================================================

func _load_config() -> void:
	if _gm == null:
		return
	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		push_warning("TerritorySystem: 找不到 %s，使用預設值。" % CONFIG_PATH)
		return

	var s: Dictionary = _dict(cfg, "season")
	season_duration_hours = maxf(1.0, _num(s, "duration_hours", season_duration_hours))
	season_epoch = _num(s, "epoch_unix", season_epoch)
	season_grace_hours = maxf(0.0, _num(s, "settle_grace_hours", season_grace_hours))

	var m: Dictionary = _dict(cfg, "map")
	width = maxi(3, int(_num(m, "width", float(width))))
	height = maxi(3, int(_num(m, "height", float(height))))
	start_x = clampi(int(_num(m, "start_x", float(start_x))), 0, width - 1)
	start_y = clampi(int(_num(m, "start_y", float(start_y))), 0, height - 1)
	start_size = clampi(int(_num(m, "start_size", float(start_size))), 1, mini(width, height))
	var starts: Variant = m.get("rival_starts", [])
	if typeof(starts) == TYPE_ARRAY:
		rival_starts = (starts as Array).duplicate(true)

	var c: Dictionary = _dict(cfg, "claim")
	base_cost_gold = maxi(1, int(_num(c, "base_cost_gold", float(base_cost_gold))))
	cost_growth = maxf(1.0, _num(c, "cost_growth", cost_growth))
	max_cost = maxi(1, int(_num(c, "max_cost", float(max_cost))))

	var bl: Dictionary = _dict(cfg, "backlash")
	if not bl.is_empty():
		backlash_enabled = bool(bl.get("enabled", backlash_enabled))
		backlash_interval_seconds = maxf(
			60.0, _num(bl, "interval_seconds", backlash_interval_seconds)
		)
		backlash_chance = clampf(_num(bl, "chance_per_attempt", backlash_chance), 0.0, 1.0)
		backlash_max_cells = clampi(
			int(_num(bl, "max_cells_per_settlement", float(backlash_max_cells))), 0, 20
		)
		backlash_honor_loss = maxi(0, int(_num(bl, "honor_loss", float(backlash_honor_loss))))
		backlash_notify_cooldown = maxf(
			0.0, _num(bl, "notify_cooldown_seconds", backlash_notify_cooldown)
		)

	var k: Dictionary = _dict(cfg, "contest")
	contest_honor_win = maxi(0, int(_num(k, "honor_reward_win", float(contest_honor_win))))
	contest_honor_lose = maxi(0, int(_num(k, "honor_loss_lose", float(contest_honor_lose))))
	core_defense_bonus = maxf(1.0, _num(k, "defense_bonus_core", core_defense_bonus))
	power_variance = clampf(_num(k, "power_variance", power_variance), 0.0, 1.0)

	var r: Dictionary = _dict(cfg, "rivals")
	rival_count = maxi(0, int(_num(r, "count", float(rival_count))))
	rival_expansion_seconds = maxf(30.0, _num(r, "expansion_seconds", rival_expansion_seconds))
	rival_max_cells = maxi(1, int(_num(r, "max_cells", float(rival_max_cells))))
	rival_defense_base = maxf(1.0, _num(r, "defense_power_base", rival_defense_base))
	rival_defense_per_cell = maxf(0.0, _num(r, "defense_power_per_cell", rival_defense_per_cell))
	var names: Variant = r.get("names", [])
	if typeof(names) == TYPE_ARRAY:
		rival_names = (names as Array).duplicate(true)

	var inc: Dictionary = _dict(cfg, "income")
	per_cell = _dict(inc, "per_cell")
	if per_cell.is_empty():
		per_cell = {"honor": 1}
	core_multiplier = maxf(1.0, _num(inc, "core_multiplier", core_multiplier))
	cap_hours = maxf(0.1, _num(inc, "cap_hours", cap_hours))

	_load_parcels(cfg)
	_load_bases(cfg)
	_load_activities(cfg)


## 每日活動輪替：pool 是所有可抽的活動，每天固定抽 activities_per_day 個。
## 為什麼放資料層：輪替規則是「玩法」，不是畫面；測試要能直接驗今天抽到什麼。
func _load_activities(cfg: Dictionary) -> void:
	var act: Dictionary = _dict(cfg, "activities")
	if act.is_empty():
		return
	var rot: Dictionary = _dict(act, "rotation")
	activities_per_day = maxi(1, int(_num(rot, "activities_per_day", float(activities_per_day))))
	var salt := str(rot.get("salt", activities_salt))
	if not salt.is_empty():
		activities_salt = salt
	activities_pool.clear()
	var pool: Variant = act.get("pool", [])
	if typeof(pool) != TYPE_ARRAY:
		return
	for item: Variant in (pool as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var raw: Dictionary = item as Dictionary
		var cost: Dictionary = {}
		var raw_cost: Variant = raw.get("cost", {})
		if typeof(raw_cost) == TYPE_DICTIONARY:
			for key: Variant in (raw_cost as Dictionary).keys():
				var amount := int((raw_cost as Dictionary)[key])
				if amount > 0:
					cost[str(key)] = amount
		activities_pool.append({
			"id": str(raw.get("id", "")),
			"name": str(raw.get("name", "")),
			"desc": str(raw.get("desc", "")),
			"honor": maxi(0, int(_num(raw, "honor", 0.0))),
			"attempts": maxi(1, int(_num(raw, "attempts_per_day", 1.0))),
			"cost": cost,
		})


## 地盤塊尺寸表：1×1 常見、2×1 少見、2×2 稀有（權重決定出現比例）。
func _load_parcels(cfg: Dictionary) -> void:
	var pc: Dictionary = _dict(cfg, "parcels")
	if pc.is_empty():
		return
	parcel_sizes.clear()
	var list: Variant = pc.get("sizes", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var e: Dictionary = item as Dictionary
			parcel_sizes.append({
				"w": maxi(1, int(_num(e, "w", 1.0))),
				"h": maxi(1, int(_num(e, "h", 1.0))),
				"rarity": str(e.get("rarity", "common")),
				"weight": maxi(1, int(_num(e, "weight", 10.0))),
				"wild_hp": maxf(1.0, _num(e, "wild_hp", 60.0)),
				"honor_per_hour": maxi(0, int(_num(e, "honor_per_hour", 1.0))),
			})
	palace_income = maxi(1, int(_num(pc, "palace_income", float(palace_income))))

	var mp: Dictionary = _dict(cfg, "map")
	var palace: Dictionary = _dict(mp, "palace")
	if not palace.is_empty():
		palace_rect = Rect2i(
			int(_num(palace, "x", 5.0)), int(_num(palace, "y", 5.0)),
			maxi(1, int(_num(palace, "size", 3.0))), maxi(1, int(_num(palace, "size", 3.0)))
		)


## 不可佔領基地：每區一座，可無限刷榮譽但收益遞減。
func _load_bases(cfg: Dictionary) -> void:
	var b: Dictionary = _dict(cfg, "bases")
	if b.is_empty():
		return
	base_cells.clear()
	var cells: Variant = b.get("cells", [])
	if typeof(cells) == TYPE_ARRAY:
		for item: Variant in (cells as Array):
			if typeof(item) != TYPE_ARRAY:
				continue
			var pair: Array = item as Array
			if pair.size() < 2:
				continue
			var x := int(pair[0])
			var y := int(pair[1])
			if in_bounds(x, y):
				base_cells.append(Vector2i(x, y))
	base_wild_hp = maxf(1.0, _num(b, "wild_hp", base_wild_hp))
	base_yield = maxi(0, int(_num(b, "base_yield", float(base_yield))))
	base_decay = clampf(_num(b, "decay", base_decay), 0.01, 1.0)
	base_war_cost = maxi(0, int(_num(b, "war_token_cost", float(base_war_cost))))

	var cc: Dictionary = _dict(b, "cost_curve")
	if not cc.is_empty():
		cost_free_runs = maxi(0, int(_num(cc, "free_runs", float(cost_free_runs))))
		cost_every = maxi(1, int(_num(cc, "escalate_every", float(cost_every))))
		cost_max = maxi(1, int(_num(cc, "max_cost", float(cost_max))))

	var yc: Dictionary = _dict(b, "yield_curve")
	if not yc.is_empty():
		yield_soft_cap = maxi(1, int(_num(yc, "soft_cap", float(yield_soft_cap))))
		yield_soft_factor = clampf(_num(yc, "soft_factor", yield_soft_factor), 0.0, 1.0)
		yield_hard_cap = maxi(yield_soft_cap, int(_num(yc, "hard_cap", float(yield_hard_cap))))
		yield_hard_factor = clampf(_num(yc, "hard_factor", yield_hard_factor), 0.0, 1.0)
		yield_min_honor = maxi(0, int(_num(yc, "min_honor", float(yield_min_honor))))
	contest_war_cost = maxi(0, int(_num(_dict(cfg, "contest"), "war_token_cost", float(contest_war_cost))))

	var rewards: Dictionary = _dict(cfg, "season_rewards")
	var by_rank: Variant = rewards.get("by_rank", [])
	if typeof(by_rank) == TYPE_ARRAY:
		season_rewards = (by_rank as Array).duplicate(true)
	participation_honor = maxi(0, int(_num(rewards, "participation_honor", float(participation_honor))))


# ============================================================================
# 賽季
# ============================================================================

## 現在的賽季索引（以 epoch 為第 0 季起算，含結算寬限）。
func compute_season_index(unix_now: float = -1.0) -> int:
	var now := unix_now if unix_now > 0.0 else _now()
	if season_epoch <= 0.0:
		return 0
	var duration := maxf(3600.0, season_duration_hours * 3600.0)
	if now < season_epoch:
		return 0
	return int(floor((now - season_epoch) / duration))


## 本季剩餘秒數。
func seconds_left_in_season() -> int:
	var duration := maxf(3600.0, season_duration_hours * 3600.0)
	var offset := fposmod(_now() - season_epoch, duration)
	return maxi(0, int(ceil(duration - offset)))


func get_season_info() -> Dictionary:
	return {
		"index": season_index,
		"duration_hours": season_duration_hours,
		"seconds_left": seconds_left_in_season(),
		"settled": season_settled_flag,
		"settle_grace_hours": season_grace_hours,
	}


## 開新賽季：清空地圖、重生成對手、重設產出計時。
func _ensure_season() -> void:
	var idx := compute_season_index()
	if idx != season_index or not season_settled_flag:
		season_index = idx
		season_settled_flag = false
		season_started.emit(season_index)


## 季末結算：依佔領格數排名，發獎並重開地圖。
## 由 _process 週期檢查，也可由 UI 手動呼叫（例如玩家想看結算畫面）。
func settle_season_if_due() -> Dictionary:
	if season_settled_flag:
		return {}
	var now := _now()
	var duration := maxf(3600.0, season_duration_hours * 3600.0)
	var next_start := season_epoch + float(season_index + 1) * duration
	# 還沒到季末就不結算。
	if now < next_start:
		return {}

	var report := _build_season_report()
	season_settled_flag = true
	last_season_report = report

	_apply_season_reward(report)
	season_settled.emit(report)
	if _gm != null:
		_gm.call("mark_dirty")
	return report


## 賽季獎勵的來源 id：愛心幣屬 meta 貨幣，其餘（榮譽）才算領地產出。
func _reward_source(key: String) -> String:
	var db := get_node_or_null("/root/ResourceDB")
	if db != null and db.has_method("domain_of") and str(db.call("domain_of", key)) == "meta":
		return "meta"
	return "territory"


## 只發放榮譽與特殊貨幣；礦石、魚、農作一律不從領地來。
func _apply_season_reward(report: Dictionary) -> void:
	var reward: Dictionary = report.get("reward", {}) as Dictionary
	if _gm == null or reward.is_empty():
		return
	for key: Variant in reward.keys():
		if str(key) == "title":
			continue
		var amount := int(reward[key])
		if amount > 0:
			_gm.call("add_resource_from", _reward_source(str(key)), str(key), amount)


func _build_season_report() -> Dictionary:
	var ranking := get_ranking()
	var player_rank := 1
	for i in range(ranking.size()):
		if str((ranking[i] as Dictionary).get("id", "")) == PLAYER_ID:
			player_rank = int((ranking[i] as Dictionary).get("rank", i + 1))
			break

	var reward: Dictionary = {}
	for entry: Variant in season_rewards:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if int((entry as Dictionary).get("rank", -1)) == player_rank:
			reward = (entry as Dictionary).duplicate(true)
			break
	if reward.is_empty() and get_owned_count() > 0 and participation_honor > 0:
		reward = {"honor": participation_honor, "title": "參加者"}

	return {
		"season": season_index,
		"rank": player_rank,
		"owned": get_owned_count(),
		"honor": _honor_balance(),
		"ranking": ranking,
		"reward": reward,
	}


## 收下上一季報告（UI 顯示完後呼叫）。
func take_season_report() -> Dictionary:
	var out := last_season_report.duplicate(true)
	last_season_report = {}
	return out


# ============================================================================
# 對手
# ============================================================================

## 把四角附近的地盤塊分給對手（基地與宮殿不給）。
func _assign_rival_starts() -> void:
	_rebuild_cell_map()
	for i in range(rivals.size()):
		var r: Dictionary = rivals[i]
		var rid := str(r["id"])
		var anchor := Vector2i(-1, -1)
		var raw: Variant = r.get("start", null)
		if typeof(raw) == TYPE_ARRAY:
			var pair: Array = raw as Array
			if pair.size() >= 2:
				anchor = Vector2i(int(pair[0]), int(pair[1]))
		if anchor.x < 0 or anchor.y < 0:
			continue
		var p := parcel_at(anchor.x, anchor.y)
		if p.is_empty() or bool(p.get("base", false)) or bool(p.get("palace", false)):
			# 角落剛好是基地／宮殿：往內找一格。
			p = parcel_at(clampi(anchor.x, 1, width - 2), clampi(anchor.y, 1, height - 2))
		if p.is_empty() or bool(p.get("base", false)) or bool(p.get("palace", false)):
			continue
		p["owner"] = rid
		p["wild_hp"] = float(p.get("max_hp", 1.0))
	_sync_owners_from_parcels()


func _spawn_rivals() -> void:
	rivals.clear()
	for i in range(rival_count):
		var start := Vector2i(-1, -1)
		if i < rival_starts.size():
			var entry: Variant = rival_starts[i]
			if typeof(entry) == TYPE_ARRAY and (entry as Array).size() >= 2:
				start = Vector2i(int((entry as Array)[0]), int((entry as Array)[1]))
		if start.x < 0:
			start = Vector2i(_rng.randi_range(0, width - 1), _rng.randi_range(0, height - 1))

		var name := "對手 %d" % (i + 1)
		if i < rival_names.size():
			name = str(rival_names[i])

		var id := "rival_%d" % i
		rivals.append({
			"id": id,
			"name": name,
			"color": _rival_color(i),
			"seed": _rng.randi(),
			"start": [start.x, start.y],
		})

	_assign_rival_starts()
	rivals_last_expand_ts = _now()
	rivals_changed.emit()


func _rival_color(index: int) -> String:
	const PALETTE := ["#7a5cff", "#ff6b6b", "#4ecdc4", "#ffa94d", "#b197fc", "#63e6be"]
	return PALETTE[index % PALETTE.size()]


func get_rivals() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: Dictionary in rivals:
		var id := str(r["id"])
		out.append({
			"id": id,
			"name": str(r.get("name", id)),
			"color": str(r.get("color", "#ffffff")),
			"cells": count_owned_by(id),
			"defense": rival_defense(id),
		})
	return out


## 某一方擁有的「格數」（地盤塊合計）。ranking 與反擊上限都用這個。
func count_owned_by(owner_id: String) -> int:
	var total := 0
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) == owner_id:
			total += (p["cells"] as Array).size()
	return total


## 某一方擁有的「地盤塊數」。
func count_parcels_by(owner_id: String) -> int:
	var n := 0
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) == owner_id:
			n += 1
	return n


func rival_defense(rival_id: String) -> float:
	return rival_defense_base + rival_defense_per_cell * float(count_owned_by(rival_id))


## 對手隨時間往外擴張（離線也補算）。只佔空格，不主動打玩家——
## 主動進攻留給之後的 PVP；現在玩家是唯一能發起戰鬥的一方。
func _expand_rivals(elapsed_seconds: float) -> void:
	if rivals.is_empty() or elapsed_seconds <= 0.0:
		return
	var steps := int(floor(elapsed_seconds / rival_expansion_seconds))
	if steps <= 0:
		return
	for _step in range(mini(steps, 60)):
		for r: Dictionary in rivals:
			var id := str(r["id"])
			if count_owned_by(id) >= rival_max_cells:
				continue
			var target := _pick_expansion_parcel(id)
			if not target.is_empty():
				target["owner"] = id
				target["wild_hp"] = float(target.get("max_hp", 1.0))
	_sync_owners_from_parcels()
	rivals_changed.emit()


## 對手擴張：挑一塊相鄰它、且沒人佔的空地盤塊（宮殿也可以搶）。
func _pick_expansion_parcel(owner_id: String) -> Dictionary:
	var candidates: Array[Dictionary] = []
	var seen: Dictionary = {}
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) != owner_id:
			continue
		for c: Vector2i in (p["cells"] as Array):
			for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				var nb := parcel_at(c.x + dir.x, c.y + dir.y)
				if nb.is_empty() or bool(nb.get("base", false)):
					continue
				if str(nb.get("owner", "")) != "":
					continue
				var nid := str(nb.get("id", ""))
				if seen.has(nid):
					continue
				seen[nid] = true
				candidates.append(nb)
	if candidates.is_empty():
		return {}
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _pick_expansion_cell(owner_id: String) -> Vector2i:
	var candidates: Array[Vector2i] = []
	for k: Variant in owners.keys():
		if str(owners[k]) != owner_id:
			continue
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		var cx := int(parts[0])
		var cy := int(parts[1])
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var nx := cx + dir.x
			var ny := cy + dir.y
			if not in_bounds(nx, ny):
				continue
			if owners.has(key_of(nx, ny)):
				continue
			candidates.append(Vector2i(nx, ny))
	if candidates.is_empty():
		return Vector2i(-1, -1)
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


# ============================================================================
# 對手反擊
# ============================================================================

## 經過 elapsed_seconds 後，對手嘗試搶玩家領地。
## 回傳 {lost: [[x,y],...], honor_lost: int}；沒有發生任何事就回空字典。
##
## 設計：
##   - 只在「與該對手相鄰」的玩家格子裡挑目標，不會隔空搶。
##   - 每 interval 一次嘗試，cookie 用時間戳判定，離線時補算。
##   - 硬上限 max_cells_per_settlement：離線一週回來也不會被清盤。
func _apply_backlash(elapsed_seconds: float) -> Dictionary:
	if not backlash_enabled or elapsed_seconds <= 0.0 or rivals.is_empty():
		return {}
	if backlash_max_cells <= 0 or backlash_chance <= 0.0:
		return {}

	# 沒滿一個 interval 就不結算。
	# 超過一個 interval 也不再增加「被搶格數」——離線一週回來跟離線三小時
	# 被搶的量一樣（上限 max_cells_per_settlement），否則掛機會變成懲罰。
	if elapsed_seconds < backlash_interval_seconds:
		return {}

	var attempts := clampi(rivals.size(), 1, backlash_max_cells)

	var lost: Array = []
	var honor_lost := 0

	for _i in range(attempts):
		if lost.size() >= backlash_max_cells:
			break
		if _rng.randf() > backlash_chance:
			continue
		var pick := _pick_player_border_parcel()
		if pick.is_empty():
			break
		var attacker := _adjacent_rival_of_parcel(pick)
		if attacker.is_empty():
			continue
		pick["owner"] = str(attacker["id"])
		pick["wild_hp"] = float(pick.get("max_hp", 1.0))
		var cells: Array = pick["cells"] as Array
		if not cells.is_empty():
			var first: Vector2i = cells[0]
			lost.append([first.x, first.y])
		honor_lost += backlash_honor_loss

	if lost.is_empty():
		return {}

	_sync_owners_from_parcels()

	if _gm != null and honor_lost > 0:
		_gm.call("spend_resource", "honor", honor_lost)

	var report := {"lost": lost, "honor_lost": honor_lost, "count": lost.size()}
	last_backlash_report = report
	backlash_last_ts = _now()
	territory_changed.emit()
	cell_attacked.emit(int(lost[0][0]), int(lost[0][1]), false)
	return report


## 找一塊「我的、而且旁邊有對手」的地盤（優先挑最小塊，損失較輕）。
func _pick_player_border_parcel() -> Dictionary:
	var candidates: Array[Dictionary] = []
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) != PLAYER_ID:
			continue
		if _adjacent_rival_of_parcel(p).is_empty():
			continue
		candidates.append(p)
	if candidates.is_empty():
		return {}
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


## 找與某一塊相鄰的對手。
func _adjacent_rival_of_parcel(p: Dictionary) -> Dictionary:
	for c: Vector2i in (p["cells"] as Array):
		var rival := _pick_adjacent_rival(c.x, c.y)
		if not rival.is_empty():
			return rival
	return {}


## 找一格「我的、而且旁邊有對手」的領地。優先挑沒有核心保護的邊緣格。
func _pick_player_border_cell() -> Vector2i:
	var candidates: Array[Vector2i] = []
	for k: Variant in owners.keys():
		if str(owners[k]) != PLAYER_ID:
			continue
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		var x := int(parts[0])
		var y := int(parts[1])
		if _pick_adjacent_rival(x, y).is_empty():
			continue
		candidates.append(Vector2i(x, y))
	if candidates.is_empty():
		return Vector2i(-1, -1)
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


## 找出與 (x,y) 相鄰的對手 id；沒有就回空字典。
func _pick_adjacent_rival(x: int, y: int) -> Dictionary:
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var nx := x + dir.x
		var ny := y + dir.y
		if not in_bounds(nx, ny):
			continue
		var owner_id := get_cell_owner(nx, ny)
		if owner_id.is_empty() or owner_id == PLAYER_ID:
			continue
		for r: Dictionary in rivals:
			if str(r["id"]) == owner_id:
				return r
	return {}


## 最近一次反擊的時間是否已超過提示冷卻（UI 用來決定要不要彈提示）。
func should_notify_backlash() -> bool:
	if backlash_last_ts <= 0.0:
		return false
	return (_now() - backlash_last_ts) < backlash_notify_cooldown


## 取走反擊報告（讀一次就清空，避免重複提示）。
func take_backlash_report() -> Dictionary:
	var report := last_backlash_report.duplicate(true)
	last_backlash_report = {}
	return report


# ============================================================================
# 地盤塊（parcels）
# ============================================================================

const RARITY_NAMES: Dictionary = {
	"common": "常見", "uncommon": "少見", "rare": "稀有", "palace": "宮殿", "base": "基地"
}


## 產出一張新的地盤塊地圖：先用尺寸表鋪滿（宮殿與基地先佔位），
## 剩下的空位用隨機權重填。每次換季重鋪，讓每季地圖長得不一樣。
func _generate_parcels() -> void:
	parcels.clear()
	cell_parcel.clear()

	var occupied: Dictionary = {}

	# 1) 宮殿
	var palace := {
		"id": "palace",
		"cells": [],
		"rarity": "palace",
		"honor_per_hour": palace_income,
		"owner": "",
		"wild_hp": _palace_hp(),
		"max_hp": _palace_hp(),
		"palace": true,
		"base": false,
	}
	for dy in range(palace_rect.size.y):
		for dx in range(palace_rect.size.x):
			var px := palace_rect.position.x + dx
			var py := palace_rect.position.y + dy
			if not in_bounds(px, py):
				continue
			occupied[key_of(px, py)] = true
			(palace["cells"] as Array).append(Vector2i(px, py))
	parcels.append(palace)

	# 2) 基地（不可佔領，但可挑戰刷榮譽）
	for i in range(base_cells.size()):
		var bc: Vector2i = base_cells[i]
		occupied[key_of(bc.x, bc.y)] = true
		var b := {
			"id": "base_%d" % i,
			"cells": [bc],
			"rarity": "base",
			"honor_per_hour": 0,
			"owner": "base",
			"wild_hp": base_wild_hp,
			"max_hp": base_wild_hp,
			"palace": false,
			"base": true,
		}
		parcels.append(b)

	# 3) 其餘空位：依權重挑尺寸，挑不到就退成 1×1。
	if parcel_sizes.is_empty():
		return

	var total_weight := 0
	for e: Dictionary in parcel_sizes:
		total_weight += int(e["weight"])

	for y in range(height):
		for x in range(width):
			if occupied.has(key_of(x, y)):
				continue
			var pick := _pick_parcel_size(total_weight)
			var placed := _try_place_parcel(x, y, pick, occupied)
			if not placed:
				continue

	var idx := 0
	for p: Dictionary in parcels:
		if bool(p.get("palace", false)) or bool(p.get("base", false)):
			continue
		p["id"] = "p%d" % idx
		idx += 1
		for c: Vector2i in (p["cells"] as Array):
			cell_parcel[key_of(c.x, c.y)] = p


func _palace_hp() -> float:
	var biggest := 0.0
	for e: Dictionary in parcel_sizes:
		biggest = maxf(biggest, float(e["wild_hp"]))
	return biggest * 2.6


func _pick_parcel_size(total_weight: int) -> Dictionary:
	if total_weight <= 0:
		return {}
	var roll := _rng.randi_range(1, total_weight)
	var acc := 0
	for e: Dictionary in parcel_sizes:
		acc += int(e["weight"])
		if roll <= acc:
			return e
	return parcel_sizes[parcel_sizes.size() - 1]


## 以 (x,y) 為左上角嘗試放一塊。放不下就縮成小一號，最後退成 1×1。
func _try_place_parcel(x: int, y: int, spec: Dictionary, occupied: Dictionary) -> bool:
	var candidates: Array[Dictionary] = []
	if not spec.is_empty():
		candidates.append(spec)
	for e: Dictionary in parcel_sizes:
		if int(e["w"]) == 1 and int(e["h"]) == 1:
			candidates.append(e)
			break

	for spec2: Dictionary in candidates:
		var w := int(spec2["w"])
		var h := int(spec2["h"])
		if x + w > width or y + h > height:
			continue
		var ok := true
		for dy in range(h):
			for dx in range(w):
				if occupied.has(key_of(x + dx, y + dy)):
					ok = false
					break
			if not ok:
				break
		if not ok:
			continue

		var cells: Array = []
		for dy in range(h):
			for dx in range(w):
				occupied[key_of(x + dx, y + dy)] = true
				cells.append(Vector2i(x + dx, y + dy))

		parcels.append({
			"id": "",
			"cells": cells,
			"rarity": str(spec2["rarity"]),
			"honor_per_hour": int(spec2["honor_per_hour"]),
			"owner": "",
			"wild_hp": float(spec2["wild_hp"]),
			"max_hp": float(spec2["wild_hp"]),
			"palace": false,
			"base": false,
		})
		return true
	return false


func _rebuild_cell_map() -> void:
	cell_parcel.clear()
	for p: Dictionary in parcels:
		for c: Vector2i in (p["cells"] as Array):
			cell_parcel[key_of(c.x, c.y)] = p


func parcel_at(x: int, y: int) -> Dictionary:
	var p: Variant = cell_parcel.get(key_of(x, y), {})
	if typeof(p) == TYPE_DICTIONARY:
		return p as Dictionary
	return {}


func parcel_by_id(pid: String) -> Dictionary:
	for p: Dictionary in parcels:
		if str(p.get("id", "")) == pid:
			return p
	return {}


func is_parcel_cell(x: int, y: int) -> bool:
	return cell_parcel.has(key_of(x, y))


## 玩家已佔領的地盤塊數（不含空塊與基地）。
func get_owned_parcel_count() -> int:
	var n := 0
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) == PLAYER_ID:
			n += 1
	return n


## 每小時積分：逐塊累加，四鄰皆我方的「內陸」地盤乘核心加成。
func parcel_income(p: Dictionary) -> int:
	var base := int(p.get("honor_per_hour", 0))
	if base <= 0:
		return 0
	if _parcel_is_core(p):
		return int(round(float(base) * core_multiplier))
	return base


## 地盤塊是否為「內陸」：它的四鄰格全部也屬於同一塊或同一個擁有者。
func _parcel_is_core(p: Dictionary) -> bool:
	var owner := str(p.get("owner", ""))
	if owner.is_empty():
		return false
	for c: Vector2i in (p["cells"] as Array):
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var nx := c.x + dir.x
			var ny := c.y + dir.y
			if not in_bounds(nx, ny):
				return false
			var nb := parcel_at(nx, ny)
			if nb.is_empty():
				return false
			if str(nb.get("owner", "")) != owner and not _same_parcel(nb, p):
				return false
	return true


func _same_parcel(a: Dictionary, b: Dictionary) -> bool:
	return str(a.get("id", "")) == str(b.get("id", ""))


# ============================================================================
# 查詢
# ============================================================================

func key_of(x: int, y: int) -> String:
	return "%d,%d" % [x, y]


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and x < width and y >= 0 and y < height


func is_owned(x: int, y: int) -> bool:
	var owner := get_cell_owner(x, y)
	return owner == PLAYER_ID


## 這一格是誰的："player" / rival id / ""（空）
func get_cell_owner(x: int, y: int) -> String:
	var p := parcel_at(x, y)
	if p.is_empty():
		return ""
	return str(p.get("owner", ""))


func get_owned_count() -> int:
	return count_owned_by(PLAYER_ID)


func get_total_cells() -> int:
	return width * height


## 是否與我方相鄰（不管那格是空還是敵方的）。
func _adjacent_to_player(x: int, y: int) -> bool:
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if is_owned(x + dir.x, y + dir.y):
			return true
	return false


## 可佔領：這一塊沒人擁有（空格），且與我方已佔領的地盤相鄰。
func is_claimable(x: int, y: int) -> bool:
	var p := parcel_at(x, y)
	if p.is_empty():
		return false
	if str(p.get("owner", "")) != "":
		return false
	if bool(p.get("base", false)):
		return false
	return _parcel_adjacent_to_player(p)


## 可進攻：這一塊屬於對手（含宮殿），且相鄰我方。
func is_attackable(x: int, y: int) -> bool:
	var p := parcel_at(x, y)
	if p.is_empty():
		return false
	var owner := str(p.get("owner", ""))
	if owner.is_empty() or owner == PLAYER_ID or owner == "base":
		return false
	return _parcel_adjacent_to_player(p)


## 這一塊是否為「不可佔領基地」（可以無限挑戰刷榮譽）。
func is_base(x: int, y: int) -> bool:
	var p := parcel_at(x, y)
	return not p.is_empty() and bool(p.get("base", false))


func _parcel_adjacent_to_player(p: Dictionary) -> bool:
	for c: Vector2i in (p["cells"] as Array):
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if is_owned(c.x + dir.x, c.y + dir.y):
				return true
	return false


## 核心格：四鄰皆我方（保留舊介面；地盤塊的內陸加成見 parcel_income）。
func is_core(x: int, y: int) -> bool:
	if not is_owned(x, y):
		return false
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if not is_owned(x + dir.x, y + dir.y):
			return false
	return true


## 玩家內陸地盤格數（四鄰皆我方的格子）。
func get_core_count() -> int:
	var total := 0
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) != PLAYER_ID:
			continue
		for c: Vector2i in (p["cells"] as Array):
			if is_core(c.x, c.y):
				total += 1
	return total


## 下一塊成本：base * growth^已佔領塊數，上限 max_cost。
func get_claim_cost() -> int:
	var n := get_owned_parcel_count()
	# 第 1 塊是起手贈送，從第 2 塊起就開始漲價。
	# 用 start_size² 當起始門檻（舊制 2×2=4 格）會讓前 4 塊都同價，玩家感覺不到成本。
	var cost := float(base_cost_gold) * pow(cost_growth, float(maxi(0, n - 1)))
	return int(min(ceil(cost), float(max_cost)))


func can_claim(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {"ok": false, "reason": "超出地圖"}
	var p := parcel_at(x, y)
	if p.is_empty():
		return {"ok": false, "reason": "這格不屬於任何地盤"}
	if str(p.get("owner", "")) == PLAYER_ID:
		return {"ok": false, "reason": "已經是你的地盤"}
	if is_base(x, y):
		return {"ok": false, "reason": "基地不可佔領，只能挑戰刷榮譽", "action": "base"}
	if is_attackable(x, y):
		return {"ok": false, "reason": "敵方領地，需要進攻", "action": "attack"}
	if not is_claimable(x, y):
		return {"ok": false, "reason": "必須與現有地盤相鄰"}

	var cost := get_claim_cost()
	if _gm != null and not bool(_gm.call("has_resources", {"gold": cost})):
		return {"ok": false, "reason": "金幣不足（需 %d）" % cost}
	return {"ok": true, "cost": cost, "size": _parcel_size_text(p)}


func _parcel_size_text(p: Dictionary) -> String:
	var cells: Array = p["cells"] as Array
	return "%d 格" % cells.size()


## 佔領一整塊（一次付費，整塊歸你）。
func claim(x: int, y: int) -> Dictionary:
	var check := can_claim(x, y)
	if not bool(check.get("ok", false)):
		return check

	var cost := int(check.get("cost", 0))
	if _gm != null and not bool(_gm.call("spend_resource", "gold", cost)):
		return {"ok": false, "reason": "金幣不足"}

	var p := parcel_at(x, y)
	p["owner"] = PLAYER_ID
	p["wild_hp"] = float(p.get("max_hp", p.get("wild_hp", 1.0)))
	_sync_owners_from_parcels()
	cell_claimed.emit(x, y, cost)
	territory_changed.emit()
	return {"ok": true, "cost": cost, "owned": get_owned_count(), "parcels": get_owned_parcel_count()}


## 進攻：消耗戰令，勝負看玩家戰力 vs 這一塊的野怪血量。
func can_attack(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {"ok": false, "reason": "超出地圖"}
	var p := parcel_at(x, y)
	if p.is_empty():
		return {"ok": false, "reason": "這格不屬於任何地盤"}
	var owner := str(p.get("owner", ""))
	if bool(p.get("base", false)):
		return {"ok": false, "reason": "基地要用挑戰，不是進攻", "action": "base"}
	if owner.is_empty() or owner == PLAYER_ID:
		return {"ok": false, "reason": "這不是敵方地盤"}
	if not _parcel_adjacent_to_player(p):
		return {"ok": false, "reason": "必須與我方地盤相鄰"}

	if _gm != null and contest_war_cost > 0:
		var inv: Dictionary = _gm.get("inventory") as Dictionary
		if int(inv.get("war_token", 0)) < contest_war_cost:
			return {"ok": false, "reason": "戰令不足（需 %d，打戰鬥取得）" % contest_war_cost}

	var power := _player_power()
	var defense := float(p.get("wild_hp", 1.0))
	return {
		"ok": true,
		"defense": int(round(defense)),
		"power": int(round(power)),
		"owner": owner,
		"rarity": str(p.get("rarity", "common")),
		"chance": _win_chance(power, defense),
		"war_cost": contest_war_cost,
	}


func attack(x: int, y: int) -> Dictionary:
	var check := can_attack(x, y)
	if not bool(check.get("ok", false)):
		return check

	if _gm != null and contest_war_cost > 0:
		if not bool(_gm.call("spend_resource", "war_token", contest_war_cost)):
			return {"ok": false, "reason": "戰令不足"}

	var p := parcel_at(x, y)
	var power := float(check.get("power", 1.0))
	var defense := float(check.get("defense", 1.0))
	var roll_power := power * _rng.randf_range(1.0 - power_variance, 1.0 + power_variance)
	var won := roll_power >= defense

	var reward := 0
	if won:
		p["owner"] = PLAYER_ID
		p["wild_hp"] = float(p.get("max_hp", defense))
		reward = contest_honor_win + int(p.get("honor_per_hour", 0)) * 2
		if _gm != null:
			_gm.call("add_resource_from", "territory", "honor", reward)
		_sync_owners_from_parcels()
	else:
		if _gm != null:
			_gm.call("spend_resource", "honor", contest_honor_lose)

	cell_attacked.emit(x, y, won)
	territory_changed.emit()
	return {
		"ok": true,
		"won": won,
		"x": x,
		"y": y,
		"owner": str(check.get("owner", "")),
		"power": int(round(power)),
		"defense": int(round(defense)),
		"honor": reward if won else -contest_honor_lose,
		"war_spent": contest_war_cost,
	}


# ============================================================================
# 不可佔領基地：無限刷榮譽，同日遞減
# ============================================================================

func _ensure_base_day() -> void:
	var today := _day_id()
	if base_day == today:
		return
	base_day = today
	base_runs_today = 0


## 打基地第 n 次的戰令成本。
## 前 cost_free_runs 次是基礎價；之後每 cost_every 次 +1，上限 cost_max。
## 這是防刷的「前半段」：不是不讓你刷，是讓你越刷越貴，自己就會停。
func get_base_cost(runs_done: int = -1) -> int:
	var runs := base_runs_today if runs_done < 0 else maxi(0, runs_done)
	if base_war_cost <= 0:
		return 0
	if runs < cost_free_runs:
		return base_war_cost
	var steps := int(ceil(float(runs - cost_free_runs + 1) / float(cost_every)))
	return mini(base_war_cost + steps, maxi(base_war_cost, cost_max))


## 打基地第 n 次的榮譽（未計傷害比例）。
## 前 yield_soft_cap 次全額（100），之後 ×0.6，破 yield_hard_cap 再 ×0.25。
## 這是防刷的「後半段」：收益掉到不值得之後，刷的人自然會去玩別的。
func get_base_yield(runs_done: int = -1, damage_ratio: float = 1.0) -> int:
	var runs := base_runs_today if runs_done < 0 else maxi(0, runs_done)
	var amount := float(base_yield) * clampf(damage_ratio, 0.0, 1.0)
	if runs >= yield_soft_cap:
		amount *= yield_soft_factor
	if runs >= yield_hard_cap:
		amount *= yield_hard_factor
	# 舊的等比衰減只當深水區的補充，避免無限刷仍有殘值。
	amount *= pow(base_decay, float(maxi(0, runs - yield_hard_cap)))
	var out := int(floor(amount))
	if out < yield_min_honor and damage_ratio > 0.0:
		return yield_min_honor
	return out


## 打一次基地。成本與收益都隨今日次數變動（見 get_base_cost / get_base_yield）。
func challenge_base(x: int, y: int) -> Dictionary:
	if not is_base(x, y):
		return {"ok": false, "reason": "這裡不是基地"}
	_ensure_base_day()

	var cost := get_base_cost()
	if _gm != null and cost > 0:
		var inv: Dictionary = _gm.get("inventory") as Dictionary
		if int(inv.get("war_token", 0)) < cost:
			return {"ok": false, "reason": "戰令不足（需 %d）" % cost}

	var power := _player_power()
	# 打出多少傷害就換多少榮譽，但單次不超過 base_yield。
	var damage_ratio := clampf(power / base_wild_hp, 0.0, 1.0)
	var gain := get_base_yield(base_runs_today, damage_ratio)

	if _gm != null and cost > 0:
		if not bool(_gm.call("spend_resource", "war_token", cost)):
			return {"ok": false, "reason": "戰令不足"}

	base_runs_today += 1
	if gain > 0 and _gm != null:
		_gm.call("add_resource_from", "territory", "honor", gain)

	territory_changed.emit()
	return {
		"ok": true,
		"honor": gain,
		"war_cost": cost,
		"runs_today": base_runs_today,
		"damage_ratio": damage_ratio,
		"next_honor": get_base_yield(base_runs_today, damage_ratio),
		"next_cost": get_base_cost(base_runs_today),
	}


func _day_id() -> String:
	if _gm != null and _gm.has_method("now_unix"):
		var t := int(_gm.call("now_unix"))
		var dict := Time.get_datetime_dict_from_unix_time(t)
		return "%04d-%02d-%02d" % [int(dict["year"]), int(dict["month"]), int(dict["day"])]
	return ""


# ============================================================================
# 每日活動輪替（低強度玩法）
# ============================================================================

## 換日就把「今天抽到哪幾個活動」與「各做了幾次」重設。
## 抽選用「日期 + salt」當種子，同一天不論重開幾次都會抽到同一批，
## 玩家不會靠重登刷活動。
func _ensure_activity_day() -> void:
	var today := _day_id()
	if activity_day == today and not today_activities.is_empty():
		return
	activity_day = today
	activity_runs.clear()
	today_activities.clear()
	if activities_pool.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s" % [activities_salt, today])
	var indices: Array[int] = []
	for i in range(activities_pool.size()):
		indices.append(i)
	# Fisher–Yates：抽幾個就洗幾個，避免「永遠只抽到前兩個」。
	for i in range(indices.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := indices[i]
		indices[i] = indices[j]
		indices[j] = tmp

	var count := mini(activities_per_day, activities_pool.size())
	for k in range(count):
		today_activities.append(activities_pool[indices[k]].duplicate(true))


## 今天開放的活動清單（含已做次數、是否還能做、成本）。
func get_daily_activities() -> Array[Dictionary]:
	_ensure_activity_day()
	var rows: Array[Dictionary] = []
	for act: Dictionary in today_activities:
		var id := str(act.get("id", ""))
		var done := int(activity_runs.get(id, 0))
		var max_attempts := int(act.get("attempts", 1))
		rows.append({
			"id": id,
			"name": str(act.get("name", id)),
			"desc": str(act.get("desc", "")),
			"honor": int(act.get("honor", 0)),
			"cost": (act.get("cost", {}) as Dictionary).duplicate(true),
			"done": done,
			"attempts": max_attempts,
			"left": maxi(0, max_attempts - done),
			"available": done < max_attempts,
		})
	return rows


## 能不能做這個活動：今天有開、次數還沒用完、資源夠。
func can_do_activity(activity_id: String) -> Dictionary:
	_ensure_activity_day()
	var act := _find_activity(activity_id)
	if act.is_empty():
		return {"ok": false, "reason": "今天沒有這個活動"}

	var done := int(activity_runs.get(activity_id, 0))
	var max_attempts := int(act.get("attempts", 1))
	if done >= max_attempts:
		return {"ok": false, "reason": "今天的次數用完了"}

	var cost: Dictionary = act.get("cost", {})
	if _gm != null and not cost.is_empty() and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}

	return {
		"ok": true,
		"honor": int(act.get("honor", 0)),
		"cost": cost.duplicate(true),
		"left": max_attempts - done,
	}


## 執行一次活動：扣成本、發榮譽、次數 +1。
func do_activity(activity_id: String) -> Dictionary:
	var check := can_do_activity(activity_id)
	if not bool(check.get("ok", false)):
		return check

	var cost: Dictionary = check.get("cost", {})
	if _gm != null:
		for key: Variant in cost.keys():
			if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
				return {"ok": false, "reason": "資源不足"}

	var honor := int(check.get("honor", 0))
	if honor > 0 and _gm != null:
		_gm.call("add_resource_from", "territory", "honor", honor)

	activity_runs[activity_id] = int(activity_runs.get(activity_id, 0)) + 1
	territory_changed.emit()
	return {
		"ok": true,
		"honor": honor,
		"cost": cost,
		"done": int(activity_runs.get(activity_id, 0)),
		"left": int(check.get("left", 0)) - 1,
	}


func _find_activity(activity_id: String) -> Dictionary:
	for act: Dictionary in today_activities:
		if str(act.get("id", "")) == activity_id:
			return act
	return {}


## parcels 是唯一真相；owners 是給舊 UI／舊存檔用的投影。
func _sync_owners_from_parcels() -> void:
	owners.clear()
	for p: Dictionary in parcels:
		for c: Vector2i in (p["cells"] as Array):
			owners[key_of(c.x, c.y)] = str(p.get("owner", ""))


func _is_enemy_core(x: int, y: int, owner_id: String) -> bool:
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var nx := x + dir.x
		var ny := y + dir.y
		if not in_bounds(nx, ny):
			return false
		if get_cell_owner(nx, ny) != owner_id:
			return false
	return true


func _player_power() -> float:
	if _gm != null and _gm.has_method("get_player_combat_stats"):
		var stats: Dictionary = _gm.call("get_player_combat_stats") as Dictionary
		var atk := float(stats.get("attack", 10.0))
		var hp := float(stats.get("max_hp", 100.0))
		return atk * 2.0 + hp * 0.25
	# GameManager 不在時給一個保守值，讓測試仍可跑。
	return 40.0


func _win_chance(power: float, defense: float) -> float:
	if defense <= 0.0:
		return 1.0
	return clampf(power / (power + defense), 0.0, 1.0)


func _honor_balance() -> int:
	if _gm == null:
		return 0
	return int((_gm.get("inventory") as Dictionary).get("honor", 0))


# ============================================================================
# 排名
# ============================================================================

## 回傳依佔領格數排序的排名（含玩家）。同分時比榮譽（僅玩家有）。
func get_ranking() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": PLAYER_ID,
		"name": "我",
		"cells": get_owned_count(),
		"honor": _honor_balance(),
		"is_player": true,
	})
	for r: Dictionary in rivals:
		var id := str(r["id"])
		rows.append({
			"id": id,
			"name": str(r.get("name", id)),
			"cells": count_owned_by(id),
			"honor": 0,
			"is_player": false,
		})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["cells"]) == int(b["cells"]):
			return int(a["honor"]) > int(b["honor"])
		return int(a["cells"]) > int(b["cells"])
	)

	for i in range(rows.size()):
		rows[i]["rank"] = i + 1
		rows[i]["is_player"] = str(rows[i]["id"]) == PLAYER_ID
	return rows


func get_player_rank() -> int:
	for row: Dictionary in get_ranking():
		if bool(row.get("is_player", false)):
			return int(row.get("rank", 0))
	return 0


# ============================================================================
# 產出（只有榮譽）
# ============================================================================

## 每小時總積分：逐塊累加，內陸地盤乘核心加成。
func get_hourly_output() -> Dictionary:
	var total := 0
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) != PLAYER_ID:
			continue
		total += parcel_income(p)
	if total <= 0:
		return {}
	return {"honor": total}


## 每小時積分明細（給 UI 列表顯示）。
func get_income_breakdown() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for p: Dictionary in parcels:
		if str(p.get("owner", "")) != PLAYER_ID:
			continue
		rows.append({
			"id": str(p.get("id", "")),
			"rarity": str(p.get("rarity", "common")),
			"cells": (p["cells"] as Array).size(),
			"honor": parcel_income(p),
			"palace": bool(p.get("palace", false)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["honor"]) > int(b["honor"])
	)
	return rows


func get_pending_output() -> Dictionary:
	var hourly := get_hourly_output()
	if hourly.is_empty():
		return {}

	var seconds := maxf(0.0, _now() - last_collect_ts)
	seconds = minf(seconds, cap_hours * 3600.0)
	var hours := seconds / 3600.0

	var out: Dictionary = {}
	for key: Variant in hourly.keys():
		var amount := int(floor(float(hourly[key]) * hours))
		if amount > 0:
			out[str(key)] = amount
	return out


func collect_passive() -> Dictionary:
	var pending := get_pending_output()
	if pending.is_empty():
		return {"ok": false, "reason": "還沒有可收成的產出"}

	if _gm != null:
		for key: Variant in pending.keys():
			_gm.call("add_resource_from", "territory", str(key), int(pending[key]))

	last_collect_ts = _now()
	passive_collected.emit(pending)
	territory_changed.emit()
	return {"ok": true, "gained": pending}


## 統一離線介面：領地榮譽產出（受 cap_hours 限制），只回報不入庫。
## 離線期間對手也會擴張，所以順便在這裡推進對手。
func process_offline_time(elapsed_seconds: float) -> Dictionary:
	if elapsed_seconds <= 0.0:
		return {}
	_expand_rivals(elapsed_seconds)
	# 對手反擊：先擴張、再搶地。順序反過來會讓 AI 搶自己剛佔的空格。
	_apply_backlash(elapsed_seconds)
	var hourly := get_hourly_output()
	if hourly.is_empty():
		return {}
	var hours := minf(elapsed_seconds / 3600.0, cap_hours)
	var out: Dictionary = {}
	for key: Variant in hourly.keys():
		var amount := int(floor(float(hourly[key]) * hours))
		if amount > 0:
			out[str(key)] = amount
	return out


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

	season_index = int(_num(section, "season_index", float(compute_season_index())))
	season_settled_flag = bool(section.get("season_settled", false))
	rivals_last_expand_ts = _num(section, "rivals_ts", _now())

	rivals.clear()
	var saved_rivals: Variant = section.get("rivals", [])
	if typeof(saved_rivals) == TYPE_ARRAY:
		for item: Variant in (saved_rivals as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var r: Dictionary = item as Dictionary
			rivals.append({
				"id": str(r.get("id", "")),
				"name": str(r.get("name", "")),
				"color": str(r.get("color", "#ffffff")),
				"seed": int(r.get("seed", 0)),
			})

	owners.clear()
	parcels.clear()
	cell_parcel.clear()

	# v3：直接存地盤塊（唯一真相）。
	var saved_parcels: Variant = section.get("parcels", [])
	var loaded_parcels := false
	if typeof(saved_parcels) == TYPE_ARRAY and not (saved_parcels as Array).is_empty():
		for item: Variant in (saved_parcels as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var raw: Dictionary = item as Dictionary
			var cells: Array = []
			var raw_cells: Variant = raw.get("cells", [])
			if typeof(raw_cells) == TYPE_ARRAY:
				for c: Variant in (raw_cells as Array):
					if typeof(c) == TYPE_ARRAY:
						var pair: Array = c as Array
						if pair.size() >= 2:
							var cx := int(pair[0])
							var cy := int(pair[1])
							if in_bounds(cx, cy):
								cells.append(Vector2i(cx, cy))
			if cells.is_empty():
				continue
			parcels.append({
				"id": str(raw.get("id", "")),
				"cells": cells,
				"rarity": str(raw.get("rarity", "common")),
				"honor_per_hour": int(_num(raw, "honor_per_hour", 1.0)),
				"owner": str(raw.get("owner", "")),
				"wild_hp": _num(raw, "wild_hp", 1.0),
				"max_hp": _num(raw, "max_hp", 1.0),
				"palace": bool(raw.get("palace", false)),
				"base": bool(raw.get("base", false)),
			})
		loaded_parcels = true
		_rebuild_cell_map()

	if not loaded_parcels:
		# 舊存檔（v1/v2）：只有 owners（格→擁有者）。用它推導玩家擁有哪些格，
		# 再標回新生成的地盤塊，玩家不會因為改版而失去地盤。
		var saved: Variant = section.get("owners", {})
		var legacy_owned: Dictionary = {}
		if typeof(saved) == TYPE_DICTIONARY:
			for k: Variant in (saved as Dictionary).keys():
				if str((saved as Dictionary)[k]) == PLAYER_ID:
					legacy_owned[str(k)] = true
		elif typeof(saved) == TYPE_ARRAY:
			for item: Variant in (saved as Array):
				legacy_owned[str(item)] = true
		_generate_parcels()
		_rebuild_cell_map()
		for k: Variant in legacy_owned.keys():
			var parts: PackedStringArray = str(k).split(",")
			if parts.size() != 2:
				continue
			var p := parcel_at(int(parts[0]), int(parts[1]))
			if not p.is_empty() and not bool(p.get("base", false)) and not bool(p.get("palace", false)):
				p["owner"] = PLAYER_ID

	base_day = str(section.get("base_day", ""))
	base_runs_today = maxi(0, int(_num(section, "base_runs_today", 0.0)))

	# 活動次數：只有「同一天」的紀錄才有意義，跨日一律重來。
	activity_day = str(section.get("activity_day", ""))
	activity_runs.clear()
	if activity_day == _day_id():
		var saved_runs: Variant = section.get("activity_runs", {})
		if typeof(saved_runs) == TYPE_DICTIONARY:
			for key: Variant in (saved_runs as Dictionary).keys():
				activity_runs[str(key)] = maxi(0, int((saved_runs as Dictionary)[key]))
	else:
		activity_day = ""

	last_collect_ts = _num(section, "collect_ts", _now())

	# 賽季換了就把地圖重開（避免玩家繼承上一季的地盤）。
	# 注意：一定要「先結算舊賽季」再清地圖——玩家離線跨過季末時，
	# 他的地盤與排名就在存檔裡，先清掉就等於沒收他的賽季獎勵。
	var current_season := compute_season_index()
	if season_index != current_season:
		if not season_settled_flag:
			var report := _build_season_report()
			_apply_season_reward(report)
			last_season_report = report
			season_settled.emit(report)
		season_index = current_season
		season_settled_flag = false
		owners.clear()
		parcels.clear()
		cell_parcel.clear()
		rivals.clear()

	if owners.is_empty():
		_seed_start_area()
	elif rivals.is_empty():
		_spawn_rivals()

	territory_changed.emit()


func _seed_start_area() -> void:
	if parcels.is_empty():
		_generate_parcels()
	_rebuild_cell_map()

	# 玩家起始：把左上角那塊標成玩家的（不一定是 2×2，依地圖生成結果）。
	var seeded := false
	for dy in range(start_size):
		for dx in range(start_size):
			var x := start_x + dx
			var y := start_y + dy
			var p := parcel_at(x, y)
			if p.is_empty() or bool(p.get("base", false)) or bool(p.get("palace", false)):
				continue
			p["owner"] = PLAYER_ID
			p["wild_hp"] = float(p.get("max_hp", 1.0))
			seeded = true
	if not seeded and not parcels.is_empty():
		# 極端情況（起點剛好是基地／宮殿）：直接給第一塊普通地盤。
		for p: Dictionary in parcels:
			if not bool(p.get("palace", false)) and not bool(p.get("base", false)):
				p["owner"] = PLAYER_ID
				break

	_spawn_rivals()
	_sync_owners_from_parcels()
	last_collect_ts = _now()
	territory_changed.emit()


func _push_save_section() -> void:
	if _gm == null:
		return
	var parcel_rows: Array = []
	for p: Dictionary in parcels:
		var cells: Array = []
		for c: Vector2i in (p["cells"] as Array):
			cells.append([c.x, c.y])
		parcel_rows.append({
			"id": str(p.get("id", "")),
			"cells": cells,
			"rarity": str(p.get("rarity", "common")),
			"honor": int(p.get("honor_per_hour", 0)),
			"owner": str(p.get("owner", "")),
			"wild_hp": float(p.get("wild_hp", 1.0)),
			"max_hp": float(p.get("max_hp", 1.0)),
			"palace": bool(p.get("palace", false)),
			"base": bool(p.get("base", false)),
		})

	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"parcels": parcel_rows,
		"base_day": base_day,
		"base_runs_today": base_runs_today,
		"activity_day": activity_day,
		"activity_runs": activity_runs.duplicate(),
		"owners": owners.duplicate(),
		"rivals": rivals.duplicate(true),
		"season_index": season_index,
		"season_settled": season_settled_flag,
		"rivals_ts": rivals_last_expand_ts,
		"collect_ts": last_collect_ts,
	})


# ============================================================================
# 週期
# ============================================================================

var _tick_accum: float = 0.0


func _process(delta: float) -> void:
	# 賽季換季檢查每秒做一次就夠（不必每幀算日期）。
	_tick_accum += delta
	if _tick_accum < 1.0:
		return
	_tick_accum = 0.0

	var idx := compute_season_index()
	if idx != season_index:
		# 上一季還沒結算就先補結算，再清地圖開新季。
		# 順序很重要：先結算才有地盤可以算排名。
		if not season_settled_flag:
			var report := _build_season_report()
			_apply_season_reward(report)
			last_season_report = report
			season_settled.emit(report)
		season_index = idx
		season_settled_flag = false
		owners.clear()
		parcels.clear()
		cell_parcel.clear()
		rivals.clear()
		_seed_start_area()
		season_started.emit(season_index)

	# 對手擴張（在線時也慢慢長大）。
	var elapsed := _now() - rivals_last_expand_ts
	if elapsed >= rival_expansion_seconds:
		_expand_rivals(elapsed)
		rivals_last_expand_ts = _now()


# ============================================================================
# 小工具
# ============================================================================

func _now() -> float:
	# 一律走 GameManager 的 now_unix()：開發時的時間加速才會全系統一致。
	# GameManager 缺席（單獨測某系統）時退回系統時間。
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return Time.get_unix_time_from_system()


func _dict(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return value as Dictionary


func _num(source: Dictionary, key: Variant, fallback: float) -> float:
	var value: Variant = source.get(key, fallback)
	match typeof(value):
		TYPE_FLOAT, TYPE_INT:
			return float(value)
		TYPE_STRING:
			return float(str(value))
	return fallback
