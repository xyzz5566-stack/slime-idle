extends Node

## ============================================================================
## MiningSystem.gd — 挖礦系統（資料層）
## 建議 Autoload 名稱：MiningSystem（必須排在 GameManager 之後）
##
## 職責：
## 1. 維護 7 × 1000 的礦坑格子狀態（已挖 / 可挖 / 淺陰影 / 深陰影）。
## 2. 挖掘能量條（鎬子）、炸彈、鑽頭三種開採方式與其消耗。
## 3. 工具每日刷新、金幣加購（越買越貴）、關卡掉落（每日上限）。
## 4. 產出直接進 GameManager.inventory。
##
## 不含 UI。所有數值來自 res://data/mining.json。
##
## 格子狀態定義（依規格）：
##   DUG       已挖開，亮。
##   REACHABLE 可挖 —— 從起點 (3,0) 沿「已挖格」上下左右延伸可達的格。
##   SHALLOW   淺陰影 —— 緊鄰可挖格再往外一格；看得見輪廓但不能挖。
##   DEEP      深陰影 —— 其餘全部；連輪廓都看不出來。
## ============================================================================

signal mining_changed()
signal cell_dug(cells: Array)
signal energy_changed(current: int, maximum: int)
signal tools_changed(counts: Dictionary)
signal tool_bought(kind: String, count: int)
signal energy_full()
signal miner_changed(level: int, interval_seconds: float, yield_mult: float)
signal forge_changed(level: int, atk_bonus: int, crit_dmg_bonus: float)
signal ore_tier_changed(tier_id: String, name: String)
signal auto_progress_changed(pending: Dictionary, rate_per_hour: Dictionary)

const CONFIG_PATH: String = "res://data/mining.json"
const SAVE_SECTION_ID: String = "mining"

## 格子狀態
const STATE_DEEP: int = 0
const STATE_SHALLOW: int = 1
const STATE_REACHABLE: int = 2
const STATE_DUG: int = 3

const STATE_NAMES: Dictionary = {
	STATE_DEEP: "deep",
	STATE_SHALLOW: "shallow",
	STATE_REACHABLE: "reachable",
	STATE_DUG: "dug",
}

## 起點：頂部七格的正中央。
const START_X: int = 3
const START_Y: int = 0

var width: int = 7
var depth: int = 1000

## 已挖格：「x,y」→ true。用字典方便 O(1) 查詢；
## 存檔時轉成字串陣列（JSON 不支援非字串 key）。
var dug: Dictionary = {}

## 挖掘能量（鎬子）。以浮點保存，讓 12 小時的補充是連續的而不是跳階。
var energy: float = 60.0
var energy_max: float = 60.0
var energy_per_second: float = 60.0 / (12.0 * 3600.0)
var cost_per_dig: int = 1
var _last_energy_ts: float = 0.0

## 工具數量與價格參數
var tool_counts: Dictionary = {"bomb": 0, "drill": 0}
var tool_free: Dictionary = {"bomb": 5, "drill": 5}
var tool_base_price: Dictionary = {"bomb": 80, "drill": 150}
var tool_price_growth: Dictionary = {"bomb": 1.45, "drill": 1.6}
var tool_max_price: Dictionary = {"bomb": 5000, "drill": 9000}
var bomb_cross_reach: int = 2
var drill_depth: int = 8

## 碎岩層：整列都是空石，挖它不耗能量也不產礦（純粹加速向下）。
var rubble_percent: float = 0.18
## 視窗上移後，保留視窗上方幾列的挖礦紀錄。
var prune_rows_above: int = 8
## 自然掉落工具：每挖 N 格 / 每下降 M 列，先到就抽一次。
var tool_every_digs: int = 25
var tool_every_rows: int = 12
var tool_bomb_weight: float = 0.6
var _digs_since_tool: int = 0
var _rows_since_tool: int = 0
var _deepest_row_counted: int = 0

## 當天已加購次數（影響價格），與工具每日刷新共用 day_id
var day_id: String = ""
var bought_today: Dictionary = {"bomb": 0, "drill": 0}

## 關卡掉落
var drop_chance: float = 0.15
var drop_daily_cap: int = 10
var drops_today: int = 0

## 產出參數
var ore_base: int = 1
var ore_per_depth: int = 120
var deep_threshold: int = 500
var ore_deep_bonus: int = 2
var byproduct_chance: float = 0.18
var byproducts: Array[String] = ["ore"]

## --- 礦脈階級（10 階，依深度切換）----------------------------------------
var ore_tiers: Array[Dictionary] = []

