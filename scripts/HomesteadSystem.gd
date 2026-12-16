extends Node

## ============================================================================
## HomesteadSystem.gd — 家園（資料層：定案平衡版）
## 建議 Autoload 名稱：HomesteadSystem（必須排在 GameManager 之後）
##
## 核心機制：
##   1. 建築被動產出 —— 每棟建築有等級，每小時產資源，最多累積 cap_hours。
##   2. 農地種植 ——
##      - 3x3（前 9 格：免費 3 格 + 金幣漸進 6 格）-> 4x4（第 10~16 格：愛心幣漸進 7 格）。
##      - 相鄰連動：同作連作每鄰 +3% 產量（上限 +12%）；異作交配每種 +3% 變異（上限 +12%）。
##      - 變異總上限 40%：基礎 2% + 愛心幣變異研究社 15 級（+18%）+ 異作交配（+12%）+ 作物等級節點（+8%）。
##      - 地力衰減（防狂刷）：連續加速遞減變異率與變異精華（100% -> 70% -> 40% -> 15%），
##        一般作物與金幣仍給 100%；自然成熟 1 輪立即回滿，或每 30 分鐘恢復 1 層。
##      - 統一「變異精華」資源與「分場地變異圖鑑」。
## ============================================================================

signal homestead_changed()
signal crops_changed()
signal buildings_changed()
signal crop_planted(plot_index: int, crop_id: String, ready_at: float)
signal crop_ready(plot_index: int, crop_id: String)
signal crop_harvested(plot_index: int, crop_id: String, gained: Dictionary)
signal building_upgraded(building_id: String, level: int)
signal passive_collected(gained: Dictionary)
signal level_changed(new_level: int)
signal farmer_changed(level: int, interval_seconds: float)
signal auto_progress_changed(pending: Dictionary, rate_per_hour: Dictionary)
signal crop_level_changed(crop_id: String, level: int)
signal plot_cycle_changed(plot_index: int, state: Dictionary)
signal mutation_discovered(field_id: String, crop_id: String, variant_id: String)
signal mutation_lab_changed(level: int, bonus: float)

const CONFIG_PATH: String = "res://data/homestead.json"
const SAVE_SECTION_ID: String = "homestead"
const MUTATION_ESSENCE_ID: String = "mutation_essence"
const DEFAULT_FIELD_ID: String = "default_farm"

## 農地格狀態
const PLOT_EMPTY: int = 0
const PLOT_GROWING: int = 1
const PLOT_READY: int = 2

## 農地擴充階梯：前 3 格免費；第 4~9 格（3x3）吃金幣；第 10~16 格（4x4）吃愛心幣
const GOLD_PLOT_COSTS: Array[int] = [500, 1500, 4000, 10000, 25000, 60000]
const HEART_PLOT_COSTS: Array[int] = [40, 60, 90, 130, 180, 250, 350]

var plot_base_unlock: int = 3
var plot_max: int = 16
var plot_bought: int = 0
var harvest_total: int = 0
var harvested_crops: Array[String] = []
var planted_seeds: Array[String] = []

## --- 變異機率與愛心幣變異研究社（硬上限 40%）------------------------------
const BASE_MUTATION_CHANCE: float = 0.02       ## 基礎 2%
const MUTATION_HARD_CAP: float = 0.40          ## 總變異硬上限 40%
const ADJ_CROSS_MUTATION_BONUS: float = 0.03   ## 異作交配：每種不同鄰居 +3%（4 鄰上限 +12%）
const ADJ_MONO_YIELD_BONUS: float = 0.03       ## 同作連作：每格相同鄰居 +3%（4 鄰上限 +12%）

var mutation_lab_level: int = 0                ## 0 ~ 15 級
const MUTATION_LAB_MAX_LEVEL: int = 15
const MUTATION_LAB_BONUS_PER_LEVEL: float = 0.012  ## 每級 +1.2%，15 級滿 +18%
const MUTATION_LAB_BASE_COST: int = 40
const MUTATION_LAB_COST_GROWTH: float = 1.32

## --- 地力衰減系統（連續加速防狂刷）----------------------------------------
const FERTILITY_TABLE: Array[float] = [1.0, 0.70, 0.40, 0.15]
const FERTILITY_RECOVER_SECONDS: float = 1800.0  ## 每 30 分鐘自然恢復 1 層

var current_field_id: String = DEFAULT_FIELD_ID
## field_id -> { crop_id -> { "count": int, "first_ts": float, "variant_name": String } }
var mutation_codex: Dictionary = {}

## --- 作物等級（自給自足升級）--------------------------------------------
var crop_levels: Dictionary = {}
var crop_max_level: int = 20
var crop_yield_per_level: float = 0.10
var crop_rare_node_every: int = 5
var crop_rare_bonus_per_node: float = 0.02     ## 每 5 級 +2%，滿級 20 級共 4 節點 = +8%
var crop_cost_growth: float = 1.32
var crop_base_cost_gold: float = 3.0
var crop_base_cost_crops: float = 1.6

var crops: Array[Dictionary] = []
var crop_by_id: Dictionary = {}

var seed_gold_price_mult: float = 1.1
var seed_exchange_in: int = 3
var seed_exchange_out: int = 1
var seed_exchange_down_out: int = 2
var buildings: Array[Dictionary] = []
var building_by_id: Dictionary = {}
var collect_cap_hours: float = 12.0

const CYCLE_UNLOCK_COST: int = 50

## plots[i] = { crop_id, ready_at, notified, cycle, cycle_unlocked, cycle_paused, rush_streak, last_rush_ts }
var plots: Array[Dictionary] = []
var building_levels: Dictionary = {}
var last_collect_ts: float = 0.0

## --- 自動耕種（佃農）------------------------------------------------------
var auto_enabled: bool = true
var auto_cap_hours: float = 8.0
var farmer_level: int = 1
var farmer_max_level: int = 15
var farmer_base_interval: float = 420.0
var farmer_interval_decay: float = 0.93
var farmer_min_interval: float = 90.0
var farmer_base_cost: Dictionary = {"gold": 240, "crops": 30}
var farmer_cost_growth: float = 1.55
var farmer_virtual_plots: int = 3
var auto_last_ts: float = 0.0

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _initialized: bool = false


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_rng.randomize()
	_load_config()
	var fever := get_node_or_null("/root/FeverSystem")
	if fever != null and fever.has_signal("fever_triggered"):
		fever.connect("fever_triggered", _on_fever_triggered)
	_build_default_state()

	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _on_game_loaded)
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if bool(_gm.call("is_game_ready")):
			_restore_from_save()

	_initialized = true


func _process(_delta: float) -> void:
	_tick_fertility_recovery()
	_check_crops_ready()


# ============================================================================
# 設定
# ============================================================================

