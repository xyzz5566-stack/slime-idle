extends Node

## ============================================================================
## GameManager.gd — 家園掛機養成：全域資料 / 存檔 / 後追數值核心
## 建議 Autoload 名稱：GameManager
## 設定方式：專案設定 → Autoload → 新增此腳本，名稱設為 GameManager
##
## 設計原則：
## 1. 所有平衡數值由 res://data/balance_config.json 覆寫；檔案缺失時使用內建預設值。
## 2. 存檔：JSON → UTF-8 → XOR(金鑰) → Base64，外加 SHA-256 校驗碼，寫入 user://savegame.dat。
##    格式：SID1:<sha256 hex>:<base64>  ← 校驗碼計算於「實際寫出的 Base64 字串」上，
##    因此不受 JSON 浮點數序列化差異影響。
## 3. 寫檔採 tmp → rename 的原子寫入，並保留上一份 .bak 備援。
## 4. 離線收益防作弊：時間戳採用「高水位線」而非單一 last_logout，改手機時間無法重複農資源。
## 5. 此腳本只處理資料層，不含戰鬥與 UI。
## ============================================================================

signal inventory_changed(current_inventory: Dictionary)
signal stats_changed(current_stats: Dictionary)
signal cosmetics_changed(current_cosmetics: Dictionary)
signal equipment_changed(current_equipment: Dictionary)
signal offline_rewards_calculated(report: Dictionary)
## 戰鬥屬性重算後發出（餐廳/鍛造/圖鑑/建築升級都會觸發）。
signal combat_stats_changed(stats: Dictionary)
## 存檔載入完成（含子系統區塊還原後）。子系統可藉此重建快取。
signal game_loaded
## 存檔即將寫入前發出，子系統可在這裡把執行期狀態推進區塊。
signal game_saving

const SAVE_PATH: String = "user://savegame.dat"
const SAVE_BACKUP_PATH: String = "user://savegame.bak"
const SAVE_TMP_PATH: String = "user://savegame.tmp"
const SAVE_MAGIC: String = "SID1"
const SAVE_VERSION: int = 4
const SAVE_XOR_KEY: String = "SlimeIdle_SaveKey_v1_2026"
## 測試模式（TASK 07-E）獨立存檔：dev_config.json 開啟 test_unlimited_resources 後，
## 存讀一律改走這三個檔，正式存檔 savegame.* 完全不會被測試資源污染。
## 用同層不同檔名（不開子目錄）是因為 Web／IndexedDB 對子目錄寫入不穩定。
const TEST_SAVE_PATH: String = "user://dev_savegame.dat"
const TEST_SAVE_BACKUP_PATH: String = "user://dev_savegame.bak"
const TEST_SAVE_TMP_PATH: String = "user://dev_savegame.tmp"

const BALANCE_CONFIG_PATH: String = "res://data/balance_config.json"
const COSMETICS_DATA_PATH: String = "res://data/cosmetics.json"
const PROGRESSION_CONFIG_PATH: String = "res://data/progression.json"
const OFFLINE_CONFIG_PATH: String = "res://data/offline_config.json"
const DEV_CONFIG_PATH: String = "res://data/dev_config.json"
## 開發用時鐘偏移的存檔（純文字 JSON，跟著存檔一起走，重開也不會倒退）。
const DEV_CLOCK_STATE_PATH: String = "user://dev_clock_state.json"

# 離線收益上限：12 小時
const OFFLINE_MAX_SECONDS: int = 12 * 60 * 60
# 自動存檔間隔（秒）
const AUTOSAVE_INTERVAL: float = 30.0
# 時鐘倒退容忍值（秒）：小幅度 NTP 校正不算作弊
const CLOCK_ROLLBACK_TOLERANCE: float = 60.0

## 測試模式愛心幣存量（data/dev_config.json 的 unlimited_hearts）。
const HEART_COINS_TEST_CAP: int = 999999
## 測試模式資源存量：金幣、愛心幣與升級用貨物一律補到這個值。
const TEST_RESOURCE_CAP: int = 999999
# 後追機制門檻與係數（可用 balance_config.json 覆寫）
const RANK_THRESHOLD: int = 50
const CATCHUP_RATIO: float = 0.8      # rank50 的 80% 作為追趕上限
const CATCHUP_BONUS_RATIO: float = 0.005  # top10 平均的 0.5%

const DEFAULT_BASE_STATS: Dictionary = {
	"max_hp": 100.0,
	"attack": 10.0,
	"attack_speed": 1.0,
	"crit_rate": 0.05,
}

## 背包的 key 由 ResourceDB（data/resources.json）決定，不再寫死在這裡。
## 這份常數只是 ResourceDB 缺席時的最小備援。
const DEFAULT_INVENTORY: Dictionary = {
	"gold": 0,
	"ore": 0,
	"fish": 0,
	"crops": 0,
	"meat": 0,
	"honor": 0,
	"heart_coins": 0,
}

const DEFAULT_COSMETICS: Dictionary = {
	"headwear_id": "",
	"expression_id": "",
	"unlocked": [],
}

## --- 三槽位裝備 -----------------------------------------------------------
## core（核心）：1 個主動技＋內在身體外觀（熔岩／寒冰等）。
## clothes（衣服）：外在造型＋單一被動技（依星級階梯進化，不設第二被動槽）。
## accessories（飾品）：頭／側邊裝飾＋功能性數值加成。
## codex_bonus：圖鑑永久加成（已解鎖即生效，不必穿戴）。
const EQUIPMENT_SLOTS: Array[String] = ["core", "clothes", "accessories"]
const EQUIPMENT_MAX_STAR: int = 5
const DEFAULT_EQUIPMENT: Dictionary = {
	"core": {
		"id": "",
		"star": 1,
		"active_skill_id": "",
		"body_appearance_id": "",
		"stat_bonus": {},
	},
	"clothes": {
		"id": "",
		"star": 1,
		"outfit_id": "",
		"passive_skill_id": "",
		"passive_by_star": {},
		"stat_bonus": {},
	},
	"accessories": {
		"id": "",
		"star": 1,
		"head_decoration_id": "",
		"side_decoration_id": "",
		"stat_bonus": {},
	},
	"unlocked": [],
	"codex_bonus": {},
}

# 每秒離線產出；愛心幣屬特殊貨幣，預設不列入離線產出。
const DEFAULT_OFFLINE_RATES: Dictionary = {
	"gold": 0.0,
	"ore": 0.2,
	"fish": 0.1,
	"crops": 0.15,
	"meat": 0.03,
	"honor": 0.0,
	"heart_coins": 0.0,
}

# 屬性型別上限，避免 crit_rate 之類比率值被灌破 100%
const STAT_ABSOLUTE_CAP: Dictionary = {
	"crit_rate": 1.0,
}

# --- 公開狀態 ---------------------------------------------------------------
var base_stats: Dictionary = {}
var inventory: Dictionary = {}
var cosmetics: Dictionary = {}
var equipment: Dictionary = {}

var last_logout_timestamp: float = 0.0
## 曾經記錄過的最大時間戳（含所有裝置時間），用來阻擋「回調時鐘重複離線獎勵」。
var time_high_water: float = 0.0

# --- 執行期狀態 -------------------------------------------------------------
var last_offline_report: Dictionary = {}
## 最近一次載入的存檔是否通過校驗（僅供除錯／UI 提示，不阻擋遊戲進行）。
var save_integrity_ok: bool = true
## 載入的是舊版無校驗碼存檔（下次存檔會自動升級格式）。
var save_is_legacy: bool = false
## 是否偵測到時鐘被往回調整。
var clock_rollback_detected: bool = false

var offline_rates: Dictionary = {}

## 子系統存檔區塊（key: 系統 id → Dictionary），由 CookingSystem / StageSystem 等寫入。
var _save_sections: Dictionary = {}

var _default_base_stats: Dictionary = {}
var _catchup_ratio: float = CATCHUP_RATIO
var _catchup_bonus_ratio: float = CATCHUP_BONUS_RATIO
var _rank_threshold: int = RANK_THRESHOLD

var _initialized: bool = false
var _dirty: bool = false
var _autosave_timer: float = 0.0
var _applying: bool = false
## 啟動時的離線結算還沒做（等 UIRoot 呼叫 settle_initial_offline）。
var _pending_initial_offline: bool = false

## --- 戰鬥平衡（data/balance_config.json 的 battle 區塊）--------------------
## 離線戰鬥產出改由各關卡的 offline_per_hour 決定（見 data/stages.json）。
var _battle_config: Dictionary = {}

## --- 離線設定（data/offline_config.json）-----------------------------------
var offline_max_seconds: float = float(OFFLINE_MAX_SECONDS)
var offline_hard_cap_seconds: float = 24.0 * 3600.0
var offline_min_seconds_to_show: int = 60
var offline_systems_enabled: Dictionary = {}
var offline_extensions: Dictionary = {}
## 離線收益衰減：滿 X 小時後每小時遞減，到 Y 小時歸零。
var offline_decay_start_hours: float = 8.0
var offline_decay_end_hours: float = 12.0

## --- 局外永久加成（data/progression.json）---------------------------------
var progression: Dictionary = {}
## 已「首次製作」過的餐廳 id（美食圖鑑）。
var cooking_discovered: Dictionary = {}
## 上次存檔／登出的 Unix 時間（離線結算基準）。
var last_save_unix_time: float = 0.0

## --- 開發用時間加速（data/dev_config.json）--------------------------------
## 為什麼要做：掛機遊戲的樂趣在「隔天回來看」，但開發時不能真的等一天。
## 這裡只把「遊戲內認定的現在」往前推，不改任何系統的邏輯；
## 系統仍用 now_unix() 取得時間，所以離線結算、成熟倒數、體力回復都照原樣運作。
var dev_time_enabled: bool = false
var dev_time_scale: float = 1.0
## 累積的虛擬時間偏移（秒）。所有 now_unix() 都加上它。
var dev_time_offset: float = 0.0
var dev_log_interval: float = 600.0
var _dev_log_accum: float = 0.0

## 測試模式：愛心幣無限。由 data/dev_config.json 的 unlimited_hearts 控制，
## 開啟時可直接點愛心幣補滿；上架前把該欄位改回 false。
var unlimited_hearts: bool = false
## 測試模式（TASK 07-E）：無限金幣／愛心幣／升級貨物，且存檔走獨立檔案。
## 由 data/dev_config.json 的 test_unlimited_resources 控制，預設 false。
var test_unlimited_resources: bool = false
## 目前實際使用的存檔路徑（測試模式下指向 dev_savegame.*）。
var _save_path: String = SAVE_PATH
var _save_backup_path: String = SAVE_BACKUP_PATH
var _save_tmp_path: String = SAVE_TMP_PATH


# ============================================================================
# 生命週期
# ============================================================================

func _ready() -> void:
	_load_balance_config()
	_load_offline_config()
	_load_progression_config()
	_load_dev_config()
	_reset_to_defaults()
	_apply_dev_inventory()

	var loaded := load_game()
	if loaded:
		# 不在這裡算：GameManager 是最前面的 autoload，此刻其他系統還沒 _ready、
		# 也還沒從存檔還原，算出來會缺金幣／農作／榮譽。
		# 改由場景最末尾的 UIRoot 呼叫 settle_initial_offline()。
		_pending_initial_offline = true
	else:
		last_logout_timestamp = _now()
		time_high_water = last_logout_timestamp
		# 新遊戲沒有離線收益，可以直接寫回。
		save_game()
	_initialized = true


