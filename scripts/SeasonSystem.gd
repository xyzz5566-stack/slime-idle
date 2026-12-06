extends Node

## ============================================================================
## SeasonSystem.gd — 月度賽季（資料層，任務 5-1）
## 建議 Autoload 名稱：SeasonSystem（必須排在 GameManager 之後）
##
## 職責：
##   1. 30 天月度賽季倒數計時（時間來源一律走 GameManager.now_unix）。
##   2. 跨季結算：重置賽季積分／本季最高關卡／榜單資料。
##   3. 永久資料完整保留：角色屬性、四大圖鑑、套裝加成、背包道具。
##
## 為什麼不由這支發獎勵：積分只是「本期表現」，永久成長都在各子系統裡。
## 這支只碰自己的存檔區塊 season，其他子系統的資料一個 key 都不動。
##
## 數值來源：res://data/season.json。不含 UI。
## ============================================================================

signal season_changed(index: int)
signal season_settled(report: Dictionary)

const CONFIG_PATH: String = "res://data/season.json"
const SAVE_SECTION_ID: String = "season"

## --- 設定 ---
var season_days: int = 30
var season_epoch: float = 0.0
var settle_grace_hours: float = 0.0
## 賽季積分的來源權重（積分 = 關卡進度 × 權重 + 通關次數 × 權重）
var score_stage_weight: float = 1.0
var score_clear_weight: float = 1.0

## --- 本季狀態 ---
var season_index: int = 0
var season_score: int = 0
var season_highest_stage: int = -1
## 榜單（本地模擬）：[{id, name, score, power}]，任務 5-2 會擴充成雙榜
var leaderboard: Array[Dictionary] = []

## --- 全服榜單模擬（任務 5-2） ---
## 單機沒有伺服器，用固定 seed 產生 60 名虛擬玩家，玩家自己插入後重新排名。
## 伺服器上線後只要換掉 _build_virtual_entries()，其餘排名／後追邏輯不用改。
var lb_size: int = 60
var lb_seed: int = 20261205
var lb_score_base: float = 6800.0
var lb_score_decay: float = 0.972
var lb_power_base: float = 26000.0
var lb_power_decay: float = 0.955
var lb_power_floor: float = 900.0
var hp_per_power: float = 8.0
var attack_per_power: float = 0.92
var speed_range: Array = [2.0, 3.1]
var crit_range: Array = [0.25, 0.62]
var lb_names: Array = []
## 賽季前 N 天暫停後追（第 4 天起才給追趕加成）。
var catchup_gate_days: int = 3
## --- 後追爐火（任務 6-4）------------------------------------------------
## 第 gate+1 天起每天發固定額度；未用完可累積，上限 max_days 天。
## 消耗與折扣由 CookingSystem 依配方階級決定，這裡只管「有多少爐火」。
var furnace_daily: float = 10.0
var furnace_max_days: int = 3
var furnace_tier_discount: Array = [1.0, 0.5, 0.05]
var furnace_cost_per_cook: float = 1.0
## 已入帳到哪一天（賽季內的天序；-1 = 尚未入帳）。
var furnace_day: int = -1
var furnace_balance: float = 0.0
## 結算獎勵表：[{rank_max, reward, title}]，依名次由小到大。
var season_rewards: Array = []
## 本季已結算（避免重複結算）
var season_settled_flag: bool = false
## 上季結算報告（UI 用，取一次就清）
var last_season_report: Dictionary = {}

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
		if _gm.has_signal("time_high_water"):
			pass

	season_index = compute_season_index()
	if _gm != null and bool(_gm.call("is_game_ready")):
		_restore_from_save()
	else:
		_refresh_leaderboard()

	_initialized = true


# ============================================================================
# 設定
# ============================================================================

