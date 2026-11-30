extends Node

## ============================================================================
## TimerData.gd — 烹飪／農場時程表（Autoload）
##
## 為什麼要這一層：
##   烹飪與農場共用同一套「8 段時程」。中心點 1 小時效率 100%，越短越虧、
##   越長略虧，但總量更高。全部數字在 data/timers.json，改平衡不用碰程式。
##
## 職責（純資料＋公式，不含執行期狀態）：
##   1. 時程表（分鐘 → 效率）
##   2. 產量換算：base × (分鐘/60) × efficiency
##   3. 加速費用：ceil(剩餘分鐘 / 5)，最低 1 心
##   4. 格數擴充價：3→9 的價格表
## ============================================================================

const TIMERS_PATH: String = "res://data/timers.json"

signal timer_data_loaded()

var tiers: Array[Dictionary] = []
var minutes_per_heart: float = 5.0
var min_accel_cost: int = 1
var slots_free: int = 3
var slots_max: int = 9
var upgrade_costs: Array[int] = []

var _loaded: bool = false


func _ready() -> void:
	load_all()


func load_all() -> void:
	tiers.clear()
	upgrade_costs.clear()
	if not FileAccess.file_exists(TIMERS_PATH):
		push_error("TimerData: 找不到 %s" % TIMERS_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TIMERS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("TimerData: %s 解析失敗" % TIMERS_PATH)
		return
	var data: Dictionary = parsed

	var list: Variant = data.get("tiers", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = item
			var minutes := maxf(1.0, _num(row, "minutes", 5.0))
			tiers.append({
				"id": str(row.get("id", "t%d" % int(minutes))),
				"minutes": minutes,
				"efficiency": clampf(_num(row, "efficiency", 1.0), 0.0, 1.0),
			})

	var accel: Variant = data.get("accelerate", {})
	if typeof(accel) == TYPE_DICTIONARY:
		var a: Dictionary = accel
		minutes_per_heart = maxf(0.5, _num(a, "minutes_per_heart", 5.0))
		min_accel_cost = maxi(1, int(_num(a, "min_cost", 1.0)))

	var slot_cfg: Variant = data.get("slots", {})
	if typeof(slot_cfg) == TYPE_DICTIONARY:
		var s: Dictionary = slot_cfg
		slots_free = maxi(1, int(_num(s, "free", 3.0)))
		slots_max = maxi(slots_free, int(_num(s, "max", 9.0)))
		var costs: Variant = s.get("upgrade_costs", [])
		if typeof(costs) == TYPE_ARRAY:
			for c: Variant in (costs as Array):
				upgrade_costs.append(maxi(0, int(float(c))))

	_loaded = true
	timer_data_loaded.emit()


func _num(d: Dictionary, key: String, fallback: float) -> float:
	if not d.has(key):
		return fallback
	var v: Variant = d.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return fallback


func is_loaded() -> bool:
	return _loaded


# ---------------------------------------------------------------------------
# 查詢
# ---------------------------------------------------------------------------

func tier_by_id(id: String) -> Dictionary:
	for t: Dictionary in tiers:
		if str(t.get("id", "")) == id:
			return t
	return {}


## 由分鐘數找最接近的時程（例如作物寫 grow_minutes=90 會對到 120 分那段）。
func tier_for_minutes(minutes: float) -> Dictionary:
	var best: Dictionary = {}
	var best_diff := INF
	for t: Dictionary in tiers:
		var diff: float = absf(float(t.get("minutes", 0.0)) - minutes)
		if diff < best_diff:
			best_diff = diff
			best = t
	if best.is_empty() and not tiers.is_empty():
		best = tiers[0]
	return best


## 產量：基準產量 × (實際分鐘 / 60) × 該時程效率。
## 效率用實際分鐘換算，所以作物沒剛好對到時程也不會失真太多。
func yield_factor(minutes: float) -> float:
	if minutes <= 0.0:
		return 0.0
	var tier := tier_for_minutes(minutes)
	var eff := float(tier.get("efficiency", 1.0))
	return (minutes / 60.0) * eff


## 加速費用（愛心幣）。剩餘秒數 → 分鐘 → 每 minutes_per_heart 一顆，無條件進位。
func accelerate_cost(remaining_seconds: float) -> int:
	if remaining_seconds <= 0.0:
		return 0
	var minutes := remaining_seconds / 60.0
	var cost := int(ceil(minutes / minutes_per_heart))
	return maxi(min_accel_cost, cost)


## 從目前格數擴到下一格的價格；已滿則回傳 -1。
func next_slot_cost(current_slots: int) -> int:
	var idx := current_slots - slots_free
	if current_slots >= slots_max:
		return -1
	if idx < 0 or idx >= upgrade_costs.size():
		return -1
	return upgrade_costs[idx]


## 擴到指定格數的累計花費（UI 顯示用）。
func total_cost_to(slots: int) -> int:
	var total := 0
	var cur := slots_free
	while cur < mini(slots, slots_max):
		var c := next_slot_cost(cur)
		if c < 0:
			break
		total += c
		cur += 1
	return total
