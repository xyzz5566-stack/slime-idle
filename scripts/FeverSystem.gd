extends Node

## ============================================================================
## FeverSystem.gd — 生活系統的「黃金時間（Fever Mode）」
##
## 為什麼要這個：礦山／漁港／農場／餐廳都是「一直點」的玩法，但點久了只剩
## 數字在動。黃金時間給玩家一個短期的爆量窗口：平常累積能量，滿了就開 45 秒
## 加速，讓「現在多點幾下」有明確回報。
##
## 設計重點：
##   1. 每個玩法各自一條能量條（互不影響），累計次數由各系統主動 add_charge。
##   2. 觸發後 45 秒效果，結束後冷卻 5 分鐘才能再集氣。
##   3. 冷卻與剩餘秒數都用 GameManager.now_unix()，離線回來不會卡在「永遠狂熱」。
##   4. 數值全部在 data/fever.json，這裡不寫死。
##
## 其他系統只需三件事：
##   add_charge(domain)            —— 主動操作時累計
##   is_active(domain)             —— 判斷要不要套加成
##   on_trigger 由本檔自己發訊號，各系統接起來做「觸發瞬間」的效果
## ============================================================================

signal fever_charged(domain: String, charge: int, threshold: int)
signal fever_triggered(domain: String, duration: float)
signal fever_ended(domain: String)

const CONFIG_PATH: String = "res://data/fever.json"
const SAVE_SECTION_ID: String = "fever"

## domain -> {charge, threshold, duration, cooldown}
var domains: Dictionary = {}
## domain -> 目前已累計次數
var charges: Dictionary = {}
## domain -> 狂熱結束時間（unix）
var active_until: Dictionary = {}
## domain -> 冷卻結束時間（unix）
var cooldown_until: Dictionary = {}

var _gm: Node = null
var _loaded: bool = false
var _was_active: Dictionary = {}


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	if _gm != null:
		if _gm.has_signal("game_saved"):
			_gm.connect("game_saved", _on_game_saving)
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _restore_from_save)
	_restore_from_save()
	_loaded = true


func _load_config() -> void:
	domains.clear()
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		push_warning("FeverSystem: 找不到 %s，使用內建預設。" % CONFIG_PATH)
		domains = _fallback_domains()
	else:
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		var cfg: Dictionary = parsed as Dictionary if typeof(parsed) == TYPE_DICTIONARY else {}
		var list: Variant = cfg.get("domains", [])
		if typeof(list) == TYPE_ARRAY:
			for raw: Variant in (list as Array):
				if typeof(raw) != TYPE_DICTIONARY:
					continue
				var entry: Dictionary = raw
				var id := str(entry.get("id", ""))
				if id.is_empty():
					continue
				domains[id] = {
					"id": id,
					"name": str(entry.get("name", id)),
					"threshold": maxi(1, int(entry.get("threshold", 10))),
					"duration": maxf(1.0, float(entry.get("duration", 45.0))),
					"cooldown": maxf(0.0, float(entry.get("cooldown", 300.0))),
					"color": str(entry.get("color", "#ffd166")),
					"effect": str(entry.get("effect", "")),
				}
		if domains.is_empty():
			domains = _fallback_domains()

	for id: String in domains.keys():
		charges[id] = int(charges.get(id, 0))
		active_until[id] = float(active_until.get(id, 0.0))
		cooldown_until[id] = float(cooldown_until.get(id, 0.0))
		_was_active[id] = false


func _fallback_domains() -> Dictionary:
	return {
		"mining": {"id": "mining", "name": "礦山", "threshold": 15,
			"duration": 45.0, "cooldown": 300.0, "color": "#ffd166"},
		"fishing": {"id": "fishing", "name": "漁港", "threshold": 12,
			"duration": 45.0, "cooldown": 300.0, "color": "#6ee7b7"},
		"homestead": {"id": "homestead", "name": "農場", "threshold": 18,
			"duration": 45.0, "cooldown": 300.0, "color": "#a7d489"},
		"cooking": {"id": "cooking", "name": "餐廳", "threshold": 10,
			"duration": 45.0, "cooldown": 300.0, "color": "#ffb4a2"},
	}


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
		"charges": charges.duplicate(),
		"active_until": active_until.duplicate(),
		"cooldown_until": cooldown_until.duplicate(),
	})


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary
	if section.is_empty():
		return
	for id: String in domains.keys():
		charges[id] = int((section.get("charges", {}) as Dictionary).get(id, 0))
		active_until[id] = float((section.get("active_until", {}) as Dictionary).get(id, 0.0))
		cooldown_until[id] = float((section.get("cooldown_until", {}) as Dictionary).get(id, 0.0))
	# 離線期間不可能還在狂熱（45 秒）：時間過了就直接清掉，不補發。
	var now := _now()
	for id: String in active_until.keys():
		if float(active_until[id]) <= now:
			active_until[id] = 0.0


