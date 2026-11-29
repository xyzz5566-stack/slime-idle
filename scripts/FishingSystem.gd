extends Node

## ============================================================================
## FishingSystem.gd — 魚槍射魚（資料層）
## 建議 Autoload 名稱：FishingSystem（必須排在 GameManager 之後）
##
## 職責：
## 1. 維護魚群狀態（游動位置、速度、深度帶、稀有度）。
## 2. 射擊判定（命中 = 距離魚中心 < aim_assist_radius + 魚半徑）。
## 3. 體力（每局消耗 1 點，30 分鐘回 1 點）。
## 4. 結算獎勵進 GameManager.inventory。
##
## 不含 UI。魚種資料全部來自 res://data/fishing.json。
##
## 設計原則：難度刻意壓低。
##   - 命中半徑大（aim_assist_radius 預設 34）
##   - 魚速不快（42~88 px/s，視窗寬 1080 時很從容）
##   - 稀有魚只是「深一點、快一點」，不是消失快
## ============================================================================

signal fish_spawned(fish: Dictionary)
signal fish_shot(fish: Dictionary, gained: Dictionary)
signal session_started(duration: float)
signal session_ended(report: Dictionary)
signal stamina_changed(current: int, maximum: int)
signal score_changed(score: int)
## 首次釣到某魚種（魚拓圖鑑解鎖）；UI 可用來播「新圖鑑！」提示。
signal species_discovered(fish_id: String, name: String, rarity: String)
signal net_changed(level: int, interval_seconds: float)
signal spear_changed(level: int, speed: float, radius: float)
signal auto_progress_changed(pending: Dictionary, rate_per_hour: Dictionary)
signal item_changed(item_id: String, owned: int)

const CONFIG_PATH: String = "res://data/fishing.json"
const SAVE_SECTION_ID: String = "fishing"

## 一局的狀態
const STATE_IDLE: int = 0
const STATE_ACTIVE: int = 1

var duration_seconds: float = 45.0
var stamina_max: int = 12
var stamina_refill_seconds: float = 1800.0
var aim_assist_radius: float = 34.0
var max_alive: int = 7
var spawn_interval: float = 0.9
var bonus_fish_per_10_score: int = 1

## --- 魚網（自動掛機捕魚）--------------------------------------------------
var auto_enabled: bool = true
var auto_base_fish_per_hour: float = 18.0
var auto_cap_hours: float = 8.0
var net_level: int = 1
var net_max_level: int = 15
var net_base_interval: float = 200.0
var net_interval_decay: float = 0.93
var net_min_interval: float = 45.0
var net_yield_bonus_per_level: float = 0.15
var net_base_cost: Dictionary = {"gold": 260, "fish": 15}
var net_cost_growth: float = 1.55
var auto_gold_per_hour: float = 90.0
var auto_last_ts: float = 0.0

var fish_types: Array[Dictionary] = []
var _total_weight: int = 0

var stamina: float = 12.0
var _last_stamina_ts: float = 0.0

## --- 魚槍（主動射擊：真的飛一根魚叉，飛行中不判定）--------------------
## 升級吃礦石：讓挖礦有存在的理由，各區域產出互相連動。
var spear_level: int = 1
var spear_max_level: int = 10
var spear_base_speed: float = 560.0
var spear_speed_per_level: float = 70.0
var spear_base_radius: float = 30.0
var spear_radius_per_level: float = 4.0
var spear_base_cost: Dictionary = {"ore": 40}
var spear_cost_growth: float = 1.6

## --- 主動撒網（範圍捕撈，冷卻制）----------------------------------------
## 刻意不做消耗品：消耗品會讓玩家一直買網，金幣產地又回到工具而不是戰鬥。
var throw_net_level: int = 1
var throw_net_max_level: int = 8
var throw_net_base_cooldown: float = 75.0
var throw_net_cooldown_decay: float = 0.94
var throw_net_min_cooldown: float = 40.0
var throw_net_base_radius: float = 170.0
var throw_net_radius_per_level: float = 22.0
var throw_net_score_factor: float = 0.5
var throw_net_base_cost: Dictionary = {"fish": 60, "gold": 400}
var throw_net_cost_growth: float = 1.55
var throw_net_last_ts: float = 0.0

## 飛行中的魚叉：{id, pos: Vector2, dir: Vector2, speed: float, traveled: float, max_dist: float}
var spears: Array[Dictionary] = []

