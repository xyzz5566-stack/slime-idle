extends Node

## ============================================================================
## MiningSystem.gd — 挖礦系統（v2：單一礦石 + 稀有度 + 無限深）
##
## v2 改版要點：
##   1. 「礦石」是唯一最終產物；挖到的稀有礦種只是倍率標籤（煤炭1/鐵5/金8/
##      鑽10/祕銀18/星塵30），不新增資源 id。
##   2. 移除「礦脈」與「上下層」概念。每列 7 格，固定至少 2 格泥土（無產出），
##      剩下 5 格擲類型：礦脈 / 硬岩石（耗 3 下）/ 黑曜石（鎬子挖不動）。
##   3. 地圖用 (seed, x, y) 決定性生成，所以「不用存整張圖」——永久不重置、
##      無限向下，存檔只要 7 個欄位深度 + seed。
##   4. 只能向下：每一欄各自往下推進；玩家選的是「這一輪挖哪一欄」。
##      不能往回爬，所以沒有回頭路，越挖越深的累積感是真的。
##   5. 稀有度隨深度上升但每階有硬上限（見 data/ore_tiers.json），
##      所以無限深不會變成無限收益。
##
## 全部數值來自 data/ore_tiers.json 與 data/mine_cells.json（MineData）。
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

## v2.1：全場共用同一個深度。
## 畫面固定顯示 7 欄 × VISIBLE_ROWS 列；map_top 是目前視窗最上面那一列的
## 世界座標。玩家在視窗內自由探索，只有挖到「最下面那一列」時整個視窗才往下推。
var map_top: int = 0
## 這一輪視窗內已挖開的格子（世界座標 "x,y"）。只保留視窗內的量，不會膨脹。
var dug: Dictionary = {}
## 決定性生成用的種子：同一組 (seed, x, y) 永遠長出同樣的格子。
var mine_seed: int = 0
## 歷史最深（給成就系統用）。
var max_depth_reached: int = 0
## 鎬子命名表：[{min_depth, name}]，依最深深度換名字（純顯示）。
var pickaxe_tiers: Array[Dictionary] = []
## 歷史累計挖到的礦石（掛機頁顯示）。
var total_ore_mined: int = 0
## 曾經挖到過的礦階 id（圖鑑永久解鎖）。
var mined_tiers: Array[String] = []
## 保底進度：tier_id -> true 表示這一階的「保底深度」已經兌現過了。
## 每階只保底一次（pity_depth 那一列），否則深層就變成無限白給。
var pity_hit: Dictionary = {}

var width: int = 7
## 名義上的深度上限，只做陣列保護；實際上玩家永遠挖不到（無限深）。
var depth: int = 1 << 30

## 挖掘能量（鎬子）。以浮點保存，讓 12 小時的補充是連續的而不是跳階。
var energy: float = 150.0
var energy_max: float = 150.0
var energy_per_second: float = 150.0 / (8.0 * 3600.0)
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
## 視窗高度（列）。最下面那一列是「推進列」：挖到它就整體往下。
var visible_rows: int = 8

## 自然掉落工具：每挖 N 格 / 每下降 M 列，先到就抽一次。
var tool_every_digs: int = 25
var tool_every_rows: int = 12
var tool_bomb_weight: float = 0.6
var _digs_since_tool: int = 0
var _rows_since_tool: int = 0

## 當天已加購次數（影響價格），與工具每日刷新共用 day_id
var day_id: String = ""
var bought_today: Dictionary = {"bomb": 0, "drill": 0}

## 關卡掉落
var drop_chance: float = 0.15
var drop_daily_cap: int = 10
var drops_today: int = 0

## 鎬子能量補充：每日金幣限購 5 次，之後愛心幣接續（價格見 RefillShop）。
## 每次固定補 10 點能量 —— 不補滿，否則每天買 5 次就能無限挖。
var refill_bought_today: int = 0
const REFILL_AMOUNT: int = 10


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
	depth = maxi(10, int(_num(grid, "depth", depth)))

	# v2：每列結構（寬度／保底泥土）與鎬子池改由 MineData 提供。
	var md := _mine_data()
	if md != null:
		width = maxi(3, int(md.get("row_width")))
		visible_rows = maxi(3, int(md.get("visible_rows")))
		energy_max = maxf(1.0, float(md.get("energy_max")))
		energy_per_second = float(md.call("energy_per_second"))
	else:
		var en: Dictionary = _dict(cfg, "energy")
		energy_max = maxf(1.0, _num(en, "max", energy_max))
		var refill_hours := maxf(0.1, _num(en, "refill_hours", 8.0))
		energy_per_second = energy_max / (refill_hours * 3600.0)
	cost_per_dig = 1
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


	var tg: Dictionary = _dict(cfg, "tool_gain")
	if not tg.is_empty():
		tool_every_digs = maxi(1, int(_num(tg, "every_digs", float(tool_every_digs))))
		tool_every_rows = maxi(1, int(_num(tg, "every_rows", float(tool_every_rows))))
		tool_bomb_weight = clampf(_num(tg, "bomb_weight", tool_bomb_weight), 0.0, 1.0)

	var sd: Dictionary = _dict(cfg, "stage_drop")
	drop_chance = clampf(_num(sd, "chance", drop_chance), 0.0, 1.0)
	drop_daily_cap = maxi(0, int(_num(sd, "daily_cap", float(drop_daily_cap))))

	_load_pickaxe_names(cfg)
	_load_miner(cfg)
	_load_forge(cfg)
	_load_auto(cfg)