func _load_config() -> void:
	if _gm == null:
		return
	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		push_warning("SeasonSystem: 找不到 %s，使用預設值。" % CONFIG_PATH)
		return
	var s: Dictionary = _dict(cfg, "season")
	season_days = maxi(1, int(_num(s, "days", float(season_days))))
	season_epoch = _num(s, "epoch_unix", season_epoch)
	settle_grace_hours = maxf(0.0, _num(s, "settle_grace_hours", settle_grace_hours))
	var sc: Dictionary = _dict(cfg, "score")
	score_stage_weight = _num(sc, "stage_weight", score_stage_weight)
	score_clear_weight = _num(sc, "clear_weight", score_clear_weight)

	var lb: Dictionary = _dict(cfg, "leaderboard")
	lb_size = maxi(1, int(_num(lb, "size", float(lb_size))))
	lb_seed = int(_num(lb, "seed", float(lb_seed)))
	lb_score_base = maxf(1.0, _num(lb, "score_base", lb_score_base))
	lb_score_decay = clampf(_num(lb, "score_decay", lb_score_decay), 0.01, 1.0)
	lb_power_base = maxf(1.0, _num(lb, "power_base", lb_power_base))
	lb_power_decay = clampf(_num(lb, "power_decay", lb_power_decay), 0.01, 1.0)
	lb_power_floor = maxf(0.0, _num(lb, "power_floor", lb_power_floor))
	hp_per_power = maxf(0.0, _num(lb, "hp_per_power", hp_per_power))
	attack_per_power = maxf(0.0, _num(lb, "attack_per_power", attack_per_power))
	var sp: Variant = lb.get("speed_range", null)
	if typeof(sp) == TYPE_ARRAY and (sp as Array).size() >= 2:
		speed_range = [float((sp as Array)[0]), float((sp as Array)[1])]
	var cr: Variant = lb.get("crit_range", null)
	if typeof(cr) == TYPE_ARRAY and (cr as Array).size() >= 2:
		crit_range = [float((cr as Array)[0]), float((cr as Array)[1])]
	var nm: Variant = lb.get("names", null)
	if typeof(nm) == TYPE_ARRAY:
		lb_names = (nm as Array).duplicate()

	catchup_gate_days = maxi(0, int(_num(cfg, "catchup_gate_days", float(catchup_gate_days))))
	var fc: Dictionary = _dict(cfg, "catchup")
	furnace_daily = maxf(0.0, _num(fc, "daily_furnace", furnace_daily))
	furnace_max_days = maxi(0, int(_num(fc, "max_days", float(furnace_max_days))))
	furnace_cost_per_cook = maxf(0.0, _num(fc, "furnace_cost_per_cook", furnace_cost_per_cook))
	var td: Variant = fc.get("tier_discount", null)
	if typeof(td) == TYPE_ARRAY and (td as Array).size() >= 3:
		furnace_tier_discount = [
			clampf(float((td as Array)[0]), 0.0, 1.0),
			clampf(float((td as Array)[1]), 0.0, 1.0),
			clampf(float((td as Array)[2]), 0.0, 1.0),
		]
	var rw: Dictionary = _dict(cfg, "rewards")
	var rows: Variant = rw.get("by_rank", null)
	if typeof(rows) == TYPE_ARRAY:
		season_rewards = (rows as Array).duplicate(true)


# ============================================================================
# 賽季時間
# ============================================================================

func _now() -> float:
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return Time.get_unix_time_from_system()


func season_duration_seconds() -> int:
	return season_days * 86400


## 目前屬第幾季（0 起算）。epoch 之前視為第 0 季。
func compute_season_index(unix_now: float = -1.0) -> int:
	var now := unix_now if unix_now >= 0.0 else _now()
	if season_epoch <= 0.0:
		return 0
	var duration := float(season_duration_seconds())
	if now < season_epoch:
		return 0
	return int(floor((now - season_epoch) / duration))


## 距離本季結束還有幾秒。
func seconds_left(at_unix: float = -1.0) -> int:
	var duration := float(season_duration_seconds())
	var now := at_unix if at_unix >= 0.0 else _now()
	var elapsed := now - season_epoch
	if elapsed < 0.0:
		return int(duration)
	return int(maxf(0.0, duration - fposmod(elapsed, duration)))


## UI 顯示用：剩餘天數（向上取整）。
func days_left() -> int:
	return int(ceil(float(seconds_left()) / 86400.0))


func get_season_info() -> Dictionary:
	return {
		"index": season_index,
		"days": season_days,
		"seconds_left": seconds_left(),
		"days_left": days_left(),
		"score": season_score,
		"highest_stage": season_highest_stage,
		"settled": season_settled_flag,
	}


# ============================================================================
# 賽季積分
# ============================================================================

# ============================================================================
# 全服榜單（積分榜＋戰力榜）
# ============================================================================

## 玩家戰力指數（與 CookingSystem.get_power_score 同源，避免循環相依）。
func player_power() -> float:
	if _gm == null:
		return 20.5
	var stats: Dictionary = _gm.get("base_stats") as Dictionary
	var max_hp := maxf(0.0, _num(stats, "max_hp", 0.0))
	var attack := maxf(0.0, _num(stats, "attack", 0.0))
	var speed := maxf(0.01, _num(stats, "attack_speed", 1.0))
	var crit := clampf(_num(stats, "crit_rate", 0.0), 0.0, 1.0)
	var crit_mult := 2.0
	var battle := get_node_or_null("/root/BattleSystem")
	if battle != null:
		crit_mult = maxf(1.0, float(battle.get("crit_multiplier")))
	return maxf(0.001, max_hp / 10.0 + attack * speed * (1.0 + crit * (crit_mult - 1.0)))