## 測試模式的錢包（愛心幣補滿）。放在 reset 之後，才不會被預設值蓋掉。
func _apply_dev_inventory() -> void:
	# TASK 07-E：測試資源全補滿（金幣／愛心幣／升級貨物）。
	# 只在測試存檔生效，正式存檔的數值不會被寫回。
	if test_unlimited_resources:
		_fill_test_resources()
		return
	if not unlimited_hearts:
		return
	inventory["heart_coins"] = HEART_COINS_TEST_CAP


## 測試資源補滿：金幣與所有「升級可能會用到」的資源都拉到上限。
## 只改記憶體中的 inventory；因為存檔已切到 dev_savegame.*，正式存檔不受影響。
func _fill_test_resources() -> void:
	for key: String in inventory.keys():
		inventory[key] = maxi(int(inventory.get(key, 0)), TEST_RESOURCE_CAP)
	inventory["gold"] = TEST_RESOURCE_CAP
	inventory["heart_coins"] = TEST_RESOURCE_CAP
	_dirty = true
	inventory_changed.emit(inventory.duplicate(true))
	print("[DEV] 測試模式：資源全滿（金幣／愛心幣／貨物 %d）" % TEST_RESOURCE_CAP)


## 測試資源按鈕（設定面板的「資源全滿」入口呼叫）。
## 非測試模式一律回 false，正式版不會有任何行為。
func refill_test_resources() -> bool:
	if not test_unlimited_resources:
		return false
	_fill_test_resources()
	return true


## 由 UIRoot（場景樹最後一個節點）在啟動後呼叫：此刻所有 autoload 都已 _ready
## 並從存檔還原，離線結算才拿得到關卡進度、家園等級、領地核心。
func settle_initial_offline() -> void:
	if not _pending_initial_offline:
		return
	_pending_initial_offline = false
	_apply_offline_progress()
	save_game()


func has_pending_initial_offline() -> bool:
	return _pending_initial_offline


func _process(delta: float) -> void:
	_tick_dev_time(delta)
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL:
		_autosave_timer = 0.0
		if _dirty:
			save_game()


func _notification(what: int) -> void:
	if not _initialized:
		return

	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, \
		NOTIFICATION_WM_GO_BACK_REQUEST, \
		NOTIFICATION_APPLICATION_PAUSED, \
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_game()
		NOTIFICATION_APPLICATION_RESUMED:
			# 從背景返回：補算暫停期間的離線收益。
			_apply_offline_progress()
			save_game()


# ============================================================================
# 初始化 / 外部 JSON
# ============================================================================

func _reset_to_defaults() -> void:
	base_stats = _default_base_stats.duplicate(true)
	inventory = _empty_inventory()
	cosmetics = DEFAULT_COSMETICS.duplicate(true)
	cosmetics["unlocked"] = []
	equipment = _normalize_equipment(DEFAULT_EQUIPMENT.duplicate(true))
	last_logout_timestamp = _now()
	time_high_water = last_logout_timestamp
	last_offline_report = {}
	_save_sections = {}
	cooking_discovered = {}
	last_save_unix_time = _now()
	save_integrity_ok = true
	save_is_legacy = false
	clock_rollback_detected = false
	_dirty = false


## 背包初始值：以 ResourceDB 的註冊表為準（新增資源只要改 JSON）。
func _empty_inventory() -> Dictionary:
	var out: Dictionary = {}
	var db := _resource_db()
	if db != null:
		for id: String in db.call("all_ids") as Array:
			out[id] = 0
	if out.is_empty():
		out = DEFAULT_INVENTORY.duplicate(true)
	return out


func _resource_db() -> Node:
	return get_node_or_null("/root/ResourceDB")


## 離線設定：上限時數、延長規則、哪些系統參與結算。
func _load_offline_config() -> void:
	offline_max_seconds = float(OFFLINE_MAX_SECONDS)
	offline_hard_cap_seconds = float(OFFLINE_MAX_SECONDS)
	offline_min_seconds_to_show = 60
	offline_systems_enabled = {}
	offline_extensions = {}
	offline_decay_start_hours = 12.0
	offline_decay_end_hours = 12.0

	var cfg := read_json_file(OFFLINE_CONFIG_PATH)
	if cfg.is_empty():
		return

	offline_max_seconds = maxf(60.0, _read_number(cfg, "max_offline_hours", offline_max_seconds / 3600.0) * 3600.0)
	offline_hard_cap_seconds = maxf(
		offline_max_seconds, _read_number(cfg, "hard_cap_hours", offline_hard_cap_seconds / 3600.0) * 3600.0
	)
	offline_min_seconds_to_show = maxi(0, int(_read_number(cfg, "min_seconds_to_show", 60.0)))
	offline_decay_start_hours = maxf(0.0, _read_number(cfg, "decay_start_hours", 12.0))
	offline_decay_end_hours = maxf(
		offline_decay_start_hours, _read_number(cfg, "decay_end_hours", 12.0)
	)

	var systems: Variant = cfg.get("systems", {})
	if typeof(systems) == TYPE_DICTIONARY:
		for key: Variant in (systems as Dictionary).keys():
			if str(key).begins_with("_"):
				continue
			offline_systems_enabled[str(key)] = bool((systems as Dictionary)[key])

	var ext: Variant = cfg.get("extensions", {})
	if typeof(ext) == TYPE_DICTIONARY:
		offline_extensions = (ext as Dictionary).duplicate(true)


# ============================================================================
# 開發用時間加速（data/dev_config.json）
# ============================================================================
#
# 為什麼要有這東西：
#   掛機遊戲的驗證成本幾乎都在「等」。等 12 小時看離線收益、等 30 分鐘看體力、
#   等作物成熟。開發時改成改一個純文字檔就能把時間往前推，
#   而且所有系統仍然走同一個 now_unix()，不必為了測試改任何一行遊戲邏輯。
#
# 安全性：
#   enabled=false 時 dev_time_offset 永遠是 0，now_unix() 等於系統時間，
#   行為與沒有這個功能完全相同（不影響正式版）。

func _load_dev_config() -> void:
	dev_time_enabled = false
	dev_time_scale = 1.0
	dev_log_interval = 600.0

	test_unlimited_resources = false
	_save_path = SAVE_PATH
	_save_backup_path = SAVE_BACKUP_PATH
	_save_tmp_path = SAVE_TMP_PATH

	var cfg := read_json_file(DEV_CONFIG_PATH)
	if cfg.is_empty():
		return

	# TASK 07-E：測試資源（金幣／愛心幣／升級貨物／魚叉漁網）。
	# 這一步必須在 load_game() 之前，存讀路徑才會即時切到獨立測試檔。
	test_unlimited_resources = bool(cfg.get("test_unlimited_resources", false))
	if test_unlimited_resources:
		_save_path = TEST_SAVE_PATH
		_save_backup_path = TEST_SAVE_BACKUP_PATH
		_save_tmp_path = TEST_SAVE_TMP_PATH
		# 魚叉／漁網補滿由 FishingSystem 讀同一個旗標處理（見 apply_test_refill）。
		print("[DEV] 測試模式：使用獨立存檔 %s（正式存檔不受影響）" % TEST_SAVE_PATH)

	unlimited_hearts = bool(cfg.get("unlimited_hearts", false))
	if unlimited_hearts:
		# 直接把愛心幣補到上限，方便測試開墾與商店。
		inventory["heart_coins"] = maxi(int(inventory.get("heart_coins", 0)), HEART_COINS_TEST_CAP)
		print("[DEV] 測試模式：愛心幣無限（%d）" % HEART_COINS_TEST_CAP)

	dev_time_enabled = bool(cfg.get("enabled", false))
	dev_time_scale = clampf(_read_number(cfg, "time_scale", 1.0), 1.0, 3600.0)
	dev_log_interval = maxf(0.0, _read_number(cfg, "log_interval_seconds", 600.0))

	if not dev_time_enabled:
		return

	# 讀回上次的偏移，讓「關掉遊戲再開」不會把模擬進度歸零。
	var state := _read_dev_clock_state()
	dev_time_offset = maxf(0.0, _read_number(state, "offset", 0.0))

	# warp_seconds：改這個數字就是一次性時光跳躍。
	# 只補「比上次多出來的部分」，所以把 0 改成 8h 會跳 8h，
	# 再改成 16h 只會再跳 8h；要整個歸零就刪掉 user://dev_clock_state.json。
	var want_warp := maxf(0.0, _read_number(cfg, "warp_seconds", 0.0))
	var applied := maxf(0.0, _read_number(state, "applied_warp", 0.0))
	if want_warp > applied + 0.5:
		dev_time_offset += want_warp - applied
		applied = want_warp
		_write_dev_clock_state(applied)
	elif applied <= 0.0:
		_write_dev_clock_state(0.0)

	print("[DEV] 時間加速已啟用：scale=%.2f offset=%.0fs (%.2fh)" % [
		dev_time_scale, dev_time_offset, dev_time_offset / 3600.0
	])


func _tick_dev_time(delta: float) -> void:
	if not dev_time_enabled:
		return
	if dev_time_scale > 1.0:
		dev_advance(delta * (dev_time_scale - 1.0))

	_dev_log_accum += delta * maxf(1.0, dev_time_scale)
	if dev_log_interval > 0.0 and _dev_log_accum >= dev_log_interval:
		_dev_log_accum = 0.0
		print("[DEV] now=%s offset=%.0fs inv=%s" % [
			dev_now_text(), dev_time_offset, str(inventory)
		])


## 直接把虛擬時鐘往前推 n 秒（headless 模擬器與除錯指令用）。
## 只動 offset，不觸發任何結算——結算仍由各系統自己依 now_unix() 判斷。
func dev_advance(seconds: float) -> void:
	if not dev_time_enabled or seconds <= 0.0:
		return
	dev_time_offset += seconds
	_write_dev_clock_state(maxf(0.0, _read_number(_read_dev_clock_state(), "applied_warp", 0.0)))


func dev_set_scale(scale: float) -> void:
	dev_time_scale = clampf(scale, 1.0, 3600.0)


## 執行期重新讀 data/dev_config.json（改完檔案不用重開遊戲）。
func dev_reload_config() -> void:
	_load_dev_config()


func dev_now_text() -> String:
	return Time.get_datetime_string_from_unix_time(int(now_unix()), true)


## 遊戲內認定的「現在」。所有系統都該用這個，不要各自呼叫 Time。
func now_unix() -> float:
	if dev_time_enabled:
		return Time.get_unix_time_from_system() + dev_time_offset
	return Time.get_unix_time_from_system()


func _read_dev_clock_state() -> Dictionary:
	if not FileAccess.file_exists(DEV_CLOCK_STATE_PATH):
		return {}
	var file := FileAccess.open(DEV_CLOCK_STATE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


func _write_dev_clock_state(applied_warp: float) -> void:
	var file := FileAccess.open(DEV_CLOCK_STATE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"offset": dev_time_offset,
		"applied_warp": applied_warp,
		"saved_now": now_unix(),
	}, "  "))
	file.close()


## 局外永久加成表。
func _load_progression_config() -> void:
	progression = read_json_file(PROGRESSION_CONFIG_PATH)
	if progression.is_empty():
		push_warning("GameManager: 找不到 %s，局外永久加成將不生效。" % PROGRESSION_CONFIG_PATH)