func _load_pickaxe_names(cfg: Dictionary) -> void:
	var pn: Dictionary = _dict(cfg, "pickaxe_names")
	if pn.is_empty():
		return
	var list: Variant = pn.get("tiers", [])
	if typeof(list) != TYPE_ARRAY:
		return
	pickaxe_tiers.clear()
	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = item as Dictionary
		var name := str(row.get("name", "")).strip_edges()
		if name.is_empty():
			continue
		pickaxe_tiers.append({
			"min_depth": maxi(0, int(_num(row, "min_depth", 0.0))),
			"name": name,
		})
	pickaxe_tiers.sort_custom(func(a, b): return int(a["min_depth"]) < int(b["min_depth"]))


## 目前該用哪一把鎬。看的是「已到達的最深深度」，不是能量條。
## 挖到新礦脈層的同時工具也換名字，玩家會覺得自己真的往下推進了。
func get_pickaxe_name() -> String:
	if pickaxe_tiers.is_empty():
		return "鎬子"
	var depth := maxi(get_deepest_dug(), max_depth_reached)
	var name := str(pickaxe_tiers[0]["name"]) if not pickaxe_tiers.is_empty() else "鎬子"
	for row: Dictionary in pickaxe_tiers:
		if depth >= int(row["min_depth"]):
			name = str(row["name"])
		else:
			break
	return name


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

## 這一格長什麼（決定性生成）。回傳 mine_cells.json 的 cell 定義 + 礦種。
## 同一組 (mine_seed, x, y) 永遠得到同樣結果 → 存檔不用記整張圖。
func cell_at(x: int, y: int) -> Dictionary:
	# 地圖生成跟視窗無關：任何世界座標都要能算（UI 預覽、存檔重建都會用到）。
	if x < 0 or x >= width or y < 0:
		return {}
	var md := _mine_data()
	if md == null:
		return {}

	# 1) 這一列哪幾格是「保底泥土」：用列種子決定，每列固定 N 格。
	var dirt_slots := _dirt_columns(x, y)

	# 2) 不是泥土格才有機會是礦脈 / 硬岩 / 黑曜石。
	if dirt_slots:
		var dirt: Dictionary = md.call("cell_by_id", "dirt") as Dictionary
		return {"cell": dirt, "tier": {}}

	var rng := _cell_rng(x, y)
	var roll := rng.randf()
	var acc := 0.0
	var picked: Dictionary = {}
	var cells: Array = md.get("cells") as Array
	for c: Dictionary in cells:
		var chance := float(c.get("chance", 0.0))
		if chance <= 0.0:
			continue
		acc += chance
		if roll <= acc:
			picked = c
			break
	if picked.is_empty():
		picked = md.call("cell_by_id", "vein") as Dictionary

	var out := {"cell": picked, "tier": {}}
	if bool(picked.get("yield", false)):
		out["tier"] = md.call("roll_tier", y, rng) as Dictionary
	return out


