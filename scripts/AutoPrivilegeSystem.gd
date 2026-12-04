extends Node

## ============================================================================
## AutoPrivilegeSystem.gd — 自動作業分級（商業化預留接口）
##
## 目的只有一個：把「自動掛機的速度與智慧程度」抽成一個可查詢的特權層，
## 所有生活系統問它「我現在的自動間隔是多少／能不能全自動」，
## 而不是各自寫死 30 秒。
##
## 三層：
##   free      —— 永久免費：手動 + 基礎自動，間隔 30 秒，需手動補種／瞄準
##   premium   —— 月卡／永久包：全自動智慧托管，間隔 5 秒，支援離線套用
##   trial     —— 首次解鎖生活系統發的 24 小時體驗券（等於 premium）
##
## 目前不做金流，只做狀態與接口；等要接商店時把 grant_premium() 接上收據驗證。
## ============================================================================

signal privilege_changed(tier: String, expires_at: float)

const SAVE_SECTION_ID: String = "privilege"
const CONFIG_PATH: String = "res://data/privilege.json"

const TIER_FREE: String = "free"
const TIER_PREMIUM: String = "premium"
const TIER_TRIAL: String = "trial"

## 免費版的自動作業間隔（秒）——倍率換算的基準。
const FREE_INTERVAL: float = 30.0

## 各層的自動作業間隔（秒）。生活系統一律問這裡。
## 這是 data/privilege.json 讀不到時的後備值；實際數字以資料檔為準。
const INTERVAL_BY_TIER: Dictionary = {
	TIER_FREE: FREE_INTERVAL,
	TIER_PREMIUM: 5.0,
	TIER_TRIAL: 5.0,
}

## 首次解鎖各生活系統時發的體驗券長度（小時）。
const TRIAL_HOURS: float = 24.0
## 體驗券可以重複領的間隔（小時）——「不定期刷新」用 7 天。
const TRIAL_REFRESH_HOURS: float = 168.0

## 各層能不能離線套用自動產出。由 data/privilege.json 覆寫。
var offline_auto_by_tier: Dictionary = {
	TIER_FREE: true,
	TIER_PREMIUM: true,
	TIER_TRIAL: true,
}
var tier_intervals: Dictionary = INTERVAL_BY_TIER.duplicate()
var trial_hours: float = TRIAL_HOURS
var trial_refresh_hours: float = TRIAL_REFRESH_HOURS

var premium_expires_at: float = 0.0
var trial_expires_at: float = 0.0
## system_id -> 上次領體驗券的時間
var trial_granted_at: Dictionary = {}
## system_id -> true（已經給過「首次解鎖」通知，避免每次載入都跳）
var trial_announced: Dictionary = {}

var _gm: Node = null


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	_restore_from_save()
	if _gm != null:
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _restore_from_save)


## 讀 data/privilege.json：把「幾秒一次／能不能離線／體驗券多長」從程式常數
## 搬到資料檔，之後調平衡或接金流改 JSON 就好，不必動程式。
## 讀不到就沿用上面的後備常數，遊戲照常跑。
func _load_config() -> void:
	if _gm == null or not _gm.has_method("read_json_file"):
		return
	var cfg: Dictionary = _gm.call("read_json_file", CONFIG_PATH) as Dictionary
	if cfg.is_empty():
		return

	var tiers: Dictionary = cfg.get("tiers", {}) as Dictionary
	for tier: Variant in tiers.keys():
		var key := str(tier)
		if not tier_intervals.has(key):
			continue
		var entry: Dictionary = tiers[tier] as Dictionary
		var interval := float(entry.get("auto_interval", tier_intervals[key]))
		if interval >= 1.0:
			tier_intervals[key] = interval
		offline_auto_by_tier[key] = bool(entry.get("offline_auto", offline_auto_by_tier.get(key, true)))

	trial_hours = maxf(0.0, float(cfg.get("trial_hours", trial_hours)))
	trial_refresh_hours = maxf(0.0, float(cfg.get("trial_refresh_hours", trial_refresh_hours)))


func _now() -> float:
	if _gm != null and _gm.has_method("now_unix"):
		return float(_gm.call("now_unix"))
	return float(Time.get_unix_time_from_system())


# ============================================================================
# 存檔
# ============================================================================