func _load_balance_config() -> void:
	_default_base_stats = DEFAULT_BASE_STATS.duplicate(true)
	offline_rates = DEFAULT_OFFLINE_RATES.duplicate(true)
	_catchup_ratio = CATCHUP_RATIO
	_catchup_bonus_ratio = CATCHUP_BONUS_RATIO
	_rank_threshold = RANK_THRESHOLD

	if not FileAccess.file_exists(BALANCE_CONFIG_PATH):
		return

	var config := read_json_file(BALANCE_CONFIG_PATH)
	if config.is_empty():
		return

	var stats_config: Variant = config.get("base_stats", {})
	if typeof(stats_config) == TYPE_DICTIONARY:
		var stats_dict: Dictionary = stats_config
		for key: String in _default_base_stats.keys():
			_default_base_stats[key] = _read_number(stats_dict, key, float(_default_base_stats[key]))

	var rates_config: Variant = config.get("offline_rates", {})
	if typeof(rates_config) == TYPE_DICTIONARY:
		var rates_dict: Dictionary = rates_config
		for key: String in offline_rates.keys():
			# 速率不得為負，否則離線會倒扣資源。
			offline_rates[key] = maxf(0.0, _read_number(rates_dict, key, float(offline_rates[key])))

	var battle_config: Variant = config.get("battle", {})
	if typeof(battle_config) == TYPE_DICTIONARY:
		_battle_config = (battle_config as Dictionary).duplicate(true)

	var catchup_config: Variant = config.get("catchup", {})
	if typeof(catchup_config) == TYPE_DICTIONARY:
		var catchup_dict: Dictionary = catchup_config
		_rank_threshold = int(_read_number(catchup_dict, "rank_threshold", float(_rank_threshold)))
		_catchup_ratio = clampf(_read_number(catchup_dict, "ratio", _catchup_ratio), 0.0, 1.0)
		_catchup_bonus_ratio = maxf(0.0, _read_number(catchup_dict, "bonus_ratio", _catchup_bonus_ratio))


## 通用 JSON 讀取工具；後續配方、關卡、掉落表都直接複用。
func read_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("GameManager: 無法讀取 JSON %s（錯誤碼 %d）" % [path, FileAccess.get_open_error()])
		return {}

	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("GameManager: JSON 格式錯誤或非物件 %s" % path)
		return {}

	return parsed


# ============================================================================
# 離線掛機
# ============================================================================

func _apply_offline_progress() -> void:
	if _applying:
		return
	_applying = true

	var now := _now()

	# 以高水位線為基準：玩家若把時鐘往回調，elapsed 會 <= 0，拿不到任何離線收益。
	var reference := maxf(last_logout_timestamp, time_high_water)
	var elapsed := now - reference

	if elapsed < -CLOCK_ROLLBACK_TOLERANCE:
		clock_rollback_detected = true
		push_warning("GameManager: 偵測到裝置時間大幅回調（%.1fs），已忽略本次離線結算。" % elapsed)

	if elapsed <= 0.0:
		last_logout_timestamp = now
		time_high_water = maxf(time_high_water, now)
		_applying = false
		return

	# 統一結算：基礎速率 + 各子系統的 process_offline_time()。
	# 注意：這裡只「計算」，不直接入庫；入庫由離線彈窗的「領取」按鈕觸發，
	# 玩家才看得到自己拿到什麼，也才有雙倍領取的空間。
	var bundle := calculate_offline_bundle(elapsed)
	var seconds := int(bundle.get("seconds", 0.0))
	var rewards: Dictionary = bundle.get("total", {})

	last_logout_timestamp = now
	time_high_water = maxf(time_high_water, now)

	# 靜默門檻：離線太短或完全沒有產出時不建立報告，
	# 玩家不會被「歡迎回來（0 收益）」的彈窗打斷，也不會有兩次結算各彈一次。
	var worth_showing := seconds >= offline_min_seconds_to_show
	if worth_showing:
		var any_gain := false
		for key: Variant in rewards.keys():
			if int(rewards[key]) > 0:
				any_gain = true
				break
		if not any_gain:
			for sys_id: Variant in (bundle.get("by_system", {}) as Dictionary).keys():
				var gains: Variant = (bundle.get("by_system", {}) as Dictionary)[sys_id]
				if typeof(gains) == TYPE_DICTIONARY:
					for key: Variant in (gains as Dictionary).keys():
						if int((gains as Dictionary)[key]) > 0:
							any_gain = true
							break
				if any_gain:
					break
		worth_showing = any_gain
	if not worth_showing:
		last_offline_report = {}
		_dirty = true
		_applying = false
		return

	last_offline_report = {
		"seconds": seconds,
		"effective_seconds": float(bundle.get("effective_seconds", float(seconds))),
		"decay_factor": float(bundle.get("decay_factor", 1.0)),
		"elapsed": int(elapsed),
		"capped": bool(bundle.get("capped", false)),
		"cap_seconds": float(bundle.get("cap_seconds", offline_max_seconds)),
		"rewards": rewards.duplicate(true),
		# total 與 by_system 都留在報告裡：彈窗分組顯示與「領取」都靠這兩份資料。
		"total": rewards.duplicate(true),
		"by_system": (bundle.get("by_system", {}) as Dictionary).duplicate(true),
		"claimed": false,
		"duration_text": format_duration(seconds),
	}

	_dirty = true
	_applying = false

	offline_rewards_calculated.emit(last_offline_report)


## 依秒數換算離線資源；速率由 balance_config.json 的 offline_rates 決定。
func calculate_offline_rewards(seconds: int) -> Dictionary:
	var rewards: Dictionary = {}
	var safe_seconds := int(clampf(float(seconds), 0.0, offline_max_seconds))

	for key: String in offline_rates.keys():
		var rate := float(offline_rates.get(key, 0.0))
		rewards[key] = int(floor(rate * float(safe_seconds)))

	return rewards


# ============================================================================
# 跨系統離線結算（統一派發）
# ============================================================================

## 目前可用的離線上線（秒）。
##
## v2.2 起是硬上限：不做任何建築／領地延長，玩家看到的就是同一個數字，
## 不必猜「我這棟蓋到幾級可以掛多久」。要延長再開 offline_config.json 的
## extensions，程式路徑還在。
func get_offline_cap_seconds() -> float:
	return clampf(offline_max_seconds, 60.0, offline_hard_cap_seconds)


## 離線戰鬥產出：不再「掃蕩某一關」，改成每個已解鎖關卡各自提供基礎產出。
##
## 為什麼改：舊做法是挑「單場淨值最高」的那一關重複掃蕩，結果只有最高關卡有意義，
## 其他關卡解鎖了也等於沒解鎖。現在改成每關都給自己的基礎產出（data/stages.json
## 的 offline_per_hour），玩家解鎖越多關，離線收益就越高，而且每一關都有存在感。
##
## 三個把關：
##   1. 只算「已解鎖」的關卡（沒打過的不會自己冒收益）
##   2. 只算「打得贏」的關卡（打不贏的關卡不能當背景農場）
##   3. 產出表在 JSON，腳本不寫死數字
func _offline_battle_yield(elapsed_seconds: float) -> Dictionary:
	if elapsed_seconds <= 0.0:
		return {}
	if not bool(offline_systems_enabled.get("battle", true)):
		return {}

	var stage := get_node_or_null("/root/StageSystem")
	var battle := get_node_or_null("/root/BattleSystem")
	if stage == null or battle == null:
		return {}

	var ids: Array = stage.get("stage_order") as Array
	if ids.is_empty():
		return {}

	var hours := elapsed_seconds / 3600.0
	var out: Dictionary = {}

	for i in range(ids.size()):
		var id := str(ids[i])
		if not bool(stage.call("is_stage_unlocked", i)):
			continue

		var info: Dictionary = stage.call("get_stage_by_id", id) as Dictionary
		if info.is_empty():
			continue

		# 打得贏才算：這關現在還打不過就不該有背景收益。
		var preview: Dictionary = battle.call("preview_battle", id) as Dictionary
		if not bool(preview.get("likely_clearable", false)):
			continue

		var per_hour: Variant = info.get("offline_per_hour", null)
		if typeof(per_hour) != TYPE_DICTIONARY:
			continue

		for key: Variant in (per_hour as Dictionary).keys():
			var amount := int(floor(float((per_hour as Dictionary)[key]) * hours))
			if amount > 0:
				out[str(key)] = int(out.get(str(key), 0)) + amount

	return out


## 一組資源折算成金幣的價值（金幣本身算 1）。給「哪一關值得打」的比較用。
func _sell_value_of(gains: Dictionary) -> float:
	var db := _resource_db()
	var total := 0.0
	for key: Variant in gains.keys():
		var id := str(key)
		var amount := float(gains[key])
		if amount <= 0.0:
			continue
		if id == "gold":
			total += amount
			continue
		if db == null:
			continue
		total += amount * float(db.call("sell_price_of", id))
	return total