## 這一列裡哪幾欄是保底泥土。用列種子洗牌，每列固定 guaranteed_dirt 格。
func _dirt_columns(x: int, y: int) -> bool:
	var md := _mine_data()
	if md == null:
		return false
	var count := int(md.get("guaranteed_dirt"))
	if count <= 0:
		return false
	if count >= width:
		return true
	var rng := RandomNumberGenerator.new()
	rng.seed = _hash(mine_seed, 7001, y)
	var order: Array[int] = []
	for i: int in range(width):
		order.append(i)
	# 洗牌（Fisher-Yates），取前 count 欄當泥土。
	for i: int in range(width - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[j]
		order[j] = tmp
	for i: int in range(count):
		if order[i] == x:
			return true
	return false


func _cell_rng(x: int, y: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _hash(mine_seed, x * 31 + y * 7919, y)
	return rng


func _hash(a: int, b: int, c: int) -> int:
	var h: int = a * 2654435761 + b * 40503 + c * 2246822519
	h = h ^ (h >> 13)
	h = h * 1274126177
	return absi(h ^ (h >> 16))


## 目前視窗最下面那一列的世界座標（推進列）。
func bottom_row() -> int:
	return map_top + visible_rows - 1


## 目前到達的深度（給 UI 顯示）。
func get_deepest_dug() -> int:
	return map_top + visible_rows - 1


func current_depth() -> int:
	return get_deepest_dug()


## 目前深度對應的礦種（取推進列附近）。
func current_tier() -> Dictionary:
	var md := _mine_data()
	if md == null:
		return {}
	return md.call("tier_for_depth", get_deepest_dug()) as Dictionary


## 這一格可不可以挖：在視窗內、還沒挖過，而且上下左右任一面已經挖開
## （最上排視為已連通）。
## 為什麼改成十字判定：舊規則只看「上面那格」，玩家挖出一條斜口後明明旁邊
## 就是空的卻點不動，很像壞掉。現在只要有一面通就能繼續推進。
func can_dig(x: int, y: int) -> bool:
	if x < 0 or x >= width:
		return false
	if y < map_top or y > bottom_row():
		return false
	if is_dug(x, y):
		return false
	if y == map_top:
		return true
	return _has_dug_neighbor(x, y)


## 四個正方向是否至少有一個已經挖開。
func _has_dug_neighbor(x: int, y: int) -> bool:
	if is_dug(x - 1, y) or is_dug(x + 1, y):
		return true
	if is_dug(x, y - 1) or is_dug(x, y + 1):
		return true
	return false


func is_dug(x: int, y: int) -> bool:
	return dug.has("%d,%d" % [x, y])


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and x < width and y >= map_top and y <= bottom_row()


## 單格礦石量：礦脈格才產出，數量由礦種決定。
func ore_yield_at(x: int, y: int) -> int:
	var info := cell_at(x, y)
	if info.is_empty():
		return 0
	var tier: Dictionary = info.get("tier", {}) as Dictionary
	if tier.is_empty():
		return 0
	return maxi(1, int(tier.get("ore", 1)))


func get_miner_interval() -> float:
	var interval := miner_base_interval * pow(miner_interval_decay, float(maxi(0, miner_level - 1)))
	return maxf(miner_min_interval, interval)


## 黃金時間系統（選用；測試專案可能沒有這個 autoload）。
func _fever() -> Node:
	return get_node_or_null("/root/FeverSystem")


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
	# 自動產出以「目前深度最可能的礦種」估產量，再乘礦工加成。
	var tier := current_tier()
	var mult := 1.0
	if not tier.is_empty():
		mult *= maxf(1.0, float(tier.get("ore", 1))) * 0.35
	mult *= get_miner_yield_mult()
	mult *= _auto_privilege_mult()
	var ore_per_hour := int(round(auto_base_ore_per_hour * mult))
	if ore_per_hour <= 0:
		return {}
	return {"ore": ore_per_hour}


## 自動作業分級倍率（免費 1.0／特權 6.0）。沒有特權系統時回 1.0。
func _auto_privilege_mult() -> float:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return 1.0
	return float(priv.call("auto_speed_multiplier"))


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
	# 自動作業分級：離線套用與否由 privilege 決定（免費版預設仍給基礎產出）。
	if not _offline_auto_allowed():
		return {}

	var rate := get_auto_rate_per_hour()
	if rate.is_empty():
		return {}

	var hours := minf(elapsed_seconds / 3600.0, auto_cap_hours)
	var out: Dictionary = {}
	# 圖鑑套裝的產出加成：離線也要吃，否則「掛機」反而比手動少。
	var codex_mult := 1.0
	if _gm != null and _gm.has_method("codex_yield_mult"):
		codex_mult = float(_gm.call("codex_yield_mult", "mine"))
	for key: Variant in rate.keys():
		var amount := int(floor(float(rate[key]) * hours))
		if amount > 0:
			out[str(key)] = int(round(float(amount) * codex_mult))
	return out


## 這一層特權能不能離線套用自動產出（沒有特權系統時視為可以）。
func _offline_auto_allowed() -> bool:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return true
	return bool(priv.call("supports_offline_auto"))


# ============================================================================
# 座標 / 狀態查詢
# ============================================================================

## 給 UI 用的格子狀態。
##   DUG       已挖開（空洞）
##   REACHABLE 現在可以點
##   DEEP      還在石頭裡（看得到但不能點）
func cell_state(x: int, y: int) -> int:
	if is_dug(x, y):
		return STATE_DUG
	if can_dig(x, y):
		return STATE_REACHABLE
	return STATE_DEEP


func state_name(state: int) -> String:
	return str(STATE_NAMES.get(state, "deep"))


## 給 UI 用：這一格是不是黑曜石（鎬子挖不動，要炸彈／鑽頭）。
func cell_is_obsidian(x: int, y: int) -> bool:
	var info := cell_at(x, y)
	if info.is_empty():
		return false
	var c: Dictionary = info.get("cell", {}) as Dictionary
	return str(c.get("id", "")) == "obsidian"


## 給 UI 用：這一格的礦種（沒有產出回空 dict）。
func cell_tier(x: int, y: int) -> Dictionary:
	var info := cell_at(x, y)
	if info.is_empty():
		return {}
	return info.get("tier", {}) as Dictionary


## 給 UI 用：這一格會不會產礦。
func cell_yields(x: int, y: int) -> bool:
	var info := cell_at(x, y)
	if info.is_empty():
		return false
	return bool((info.get("cell", {}) as Dictionary).get("yield", false))


## 給 UI 用：這一格是不是驚喜方塊（回傳 gold_bag / mystery_chest / heart_crystal / ""）。
func cell_special(x: int, y: int) -> String:
	var info := cell_at(x, y)
	if info.is_empty():
		return ""
	return str((info.get("cell", {}) as Dictionary).get("special", ""))


## 給 UI 用：這一格顯示的顏色（稀有度顏色 or 格子顏色）。
func cell_color(x: int, y: int) -> String:
	var info := cell_at(x, y)
	if info.is_empty():
		return "#12222e"
	var tier: Dictionary = info.get("tier", {}) as Dictionary
	if not tier.is_empty():
		return str(tier.get("color", "#8fd8e8"))
	var c: Dictionary = info.get("cell", {}) as Dictionary
	return str(c.get("color", "#4b5563"))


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

## 挖單一格。挖到「推進列（最下面那一列）」時，整個視窗往下推一列。
## 回傳 {ok, reason?, gained, cell, tier, need_bomb, scrolled}
func dig_cell(x: int, y: int) -> Dictionary:
	if x < 0 or x >= width:
		return {"ok": false, "reason": "超出範圍"}
	if y < map_top or y > bottom_row():
		return {"ok": false, "reason": "超出範圍"}
	if is_dug(x, y):
		return {"ok": false, "reason": "這一格已經挖過了"}
	if not can_dig(x, y):
		return {"ok": false, "reason": "要先挖開上面那一格"}

	var info := cell_at(x, y)
	if info.is_empty():
		return {"ok": false, "reason": "資料未就緒"}
	var cell: Dictionary = info.get("cell", {}) as Dictionary
	var cell_id := str(cell.get("id", ""))
	var raw_cost := int(cell.get("dig_cost", cost_per_dig))

	# 黑曜石：鎬子挖不動，提示改用炸彈／鑽頭。
	if raw_cost < 0:
		return {
			"ok": false,
			"reason": "黑曜石太硬，鎬子挖不動（用炸彈或鑽頭）",
			"need_bomb": true,
			"cell": cell_id,
		}
	# 每次挖開新格子至少扣 1 點鎬子：資料表若把 dig_cost 寫成 0（泥土／礦脈）
	# 就會出現「挖了半天鎬子永遠 150/150」的假不消耗，這裡統一補回保底消耗。
	var dig_cost := maxi(1, maxi(cost_per_dig, raw_cost))

	_tick_energy()
	if energy < float(dig_cost):
		return {"ok": false, "reason": "鎬子沒力了，等它回復"}

	energy = maxf(0.0, energy - float(dig_cost))
	# 先發一次能量變更：扣點是這一格唯一確定的結果，不能因為後面
	# 擲礦／驚喜方塊／自動推進出錯就被回捲或漏發。
	energy_changed.emit(get_energy(), get_energy_max())
	dug["%d,%d" % [x, y]] = true
	max_depth_reached = maxi(max_depth_reached, y + 1)
	# 立刻把新能量寫進存檔區塊：鏟下去的那一刻就是持久化的那一刻，
	# 不會出現「重進頁面又回到 150/150」的假不消耗。
	_push_save_section()

	var gained: Dictionary = {}
	var tier_id := ""
	var tier: Dictionary = {}
	if bool(cell.get("yield", false)):
		tier = info.get("tier", {}) as Dictionary
		# 保底：該階的保底深度到了卻還沒中過，這一格強制給這階。
		var forced := _pity_due(y, tier)
		if not forced.is_empty():
			tier = forced
		if not tier.is_empty():
			tier_id = str(tier.get("id", ""))
			var amount := maxi(1, int(tier.get("ore", 1)))
			gained["ore"] = amount
			total_ore_mined += amount
			if not tier_id.is_empty():
				pity_hit[tier_id] = true
				if not mined_tiers.has(tier_id):
					mined_tiers.append(tier_id)
			_apply_gain(gained)

	# 驚喜方塊（金幣袋／神秘寶箱／愛心結晶）：不產礦，改發專屬獎勵。
	var surprise: Dictionary = {}
	var special_id := str(cell.get("special", ""))
	if not special_id.is_empty():
		surprise = _grant_surprise(special_id, y)

	_tick_tool_gain(1, 0)
	# 挖到推進列 → 整體往下推一列
	var scrolled := _advance_if_bottom_touched()
	energy_changed.emit(get_energy(), get_energy_max())
	mining_changed.emit()
	return {
		"ok": true,
		"gained": gained,
		"cell": cell_id,
		"tier": tier_id,
		"tier_name": str(tier.get("name", "")),
		"tier_color": str(tier.get("color", "")),
		"cells": [[x, y]],
		"scrolled": scrolled,
		"special": special_id,
		"surprise": surprise,
	}


## 這一列是否應該觸發某階的保底；回傳要強制替換的 tier（沒有就回空）。
## 條件：該階尚未保底過、深度剛好跨過 pity_depth，且現在抽到的比它低。
func _pity_due(depth: int, rolled: Dictionary) -> Dictionary:
	var md := _mine_data()
	if md == null:
		return {}
	var due: Dictionary = md.call("pity_tier_for_depth", depth) as Dictionary
	if due.is_empty():
		return {}
	var due_id := str(due.get("id", ""))
	if due_id.is_empty() or bool(pity_hit.get(due_id, false)):
		return {}
	var rolled_id := str(rolled.get("id", ""))
	if rolled_id == due_id:
		pity_hit[due_id] = true
		return {}
	return due


## 只要推進列有任何一格被挖開，就把視窗往下推一列並清掉最上面那列紀錄。
func _advance_if_bottom_touched() -> bool:
	var bottom := bottom_row()
	var touched := false
	for x: int in range(width):
		if is_dug(x, bottom):
			touched = true
			break
	if not touched:
		return false
	map_top += 1
	_prune_out_of_window()
	return true


## 丟掉視窗外的已挖紀錄（上面那列已經回不去了）。
func _prune_out_of_window() -> void:
	var drop: Array = []
	for k: Variant in dug.keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			drop.append(k)
			continue
		var y := int(parts[1])
		if y < map_top or y > bottom_row():
			drop.append(k)
	for k: Variant in drop:
		dug.erase(k)


func _tick_tool_gain(digs: int, rows: int) -> void:
	_digs_since_tool += digs
	_rows_since_tool += rows

	if _digs_since_tool < tool_every_digs and _rows_since_tool < tool_every_rows:
		return

	_digs_since_tool = 0
	_rows_since_tool = 0
	var kind := "bomb" if _rng.randf() < tool_bomb_weight else "drill"
	tool_counts[kind] = int(tool_counts.get(kind, 0)) + 1
	tools_changed.emit(tool_counts.duplicate())
	tool_bought.emit(kind, int(tool_counts[kind]))


## 炸彈只能丟在視窗內還沒挖開的格子。
func can_bomb_at(x: int, y: int) -> bool:
	if x < 0 or x >= width:
		return false
	if y < map_top or y > bottom_row():
		return false
	return not is_dug(x, y)


## 炸彈範圍：中心 3×3 九宮格，再加上下左右各延伸 bomb_cross_reach 格
## （預設 2 → 正上方／正下方／正左／正右各多一格，共 13 格）。
## 玩家要的是「打穿一條路」而不是只挖一個方塊，十字延伸讓推進更順。
func bomb_offsets() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			out.append(Vector2i(dx, dy))
	var reach := maxi(1, bomb_cross_reach)
	out.append(Vector2i(0, -reach))
	out.append(Vector2i(0, reach))
	out.append(Vector2i(-reach, 0))
	out.append(Vector2i(reach, 0))
	return out


## 炸彈：以 (x,y) 為中心炸掉 13 格（含黑曜石）。炸到推進列也會整體往下推。
func use_bomb(x: int, y: int) -> Dictionary:
	if x < 0 or x >= width:
		return {"ok": false, "reason": "超出範圍"}
	if y < map_top or y > bottom_row():
		return {"ok": false, "reason": "超出範圍"}
	# 黃金時間：炸彈免費無限連發，不檢查也不扣數量。
	var fever := _fever()
	var fever_on := fever != null and bool(fever.call("is_active", "mining"))
	if not fever_on and int(tool_counts.get("bomb", 0)) <= 0:
		return {"ok": false, "reason": "沒有炸彈了"}

	var gained: Dictionary = {}
	var cleared: Array = []
	var cell_gains: Array = []   ## [[x,y,ore,tier_name,tier_color], ...] 給 UI 飄字
	var surprises: Array = []    ## [{label,color}] 驚喜方塊飄字
	var hit_special := false
	if _special_cells.is_empty():
		_special_cells = _load_special_cells()
	# 十字的四根延伸格常常落在視窗邊界外（例如在推進列丟炸彈時，
	# 正上方／正下方的延伸格會超出目前格線一格）。以前直接 continue 跳過，
	# 玩家看到「十字少一根」、被擋住的路也打不穿。現在上下各放寬一格：
	# 邊界外那一格照樣炸開並計入產出，挖到視窗底下時再自動把視窗往下推。
	var lowest_dug: int = -(1 << 30)
	for off: Vector2i in bomb_offsets():
		var tx := x + off.x
		var ty := y + off.y
		if tx < 0 or tx >= width:
			continue
		if ty < map_top - 1 or ty > bottom_row() + 1:
			continue
		if is_dug(tx, ty):
			continue
		var info := cell_at(tx, ty)
		if info.is_empty():
			continue
		var cell: Dictionary = info.get("cell", {}) as Dictionary
		if str(cell.get("id", "")) in _special_cells:
			hit_special = true
		var surprise_id := str(cell.get("special", ""))
		if not surprise_id.is_empty():
			var reward := _grant_surprise(surprise_id, ty)
			if not reward.is_empty():
				surprises.append(reward)
		if bool(cell.get("yield", false)):
			var tier: Dictionary = _pity_due(ty, info.get("tier", {}) as Dictionary)
			if tier.is_empty():
				tier = info.get("tier", {}) as Dictionary
			if not tier.is_empty():
				pity_hit[str(tier.get("id", ""))] = true
			var amount := maxi(1, int(tier.get("ore", 1)))
			if fever_on:
				amount = maxi(amount + 1, int(ceil(float(amount) * 1.5)))
			gained["ore"] = int(gained.get("ore", 0)) + amount
			total_ore_mined += amount
			cell_gains.append([tx, ty, amount, str(tier.get("name", "")), str(tier.get("color", ""))])
		dug["%d,%d" % [tx, ty]] = true
		cleared.append([tx, ty])
		if ty > lowest_dug:
			lowest_dug = ty

	if not fever_on:
		tool_counts["bomb"] = int(tool_counts["bomb"]) - 1
	_achievement_bump("bombs_thrown", 1)
	_apply_gain(gained)

	# 稀有掉落（鹽晶／火成岩核心）：炸到深層特殊岩塊才擲骰。
	var rare := _roll_bomb_rare(hit_special, maxi(y, max_depth_reached))
	for key: Variant in rare.keys():
		gained[str(key)] = int(gained.get(str(key), 0)) + int(rare[key])
	# 炸到推進列 → 整體往下推（可能連推多列，所以用 while）。
	# lowest_dug 可能是視窗底下那格（延伸格），要把視窗推到它進得來為止，
	# 否則剛炸開的那一格會立刻被 prune 掉，玩家等於白炸。
	while true:
		if lowest_dug > bottom_row():
			map_top += 1
			_prune_out_of_window()
			continue
		if _advance_if_bottom_touched():
			continue
		break
	tools_changed.emit(tool_counts.duplicate())
	mining_changed.emit()
	# 主動投擲炸彈累計狂熱能量（黃金時間中不重複累計）。
	if fever != null:
		fever.call("add_charge", "mining", 1)
	return {
		"ok": true,
		"gained": gained,
		"cells": cleared,
		"cell_gains": cell_gains,
		"surprises": surprises,
		"remaining": int(tool_counts["bomb"]),
		"fever": fever_on,
	}


## 特殊岩塊清單（rare_drops.json 的 mining.special_cells，缺檔時退回內建）。
var _special_cells: Array[String] = []


func _load_special_cells() -> Array[String]:
	var table := get_node_or_null("/root/RareDropTable")
	var out: Array[String] = []
	if table != null and table.has_method("special_cells"):
		out = table.call("special_cells", "mining") as Array[String]
	if out.is_empty():
		out = ["hard_rock", "obsidian"]
	return out


## 炸彈稀有掉落（鹽晶／火成岩核心）。
func _roll_bomb_rare(hit_special: bool, depth: int) -> Dictionary:
	if not hit_special:
		return {}
	var table := get_node_or_null("/root/RareDropTable")
	if table == null:
		return {}
	var drops: Dictionary = table.call("roll", "mining", {
		"special": true,
		"depth": depth,
	}) as Dictionary
	if drops.is_empty():
		return {}
	var out: Dictionary = {}
	for key: Variant in drops.keys():
		_gm.call("add_resource_from", "mining", str(key), int(drops[key]))
		out[str(key)] = int(drops[key])
	return out


## 鑽頭：在某一欄從「最上面還沒挖開的那一格」往下貫穿 drill_depth 層。
func use_drill(x: int, _top_y: int = -1) -> Dictionary:
	if x < 0 or x >= width:
		return {"ok": false, "reason": "超出範圍"}
	if int(tool_counts.get("drill", 0)) <= 0:
		return {"ok": false, "reason": "沒有鑽頭了"}

	# 這一欄在視窗內最上面還沒挖的列
	var start_y := map_top
	for y in range(map_top, bottom_row() + 1):
		if not is_dug(x, y):
			start_y = y
			break

	var gained: Dictionary = {}
	var cleared: Array = []
	var cell_gains: Array = []
	var surprises: Array = []
	for i in range(drill_depth):
		var y := start_y + i
		if y > bottom_row():
			break
		if is_dug(x, y):
			continue
		var info := cell_at(x, y)
		if info.is_empty():
			break
		var cell: Dictionary = info.get("cell", {}) as Dictionary
		var drill_special := str(cell.get("special", ""))
		if not drill_special.is_empty():
			var drill_reward := _grant_surprise(drill_special, y)
			if not drill_reward.is_empty():
				surprises.append(drill_reward)
		if bool(cell.get("yield", false)):
			var tier: Dictionary = _pity_due(y, info.get("tier", {}) as Dictionary)
			if tier.is_empty():
				tier = info.get("tier", {}) as Dictionary
			if not tier.is_empty():
				pity_hit[str(tier.get("id", ""))] = true
			var amount := maxi(1, int(tier.get("ore", 1)))
			gained["ore"] = int(gained.get("ore", 0)) + amount
			total_ore_mined += amount
			cell_gains.append([x, y, amount, str(tier.get("name", "")), str(tier.get("color", ""))])
		dug["%d,%d" % [x, y]] = true
		cleared.append([x, y])

	tool_counts["drill"] = int(tool_counts["drill"]) - 1
	_apply_gain(gained)
	while _advance_if_bottom_touched():
		pass
	tools_changed.emit(tool_counts.duplicate())
	mining_changed.emit()
	return {
		"ok": true,
		"gained": gained,
		"cells": cleared,
		"cell_gains": cell_gains,
		"surprises": surprises,
		"remaining": int(tool_counts["drill"]),
	}


func _add_gain(gained: Dictionary, key: String, amount: int) -> void:
	if amount <= 0:
		return
	gained[key] = int(gained.get(key, 0)) + amount


## 驚喜方塊：依格子的 special 類型發獎，回傳 {label, color, gained}。
## 金幣袋 / 神秘寶箱 / 愛心結晶都不產礦，走這裡單獨結算。
func _grant_surprise(special_id: String, depth: int) -> Dictionary:
	if special_id.is_empty() or _gm == null:
		return {}
	match special_id:
		"gold_bag":
			# 深度越深袋子越飽，但不看礦石倍率（金幣只此一次例外）。
			var gold := int(round(float(40 + maxi(0, depth) * 0.6) * _rng.randf_range(0.8, 1.4)))
			_gm.call("add_resource_from", "mining", "gold", gold)
			return {"label": "金幣袋 +%d 金幣" % gold, "color": "#ffd166", "gained": {"gold": gold}}
		"mystery_chest":
			var roll := _rng.randf()
			if roll < 0.45:
				# 高階種子：從已解鎖家園等級可買的最高階種子挑一個。
				var seed_id := _pick_high_tier_seed()
				if not seed_id.is_empty():
					_gm.call("add_resource_from", "mining", seed_id, 2)
					return {"label": "寶箱：%s ×2" % _resource_name(seed_id), "color": "#b892ff",
						"gained": {seed_id: 2}}
				# 沒有家園系統／沒有可用種子時退回能量，寶箱一定有東西。
				roll = 0.95
			if roll < 0.8:
				_gm.call("add_resource_from", "mining", "speed_ticket", 1)
				_apply_speed_ticket(600.0)
				return {"label": "寶箱：加速券（+10 分鐘）", "color": "#8fd8e8",
					"gained": {"speed_ticket": 1}}
			# 其餘：直接補礦坑能量。
			energy = minf(energy_max, energy + 5.0)
			energy_changed.emit(get_energy(), get_energy_max())
			return {"label": "寶箱：礦坑能量 +5", "color": "#ffd166", "gained": {}}
		"heart_crystal":
			var hearts := _rng.randi_range(1, 2)
			_gm.call("add_resource_from", "mining", "heart_coins", hearts)
			return {"label": "愛心結晶 +%d 愛心幣" % hearts, "color": "#ff9ec4",
				"gained": {"heart_coins": hearts}}
	return {}


## 神秘寶箱的高階種子：取家園作物裡「已解鎖的最高階」那一種。
func _pick_high_tier_seed() -> String:
	var home := get_node_or_null("/root/HomesteadSystem")
	if home == null:
		return ""
	var level := int(home.call("get_level"))
	var best := ""
	var best_unlock := -1
	for c: Variant in (home.get("crops") as Array):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var crop: Dictionary = c
		var unlock := int(crop.get("unlock_level", 1))
		if unlock > level or unlock < best_unlock:
			continue
		best_unlock = unlock
		best = str(crop.get("seed_id", ""))
	return best


## 加速券：把進行中的烹飪與農作各往前推 seconds 秒（立即生效）。
func _apply_speed_ticket(seconds: float) -> void:
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null and cook.has_method("apply_speed_boost"):
		cook.call("apply_speed_boost", seconds)
	var home := get_node_or_null("/root/HomesteadSystem")
	if home != null and home.has_method("apply_speed_boost"):
		home.call("apply_speed_boost", seconds)


func _resource_name(id: String) -> String:
	var db := _gm.get_node_or_null("/root/ResourceDB") if _gm != null else null
	if db != null and db.has_method("name_of"):
		return str(db.call("name_of", id))
	return id


func _apply_gain(gained: Dictionary) -> void:
	if _gm == null:
		return
	# 徽章加成：礦石產量（mining_yield）在這裡統一放大，炸彈／鑽頭／挖礦都吃到。
	var yield_mult := _badge_multiplier("mining_yield")
	# 職業（冒險工匠）後場產出加成。
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("get_backfield_mult"):
		yield_mult *= float(slime.call("get_backfield_mult"))
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("get_stat_modifiers"):
		var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		yield_mult *= 1.0 + _num(cm, "mine_yield_percent", 0.0)
	if yield_mult > 1.0 and gained.has("ore"):
		gained["ore"] = int(round(float(gained["ore"]) * yield_mult))
	for key: Variant in gained.keys():
		_gm.call("add_resource_from", "mining", str(key), int(gained[key]))


## 圖鑑用：曾經挖到過的礦階。
func get_mined_tiers() -> Array[String]:
	return mined_tiers.duplicate()


## 成就計數（沒有 AchievementSystem 的測試專案直接略過）。
func _achievement_bump(metric: String, n: int = 1) -> void:
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null:
		ach.call("bump", metric, n)


func _badge_multiplier(stat: String) -> float:
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return 1.0
	return float(ach.call("stat_multiplier", stat))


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


## UI 用：工具剩餘比例。買超過免費額時以現有數量當滿格，用完才慢慢掉。
func get_tool_ratio(kind: String) -> float:
	var count := int(tool_counts.get(kind, 0))
	if count <= 0:
		return 0.0
	var cap := maxi(int(tool_free.get(kind, 1)), count)
	return clampf(float(count) / float(maxi(1, cap)), 0.0, 1.0)


## 今天第 n 次購買的價格（n 從 0 起算）。
func get_tool_price(kind: String) -> int:
	var base := float(tool_base_price.get(kind, 100))
	var growth := float(tool_price_growth.get(kind, 1.5))
	var bought := int(bought_today.get(kind, 0))
	var price := base * pow(growth, float(bought))
	return int(min(ceil(price), float(tool_max_price.get(kind, 99999))))


# ---------------------------------------------------------------------------
# 鎬子能量補充（每日金幣限購 + 愛心幣接續）
# ---------------------------------------------------------------------------

## 下一次補充要付什麼、付多少。UI 與購買共用這一份，避免顯示���實扣不同步。
func get_refill_price() -> Dictionary:
	return RefillShop.price_for(refill_bought_today)


## 今天還能用金幣補幾次。
func get_refill_gold_left() -> int:
	_ensure_day()
	return RefillShop.gold_left(refill_bought_today)


func can_buy_refill() -> Dictionary:
	var price := get_refill_price()
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	if not bool(_gm.call("has_resources", {currency: amount})):
		return {
			"ok": false,
			"reason": "%s不足（需要 %d）" % [RefillShop.currency_name(currency), amount],
			"price": price,
		}
	return {"ok": true, "reason": "", "price": price}


## 買一次：扣對應貨幣、補 REFILL_AMOUNT 點能量。
func buy_refill() -> Dictionary:
	_ensure_day()
	var check := can_buy_refill()
	if not bool(check.get("ok", false)):
		return check
	var price: Dictionary = check.get("price", {}) as Dictionary
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	if not bool(_gm.call("spend_resource", currency, amount)):
		return {"ok": false, "reason": "扣款失敗"}

	# 買鎬子不設上限：能量可以直接疊過最大值（135/150 買 50 → 185/150）。
	# 上限只約束「自動回復」，買的數量永遠完整累加。
	energy += float(REFILL_AMOUNT)
	refill_bought_today += 1
	_last_energy_ts = _now()
	energy_changed.emit(get_energy(), get_energy_max())
	_gm.call("mark_dirty")
	# 購買補充鎬子也要讓挖礦頁那顆「鎬子 數量/上限」立刻重畫，
	# 不能只等下一次 mining_changed（否則買完數字會停在舊值）。
	mining_changed.emit()
	return {
		"ok": true,
		"energy": get_energy(),
		"paid": amount,
		"currency": currency,
		"bought_today": refill_bought_today,
	}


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
	refill_bought_today = 0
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

	# v2：地圖狀態只有 7 個欄位深度 + 一個種子。
	mine_seed = int(_num(section, "seed", 0.0))
	if mine_seed == 0:
		# 舊存檔沒有種子：配一個新的（舊圖本來就存不下來）。
		mine_seed = _rng.randi() | 1

	map_top = maxi(0, int(_num(section, "map_top", 0.0)))

	dug.clear()
	var saved_dug: Variant = section.get("dug", [])
	if typeof(saved_dug) == TYPE_ARRAY:
		for item: Variant in (saved_dug as Array):
			dug[str(item)] = true
	_prune_out_of_window()

	max_depth_reached = maxi(0, int(_num(section, "max_depth", float(get_deepest_dug() + 1))))
	total_ore_mined = maxi(0, int(_num(section, "total_ore", 0.0)))

	pity_hit.clear()
	var saved_pity: Variant = section.get("pity", {})
	if typeof(saved_pity) == TYPE_DICTIONARY:
		for key: Variant in (saved_pity as Dictionary).keys():
			pity_hit[str(key)] = bool((saved_pity as Dictionary)[key])

	mined_tiers.clear()
	for item: Variant in (section.get("mined_tiers", []) as Array):
		var tid := str(item)
		if not tid.is_empty() and not mined_tiers.has(tid):
			mined_tiers.append(tid)

	_digs_since_tool = maxi(0, int(_num(section, "digs_since_tool", 0.0)))
	_rows_since_tool = maxi(0, int(_num(section, "rows_since_tool", 0.0)))

	# 上限只約束自動回復；花金幣買來的能量（例如 185/150）要原樣保留。
	var saved_energy := _num(section, "energy", -1.0)
	energy = maxf(0.0, saved_energy) if saved_energy >= 0.0 else energy_max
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
	refill_bought_today = maxi(0, int(_num(section, "refill_bought_today", 0.0)))
	var saved_bought: Variant = section.get("bought_today", {})
	if typeof(saved_bought) == TYPE_DICTIONARY:
		for kind: Variant in (saved_bought as Dictionary).keys():
			bought_today[str(kind)] = int(_num(saved_bought, kind, 0.0))

	# 首次啟動：免費額度直接發下來。
	if day_id.is_empty():
		day_id = _day_id()
		for kind: String in tool_counts.keys():
			tool_counts[kind] = maxi(int(tool_counts[kind]), int(tool_free.get(kind, 0)))
		# 首次存檔／舊存檔沒有進度：鎬子直接給滿，否則玩家一點下去就 0/150 卡死。
		if not section.has("energy"):
			energy = energy_max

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
		"seed": mine_seed,
		"map_top": map_top,
		"dug": dug_list,
		"max_depth": max_depth_reached,
		"total_ore": total_ore_mined,
		"pity": pity_hit.duplicate(),
		"mined_tiers": mined_tiers.duplicate(),
		"digs_since_tool": _digs_since_tool,
		"rows_since_tool": _rows_since_tool,
		"energy": energy,
		"energy_ts": _last_energy_ts,
		"day_id": day_id,
		"drops_today": drops_today,
		"bought_today": bought_today.duplicate(),
		"refill_bought_today": refill_bought_today,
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

## 已挖格數（給統計／成就用）。
func get_dug_count() -> int:
	return dug.size()


## 畫面顯示幾列（UI 用）。
func get_visible_rows() -> int:
	return visible_rows


## 歷史累計挖到的礦石（掛機頁顯示）。
func get_total_ore_mined() -> int:
	return total_ore_mined


func get_max_depth_reached() -> int:
	return max_depth_reached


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


func _mine_data() -> Node:
	return get_node_or_null("/root/MineData")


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
