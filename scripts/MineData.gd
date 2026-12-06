extends Node

## ============================================================================
## MineData.gd — 礦坑資料表（Autoload）
##
## 為什麼要這一層：
##   礦坑改版後「礦石只有一種」，但挖到的礦種有六階稀有度、每列有固定泥土保底、
##   還有挖不動的黑曜石。這些全是純資料，放在 JSON 讓平衡調整不用碰程式。
##
## 讀取：
##   - res://data/ore_tiers.json  六階礦種（顏色／換算礦石／機率上限／起始深度）
##   - res://data/mine_cells.json 每列結構、格子類型、鎬子池
##
## 機率模型（重點）：
##   第 t 階在深度 d 的權重 = cap * (1 - exp(-max(0, d - start) / scale))
##   → 未達 start 深度為 0，隨深度逼近 cap 但永遠不超過 cap。
##   所以「無限深」不會變成無限收益：深到底也只是穩定在 cap。
## ============================================================================

const TIERS_PATH: String = "res://data/ore_tiers.json"
const CELLS_PATH: String = "res://data/mine_cells.json"

signal mine_data_loaded()

var tiers: Array[Dictionary] = []
## 深度階梯淘汰：100m 起不再出 N、250m 起不再出 N/R（見 ore_tiers.json）。
var depth_gates: Array[Dictionary] = []
var row_width: int = 7
var guaranteed_dirt: int = 2
var cells: Array[Dictionary] = []
var energy_max: int = 150
var refill_hours: float = 8.0
var visible_rows: int = 8

var _loaded: bool = false


func _ready() -> void:
	load_all()


func load_all() -> void:
	_load_tiers()
	_load_cells()
	_loaded = true
	mine_data_loaded.emit()