func _load_config() -> void:
	if _gm == null:
		return
	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		push_warning("HomesteadSystem: 找不到 %s，使用預設值。" % CONFIG_PATH)
		return

	plot_base_unlock = 3
	plot_max = 16

	crops.clear()
	crop_by_id.clear()
	var crop_list: Variant = cfg.get("crops", [])
	if typeof(crop_list) == TYPE_ARRAY:
		for item: Variant in (crop_list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var c: Dictionary = item as Dictionary
			var grow_minutes := _num(c, "grow_minutes", 0.0)
			var tier_id := str(c.get("tier", ""))
			if not tier_id.is_empty():
				var timer_node := get_node_or_null("/root/TimerData")
				if timer_node != null:
					var tier: Dictionary = timer_node.call("tier_by_id", tier_id) as Dictionary
					if not tier.is_empty():
						grow_minutes = float(tier.get("minutes", grow_minutes))
			var entry := {
				"id": str(c.get("id", "")),
				"name": str(c.get("name", "")),
				"unlock_level": maxi(1, int(_num(c, "unlock_level", 1))),
				"grow_minutes": maxf(0.1, grow_minutes if grow_minutes > 0.0 else 30.0),
				"tier": tier_id,
				"seed_cost": _dict(c, "seed_cost"),
				"yield": _dict(c, "yield"),
				"seed_id": str(c.get("seed_id", "seed_" + str(c.get("id", "")))),
			}
			if str(entry["id"]).is_empty():
				continue
			crops.append(entry)
			crop_by_id[str(entry["id"])] = entry

	buildings.clear()
	building_by_id.clear()
	var b_list: Variant = cfg.get("buildings", [])
	if typeof(b_list) == TYPE_ARRAY:
		for item: Variant in (b_list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var b: Dictionary = item as Dictionary
			var entry := {
				"id": str(b.get("id", "")),
				"name": str(b.get("name", "")),
				"unlock_level": maxi(1, int(_num(b, "unlock_level", 1))),
				"base_cost": _dict(b, "base_cost"),
				"cost_growth": maxf(1.0, _num(b, "cost_growth", 1.6)),
				"max_level": maxi(1, int(_num(b, "max_level", 10))),
				"per_hour": _dict(b, "per_hour"),
				"sell_bonus_per_level": maxf(0.0, _num(b, "sell_bonus_per_level", 0.0)),
			}
			if str(entry["id"]).is_empty():
				continue
			buildings.append(entry)
			building_by_id[str(entry["id"])] = entry

	var col: Dictionary = _dict(cfg, "collect")
	collect_cap_hours = maxf(0.1, _num(col, "cap_hours", 12.0))

	var shop: Dictionary = _dict(cfg, "seed_shop")
	seed_gold_price_mult = maxf(0.0, _num(shop, "gold_price_mult", seed_gold_price_mult))
	seed_exchange_in = maxi(1, int(_num(shop, "exchange_in", float(seed_exchange_in))))
	seed_exchange_out = maxi(1, int(_num(shop, "exchange_out", float(seed_exchange_out))))
	seed_exchange_down_out = maxi(1, int(_num(shop, "exchange_down_out", float(seed_exchange_down_out))))

	_load_crop_level_config(cfg)
	_load_auto_config(cfg)


func _load_crop_level_config(cfg: Dictionary) -> void:
	var c: Dictionary = _dict(cfg, "crop_levels")
	if c.is_empty():
		return
	crop_max_level = maxi(1, int(_num(c, "max_level", float(crop_max_level))))
	crop_yield_per_level = maxf(0.0, _num(c, "yield_percent_per_level", crop_yield_per_level))
	crop_rare_node_every = maxi(1, int(_num(c, "rare_node_every", float(crop_rare_node_every))))
	crop_cost_growth = maxf(1.01, _num(c, "cost_growth", crop_cost_growth))
	crop_base_cost_gold = maxf(0.0, _num(c, "base_cost_gold", crop_base_cost_gold))
	crop_base_cost_crops = maxf(0.0, _num(c, "base_cost_crops", crop_base_cost_crops))


func _load_auto_config(cfg: Dictionary) -> void:
	var a: Dictionary = _dict(cfg, "auto")
	if a.is_empty():
		return
	auto_enabled = bool(a.get("enabled", auto_enabled))
	auto_cap_hours = maxf(0.1, _num(a, "cap_hours", auto_cap_hours))

	var f: Dictionary = _dict(a, "farmer")
	if not f.is_empty():
		farmer_max_level = maxi(1, int(_num(f, "max_level", float(farmer_max_level))))
		farmer_base_interval = maxf(10.0, _num(f, "base_interval_seconds", farmer_base_interval))
		farmer_interval_decay = clampf(_num(f, "interval_decay", farmer_interval_decay), 0.1, 1.0)
		farmer_min_interval = maxf(5.0, _num(f, "min_interval_seconds", farmer_min_interval))
		farmer_cost_growth = maxf(1.01, _num(f, "cost_growth", farmer_cost_growth))
		farmer_virtual_plots = maxi(1, int(_num(f, "virtual_plots", float(farmer_virtual_plots))))
		var base_cost: Variant = f.get("base_upgrade_cost", {})
		if typeof(base_cost) == TYPE_DICTIONARY:
			farmer_base_cost = (base_cost as Dictionary).duplicate(true)


func _build_default_state() -> void:
	for crop: Dictionary in crops:
		var cid := str(crop["id"])
		if not crop_levels.has(cid):
			crop_levels[cid] = 1

	for b: Dictionary in buildings:
		if not building_levels.has(str(b["id"])):
			building_levels[str(b["id"])] = 1 if str(b["id"]) == "well" else 0

	var target := get_plot_count()
	while plots.size() < target:
		plots.append(_empty_plot())
	if last_collect_ts <= 0.0:
		last_collect_ts = _now()


# ============================================================================
# 3x3 / 4x4 格網、相鄰連動、愛心幣變異研究社與地力衰減
# ============================================================================

## 目前農地格網邊長：<=9 格為 3x3（9 格盤面），>9 格起換成 4x4（16 格盤面）。
## 注意：9 格剛好塞滿 3x3，所以要到第 10 格才換盤面（規格寫 >=9，這裡修正為 >9）。
func get_grid_dimension() -> int:
	return 4 if get_plot_count() > 9 else 3


## 查詢指定格子（0~15）的擴充資訊：{ currency: "gold"|"heart_coins"|"free", cost: int, is_first_heart: bool }
func get_slot_unlock_info(index: int) -> Dictionary:
	if index < plot_base_unlock:
		return {"currency": "free", "cost": 0, "is_first_heart": false}
	if index < 9:
		var g_idx := index - plot_base_unlock
		var cost := GOLD_PLOT_COSTS[clampi(g_idx, 0, GOLD_PLOT_COSTS.size() - 1)]
		return {"currency": "gold", "cost": cost, "is_first_heart": false}
	var h_idx := index - 9
	var h_cost := HEART_PLOT_COSTS[clampi(h_idx, 0, HEART_PLOT_COSTS.size() - 1)]
	return {"currency": "heart_coins", "cost": h_cost, "is_first_heart": index == 9}


## 取得指定格子「上下左右」相鄰格子索引（只含已解鎖範圍內的格子）。
func get_adjacent_indices(index: int) -> Array[int]:
	var out: Array[int] = []
	var count := get_plot_count()
	if index < 0 or index >= count:
		return out
	var dim := get_grid_dimension()
	var row := index / dim
	var col := index % dim
	var dirs: Array[Vector2i] = [
		Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)
	]
	for d: Vector2i in dirs:
		var nr := row + d.y
		var nc := col + d.x
		if nr < 0 or nr >= dim or nc < 0 or nc >= dim:
			continue
		var n_idx := nr * dim + nc
		if n_idx >= 0 and n_idx < count:
			out.append(n_idx)
	return out


## 計算該格相鄰連動：
## - 同作連作：每鄰 +3% 產量（4 鄰上限 +12%）
## - 異作交配：每種 +3% 變異（4 鄰上限 +12%）
func get_plot_adjacency_info(index: int) -> Dictionary:
	var result := {
		"same_count": 0,
		"diff_species": 0,
		"yield_bonus": 0.0,
		"mutation_bonus": 0.0,
		"short_tag": "",
	}
	if index < 0 or index >= plots.size():
		return result
	var crop_id := str(plots[index].get("crop_id", ""))
	if crop_id.is_empty():
		return result

	var same := 0
	var diff_set: Dictionary = {}
	for adj_idx: int in get_adjacent_indices(index):
		if adj_idx >= plots.size():
			continue
		var adj_crop := str(plots[adj_idx].get("crop_id", ""))
		if adj_crop.is_empty():
			continue
		if adj_crop == crop_id:
			same += 1
		else:
			diff_set[adj_crop] = true

	var diff_count := diff_set.size()
	var y_bonus := float(same) * ADJ_MONO_YIELD_BONUS
	var m_bonus := float(diff_count) * ADJ_CROSS_MUTATION_BONUS
	result["same_count"] = same
	result["diff_species"] = diff_count
	result["yield_bonus"] = y_bonus
	result["mutation_bonus"] = m_bonus

	var tags: Array[String] = []
	if same > 0:
		tags.append("產+%d%%" % int(round(y_bonus * 100.0)))
	if diff_count > 0:
		tags.append("變+%d%%" % int(round(m_bonus * 100.0)))
	result["short_tag"] = " ".join(tags)
	return result


## 愛心幣變異研究社（15 級，每級 +1.2%，滿級 +18%）
func get_mutation_lab_level() -> int:
	return clampi(mutation_lab_level, 0, MUTATION_LAB_MAX_LEVEL)


func get_mutation_lab_bonus() -> float:
	return float(get_mutation_lab_level()) * MUTATION_LAB_BONUS_PER_LEVEL


func get_mutation_lab_upgrade_cost() -> int:
	if mutation_lab_level >= MUTATION_LAB_MAX_LEVEL:
		return -1
	var raw := float(MUTATION_LAB_BASE_COST) * pow(MUTATION_LAB_COST_GROWTH, float(mutation_lab_level))
	return maxi(5, int(round(raw / 5.0)) * 5)


func can_upgrade_mutation_lab() -> Dictionary:
	var cost := get_mutation_lab_upgrade_cost()
	if cost < 0:
		return {"ok": false, "reason": "研究社已滿級"}
	if _gm == null or not bool(_gm.call("has_resources", {"heart_coins": cost})):
		return {"ok": false, "reason": "愛心幣不足（需 %d）" % cost, "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_mutation_lab() -> Dictionary:
	var check := can_upgrade_mutation_lab()
	if not bool(check.get("ok", false)):
		return check
	var cost := int(check.get("cost", 0))
	if not bool(_gm.call("spend_resource", "heart_coins", cost)):
		return {"ok": false, "reason": "愛心幣不足"}
	mutation_lab_level += 1
	_gm.call("mark_dirty")
	mutation_lab_changed.emit(mutation_lab_level, get_mutation_lab_bonus())
	homestead_changed.emit()
	return {"ok": true, "level": mutation_lab_level, "bonus": get_mutation_lab_bonus()}


## 地力衰減：連續加速次數 streak -> 倍率（1.0 -> 0.70 -> 0.40 -> 0.15）
func get_plot_fertility_mult(index: int) -> float:
	if index < 0 or index >= plots.size():
		return 1.0
	var streak := clampi(int(plots[index].get("rush_streak", 0)), 0, FERTILITY_TABLE.size() - 1)
	return FERTILITY_TABLE[streak]


## 預測若再加速 1 次後的地力倍率
func get_plot_next_rush_fertility_mult(index: int) -> float:
	if index < 0 or index >= plots.size():
		return 1.0
	var next_streak := clampi(int(plots[index].get("rush_streak", 0)) + 1, 0, FERTILITY_TABLE.size() - 1)
	return FERTILITY_TABLE[next_streak]


func _tick_fertility_recovery() -> void:
	var now := _now()
	var changed := false
	for i in range(plots.size()):
		var p: Dictionary = plots[i]
		var streak := int(p.get("rush_streak", 0))
		if streak <= 0:
			continue
		var last_ts := float(p.get("last_rush_ts", 0.0))
		if last_ts <= 0.0:
			p["last_rush_ts"] = now
			continue
		var elapsed := now - last_ts
		if elapsed >= FERTILITY_RECOVER_SECONDS:
			var recover_steps := int(floor(elapsed / FERTILITY_RECOVER_SECONDS))
			p["rush_streak"] = maxi(0, streak - recover_steps)
			p["last_rush_ts"] = now if int(p["rush_streak"]) > 0 else 0.0
			changed = true
	if changed:
		crops_changed.emit()


## 取得該格完整變異機率拆解（硬上限 40%，再乘以地力倍率）：
## 回傳 { base, lab, adj, level, raw_total, capped_total, fertility, final_chance }
func get_plot_mutation_breakdown(index: int, crop_id: String = "") -> Dictionary:
	var cid := crop_id
	if cid.is_empty() and index >= 0 and index < plots.size():
		cid = str(plots[index].get("crop_id", ""))
	var base := BASE_MUTATION_CHANCE
	var lab := get_mutation_lab_bonus()
	var adj_info := get_plot_adjacency_info(index)
	var adj := float(adj_info.get("mutation_bonus", 0.0))
	var lv_bonus := get_crop_rare_bonus(cid) if not cid.is_empty() else 0.0
	var raw_total := base + lab + adj + lv_bonus
	var capped := minf(MUTATION_HARD_CAP, raw_total)
	var fertility := get_plot_fertility_mult(index)
	var final_chance := capped * fertility
	return {
		"base": base,
		"lab": lab,
		"adj": adj,
		"level": lv_bonus,
		"raw_total": raw_total,
		"capped_total": capped,
		"fertility": fertility,
		"final_chance": final_chance,
	}


## UI 用：該格目前的實際變異率（0~0.40）。
func get_plot_mutation_chance(index: int) -> float:
	return float(get_plot_mutation_breakdown(index).get("final_chance", 0.0))


func set_current_field(field_id: String) -> void:
	var clean := field_id.strip_edges()
	if clean.is_empty():
		clean = DEFAULT_FIELD_ID
	if current_field_id == clean:
		return
	current_field_id = clean
	if _gm != null:
		_gm.call("mark_dirty")
	homestead_changed.emit()


func get_mutation_codex(field_id: String = "") -> Dictionary:
	var fid := field_id if not field_id.is_empty() else current_field_id
	return (mutation_codex.get(fid, {}) as Dictionary).duplicate(true)


func get_all_mutation_codex() -> Dictionary:
	return mutation_codex.duplicate(true)


func _record_mutation(field_id: String, crop_id: String) -> Dictionary:
	var fid := field_id if not field_id.is_empty() else DEFAULT_FIELD_ID
	if not mutation_codex.has(fid):
		mutation_codex[fid] = {}
	var field_book: Dictionary = mutation_codex[fid] as Dictionary
	var is_new := not field_book.has(crop_id)
	var entry: Dictionary = field_book.get(crop_id, {}) as Dictionary
	var count := int(entry.get("count", 0)) + 1
	var crop_name := str((crop_by_id.get(crop_id, {}) as Dictionary).get("name", crop_id))
	var variant_name := "變異・%s" % crop_name
	field_book[crop_id] = {
		"count": count,
		"first_ts": float(entry.get("first_ts", _now())),
		"variant_name": variant_name,
	}
	mutation_codex[fid] = field_book
	if is_new:
		mutation_discovered.emit(fid, crop_id, "%s:%s" % [fid, crop_id])
	return {"is_new": is_new, "variant_name": variant_name, "count": count}


# ============================================================================
# 等級 / 農地數量（雙貨幣階梯擴充）
# ============================================================================

func get_level() -> int:
	var total := 0
	for id: Variant in building_levels.keys():
		total += int(building_levels[id])
	return maxi(1, total)


func get_plot_count() -> int:
	return clampi(plot_base_unlock + plot_bought, plot_base_unlock, plot_max)


func get_next_plot_unlock() -> Dictionary:
	var next_idx := get_plot_count()
	if next_idx >= plot_max:
		return {"currency": "none", "cost": -1, "is_first_heart": false}
	return get_slot_unlock_info(next_idx)


func get_plot_upgrade_cost() -> int:
	return int(get_next_plot_unlock().get("cost", -1))


## 資源價格字典（currency 是變數，不能直接寫成 {currency: cost} 的靜態字面值）。
func _resource_cost(currency: String, cost: int) -> Dictionary:
	var out: Dictionary = {}
	out[currency] = cost
	return out


func can_buy_plot() -> Dictionary:
	var info := get_next_plot_unlock()
	var cost := int(info.get("cost", -1))
	var currency := str(info.get("currency", "none"))
	if cost < 0:
		return {"ok": false, "reason": "農地已滿（%d 格）" % plot_max}
	if _gm != null and not bool(_gm.call("has_resources", _resource_cost(currency, cost))):
		var label := "愛心幣" if currency == "heart_coins" else "金幣"
		return {"ok": false, "reason": "%s不足（需 %d）" % [label, cost], "cost": cost, "currency": currency}
	return {
		"ok": true, "reason": "", "cost": cost, "currency": currency,
		"is_first_heart": bool(info.get("is_first_heart", false)),
	}


func buy_plot() -> Dictionary:
	var check := can_buy_plot()
	if not bool(check.get("ok", false)):
		return check
	var cost := int(check.get("cost", 0))
	var currency := str(check.get("currency", "gold"))
	if not bool(_gm.call("spend_resource", currency, cost)):
		return {"ok": false, "reason": "資源不足"}
	plot_bought += 1
	_sync_plots()
	_gm.call("mark_dirty")
	homestead_changed.emit()
	crops_changed.emit()
	return {"ok": true, "plots": get_plot_count(), "spent": cost, "currency": currency}


func _sync_plots() -> void:
	var target := get_plot_count()
	while plots.size() < target:
		plots.append(_empty_plot())
	# 只增不減：縮減會讓種好的作物消失


## 空地預設值（含循環播種與地力欄位；舊存檔會自動補齊）。
func _empty_plot(prev: Dictionary = {}) -> Dictionary:
	return {
		"crop_id": "",
		"ready_at": 0.0,
		"notified": true,
		"cycle": bool(prev.get("cycle", false)),
		"cycle_unlocked": bool(prev.get("cycle_unlocked", false)),
		"cycle_paused": bool(prev.get("cycle_paused", false)),
		"rush_streak": int(prev.get("rush_streak", 0)),
		"last_rush_ts": float(prev.get("last_rush_ts", 0.0)),
		"was_rushed": false,
	}


## 是否已永久解鎖循環播種。
func is_plot_cycle_unlocked(index: int) -> bool:
	if index < 0 or index >= plots.size():
		return false
	return bool(plots[index].get("cycle_unlocked", false))


func is_plot_cycle_on(index: int) -> bool:
	return is_plot_cycle_unlocked(index) and bool(plots[index].get("cycle", false))


func is_plot_cycle_paused(index: int) -> bool:
	if index < 0 or index >= plots.size():
		return false
	return bool(plots[index].get("cycle_paused", false))


func unlock_plot_cycle(index: int) -> Dictionary:
	if index < 0 or index >= plots.size():
		return {"ok": false, "reason": "沒有這塊農地"}
	var p: Dictionary = plots[index]
	if bool(p.get("cycle_unlocked", false)):
		return {"ok": false, "reason": "已解鎖"}
	if _gm == null or not bool(_gm.call("has_resources", {"heart_coins": CYCLE_UNLOCK_COST})):
		return {"ok": false, "reason": "愛心幣不足（需 %d）" % CYCLE_UNLOCK_COST}
	if not bool(_gm.call("spend_resource", "heart_coins", CYCLE_UNLOCK_COST)):
		return {"ok": false, "reason": "愛心幣不足"}
	p["cycle_unlocked"] = true
	p["cycle"] = true
	p["cycle_paused"] = false
	_gm.call("mark_dirty")
	_emit_plot_cycle(index)
	return {"ok": true, "spent": CYCLE_UNLOCK_COST}


func set_plot_cycle(index: int, enabled: bool) -> Dictionary:
	if index < 0 or index >= plots.size():
		return {"ok": false, "reason": "沒有這塊農地"}
	if not is_plot_cycle_unlocked(index):
		return {"ok": false, "reason": "尚未解鎖循環"}
	var p: Dictionary = plots[index]
	p["cycle"] = enabled
	if enabled:
		p["cycle_paused"] = false
		if get_plot_state(index) == PLOT_READY:
			_run_plot_cycle(index)
	_gm.call("mark_dirty")
	_emit_plot_cycle(index)
	return {"ok": true}


func _emit_plot_cycle(index: int) -> void:
	var p: Dictionary = plots[index] if index < plots.size() else {}
	plot_cycle_changed.emit(index, p.duplicate(true))


func _run_plot_cycle(index: int) -> Dictionary:
	if index < 0 or index >= plots.size():
		return {"ok": false, "reason": "沒有這塊農地"}
	if get_plot_state(index) != PLOT_READY:
		return {"ok": false, "reason": "還沒成熟"}

	var crop_id := str(plots[index].get("crop_id", ""))
	var out := {"ok": true, "harvested": {}, "restarted": false, "reason": ""}
	var report: Dictionary = harvest(index)
	if not bool(report.get("ok", false)):
		return {"ok": false, "reason": str(report.get("reason", "收成失敗"))}
	out["harvested"] = report.get("gained", {})

	var crop: Dictionary = crop_by_id.get(crop_id, {}) as Dictionary
	var seed_id := str(crop.get("seed_id", ""))
	var seeds := int((_gm.get("inventory") as Dictionary).get(seed_id, 0)) if _gm != null else 0
	if crop.is_empty() or seeds < 1:
		plots[index]["cycle"] = false
		plots[index]["cycle_paused"] = true
		out["reason"] = "缺種暫停"
		_gm.call("mark_dirty")
		_emit_plot_cycle(index)
		plot_cycle_changed.emit(index, {"harvested": out["harvested"], "restarted": false, "reason": out["reason"]})
		return out

	var planted: Dictionary = plant(index, crop_id)
	out["restarted"] = bool(planted.get("ok", false))
	if not out["restarted"]:
		plots[index]["cycle"] = false
		plots[index]["cycle_paused"] = true
		out["reason"] = str(planted.get("reason", "無法補種"))
	plot_cycle_changed.emit(index, {
		"harvested": out["harvested"], "restarted": out["restarted"], "reason": out["reason"],
	})
	return out


# ============================================================================
# 作物等級
# ============================================================================

func get_crop_level(crop_id: String) -> int:
	return maxi(1, int(crop_levels.get(crop_id, 1)))


## 圖鑑用：曾經收成過的作物。
func get_harvested_crops() -> Array[String]:
	return harvested_crops.duplicate()


## 曾經種植過的作物 id（圖鑑「種子」分頁的歷史紀錄）。
func get_planted_seeds() -> Array[String]:
	return planted_seeds.duplicate()


## 該作物的收成倍率（1 級 = 1.0，每級 +10%）。
func get_crop_yield_mult(crop_id: String) -> float:
	var mult := 1.0 + crop_yield_per_level * float(get_crop_level(crop_id) - 1)
	# 徽章加成：作物產量（crop_yield）。收成與卡片上的產出預覽都吃同一個倍率，
	# 玩家看到的數字才會等於實際拿到的量。
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null:
		mult *= float(ach.call("stat_multiplier", "crop_yield"))
	# 職業（冒險工匠）後場產出加成：查 SlimeLevelSystem 的統一入口。
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("get_backfield_mult"):
		mult *= float(slime.call("get_backfield_mult"))
	# 圖鑑【生態全圖鑑・農莊】與成就後場加成。
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("get_stat_modifiers"):
		var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		mult *= 1.0 + _num(cm, "farm_yield_percent", 0.0)
	return mult


## 已達成的稀有節點數（每 5 級 1 個）→ 額外加給變異機率。
func get_crop_rare_bonus(crop_id: String) -> float:
	return crop_rare_bonus_per_node * float(get_crop_node_count(crop_id))


func get_crop_node_count(crop_id: String) -> int:
	return int(float(get_crop_level(crop_id) - 1) / float(crop_rare_node_every))


## 升到下一級的價格：只吃金幣與「該作物本身的收成」。
func get_crop_upgrade_cost(crop_id: String) -> Dictionary:
	var crop: Dictionary = crop_by_id.get(crop_id, {}) as Dictionary
	if crop.is_empty():
		return {}
	var base_gain := int((crop.get("yield", {}) as Dictionary).get("crops", 0))
	if base_gain <= 0:
		base_gain = 1
	var factor := pow(crop_cost_growth, float(maxi(0, get_crop_level(crop_id) - 1)))
	return {
		"gold": maxi(1, int(round(float(base_gain) * crop_base_cost_gold * factor))),
		"crops": maxi(1, int(round(float(base_gain) * crop_base_cost_crops * factor))),
	}


func can_upgrade_crop(crop_id: String) -> Dictionary:
	var crop: Dictionary = crop_by_id.get(crop_id, {}) as Dictionary
	if crop.is_empty():
		return {"ok": false, "reason": "未知作物"}
	if get_level() < int(crop.get("unlock_level", 1)):
		return {"ok": false, "reason": "農莊等級不足"}
	if get_crop_level(crop_id) >= crop_max_level:
		return {"ok": false, "reason": "已達最高等級"}
	var cost := get_crop_upgrade_cost(crop_id)
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_crop(crop_id: String) -> Dictionary:
	var check := can_upgrade_crop(crop_id)
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	if _gm != null:
		for key: Variant in cost.keys():
			if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
				return {"ok": false, "reason": "資源不足"}
	var new_level := get_crop_level(crop_id) + 1
	crop_levels[crop_id] = new_level
	if _gm != null:
		_gm.call("mark_dirty")
	crop_level_changed.emit(crop_id, new_level)
	crops_changed.emit()
	homestead_changed.emit()
	return {"ok": true, "level": new_level}


# ============================================================================
# 農地
# ============================================================================

func get_plot_state(index: int) -> int:
	if index < 0 or index >= plots.size():
		return PLOT_EMPTY
	var p: Dictionary = plots[index]
	if str(p.get("crop_id", "")).is_empty():
		return PLOT_EMPTY
	return PLOT_READY if _now() >= float(p.get("ready_at", 0.0)) else PLOT_GROWING


func get_plot(index: int) -> Dictionary:
	if index < 0 or index >= plots.size():
		return {}
	return (plots[index] as Dictionary).duplicate()


func can_plant(index: int, crop_id: String) -> Dictionary:
	if index < 0 or index >= plots.size():
		return {"ok": false, "reason": "沒有這塊農地"}
	if not crop_by_id.has(crop_id):
		return {"ok": false, "reason": "未知作物"}
	if get_plot_state(index) != PLOT_EMPTY:
		return {"ok": false, "reason": "這塊地已經在種東西"}

	var crop: Dictionary = crop_by_id[crop_id] as Dictionary
	if get_level() < int(crop["unlock_level"]):
		return {"ok": false, "reason": "家園等級不足（需 %d）" % int(crop["unlock_level"])}

	# 有種子就吃種子（戰鬥／商店取得），沒種子才回到金幣成本。
	if _gm != null and int((_gm.get("inventory") as Dictionary).get(str(crop["seed_id"]), 0)) <= 0:
		var cost: Dictionary = crop["seed_cost"] as Dictionary
		if not bool(_gm.call("has_resources", cost)):
			return {"ok": false, "reason": "沒有種子，金幣也不足"}

	return {"ok": true}


func plant(index: int, crop_id: String) -> Dictionary:
	var check := can_plant(index, crop_id)
	if not bool(check.get("ok", false)):
		return check

	var crop: Dictionary = crop_by_id[crop_id] as Dictionary
	if _gm != null:
		if not _consume_seed_or_gold(crop):
			return {"ok": false, "reason": "資源不足"}

	var ready_at := _now() + float(crop["grow_minutes"]) * 60.0
	# 黃金時間：新種作物同享 5 倍速（生長時間 ÷5）。
	if _fever_active():
		ready_at = _now() + float(crop["grow_minutes"]) * 60.0 / 5.0
	var keep: Dictionary = plots[index] if index < plots.size() else {}
	plots[index] = {
		"crop_id": crop_id,
		"ready_at": ready_at,
		"notified": false,
		"cycle": bool(keep.get("cycle", false)),
		"cycle_unlocked": bool(keep.get("cycle_unlocked", false)),
		"cycle_paused": false,
		"rush_streak": int(keep.get("rush_streak", 0)),
		"last_rush_ts": float(keep.get("last_rush_ts", 0.0)),
		"was_rushed": false,
	}
	# 圖鑑「種子」分頁的歷史紀錄：種過就算，不需等到收成。
	if not crop_id.is_empty() and not planted_seeds.has(crop_id):
		planted_seeds.append(crop_id)
	crop_planted.emit(index, crop_id, ready_at)
	crops_changed.emit()
	homestead_changed.emit()
	_charge_fever()
	_check_mono_farm()
	return {"ok": true, "ready_at": ready_at}


## 彩蛋成就：整片（已解鎖的）農地同時都種同一種作物。
func _check_mono_farm() -> void:
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return
	var planted_ids: Dictionary = {}
	var filled := 0
	var unlocked := get_plot_count()
	for i in range(mini(unlocked, plots.size())):
		var p: Dictionary = plots[i]
		var plant_id := str(p.get("crop_id", ""))
		if plant_id.is_empty():
			return
		planted_ids[plant_id] = true
		filled += 1
		if planted_ids.size() > 1:
			return
	if filled > 0 and planted_ids.size() == 1:
		ach.call("bump", "mono_farm_done", 1)


## 種一格的實際扣款：優先扣該作物種子，沒有種子才扣金幣。
func _consume_seed_or_gold(crop: Dictionary) -> bool:
	if _gm == null:
		return true
	var seed_id := str(crop.get("seed_id", ""))
	if not seed_id.is_empty() and int((_gm.get("inventory") as Dictionary).get(seed_id, 0)) > 0:
		return bool(_gm.call("spend_resource", seed_id, 1))
	var cost: Dictionary = crop.get("seed_cost", {}) as Dictionary
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return false
	return true


## 一鍵種滿：把所有空地都種上指定作物，種子不足就種到用完／金幣不足為止。
func plant_all(crop_id: String) -> Dictionary:
	if not crop_by_id.has(crop_id):
		return {"ok": false, "reason": "未知作物", "planted": 0}
	if get_level() < int((crop_by_id[crop_id] as Dictionary)["unlock_level"]):
		return {"ok": false, "reason": "家園等級不足", "planted": 0}

	var planted := 0
	var last_reason := ""
	for i in range(plots.size()):
		if get_plot_state(i) != PLOT_EMPTY:
			continue
		var check := can_plant(i, crop_id)
		if not bool(check.get("ok", false)):
			last_reason = str(check.get("reason", "無法種植"))
			break
		var result := plant(i, crop_id)
		if not bool(result.get("ok", false)):
			last_reason = str(result.get("reason", "無法種植"))
			break
		planted += 1

	return {
		"ok": planted > 0,
		"planted": planted,
		"crop": str((crop_by_id[crop_id] as Dictionary).get("name", crop_id)),
		"reason": last_reason,
	}


## 收成後會拿到的資源摘要（給種子卡片顯示「收成後產出」）。
func get_crop_output_text(crop_id: String) -> String:
	if not crop_by_id.has(crop_id):
		return ""
	var crop: Dictionary = crop_by_id[crop_id] as Dictionary
	var mult := get_crop_yield_mult(crop_id)
	var parts: Array[String] = []
	for key: Variant in (crop.get("yield", {}) as Dictionary).keys():
		var amount := maxi(1, int(round(float(int((crop["yield"] as Dictionary)[key])) * mult)))
		parts.append("%s ×%d" % [_resource_short(str(key)), amount])
	return "　".join(parts)


func _resource_short(key: String) -> String:
	# ResourceNames 是 class_name 的靜態工具（不是 autoload），直接呼叫。
	return ResourceNames.short(key)


# ============================================================================
# 種子商店
# ============================================================================

## 種子金幣直購價（親民定價，確保休閒玩家不會缺種子）。
func get_seed_gold_price(crop_id: String) -> int:
	if not crop_by_id.has(crop_id):
		return -1
	var crop: Dictionary = crop_by_id[crop_id] as Dictionary
	var base := int((crop.get("seed_cost", {}) as Dictionary).get("gold", 0))
	return maxi(1, int(round(float(base) * seed_gold_price_mult)))


## 金幣買一個種子。回傳 {ok, paid}。
func buy_seed(crop_id: String, count: int = 1) -> Dictionary:
	if not crop_by_id.has(crop_id):
		return {"ok": false, "reason": "未知作物"}
	if get_level() < int((crop_by_id[crop_id] as Dictionary)["unlock_level"]):
		return {"ok": false, "reason": "家園等級不足"}
	var price := get_seed_gold_price(crop_id) * maxi(1, count)
	if _gm == null or not bool(_gm.call("spend_resource", "gold", price)):
		return {"ok": false, "reason": "金幣不足"}
	_gm.call("add_resource_from", "homestead", str((crop_by_id[crop_id] as Dictionary)["seed_id"]), maxi(1, count))
	crops_changed.emit()
	return {"ok": true, "paid": price}


## 種子兌換：把 N 個「A 作物種子」換成 1 個「下一階作物種子」。
func get_next_crop_id(crop_id: String) -> String:
	for i in range(crops.size() - 1):
		if str(crops[i]["id"]) == crop_id:
			return str(crops[i + 1]["id"])
	return ""


func exchange_seeds(from_crop_id: String) -> Dictionary:
	var to_crop_id := get_next_crop_id(from_crop_id)
	if to_crop_id.is_empty() or not crop_by_id.has(from_crop_id):
		return {"ok": false, "reason": "最高階種子不能兌換"}
	if get_level() < int((crop_by_id[to_crop_id] as Dictionary)["unlock_level"]):
		return {"ok": false, "reason": "家園等級不足，還沒解鎖下一階"}
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var from_seed := str((crop_by_id[from_crop_id] as Dictionary)["seed_id"])
	if not bool(_gm.call("spend_resource", from_seed, seed_exchange_in)):
		return {"ok": false, "reason": "低階種子不足（需 %d 個）" % seed_exchange_in}
	_gm.call("add_resource_from", "homestead", str((crop_by_id[to_crop_id] as Dictionary)["seed_id"]), seed_exchange_out)
	crops_changed.emit()
	return {"ok": true, "to": to_crop_id}


## 反向兌換：1 個高階種子換 2 個低階種子（保留折損，避免來回兌換刷種子）。
func get_prev_crop_id(crop_id: String) -> String:
	for i in range(1, crops.size()):
		if str(crops[i]["id"]) == crop_id:
			return str(crops[i - 1]["id"])
	return ""


func exchange_seeds_down(from_crop_id: String) -> Dictionary:
	var to_crop_id := get_prev_crop_id(from_crop_id)
	if to_crop_id.is_empty() or not crop_by_id.has(from_crop_id):
		return {"ok": false, "reason": "最低階種子不能往下換"}
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var from_seed := str((crop_by_id[from_crop_id] as Dictionary)["seed_id"])
	if not bool(_gm.call("spend_resource", from_seed, 1)):
		return {"ok": false, "reason": "沒有可換的高階種子"}
	_gm.call("add_resource_from", "homestead", str((crop_by_id[to_crop_id] as Dictionary)["seed_id"]), seed_exchange_down_out)
	crops_changed.emit()
	return {"ok": true, "to": to_crop_id, "gained": seed_exchange_down_out}


# ============================================================================
# 收成
# ============================================================================

func harvest(index: int) -> Dictionary:
	if get_plot_state(index) != PLOT_READY:
		return {"ok": false, "reason": "還沒成熟"}

	var p: Dictionary = plots[index]
	var crop_id := str(p.get("crop_id", ""))
	var crop: Dictionary = crop_by_id.get(crop_id, {}) as Dictionary
	if crop.is_empty():
		plots[index] = _empty_plot(plots[index])
		return {"ok": false, "reason": "作物資料遺失"}

	# 自然成熟（非加速）收成一次就把地力補滿；加速連刷則保留衰減層數。
	if not bool(p.get("was_rushed", false)):
		p["rush_streak"] = 0
		p["last_rush_ts"] = 0.0
	var fertility := get_plot_fertility_mult(index)

	var gained: Dictionary = {}
	var y: Dictionary = crop["yield"] as Dictionary
	var mult := get_crop_yield_mult(crop_id)
	# 相鄰同作連作：每鄰 +3%（4 鄰上限 +12%）。
	var adj_info := get_plot_adjacency_info(index)
	mult *= 1.0 + float(adj_info.get("yield_bonus", 0.0))
	# 黃金時間：收成數量 +50%。
	var fever_on := _fever_active()
	if fever_on:
		mult *= 1.5
	for key: Variant in y.keys():
		gained[str(key)] = maxi(1, int(round(float(int(y[key])) * mult)))

	if _gm != null:
		for key: Variant in gained.keys():
			_gm.call("add_resource_from", "homestead", str(key), int(gained[key]))

	# 變異判定：基礎 + 研究社 + 異作交配 + 作物等級節點，硬上限 40%，再乘地力。
	var breakdown := get_plot_mutation_breakdown(index, crop_id)
	var mutated := _rng.randf() < float(breakdown.get("final_chance", 0.0))
	var mutation_report: Dictionary = {}
	if mutated and _gm != null:
		# 變異精華：基礎 1 顆，每 5 級節點再 +1（滿級最多 5 顆）；地力低時同步打折。
		var essence := 1 + get_crop_node_count(crop_id)
		essence = maxi(1, int(round(float(essence) * fertility)))
		_gm.call("add_resource_from", "homestead", MUTATION_ESSENCE_ID, essence)
		gained[MUTATION_ESSENCE_ID] = int(gained.get(MUTATION_ESSENCE_ID, 0)) + essence
		mutation_report = _record_mutation(current_field_id, crop_id)
		mutation_report["essence"] = essence

	# 稀有變異伴生（變異黃金果實／香草葉）：地力不影響，只看作物等級。
	var rare := _roll_rare_drops(crop_id)
	for key: Variant in rare.keys():
		gained[str(key)] = int(gained.get(str(key), 0)) + int(rare[key])

	harvest_total += 1
	if not crop_id.is_empty() and not harvested_crops.has(crop_id):
		harvested_crops.append(crop_id)
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null and ach.has_method("bump_job"):
		ach.call("bump_job", "artisan_harvests", "artisan")
	plots[index] = _empty_plot(p)
	crop_harvested.emit(index, crop_id, gained)
	crops_changed.emit()
	homestead_changed.emit()
	_charge_fever()
	return {
		"ok": true, "gained": gained, "crop": crop, "fever": fever_on,
		"mutated": mutated, "mutation": mutation_report,
		"adjacency_bonus": float(adj_info.get("yield_bonus", 0.0)),
	}


## 黃金時間狀態（測試專案沒有 FeverSystem 時一律 false）。
func _fever_active() -> bool:
	var fever := get_node_or_null("/root/FeverSystem")
	return fever != null and bool(fever.call("is_active", "homestead"))


func _charge_fever() -> void:
	var fever := get_node_or_null("/root/FeverSystem")
	if fever != null:
		fever.call("add_charge", "homestead", 1)


## 觸發瞬間：場上所有生長中的作物剩餘時間 ÷5。
func _on_fever_triggered(domain: String, _duration: float = 0.0) -> void:
	if domain != "homestead":
		return
	var now := _now()
	var changed := false
	for i in range(plots.size()):
		var p: Dictionary = plots[i]
		if str(p.get("crop_id", "")).is_empty():
			continue
		var ready_at := float(p.get("ready_at", 0.0))
		if ready_at <= now:
			continue
		p["ready_at"] = now + (ready_at - now) / 5.0
		changed = true
	if changed:
		crops_changed.emit()
		homestead_changed.emit()
		if _gm != null:
			_gm.call("mark_dirty")


## 收成時的稀有伴生（變異黃金果實／香草葉）。
func _roll_rare_drops(crop_id: String) -> Dictionary:
	var table := get_node_or_null("/root/RareDropTable")
	if table == null:
		return {}
	var drops: Dictionary = table.call("roll", "homestead", {
		"level": get_crop_level(crop_id),
		"extra_chance": get_crop_rare_bonus(crop_id),
	}) as Dictionary
	if drops.is_empty() or _gm == null:
		return {}
	var out: Dictionary = {}
	for key: Variant in drops.keys():
		_gm.call("add_resource_from", "homestead", str(key), int(drops[key]))
		out[str(key)] = int(drops[key])
	return out


func _check_crops_ready() -> void:
	# 只發「剛成熟」的通知，不重複發
	for i in range(plots.size()):
		var p: Dictionary = plots[i]
		var crop_id := str(p.get("crop_id", ""))
		if crop_id.is_empty():
			continue
		var ready_at := float(p.get("ready_at", 0.0))
		if ready_at <= 0.0:
			continue
		if _now() >= ready_at and not bool(p.get("notified", false)):
			p["notified"] = true
			# 循環播種：成熟就自動收成並補種，成功就不發「可收成」通知。
			if bool(p.get("cycle", false)) and not bool(p.get("cycle_paused", false)):
				var res := _run_plot_cycle(i)
				if bool(res.get("restarted", false)):
					continue
			crop_ready.emit(i, crop_id)
			crops_changed.emit()


## 這塊地加速要幾顆愛心幣（ceil(剩餘分鐘/5)）。
func get_rush_cost(index: int) -> int:
	if index < 0 or index >= plots.size():
		return 0
	var p: Dictionary = plots[index]
	if str(p.get("crop_id", "")).is_empty():
		return 0
	var remaining := float(p.get("ready_at", 0.0)) - _now()
	if remaining <= 0.0:
		return 0
	var td := get_node_or_null("/root/TimerData")
	if td == null:
		return 0
	return int(td.call("accelerate_cost", remaining))


## 加速券：把所有生長中的作物往前推 seconds 秒（不扣愛心幣）。
## 加速券是寶箱自動發放、玩家沒有選擇權，所以不計入地力衰減（只有手動加速才扣）。
func apply_speed_boost(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var now := _now()
	var changed := false
	for i in range(plots.size()):
		var p: Dictionary = plots[i]
		if str(p.get("crop_id", "")).is_empty():
			continue
		if float(p.get("ready_at", 0.0)) <= now:
			continue
		p["ready_at"] = float(p.get("ready_at", 0.0)) - seconds
		if now >= float(p["ready_at"]):
			p["notified"] = false
		changed = true
	if changed:
		if _gm != null:
			_gm.call("mark_dirty")
		crops_changed.emit()


## 加速成熟：扣愛心幣，作物立刻可收。
func rush_plot(index: int) -> Dictionary:
	if index < 0 or index >= plots.size():
		return {"ok": false, "reason": "沒有這塊農地"}
	var p: Dictionary = plots[index]
	if str(p.get("crop_id", "")).is_empty():
		return {"ok": false, "reason": "這塊地沒有作物"}
	if get_plot_state(index) == PLOT_READY:
		return {"ok": false, "reason": "已經成熟了"}

	var cost := get_rush_cost(index)
	if cost > 0:
		if _gm == null or not bool(_gm.call("has_resources", {"heart_coins": cost})):
			return {"ok": false, "reason": "愛心幣不足（需 %d）" % cost}
		if not bool(_gm.call("spend_resource", "heart_coins", cost)):
			return {"ok": false, "reason": "愛心幣不足"}

	p["ready_at"] = _now()
	p["notified"] = false
	# 地力衰減：每次加速掉一層（最多第 4 層），變異率與精華同步打折。
	p["rush_streak"] = clampi(int(p.get("rush_streak", 0)) + 1, 0, FERTILITY_TABLE.size() - 1)
	p["last_rush_ts"] = _now()
	p["was_rushed"] = true
	plots[index] = p
	if _gm != null:
		_gm.call("mark_dirty")
	_check_crops_ready()
	crops_changed.emit()
	_charge_fever()
	return {
		"ok": true, "spent": cost,
		"fertility": get_plot_fertility_mult(index),
	}


func seconds_to_ready(index: int) -> int:
	if index < 0 or index >= plots.size():
		return 0
	var p: Dictionary = plots[index]
	if str(p.get("crop_id", "")).is_empty():
		return 0
	return maxi(0, int(ceil(float(p.get("ready_at", 0.0)) - _now())))


# ============================================================================
# 建築
# ============================================================================

## 舊存檔的建築 id 對應到新 id。
const LEGACY_BUILDING_IDS: Dictionary = {
	"mine_shed": "granary",
	"fish_pond": "greenhouse",
}


func _migrate_building_id(building_id: String) -> String:
	if LEGACY_BUILDING_IDS.has(building_id):
		return str(LEGACY_BUILDING_IDS[building_id])
	return building_id


func get_building_level(building_id: String) -> int:
	return int(building_levels.get(building_id, 0))


func get_building_cost(building_id: String) -> Dictionary:
	if not building_by_id.has(building_id):
		return {}
	var b: Dictionary = building_by_id[building_id] as Dictionary
	var level := get_building_level(building_id)
	var base: Dictionary = b["base_cost"] as Dictionary
	var growth := float(b["cost_growth"])

	var out: Dictionary = {}
	for key: Variant in base.keys():
		out[str(key)] = int(ceil(float(base[key]) * pow(growth, float(level))))
	return out


func can_upgrade(building_id: String) -> Dictionary:
	if not building_by_id.has(building_id):
		return {"ok": false, "reason": "未知建築"}
	var b: Dictionary = building_by_id[building_id] as Dictionary
	if get_level() < int(b["unlock_level"]):
		return {"ok": false, "reason": "家園等級不足（需 %d）" % int(b["unlock_level"])}

	var level := get_building_level(building_id)
	if level >= int(b["max_level"]):
		return {"ok": false, "reason": "已達最高等級"}

	var cost := get_building_cost(building_id)
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}

	return {"ok": true, "reason": "", "cost": cost}


func upgrade_building(building_id: String) -> Dictionary:
	var check := can_upgrade(building_id)
	if not bool(check.get("ok", false)):
		return check

	var cost := get_building_cost(building_id)
	if _gm != null:
		for key: Variant in cost.keys():
			if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
				return {"ok": false, "reason": "資源不足"}

	var before_level := get_level()
	building_levels[building_id] = get_building_level(building_id) + 1
	_sync_plots()

	building_upgraded.emit(building_id, get_building_level(building_id))
	buildings_changed.emit()
	homestead_changed.emit()

	var after_level := get_level()
	if after_level != before_level:
		level_changed.emit(after_level)

	return {"ok": true, "level": get_building_level(building_id)}


## 目前每小時總產出（所有建築加總）。
func get_hourly_output() -> Dictionary:
	var out: Dictionary = {}
	for b: Dictionary in buildings:
		var id := str(b["id"])
		var level := get_building_level(id)
		if level <= 0:
			continue
		var per_hour: Dictionary = b["per_hour"] as Dictionary
		for key: Variant in per_hour.keys():
			out[str(key)] = int(out.get(str(key), 0)) + int(per_hour[key]) * level
	return out


## 市集帶來的賣價加成。
func get_sell_bonus() -> float:
	var bonus := 0.0
	for b: Dictionary in buildings:
		var per_level := float(b.get("sell_bonus_per_level", 0.0))
		if per_level <= 0.0:
			continue
		bonus += per_level * float(get_building_level(str(b["id"])))
	return bonus


## 目前累積可領取的量（受 cap_hours 限制）。
func get_pending_output() -> Dictionary:
	var hourly := get_hourly_output()
	if hourly.is_empty():
		return {}

	var now := _now()
	var seconds := maxf(0.0, now - last_collect_ts)
	seconds = minf(seconds, collect_cap_hours * 3600.0)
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
			_gm.call("add_resource_from", "homestead", str(key), int(pending[key]))

	last_collect_ts = _now()
	passive_collected.emit(pending)
	homestead_changed.emit()
	return {"ok": true, "gained": pending}


## 統一離線介面：被動建築產出（受 collect_cap_hours 限制）。
func process_offline_time(elapsed_seconds: float) -> Dictionary:
	if elapsed_seconds <= 0.0:
		return {}
	var hourly := get_hourly_output()
	var hours := minf(elapsed_seconds / 3600.0, collect_cap_hours)
	var out: Dictionary = {}
	# 圖鑑套裝的產出加成：離線也要吃。
	var codex_mult := 1.0
	if _gm != null and _gm.has_method("codex_yield_mult"):
		codex_mult = float(_gm.call("codex_yield_mult", "farm"))
	for key: Variant in hourly.keys():
		var amount := int(floor(float(hourly[key]) * hours))
		if amount > 0:
			out[str(key)] = int(round(float(amount) * codex_mult))

	if not _offline_auto_allowed():
		return out
	var auto_rate := get_auto_rate_per_hour()
	var auto_hours := minf(elapsed_seconds / 3600.0, auto_cap_hours)
	for key: Variant in auto_rate.keys():
		var amount := int(floor(float(auto_rate[key]) * auto_hours))
		if amount > 0:
			out[str(key)] = int(out.get(str(key), 0)) + int(round(float(amount) * codex_mult))
	return out


## 這一層特權能不能離線套用自動產出（沒有特權系統時視為可以）。
func _offline_auto_allowed() -> bool:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return true
	return bool(priv.call("supports_offline_auto"))


# ============================================================================
# 自動耕種（佃農）
# ============================================================================

func get_farmer_interval() -> float:
	var interval := farmer_base_interval * pow(farmer_interval_decay, float(maxi(0, farmer_level - 1)))
	return maxf(farmer_min_interval, interval)


func get_farmer_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(farmer_cost_growth, float(maxi(0, farmer_level - 1)))
	for key: Variant in farmer_base_cost.keys():
		cost[str(key)] = int(round(_num(farmer_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_farmer() -> Dictionary:
	if farmer_level >= farmer_max_level:
		return {"ok": false, "reason": "佃農已滿級"}
	var cost := get_farmer_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_farmer() -> Dictionary:
	var check := can_upgrade_farmer()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}
	farmer_level += 1
	_gm.call("mark_dirty")
	farmer_changed.emit(farmer_level, get_farmer_interval())
	return {"ok": true, "level": farmer_level}


## 佃農會種「目前解鎖的最高階作物」。
func get_auto_crop() -> Dictionary:
	var level := get_level()
	var best: Dictionary = {}
	for crop: Dictionary in crops:
		if int(crop["unlock_level"]) <= level:
			best = crop
	return best


## 自動作業分級倍率（免費 1.0／特權 6.0）。
func _auto_privilege_mult() -> float:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return 1.0
	return float(priv.call("auto_speed_multiplier"))


## 每小時自動耕作產出（虛擬農地 × 每塊地收成量 ÷ 成長時間）。
func get_auto_rate_per_hour() -> Dictionary:
	if not auto_enabled:
		return {}
	var crop := get_auto_crop()
	if crop.is_empty():
		return {}
	var grow_seconds := maxf(60.0, float(crop["grow_minutes"]) * 60.0)
	grow_seconds /= _auto_privilege_mult()
	var cycles_per_hour := 3600.0 / grow_seconds
	var out: Dictionary = {}
	var yields: Dictionary = crop["yield"] as Dictionary
	for key: Variant in yields.keys():
		var amount := int(floor(float(int(yields[key])) * cycles_per_hour * float(farmer_virtual_plots)))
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
		return {"ok": false, "reason": "佃農還沒有收成"}
	if _gm != null:
		for key: Variant in pending.keys():
			_gm.call("add_resource_from", "homestead", str(key), int(pending[key]))
	auto_last_ts = _now()
	_gm.call("mark_dirty")
	_record_artisan_harvest()
	auto_progress_changed.emit({}, get_auto_rate_per_hour())
	return {"ok": true, "gained": pending}


## 工匠【戰場工程師】的另一半條件：後場收成次數。
func _record_artisan_harvest() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	var ach := get_node_or_null("/root/AchievementSystem")
	if slime == null or ach == null:
		return
	var codex := get_node_or_null("/root/CodexSystem")
	var is_artisan := str(slime.get("job_id")) == "artisan"
	if not is_artisan and codex != null and codex.has_method("is_unlocked"):
		is_artisan = bool(codex.call("is_unlocked", "job:artisan"))
	if is_artisan:
		ach.call("bump", "artisan_turrets_deployed", 1)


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

	building_levels.clear()
	var saved_levels: Variant = section.get("buildings", {})
	if typeof(saved_levels) == TYPE_DICTIONARY:
		for key: Variant in (saved_levels as Dictionary).keys():
			var id := _migrate_building_id(str(key))
			var level := maxi(0, int(_num(saved_levels, key, 0.0)))
			# 舊建築改名後等級併到新 id（取較高者，不讓玩家白花錢）。
			building_levels[id] = maxi(int(building_levels.get(id, 0)), level)

	plots.clear()
	var saved_plots: Variant = section.get("plots", [])
	if typeof(saved_plots) == TYPE_ARRAY:
		for item: Variant in (saved_plots as Array):
			if typeof(item) != TYPE_DICTIONARY:
				plots.append(_empty_plot())
				continue
			var p: Dictionary = item as Dictionary
			var crop_id := str(p.get("crop_id", ""))
			if not crop_id.is_empty() and not crop_by_id.has(crop_id):
				crop_id = ""
			plots.append({
				"crop_id": crop_id,
				"ready_at": _num(p, "ready_at", 0.0),
				"notified": crop_id.is_empty() or _num(p, "ready_at", 0.0) <= _now(),
				"cycle": bool(p.get("cycle", false)),
				"cycle_unlocked": bool(p.get("cycle_unlocked", false)),
				"cycle_paused": bool(p.get("cycle_paused", false)),
				"rush_streak": clampi(int(_num(p, "rush_streak", 0.0)), 0, FERTILITY_TABLE.size() - 1),
				"last_rush_ts": _num(p, "last_rush_ts", 0.0),
				"was_rushed": bool(p.get("was_rushed", false)),
			})

	# 舊存檔的農地是「建築等級解鎖」，換季後改成金幣／愛心幣擴充。
	crop_levels.clear()
	var saved_crop_levels: Variant = section.get("crop_levels", {})
	if typeof(saved_crop_levels) == TYPE_DICTIONARY:
		for key: Variant in (saved_crop_levels as Dictionary).keys():
			var cid := str(key)
			if crop_by_id.has(cid):
				crop_levels[cid] = clampi(int(_num(saved_crop_levels, key, 1.0)), 1, crop_max_level)

	harvest_total = maxi(0, int(_num(section, "harvest_total", 0.0)))
	harvested_crops.clear()
	for item: Variant in (section.get("harvested_crops", []) as Array):
		var cid := str(item)
		if not cid.is_empty() and not harvested_crops.has(cid):
			harvested_crops.append(cid)

	planted_seeds.clear()
	for item2: Variant in (section.get("planted_seeds", []) as Array):
		var pid := str(item2)
		if not pid.is_empty() and not planted_seeds.has(pid):
			planted_seeds.append(pid)
	for cid2: String in harvested_crops:
		if not planted_seeds.has(cid2):
			planted_seeds.append(cid2)
	plot_bought = clampi(int(_num(section, "plot_bought", 0.0)), 0, plot_max - plot_base_unlock)
	if not section.has("plot_bought") and typeof(saved_plots) == TYPE_ARRAY:
		plot_bought = clampi((saved_plots as Array).size() - plot_base_unlock,
			0, plot_max - plot_base_unlock)

	mutation_lab_level = clampi(int(_num(section, "mutation_lab_level", 0.0)), 0, MUTATION_LAB_MAX_LEVEL)
	current_field_id = str(section.get("current_field_id", DEFAULT_FIELD_ID))
	if current_field_id.is_empty():
		current_field_id = DEFAULT_FIELD_ID

	mutation_codex.clear()
	var saved_codex: Variant = section.get("mutation_codex", {})
	if typeof(saved_codex) == TYPE_DICTIONARY:
		for field_key: Variant in (saved_codex as Dictionary).keys():
			var book: Variant = (saved_codex as Dictionary)[field_key]
			if typeof(book) != TYPE_DICTIONARY:
				continue
			mutation_codex[str(field_key)] = (book as Dictionary).duplicate(true)

	last_collect_ts = _num(section, "collect_ts", _now())

	farmer_level = clampi(int(_num(section, "farmer_level", float(farmer_level))), 1, farmer_max_level)
	auto_last_ts = _num(section, "auto_ts", _now())
	if auto_last_ts <= 0.0:
		auto_last_ts = _now()
	farmer_changed.emit(farmer_level, get_farmer_interval())
	mutation_lab_changed.emit(mutation_lab_level, get_mutation_lab_bonus())

	_build_default_state()
	_sync_plots()

	homestead_changed.emit()
	crops_changed.emit()
	buildings_changed.emit()


func _push_save_section() -> void:
	if _gm == null:
		return

	var packed_plots: Array = []
	for p: Dictionary in plots:
		packed_plots.append({
			"crop_id": str(p.get("crop_id", "")),
			"ready_at": float(p.get("ready_at", 0.0)),
			"cycle": bool(p.get("cycle", false)),
			"cycle_unlocked": bool(p.get("cycle_unlocked", false)),
			"cycle_paused": bool(p.get("cycle_paused", false)),
			"rush_streak": int(p.get("rush_streak", 0)),
			"last_rush_ts": float(p.get("last_rush_ts", 0.0)),
			"was_rushed": bool(p.get("was_rushed", false)),
		})

	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"buildings": building_levels.duplicate(),
		"plots": packed_plots,
		"collect_ts": last_collect_ts,
		"farmer_level": farmer_level,
		"auto_ts": auto_last_ts,
		"plot_bought": plot_bought,
		"harvest_total": harvest_total,
		"harvested_crops": harvested_crops.duplicate(),
		"planted_seeds": planted_seeds.duplicate(),
		"crop_levels": crop_levels.duplicate(),
		"mutation_lab_level": mutation_lab_level,
		"mutation_codex": mutation_codex.duplicate(true),
		"current_field_id": current_field_id,
	})


# ============================================================================
# 小工具
# ============================================================================

func _now() -> float:
	# 一律走 GameManager 的 now_unix()：開發時的時間加速才會全系統一致。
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