## 單場期望掉落（用掉落表算期望值，不是抽樣）：
## Σ (min+max)/2 × chance × 倍率。
func _expected_drops(stage: Dictionary, multiplier: float) -> Dictionary:
	var out: Dictionary = {}
	var table: Variant = stage.get("drop_table", [])
	if typeof(table) != TYPE_ARRAY:
		return out
	var mult := maxf(0.0, multiplier)
	for entry: Variant in (table as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var drop: Dictionary = entry
		var key := str(drop.get("id", ""))
		if key.is_empty():
			continue
		var chance := clampf(_read_number(drop, "chance", 1.0), 0.0, 1.0)
		if chance <= 0.0:
			continue
		var min_amount := _read_number(drop, "min", 1.0)
		var max_amount := maxf(min_amount, _read_number(drop, "max", min_amount))
		out[key] = float(out.get(key, 0.0)) + (min_amount + max_amount) * 0.5 * chance * mult
	return out


## 統一離線結算：依序問各系統 process_offline_time()，匯總成
## { "by_system": {system: {res: amt}}, "total": {res: amt} }。
## 只計算、不入庫——入庫由 UI 的「領取」按鈕呼叫 claim_offline_report()。
## 離線「有效秒數」：v2.2 起是硬上限，前 12 小時全額，之後不再累積。
## 衰減公式還留著（decay_end > decay_start 就會生效），但資料檔把兩者設成相同，
## 所以現在等於單純封頂，回傳值就是 min(經過秒數, 12 小時)。
##
##   0 ──12h──▶ 全額（12 小時 = 12 小時等效）
##   12h+    ▶ 12 小時（硬上限）
func offline_effective_seconds(elapsed_seconds: float) -> float:
	var capped := get_offline_cap_seconds()
	var t := clampf(elapsed_seconds, 0.0, capped)
	var start := offline_decay_start_hours * 3600.0
	var end := offline_decay_end_hours * 3600.0

	if t <= start:
		return t
	if end <= start:
		return start
	if t >= end:
		return start + (end - start) * 0.5

	# 梯形：全額段 + 剩餘段的線性斜坡面積。
	var over := t - start
	var span := end - start
	var factor := 1.0 - over / span
	return start + over * (1.0 + factor) * 0.5


func calculate_offline_bundle(elapsed_seconds: float) -> Dictionary:
	var capped := get_offline_cap_seconds()
	var seconds := clampf(elapsed_seconds, 0.0, capped)
	# 各系統都吃「有效秒數」，戰鬥掃蕩也一樣，才不會有人繞過衰減。
	var effective := offline_effective_seconds(elapsed_seconds)

	var by_system: Dictionary = {}
	var total: Dictionary = {}
	if seconds <= 0.0 or effective <= 0.0:
		return {"ok": false, "seconds": 0.0, "by_system": by_system, "total": total}

	# 基礎離線速率（balance_config.offline_rates）視為 "base" 系統。
	var base_rewards := calculate_offline_rewards(int(effective))
	var base_clean: Dictionary = {}
	for key: String in base_rewards.keys():
		var amount := int(base_rewards[key])
		if amount > 0:
			base_clean[key] = amount
	if not base_clean.is_empty():
		by_system["base"] = base_clean
		_merge_gain(total, base_clean)

	# 戰鬥：金幣的唯一來源。離線時玩家不在，改成「自動掃蕩目前打得贏的最高關卡」，
	# 用的是一般戰鬥掉落表（can_challenge／resolve_battle 的規則完全一致），
	# 只是不扣入場費、不計「今日手動出戰」，這樣離線才有金幣與肉。
	var battle_gain := _offline_battle_yield(effective)
	if not battle_gain.is_empty():
		by_system["battle"] = battle_gain
		_merge_gain(total, battle_gain)

	# 每個系統只結算自己的資源，跨區由 add_resource_from 的產地規則把關。
	var systems := {
		"mining": "/root/MiningSystem",
		"fishing": "/root/FishingSystem",
		"cooking": "/root/CookingSystem",
		"homestead": "/root/HomesteadSystem",
		"territory": "/root/TerritorySystem",
	}

	for system_id: String in systems.keys():
		if not bool(offline_systems_enabled.get(system_id, true)):
			continue
		var node := get_node_or_null(str(systems[system_id]))
		if node == null or not node.has_method("process_offline_time"):
			continue
		var gained: Dictionary = node.call("process_offline_time", int(effective)) as Dictionary
		if gained.is_empty():
			continue
		var clean: Dictionary = {}
		for key: Variant in gained.keys():
			var amount := int(gained[key])
			if amount > 0:
				clean[str(key)] = amount
		if clean.is_empty():
			continue
		by_system[system_id] = clean
		_merge_gain(total, clean)

	return {
		"ok": not total.is_empty(),
		"seconds": seconds,
		"effective_seconds": effective,
		"decay_factor": effective / maxf(seconds, 1.0),
		"elapsed": elapsed_seconds,
		"capped": elapsed_seconds > capped + 0.5,
		"cap_seconds": capped,
		"by_system": by_system,
		"total": total,
		"duration_text": format_duration(int(seconds)),
	}


## 領取離線包裹：把 total 寫進背包並存檔。
func claim_offline_bundle(bundle: Dictionary, multiplier: int = 1) -> Dictionary:
	var total: Variant = bundle.get("total", {})
	if typeof(total) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "沒有可領取的資源"}

	var mult := maxi(1, multiplier)
	var granted: Dictionary = {}
	for key: Variant in (total as Dictionary).keys():
		var amount := int((total as Dictionary)[key]) * mult
		if amount <= 0:
			continue
		add_resource(str(key), amount)
		granted[str(key)] = amount

	if granted.is_empty():
		return {"ok": false, "reason": "沒有可領取的資源"}

	save_game()
	return {"ok": true, "granted": granted, "multiplier": mult}


func _merge_gain(target: Dictionary, source: Dictionary) -> void:
	for key: Variant in source.keys():
		target[str(key)] = int(target.get(str(key), 0)) + int(source[key])


# ============================================================================
# 局外養成 → 戰鬥屬性橋接
# ============================================================================


## 任務 6-2：生活系統永久加成明細（礦山／漁港／農場／餐廳）。
## 這是唯一的計算入口：戰鬥屬性、圖鑑頁、三選一提示卡都讀這一份，
## 避免同一條加成在兩處各算一次而數值對不上。
## 回傳：每家系統自己的明細 + totals（已加總，直接套進戰鬥）。
func get_life_bonus_breakdown() -> Dictionary:
	var rules: Dictionary = _read_dict(progression, "permanent_bonus")
	var mining_out: Dictionary = {"attack_flat": 0.0, "crit_dmg_flat": 0.0}
	var fishing_out: Dictionary = {"atk_speed_flat": 0.0, "move_speed_flat": 0.0}
	var homestead_out: Dictionary = {"attack_percent": 0.0}
	var cooking_out: Dictionary = {
		"max_hp_flat": 0.0, "attack_flat": 0.0, "hp_regen_flat": 0.0, "crit_dmg_flat": 0.0,
	}

	# --- 礦山：鍛造階級（MiningSystem.forge_level）---------------------------
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null and mining.has_method("get_forge_bonus"):
		var forge: Dictionary = mining.call("get_forge_bonus") as Dictionary
		mining_out["attack_flat"] = _read_number(forge, "attack", 0.0)
		mining_out["crit_dmg_flat"] = _read_number(forge, "crit_dmg", 0.0)

	# --- 漁港：每種魚一次 + 稀有度加碼 ---------------------------------------
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null and fishing.has_method("get_species_progress"):
		var fishing_rules: Dictionary = _read_dict(rules, "fishing")
		var per_species: Dictionary = _read_dict(fishing_rules, "per_species")
		var progress: Dictionary = fishing.call("get_species_progress") as Dictionary
		var ids: Variant = progress.get("ids", [])
		var species_count := 0
		if typeof(ids) == TYPE_ARRAY:
			species_count = (ids as Array).size()
		if species_count > 0:
			fishing_out["atk_speed_flat"] = _read_number(per_species, "atk_speed", 0.0) * float(species_count)
			fishing_out["move_speed_flat"] = _read_number(per_species, "move_speed", 0.0) * float(species_count)

		var rarity_bonus: Dictionary = _read_dict(fishing_rules, "rarity_bonus")
		if not rarity_bonus.is_empty() and typeof(ids) == TYPE_ARRAY:
			for fish_id: Variant in (ids as Array):
				var rarity := _species_rarity(fishing, str(fish_id))
				var r: Dictionary = _read_dict(rarity_bonus, rarity)
				fishing_out["atk_speed_flat"] = float(fishing_out["atk_speed_flat"]) \
					+ _read_number(r, "atk_speed", 0.0)
				fishing_out["move_speed_flat"] = float(fishing_out["move_speed_flat"]) \
					+ _read_number(r, "move_speed", 0.0)

	# --- 農場：訓練場（atk 百分比，依建築等級）------------------------------
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead != null and homestead.has_method("get_building_level"):
		var hb: Dictionary = _read_dict(_read_dict(rules, "homestead"), "buildings")
		var tg: Dictionary = _read_dict(hb, "training_ground")
		var tg_level := int(homestead.call("get_building_level", "training_ground"))
		if tg_level > 0:
			homestead_out["attack_percent"] = _read_number(tg, "atk_percent_per_level", 0.0) * float(tg_level)

	# --- 餐廳：美食圖鑑（每道首次製作 + 里程碑）------------------------------
	var cooking_rules: Dictionary = _read_dict(rules, "cooking")
	var per_recipe: Dictionary = _read_dict(cooking_rules, "per_recipe_discovered")
	var discovered := cooking_discovered.size()
	if discovered > 0 and not per_recipe.is_empty():
		cooking_out["max_hp_flat"] = _read_number(per_recipe, "max_hp", 0.0) * float(discovered)
		cooking_out["attack_flat"] = _read_number(per_recipe, "attack", 0.0) * float(discovered)
		cooking_out["hp_regen_flat"] = _read_number(per_recipe, "hp_regen", 0.0) * float(discovered)
		cooking_out["crit_dmg_flat"] = _read_number(per_recipe, "crit_dmg", 0.0) * float(discovered)

	var milestone_every := maxi(0, int(_read_number(cooking_rules, "milestone_every", 0.0)))
	if milestone_every > 0:
		var milestones := discovered / milestone_every
		if milestones > 0:
			var bonus: Dictionary = _read_dict(cooking_rules, "milestone_bonus")
			cooking_out["max_hp_flat"] = float(cooking_out["max_hp_flat"]) \
				+ _read_number(bonus, "max_hp", 0.0) * float(milestones)
			cooking_out["attack_flat"] = float(cooking_out["attack_flat"]) \
				+ _read_number(bonus, "attack", 0.0) * float(milestones)

	# --- 加總 ---------------------------------------------------------------
	var totals: Dictionary = {
		"max_hp_flat": float(cooking_out["max_hp_flat"]),
		"attack_flat": float(mining_out["attack_flat"]) + float(cooking_out["attack_flat"]),
		"attack_percent": float(homestead_out["attack_percent"]),
		"atk_speed_flat": float(fishing_out["atk_speed_flat"]),
		"move_speed_flat": float(fishing_out["move_speed_flat"]),
		"crit_dmg_flat": float(mining_out["crit_dmg_flat"]) + float(cooking_out["crit_dmg_flat"]),
		"hp_regen_flat": float(cooking_out["hp_regen_flat"]),
	}
	return {
		"mining": mining_out,
		"fishing": fishing_out,
		"homestead": homestead_out,
		"cooking": cooking_out,
		"totals": totals,
	}