## 上季名次的前 50 名資料，產生後追用的快照（供 CookingSystem 公式吃）。
## 榜單是空的就回傳空字典（呼叫端會自動關閉後追）。
func build_rank_snapshot() -> Dictionary:
	var top10: Dictionary = {}
	var r50: Dictionary = {}
	if leaderboard.is_empty():
		return {}
	var top10_stats: Dictionary = leaderboard[0].get("stats", {})
	var r50_stats: Dictionary = {}
	if leaderboard.size() >= 50:
		r50_stats = leaderboard[49].get("stats", {})
	else:
		r50_stats = leaderboard[leaderboard.size() - 1].get("stats", {})
	for key: String in ["max_hp", "attack", "attack_speed", "crit_rate"]:
		top10[key] = float(top10_stats.get(key, 0.0))
		r50[key] = float(r50_stats.get(key, 0.0))
	return {
		"season": season_index,
		"top10_avg_stats": top10,
		"rank50_stats": r50,
	}


## 產生虛擬玩家（固定 seed，同季同結果）。stats 用來算戰力與後追快照。
func _build_virtual_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = lb_seed + season_index * 7919
	for i in range(lb_size):
		var name_index := i % maxi(1, lb_names.size())
		var score := int(round(lb_score_base * pow(lb_score_decay, float(i))))
		var power := maxf(lb_power_floor, lb_power_base * pow(lb_power_decay, float(i)))
		var speed := rng.randf_range(float(speed_range[0]), float(speed_range[1]))
		var crit := rng.randf_range(float(crit_range[0]), float(crit_range[1]))
		out.append({
			"id": "sim_%02d" % (i + 1),
			"name": str(lb_names[name_index]) if not lb_names.is_empty() else "玩家%02d" % (i + 1),
			"score": score,
			"power": power,
			"is_player": false,
			"stats": {
				"max_hp": power * hp_per_power,
				"attack": power * attack_per_power,
				"attack_speed": speed,
				"crit_rate": crit,
			},
		})
	return out


## 目前的全服積分榜（前 limit 名，含玩家自己）。
func get_score_board(limit: int = 50) -> Array[Dictionary]:
	var stats: Dictionary = {}
	if _gm != null:
		stats = (_gm.get("base_stats") as Dictionary).duplicate(true)
	var rows := _build_virtual_entries()
	rows.append({
		"id": "player",
		"name": "我",
		"score": season_score,
		"power": player_power(),
		"is_player": true,
		"stats": stats,
	})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["score"]) == int(b["score"]):
			return float(a["power"]) > float(b["power"])
		return int(a["score"]) > int(b["score"]))
	var n := mini(maxi(1, limit), rows.size())
	var out: Array[Dictionary] = []
	for i in range(n):
		var row: Dictionary = rows[i].duplicate(true)
		row["rank"] = i + 1
		out.append(row)
	return out


## 目前的全服戰力榜（前 limit 名）。
func get_power_board(limit: int = 50) -> Array[Dictionary]:
	var rows := _build_virtual_entries()
	rows.append({"id": "player", "name": "我", "score": season_score, "power": player_power(), "is_player": true})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["power"]) > float(b["power"]))
	var n := mini(maxi(1, limit), rows.size())
	var out: Array[Dictionary] = []
	for i in range(n):
		var row: Dictionary = rows[i].duplicate(true)
		row["rank"] = i + 1
		out.append(row)
	return out


## 玩家自己的積分名次（1 起算）。
func player_rank() -> int:
	var list := get_score_board(lb_size + 1)
	for row: Dictionary in list:
		if bool(row.get("is_player", false)):
			return int(row.get("rank", 0))
	return list.size()


## 後追是否開啟：賽季前 gate 天暫停，第 4 天（gate+1）起才生效。
func is_catchup_active(at_unix: float = -1.0) -> bool:
	var elapsed_days := float(season_duration_seconds() - seconds_left(at_unix)) / 86400.0
	return elapsed_days >= float(catchup_gate_days)


## 烹飪後追要吃的快照：開啟後回傳前 50 名資料，否則空字典（= 不給加成）。
func get_catchup_snapshot(at_unix: float = -1.0) -> Dictionary:
	if not is_catchup_active(at_unix):
		return {}
	return build_rank_snapshot()