# ============================================================================
# 查詢
# ============================================================================

func has_domain(domain: String) -> bool:
	return domains.has(domain)


func threshold_of(domain: String) -> int:
	return int((domains.get(domain, {}) as Dictionary).get("threshold", 1))


func charge_of(domain: String) -> int:
	return int(charges.get(domain, 0))


## 0..1 的進度（UI 畫能量條用）。
func progress_of(domain: String) -> float:
	var need := threshold_of(domain)
	if need <= 0:
		return 1.0
	if is_active(domain):
		return 1.0
	return clampf(float(charge_of(domain)) / float(need), 0.0, 1.0)


func is_active(domain: String) -> bool:
	return float(active_until.get(domain, 0.0)) > _now()


func seconds_left(domain: String) -> float:
	return maxf(0.0, float(active_until.get(domain, 0.0)) - _now())


func cooldown_left(domain: String) -> float:
	return maxf(0.0, float(cooldown_until.get(domain, 0.0)) - _now())


## 能不能累計（冷卻中不能）
func can_charge(domain: String) -> bool:
	if not domains.has(domain):
		return false
	if is_active(domain):
		return false
	return cooldown_left(domain) <= 0.0


# ============================================================================
# 累計與觸發
# ============================================================================

## 主動操作時呼叫。n 可一次加多（例如一次收成 3 格）。
## 回傳 {ok, triggered, charge, threshold}。
func add_charge(domain: String, n: int = 1) -> Dictionary:
	if not domains.has(domain):
		return {"ok": false, "triggered": false}
	# 狂熱中／冷卻中不累計，但依然回報狀態（UI 顯示用）。
	if not can_charge(domain):
		return {"ok": true, "triggered": false,
			"charge": charge_of(domain), "threshold": threshold_of(domain)}

	var need := threshold_of(domain)
	var next := mini(need, charge_of(domain) + maxi(1, n))
	charges[domain] = next
	fever_charged.emit(domain, next, need)

	if next >= need:
		trigger(domain)
		return {"ok": true, "triggered": true, "charge": next, "threshold": need}
	return {"ok": true, "triggered": false, "charge": next, "threshold": need}


## 直接開啟狂熱（能量滿或外部強制）。
func trigger(domain: String) -> void:
	if not domains.has(domain):
		return
	var cfg: Dictionary = domains[domain] as Dictionary
	var now := _now()
	charges[domain] = 0
	active_until[domain] = now + float(cfg.get("duration", 45.0))
	cooldown_until[domain] = now + float(cfg.get("cooldown", 300.0))
	_was_active[domain] = true
	if _gm != null:
		_gm.call("mark_dirty")
	fever_triggered.emit(domain, float(cfg.get("duration", 45.0)))


## 外部玩法自行控管的短期窗口（漁港連擊黃金時間用）：
## 不佔用能量、不受冷卻限制、可重複刷新；時間到由 _process 發 fever_ended。
## 這樣 spawn／稀有度等既有「is_active(domain)」判斷照樣生效，不必另開一套計時。
func open_window(domain: String, seconds: float) -> void:
	if not domains.has(domain):
		return
	active_until[domain] = _now() + maxf(0.5, seconds)
	_was_active[domain] = true


## 重設剩餘時間（不累加秒數）。回傳是否本來就在窗口中。
func refresh_window(domain: String, seconds: float) -> bool:
	if not domains.has(domain):
		return false
	var was := is_active(domain)
	active_until[domain] = _now() + maxf(0.5, seconds)
	_was_active[domain] = true
	return was


## 立即關閉窗口（不進冷卻）。fever_ended 由 _process 下一次檢查時發。
func close_window(domain: String) -> void:
	if not domains.has(domain):
		return
	active_until[domain] = 0.0


## 每幀檢查是否結束（結束時發一次訊號，讓 UI 收掉提示）。
func _process(_delta: float) -> void:
	var now := _now()
	for id: String in active_until.keys():
		var was := bool(_was_active.get(id, false))
		var active := float(active_until[id]) > now
		if was and not active:
			_was_active[id] = false
			fever_ended.emit(id)
		elif active:
			_was_active[id] = true


## 剩餘時間文字（UI 用）。
func status_text(domain: String) -> String:
	if is_active(domain):
		return "黃金時間 %s" % UIStyleName.clock(seconds_left(domain))
	var cd := cooldown_left(domain)
	if cd > 0.0:
		return "冷卻 %s" % UIStyleName.clock(cd)
	return "%d / %d" % [charge_of(domain), threshold_of(domain)]


## 為了不讓本檔依賴 UIStyle（測試專案可能沒有 UI），用一個小墊片。
class UIStyleName:
	static func clock(seconds: float) -> String:
		var total := int(maxf(0.0, seconds))
		if total >= 3600:
			return "%02d:%02d:%02d" % [total / 3600, (total % 3600) / 60, total % 60]
		return "%02d:%02d" % [total / 60, total % 60]