## 最終戰鬥屬性。這是「進入關卡那一刻」的完整數值：
##   base_stats（餐廳累積）
##   + 鍛造（MiningSystem.forge_level）
##   + 美食圖鑑（首次製作餐廳）
##   + 魚拓圖鑑（首次釣到魚種）
##   + 家園訓練場（atk 百分比）
##   + 領地神殿（max_hp 百分比）
## 回傳鍵：max_hp / atk / atk_speed / move_speed / crit_rate / crit_dmg /
##         damage_reduction / hp_regen。
func get_player_combat_stats() -> Dictionary:
	var base_extra: Dictionary = _read_dict(progression, "base_extra_stats")
	var caps: Dictionary = _read_dict(progression, "stat_caps")

	var max_hp := maxf(0.0, _read_number(base_stats, "max_hp", 0.0))
	var atk := maxf(0.0, _read_number(base_stats, "attack", 0.0))
	var atk_speed := maxf(0.01, _read_number(base_stats, "attack_speed", 1.0))
	var crit_rate := clampf(_read_number(base_stats, "crit_rate", 0.0), 0.0, 1.0)
	var move_speed := maxf(0.0, _read_number(base_extra, "move_speed", 100.0))
	var crit_dmg := maxf(1.0, _read_number(base_extra, "crit_dmg", 2.0))
	var damage_reduction := maxf(0.0, _read_number(base_extra, "damage_reduction", 0.0))
	var hp_regen := maxf(0.0, _read_number(base_extra, "hp_regen", 0.0))
	# 職業護盾設定（預設空：沒有騎士被動就不存在這條血）。
	var shield_cfg: Dictionary = {}

	# --- 生活系統永久加成（礦山／漁港／農場／餐廳，唯一入口）-----------------
	# 任務 6-2：把四條線的加成集中成一份 breakdown，
	# 戰鬥數值與 UI 都讀同一份，不會出現「面板顯示 +12% 實際只加 8%」。
	var life := _read_dict(get_life_bonus_breakdown(), "totals")
	max_hp += float(life.get("max_hp_flat", 0.0))
	atk += float(life.get("attack_flat", 0.0))
	atk_speed += float(life.get("atk_speed_flat", 0.0))
	move_speed += float(life.get("move_speed_flat", 0.0))
	crit_dmg += float(life.get("crit_dmg_flat", 0.0))
	hp_regen += float(life.get("hp_regen_flat", 0.0))
	atk *= (1.0 + float(life.get("attack_percent", 0.0)))

	# --- 領地神殿（max_hp 百分比，依核心格數）--------------------------------
	var territory := get_node_or_null("/root/TerritorySystem")
	if territory != null and territory.has_method("get_core_count"):
		var t_rules: Dictionary = _read_dict(_read_dict(progression, "permanent_bonus"), "territory")
		var per_core := _read_number(t_rules, "core_hp_percent", 0.0)
		var cores := int(territory.call("get_core_count"))
		if cores > 0 and per_core > 0.0:
			max_hp *= (1.0 + per_core * float(cores))

	# --- 家園等級突破（固定 atk / max_hp / crit_rate）----------------------
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("get_breakthrough_bonus"):
		var tb: Dictionary = slime.call("get_breakthrough_bonus") as Dictionary
		if not tb.is_empty():
			max_hp += _read_number(tb, "max_hp", 0.0)
			atk += _read_number(tb, "attack", 0.0)
			crit_rate += _read_number(tb, "crit_rate", 0.0)
			atk_speed += _read_number(tb, "attack_speed", 0.0)
			move_speed += _read_number(tb, "move_speed", 0.0)
			crit_dmg += _read_number(tb, "crit_dmg", 0.0)
			hp_regen += _read_number(tb, "hp_regen", 0.0)

	# --- 轉職被動（職業加成唯一入口）-----------------------------------------
	# 只讀 SlimeLevelSystem 算好的 modifiers，這裡不做任何職業判斷：
	# 切職業／重置時只要 job_id 一變，下一次查詢就是新數值，
	# 不可能出現「舊加成沒清掉」或「同一個加成疊兩次」。
	if slime != null and slime.has_method("get_job_modifiers"):
		var jm: Dictionary = slime.call("get_job_modifiers") as Dictionary
		var hp_pct := _read_number(jm, "max_hp_percent", 0.0)
		if hp_pct > 0.0:
			max_hp *= (1.0 + hp_pct)
		# 騎士護盾設定原樣傳給 BattleSystem（它才是每幀在跑傷害的地方）。
		# 這裡只是搬運，不在 GameManager 判定什麼時候觸發。
		var shield_value: Variant = jm.get("shield", {})
		if typeof(shield_value) == TYPE_DICTIONARY and not (shield_value as Dictionary).is_empty():
			shield_cfg = (shield_value as Dictionary).duplicate(true)

	# --- 成就永久加成（reward.permanent，例如見習鐵衛 max_hp +50）--------------
	var ach_sys := get_node_or_null("/root/AchievementSystem")
	if ach_sys != null and ach_sys.has_method("get_permanent_bonus"):
		var perm: Dictionary = ach_sys.call("get_permanent_bonus") as Dictionary
		max_hp += _read_number(perm, "max_hp", 0.0)
		atk += _read_number(perm, "attack", 0.0)
		crit_rate += _read_number(perm, "crit_rate", 0.0)

	# --- 圖鑑永久套裝加成（唯一入口）-----------------------------------------
	# 只讀 CodexSystem 算好的百分比；切職業／重置都不會動到圖鑑進度，
	# 因此這裡算出來的加成不會因為轉職而消失或疊加。
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("get_stat_modifiers"):
		var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		var atk_pct := _read_number(cm, "attack_percent", 0.0)
		var hp_pct2 := _read_number(cm, "max_hp_percent", 0.0)
		var def_pct := _read_number(cm, "defense_percent", 0.0)
		if atk_pct > 0.0:
			atk *= (1.0 + atk_pct)
		if hp_pct2 > 0.0:
			max_hp *= (1.0 + hp_pct2)
		if def_pct > 0.0:
			damage_reduction = minf(0.9, damage_reduction + def_pct)

	# --- 裝備圖鑑永久加成（無需穿戴：已解鎖即計入面板）----------------------
	# 介面先預留：解鎖新的裝備／外觀時把永久加成寫進 equipment.codex_bonus，
	# 這裡每次都重算，因此換穿／卸下都不會讓這份加成消失或重複疊加。
	# 穿戴槽位只影響主動技、單一被動技與角色外觀，不影響這一段。
	# 直接向 CodexSystem 取得已解鎖裝備／外觀的永久生命與屬性加成，
	# 再與本機 equipment.codex_bonus 合併（同鍵取較大值，不重複疊加）。
	var equip_codex: Dictionary = get_codex_permanent_bonus()
	if codex != null and codex.has_method("get_permanent_codex_bonuses"):
		var sys_bonus_value: Variant = codex.call("get_permanent_codex_bonuses")
		if typeof(sys_bonus_value) == TYPE_DICTIONARY:
			for stat_key: String in (sys_bonus_value as Dictionary).keys():
				var sys_val := _read_number(sys_bonus_value as Dictionary, stat_key, 0.0)
				var cur_val := _read_number(equip_codex, stat_key, 0.0)
				if absf(sys_val) > absf(cur_val):
					equip_codex[stat_key] = sys_val
	if not equip_codex.is_empty():
		max_hp += _read_number(equip_codex, "max_hp", 0.0)
		max_hp += _read_number(equip_codex, "max_hp_flat", 0.0)
		atk += _read_number(equip_codex, "attack", 0.0)
		atk += _read_number(equip_codex, "attack_flat", 0.0)
		atk_speed += _read_number(equip_codex, "atk_speed", 0.0)
		atk_speed += _read_number(equip_codex, "atk_speed_flat", 0.0)
		move_speed += _read_number(equip_codex, "move_speed", 0.0)
		move_speed += _read_number(equip_codex, "move_speed_flat", 0.0)
		crit_rate += _read_number(equip_codex, "crit_rate", 0.0)
		crit_dmg += _read_number(equip_codex, "crit_dmg", 0.0)
		crit_dmg += _read_number(equip_codex, "crit_dmg_flat", 0.0)
		damage_reduction += _read_number(equip_codex, "damage_reduction", 0.0)
		hp_regen += _read_number(equip_codex, "hp_regen", 0.0)
		hp_regen += _read_number(equip_codex, "hp_regen_flat", 0.0)
		var e_atk_pct := _read_number(equip_codex, "attack_percent", 0.0)
		var e_hp_pct := _read_number(equip_codex, "max_hp_percent", 0.0)
		if e_atk_pct > 0.0:
			atk *= (1.0 + e_atk_pct)
		if e_hp_pct > 0.0:
			max_hp *= (1.0 + e_hp_pct)

	# --- 穿戴槽位（core / clothes / accessories）不套用基礎屬性 --------------
	# 槽位僅決定主動技、單一被動技與外觀顯示；圖鑑永久加成已在上方計入，
	# 此處不再讀取 accessories.stat_bonus，避免重複疊加穿戴中的基礎屬性。
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)

	# --- 上限夾制 -----------------------------------------------------------
	crit_rate = clampf(crit_rate, 0.0, _read_number(caps, "crit_rate", 1.0))
	crit_dmg = clampf(crit_dmg, 1.0, _read_number(caps, "crit_dmg", 10.0))
	damage_reduction = clampf(damage_reduction, 0.0, _read_number(caps, "damage_reduction", 0.8))
	atk_speed = clampf(atk_speed, 0.01, _read_number(caps, "atk_speed", 5.0))

	return {
		"max_hp": maxf(1.0, max_hp),
		"atk": maxf(0.0, atk),
		"atk_speed": atk_speed,
		"move_speed": move_speed,
		"crit_rate": crit_rate,
		"crit_dmg": crit_dmg,
		"damage_reduction": damage_reduction,
		"hp_regen": hp_regen,
		"shield": shield_cfg,
	}


## 圖鑑套裝的掛機產出倍率（farm／fish／mine）。
## 為什麼要在離線結算也吃：手動收成走各系統自己的 get_x_yield_mult，
## 離線走 process_offline_time；只加手動那條會變成「掛著反而變少」，
## 玩家一覺醒來發現加成不見了。三個系統共用這一個入口，避免各寫一份。
func codex_yield_mult(domain: String) -> float:
	if domain.is_empty():
		return 1.0
	var codex := get_node_or_null("/root/CodexSystem")
	if codex == null or not codex.has_method("get_stat_modifiers"):
		return 1.0
	var mods: Dictionary = codex.call("get_stat_modifiers") as Dictionary
	var pct := _read_number(mods, domain + "_yield_percent", 0.0)
	return 1.0 + maxf(0.0, pct)


## 供 UI 顯示「本週/本次有哪些永久加成」的拆解（不含百分比後段，夠用）。
func get_permanent_bonus_breakdown() -> Dictionary:
	var mining := get_node_or_null("/root/MiningSystem")
	var forge: Dictionary = {}
	if mining != null and mining.has_method("get_forge_bonus"):
		forge = mining.call("get_forge_bonus") as Dictionary

	var fishing := get_node_or_null("/root/FishingSystem")
	var species: Dictionary = {}
	if fishing != null and fishing.has_method("get_species_progress"):
		species = fishing.call("get_species_progress") as Dictionary

	return {
		"forge_level": int(mining.get("forge_level")) if mining != null else 0,
		"forge_bonus": forge,
		"cooking_discovered": cooking_discovered.size(),
		"species_discovered": int(species.get("discovered", 0)),
		"species_total": int(species.get("total", 0)),
	}