## ==========================================================================
## 後追爐火（任務 6-4）
##
## 為什麼要有：舊版的後追是「每次烹飪固定 +top10*0.5%」，低階料理也能
## 無限刷，等於鼓勵玩家卡進度。改成有額度的爐火：
##   - 第 gate+1 天起，每天入帳 daily_furnace
##   - 沒用完可以累積，上限 max_days 天（不能屯一整季再爆刷）
##   - 烹飪時依配方階級扣爐火，並套用同樣比例的加成折扣
## ==========================================================================

## 爐火容量上限（每天額度 × 可累積天數）。
func furnace_capacity() -> float:
	return maxf(0.0, furnace_daily * float(maxi(0, furnace_max_days)))


## 本季第幾天（0 起算）。時間往前拉也不回傳負數。
## 用 epoch + 季長對齊，跨季時自動回到第 0 天，不必另外記錄起點。
func season_day_index(at_unix: float = -1.0) -> int:
	var now := at_unix if at_unix >= 0.0 else _now()
	var duration := float(season_duration_seconds())
	if season_epoch <= 0.0 or now < season_epoch:
		return 0
	return maxi(0, int(floor(fposmod(now - season_epoch, duration) / 86400.0)))


## 把「到今天為止應入帳的爐火」補進餘額。
## 只在後追開啟（第 gate+1 天）之後才入帳，之前一律 0 且不累積。
func _accrue_furnace(at_unix: float = -1.0) -> void:
	if not is_catchup_active(at_unix):
		return
	var today := season_day_index(at_unix)
	if furnace_day < 0:
		# 第一次入帳：只給「當天」這一份，不追溯開啟前的天數。
		furnace_day = today
		furnace_balance = minf(furnace_capacity(), furnace_balance + furnace_daily)
		return
	if today <= furnace_day:
		return
	var days := mini(today - furnace_day, maxi(1, furnace_max_days))
	furnace_balance = minf(furnace_capacity(), furnace_balance + furnace_daily * float(days))
	furnace_day = today


## 目前可用爐火（會先補入帳）。
func get_furnace_available(at_unix: float = -1.0) -> float:
	_accrue_furnace(at_unix)
	return maxf(0.0, furnace_balance)


## 扣爐火。額度不足回 false 且不扣（呼叫端據此決定是否給後追加成）。
func consume_furnace(amount: float, at_unix: float = -1.0) -> bool:
	var need := maxf(0.0, amount)
	if need <= 0.0:
		return true
	if get_furnace_available(at_unix) + 0.0001 < need:
		return false
	furnace_balance = maxf(0.0, furnace_balance - need)
	if _gm != null:
		_gm.call("mark_dirty")
	return true


## 依「配方階級」取折扣係數：0=當前解鎖最高階、1=次一階、2+=其餘。
func tier_discount(tier_rank: int) -> float:
	if furnace_tier_discount.is_empty():
		return 1.0
	var idx := clampi(tier_rank, 0, furnace_tier_discount.size() - 1)
	return float(furnace_tier_discount[idx])


func get_furnace_state(at_unix: float = -1.0) -> Dictionary:
	return {
		"active": is_catchup_active(at_unix),
		"available": get_furnace_available(at_unix),
		"capacity": furnace_capacity(),
		"daily": furnace_daily,
		"max_days": furnace_max_days,
		"day": furnace_day,
	}


## 跨季重置爐火：新賽季爐火從 0 起算，不能帶到下一季。
func reset_furnace() -> void:
	furnace_day = -1
	furnace_balance = 0.0


## 結算獎勵預覽：依名次找對應的 reward／title。
func preview_reward(rank: int) -> Dictionary:
	for raw: Variant in season_rewards:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		if rank <= int(_num(row, "rank_max", 999999.0)):
			return {
				"title": str(row.get("title", "")),
				"reward": (row.get("reward", {}) as Dictionary).duplicate(true) if typeof(row.get("reward", null)) == TYPE_DICTIONARY else {},
			}
	return {"title": "", "reward": {}}

## 由關卡進度換算本季積分（純函式，方便測試）。
func compute_score(highest_cleared: int, total_clears: int) -> int:
	var stages := maxi(0, highest_cleared + 1)
	var score := float(stages) * score_stage_weight
	score += float(maxi(0, total_clears)) * score_clear_weight
	return int(floor(score))