## --- 礦工（自動掛機產出）--------------------------------------------------
var miner_level: int = 1
var miner_max_level: int = 20
var miner_base_interval: float = 30.0
var miner_interval_decay: float = 0.92
var miner_min_interval: float = 5.0
var miner_yield_bonus_per_level: float = 0.10
var miner_base_cost: Dictionary = {"gold": 200, "ore": 20}
var miner_cost_growth: float = 1.6

## --- 鍛造（永久 atk / crit_dmg）------------------------------------------
var forge_level: int = 0
var forge_max_level: int = 30
var forge_base_cost: Dictionary = {"gold": 150, "ore": 25}
var forge_cost_growth: float = 1.5
var forge_atk_per_level: int = 3
var forge_crit_dmg_per_level: float = 0.02

## --- 自動挖礦（離線只結算這條）-------------------------------------------
var auto_enabled: bool = true
var auto_base_ore_per_hour: float = 40.0
var auto_cap_hours: float = 12.0
var auto_last_ts: float = 0.0

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _reachable_cache: Dictionary = {}
var _cache_dirty: bool = true
var _initialized: bool = false


# ============================================================================
# 生命週期
# ============================================================================

func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_rng.randomize()
	_load_config()

	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _on_game_loaded)
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		# GameManager 可能已經先初始化完畢，補一次載入。
		if bool(_gm.call("is_game_ready")):
			_restore_from_save()

	_initialized = true


func _process(_delta: float) -> void:
	_tick_energy()


# ============================================================================
# 設定
# ============================================================================

func _load_config() -> void:
	if _gm == null:
		return

	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		push_warning("MiningSystem: 找不到 %s，使用預設值。" % CONFIG_PATH)
		return

	var grid: Dictionary = _dict(cfg, "grid")
	width = maxi(3, int(_num(grid, "width", width)))
	depth = maxi(10, int(_num(grid, "depth", depth)))

	var en: Dictionary = _dict(cfg, "energy")
	energy_max = maxf(1.0, _num(en, "max", energy_max))
	cost_per_dig = maxi(1, int(_num(en, "cost_per_dig", cost_per_dig)))
	var refill_hours := maxf(0.1, _num(en, "refill_hours", 12.0))
	energy_per_second = energy_max / (refill_hours * 3600.0)
	energy = energy_max

	var tools: Dictionary = _dict(cfg, "tools")
	for kind: String in ["bomb", "drill"]:
		var t: Dictionary = _dict(tools, kind)
		tool_counts[kind] = 0
		tool_free[kind] = maxi(0, int(_num(t, "daily_free", float(tool_free[kind]))))
		tool_base_price[kind] = maxi(1, int(_num(t, "base_price", float(tool_base_price[kind]))))
		tool_price_growth[kind] = maxf(1.0, _num(t, "price_growth", float(tool_price_growth[kind])))
		tool_max_price[kind] = maxi(1, int(_num(t, "max_price", float(tool_max_price[kind]))))
	bomb_cross_reach = maxi(1, int(_num(_dict(tools, "bomb"), "cross_reach", 2)))
	drill_depth = maxi(1, int(_num(_dict(tools, "drill"), "depth", 8)))

	rubble_percent = clampf(_num(grid, "rubble_percent", rubble_percent), 0.0, 0.9)
	prune_rows_above = maxi(0, int(_num(grid, "prune_rows_above_window", float(prune_rows_above))))

	var tg: Dictionary = _dict(cfg, "tool_gain")
	if not tg.is_empty():
		tool_every_digs = maxi(1, int(_num(tg, "every_digs", float(tool_every_digs))))
		tool_every_rows = maxi(1, int(_num(tg, "every_rows", float(tool_every_rows))))
		tool_bomb_weight = clampf(_num(tg, "bomb_weight", tool_bomb_weight), 0.0, 1.0)

	var sd: Dictionary = _dict(cfg, "stage_drop")
	drop_chance = clampf(_num(sd, "chance", drop_chance), 0.0, 1.0)
	drop_daily_cap = maxi(0, int(_num(sd, "daily_cap", float(drop_daily_cap))))

	var y: Dictionary = _dict(cfg, "yield")
	# base_ore 是新欄位名，舊存檔/舊 JSON 用 ore_base，兩者都吃。
	ore_base = maxi(0, int(_num(y, "base_ore", _num(y, "ore_base", 1))))
	ore_per_depth = maxi(1, int(_num(y, "ore_per_depth", 120)))
	deep_threshold = maxi(0, int(_num(y, "deep_threshold", 500)))
	ore_deep_bonus = maxi(0, int(_num(y, "ore_deep_bonus", 2)))
	byproduct_chance = clampf(_num(y, "byproduct_chance", 0.18), 0.0, 1.0)

	byproducts.clear()
	var list: Variant = y.get("byproducts", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			byproducts.append(str(item))

	_load_ore_tiers(cfg)
	_load_miner(cfg)
	_load_forge(cfg)
	_load_auto(cfg)


## 礦脈階級：依 min_depth 排序，最後一階之後全部算最後一階。
func _load_ore_tiers(cfg: Dictionary) -> void:
	ore_tiers.clear()
	var block: Dictionary = _dict(cfg, "ore_tiers")
	var list: Variant = block.get("tiers", [])
	if typeof(list) != TYPE_ARRAY:
		return
	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var t: Dictionary = item as Dictionary
		ore_tiers.append({
			"id": str(t.get("id", "tier")),
			"name": str(t.get("name", "礦脈")),
			"min_depth": maxi(0, int(_num(t, "min_depth", 0.0))),
			"ore_mult": maxf(0.0, _num(t, "ore_mult", 1.0)),
			"bonus": maxi(0, int(_num(t, "bonus", 0.0))),
			"color": str(t.get("color", "#c98a5b")),
		})
	ore_tiers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["min_depth"]) < int(b["min_depth"]))