func _species_rarity(fishing: Node, fish_id: String) -> String:
	var types: Variant = fishing.get("fish_types")
	if typeof(types) != TYPE_ARRAY:
		return "common"
	for item: Variant in (types as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var t: Dictionary = item as Dictionary
		if str(t.get("id", "")) == fish_id:
			return str(t.get("rarity", "common"))
	return "common"


func _read_dict(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return value as Dictionary


## 是否還有「算好但沒領」的離線收益。
## 主頁的「下一步推薦」靠這個判斷，不能只看 last_offline_report 是否非空
## ——但也不能呼叫 take_offline_report，那會把報告清掉。
func has_pending_offline_report() -> bool:
	if last_offline_report.is_empty():
		return false
	if bool(last_offline_report.get("claimed", false)):
		return false
	var total: Variant = last_offline_report.get("total", {})
	if typeof(total) != TYPE_DICTIONARY:
		return false
	for key: Variant in (total as Dictionary).keys():
		if int((total as Dictionary)[key]) > 0:
			return true
	return false


## 取出（並清空）本次離線報告，供 UI 顯示一次性的「歡迎回來」彈窗。
func take_offline_report() -> Dictionary:
	var report := last_offline_report.duplicate(true)
	last_offline_report = {}
	return report


func format_duration(total_seconds: int) -> String:
	var seconds := maxi(total_seconds, 0)
	var hours := seconds / 3600
	var minutes := (seconds % 3600) / 60
	if hours > 0:
		return "%d 小時 %d 分" % [hours, minutes]
	if minutes > 0:
		return "%d 分 %d 秒" % [minutes, seconds % 60]
	return "%d 秒" % seconds


# ============================================================================
# 動態後追計算
# ============================================================================

## 餐廳後追加成。
## 規則：
## - player_rank <= 50：只獲得原本的 base_gain。
## - player_rank > 50：逐項檢查玩家目前基礎屬性是否低於 rank50_stats × 0.8；
##   若低於，該項額外獲得 top10_avg_stats × 0.005。
## - 加成後「屬性總值」不得超過 rank50_stats × 0.8，
##   因此真正可加的空間是 (cap - 當前值)，單次獲得量取其與 (base + bonus) 的較小值。
func calculate_cooking_gain(
	base_gain: Dictionary,
	player_rank: int,
	top10_avg_stats: Dictionary,
	rank50_stats: Dictionary
) -> Dictionary:
	var result: Dictionary = base_gain.duplicate(true)

	# 排名在門檻內（含第 50 名）：不啟用後追，原樣回傳。
	if player_rank <= _rank_threshold:
		return result

	for raw_key: Variant in base_gain.keys():
		var stat_key := str(raw_key)
		var base_value := maxf(0.0, _read_number(base_gain, raw_key, 0.0))

		# 只處理真正的基礎屬性；資源類 key（金幣…）不進入後追計算。
		if not base_stats.has(stat_key):
			continue

		# 該項屬性的追趕上限：第 50 名屬性 × 0.8。
		var cap := _read_number(rank50_stats, stat_key, 0.0) * _catchup_ratio
		if cap <= 0.0:
			# 該屬性沒有排名資料，維持原值。
			continue

		var current := _read_number(base_stats, stat_key, 0.0)

		# 只有「玩家目前該項屬性仍低於上限」才給後追加成。
		if current >= cap:
			continue

		# 後追加成量：top10 平均屬性 × 0.5%。
		var bonus := _read_number(top10_avg_stats, stat_key, 0.0) * _catchup_bonus_ratio
		var wanted := base_value + bonus

		# 剩餘可追趕空間：確保「當前值 + 本次獲得」不會突破 cap。
		var room := maxf(0.0, cap - current)
		var gain := minf(wanted, room)
		# 再套用屬性型別絕對上限（例如 crit_rate ≤ 1.0）。
		gain = minf(gain, _remaining_absolute_room(stat_key, current))

		result[raw_key] = maxf(0.0, gain)

	return result


## 後追門檻（名次 > 此值才啟用後追）。UI 自己不要寫死 50。
func get_rank_threshold() -> int:
	return _rank_threshold


## 後追上限係數（rank50 的幾成）。週預算需要同一個值。
func get_catchup_ratio() -> float:
	return _catchup_ratio


## 將餐廳結果套用到玩家基礎屬性（資料層便利函式）。
## 成就／系統發放的永久基礎屬性（例如見習鐵衛 max_hp +50）。
## 走同一套夾制，避免繞過上限。
func add_permanent_stats(gain: Dictionary) -> void:
	apply_cooking_gain(gain)


func apply_cooking_gain(gain: Dictionary) -> void:
	for raw_key: Variant in gain.keys():
		var stat_key := str(raw_key)
		if not base_stats.has(stat_key):
			continue
		var current := _read_number(base_stats, stat_key, 0.0)
		var added := maxf(0.0, _read_number(gain, raw_key, 0.0))
		base_stats[stat_key] = minf(current + added, _absolute_cap(stat_key))

	_dirty = true
	stats_changed.emit(base_stats.duplicate(true))
	combat_stats_changed.emit(get_player_combat_stats())


## 登記「首次製作」的餐廳，觸發美食圖鑑永久加成。
## 重複製作同一道不會重複給——圖鑑是一次性的。
func register_cooking_discovery(recipe_id: String) -> bool:
	if recipe_id.is_empty() or cooking_discovered.has(recipe_id):
		return false
	cooking_discovered[recipe_id] = true
	_dirty = true
	combat_stats_changed.emit(get_player_combat_stats())
	return true


func has_cooking_discovery(recipe_id: String) -> bool:
	return cooking_discovered.has(recipe_id)


## 取得某屬性在指定排名資料下的追趕上限（供 UI 顯示進度條）。
func get_catchup_cap(stat_key: String, rank50_stats: Dictionary) -> float:
	return _read_number(rank50_stats, stat_key, 0.0) * _catchup_ratio


func _absolute_cap(stat_key: String) -> float:
	if STAT_ABSOLUTE_CAP.has(stat_key):
		return float(STAT_ABSOLUTE_CAP[stat_key])
	return INF


func _remaining_absolute_room(stat_key: String, current: float) -> float:
	return maxf(0.0, _absolute_cap(stat_key) - current)


# ============================================================================
# 資源 / 外觀操作
# ============================================================================

## 漁港額外獎勵：稀有魚掉的跨系統素材與愛心幣，不受 producers 白名單限制。
const FISHING_BONUS_RESOURCES: Array[String] = [
	"heart_coins",
	"starlight_essence",
	"moon_gel",
	"starlight_roe",
	"abyss_essence",
	"deep_fish_oil",
	"golden_scale",
	"fish_king_scale",
]


## 帶產地檢查的加資源：系統呼叫這個，越界會被告知而不是默默寫進背包。
## source_id 對應 data/resource_rules.json 的 producers key。
func add_resource_from(source_id: String, resource_key: String, amount: int) -> void:
	var db := _resource_db()
	if db != null and not bool(db.call("can_produce", source_id, resource_key)):
		# 漁港的魚種獎勵（愛心幣／餐廳素材／突破精華）一律放行。
		if not (source_id == "fishing" and FISHING_BONUS_RESOURCES.has(resource_key)):
			push_warning("GameManager: %s 不該產出 %s，已忽略 %d。" % [source_id, resource_key, amount])
			return
	add_resource(resource_key, amount)


func add_resource(resource_key: String, amount: int) -> void:
	if not inventory.has(resource_key) and FISHING_BONUS_RESOURCES.has(resource_key):
		# 漁港專屬素材尚未登記在 resources.json，首次取得時直接開欄位。
		inventory[resource_key] = 0
	if not inventory.has(resource_key):
		# 舊存檔／舊資料可能還在用已廢除的 key（stage_drops）。
		# 先試著用遷移表換成新資源，不行才警告並丟棄。
		var db := _resource_db()
		if db != null and (db.get("legacy_map") as Dictionary).has(resource_key):
			var migrated: Dictionary = db.call("migrate_legacy", {resource_key: amount}) as Dictionary
			for key: Variant in migrated.keys():
				add_resource(str(key), int(migrated[key]))
			return
		push_warning("GameManager: 未知資源 key：%s" % resource_key)
		return

	inventory[resource_key] = maxi(0, int(inventory.get(resource_key, 0)) + amount)
	_dirty = true
	inventory_changed.emit(inventory.duplicate(true))


## 讀取背包某資源數量（不存在視為 0）。
func get_resource_count(resource_key: String) -> int:
	return maxi(0, int(inventory.get(resource_key, 0)))


func spend_resource(resource_key: String, amount: int) -> bool:
	if amount <= 0:
		return true

	# 測試模式：愛心幣只驗不扣，確保開墾／商店流程能一路點下去。
	if unlimited_hearts and resource_key == "heart_coins":
		inventory["heart_coins"] = HEART_COINS_TEST_CAP
		_dirty = true
		inventory_changed.emit(inventory.duplicate(true))
		return true

	# 測試模式（TASK 07-E）：任何資源只驗不扣，升級／商店可以連點。
	if test_unlimited_resources:
		inventory[resource_key] = maxi(int(inventory.get(resource_key, 0)), TEST_RESOURCE_CAP)
		_dirty = true
		inventory_changed.emit(inventory.duplicate(true))
		return true

	var current := int(inventory.get(resource_key, 0))
	if current < amount:
		return false

	inventory[resource_key] = current - amount
	_dirty = true
	inventory_changed.emit(inventory.duplicate(true))
	return true


func has_resources(costs: Dictionary) -> bool:
	for key: Variant in costs.keys():
		if unlimited_hearts and str(key) == "heart_coins":
			continue
		if test_unlimited_resources:
			continue
		if int(inventory.get(str(key), 0)) < int(_read_number(costs, key, 0.0)):
			return false
	return true


## 點愛心幣補滿（測試模式用；非測試模式回 false）。
func refill_heart_coins() -> bool:
	if test_unlimited_resources:
		_fill_test_resources()
		return true
	if not unlimited_hearts:
		return false
	inventory["heart_coins"] = HEART_COINS_TEST_CAP
	_dirty = true
	inventory_changed.emit(inventory.duplicate(true))
	return true


## 市集等級加成：每級 +5% 賣價（由 data/homestead.json 的 market.sell_bonus_per_level 決定）。
func get_sell_bonus() -> float:
	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead == null or not homestead.has_method("get_sell_bonus"):
		return 0.0
	return float(homestead.call("get_sell_bonus"))


func _sell_price_with_bonus(base_price: int) -> int:
	if base_price <= 0:
		return 0
	return maxi(1, int(round(float(base_price) * (1.0 + get_sell_bonus()))))


## 市集：把區塊產物換成金幣。金幣唯一來源是戰鬥或賣東西，
## 所以礦山／漁港／家園的溢出資源要有出口，不然玩家只能屯著。
## 回傳 {ok, sold:{key:amt}, gold, reason}。
func sell_resource(resource_key: String, amount: int) -> Dictionary:
	var db := _resource_db()
	if db == null:
		return {"ok": false, "reason": "資源表未就緒"}
	if amount <= 0:
		return {"ok": false, "reason": "數量必須大於 0"}
	var base_price := int(db.call("sell_price_of", resource_key))
	if base_price <= 0:
		return {"ok": false, "reason": "%s 不能賣" % str(db.call("name_of", resource_key))}
	var price := _sell_price_with_bonus(base_price)

	var have := int(inventory.get(resource_key, 0))
	var count := mini(amount, have)
	if count <= 0:
		return {"ok": false, "reason": "沒有可賣的數量"}

	inventory[resource_key] = have - count
	var gained_gold := price * count
	inventory["gold"] = int(inventory.get("gold", 0)) + gained_gold
	_dirty = true
	inventory_changed.emit(inventory.duplicate(true))
	return {"ok": true, "sold": {resource_key: count}, "gold": gained_gold}


## 賣掉背包裡所有可賣資源（市集「全部賣出」）。
## keep：要保留的 key → 數量（例如想留著做餐廳的肉）。
func sell_all_sellable(keep: Dictionary = {}) -> Dictionary:
	var db := _resource_db()
	if db == null:
		return {"ok": false, "reason": "資源表未就緒"}
	var amounts: Dictionary = {}
	for id: String in db.call("sellable_ids") as Array:
		var have := int(inventory.get(str(id), 0))
		var reserve := int(keep.get(str(id), 0))
		var count := maxi(0, have - reserve)
		if count > 0:
			amounts[str(id)] = count
	return sell_resources(amounts)


## 一次賣掉多種資源（市集「一鍵賣出」）。只賣有價且背包有量的。
func sell_resources(amounts: Dictionary) -> Dictionary:
	var sold: Dictionary = {}
	var total_gold := 0
	var db := _resource_db()
	if db == null:
		return {"ok": false, "reason": "資源表未就緒"}

	for key: Variant in amounts.keys():
		var id := str(key)
		var wanted := int(amounts[key])
		if wanted <= 0:
			continue
		var base_price := int(db.call("sell_price_of", id))
		if base_price <= 0:
			continue
		var price := _sell_price_with_bonus(base_price)
		var have := int(inventory.get(id, 0))
		var count := mini(wanted, have)
		if count <= 0:
			continue
		inventory[id] = have - count
		sold[id] = int(sold.get(id, 0)) + count
		total_gold += price * count

	if sold.is_empty():
		return {"ok": false, "reason": "沒有可賣的資源"}
	inventory["gold"] = int(inventory.get("gold", 0)) + total_gold
	_dirty = true
	inventory_changed.emit(inventory.duplicate(true))
	return {"ok": true, "sold": sold, "gold": total_gold}


## 解鎖外觀（頭飾／表情共用一份 unlocked 清單，以 id 區分命名空間）。
## 判斷造型是否可用。
## unlocked 清單只記錄「花資源解鎖」的項目；JSON 標記 unlocked_by_default
## 的造型（葉片帽、開心表情等）不會進清單，若只看清單會誤判成未解鎖。
func is_cosmetic_unlocked(slot: String, cosmetic_id: String) -> bool:
	if cosmetic_id.is_empty():
		return true

	var unlocked: Array = cosmetics.get("unlocked", [])
	if unlocked.has(cosmetic_id):
		return true

	var catalog: Dictionary = read_json_file(COSMETICS_DATA_PATH)
	var group_key := "headwear" if slot == "headwear_id" else "expression"
	var list: Variant = catalog.get(group_key, [])
	if typeof(list) != TYPE_ARRAY:
		return false

	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item
		if str(entry.get("id", "")) == cosmetic_id:
			return bool(entry.get("unlocked_by_default", false))

	return false


func unlock_cosmetic(cosmetic_id: String) -> bool:
	if cosmetic_id.is_empty():
		return false

	var unlocked: Array = cosmetics["unlocked"]
	if unlocked.has(cosmetic_id):
		return false

	unlocked.append(cosmetic_id)
	_dirty = true
	cosmetics_changed.emit(cosmetics.duplicate(true))
	return true


func equip_cosmetic(slot: String, cosmetic_id: String) -> bool:
	if slot != "headwear_id" and slot != "expression_id":
		push_warning("GameManager: 未知外觀欄位 %s" % slot)
		return false

	if not cosmetic_id.is_empty() and not is_cosmetic_unlocked(slot, cosmetic_id):
		return false

	cosmetics[slot] = cosmetic_id
	_dirty = true
	cosmetics_changed.emit(cosmetics.duplicate(true))
	return true


# ============================================================================
# 三槽位裝備（core / clothes / accessories）
# ============================================================================

## 把任意來源的裝備資料補齊成標準結構（缺欄位補預設值，多餘欄位丟棄）。
## 舊存檔沒有 equipment 欄位時，這裡就是「自動補齊預設值」的入口，
## 全部走預設值，因此既有進度（屬性、背包、外觀）完全不受影響。
func _normalize_equipment(raw: Variant) -> Dictionary:
	var src: Dictionary = {}
	if typeof(raw) == TYPE_DICTIONARY:
		src = raw

	var out: Dictionary = {}
	for slot: String in EQUIPMENT_SLOTS:
		var slot_default: Dictionary = DEFAULT_EQUIPMENT[slot]
		var incoming: Dictionary = {}
		var incoming_value: Variant = src.get(slot, null)
		if typeof(incoming_value) == TYPE_DICTIONARY:
			incoming = incoming_value

		var entry: Dictionary = slot_default.duplicate(true)
		entry["id"] = _read_string(incoming, "id", "")
		entry["star"] = clampi(int(_read_number(incoming, "star", 1.0)), 1, EQUIPMENT_MAX_STAR)
		entry["stat_bonus"] = _read_dict(incoming, "stat_bonus")

		if slot == "core":
			entry["active_skill_id"] = _read_string(incoming, "active_skill_id", "")
			entry["body_appearance_id"] = _read_string(incoming, "body_appearance_id", "")
		elif slot == "clothes":
			entry["outfit_id"] = _read_string(incoming, "outfit_id", "")
			entry["passive_skill_id"] = _read_string(incoming, "passive_skill_id", "")
			# 被動技依星級階梯進化：每個星級對應一個技能 id，只取一個。
			var ladder: Dictionary = {}
			var ladder_value: Variant = incoming.get("passive_by_star", null)
			if typeof(ladder_value) == TYPE_DICTIONARY:
				ladder = (ladder_value as Dictionary).duplicate(true)
			entry["passive_by_star"] = ladder
			var ladder_id := _read_string(ladder, str(entry["star"]), "")
			if not ladder_id.is_empty():
				entry["passive_skill_id"] = ladder_id
		elif slot == "accessories":
			entry["head_decoration_id"] = _read_string(incoming, "head_decoration_id", "")
			entry["side_decoration_id"] = _read_string(incoming, "side_decoration_id", "")

		out[slot] = entry

	var unlocked_out: Array = []
	var unlocked_value: Variant = src.get("unlocked", [])
	if typeof(unlocked_value) == TYPE_ARRAY:
		for item: Variant in (unlocked_value as Array):
			if item == null:
				continue
			var item_id := str(item)
			if not item_id.is_empty() and not unlocked_out.has(item_id):
				unlocked_out.append(item_id)
	out["unlocked"] = unlocked_out

	# 圖鑑永久加成：只保留已知屬性鍵，避免舊資料塞進亂七八糟的 key。
	var codex_out: Dictionary = {}
	var codex_in: Dictionary = _read_dict(src, "codex_bonus")
	for stat_key: String in codex_in.keys():
		var value := _read_number(codex_in, stat_key, 0.0)
		if value != 0.0:
			codex_out[stat_key] = value
	out["codex_bonus"] = codex_out

	return out


func get_equipment() -> Dictionary:
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)
	return equipment.duplicate(true)


## 穿戴／卸下單一槽位。傳空的 item_id 代表卸下該槽位。
## 這裡只決定「主動技／單一被動技／外觀」，數值加成永遠由
## 圖鑑永久加成與 stat_bonus 走 get_player_combat_stats()。
func equip_item(slot: String, item_id: String, star: int = 1, extra: Dictionary = {}) -> bool:
	if not EQUIPMENT_SLOTS.has(slot):
		push_warning("GameManager: 未知裝備槽位 %s" % slot)
		return false

	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)

	var entry: Dictionary = (equipment[slot] as Dictionary).duplicate(true)
	entry["id"] = item_id
	entry["star"] = clampi(star, 1, EQUIPMENT_MAX_STAR)

	if slot == "core":
		entry["active_skill_id"] = _read_string(extra, "active_skill_id", "")
		entry["body_appearance_id"] = _read_string(extra, "body_appearance_id", "")
	elif slot == "clothes":
		entry["outfit_id"] = _read_string(extra, "outfit_id", "")
		var ladder: Dictionary = _read_dict(extra, "passive_by_star")
		entry["passive_by_star"] = ladder
		var ladder_id := _read_string(ladder, str(entry["star"]), "")
		entry["passive_skill_id"] = ladder_id if not ladder_id.is_empty() else _read_string(extra, "passive_skill_id", "")
	elif slot == "accessories":
		entry["head_decoration_id"] = _read_string(extra, "head_decoration_id", "")
		entry["side_decoration_id"] = _read_string(extra, "side_decoration_id", "")

	entry["stat_bonus"] = _read_dict(extra, "stat_bonus")
	equipment[slot] = entry
	_dirty = true
	equipment_changed.emit(equipment.duplicate(true))
	combat_stats_changed.emit(get_player_combat_stats())
	return true