func _on_game_saving() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"premium_expires_at": premium_expires_at,
		"trial_expires_at": trial_expires_at,
		"trial_granted_at": trial_granted_at.duplicate(),
		"trial_announced": trial_announced.duplicate(),
	})


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary
	if section.is_empty():
		return
	premium_expires_at = float(section.get("premium_expires_at", 0.0))
	trial_expires_at = float(section.get("trial_expires_at", 0.0))
	trial_granted_at = (section.get("trial_granted_at", {}) as Dictionary).duplicate()
	trial_announced = (section.get("trial_announced", {}) as Dictionary).duplicate()


# ============================================================================
# 查詢
# ============================================================================

func is_premium() -> bool:
	return premium_expires_at > _now()


func is_trial_active() -> bool:
	return trial_expires_at > _now()


## 目前生效的層級。premium 優先於 trial（買了就不用看體驗券倒數）。
func current_tier() -> String:
	if is_premium():
		return TIER_PREMIUM
	if is_trial_active():
		return TIER_TRIAL
	return TIER_FREE


func is_full_auto() -> bool:
	return current_tier() != TIER_FREE


## 生活系統要用的自動間隔（秒）。
func auto_interval() -> float:
	return float(tier_intervals.get(current_tier(), FREE_INTERVAL))


## 相對免費版的產出倍率（30 秒 → 5 秒 = 6 倍）。
## 生活系統把每小時產量乘上這個值，特權才有實際意義，
## 而不是只有 UI 上的「5 秒／次」寫好聽。
func auto_speed_multiplier() -> float:
	return FREE_INTERVAL / maxf(1.0, auto_interval())


## 離線時能否套用全自動（免費版只有基礎掛機）。
func supports_offline_auto() -> bool:
	# 讀資料檔的 offline_auto（免費版預設 true＝維持現行離線產出）。
	# 要改成嚴格分級（離線只有 0 產出）只要把 free.offline_auto 設成 false。
	return bool(offline_auto_by_tier.get(current_tier(), is_full_auto()))


func status_text() -> String:
	match current_tier():
		TIER_PREMIUM:
			return "特權完全體　·　全自動（5 秒／次）"
		TIER_TRIAL:
			var left := maxf(0.0, trial_expires_at - _now())
			return "全自動體驗中　·　剩 %d 小時" % int(ceil(left / 3600.0))
		_:
			return "基礎版　·　自動 30 秒／次"


# ============================================================================
# 授予
# ============================================================================

## 首次解鎖生活系統時呼叫：發一次 24 小時體驗券（每 7 天可再領一次）。
## 回傳 {granted: bool, expires_at: float}
func grant_trial_for(system_id: String) -> Dictionary:
	var now := _now()
	var last := float(trial_granted_at.get(system_id, 0.0))
	if last > 0.0 and (now - last) < trial_refresh_hours * 3600.0:
		return {"granted": false, "expires_at": trial_expires_at}
	# 已經在體驗中（剛解鎖別的生活系統）：只記錄這個系統領過，
	# 不把到期時間往後疊。否則一天內依序打開四個系統，
	# 體驗券就會被無限延長，等於永久免費特權。
	if is_trial_active():
		trial_granted_at[system_id] = now
		if _gm != null:
			_gm.call("mark_dirty")
		return {"granted": false, "expires_at": trial_expires_at}
	trial_granted_at[system_id] = now
	trial_expires_at = maxf(trial_expires_at, now + trial_hours * 3600.0)
	trial_announced[system_id] = true
	if _gm != null:
		_gm.call("mark_dirty")
	privilege_changed.emit(current_tier(), trial_expires_at)
	return {"granted": true, "expires_at": trial_expires_at}


## 金流接上後呼叫（目前只給測試／後台用）。
func grant_premium(days: float) -> void:
	var now := _now()
	premium_expires_at = maxf(premium_expires_at, now) + maxf(0.0, days) * 86400.0
	if _gm != null:
		_gm.call("mark_dirty")
	privilege_changed.emit(current_tier(), premium_expires_at)


func revoke_premium() -> void:
	premium_expires_at = 0.0
	if _gm != null:
		_gm.call("mark_dirty")
	privilege_changed.emit(current_tier(), trial_expires_at)