## --- 付費道具（愛心幣購買，永久持有、可疊加）----------------------------
## 這是唯一花錢能「變強」的地方，所以刻意走愛心幣（不可賣、不常態產出），
## 不碰金幣產地。道具只在計算最終數值時疊加，不改等級。
var item_defs: Array[Dictionary] = []
var item_owned: Dictionary = {}          ## id -> 已購買數量
var item_currency: String = "heart_coins"

var state: int = STATE_IDLE
var time_left: float = 0.0
var score: int = 0
var hits: int = 0
var shots: int = 0
var session_gains: Dictionary = {}

## 魚拓圖鑑：已釣到的魚種 id（永久，寫進存檔）。
var discovered_species: Dictionary = {}

## 活著的魚：{id, type_id, x, y_norm, speed, dir, size, rarity, score, drop}
var alive: Array[Dictionary] = []

## 視窗尺寸由 UI 告知（魚在歸一化座標裡游，避免解析度耦合）
var field_size: Vector2 = Vector2(1080.0, 900.0)

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _spawn_timer: float = 0.0
var _next_id: int = 0


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_rng.randomize()
	_load_config()

	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _on_game_loaded)
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if bool(_gm.call("is_game_ready")):
			_restore_from_save()


func _process(delta: float) -> void:
	_tick_stamina()

	# 待機時魚照樣游：進入釣魚頁就能直接看到場景，不用先按「開始」才發現有水。
	if state != STATE_ACTIVE:
		_move_fish(delta)
		_spawn_logic(delta)
		return

	time_left = maxf(0.0, time_left - delta)
	_move_fish(delta)
	_move_spears(delta)
	_spawn_logic(delta)

	if time_left <= 0.0:
		_end_session()


# ============================================================================
# 設定
# ============================================================================