## 圖鑑永久加成寫入接口（由解鎖流程呼叫；無需穿戴即生效）。
func set_codex_permanent_bonus(bonus: Dictionary) -> void:
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)
	var merged: Dictionary = _read_dict(equipment, "codex_bonus")
	for stat_key: String in bonus.keys():
		merged[stat_key] = _read_number(bonus, stat_key, 0.0)
	equipment["codex_bonus"] = merged
	_dirty = true
	equipment_changed.emit(equipment.duplicate(true))
	combat_stats_changed.emit(get_player_combat_stats())


func get_codex_permanent_bonus() -> Dictionary:
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)
	return _read_dict(equipment, "codex_bonus").duplicate(true)


## 目前生效的主動技（僅由 core 決定）。
func get_equipped_active_skill() -> String:
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)
	return _read_string(equipment["core"], "active_skill_id", "")


## 目前生效的唯一被動技（僅由 clothes 決定，依星級階梯）。
func get_equipped_passive_skill() -> String:
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)
	var clothes: Dictionary = equipment["clothes"]
	var ladder_id := _read_string(_read_dict(clothes, "passive_by_star"), str(int(_read_number(clothes, "star", 1.0))), "")
	if not ladder_id.is_empty():
		return ladder_id
	return _read_string(clothes, "passive_skill_id", "")


## 角色外觀：內在身體（core）＋外在造型（clothes）＋頭／側邊裝飾（accessories）。
func get_equipped_appearance() -> Dictionary:
	if equipment.is_empty():
		equipment = _normalize_equipment(DEFAULT_EQUIPMENT)
	var core: Dictionary = equipment["core"]
	var clothes: Dictionary = equipment["clothes"]
	var acc: Dictionary = equipment["accessories"]
	return {
		"body": _read_string(core, "body_appearance_id", ""),
		"outfit": _read_string(clothes, "outfit_id", ""),
		"head_decoration": _read_string(acc, "head_decoration_id", ""),
		"side_decoration": _read_string(acc, "side_decoration_id", ""),
	}


# ============================================================================
# 存檔 / 讀檔
# ============================================================================

func save_game() -> bool:
	var now := _now()
	time_high_water = maxf(time_high_water, now)
	_sync_save_paths()

	# 讓子系統先把最新狀態推進 _save_sections。
	game_saving.emit()

	var payload := _build_save_data(now)
	var xor_key := SAVE_XOR_KEY.to_utf8_buffer()
	var encoded := Marshalls.raw_to_base64(_xor_bytes(JSON.stringify(payload).to_utf8_buffer(), xor_key))

	# 校驗碼計算在「實際寫出的 Base64 字串」上，避免浮點序列化差異造成誤判。
	var checksum := (SAVE_XOR_KEY + encoded).sha256_text()
	var file_text := "%s:%s:%s" % [SAVE_MAGIC, checksum, encoded]

	if not _write_atomic(file_text):
		push_error("GameManager: 存檔寫入失敗")
		return false

	last_logout_timestamp = now
	_dirty = false
	return true


func load_game() -> bool:
	_sync_save_paths()
	if _load_from_path(_save_path):
		game_loaded.emit()
		return true

	if FileAccess.file_exists(_save_backup_path):
		push_warning("GameManager: 主要存檔不可用，改用備援存檔。")
		if _load_from_path(_save_backup_path):
			game_loaded.emit()
			return true

	return false


## 測試模式下把存檔路徑指向獨立檔（TASK 07-E）。
## 不用 dev_reload_config 也安全：旗標為 false 時永遠是正式路徑。
func _sync_save_paths() -> void:
	if test_unlimited_resources:
		_save_path = TEST_SAVE_PATH
		_save_backup_path = TEST_SAVE_BACKUP_PATH
		_save_tmp_path = TEST_SAVE_TMP_PATH
	else:
		_save_path = SAVE_PATH
		_save_backup_path = SAVE_BACKUP_PATH
		_save_tmp_path = SAVE_TMP_PATH


# --- 子系統存檔區塊 API ------------------------------------------------

## 標記資料已變更，交由自動存檔寫入。
func mark_dirty() -> void:
	_dirty = true


## 資料是否已就緒（Autoload 初始化完成）。子系統用它判斷何時還原存檔區塊。
func is_game_ready() -> bool:
	return _initialized

## 子系統寫入自己的存檔區塊（會複製一份，避免外部改到內部狀態）。
func set_save_section(section_id: String, data: Dictionary) -> void:
	if section_id.is_empty():
		push_warning("GameManager: 存檔區塊 id 不可為空。")
		return

	_save_sections[section_id] = data.duplicate(true)
	_dirty = true