func is_loaded() -> bool:
	return _loaded


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("MineData: 找不到 %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("MineData: %s 解析失敗" % path)
		return {}
	return parsed as Dictionary


func _num(d: Dictionary, key: String, fallback: float) -> float:
	if not d.has(key):
		return fallback
	var v: Variant = d.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return fallback


func _load_tiers() -> void:
	tiers.clear()
	depth_gates.clear()
	var data := _read_json(TIERS_PATH)
	var gates: Variant = data.get("depth_gates", [])
	if typeof(gates) == TYPE_ARRAY:
		for raw: Variant in (gates as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var g: Dictionary = raw
			var ex: Array[String] = []
			for r: Variant in (g.get("exclude", []) as Array):
				ex.append(str(r))
			depth_gates.append({
				"depth": maxi(0, int(_num(g, "depth", 0.0))),
				"exclude": ex,
			})
		depth_gates.sort_custom(func(a, b): return int(a["depth"]) < int(b["depth"]))
	var list: Variant = data.get("tiers", [])
	if typeof(list) != TYPE_ARRAY:
		return
	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = item
		var id := str(row.get("id", ""))
		if id.is_empty():
			continue
		tiers.append({
			"id": id,
			"rarity": str(row.get("rarity", "N")),
			"name": str(row.get("name", id)),
			"color": str(row.get("color", "#9aa7b4")),
			"ore": maxi(1, int(_num(row, "ore", 1.0))),
			"cap": clampf(_num(row, "cap", 0.0), 0.0, 1.0),
			"start": maxi(0, int(_num(row, "start", 0.0))),
			"scale": maxf(1.0, _num(row, "scale", 300.0)),
			"pity_depth": maxi(0, int(_num(row, "pity_depth", 0.0))),
			# 稀有度綁戰鬥進度：需要通關的關卡數（0 = 一開始就有）。
			"unlock_stage": maxi(0, int(_num(row, "unlock_stage", 0.0))),
		})


func _load_cells() -> void:
	cells.clear()
	var data := _read_json(CELLS_PATH)
	var row_cfg: Variant = data.get("row", {})
	if typeof(row_cfg) == TYPE_DICTIONARY:
		var r: Dictionary = row_cfg
		row_width = maxi(1, int(_num(r, "width", float(row_width))))
		guaranteed_dirt = clampi(int(_num(r, "guaranteed_dirt", float(guaranteed_dirt))), 0, row_width)
		visible_rows = maxi(3, int(_num(r, "visible_rows", float(visible_rows))))

	var list: Variant = data.get("cells", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = item
			var id := str(row.get("id", ""))
			if id.is_empty():
				continue
			cells.append({
				"id": id,
				"name": str(row.get("name", id)),
				"color": str(row.get("color", "#4b5563")),
				"chance": clampf(_num(row, "chance", 0.0), 0.0, 1.0),
				"dig_cost": int(_num(row, "dig_cost", 1.0)),
				"yield": bool(row.get("yield", false)),
				# 驚喜方塊（金幣袋／神秘寶箱／愛心結晶）：不產礦，炸開時另行發獎。
				"special": str(row.get("special", "")),
			})

	var energy_cfg: Variant = data.get("energy", {})
	if typeof(energy_cfg) == TYPE_DICTIONARY:
		var e: Dictionary = energy_cfg
		energy_max = maxi(1, int(_num(e, "max", float(energy_max))))
		refill_hours = maxf(0.1, _num(e, "refill_hours", refill_hours))




# ---------------------------------------------------------------------------
# 查詢
# ---------------------------------------------------------------------------

## 某個深度下，每一階礦種的出現權重（0~cap）。
func tier_weights(depth: int) -> Array[float]:
	var out: Array[float] = []
	var cleared := get_cleared_stages()
	for t: Dictionary in tiers:
		# 深度階梯淘汰：到 100m 不再出 N、250m 不再出 N/R。
		if is_rarity_excluded(str(t.get("rarity", "")), depth):
			out.append(0.0)
			continue
		# 戰鬥進度不足的稀有礦不參與擲骰（見 ore_tiers.json 的 unlock_stage）。
		if cleared < int(t.get("unlock_stage", 0)):
			out.append(0.0)
			continue
		out.append(_tier_weight(t, depth))
	return out


## 這個稀有度在該深度是否已被階梯淘汰。
func is_rarity_excluded(rarity: String, depth: int) -> bool:
	if rarity.is_empty():
		return false
	for g: Dictionary in depth_gates:
		if depth >= int(g.get("depth", 0)) and (g.get("exclude", []) as Array).has(rarity):
			return true
	return false


## 已通關的關卡數（= highest_cleared + 1）。沒有 StageSystem 時視為 0。
func get_cleared_stages() -> int:
	var stage := get_node_or_null("/root/StageSystem")
	if stage == null:
		return 0
	return maxi(0, int(stage.get("highest_cleared")) + 1)


## 這一階是否已因戰鬥進度解鎖。
func is_tier_unlocked(tier: Dictionary) -> bool:
	return get_cleared_stages() >= int(tier.get("unlock_stage", 0))


## 給 UI：稀有度解鎖門檻清單（只列需要關卡的）。
func locked_tiers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Dictionary in tiers:
		if int(t.get("unlock_stage", 0)) > 0 and not is_tier_unlocked(t):
			out.append(t)
	return out


func _tier_weight(tier: Dictionary, depth: int) -> float:
	var cap := float(tier.get("cap", 0.0))
	if cap <= 0.0:
		return 0.0
	var start := int(tier.get("start", 0))
	# +1：第一列（depth 0）也要有基礎權重，否則 start=0 的煤炭在第 0 列會是 0。
	var over := float(maxi(0, depth + 1 - start))
	if over <= 0.0:
		# 保底：即使還沒到 start，只要距離 pity_depth 已近（前 15% 區間）
		# 就給一個很小的基礎權重，讓「保底深度前必定出現」真的能成立。
		var pity := int(tier.get("pity_depth", 0))
		if pity > 0 and depth + 1 >= int(float(pity) * 0.85):
			# 暖身權重必須小於 cap，否則「越深越好」的單調性會被打破
			# （星塵 cap 只有 0.008，暖身若給 0.02 反而比深處還多）。
			return minf(0.02, cap * 0.5)
		return 0.0
	var scale := maxf(1.0, float(tier.get("scale", 300.0)))
	return cap * (1.0 - exp(-over / scale))


## 深度 d 應該保底出現的階（pity_depth == d+1 的那一階）；沒有則回空。
## MiningSystem 會記「每個保底階是否已中過」，沒中過就強制給這階。
func pity_tier_for_depth(depth: int) -> Dictionary:
	for t: Dictionary in tiers:
		var pity := int(t.get("pity_depth", 0))
		if pity > 0 and depth + 1 == pity:
			# 已經被深度階梯淘汰的礦種不再保底（例如 250m 後的 R 礦）。
			if is_rarity_excluded(str(t.get("rarity", "")), depth):
				continue
			return t
	return {}


## 依深度擲出一階礦種。rng 可傳入以固定測試結果。
## 所有權重都為 0（極淺層）時退回第一個 tier（煤炭）。
func roll_tier(depth: int, rng: RandomNumberGenerator) -> Dictionary:
	if tiers.is_empty():
		return {}
	var weights := tier_weights(depth)
	var total := 0.0
	for w: float in weights:
		total += w
	if total <= 0.0:
		# 全部為 0（例如被階梯淘汰）時退回「最深、且未被淘汰」的一階，
		# 不能退回煤炭，否則 100m 後又會冒出 N 礦。
		for i: int in range(tiers.size() - 1, -1, -1):
			var t: Dictionary = tiers[i]
			if not is_rarity_excluded(str(t.get("rarity", "")), depth):
				return t
		return tiers[0]
	var pick := rng.randf() * total
	var acc := 0.0
	for i: int in range(tiers.size()):
		acc += weights[i]
		if pick <= acc:
			return tiers[i]
	return tiers[tiers.size() - 1]


## 目前深度「最可能」挖到的礦種（給 UI 顯示當前礦脈名）。
func tier_for_depth(depth: int) -> Dictionary:
	var weights := tier_weights(depth)
	var best := -1
	var best_w := 0.0
	for i: int in range(weights.size()):
		if weights[i] > best_w:
			best_w = weights[i]
			best = i
	if best < 0:
		for i: int in range(tiers.size() - 1, -1, -1):
			var t: Dictionary = tiers[i]
			if not is_rarity_excluded(str(t.get("rarity", "")), depth):
				return t
		return tiers[0] if not tiers.is_empty() else {}
	return tiers[best]


## 依深度列出「還沒到、但已經有保底深度」的階級（UI 顯示用）。
func pity_tiers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Dictionary in tiers:
		if int(t.get("pity_depth", 0)) > 0:
			out.append(t)
	out.sort_custom(func(a, b): return int(a["pity_depth"]) < int(b["pity_depth"]))
	return out


func tier_by_id(id: String) -> Dictionary:
	for t: Dictionary in tiers:
		if str(t.get("id", "")) == id:
			return t
	return {}


func cell_by_id(id: String) -> Dictionary:
	for c: Dictionary in cells:
		if str(c.get("id", "")) == id:
			return c
	return {}


## 鎬子每秒回充量（滿池 / 回充秒數）。
func energy_per_second() -> float:
	return float(energy_max) / (refill_hours * 3600.0)