func _load_config() -> void:
	if _gm == null:
		return
	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		push_warning("FishingSystem: 找不到 %s，使用預設值。" % CONFIG_PATH)
		return

	var s: Dictionary = _dict(cfg, "session")
	duration_seconds = maxf(5.0, _num(s, "duration_seconds", duration_seconds))
	stamina_max = maxi(1, int(_num(s, "stamina_max", float(stamina_max))))
	var minutes := maxf(0.1, _num(s, "stamina_refill_minutes", 30.0))
	stamina_refill_seconds = minutes * 60.0
	aim_assist_radius = maxf(4.0, _num(s, "aim_assist_radius", aim_assist_radius))

	var sp: Dictionary = _dict(cfg, "spawn")
	max_alive = maxi(1, int(_num(sp, "max_alive", float(max_alive))))
	spawn_interval = maxf(0.05, _num(sp, "spawn_interval", spawn_interval))

	var rw: Dictionary = _dict(cfg, "rewards")
	bonus_fish_per_10_score = maxi(0, int(_num(rw, "bonus_fish_per_10_score", 1)))

	fish_types.clear()
	_total_weight = 0
	var list: Variant = cfg.get("fish", [])
	if typeof(list) == TYPE_ARRAY:
		for item: Variant in (list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var f: Dictionary = item as Dictionary
			var entry := {
				"id": str(f.get("id", "")),
				"name": str(f.get("name", "")),
				"rarity": str(f.get("rarity", "common")),
				"size": maxf(8.0, _num(f, "size", 24.0)),
				"depth_band": _band(f, "depth_band"),
				"speed": maxf(1.0, _num(f, "speed", 45.0)),
				"score": maxi(1, int(_num(f, "score", 1))),
				"drop": _dict(f, "drop"),
				"weight": maxi(1, int(_num(f, "weight", 10))),
			}
			if str(entry["id"]).is_empty():
				continue
			fish_types.append(entry)
			_total_weight += int(entry["weight"])

	stamina = float(stamina_max)

	_load_spear_config(cfg)
	_load_throw_net_config(cfg)
	_load_items_config(cfg)
	_load_auto_config(cfg)


func _load_spear_config(cfg: Dictionary) -> void:
	var sp: Dictionary = _dict(cfg, "spear")
	if sp.is_empty():
		return
	spear_max_level = maxi(1, int(_num(sp, "max_level", float(spear_max_level))))
	spear_base_speed = maxf(60.0, _num(sp, "base_travel_speed", spear_base_speed))
	spear_speed_per_level = maxf(0.0, _num(sp, "speed_per_level", spear_speed_per_level))
	spear_base_radius = maxf(4.0, _num(sp, "base_hit_radius", spear_base_radius))
	spear_radius_per_level = maxf(0.0, _num(sp, "radius_per_level", spear_radius_per_level))
	spear_cost_growth = maxf(1.01, _num(sp, "cost_growth", spear_cost_growth))
	var cost: Variant = sp.get("base_upgrade_cost", {})
	if typeof(cost) == TYPE_DICTIONARY:
		spear_base_cost = (cost as Dictionary).duplicate(true)


func _load_throw_net_config(cfg: Dictionary) -> void:
	var nt: Dictionary = _dict(cfg, "net_throw")
	if nt.is_empty():
		return
	throw_net_max_level = maxi(1, int(_num(nt, "max_level", float(throw_net_max_level))))
	throw_net_base_cooldown = maxf(5.0, _num(nt, "base_cooldown_seconds", throw_net_base_cooldown))
	throw_net_cooldown_decay = clampf(_num(nt, "cooldown_decay", throw_net_cooldown_decay), 0.1, 1.0)
	throw_net_min_cooldown = maxf(2.0, _num(nt, "min_cooldown_seconds", throw_net_min_cooldown))
	throw_net_base_radius = maxf(30.0, _num(nt, "base_radius", throw_net_base_radius))
	throw_net_radius_per_level = maxf(0.0, _num(nt, "radius_per_level", throw_net_radius_per_level))
	throw_net_score_factor = clampf(_num(nt, "score_factor", throw_net_score_factor), 0.0, 1.0)
	throw_net_cost_growth = maxf(1.01, _num(nt, "cost_growth", throw_net_cost_growth))
	var cost: Variant = nt.get("base_upgrade_cost", {})
	if typeof(cost) == TYPE_DICTIONARY:
		throw_net_base_cost = (cost as Dictionary).duplicate(true)


func _load_items_config(cfg: Dictionary) -> void:
	var it: Dictionary = _dict(cfg, "items")
	item_defs.clear()
	if it.is_empty():
		return
	item_currency = str(it.get("currency", item_currency))
	var list: Variant = it.get("list", [])
	if typeof(list) != TYPE_ARRAY:
		return
	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var raw: Dictionary = item as Dictionary
		var id := str(raw.get("id", ""))
		if id.is_empty():
			continue
		var effect: Dictionary = _dict(raw, "effect")
		var kind := str(effect.get("kind", ""))
		if kind.is_empty():
			continue
		item_defs.append({
			"id": id,
			"name": str(raw.get("name", id)),
			"desc": str(raw.get("desc", "")),
			"price": maxi(1, int(_num(raw, "price", 1.0))),
			"max_stack": maxi(1, int(_num(raw, "max_stack", 1.0))),
			"kind": kind,
			"value": _num(effect, "value", 0.0),
			"color": str(raw.get("color", "#ffd166")),
		})


## 某種效果目前累積多少（例：spear_radius 的所有道具加成）。
func get_item_bonus(kind: String) -> float:
	var total := 0.0
	for def: Dictionary in item_defs:
		if str(def["kind"]) != kind:
			continue
		var owned := int(item_owned.get(str(def["id"]), 0))
		if owned <= 0:
			continue
		total += float(def["value"]) * float(owned)
	return total


func get_item_def(id: String) -> Dictionary:
	for def: Dictionary in item_defs:
		if str(def["id"]) == id:
			return def
	return {}


func get_item_owned(id: String) -> int:
	return int(item_owned.get(id, 0))


## 下一次購買要多少錢（價格不隨數量變，維持單純：上限 3~5 個）。
func get_item_price(id: String) -> int:
	var def := get_item_def(id)
	if def.is_empty():
		return 0
	return int(def["price"])


func can_buy_item(id: String) -> Dictionary:
	var def := get_item_def(id)
	if def.is_empty():
		return {"ok": false, "reason": "沒有這個道具"}
	var owned := get_item_owned(id)
	var cap := int(def["max_stack"])
	if owned >= cap:
		return {"ok": false, "reason": "已達持有上限（%d）" % cap}
	var price := int(def["price"])
	if _gm != null and not bool(_gm.call("has_resources", {item_currency: price})):
		return {"ok": false, "reason": "愛心幣不足", "price": price}
	return {"ok": true, "reason": "", "price": price}


func buy_item(id: String) -> Dictionary:
	var check := can_buy_item(id)
	if not bool(check.get("ok", false)):
		return check
	var price := int(check.get("price", 0))
	if _gm != null and not bool(_gm.call("spend_resource", item_currency, price)):
		return {"ok": false, "reason": "愛心幣不足"}
	item_owned[id] = get_item_owned(id) + 1
	if _gm != null:
		_gm.call("mark_dirty")
	item_changed.emit(id, int(item_owned[id]))
	spear_changed.emit(spear_level, get_spear_speed(), get_spear_radius())
	return {"ok": true, "owned": int(item_owned[id])}


func _load_auto_config(cfg: Dictionary) -> void:
	var a: Dictionary = _dict(cfg, "auto")
	if a.is_empty():
		return
	auto_enabled = bool(a.get("enabled", auto_enabled))
	auto_base_fish_per_hour = maxf(0.0, _num(a, "base_fish_per_hour", auto_base_fish_per_hour))
	auto_cap_hours = maxf(0.1, _num(a, "cap_hours", auto_cap_hours))

	var net: Dictionary = _dict(a, "net")
	if not net.is_empty():
		net_max_level = maxi(1, int(_num(net, "max_level", float(net_max_level))))
		net_base_interval = maxf(10.0, _num(net, "base_interval_seconds", net_base_interval))
		net_interval_decay = clampf(_num(net, "interval_decay", net_interval_decay), 0.1, 1.0)
		net_min_interval = maxf(5.0, _num(net, "min_interval_seconds", net_min_interval))
		net_cost_growth = maxf(1.01, _num(net, "cost_growth", net_cost_growth))
		var base_cost: Variant = net.get("base_upgrade_cost", {})
		if typeof(base_cost) == TYPE_DICTIONARY:
			net_base_cost = (base_cost as Dictionary).duplicate(true)

	var bonus: Dictionary = _dict(a, "net_level_bonus")
	net_yield_bonus_per_level = maxf(0.0, _num(bonus, "per_level", net_yield_bonus_per_level))

	var byp: Dictionary = _dict(a, "byproducts")
	auto_gold_per_hour = maxf(0.0, _num(byp, "gold_per_hour", auto_gold_per_hour))


func _band(source: Dictionary, key: String) -> Vector2:
	var value: Variant = source.get(key, [])
	if typeof(value) == TYPE_ARRAY:
		var arr: Array = value
		if arr.size() >= 2:
			return Vector2(clampf(float(arr[0]), 0.0, 1.0), clampf(float(arr[1]), 0.0, 1.0))
	return Vector2(0.1, 0.9)


# ============================================================================
# 體力
# ============================================================================

func get_stamina() -> int:
	return int(floor(stamina))


## 體力上限 = 基礎值 + 道具「備用魚鉤」加成。
func get_stamina_max() -> int:
	return stamina_max + int(round(get_item_bonus("stamina_max")))


func seconds_to_stamina_full() -> int:
	var cap := get_stamina_max()
	if stamina >= float(cap) or stamina_refill_seconds <= 0.0:
		return 0
	return int(ceil((float(cap) - stamina) / stamina_refill_seconds * stamina_refill_seconds))


func _tick_stamina() -> void:
	var now := _now()
	var elapsed := now - _last_stamina_ts
	_last_stamina_ts = now
	if elapsed <= 0.0 or stamina >= float(get_stamina_max()):
		return
	# 時間跳太大視為異常，不給暴利
	if elapsed > 86400.0 * 30.0:
		return
	var gained := elapsed / stamina_refill_seconds
	stamina = minf(float(get_stamina_max()), stamina + gained)


# ============================================================================
# 開始 / 結束一局
# ============================================================================

func can_start() -> Dictionary:
	if state == STATE_ACTIVE:
		return {"ok": false, "reason": "已經在狩獵中"}
	if get_stamina() < 1:
		return {"ok": false, "reason": "體力不足，等它回復"}
	if fish_types.is_empty():
		return {"ok": false, "reason": "沒有魚種資料"}
	return {"ok": true}


func start_session() -> Dictionary:
	var check := can_start()
	if not bool(check.get("ok", false)):
		return check

	stamina = maxf(0.0, stamina - 1.0)
	stamina_changed.emit(get_stamina(), get_stamina_max())

	state = STATE_ACTIVE
	time_left = duration_seconds
	score = 0
	hits = 0
	shots = 0
	session_gains = {}
	# 不清空魚群：待機時魚已在游，開始後直接接管，畫面不會「閃一下全部消失」。
	spears.clear()
	_spawn_timer = 0.0

	session_started.emit(duration_seconds)
	return {"ok": true, "duration": duration_seconds}


func end_session_now() -> Dictionary:
	if state != STATE_ACTIVE:
		return {"ok": false, "reason": "沒有進行中的狩獵"}
	_end_session()
	return {"ok": true}


func _end_session() -> void:
	state = STATE_IDLE
	alive.clear()
	spears.clear()

	var gained: Dictionary = session_gains.duplicate()
	# 分數加成：額外魚獲（不跨區換礦石）
	if bonus_fish_per_10_score > 0 and score >= 10:
		var bonus := int(score / 10.0) * bonus_fish_per_10_score
		if bonus > 0:
			gained["fish"] = int(gained.get("fish", 0)) + bonus

	var report := {
		"score": score,
		"hits": hits,
		"shots": shots,
		"accuracy": 0.0 if shots == 0 else float(hits) / float(shots),
		"gained": gained,
	}

	_apply_gain(gained)
	session_gains = {}
	session_ended.emit(report)


# ============================================================================
# 魚群
# ============================================================================

func _spawn_logic(delta: float) -> void:
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	_spawn_timer = spawn_interval

	if alive.size() >= max_alive:
		return
	_spawn_one()


func _pick_type() -> Dictionary:
	if _total_weight <= 0:
		return {}
	var roll := _rng.randi_range(1, _total_weight)
	var acc := 0
	for f: Dictionary in fish_types:
		acc += int(f["weight"])
		if roll <= acc:
			return f
	return fish_types[fish_types.size() - 1]


func _spawn_one() -> void:
	var t := _pick_type()
	if t.is_empty():
		return

	var band: Vector2 = t["depth_band"]
	var y_norm := _rng.randf_range(band.x, band.y)
	var from_left := _rng.randf() < 0.5
	var speed := float(t["speed"]) # px/s
	var size := float(t["size"])

	# 大型魚游慢一點（體型大本來就慢），讓稀有魚不會因大而更難打
	var speed_scale := clampf(28.0 / maxf(size, 12.0), 0.7, 1.25)

	var fish := {
		"id": _next_id,
		"type_id": str(t["id"]),
		"name": str(t["name"]),
		"rarity": str(t["rarity"]),
		"size": size,
		"score": int(t["score"]),
		"drop": (t["drop"] as Dictionary).duplicate(),
		"y_norm": y_norm,
		"x": -size if from_left else field_size.x + size,
		"dir": 1.0 if from_left else -1.0,
		"speed": speed * speed_scale,
		"phase": _rng.randf_range(0.0, TAU),
	}
	_next_id += 1
	alive.append(fish)
	fish_spawned.emit(fish)


func _move_fish(delta: float) -> void:
	var out: Array[Dictionary] = []
	for fish: Dictionary in alive:
		fish["x"] = float(fish["x"]) + float(fish["dir"]) * float(fish["speed"]) * delta
		# 上下微微擺動，讓靜止時也不死板
		fish["phase"] = float(fish["phase"]) + delta * 1.6

		var margin := float(fish["size"]) * 2.0
		var x := float(fish["x"])
		if float(fish["dir"]) > 0.0 and x > field_size.x + margin:
			continue
		if float(fish["dir"]) < 0.0 and x < -margin:
			continue
		out.append(fish)
	alive = out


## 魚在畫面上的實際位置（含擺動）。
func fish_position(fish: Dictionary) -> Vector2:
	var base_y := float(fish["y_norm"]) * field_size.y
	var bob := sin(float(fish["phase"])) * 6.0
	return Vector2(float(fish["x"]), base_y + bob)


# ============================================================================
# 魚槍飛行
# ============================================================================

func get_spear_speed() -> float:
	return spear_base_speed + spear_speed_per_level * float(maxi(0, spear_level - 1)) \
		+ get_item_bonus("spear_speed")


func get_spear_radius() -> float:
	return spear_base_radius + spear_radius_per_level * float(maxi(0, spear_level - 1)) \
		+ get_item_bonus("spear_radius")


## 從槍口射出魚叉。魚槍真的會飛，命中判定發生在飛行途中。
## 回傳 {ok, traveled:0, target:pos}；實際命中由 _move_spears 判定。
func fire_spear(from_pos: Vector2, target_pos: Vector2) -> Dictionary:
	if state != STATE_ACTIVE:
		return {"ok": false, "reason": "不在狩獵中"}

	var dir := target_pos - from_pos
	if dir.length() < 1.0:
		dir = Vector2(0, -1)
	dir = dir.normalized()

	shots += 1
	var max_dist := maxf(200.0, field_size.length())
	var spear := {
		"id": _next_id,
		"pos": from_pos,
		"dir": dir,
		"speed": get_spear_speed(),
		"traveled": 0.0,
		"max_dist": max_dist,
	}
	_next_id += 1
	spears.append(spear)
	return {"ok": true, "id": int(spear["id"])}


## 每幀推進魚叉，撞到魚就結算。命中半徑隨魚槍等級變大（＝更好打）。
func _move_spears(delta: float) -> void:
	if spears.is_empty():
		return
	var radius := get_spear_radius()
	var keep: Array[Dictionary] = []

	for spear: Dictionary in spears:
		var step := float(spear["speed"]) * delta
		spear["pos"] = (spear["pos"] as Vector2) + (spear["dir"] as Vector2) * step
		spear["traveled"] = float(spear["traveled"]) + step

		var hit := _find_fish_at(spear["pos"] as Vector2, radius)
		if not hit.is_empty():
			_resolve_catch(hit, 1.0)
			continue
		if float(spear["traveled"]) >= float(spear["max_dist"]):
			continue
		keep.append(spear)

	spears = keep


## 找到 pos 附近最適合命中的魚（半徑內、取最近）。
func _find_fish_at(pos: Vector2, radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	for fish: Dictionary in alive:
		var center := fish_position(fish)
		var dist := center.distance_to(pos)
		var reach := radius + float(fish["size"]) * 0.75
		if dist <= reach and dist < best_dist:
			best_dist = dist
			best = fish
	return best


## 結算一條魚：加分、圖鑑、掉落、移除。score_factor<1 用於撒網（範圍捕撈）。
func _resolve_catch(fish: Dictionary, score_factor: float) -> Dictionary:
	hits += 1
	var gained_score := int(round(float(fish["score"]) * score_factor))
	score += gained_score
	score_changed.emit(score)

	var type_id := str(fish.get("type_id", ""))
	if not type_id.is_empty() and not discovered_species.has(type_id):
		discovered_species[type_id] = true
		if _gm != null:
			_gm.call("mark_dirty")
		species_discovered.emit(type_id, str(fish.get("name", type_id)), str(fish.get("rarity", "common")))

	var gained: Dictionary = {}
	var drop: Dictionary = fish["drop"] as Dictionary
	for key: Variant in drop.keys():
		var amount := int(drop[key])
		if amount <= 0:
			continue
		session_gains[str(key)] = int(session_gains.get(str(key), 0)) + amount
		gained[str(key)] = amount

	var remaining: Array[Dictionary] = []
	for other: Dictionary in alive:
		if int(other["id"]) != int(fish["id"]):
			remaining.append(other)
	alive = remaining

	fish_shot.emit(fish, gained)
	return {"fish": fish, "gained": gained, "score": gained_score}


# ============================================================================
# 主動撒網
# ============================================================================

func get_throw_net_cooldown() -> float:
	return maxf(
		throw_net_min_cooldown,
		throw_net_base_cooldown * pow(throw_net_cooldown_decay, float(maxi(0, throw_net_level - 1)))
	)


func get_throw_net_radius() -> float:
	return throw_net_base_radius + throw_net_radius_per_level * float(maxi(0, throw_net_level - 1)) \
		+ get_item_bonus("net_radius")


func get_throw_net_ready_at() -> float:
	return throw_net_last_ts + get_throw_net_cooldown()


func get_throw_net_remaining() -> float:
	if throw_net_last_ts <= 0.0:
		return 0.0
	return maxf(0.0, get_throw_net_ready_at() - _now())


func can_throw_net() -> Dictionary:
	if state != STATE_ACTIVE:
		return {"ok": false, "reason": "不在狩獵中"}
	var remain := get_throw_net_remaining()
	if remain > 0.0:
		return {"ok": false, "reason": "網子還在冷卻（%.0f 秒）" % remain, "remaining": remain}
	return {"ok": true}


## 在 center 撒網：半徑內所有魚一次入袋，分數打折（避免撒網比射魚划算）。
func throw_net(center: Vector2) -> Dictionary:
	var check := can_throw_net()
	if not bool(check.get("ok", false)):
		return check

	var radius := get_throw_net_radius()
	var caught: Array[Dictionary] = []
	for fish: Dictionary in alive:
		if fish_position(fish).distance_to(center) <= radius + float(fish["size"]) * 0.5:
			caught.append(fish)

	if caught.is_empty():
		# 空網不進冷卻，只提示；否則手滑一次要等一分鐘。
		return {"ok": true, "caught": 0, "gained": {}, "score": 0}

	throw_net_last_ts = _now()
	var total_score := 0
	var gained_total: Dictionary = {}
	for fish: Dictionary in caught:
		var r := _resolve_catch(fish, throw_net_score_factor)
		total_score += int(r["score"])
		var g: Dictionary = r["gained"] as Dictionary
		for key: Variant in g.keys():
			gained_total[str(key)] = int(gained_total.get(str(key), 0)) + int(g[key])
	return {"ok": true, "caught": caught.size(), "gained": gained_total, "score": total_score}


# ============================================================================
# 射擊（舊介面：瞬發判定，保留給測試與相容用）
# ============================================================================

## 回傳 {ok, hit, fish?, gained?, score?}
func shoot_at(pos: Vector2) -> Dictionary:
	if state != STATE_ACTIVE:
		return {"ok": false, "reason": "不在狩獵中"}

	shots += 1
	var best: Dictionary = {}
	var best_dist := INF

	for fish: Dictionary in alive:
		var center := fish_position(fish)
		var dist := center.distance_to(pos)
		var reach := aim_assist_radius + float(fish["size"]) * 0.75
		if dist <= reach and dist < best_dist:
			best_dist = dist
			best = fish

	if best.is_empty():
		return {"ok": true, "hit": false}

	# 命中
	hits += 1
	score += int(best["score"])
	score_changed.emit(score)

	# 魚拓圖鑑：第一次釣到這個魚種才算新發現（永久加成由 GameManager 匯總）。
	var type_id := str(best.get("type_id", ""))
	if not type_id.is_empty() and not discovered_species.has(type_id):
		discovered_species[type_id] = true
		if _gm != null:
			_gm.call("mark_dirty")
		species_discovered.emit(type_id, str(best.get("name", type_id)), str(best.get("rarity", "common")))

	var gained: Dictionary = {}
	var drop: Dictionary = best["drop"] as Dictionary
	for key: Variant in drop.keys():
		var amount := int(drop[key])
		if amount <= 0:
			continue
		session_gains[str(key)] = int(session_gains.get(str(key), 0)) + amount
		gained[str(key)] = amount

	# 從魚群移除
	var remaining: Array[Dictionary] = []
	for fish: Dictionary in alive:
		if int(fish["id"]) != int(best["id"]):
			remaining.append(fish)
	alive = remaining

	fish_shot.emit(best, gained)
	return {"ok": true, "hit": true, "fish": best, "gained": gained, "score": int(best["score"])}


func _apply_gain(gained: Dictionary) -> void:
	if _gm == null:
		return
	# 釣魚只產魚與通用金幣，其他一律擋掉。
	for key: Variant in gained.keys():
		_gm.call("add_resource_from", "fishing", str(key), int(gained[key]))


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

	var cap := get_stamina_max()
	stamina = clampf(_num(section, "stamina", float(cap)), 0.0, float(cap))
	_last_stamina_ts = _num(section, "stamina_ts", _now())

	# 離線補體力
	var now := _now()
	var elapsed := now - _last_stamina_ts
	if elapsed > 0.0 and elapsed < 86400.0 * 30.0:
		stamina = minf(float(cap), stamina + elapsed / stamina_refill_seconds)
	_last_stamina_ts = now

	stamina_changed.emit(get_stamina(), cap)

	discovered_species.clear()
	var saved_species: Variant = section.get("species", [])
	if typeof(saved_species) == TYPE_ARRAY:
		for item: Variant in (saved_species as Array):
			var fish_id := str(item)
			if not fish_id.is_empty():
				discovered_species[fish_id] = true

	spear_level = clampi(int(_num(section, "spear_level", float(spear_level))), 1, spear_max_level)
	throw_net_level = clampi(int(_num(section, "throw_net_level", float(throw_net_level))), 1, throw_net_max_level)
	throw_net_last_ts = _num(section, "throw_net_ts", 0.0)
	spear_changed.emit(spear_level, get_spear_speed(), get_spear_radius())

	# 付費道具：只認設定檔裡還存在的 id，避免舊存檔夾帶已移除的道具。
	item_owned.clear()
	var saved_items: Variant = section.get("items", {})
	if typeof(saved_items) == TYPE_DICTIONARY:
		for key: Variant in (saved_items as Dictionary).keys():
			var item_id := str(key)
			if item_id.is_empty():
				continue
			var def := get_item_def(item_id)
			if def.is_empty():
				continue
			var owned := clampi(int(_num(saved_items as Dictionary, item_id, 0.0)), 0, int(def["max_stack"]))
			if owned > 0:
				item_owned[item_id] = owned

	net_level = clampi(int(_num(section, "net_level", float(net_level))), 1, net_max_level)
	auto_last_ts = _num(section, "auto_ts", _now())
	if auto_last_ts <= 0.0:
		auto_last_ts = _now()
	net_changed.emit(net_level, get_net_interval())


func _push_save_section() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"stamina": stamina,
		"stamina_ts": _last_stamina_ts,
		"species": discovered_species.keys(),
		"net_level": net_level,
		"spear_level": spear_level,
		"throw_net_level": throw_net_level,
		"throw_net_ts": throw_net_last_ts,
		"auto_ts": auto_last_ts,
		"items": item_owned,
	})