## 子系統讀取自己的存檔區塊；不存在時回傳空字典。
func get_save_section(section_id: String) -> Dictionary:
	var value: Variant = _save_sections.get(section_id, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return (value as Dictionary).duplicate(true)


func has_save_section(section_id: String) -> bool:
	return _save_sections.has(section_id)


func _load_from_path(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("GameManager: 無法讀取存檔 %s（錯誤碼 %d）" % [path, FileAccess.get_open_error()])
		return false

	var raw_text := file.get_as_text().strip_edges()
	file.close()

	if raw_text.is_empty():
		return false

	var encoded := raw_text
	var legacy := true

	# 新版格式：SID1:<checksum>:<base64>
	var parts := raw_text.split(":", true, 2)
	if parts.size() == 3 and parts[0] == SAVE_MAGIC:
		legacy = false
		encoded = parts[2]
		save_integrity_ok = (SAVE_XOR_KEY + encoded).sha256_text() == parts[1]
		if not save_integrity_ok:
			push_warning("GameManager: 存檔校驗碼不符（%s），改以備援為優先。" % path)
			# 校驗失敗時，主檔不直接採用，讓 load_game() 有機會退回 .bak。
			return false
	else:
		# 舊版（v1）純 Base64，無校驗碼；可讀取，但標記為 legacy。
		save_integrity_ok = true
		save_is_legacy = true

	var raw := Marshalls.base64_to_raw(encoded)
	if raw.is_empty():
		push_error("GameManager: 存檔 Base64 解碼失敗（%s）" % path)
		return false

	var json_text := _xor_bytes(raw, SAVE_XOR_KEY.to_utf8_buffer()).get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(json_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GameManager: 存檔 JSON 解析失敗（%s）" % path)
		return false

	var data: Dictionary = parsed
	if not data.has("base_stats"):
		push_error("GameManager: 存檔缺少 base_stats（%s）" % path)
		return false

	_apply_save_data(_migrate(data, 1 if legacy else 0))
	return true


func _build_save_data(save_time: float) -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"saved_at": save_time,
		"last_save_unix_time": save_time,
		"time_high_water": maxf(time_high_water, save_time),
		"last_logout_timestamp": save_time,
		"base_stats": base_stats.duplicate(true),
		"inventory": inventory.duplicate(true),
		"cosmetics": cosmetics.duplicate(true),
		"equipment": (get_equipment() as Dictionary).duplicate(true),
		"cooking_discovered": cooking_discovered.keys(),
		"sections": _save_sections.duplicate(true),
	}


func _apply_save_data(data: Dictionary) -> void:
	# 記錄「上次存檔當下」的 Unix 時間，離線秒數以此為基準。
	# 舊存檔沒有這欄位時退回 last_logout_timestamp / saved_at。
	last_save_unix_time = maxf(
		0.0,
		_read_number(
			data,
			"last_save_unix_time",
			maxf(_read_number(data, "last_logout_timestamp", 0.0), _read_number(data, "saved_at", 0.0))
		)
	)

	var stats_data: Variant = data.get("base_stats", {})
	if typeof(stats_data) == TYPE_DICTIONARY:
		var stats_dict: Dictionary = stats_data
		for key: String in base_stats.keys():
			var value := _read_number(stats_dict, key, float(base_stats[key]))
			base_stats[key] = clampf(value, 0.0, _absolute_cap(key))

	var inventory_data: Variant = data.get("inventory", {})
	if typeof(inventory_data) == TYPE_DICTIONARY:
		var inventory_dict: Dictionary = inventory_data
		# 舊存檔遷移（例如 stage_drops → meat）在這裡做，
		# 之後才逐 key 套用，才不會讓已廢除的 key 留在背包裡。
		var db := _resource_db()
		if db != null and db.has_method("migrate_legacy"):
			inventory_dict = db.call("migrate_legacy", inventory_dict) as Dictionary
		for key: String in inventory.keys():
			inventory[key] = maxi(0, int(_read_number(inventory_dict, key, float(inventory[key]))))

	# 測試模式：讀檔不能把愛心幣蓋回舊值（否則開墾又會點不動）。
	if unlimited_hearts:
		inventory["heart_coins"] = HEART_COINS_TEST_CAP
	# 測試資源（TASK 07-E）：讀檔後同樣補滿，避免重開後又要重按。
	if test_unlimited_resources:
		_fill_test_resources()

	var cosmetics_data: Variant = data.get("cosmetics", {})
	if typeof(cosmetics_data) == TYPE_DICTIONARY:
		var cosmetics_dict: Dictionary = cosmetics_data
		cosmetics["headwear_id"] = _read_string(cosmetics_dict, "headwear_id", "")
		cosmetics["expression_id"] = _read_string(cosmetics_dict, "expression_id", "")

		var unlocked_value: Variant = cosmetics_dict.get("unlocked", [])
		if typeof(unlocked_value) == TYPE_ARRAY:
			var unlocked_list: Array = []
			for item: Variant in unlocked_value:
				if item == null:
					continue
				var item_id := str(item)
				if not item_id.is_empty() and not unlocked_list.has(item_id):
					unlocked_list.append(item_id)
			cosmetics["unlocked"] = unlocked_list

	# 裝備：舊存檔沒有這個欄位時，_normalize_equipment 會補齊預設值，
	# 既有進度（屬性／背包／外觀）不受影響，也不會寫回空值把舊資料蓋掉。
	equipment = _normalize_equipment(data.get("equipment", DEFAULT_EQUIPMENT))

	time_high_water = maxf(0.0, _read_number(data, "time_high_water", 0.0))
	last_logout_timestamp = _read_number(data, "last_logout_timestamp", _now())
	if last_logout_timestamp <= 0.0:
		last_logout_timestamp = _now()

	# 舊存檔沒有高水位線時，用 last_logout 補上。
	time_high_water = maxf(time_high_water, last_logout_timestamp)

	cooking_discovered.clear()
	var discovered_value: Variant = data.get("cooking_discovered", [])
	if typeof(discovered_value) == TYPE_ARRAY:
		for item: Variant in (discovered_value as Array):
			var dish_id := str(item)
			if not dish_id.is_empty():
				cooking_discovered[dish_id] = true

	# 還原子系統區塊；舊存檔沒有此欄位時保持空字典。
	var sections_data: Variant = data.get("sections", {})
	if typeof(sections_data) == TYPE_DICTIONARY:
		_save_sections = (sections_data as Dictionary).duplicate(true)
	else:
		_save_sections = {}


## 版本升級入口：舊存檔欄位在未來版本可在這裡補齊。
func _migrate(data: Dictionary, from_version: int) -> Dictionary:
	var migrated := data.duplicate(true)
	var version := int(_read_number(data, "version", float(from_version)))

	if version > SAVE_VERSION:
		push_warning("GameManager: 存檔版本較新（%d > %d），以相容模式載入。" % [version, SAVE_VERSION])

	if version < 2:
		# v1 → v2：補上時間高水位線，並確保 cosmetics 結構完整。
		migrated["time_high_water"] = maxf(
			_read_number(migrated, "time_high_water", 0.0),
			_read_number(migrated, "last_logout_timestamp", _now())
		)
		if typeof(migrated.get("cosmetics", null)) != TYPE_DICTIONARY:
			migrated["cosmetics"] = DEFAULT_COSMETICS.duplicate(true)

	# v2 → v3：新增子系統存檔區塊。
	if version < 3:
		if typeof(migrated.get("sections", null)) != TYPE_DICTIONARY:
			migrated["sections"] = {}

	# v3 → v4：新增三槽位裝備（core / clothes / accessories）與圖鑑永久加成。
	# 舊存檔沒有 equipment 欄位時補上完整預設結構，不更動任何既有進度。
	if version < 4:
		migrated["equipment"] = _normalize_equipment(migrated.get("equipment", DEFAULT_EQUIPMENT))

	migrated["version"] = mini(version, SAVE_VERSION)
	return migrated


## 測試用：刪除所有存檔。
func delete_save() -> void:
	for path: String in [SAVE_PATH, SAVE_BACKUP_PATH, SAVE_TMP_PATH,
			TEST_SAVE_PATH, TEST_SAVE_BACKUP_PATH, TEST_SAVE_TMP_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


# ============================================================================
# 內部工具
# ============================================================================

func _write_atomic(text: String) -> bool:
	var file := FileAccess.open(_save_tmp_path, FileAccess.WRITE)
	if file == null:
		push_error("GameManager: 無法建立暫存檔（錯誤碼 %d）" % FileAccess.get_open_error())
		return false

	file.store_string(text)
	file.flush()
	var write_error := file.get_error()
	file.close()

	if write_error != OK:
		push_error("GameManager: 暫存檔寫入失敗（錯誤碼 %d）" % write_error)
		DirAccess.remove_absolute(_save_tmp_path)
		return false

	# 先將舊檔轉為備援，再把 tmp 換成正式檔。
	if FileAccess.file_exists(_save_path):
		if FileAccess.file_exists(_save_backup_path):
			# Web（Emscripten IndexedDB）下直接覆蓋 rename 可能失敗，
			# 先確實刪掉目標再改名。
			var backup_err := DirAccess.remove_absolute(_save_backup_path)
			if backup_err != OK and FileAccess.file_exists(_save_backup_path):
				push_warning("GameManager: 無法移除舊備援檔（錯誤碼 %d）。" % backup_err)
		if DirAccess.rename_absolute(_save_path, _save_backup_path) != OK:
			# rename 失敗時退回「複製內容」：至少保住一份可用備援。
			if not _copy_file(_save_path, _save_backup_path):
				push_warning("GameManager: 備援存檔更新失敗，繼續嘗試寫入主檔。")

	# 主檔若還在（備援流程失敗），先移除才能 rename，否則 WASM 會擋。
	if FileAccess.file_exists(_save_path):
		DirAccess.remove_absolute(_save_path)

	if DirAccess.rename_absolute(_save_tmp_path, _save_path) != OK:
		# rename 失敗（例如跨檔案系統）：退回直接寫入。
		var fallback := FileAccess.open(_save_path, FileAccess.WRITE)
		if fallback == null:
			push_error("GameManager: 無法寫入主存檔（錯誤碼 %d）" % FileAccess.get_open_error())
			DirAccess.remove_absolute(_save_tmp_path)
			return false
		fallback.store_string(text)
		fallback.flush()
		var fallback_error := fallback.get_error()
		fallback.close()
		DirAccess.remove_absolute(_save_tmp_path)
		return fallback_error == OK

	return true


## 以「讀出→寫入」複製檔案；WASM 不支援真正的檔案複製 API 時仍可用。
func _copy_file(from_path: String, to_path: String) -> bool:
	var source := FileAccess.open(from_path, FileAccess.READ)
	if source == null:
		return false
	var bytes := source.get_buffer(source.get_length())
	source.close()

	var target := FileAccess.open(to_path, FileAccess.WRITE)
	if target == null:
		return false
	target.store_buffer(bytes)
	target.flush()
	var err := target.get_error()
	target.close()
	return err == OK


func _now() -> float:
	return now_unix()


func _xor_bytes(data: PackedByteArray, key: PackedByteArray) -> PackedByteArray:
	if key.is_empty():
		return data.duplicate()

	var output := PackedByteArray()
	output.resize(data.size())
	var key_length := key.size()
	for i in range(data.size()):
		output[i] = data[i] ^ key[i % key_length]
	return output


func _read_number(source: Dictionary, key: Variant, fallback: float) -> float:
	if not source.has(key):
		return fallback

	var value: Variant = source[key]
	if value == null:
		return fallback

	var value_type := typeof(value)
	if value_type != TYPE_FLOAT and value_type != TYPE_INT:
		return fallback

	var number := float(value)
	# 阻擋 NaN / INF 汙染數值（is_nan / is_inf 相容 Godot 4.0+）。
	if is_nan(number) or is_inf(number):
		return fallback
	return number


func _read_string(source: Dictionary, key: String, fallback: String = "") -> String:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	if value == null:
		return fallback
	return str(value)