func _load_miner(cfg: Dictionary) -> void:
	var m: Dictionary = _dict(cfg, "miner")
	if m.is_empty():
		return
	miner_max_level = maxi(1, int(_num(m, "max_level", float(miner_max_level))))
	miner_base_interval = maxf(1.0, _num(m, "base_interval_seconds", miner_base_interval))
	miner_interval_decay = clampf(_num(m, "interval_decay", miner_interval_decay), 0.1, 1.0)
	miner_min_interval = maxf(0.5, _num(m, "min_interval_seconds", miner_min_interval))
	miner_yield_bonus_per_level = maxf(0.0, _num(m, "yield_bonus_per_level", miner_yield_bonus_per_level))
	miner_cost_growth = maxf(1.01, _num(m, "cost_growth", miner_cost_growth))
	var base_cost: Variant = m.get("base_upgrade_cost", {})
	if typeof(base_cost) == TYPE_DICTIONARY:
		miner_base_cost = (base_cost as Dictionary).duplicate(true)


func _load_forge(cfg: Dictionary) -> void:
	var f: Dictionary = _dict(cfg, "forge")
	if f.is_empty():
		return
	forge_max_level = maxi(1, int(_num(f, "max_level", float(forge_max_level))))
	forge_cost_growth = maxf(1.01, _num(f, "cost_growth", forge_cost_growth))
	forge_atk_per_level = maxi(0, int(_num(f, "atk_per_level", float(forge_atk_per_level))))
	forge_crit_dmg_per_level = maxf(0.0, _num(f, "crit_dmg_per_level", forge_crit_dmg_per_level))
	var base_cost: Variant = f.get("base_cost", {})
	if typeof(base_cost) == TYPE_DICTIONARY:
		forge_base_cost = (base_cost as Dictionary).duplicate(true)


func _load_auto(cfg: Dictionary) -> void:
	var a: Dictionary = _dict(cfg, "auto")
	if a.is_empty():
		return
	auto_enabled = bool(a.get("enabled", auto_enabled))
	auto_base_ore_per_hour = maxf(0.0, _num(a, "base_ore_per_hour", auto_base_ore_per_hour))
	auto_cap_hours = maxf(0.1, _num(a, "cap_hours", auto_cap_hours))


# ============================================================================
# 礦脈 / 礦工 / 鍛造 / 自動產出（查詢）
# ============================================================================

## 指定深度落在哪個礦脈階級。沒有設定時回傳空字典（走舊制）。
func tier_at_depth(y: int) -> Dictionary:
	if ore_tiers.is_empty():
		return {}
	var found: Dictionary = ore_tiers[0]
	for t: Dictionary in ore_tiers:
		if y >= int(t["min_depth"]):
			found = t
		else:
			break
	return found


func tier_for_ore(ore_amount: int) -> Dictionary:
	# 保留給 UI：由礦石量回推大概階級沒有意義，這裡只回傳目前最深的。
	return tier_at_depth(get_deepest_dug())


## 目前礦脈（以最深已挖深度判定）。
func current_tier() -> Dictionary:
	return tier_at_depth(get_deepest_dug())