## 魚拓圖鑑進度（給 UI 顯示 N/M）。
func get_species_progress() -> Dictionary:
	return {
		"discovered": discovered_species.size(),
		"total": fish_types.size(),
		"ids": discovered_species.keys(),
	}


func has_discovered(fish_id: String) -> bool:
	return discovered_species.has(fish_id)


## 魚網每小時產出（含升級加成）。
func get_auto_rate_per_hour() -> Dictionary:
	if not auto_enabled or auto_base_fish_per_hour <= 0.0:
		return {}
	var mult := 1.0 + net_yield_bonus_per_level * float(maxi(0, net_level - 1))
	var fish_per_hour := int(round(auto_base_fish_per_hour * mult))
	var gold_per_hour := int(round(auto_gold_per_hour))
	var out: Dictionary = {}
	if fish_per_hour > 0:
		out["fish"] = fish_per_hour
	if gold_per_hour > 0:
		out["gold"] = gold_per_hour
	return out


func get_net_interval() -> float:
	var interval := net_base_interval * pow(net_interval_decay, float(maxi(0, net_level - 1)))
	return maxf(net_min_interval, interval)


func get_net_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(net_cost_growth, float(maxi(0, net_level - 1)))
	for key: Variant in net_base_cost.keys():
		cost[str(key)] = int(round(_num(net_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_net() -> Dictionary:
	if net_level >= net_max_level:
		return {"ok": false, "reason": "魚網已滿級"}
	var cost := get_net_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_net() -> Dictionary:
	var check := can_upgrade_net()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}

	net_level += 1
	_gm.call("mark_dirty")
	net_changed.emit(net_level, get_net_interval())
	return {"ok": true, "level": net_level}


# --- 魚槍升級（吃礦石）-----------------------------------------------------

func get_spear_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(spear_cost_growth, float(maxi(0, spear_level - 1)))
	for key: Variant in spear_base_cost.keys():
		cost[str(key)] = int(round(_num(spear_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_spear() -> Dictionary:
	if spear_level >= spear_max_level:
		return {"ok": false, "reason": "魚槍已滿級"}
	var cost := get_spear_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_spear() -> Dictionary:
	var check := can_upgrade_spear()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}
	spear_level += 1
	_gm.call("mark_dirty")
	spear_changed.emit(spear_level, get_spear_speed(), get_spear_radius())
	return {"ok": true, "level": spear_level}


# --- 撒網升級（吃魚獲與金幣）-----------------------------------------------

func get_throw_net_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(throw_net_cost_growth, float(maxi(0, throw_net_level - 1)))
	for key: Variant in throw_net_base_cost.keys():
		cost[str(key)] = int(round(_num(throw_net_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_throw_net() -> Dictionary:
	if throw_net_level >= throw_net_max_level:
		return {"ok": false, "reason": "網子已滿級"}
	var cost := get_throw_net_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_throw_net() -> Dictionary:
	var check := can_upgrade_throw_net()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}
	throw_net_level += 1
	_gm.call("mark_dirty")
	net_changed.emit(net_level, get_net_interval())
	return {"ok": true, "level": throw_net_level}


## 目前累積的可領自動捕魚（受 cap_hours 限制）。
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
		return {"ok": false, "reason": "還沒有自動捕魚的收穫"}
	if _gm != null:
		for key: Variant in pending.keys():
			_gm.call("add_resource", str(key), int(pending[key]))
	auto_last_ts = _now()
	_gm.call("mark_dirty")
	auto_progress_changed.emit({}, get_auto_rate_per_hour())
	return {"ok": true, "gained": pending}


## 統一離線介面：魚網自動捕魚（不消耗體力、不影響手動分數）。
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
	# 釣魚只產魚與通用金幣；沒有其他區塊的副產物。
	return out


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