## 每輪檢查換季；到期就結算並開新季。
func tick() -> Dictionary:
	var idx := compute_season_index()
	if idx != season_index:
		var report := settle_if_due()
		if not report.is_empty():
			return report
		# 即使已結算過（season_settled_flag），索引落後也要跟上。
		season_index = idx
		season_settled_flag = false
		season_changed.emit(season_index)
	return {}


## 季末結算：重置賽季積分／最高關卡／榜單，寫入報告。
## force_index 供測試／除錯直接指定目標季索引（-1 = 依目前時鐘）。
func settle_if_due(force_index: int = -1) -> Dictionary:
	var idx := force_index if force_index >= 0 else compute_season_index()
	if idx <= season_index:
		return {}

	# 結算前先算最終名次與獎勵（榜單需要「舊季」的積分）。
	var final_rank := player_rank()
	var final_board := get_score_board(lb_size + 1)
	var preview := preview_reward(final_rank)
	var report := {
		"season": season_index,
		"final_score": season_score,
		"final_highest_stage": season_highest_stage,
		"rank": final_rank,
		"title": str(preview.get("title", "")),
		"reward": (preview.get("reward", {}) as Dictionary).duplicate(true),
		"leaderboard": final_board,
	}
	last_season_report = report
	_grant_reward(report.get("reward", {}) as Dictionary)

	_reset_season_state(idx)
	season_settled_flag = true
	season_settled.emit(report)
	season_changed.emit(season_index)
	if _gm != null:
		_gm.call("mark_dirty")
	return report


## 重置乾淨：只清本季欄位，永久成長一項都不碰。
func _reset_season_state(idx: int) -> void:
	reset_furnace()
	season_index = idx
	season_score = 0
	season_highest_stage = -1
	leaderboard.clear()
	_refresh_leaderboard()


## 依賽季積分重建本季榜單快取（虛擬玩家 base 不變，玩家從 0 起跑）。
func _refresh_leaderboard() -> void:
	leaderboard = get_score_board(lb_size)


## 發放結算獎勵：愛心幣屬 meta，其餘依資源表領域（榮譽 → territory）。
func _grant_reward(reward: Dictionary) -> void:
	if _gm == null or reward.is_empty():
		return
	var db := get_node_or_null("/root/ResourceDB")
	for raw_key: Variant in reward.keys():
		var key := str(raw_key)
		var amount := int(_num(reward, raw_key, 0.0))
		if amount <= 0:
			continue
		var source := "meta"
		if db != null and db.has_method("domain_of"):
			var domain := str(db.call("domain_of", key))
			if not domain.is_empty() and domain != "meta":
				source = domain
		_gm.call("add_resource_from", source, key, amount)


## 記錄本季最高關卡（NULL 安全）。
func record_stage_clear(highest_cleared: int, total_clears: int = -1) -> void:
	if highest_cleared > season_highest_stage:
		season_highest_stage = highest_cleared
	var clears := total_clears
	if clears < 0:
		var stage := get_node_or_null("/root/StageSystem")
		if stage != null:
			clears = int(stage.get("total_clears"))
		else:
			clears = 0
	season_score = compute_score(season_highest_stage, clears)
	if _gm != null:
		_gm.call("mark_dirty")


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
	season_settled_flag = bool(section.get("settled", false))
	leaderboard.clear()

	# 讀檔當下就跨季（離線很久）：先結算舊季，再開新季。
	var report := settle_if_due()
	if report.is_empty():
		if not section.is_empty():
			season_score = int(_num(section, "score", 0.0))
			season_highest_stage = int(_num(section, "highest_stage", -1.0))
		_refresh_leaderboard()
	# 爐火餘額跨存檔保留（同季）；舊存檔沒這欄位 → 從 0 起算。
	furnace_day = int(_num(section, "furnace_day", -1.0))
	furnace_balance = maxf(0.0, _num(section, "furnace", 0.0))


func _push_save_section() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"season_index": season_index,
		"score": season_score,
		"highest_stage": season_highest_stage,
		"settled": season_settled_flag,
		"furnace_day": furnace_day,
		"furnace": furnace_balance,
	})


## UI 取一次就清（避免重複顯示結算畫面）。
func take_season_report() -> Dictionary:
	var report := last_season_report
	last_season_report = {}
	return report


# ============================================================================
# 工具
# ============================================================================

func _dict(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	return value if typeof(value) == TYPE_DICTIONARY else {}


func _num(source: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = source.get(key, null)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	if typeof(value) == TYPE_STRING and (value as String).is_valid_float():
		return (value as String).to_float()
	return fallback
