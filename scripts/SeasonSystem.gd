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

	var report := {
		"season": season_index,
		"final_score": season_score,
		"final_highest_stage": season_highest_stage,
		"leaderboard": leaderboard.duplicate(true),
	}
	last_season_report = report

	_reset_season_state(idx)
	season_settled_flag = true
	season_settled.emit(report)
	season_changed.emit(season_index)
	if _gm != null:
		_gm.call("mark_dirty")
	return report


## 重置乾淨：只清本季欄位，永久成長一項都不碰。
func _reset_season_state(idx: int) -> void:
	season_index = idx
	season_score = 0
	season_highest_stage = -1
	leaderboard.clear()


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
	var rows: Variant = section.get("leaderboard", [])
	if typeof(rows) == TYPE_ARRAY:
		for item: Variant in (rows as Array):
			if typeof(item) == TYPE_DICTIONARY:
				leaderboard.append((item as Dictionary).duplicate(true))

	# 讀檔當下就跨季（離線很久）：先結算舊季，再開新季。
	var report := settle_if_due()
	if report.is_empty():
		if not section.is_empty():
			season_score = int(_num(section, "score", 0.0))
			season_highest_stage = int(_num(section, "highest_stage", -1.0))


func _push_save_section() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"season_index": season_index,
		"score": season_score,
		"highest_stage": season_highest_stage,
		"settled": season_settled_flag,
		"leaderboard": leaderboard.duplicate(true),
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