## 單格礦石量（含礦脈倍率）。tier 不明時走舊公式。
func ore_yield_at(y: int) -> int:
	var tier := tier_at_depth(y)
	var base := float(ore_base) + float(y / ore_per_depth)
	if y >= deep_threshold:
		base += float(ore_deep_bonus)
	if tier.is_empty():
		return maxi(1, int(base))
	var amount := base * float(tier["ore_mult"]) + float(tier["bonus"])
	return maxi(1, int(round(amount)))


func get_miner_interval() -> float:
	var interval := miner_base_interval * pow(miner_interval_decay, float(maxi(0, miner_level - 1)))
	return maxf(miner_min_interval, interval)


func get_miner_yield_mult() -> float:
	return 1.0 + miner_yield_bonus_per_level * float(maxi(0, miner_level - 1))


func get_miner_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(miner_cost_growth, float(maxi(0, miner_level - 1)))
	for key: Variant in miner_base_cost.keys():
		cost[str(key)] = int(round(_num(miner_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_miner() -> Dictionary:
	if miner_level >= miner_max_level:
		return {"ok": false, "reason": "礦工已滿級"}
	var cost := get_miner_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_miner() -> Dictionary:
	var check := can_upgrade_miner()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}

	miner_level += 1
	_gm.call("mark_dirty")
	miner_changed.emit(miner_level, get_miner_interval(), get_miner_yield_mult())
	mining_changed.emit()
	return {"ok": true, "level": miner_level}


func get_forge_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(forge_cost_growth, float(forge_level))
	for key: Variant in forge_base_cost.keys():
		cost[str(key)] = int(round(_num(forge_base_cost, key, 0.0) * factor))
	return cost


func get_forge_bonus() -> Dictionary:
	return {
		"attack": forge_atk_per_level * forge_level,
		"crit_dmg": forge_crit_dmg_per_level * float(forge_level),
	}


func can_upgrade_forge() -> Dictionary:
	if forge_level >= forge_max_level:
		return {"ok": false, "reason": "鍛造已滿級"}
	var cost := get_forge_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_forge() -> Dictionary:
	var check := can_upgrade_forge()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}

	forge_level += 1
	_gm.call("mark_dirty")
	var bonus := get_forge_bonus()
	forge_changed.emit(forge_level, int(bonus["attack"]), float(bonus["crit_dmg"]))
	mining_changed.emit()
	return {"ok": true, "level": forge_level}


## 自動挖礦每小時產出（含礦脈與礦工加成）。
func get_auto_rate_per_hour() -> Dictionary:
	if not auto_enabled or auto_base_ore_per_hour <= 0.0:
		return {}
	var tier := current_tier()
	var mult := 1.0
	if not tier.is_empty():
		mult *= float(tier["ore_mult"])
	mult *= get_miner_yield_mult()
	var ore_per_hour := int(round(auto_base_ore_per_hour * mult))
	if ore_per_hour <= 0:
		return {}
	return {"ore": ore_per_hour}


## 目前累積的可領自動產出（受 cap_hours 限制）。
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
		return {"ok": false, "reason": "還沒有自動產出"}
	if _gm != null:
		for key: Variant in pending.keys():
			_gm.call("add_resource", str(key), int(pending[key]))
	auto_last_ts = _now()
	_gm.call("mark_dirty")
	auto_progress_changed.emit({}, get_auto_rate_per_hour())
	mining_changed.emit()
	return {"ok": true, "gained": pending}


## 統一離線介面：只結算自動挖礦，不動鎬子能量與工具。
func process_offline_time(elapsed_seconds: float) -> Dictionary:
	if not auto_enabled or elapsed_seconds <= 0.0:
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


# ============================================================================
# 座標 / 狀態查詢
# ============================================================================

func key_of(x: int, y: int) -> String:
	return "%d,%d" % [x, y]


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and x < width and y >= 0 and y < depth


func is_dug(x: int, y: int) -> bool:
	return dug.has(key_of(x, y))


## 是否可挖：已挖的不算，必須連通到起點。
func is_reachable(x: int, y: int) -> bool:
	if not in_bounds(x, y) or is_dug(x, y):
		return false
	return _reachable().has(key_of(x, y))


## 接近可挖格再往外一格（看得見輪廓但挖不到）。
func is_shallow(x: int, y: int) -> bool:
	if not in_bounds(x, y) or is_dug(x, y) or is_reachable(x, y):
		return false
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var nx := x + dir.x
		var ny := y + dir.y
		if is_reachable(nx, ny):
			return true
	return false


func cell_state(x: int, y: int) -> int:
	if is_dug(x, y):
		return STATE_DUG
	if is_reachable(x, y):
		return STATE_REACHABLE
	if is_shallow(x, y):
		return STATE_SHALLOW
	return STATE_DEEP


func state_name(state: int) -> String:
	return str(STATE_NAMES.get(state, "deep"))


## 不快取整張圖，只快取「可達集合」；每次挖開後重算一次（O(格數)，上限 7000）。
func _reachable() -> Dictionary:
	if not _cache_dirty:
		return _reachable_cache

	var result: Dictionary = {}
	var queue: Array[Vector2i] = []

	# 起點本身：若還沒挖，它就是可挖格。
	var start_key := key_of(START_X, START_Y)
	if not dug.has(start_key):
		result[start_key] = true
		_cache_dirty = false
		_reachable_cache = result
		return result

	# 從每個已挖格往外擴散一格。
	for dk: Variant in dug.keys():
		var parts: PackedStringArray = str(dk).split(",")
		if parts.size() != 2:
			continue
		var cx := int(parts[0])
		var cy := int(parts[1])
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			queue.append(Vector2i(cx + dir.x, cy + dir.y))

	for cell: Vector2i in queue:
		if not in_bounds(cell.x, cell.y):
			continue
		if dug.has(key_of(cell.x, cell.y)):
			continue
		result[key_of(cell.x, cell.y)] = true

	_cache_dirty = false
	_reachable_cache = result
	return result


# ============================================================================
# 能量
# ============================================================================

func get_energy() -> int:
	return int(floor(energy))


func get_energy_max() -> int:
	return int(round(energy_max))


func get_energy_ratio() -> float:
	if energy_max <= 0.0:
		return 1.0
	return clampf(energy / energy_max, 0.0, 1.0)


## 距離回滿還有幾秒（給 UI 顯示倒數）。
func seconds_to_full() -> int:
	if energy >= energy_max or energy_per_second <= 0.0:
		return 0
	return int(ceil((energy_max - energy) / energy_per_second))


func _tick_energy() -> void:
	if energy >= energy_max:
		_last_energy_ts = _now()
		return
	var now := _now()
	var elapsed := now - _last_energy_ts
	if elapsed <= 0.0:
		_last_energy_ts = now
		return
	if elapsed > 3600.0 * 24.0 * 30.0:
		# 時間跳太大（改手機時間）就當作剛補滿，不給暴利。
		elapsed = 0.0
	energy = minf(energy_max, energy + elapsed * energy_per_second)
	_last_energy_ts = now


# ============================================================================
# 挖掘
# ============================================================================

## 這一格是不是碎岩（空石）。用座標決定，不存狀態：同一格永遠是同一種，
## 存檔不需要記，也不會因為重開遊戲整層石頭變樣。
func is_rubble(x: int, y: int) -> bool:
	if rubble_percent <= 0.0:
		return false
	if not in_bounds(x, y):
		return false
	var h := (x * 7919 + y * 104729) ^ (y * 2654435761)
	h = absi(h) % 1000
	return float(h) / 1000.0 < rubble_percent


## 挖單一格。回傳 {ok, reason?, gained: {資源: 數量}, cells: [[x,y],...], rubble, free}
func dig_cell(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {"ok": false, "reason": "超出範圍"}
	if is_dug(x, y):
		return {"ok": false, "reason": "這一格已經挖過了"}
	if not is_reachable(x, y):
		return {"ok": false, "reason": "還挖不到這裡"}

	var rubble := is_rubble(x, y)
	_tick_energy()
	# 碎岩是空石：不用鎬子力氣，點一下就過，玩家能快速往下。
	if not rubble:
		if energy < float(cost_per_dig):
			return {"ok": false, "reason": "鎬子沒力了，等它回復"}
		energy = maxf(0.0, energy - float(cost_per_dig))

	var gained := _harvest_cells([Vector2i(x, y)])
	if not rubble:
		_tick_tool_gain(1, 0)
	energy_changed.emit(get_energy(), get_energy_max())
	mining_changed.emit()
	return {"ok": true, "gained": gained, "cells": [[x, y]], "rubble": rubble, "free": rubble}


## 工具自然掉落：挖 N 格或下降 M 列觸發，兩者共用同一個池（炸彈/鑽頭）。
func _tick_tool_gain(digs: int, rows: int) -> void:
	_digs_since_tool += digs
	var deepest := get_deepest_dug()
	var dropped_rows := 0
	if deepest > _deepest_row_counted:
		dropped_rows = deepest - _deepest_row_counted
		_deepest_row_counted = deepest
	_rows_since_tool += maxi(0, dropped_rows)

	if _digs_since_tool < tool_every_digs and _rows_since_tool < tool_every_rows:
		return

	_digs_since_tool = 0
	_rows_since_tool = 0
	var kind := "bomb" if _rng.randf() < tool_bomb_weight else "drill"
	tool_counts[kind] = int(tool_counts.get(kind, 0)) + 1
	tools_changed.emit(tool_counts.duplicate())
	tool_bought.emit(kind, int(tool_counts[kind]))


## 炸彈只能炸在「陰影」（還沒挖開）的格子；已經挖過的地方不能再炸。
## 目的：炸彈是開圖工具，不是清場工具。
func can_bomb_at(x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return false
	if is_dug(x, y):
		return false
	return true


## 炸彈：中心 3×3 九宮格 ∪ 中心十字 ±cross_reach。只能丟在陰影處。
func use_bomb(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {"ok": false, "reason": "超出範圍"}
	if is_dug(x, y):
		return {"ok": false, "reason": "這裡已經挖開了，炸彈只能炸陰影"}
	if int(tool_counts.get("bomb", 0)) <= 0:
		return {"ok": false, "reason": "沒有炸彈了"}

	var targets: Array[Vector2i] = []
	# 九宮格
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			targets.append(Vector2i(x + dx, y + dy))
	# 十字延伸
	for step in range(1, bomb_cross_reach + 1):
		targets.append(Vector2i(x + step, y))
		targets.append(Vector2i(x - step, y))
		targets.append(Vector2i(x, y + step))
		targets.append(Vector2i(x, y - step))

	var unique: Array[Vector2i] = []
	var seen: Dictionary = {}
	for cell: Vector2i in targets:
		if not in_bounds(cell.x, cell.y):
			continue
		var k := key_of(cell.x, cell.y)
		if seen.has(k):
			continue
		seen[k] = true
		unique.append(cell)

	tool_counts["bomb"] = int(tool_counts["bomb"]) - 1
	var gained := _harvest_cells(unique)
	tools_changed.emit(tool_counts.duplicate())
	mining_changed.emit()
	return {
		"ok": true,
		"gained": gained,
		"cells": _cells_to_arrays(unique),
		"remaining": int(tool_counts["bomb"]),
	}


## 鑽頭起鑽點：這一欄「已挖到的最深處 +1」與視窗頂端取較深者。
## 玩家往上捲看歷史時按鑽頭，不會把鑽頭浪費在早就挖過的格子裡。
func drill_start_y(x: int, top_y: int) -> int:
	var start_y := maxi(0, top_y)
	# 只掃這一欄的已知格（dug 最多幾千筆），不要硬跑 0..depth。
	for key: Variant in dug.keys():
		var parts: PackedStringArray = str(key).split(",")
		if parts.size() != 2 or int(parts[0]) != x:
			continue
		start_y = maxi(start_y, int(parts[1]) + 1)
	return start_y


## 鑽頭：由目前最深處往下貫穿同欄 depth 格（不是從視窗頂端，
## 這樣往上捲看歷史時按鑽頭，不會把錢鑽進早就挖過的洞裡）。
func use_drill(x: int, top_y: int) -> Dictionary:
	if x < 0 or x >= width:
		return {"ok": false, "reason": "超出範圍"}
	if int(tool_counts.get("drill", 0)) <= 0:
		return {"ok": false, "reason": "沒有鑽頭了"}

	var start_y := drill_start_y(x, top_y)
	var targets: Array[Vector2i] = []
	for i in range(drill_depth):
		var y := start_y + i
		if y >= depth:
			break
		targets.append(Vector2i(x, y))

	tool_counts["drill"] = int(tool_counts["drill"]) - 1
	var gained := _harvest_cells(targets)
	tools_changed.emit(tool_counts.duplicate())
	mining_changed.emit()
	return {
		"ok": true,
		"gained": gained,
		"cells": _cells_to_arrays(targets),
		"remaining": int(tool_counts["drill"]),
	}


## 把一批格子標記為已挖並結算產出（已挖過的不重複給）。
func _harvest_cells(cells: Array) -> Dictionary:
	var gained: Dictionary = {}
	var cleared: Array = []

	for cell: Vector2i in cells:
		if not in_bounds(cell.x, cell.y):
			continue
		var k := key_of(cell.x, cell.y)
		if dug.has(k):
			continue
		dug[k] = true
		cleared.append(cell)

		# 礦石：基礎 + 深度遞增 + 深層加成，再乘上礦脈階級倍率。
		var ore := ore_yield_at(cell.y)
		_add_gain(gained, "ore", ore)

		# 副產物
		if not byproducts.is_empty() and _rng.randf() < byproduct_chance:
			var pick: String = byproducts[_rng.randi_range(0, byproducts.size() - 1)]
			_add_gain(gained, pick, 1)

	_cache_dirty = true
	_apply_gain(gained)

	if not cleared.is_empty():
		cell_dug.emit(_cells_to_arrays(cleared))
	return gained


## 視窗已經捲到很下面時，把遠在上方的挖礦紀錄忘掉：
## 它們不再影響可達性（相鄰列仍保留），但會讓 dug 字典無限膨脹。
func prune_above(top_y: int) -> void:
	var keep_from := maxi(0, top_y - prune_rows_above)
	if keep_from <= 0:
		return
	var removed := false
	for k: Variant in dug.keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		if int(parts[1]) < keep_from:
			dug.erase(k)
			removed = true
	if removed:
		_cache_dirty = true
		_reachable_cache = {}


## 由 UI 在捲動視窗時呼叫：只保留視窗上方的挖礦紀錄。
## 不能依「最深」自動砍——那會把玩家真的挖過的上層格子誤刪，
## 造成可達性計算改變（測試抓到的 bug）。
func prune_for_window(top_y: int) -> void:
	prune_above(top_y)


func _add_gain(gained: Dictionary, key: String, amount: int) -> void:
	if amount <= 0:
		return
	gained[key] = int(gained.get(key, 0)) + amount


func _apply_gain(gained: Dictionary) -> void:
	if _gm == null:
		return
	# 礦坑只產礦石；跨區資源由 ResourceDB 擋掉（見 data/resource_rules.json）。
	for key: Variant in gained.keys():
		_gm.call("add_resource_from", "mining", str(key), int(gained[key]))


func _cells_to_arrays(cells: Array) -> Array:
	var out: Array = []
	for cell: Vector2i in cells:
		out.append([cell.x, cell.y])
	return out


# ============================================================================
# 工具：每日刷新 / 加購
# ============================================================================

func get_tool_count(kind: String) -> int:
	return int(tool_counts.get(kind, 0))


## 今天第 n 次購買的價格（n 從 0 起算）。
func get_tool_price(kind: String) -> int:
	var base := float(tool_base_price.get(kind, 100))
	var growth := float(tool_price_growth.get(kind, 1.5))
	var bought := int(bought_today.get(kind, 0))
	var price := base * pow(growth, float(bought))
	return int(min(ceil(price), float(tool_max_price.get(kind, 99999))))


func buy_tool(kind: String) -> Dictionary:
	if not tool_counts.has(kind):
		return {"ok": false, "reason": "未知工具"}
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}

	_ensure_day()
	var price := get_tool_price(kind)
	if not bool(_gm.call("spend_resource", "gold", price)):
		return {"ok": false, "reason": "金幣不足（需要 %d）" % price}

	tool_counts[kind] = int(tool_counts.get(kind, 0)) + 1
	bought_today[kind] = int(bought_today.get(kind, 0)) + 1
	tools_changed.emit(tool_counts.duplicate())
	tool_bought.emit(kind, int(tool_counts[kind]))
	return {"ok": true, "count": int(tool_counts[kind]), "paid": price}


## 每天刷新：免費額度直接補滿到 daily_free（不累積昨天的），
## 加購的數量會保留（那是花金幣買的）。
func _ensure_day() -> void:
	var today := _day_id()
	if day_id == today:
		return
	day_id = today
	for kind: String in tool_counts.keys():
		var free := int(tool_free.get(kind, 0))
		var owned := int(tool_counts.get(kind, 0))
		# 「已擁有的免費額」= 上次刷新後的免費量；這裡簡化為：
		# 若目前數量低於免費額，補到免費額。
		if owned < free:
			tool_counts[kind] = free
	bought_today = {"bomb": 0, "drill": 0}
	drops_today = 0
	tools_changed.emit(tool_counts.duplicate())


# ============================================================================
# 關卡掉落
# ============================================================================

## 由 BattleSystem / StageSystem 在通關後呼叫。
func roll_stage_drop() -> Dictionary:
	_ensure_day()
	if drops_today >= drop_daily_cap:
		return {"ok": false, "reason": "今日掉落已達上限"}
	if _rng.randf() >= drop_chance:
		return {"ok": false, "reason": "沒有掉落"}

	var kind := "bomb" if _rng.randf() < 0.5 else "drill"
	tool_counts[kind] = int(tool_counts.get(kind, 0)) + 1
	drops_today += 1
	tools_changed.emit(tool_counts.duplicate())
	return {"ok": true, "kind": kind, "count": int(tool_counts[kind])}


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

	dug.clear()
	var saved_dug: Variant = section.get("dug", [])
	if typeof(saved_dug) == TYPE_ARRAY:
		for item: Variant in (saved_dug as Array):
			dug[str(item)] = true
	_cache_dirty = true

	_digs_since_tool = maxi(0, int(_num(section, "digs_since_tool", 0.0)))
	_rows_since_tool = maxi(0, int(_num(section, "rows_since_tool", 0.0)))
	_deepest_row_counted = int(_num(section, "deepest_counted", -1.0))
	if _deepest_row_counted < 0:
		_deepest_row_counted = get_deepest_dug()

	energy = clampf(_num(section, "energy", energy_max), 0.0, energy_max)
	_last_energy_ts = _num(section, "energy_ts", _now())

	miner_level = clampi(int(_num(section, "miner_level", float(miner_level))), 1, miner_max_level)
	forge_level = clampi(int(_num(section, "forge_level", float(forge_level))), 0, forge_max_level)
	auto_last_ts = _num(section, "auto_ts", _now())
	if auto_last_ts <= 0.0:
		auto_last_ts = _now()

	for kind: String in tool_counts.keys():
		tool_counts[kind] = maxi(0, int(_num(section, "tool_" + kind, float(tool_free.get(kind, 0)))))

	day_id = str(section.get("day_id", ""))
	drops_today = maxi(0, int(_num(section, "drops_today", 0.0)))
	var saved_bought: Variant = section.get("bought_today", {})
	if typeof(saved_bought) == TYPE_DICTIONARY:
		for kind: Variant in (saved_bought as Dictionary).keys():
			bought_today[str(kind)] = int(_num(saved_bought, kind, 0.0))

	# 首次啟動：免費額度直接發下來。
	if day_id.is_empty():
		day_id = _day_id()
		for kind: String in tool_counts.keys():
			tool_counts[kind] = maxi(int(tool_counts[kind]), int(tool_free.get(kind, 0)))

	# 離線期間的能量補充
	var now := _now()
	var elapsed := now - _last_energy_ts
	if elapsed > 0.0:
		if elapsed > 3600.0 * 24.0 * 30.0:
			elapsed = 0.0
		energy = minf(energy_max, energy + elapsed * energy_per_second)
	_last_energy_ts = now

	_ensure_day()
	mining_changed.emit()
	energy_changed.emit(get_energy(), get_energy_max())
	tools_changed.emit(tool_counts.duplicate())
	miner_changed.emit(miner_level, get_miner_interval(), get_miner_yield_mult())
	var forge_bonus := get_forge_bonus()
	forge_changed.emit(forge_level, int(forge_bonus["attack"]), float(forge_bonus["crit_dmg"]))


func _push_save_section() -> void:
	if _gm == null:
		return

	var dug_list: Array = []
	for k: Variant in dug.keys():
		dug_list.append(str(k))

	var payload := {
		"dug": dug_list,
		"digs_since_tool": _digs_since_tool,
		"rows_since_tool": _rows_since_tool,
		"deepest_counted": _deepest_row_counted,
		"energy": energy,
		"energy_ts": _last_energy_ts,
		"day_id": day_id,
		"drops_today": drops_today,
		"bought_today": bought_today.duplicate(),
		"miner_level": miner_level,
		"forge_level": forge_level,
		"auto_ts": auto_last_ts,
	}
	for kind: String in tool_counts.keys():
		payload["tool_" + kind] = int(tool_counts.get(kind, 0))

	_gm.call("set_save_section", SAVE_SECTION_ID, payload)


# ============================================================================
# 進度查詢（給 UI 顯示成就／統計）
# ============================================================================

func get_dug_count() -> int:
	return dug.size()


func get_total_cells() -> int:
	return width * depth


func get_deepest_dug() -> int:
	var deepest := -1
	for k: Variant in dug.keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		deepest = maxi(deepest, int(parts[1]))
	return deepest


# ============================================================================
# 小工具
# ============================================================================

func _now() -> float:
	# 一律走 GameManager 的 now_unix()：開發時的時間加速才會全系統一致。
	# GameManager 缺席（單獨測某系統）時退回系統時間。
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return Time.get_unix_time_from_system()


func _day_id() -> String:
	var date := Time.get_datetime_dict_from_unix_time(int(_now()))
	return "%04d-%02d-%02d" % [int(date["year"]), int(date["month"]), int(date["day"])]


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
