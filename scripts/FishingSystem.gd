extends Node

## ============================================================================
## FishingSystem.gd — 無限池塘（資料層，v2）
##
## v2 玩法（owner 定案）：
##   - 沒有「一局 45 秒」，進去就是一座一直在游魚的池塘
##   - 魚叉 20 支 / 1.5 小時、魚網 8 張 / 8 小時各自回滿 → 這是唯一的節流
##   - 魚叉從槍口飛出去，碰到第一隻魚結算
##   - 撒網也是飛出去，碰到第一隻魚就以牠為圓心張網，半徑內全抓
##   - 離槍口越遠 → 稀有度權重越高（近距離仍有極低機率出大物）
##   - 體型 × 速度 四組合決定分數倍率
##   - 魚槍／魚網升級只改「子彈大小」（命中半徑／張網半徑）
##
## 不含 UI。魚種與數值全部來自 res://data/fishing.json。
## ============================================================================

signal fish_spawned(fish: Dictionary)
## 抓到魚：fish 內含 popup_pos（死亡點）與 popup_score，UI 用來飄分數。
signal fish_shot(fish: Dictionary, gained: Dictionary)
signal spears_changed(current: int, maximum: int)
signal nets_changed(current: int, maximum: int)
signal score_changed(score: int)
signal species_discovered(fish_id: String, name: String, rarity: String)
signal spear_changed(level: int, radius: float, speed: float)
signal net_changed(level: int, radius: float)
signal auto_progress_changed(pending: Dictionary, rate_per_hour: Dictionary)
signal item_changed(item_id: String, owned: int)
signal total_changed(total_fish: int, total_score: int)
## 撒網結算：UI 用 center/radius 畫網花、用 caught/score 顯示「撈到 N 條 +X」。
signal net_resolved(center: Vector2, radius: float, caught: int, score: int)
## 魚王現身／釣獲（UI 顯示潮汐狀態與三層獎勵用）。
signal fish_king_spot(fish: Dictionary)
signal fish_king_caught(report: Dictionary, gained: Dictionary)
## 「魚王的憐憫」保底條變動（目前值, 滿條值）。
signal king_mercy_changed(pity: int, cap: int)
## 連擊（TASK 03-A）：每次有效操作結算後發一次。
## 連擊變化（TASK 04-A 起多帶命中位置，UI 直接打在魚身上；失敗時 pos 為 Zero）。
signal combo_changed(combo: int, failures: int, pos: Vector2)
## 連擊達成 golden_at 時發一次（TASK 03-A 預留；實際啟動請看 golden_started）。
signal golden_ready(combo: int)
## 黃金時間事件入口（TASK 03-B）：視覺／音效之後接這三個訊號。
signal golden_started(combo: int, seconds: float)
signal golden_refreshed(seconds_left: float)
signal golden_ended(max_combo: int)
## 保底觸發的短過場：UI 在水域播 1.2 秒金色水波／暗角＋橫幅。
signal king_mercy_cutscene

const CONFIG_PATH: String = "res://data/fishing.json"
const SAVE_SECTION_ID: String = "fishing"

# --- 池塘 -------------------------------------------------------------------
var max_alive: int = 9
var spawn_interval: float = 0.65

# --- 次數池（唯一節流）------------------------------------------------------
var spear_max: int = 20
var net_max: int = 8
## 每升 1 級增加的上限（Lv1 就是 spear_max / net_max 本身）。
## 只加上限、不改回充速率：每支／每張的回復間隔維持改動前的水準。
var spear_max_per_level: int = 2
var net_max_per_level: int = 1
var spear_refill_hours: float = 1.6666666666666667
var net_refill_hours: float = 4.0

var spear_count: float = 20.0
var net_count: float = 8.0

## 射擊冷卻（秒）：0.25 秒內只能射一發。
## 為什麼要加：手機上拇指連點很容易在兩秒內把 20 支全噴光，
## 玩家其實不是想空射，只是手指抖了一下。冷卻讓一發有一個明確的節奏，
## 也讓「瞄準」重新變得有意義（沒有冷卻時根本不需要瞄）。
const FIRE_COOLDOWN: float = 0.25
var _last_shot_at: float = -999.0

## 魚叉補充：每日金幣限購 5 次，之後愛心幣接續（價格見 RefillShop）。
## 每次固定補 10 支。
var refill_bought_today: int = 0
var refill_day_id: String = ""
## 漁網補充的每日計數（金幣 3 次後改愛心幣）。與魚叉分開算。
var net_refill_bought: int = 0
## 每次漁網補充張數（data 可調，預設 6＝原 4 張 +50%）。
var net_refill_amount: int = 6
const REFILL_AMOUNT: int = 10

## 捕魚場底部無魚操作區（TASK 07-B）：佔場地高度 15%，留給發射台與工具列。
## 用比例而不是固定像素：場地高度隨版面變動，邊界要跟著走。
const FISH_BOTTOM_RATIO: float = 0.15

# --- 特殊魚（閃光／幽靈魚）--------------------------------------------------
# 行為差異：游得快、會週期性半透明隱身、不會游出畫面消失（要打到才會走）。
var special_chance: float = 0.07
var special_cooldown: float = 40.0
var special_speed_mult: float = 1.8
var special_ghost_period: float = 4.2
var special_ghost_on_ratio: float = 0.45
var special_heart_min: int = 3
var special_heart_max: int = 8
var special_score_bonus: float = 2.0
var special_names: Array[String] = ["閃光鱘", "幽靈鰩"]
var _special_timer: float = 0.0

# --- 幸運魚（黃金錦鯉／深海巨魷）-------------------------------------------
# 低機率魚種，抓到額外給高階餐廳素材或 1~2 愛心幣，並補魚叉。
var lucky_ids: Array[String] = ["golden_koi", "giant_squid"]
var lucky_heart_min: int = 1
var lucky_heart_max: int = 2
var lucky_materials: Array[Dictionary] = []
var lucky_spear_bonus: int = 3

# --- 魚王（最終階級，雙軌出現）----------------------------------------------
# 軌一：平時只有「最遠距離」的出生點有極低機率，且受冷卻與每日上限約束。
# 軌二：週期性「魚王潮」期間放寬距離並把出現權重乘以 tide_weight_mult。
var king_id: String = "leviathan_king"
var king_ambient_chance: float = 0.012
var king_ambient_min_distance: float = 0.82
var king_cooldown_seconds: float = 0.0
var king_daily_cap: int = 3
var king_tide_windows: Array = []
var king_tide_tz: float = 8.0
var king_tide_weight_mult: float = 6.0
var king_first_permanent: Dictionary = {}
var king_first_badge: Dictionary = {}
var king_heart_min: int = 15
var king_heart_max: int = 30
var king_fish_min: int = 120
var king_fish_max: int = 220
var king_spear_bonus: int = 12
var king_materials: Array = []
## 魚王鱗片：釣獲魚王額外掉落的專屬兌換貨幣（不可賣、不可換愛心幣）。
var king_scale_id: String = "fish_king_scale"
var king_scale_amount: int = 1
## 魚王鱗片兌換表（data/fishing.json → fish_king.exchange.list）。
var king_exchange: Array = []

var king_caught_today: int = 0
var king_day_id: String = ""
var king_cd_until: float = 0.0
var king_badge_owned: bool = false
## 魚王的憐憫：純背景累積（命中才 +1），滿條後任意有效拋竿必出魚王。
## 中途自然遇到或釣到魚王都「不重置」，只有保底觸發才歸零。
var king_mercy_shots: int = 100
var king_mercy_min_distance: float = 0.0
var king_pity: int = 0

# --- 稀有度（距離權重）------------------------------------------------------
var rarity_curve: float = 1.6
## [{id, name, color, near, far}]
var rarity_tiers: Array[Dictionary] = []
var combo_mult: Dictionary = {}

# --- 魚種 -------------------------------------------------------------------
var fish_types: Array[Dictionary] = []
var _total_weight: int = 0

# --- 魚叉 -------------------------------------------------------------------
var spear_level: int = 1
var spear_max_level: int = 12
var spear_travel_speed: float = 620.0
var spear_base_radius: float = 26.0
var spear_radius_per_level: float = 7.0
var spear_base_cost: Dictionary = {"ore": 40}
var spear_cost_growth: float = 1.55
## 依等級換名字（純顯示）。空陣列就退回「魚叉 Lv.N」。
var spear_names: Array[String] = []

# --- 魚網（撒網）------------------------------------------------------------
var net_level: int = 1
var net_max_level: int = 8
var net_travel_speed: float = 420.0
var net_base_radius: float = 130.0
var net_radius_per_level: float = 18.0
## 飛行中的碰撞判定半徑（小圈）：碰到魚才炸開，炸開後才用 net_base_radius。
var net_hit_radius: float = 26.0
var net_score_factor: float = 0.55
var net_base_cost: Dictionary = {"fish": 60, "gold": 400}
var net_cost_growth: float = 1.55
var net_names: Array[String] = []

# --- 魚簍（離線自動捕魚）----------------------------------------------------
var auto_enabled: bool = true
var auto_base_fish_per_hour: float = 18.0
var auto_cap_hours: float = 8.0
var auto_net_level: int = 1
var auto_net_max_level: int = 15
var auto_net_base_interval: float = 200.0
var auto_net_interval_decay: float = 0.93
var auto_net_min_interval: float = 45.0
var auto_net_yield_bonus_per_level: float = 0.15
var auto_net_base_cost: Dictionary = {"gold": 260, "fish": 15}
var auto_net_cost_growth: float = 1.55
var auto_gold_per_hour: float = 0.0
var auto_last_ts: float = 0.0

# --- 付費道具 ---------------------------------------------------------------
var item_defs: Array[Dictionary] = []
var item_owned: Dictionary = {}
var item_currency: String = "heart_coins"

# --- 執行期 -----------------------------------------------------------------
## 活著的魚：{id, type_id, name, rarity, size, size_class, speed, speed_class,
##            base_score, drop, y_norm, x, dir, phase}
var alive: Array[Dictionary] = []
## 飛行中的投射物：{kind, pos, dir, speed, traveled, max_dist, radius, level}
var projectiles: Array[Dictionary] = []

var score: int = 0
var hits: int = 0
var shots: int = 0
var total_fish_caught: int = 0
var total_score_earned: int = 0

## 魚拓圖鑑（永久）
var discovered_species: Dictionary = {}

## 視窗尺寸由 UI 告知（魚在歸一化座標裡游）
var field_size: Vector2 = Vector2(1080.0, 900.0)

var _gm: Node = null
var _rng := RandomNumberGenerator.new()
var _spawn_timer: float = 0.0
var _next_id: int = 0
## 上次回充結算的時間戳（即時回充用）。
var _ref_ts: float = 0.0

# --- 連擊（TASK 03-A）-------------------------------------------------------
## 連續成功次數（一次有效操作只 +1，多魚捕獲也算一次）。
var combo_chain: int = 0
## 連續失敗次數（成功時歸零，滿 max_failures 就把 combo_chain 歸零）。
var combo_failures: int = 0
## 規則參數（data/fishing.json 的 combo_chain 區塊，程式只放預設常數）。
var combo_idle_seconds: float = 10.0
var combo_max_failures: int = 3
var combo_golden_at: int = 7
## 黃金時間長度與素材倍率（僅作用於捕魚素材 fish）。
var golden_seconds: float = 10.0
var golden_yield_mult: float = 2.0
## 最後一次「有效操作結算」的時間（真實秒，與射擊冷卻同一把尺：
## 連擊講的是手指節奏，不吃 GameManager 的開發時間加速）。
var _combo_last_ts: float = 0.0
## 是否已經有過一次有效操作（時間戳 0 不能拿來當「沒有」）。
var _combo_has_op: bool = false
## 本次有效操作最近一次的捕獲位置（TASK 04-A：連擊特效要打在魚身上）。
## 只記「這一發」的位置，不累加、不做歷史。
var _combo_hit_pos: Vector2 = Vector2.ZERO
var _combo_hit_valid: bool = false
## 黃金時間結束時間（真實秒，與連擊時鐘同一把尺；與閒置計時分開管理）。
var _golden_until: float = 0.0
## 本次黃金時間達到的最高連擊（結束時回報用）。
var _golden_max_combo: int = 0
## 最近一次結算的操作 id：同一次操作只結算一次，重複訊號直接忽略。
var _combo_last_op_id: int = -999999


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_rng.randomize()
	_load_config()

	_ref_ts = _now()

	if _gm != null:
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _on_game_loaded)
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if bool(_gm.call("is_game_ready")):
			_restore_from_save()

	# 測試資源要在還原存檔之後才補，否則會被存檔裡的舊次數蓋回去。
	_apply_test_refill()


## 測試模式（TASK 07-E）：魚叉／漁網一鍵補滿。
## 只在 GameManager.test_unlimited_resources 為 true 時動作，
## 正式版該旗標永遠 false（dev_config.json 預設值），這段等於不存在。
func _apply_test_refill() -> void:
	if _gm == null or not bool(_gm.get("test_unlimited_resources")):
		return
	refill_all_for_test()


## 把魚叉與漁網直接補到目前上限（測試按鈕與啟動時共用）。
func refill_all_for_test() -> bool:
	if _gm == null or not bool(_gm.get("test_unlimited_resources")):
		return false
	spear_count = float(get_spear_max())
	net_count = float(get_net_max())
	spears_changed.emit(get_spear_count(), get_spear_max())
	nets_changed.emit(get_net_count(), get_net_max())
	if _gm != null:
		_gm.call("mark_dirty")
	return true


func _process(delta: float) -> void:
	_tick_pools()
	_tick_combo_idle()
	_tick_golden()
	_move_fish(delta)
	_move_projectiles(delta)
	_spawn_logic(delta)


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

	var p: Dictionary = _dict(cfg, "pond")
	max_alive = maxi(1, int(_num(p, "max_alive", float(max_alive))))
	spawn_interval = maxf(0.05, _num(p, "spawn_interval", spawn_interval))
	spear_max = maxi(1, int(_num(p, "spear_max", float(spear_max))))
	net_max = maxi(1, int(_num(p, "net_max", float(net_max))))
	spear_max_per_level = maxi(0, int(_num(p, "spear_max_per_level", float(spear_max_per_level))))
	net_max_per_level = maxi(0, int(_num(p, "net_max_per_level", float(net_max_per_level))))
	spear_refill_hours = maxf(0.1, _num(p, "spear_refill_hours", spear_refill_hours))
	net_refill_hours = maxf(0.1, _num(p, "net_refill_hours", net_refill_hours))

	var r: Dictionary = _dict(cfg, "rarity")
	rarity_curve = maxf(0.1, _num(r, "curve", rarity_curve))
	rarity_tiers.clear()
	var tiers: Variant = r.get("tiers", [])
	if typeof(tiers) == TYPE_ARRAY:
		for item: Variant in (tiers as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var raw: Dictionary = item as Dictionary
			var id := str(raw.get("id", ""))
			if id.is_empty():
				continue
			rarity_tiers.append({
				"id": id,
				"name": str(raw.get("name", id)),
				"color": str(raw.get("color", "#9fd6e8")),
				"cue": str(raw.get("cue", "")),
				"glow": clampf(_num(raw, "glow", 0.0), 0.0, 1.0),
				"near": maxf(0.0, _num(raw, "near", 1.0)),
				"far": maxf(0.0, _num(raw, "far", 1.0)),
			})
	if rarity_tiers.is_empty():
		rarity_tiers.append({"id": "common", "name": "常見", "color": "#9fd6e8",
			"cue": "", "glow": 0.0, "near": 1.0, "far": 1.0})

	var cc: Dictionary = _dict(cfg, "combo_chain")
	combo_idle_seconds = maxf(0.5, _num(cc, "idle_seconds", combo_idle_seconds))
	combo_max_failures = maxi(1, int(_num(cc, "max_failures", float(combo_max_failures))))
	combo_golden_at = maxi(1, int(_num(cc, "golden_at", float(combo_golden_at))))
	golden_seconds = maxf(1.0, _num(cc, "golden_seconds", golden_seconds))
	golden_yield_mult = maxf(1.0, _num(cc, "golden_yield_mult", golden_yield_mult))

	combo_mult = {"small_fast": 1.0, "small_slow": 0.8, "big_slow": 1.6, "big_fast": 2.5}
	var c: Dictionary = _dict(cfg, "combo")
	for key: Variant in combo_mult.keys():
		combo_mult[str(key)] = maxf(0.1, _num(c, str(key), float(combo_mult[key])))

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
				"size_class": str(f.get("size_class", "small")),
				"speed": maxf(1.0, _num(f, "speed", 45.0)),
				"speed_class": str(f.get("speed_class", "slow")),
				"base_score": maxi(1, int(_num(f, "base_score", 1))),
				"drop": _dict(f, "drop"),
				"weight": maxi(1, int(_num(f, "weight", 10))),
				"heart_min": maxi(0, int(_num(f, "heart_min", 0.0))),
				"heart_max": maxi(0, int(_num(f, "heart_max", 0.0))),
				"spear_bonus": maxi(0, int(_num(f, "spear_bonus", 0.0))),
				"materials": _read_materials(f.get("materials", [])),
				"ability": _dict(f, "ability").duplicate(true),
			}
			entry["heart_max"] = maxi(int(entry["heart_min"]), int(entry["heart_max"]))
			if str(entry["id"]).is_empty():
				continue
			fish_types.append(entry)
			# 魚王只走 _try_spawn_king 的雙軌機制，不進一般加權池。
			if str(entry["id"]) != str(_dict(cfg, "fish_king").get("id", "leviathan_king")):
				_total_weight += int(entry["weight"])

	_load_spear_config(cfg)
	_load_net_config(cfg)
	_load_auto_config(cfg)
	_load_items_config(cfg)
	_load_special_config(cfg)
	_load_lucky_config(cfg)
	_load_king_config(cfg)

	spear_count = float(get_spear_max())
	net_count = float(get_net_max())


func _load_spear_config(cfg: Dictionary) -> void:
	var sp: Dictionary = _dict(cfg, "spear")
	if sp.is_empty():
		return
	spear_max_level = maxi(1, int(_num(sp, "max_level", float(spear_max_level))))
	spear_travel_speed = maxf(60.0, _num(sp, "travel_speed", spear_travel_speed))
	spear_base_radius = maxf(4.0, _num(sp, "base_hit_radius", spear_base_radius))
	spear_radius_per_level = maxf(0.0, _num(sp, "radius_per_level", spear_radius_per_level))
	spear_cost_growth = maxf(1.01, _num(sp, "cost_growth", spear_cost_growth))
	spear_names = _read_names(sp)
	var cost: Variant = sp.get("base_upgrade_cost", {})
	if typeof(cost) == TYPE_DICTIONARY:
		spear_base_cost = (cost as Dictionary).duplicate(true)


func _load_net_config(cfg: Dictionary) -> void:
	var nt: Dictionary = _dict(cfg, "net")
	if nt.is_empty():
		return
	net_max_level = maxi(1, int(_num(nt, "max_level", float(net_max_level))))
	net_refill_amount = maxi(1, int(_num(nt, "refill_amount", float(net_refill_amount))))
	net_travel_speed = maxf(60.0, _num(nt, "travel_speed", net_travel_speed))
	net_base_radius = maxf(20.0, _num(nt, "base_radius", net_base_radius))
	net_radius_per_level = maxf(0.0, _num(nt, "radius_per_level", net_radius_per_level))
	net_hit_radius = maxf(6.0, _num(nt, "hit_radius", net_hit_radius))
	net_score_factor = clampf(_num(nt, "score_factor", net_score_factor), 0.0, 1.0)
	net_cost_growth = maxf(1.01, _num(nt, "cost_growth", net_cost_growth))
	net_names = _read_names(nt)
	var cost: Variant = nt.get("base_upgrade_cost", {})
	if typeof(cost) == TYPE_DICTIONARY:
		net_base_cost = (cost as Dictionary).duplicate(true)


func _load_auto_config(cfg: Dictionary) -> void:
	var a: Dictionary = _dict(cfg, "auto")
	if a.is_empty():
		return
	auto_enabled = bool(a.get("enabled", auto_enabled))
	auto_base_fish_per_hour = maxf(0.0, _num(a, "base_fish_per_hour", auto_base_fish_per_hour))
	auto_cap_hours = maxf(0.1, _num(a, "cap_hours", auto_cap_hours))

	var net: Dictionary = _dict(a, "net")
	if not net.is_empty():
		auto_net_max_level = maxi(1, int(_num(net, "max_level", float(auto_net_max_level))))
		auto_net_base_interval = maxf(10.0, _num(net, "base_interval_seconds", auto_net_base_interval))
		auto_net_interval_decay = clampf(_num(net, "interval_decay", auto_net_interval_decay), 0.1, 1.0)
		auto_net_min_interval = maxf(5.0, _num(net, "min_interval_seconds", auto_net_min_interval))
		auto_net_cost_growth = maxf(1.01, _num(net, "cost_growth", auto_net_cost_growth))
		var base_cost: Variant = net.get("base_upgrade_cost", {})
		if typeof(base_cost) == TYPE_DICTIONARY:
			auto_net_base_cost = (base_cost as Dictionary).duplicate(true)

	var bonus: Dictionary = _dict(a, "net_level_bonus")
	auto_net_yield_bonus_per_level = maxf(0.0, _num(bonus, "per_level", auto_net_yield_bonus_per_level))

	var byp: Dictionary = _dict(a, "byproducts")
	auto_gold_per_hour = maxf(0.0, _num(byp, "gold_per_hour", auto_gold_per_hour))


## 特殊魚設定（閃光／幽靈魚）。
func _load_special_config(cfg: Dictionary) -> void:
	var sp: Dictionary = _dict(cfg, "special")
	if sp.is_empty():
		return
	special_chance = clampf(_num(sp, "chance", special_chance), 0.0, 1.0)
	special_cooldown = maxf(1.0, _num(sp, "cooldown_seconds", special_cooldown))
	special_speed_mult = maxf(1.0, _num(sp, "speed_mult", special_speed_mult))
	special_ghost_period = maxf(0.5, _num(sp, "ghost_period", special_ghost_period))
	special_ghost_on_ratio = clampf(_num(sp, "ghost_on_ratio", special_ghost_on_ratio), 0.05, 0.95)
	special_heart_min = maxi(1, int(_num(sp, "heart_coins_min", float(special_heart_min))))
	special_heart_max = maxi(special_heart_min, int(_num(sp, "heart_coins_max", float(special_heart_max))))
	special_score_bonus = maxf(1.0, _num(sp, "score_bonus", special_score_bonus))
	var names: Variant = sp.get("names", [])
	if typeof(names) == TYPE_ARRAY and not (names as Array).is_empty():
		special_names.clear()
		for n: Variant in (names as Array):
			special_names.append(str(n))


## 幸運魚設定（黃金錦鯉／深海巨魷）。
func _load_lucky_config(cfg: Dictionary) -> void:
	var lk: Dictionary = _dict(cfg, "lucky")
	if lk.is_empty():
		return
	var ids: Variant = lk.get("fish_ids", [])
	if typeof(ids) == TYPE_ARRAY and not (ids as Array).is_empty():
		lucky_ids.clear()
		for i: Variant in (ids as Array):
			lucky_ids.append(str(i))
	lucky_heart_min = maxi(1, int(_num(lk, "heart_min", float(lucky_heart_min))))
	lucky_heart_max = maxi(lucky_heart_min, int(_num(lk, "heart_max", float(lucky_heart_max))))
	lucky_spear_bonus = maxi(0, int(_num(lk, "spear_bonus", float(lucky_spear_bonus))))
	lucky_materials.clear()
	var mats: Variant = lk.get("materials", [])
	if typeof(mats) == TYPE_ARRAY:
		for m: Variant in (mats as Array):
			if typeof(m) == TYPE_DICTIONARY:
				lucky_materials.append((m as Dictionary).duplicate(true))


func _load_king_config(cfg: Dictionary) -> void:
	var k: Dictionary = _dict(cfg, "fish_king")
	if k.is_empty():
		return
	king_id = str(k.get("id", king_id))
	king_ambient_chance = clampf(_num(k, "ambient_chance", king_ambient_chance), 0.0, 1.0)
	king_ambient_min_distance = clampf(_num(k, "ambient_min_distance", king_ambient_min_distance), 0.0, 1.0)
	king_cooldown_seconds = maxf(0.0, _num(k, "cooldown_seconds", king_cooldown_seconds))
	king_daily_cap = maxi(1, int(_num(k, "daily_cap", float(king_daily_cap))))
	king_tide_windows.clear()
	var wins: Variant = k.get("tide_windows", [])
	if typeof(wins) == TYPE_ARRAY:
		for w: Variant in (wins as Array):
			if typeof(w) == TYPE_ARRAY:
				var pair: Array = w as Array
				if pair.size() < 2:
					continue
				var a := _hhmm_to_min(str(pair[0]), -1)
				var b := _hhmm_to_min(str(pair[1]), -1)
				if a >= 0 and b > a:
					king_tide_windows.append({"start": a, "end": b})
			elif typeof(w) == TYPE_STRING:
				var seg := str(w).split("-")
				if seg.size() < 2:
					continue
				var a2 := _hhmm_to_min(seg[0], -1)
				var b2 := _hhmm_to_min(seg[1], -1)
				if a2 >= 0 and b2 > a2:
					king_tide_windows.append({"start": a2, "end": b2})
	king_tide_tz = _num(k, "tide_timezone_offset_hours", king_tide_tz)
	king_tide_weight_mult = maxf(1.0, _num(k, "tide_weight_mult", king_tide_weight_mult))
	king_mercy_shots = maxi(1, int(_num(k, "mercy_shots", float(king_mercy_shots))))
	king_mercy_min_distance = clampf(_num(k, "mercy_min_distance", king_mercy_min_distance), 0.0, 1.0)
	king_first_permanent = _dict(k, "first_permanent")
	king_first_badge = _dict(k, "first_badge")
	king_heart_min = maxi(1, int(_num(k, "heart_min", float(king_heart_min))))
	king_heart_max = maxi(king_heart_min, int(_num(k, "heart_max", float(king_heart_max))))
	king_fish_min = maxi(1, int(_num(k, "fish_min", float(king_fish_min))))
	king_fish_max = maxi(king_fish_min, int(_num(k, "fish_max", float(king_fish_max))))
	king_spear_bonus = maxi(0, int(_num(k, "spear_bonus", float(king_spear_bonus))))
	king_materials.clear()
	var mats: Variant = k.get("materials", [])
	if typeof(mats) == TYPE_ARRAY:
		for m: Variant in (mats as Array):
			if typeof(m) != TYPE_DICTIONARY:
				continue
			var md: Dictionary = m as Dictionary
			if str(md.get("key", "")).is_empty():
				continue
			king_materials.append({
				"key": str(md.get("key", "")),
				"amount": maxi(1, int(_num(md, "amount", 1.0))),
				"use": str(md.get("use", "")),
			})
	king_scale_id = str(k.get("scale_id", king_scale_id))
	king_scale_amount = maxi(0, int(_num(k, "scale_amount", float(king_scale_amount))))
	king_exchange.clear()
	var ex: Dictionary = _dict(k, "exchange")
	var ex_list: Variant = ex.get("list", [])
	if typeof(ex_list) == TYPE_ARRAY:
		for e: Variant in (ex_list as Array):
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var ed: Dictionary = e as Dictionary
			var eid := str(ed.get("id", ""))
			var kind := str(ed.get("kind", ""))
			if eid.is_empty() or (kind != "cosmetic" and kind != "resource"):
				continue
			king_exchange.append({
				"id": eid,
				"name": str(ed.get("name", eid)),
				"kind": kind,
				"slot": str(ed.get("slot", "headwear_id")),
				"cosmetic": str(ed.get("cosmetic", "")),
				"key": str(ed.get("key", "")),
				"amount": maxi(1, int(_num(ed, "amount", 1.0))),
				"give": maxi(1, int(_num(ed, "give", 1.0))),
				"desc": str(ed.get("desc", "")),
			})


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
		# 一次性升級：買過就永久生效，不再重複販售。
		return {"ok": false, "reason": "已永久擁有"}
	var price := int(def["price"])
	if _gm != null and not bool(_gm.call("has_resources", {item_currency: price})):
		return {"ok": false, "reason": "%s不足" % RefillShop.currency_name(item_currency), "price": price}
	return {"ok": true, "reason": "", "price": price}


func buy_item(id: String) -> Dictionary:
	var check := can_buy_item(id)
	if not bool(check.get("ok", false)):
		return check
	var price := int(check.get("price", 0))
	if _gm != null and not bool(_gm.call("spend_resource", item_currency, price)):
		return {"ok": false, "reason": "%s不足" % RefillShop.currency_name(item_currency)}
	item_owned[id] = get_item_owned(id) + 1
	# 買到上限類道具時把池子一起補滿，不然「+20 上限」當下看不到效果。
	var kind := str(get_item_def(id).get("kind", ""))
	if kind == "spear_max":
		spear_count = minf(float(get_spear_max()), spear_count + float(get_item_def(id).get("value", 0.0)))
		spears_changed.emit(int(floor(spear_count)), get_spear_max())
	elif kind == "net_max":
		net_count = minf(float(get_net_max()), net_count + float(get_item_def(id).get("value", 0.0)))
		nets_changed.emit(int(floor(net_count)), get_net_max())
	elif kind == "spear_radius" or kind == "spear_speed":
		# 半徑／速度類道具買完要重畫瞄準圈與更新訊號，否則 UI 還顯示舊數值。
		spear_changed.emit(spear_level, get_spear_radius(), get_spear_speed())
	elif kind == "net_radius":
		net_changed.emit(net_level, get_net_radius())
	if _gm != null:
		_gm.call("mark_dirty")
	item_changed.emit(id, int(item_owned[id]))
	return {"ok": true, "owned": int(item_owned[id])}


# ============================================================================
# 次數池（魚叉 / 魚網）
# ============================================================================

func get_spear_max() -> int:
	return spear_max + spear_max_per_level * maxi(0, spear_level - 1) \
		+ int(round(get_item_bonus("spear_max")))


# ---------------------------------------------------------------------------
# 魚叉補充（每日金幣限購 + 愛心幣接續）
# ---------------------------------------------------------------------------

func _refill_day() -> String:
	# 跨日重置：用遊戲時間，開發時間加速才會一致。
	var now := int(_now())
	return str(int(floor(float(now) / 86400.0)))


func _ensure_refill_day() -> void:
	var today := _refill_day()
	if refill_day_id == today:
		return
	refill_day_id = today
	refill_bought_today = 0
	net_refill_bought = 0


func get_refill_price() -> Dictionary:
	_ensure_refill_day()
	return RefillShop.price_for(refill_bought_today)


func get_refill_gold_left() -> int:
	_ensure_refill_day()
	return RefillShop.gold_left(refill_bought_today)


## 每次補充的數量（購買浮窗顯示「每組 N 支」用）。
func get_refill_amount() -> int:
	return REFILL_AMOUNT


## 今天已買次數（浮窗算下一組價格要用，順便確保跨日歸零）。
func get_refill_bought_today() -> int:
	_ensure_refill_day()
	return refill_bought_today


func can_buy_refill() -> Dictionary:
	_ensure_refill_day()
	# 補充包不設上限：滿池甚至超買都允許繼續買，直接累加（見 buy_refill）。
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var price := get_refill_price()
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	if not bool(_gm.call("has_resources", {currency: amount})):
		return {
			"ok": false,
			"reason": "%s不足（需要 %d）" % [RefillShop.currency_name(currency), amount],
			"price": price,
		}
	return {"ok": true, "reason": "", "price": price}


## 買一次：扣對應貨幣、補 REFILL_AMOUNT 支魚叉。
func buy_refill() -> Dictionary:
	_ensure_refill_day()
	var check := can_buy_refill()
	if not bool(check.get("ok", false)):
		return check
	var price: Dictionary = check.get("price", {}) as Dictionary
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	if not bool(_gm.call("spend_resource", currency, amount)):
		return {"ok": false, "reason": "扣款失敗"}

	# 保留小數：連續買 10 支時不會因為取整而少給。
	# 購買不受上限截斷：18 支買 10 支就是 28/20，超出的部分照樣保留。
	spear_count += float(REFILL_AMOUNT)
	refill_bought_today += 1
	_ref_ts = _now()
	spears_changed.emit(get_spear_count(), get_spear_max())
	if _gm != null:
		_gm.call("mark_dirty")
	return {
		"ok": true,
		"spear": get_spear_count(),
		"paid": amount,
		"currency": currency,
		"bought_today": refill_bought_today,
	}


func get_net_max() -> int:
	return net_max + net_max_per_level * maxi(0, net_level - 1) \
		+ int(round(get_item_bonus("net_max")))


# ---------------------------------------------------------------------------
# 漁網補充（每日金幣限 3 次 + 愛心幣階梯接續）
# ---------------------------------------------------------------------------

func get_net_refill_price() -> Dictionary:
	_ensure_refill_day()
	return RefillShop.net_price_for(net_refill_bought)


func get_net_refill_gold_left() -> int:
	_ensure_refill_day()
	return RefillShop.net_gold_left(net_refill_bought)


## 漁網今天已買次數（購買浮窗用）。
func get_net_refill_bought() -> int:
	_ensure_refill_day()
	return net_refill_bought


func can_buy_net_refill() -> Dictionary:
	_ensure_refill_day()
	# 比照魚叉／鎬子：補充包不設上限，滿池甚至超買都允許繼續買，直接累加。
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var price := get_net_refill_price()
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	if not bool(_gm.call("has_resources", {currency: amount})):
		return {
			"ok": false,
			"reason": "%s不足（需要 %d）" % [RefillShop.currency_name(currency), amount],
			"price": price,
		}
	return {"ok": true, "reason": "", "price": price}


## 買一次漁網：扣款、補 net_refill_amount 張。
func buy_net_refill() -> Dictionary:
	_ensure_refill_day()
	var check := can_buy_net_refill()
	if not bool(check.get("ok", false)):
		return check
	var price: Dictionary = check.get("price", {}) as Dictionary
	var currency := str(price.get("currency", "gold"))
	var amount := int(price.get("amount", 0))
	if not bool(_gm.call("spend_resource", currency, amount)):
		return {"ok": false, "reason": "扣款失敗"}

	# 購買不受上限截斷：6/8 買 6 張就是 12/8，超出的張數照樣保留。
	net_count += float(net_refill_amount)
	net_refill_bought += 1
	_ref_ts = _now()
	nets_changed.emit(get_net_count(), get_net_max())
	if _gm != null:
		_gm.call("mark_dirty")
	return {
		"ok": true,
		"net": get_net_count(),
		"amount": net_refill_amount,
		"paid": amount,
		"currency": currency,
		"bought_today": net_refill_bought,
	}


func get_spear_count() -> int:
	return int(floor(spear_count))


func get_net_count() -> int:
	return int(floor(net_count))


func get_spear_ratio() -> float:
	var cap := float(get_spear_max())
	if cap <= 0.0:
		return 0.0
	return clampf(spear_count / cap, 0.0, 1.0)


func get_net_ratio() -> float:
	var cap := float(get_net_max())
	if cap <= 0.0:
		return 0.0
	return clampf(net_count / cap, 0.0, 1.0)


## 單支魚叉回充速率＝每秒幾支。定案規格：單支 5 分鐘（300 秒），寫成常數。
## 刻意不吃等級與永久道具：買備用魚叉（容量 +32）只多存幾支，
## 不會稀釋每支間隔（那等於偷改回充速度）。
func _spear_per_second() -> float:
	return 1.0 / 300.0


## 單張漁網回充速率＝每秒幾張。規格：單張 20 分鐘（1200 秒）。
## 12 張 / 240 分 = 20 分/張；備用漁網（容量 +4）同樣不影響單張間隔。
func _net_per_second() -> float:
	return 1.0 / 1200.0


func seconds_to_spear_full() -> int:
	var cap := float(get_spear_max())
	if spear_count >= cap:
		return 0
	return int(ceil((cap - spear_count) / maxf(0.0001, _spear_per_second())))


func seconds_to_net_full() -> int:
	var cap := float(get_net_max())
	if net_count >= cap:
		return 0
	return int(ceil((cap - net_count) / maxf(0.0001, _net_per_second())))


## 距離「下一支／下一張」還有多久。玩家真正在意的是這個：
## 等整池回滿要好幾小時，但再等 20 秒就能再射一發。
func seconds_to_next_spear() -> int:
	var cap := float(get_spear_max())
	if spear_count >= cap:
		return 0
	var frac := spear_count - floorf(spear_count)
	return int(ceil((1.0 - frac) / maxf(0.0001, _spear_per_second())))


func seconds_to_next_net() -> int:
	var cap := float(get_net_max())
	if net_count >= cap:
		return 0
	var frac := net_count - floorf(net_count)
	return int(ceil((1.0 - frac) / maxf(0.0001, _net_per_second())))


func _tick_pools() -> void:
	var now := _now()
	var dt := now - _ref_ts
	_ref_ts = now
	if dt <= 0.0:
		return
	# 時間跳太大（改手機時間、離線很久）走離線流程，不在這裡暴增。
	if dt > 300.0:
		return
	_refill(dt)


## 依秒數回充兩個池子；離線與即時共用。
func _refill(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var cap_s := float(get_spear_max())
	if spear_count < cap_s:
		spear_count = minf(cap_s, spear_count + seconds * _spear_per_second())
		spears_changed.emit(get_spear_count(), get_spear_max())
	var cap_n := float(get_net_max())
	if net_count < cap_n:
		net_count = minf(cap_n, net_count + seconds * _net_per_second())
		nets_changed.emit(get_net_count(), get_net_max())


# ============================================================================
# 魚群生成
# ============================================================================

## 跨日重置魚王每日上限（用遊戲時間，與補充包同一套）。
func _ensure_king_day() -> void:
	var today := str(int(floor(_now() / 86400.0)))
	if king_day_id == today:
		return
	king_day_id = today
	king_caught_today = 0


## HH:MM → 當日分鐘數，失敗回 fallback。
func _hhmm_to_min(text: String, fallback: int) -> int:
	var parts := text.strip_edges().split(":")
	if parts.size() < 2:
		return fallback
	var hh := int(parts[0])
	var mm := int(parts[1])
	if hh < 0 or hh > 24 or mm < 0 or mm > 59:
		return fallback
	return hh * 60 + mm


## 魚王潮當地時間的當日秒數 0~86400。
func _king_local_seconds() -> float:
	var t := fmod(_now() + king_tide_tz * 3600.0, 86400.0)
	if t < 0.0:
		t += 86400.0
	return t


## 每日固定時段魚王潮：回傳 {active, seconds_left}。
func king_tide_state() -> Dictionary:
	if king_tide_windows.is_empty():
		return {"active": false, "seconds_left": 0}
	var now_s := _king_local_seconds()
	var best := 86400.0
	for w: Variant in king_tide_windows:
		var wd: Dictionary = w as Dictionary
		var a := float(wd.get("start", 0)) * 60.0
		var b := float(wd.get("end", 0)) * 60.0
		if now_s >= a and now_s < b:
			return {"active": true, "seconds_left": int(ceil(b - now_s))}
		var wait := a - now_s
		if wait <= 0.0:
			wait += 86400.0
		if wait < best:
			best = wait
	return {"active": false, "seconds_left": int(ceil(best))}


## 魚王潮進度 0~1（潮期中回 1.0）。
func king_tide_progress() -> float:
	return 1.0 if is_king_tide() else 0.0


func is_king_tide() -> bool:
	return bool(king_tide_state().get("active", false))


## 潮中回距結束秒數，平時回距下次開始秒數。
func king_tide_seconds_left() -> int:
	return int(king_tide_state().get("seconds_left", 0))


## 目前還有幾隻魚王額度（每日上限 − 今日已釣）。
func king_daily_left() -> int:
	_ensure_king_day()
	return maxi(0, king_daily_cap - king_caught_today)


func king_cooldown_left() -> int:
	return int(ceil(maxf(0.0, king_cd_until - _now())))


func has_king_badge() -> bool:
	return king_badge_owned


func get_king_status() -> Dictionary:
	_ensure_king_day()
	return {
		"tide": is_king_tide(),
		"tide_left": king_tide_seconds_left(),
		"daily_left": king_daily_left(),
		"daily_cap": king_daily_cap,
		"cooldown_left": king_cooldown_left(),
		"badge": king_badge_owned,
		"mercy": clampi(king_pity, 0, king_mercy_shots),
		"mercy_cap": king_mercy_shots,
		"mercy_ready": king_mercy_ready(),
	}


# ============================================================================
# 魚王鱗片兌換（只收 fish_king_scale；不提供愛心幣兌換）
# ============================================================================

func get_king_scale_count() -> int:
	if _gm == null or not _gm.has_method("get_resource_count"):
		return 0
	return int(_gm.call("get_resource_count", king_scale_id))


## 兌換表（附可用狀態）：外觀一次性、素材可重複。
func get_king_exchange_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in king_exchange:
		var row: Dictionary = e.duplicate(true)
		var kind := str(row.get("kind", ""))
		var sold_out := false
		if kind == "cosmetic":
			var cid := str(row.get("cosmetic", ""))
			sold_out = _gm != null and _gm.has_method("is_cosmetic_unlocked") \
				and bool(_gm.call("is_cosmetic_unlocked", str(row.get("slot", "headwear_id")), cid))
		elif str(row.get("key", "")) == "heart_coins":
			# 保險：任何愛心幣兌換一律視為不可用。
			sold_out = true
		row["owned"] = sold_out
		row["cost"] = int(row.get("amount", 1))
		row["affordable"] = get_king_scale_count() >= int(row["cost"])
		out.append(row)
	return out


func can_exchange_king(id: String) -> Dictionary:
	for row: Dictionary in get_king_exchange_list():
		if str(row.get("id", "")) != id:
			continue
		if bool(row.get("owned", false)):
			return {"ok": false, "reason": "已兌換過"}
		if not bool(row.get("affordable", false)):
			return {"ok": false, "reason": "魚王鱗片不足"}
		return {"ok": true, "entry": row}
	return {"ok": false, "reason": "沒有這個兌換項目"}


func exchange_king(id: String) -> Dictionary:
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}
	var check := can_exchange_king(id)
	if not bool(check.get("ok", false)):
		return check
	var entry: Dictionary = check.get("entry", {}) as Dictionary
	var cost := int(entry.get("cost", 1))
	if str(entry.get("key", "")) == "heart_coins":
		return {"ok": false, "reason": "不可兌換愛心幣"}
	if not bool(_gm.call("spend_resource", king_scale_id, cost)):
		return {"ok": false, "reason": "魚王鱗片不足"}
	var gained := ""
	if str(entry.get("kind", "")) == "cosmetic":
		if _gm.has_method("unlock_cosmetic"):
			_gm.call("unlock_cosmetic", str(entry.get("cosmetic", "")))
		gained = str(entry.get("name", ""))
	else:
		var key := str(entry.get("key", ""))
		var give := int(entry.get("give", 1))
		_gm.call("add_resource", key, give)
		gained = "%s ×%d" % [str(entry.get("name", key)), give]
	_gm.call("mark_dirty")
	return {"ok": true, "gained": gained, "remain": get_king_scale_count()}


## 雙軌出現：平時只有最遠距離的極低機率；潮期放寬距離並放大權重。
## 冷卻與每日上限對兩軌一體適用。
func _try_spawn_king() -> bool:
	if king_id.is_empty() or fish_types.is_empty():
		return false
	if king_daily_left() <= 0 or king_cooldown_left() > 0:
		return false
	for fish: Dictionary in alive:
		if str(fish.get("type_id", "")) == king_id:
			return false

	var tide := is_king_tide()
	var chance := king_ambient_chance
	var min_dist := king_ambient_min_distance
	if tide:
		chance = minf(1.0, chance * king_tide_weight_mult)
		min_dist = clampf(king_ambient_min_distance * 0.6, 0.0, 1.0)
	if _rng.randf() >= chance:
		return false

	var from_left := _rng.randf() < 0.5
	var spawn_x := -40.0 if from_left else field_size.x + 40.0
	var diag := maxf(1.0, Vector2(field_size.x, field_size.y).length())
	# 魚王只從最遠處出現：貼近水面上緣的兩側。
	var y_norm := _rng.randf_range(0.05, 0.18)
	var spawn_pos := Vector2(spawn_x, y_norm * field_size.y)
	var dist_norm := clampf(spawn_pos.distance_to(_muzzle()) / diag, 0.0, 1.0)
	if dist_norm < min_dist:
		if not tide:
			return false
		y_norm = 0.05
		spawn_pos = Vector2(spawn_x, y_norm * field_size.y)
		dist_norm = clampf(spawn_pos.distance_to(_muzzle()) / diag, 0.0, 1.0)
		if dist_norm < min_dist:
			return false

	var fish := _make_king_fish(from_left, y_norm, spawn_x)
	if fish.is_empty():
		return false
	_append_king(fish)
	return true


## 建一隻魚王實體（不進 alive）；生成與保底共用同一份欄位。
func _make_king_fish(from_left: bool, y_norm: float, spawn_x: float) -> Dictionary:
	var t := _type_def(king_id)
	if t.is_empty():
		return {}
	var fish := {
		"id": _next_id,
		"type_id": king_id,
		"name": str(t.get("name", "魚王")),
		"rarity": "king",
		"size": float(t.get("size", 120.0)),
		"size_class": str(t.get("size_class", "big")),
		"speed_class": str(t.get("speed_class", "fast")),
		"base_score": int(t.get("base_score", 400)),
		"drop": {},
		"y_norm": y_norm,
		"x": spawn_x,
		"dir": 1.0 if from_left else -1.0,
		"speed": float(t.get("speed", 46.0)),
		"phase": _rng.randf_range(0.0, TAU),
		"king": true,
		"ability": (t.get("ability", {}) as Dictionary).duplicate(true),
	}
	var ab: Dictionary = fish["ability"] as Dictionary
	if ab.has("ghost"):
		fish["ghost_t"] = 0.0
	if ab.has("burst"):
		fish["burst_t"] = 0.0
		fish["burst_left"] = 0.0
	return fish


func _append_king(fish: Dictionary) -> void:
	_next_id += 1
	alive.append(fish)
	fish_spawned.emit(fish)
	fish_king_spot.emit(fish)


## 保底觸發：不看機率、不看冷卻，直接從最遠處放一隻魚王。
func _spawn_king_mercy() -> bool:
	if king_id.is_empty() or fish_types.is_empty():
		return false
	var from_left := _rng.randf() < 0.5
	var spawn_x := -40.0 if from_left else field_size.x + 40.0
	var fish := _make_king_fish(from_left, 0.05, spawn_x)
	if fish.is_empty():
		return false
	_append_king(fish)
	return true


func king_mercy_ready() -> bool:
	return king_pity >= king_mercy_shots


## 命中累積：只有拋投實際命中至少 1 條魚才呼叫（空拋不加）。
## 已滿條就不再累加，等觸發。
func _mercy_accumulate_hit() -> void:
	if king_mercy_ready():
		return
	# 魚王潮時段每次有效命中 +3，平時 +1（皆以 king_mercy_shots 為上限）。
	var gain := 3 if is_king_tide() else 1
	king_pity = mini(king_mercy_shots, king_pity + gain)
	king_mercy_changed.emit(king_pity, king_mercy_shots)
	if _gm != null:
		_gm.call("mark_dirty")


## 有效拋竿：滿條時不看距離門檻，任意拋竿直接觸發保底。
## 當日額度用完則保留滿條，等隔日再觸發。
func _mercy_note_throw(_from_pos: Vector2, _target_pos: Vector2) -> void:
	if not king_mercy_ready():
		return
	if king_daily_left() <= 0:
		return
	for fish: Dictionary in alive:
		if str(fish.get("type_id", "")) == king_id:
			return
	if not _spawn_king_mercy():
		return
	king_pity = 0
	king_mercy_changed.emit(king_pity, king_mercy_shots)
	king_mercy_cutscene.emit()
	if _gm != null:
		_gm.call("mark_dirty")


func _spawn_logic(delta: float) -> void:
	# 黃金時間：魚群刷新速度 ×3（縮短生成間隔，不改 max_alive）。
	var fever := get_node_or_null("/root/FeverSystem")
	var interval := spawn_interval
	if fever != null and bool(fever.call("is_active", "fishing")):
		interval = spawn_interval / 3.0
	# 徽章加成：漁港速度（縮短魚群生成間隔）。
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach != null:
		var speed_mult := float(ach.call("stat_multiplier", "fishing_speed"))
		if speed_mult > 1.0:
			interval /= speed_mult
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	_spawn_timer = interval
	# 魚王獨立擲骰：一般魚照常補，魚王不佔用特殊魚的冷卻。
	if _try_spawn_king():
		return
	# 特殊魚有獨立冷卻：一般魚照常補，特殊魚另外擲。
	_special_timer = maxf(0.0, _special_timer - interval)
	if _special_timer <= 0.0 and alive.size() < max_alive and _rng.randf() < special_chance:
		if _spawn_special():
			_special_timer = special_cooldown
			return
	if alive.size() >= max_alive:
		return
	_spawn_one()


## 特殊魚：速度更快、分數加成、抓到必掉愛心幣。
## 刻意不參與「游出畫面就消失」的移除（見 _move_fish），
## 否則玩家看到牠游過去卻打不到會很嘔。
func _spawn_special() -> bool:
	if fish_types.is_empty():
		return false
	var base := _pick_type()
	if base.is_empty():
		return false
	var from_left := _rng.randf() < 0.5
	var y_norm := _rng.randf_range(0.10, 0.90)
	var spawn_x := -40.0 if from_left else field_size.x + 40.0
	# 底部無魚區（TASK 07-B）：特殊魚體型較大，出生點同樣不得越界。
	y_norm = minf(y_norm, fish_y_norm_limit(float(base["size"]) * 1.15))
	var name := str(special_names[_rng.randi_range(0, special_names.size() - 1)]) \
		if not special_names.is_empty() else "閃光魚"
	var fish := {
		"id": _next_id,
		# 圖鑑用固定 id（依名字），否則每隻都是流水號，圖鑑永遠填不滿。
		"type_id": "special_" + name,
		"name": name,
		"rarity": "legendary",
		"size": float(base["size"]) * 1.15,
		"size_class": str(base["size_class"]),
		"speed_class": "fast",
		"base_score": maxi(1, int(round(float(base["base_score"]) * special_score_bonus))),
		"drop": {},
		"y_norm": y_norm,
		"x": spawn_x,
		"dir": 1.0 if from_left else -1.0,
		"speed": float(base["speed"]) * special_speed_mult * 1.5,
		"phase": _rng.randf_range(0.0, TAU),
		"special": true,
		"ghost_t": _rng.randf_range(0.0, special_ghost_period),
	}
	_next_id += 1
	alive.append(fish)
	fish_spawned.emit(fish)
	return true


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


## 距離權重：d = 出生點離槍口的正規化距離（0 近 ～ 1 遠）。
## weight = lerp(near, far, d^curve)。近距離仍有 near 這個小數字 → 大物不死絕。
func rarity_weights(distance_norm: float) -> Dictionary:
	var d := clampf(distance_norm, 0.0, 1.0)
	var t := pow(d, rarity_curve)
	var out: Dictionary = {}
	var total := 0.0
	for tier: Dictionary in rarity_tiers:
		var w := lerpf(float(tier["near"]), float(tier["far"]), t)
		out[str(tier["id"])] = w
		total += w
	if total <= 0.0:
		out["common"] = 1.0
	return out


## 依距離擲出稀有度 id。
func roll_rarity(distance_norm: float) -> String:
	var weights := rarity_weights(distance_norm)
	# 黃金時間：稀有魚種出現率 +30%。
	# 做法是把非 common 的權重全部乘 1.3，common 不動 —— 比直接改機率表
	# 單純，而且「稀有更好出、雜魚不會消失」符合玩家預期。
	var fever := get_node_or_null("/root/FeverSystem")
	if fever != null and bool(fever.call("is_active", "fishing")):
		for key: Variant in weights.keys():
			if str(key) != "common":
				weights[key] = float(weights[key]) * 1.3
	var total := 0.0
	for key: Variant in weights.keys():
		total += float(weights[key])
	if total <= 0.0:
		return "common"
	var roll := _rng.randf() * total
	var acc := 0.0
	for tier: Dictionary in rarity_tiers:
		var id := str(tier["id"])
		acc += float(weights.get(id, 0.0))
		if roll <= acc:
			return id
	return str(rarity_tiers[rarity_tiers.size() - 1]["id"])


func _muzzle() -> Vector2:
	return Vector2(field_size.x * 0.5, field_size.y - 26.0)


func _pick_type_for_rarity(rarity: String) -> Dictionary:
	var counts := _normal_alive_counts()
	var pool: Array[Dictionary] = []
	var total := 0
	for f: Dictionary in fish_types:
		if str(f["rarity"]) != rarity:
			continue
		if _combo_at_cap(f, counts):
			continue
		pool.append(f)
		total += int(f["weight"])
	if pool.is_empty():
		# 該稀有度全部觸頂 → 改從其他未滿配額的普通魚池抽。
		for f: Dictionary in fish_types:
			if str(f["rarity"]) == rarity or str(f["rarity"]) == "king":
				continue
			if not (f.has("size_class") and f.has("speed_class")):
				continue
			if _combo_at_cap(f, counts):
				continue
			pool.append(f)
			total += int(f["weight"])
	if pool.is_empty():
		return _pick_type()
	if total <= 0:
		return pool[0]
	var roll := _rng.randi_range(1, maxi(1, total))
	var acc := 0
	for f: Dictionary in pool:
		acc += int(f["weight"])
		if roll <= acc:
			return f
	return pool[pool.size() - 1]


# 池塘普通魚 3:4:2 生態配額（以 max_alive 為基準）：
# 大+慢 3 條、快速（小+快／大+快合計）4 條、小+慢 2 條。
# 魚王與特殊魚不計入。
func _normal_quota_caps() -> Dictionary:
	return {
		"big_slow": maxi(1, int(round(float(max_alive) * 3.0 / 9.0))),
		"fast": maxi(1, int(round(float(max_alive) * 4.0 / 9.0))),
		"small_slow": maxi(1, int(round(float(max_alive) * 2.0 / 9.0))),
	}


func _normal_alive_counts() -> Dictionary:
	var counts := {"big_slow": 0, "fast": 0, "small_slow": 0}
	var caps := _normal_quota_caps()
	for fish: Dictionary in alive:
		if bool(fish.get("king", false)) or bool(fish.get("special", false)):
			continue
		var size_class := str(fish.get("size_class", ""))
		var speed_class := str(fish.get("speed_class", ""))
		if speed_class == "fast":
			counts["fast"] = mini(int(caps["fast"]), int(counts["fast"]) + 1)
		elif size_class == "big" and speed_class == "slow":
			counts["big_slow"] = mini(int(caps["big_slow"]), int(counts["big_slow"]) + 1)
		elif size_class == "small" and speed_class == "slow":
			counts["small_slow"] = mini(int(caps["small_slow"]), int(counts["small_slow"]) + 1)
	return counts


func _combo_at_cap(f: Dictionary, counts: Dictionary) -> bool:
	var caps := _normal_quota_caps()
	var size_class := str(f.get("size_class", ""))
	var speed_class := str(f.get("speed_class", ""))
	if speed_class == "fast":
		return int(counts["fast"]) >= int(caps["fast"])
	if size_class == "big" and speed_class == "slow":
		return int(counts["big_slow"]) >= int(caps["big_slow"])
	if size_class == "small" and speed_class == "slow":
		return int(counts["small_slow"]) >= int(caps["small_slow"])
	return false


func _spawn_one() -> void:
	if fish_types.is_empty():
		return

	var from_left := _rng.randf() < 0.5
	# 先在畫面外，y 散佈整個水深；再依「出生點到槍口的距離」擲稀有度。
	var y_norm := _rng.randf_range(0.06, 0.94)
	var spawn_x := -40.0 if from_left else field_size.x + 40.0
	var spawn_pos := Vector2(spawn_x, y_norm * field_size.y)
	var diag := maxf(1.0, Vector2(field_size.x, field_size.y).length())
	var dist_norm := clampf(spawn_pos.distance_to(_muzzle()) / diag, 0.0, 1.0)
	var rarity := roll_rarity(dist_norm)

	var t := _pick_type_for_rarity(rarity)
	if t.is_empty():
		return

	var size := float(t["size"])
	# 大型魚游慢一點，讓稀有魚不會因為大而更難打
	var speed_scale := clampf(28.0 / maxf(size, 12.0), 0.9, 1.25)

	var ability: Dictionary = (t.get("ability", {}) as Dictionary).duplicate(true)
	# 底部無魚區（TASK 07-B）：出生點就要在界內，之後才不會一出生就踩線。
	var bob_amp := clampf(_num(ability, "bob", 8.0), 0.0, 40.0)
	y_norm = minf(y_norm, fish_y_norm_limit(size, bob_amp))
	var fish := {
		"id": _next_id,
		"type_id": str(t["id"]),
		"name": str(t["name"]),
		"rarity": str(t["rarity"]),
		"size": size,
		"size_class": str(t["size_class"]),
		"speed_class": str(t["speed_class"]),
		"base_score": int(t["base_score"]),
		"drop": (t["drop"] as Dictionary).duplicate(),
		"y_norm": y_norm,
		"x": spawn_x,
		"dir": 1.0 if from_left else -1.0,
		"speed": float(t["speed"]) * speed_scale * 1.5,
		"phase": _rng.randf_range(0.0, TAU),
		"ability": ability,
		"burst_t": _rng.randf_range(0.0, float((ability.get("burst", {}) as Dictionary).get("every", 1.0))),
		"burst_left": 0.0,
	}
	if ability.has("ghost"):
		var gh: Dictionary = ability["ghost"] as Dictionary
		fish["ghost_t"] = _rng.randf_range(0.0, maxf(0.1, float(gh.get("period", 3.0))))
	_next_id += 1
	alive.append(fish)
	fish_spawned.emit(fish)


func _move_fish(delta: float) -> void:
	var out: Array[Dictionary] = []
	for fish: Dictionary in alive:
		fish["x"] = float(fish["x"]) + float(fish["dir"]) * float(fish["speed"]) * delta
		fish["phase"] = float(fish["phase"]) + delta * 1.6
		# 底部無魚區（TASK 07-B）：每幀把超出界線的魚拉回界內，
		# 場地尺寸改變或擺動造成越界時也一併修正。
		_clamp_fish_y(fish)

		var is_special := bool(fish.get("special", false))
		if is_special:
			# 隱身週期：ghost_t 在 0～period 之間循環，前段是「現形」，
			# 後段半透明。純視覺狀態，判定半徑不變（不然玩家會覺得打不到）。
			fish["ghost_t"] = fmod(float(fish.get("ghost_t", 0.0)) + delta, special_ghost_period)
			# 游到邊界就轉身，不消失。
			var margin_s := float(fish["size"]) * 2.0
			var xs := float(fish["x"])
			if float(fish["dir"]) > 0.0 and xs > field_size.x - margin_s:
				fish["dir"] = -1.0
			elif float(fish["dir"]) < 0.0 and xs < margin_s:
				fish["dir"] = 1.0
			out.append(fish)
			continue

		# 稀有魚能力：短暫隱形 + 間歇加速（純資料驅動，沒有就不跑）。
		var ab: Dictionary = fish.get("ability", {}) as Dictionary
		if ab.has("ghost"):
			var gh: Dictionary = ab["ghost"] as Dictionary
			var period := maxf(0.5, float(gh.get("period", 3.0)))
			fish["ghost_t"] = fmod(float(fish.get("ghost_t", 0.0)) + delta, period)
		if ab.has("burst"):
			var bu: Dictionary = ab["burst"] as Dictionary
			fish["burst_t"] = float(fish.get("burst_t", 0.0)) + delta
			if float(fish.get("burst_left", 0.0)) > 0.0:
				fish["burst_left"] = float(fish["burst_left"]) - delta
				fish["x"] = float(fish["x"]) + float(fish["dir"]) * float(fish["speed"]) \
					* (float(bu.get("mult", 1.5)) - 1.0) * delta
			elif float(fish["burst_t"]) >= maxf(0.3, float(bu.get("every", 2.0))):
				fish["burst_t"] = 0.0
				fish["burst_left"] = maxf(0.1, float(bu.get("duration", 0.6)))

		var margin := float(fish["size"]) * 2.0
		var x := float(fish["x"])
		# 魚王是「一輩子一次」的目標，游出去就沒了會很賭爛 → 到邊界轉身不消失。
		var is_king := bool(fish.get("king", false))
		if float(fish["dir"]) > 0.0 and x > field_size.x + margin:
			if is_king:
				fish["dir"] = -1.0
			else:
				continue
		if float(fish["dir"]) < 0.0 and x < -margin:
			if is_king:
				fish["dir"] = 1.0
			else:
				continue
		out.append(fish)
	alive = out


## 把魚的 y_norm 夾在「底部無魚區上緣」之內（含魚身與擺動）。
## 只動 y，不改速度、方向、數量或稀有度。
func _clamp_fish_y(fish: Dictionary) -> void:
	var ab: Dictionary = fish.get("ability", {}) as Dictionary
	var amp := clampf(_num(ab, "bob", 8.0), 0.0, 40.0)
	var limit := fish_y_norm_limit(float(fish.get("size", 24.0)), amp)
	var y := float(fish.get("y_norm", 0.5))
	if y > limit:
		fish["y_norm"] = limit
	elif y < 0.02:
		fish["y_norm"] = 0.02


## 特殊魚目前是否處於隱身（UI 畫半透明用）。
func fish_is_ghost(fish: Dictionary) -> bool:
	if bool(fish.get("special", false)):
		var sp := fmod(float(fish.get("ghost_t", 0.0)), special_ghost_period) / special_ghost_period
		return sp > (1.0 - special_ghost_on_ratio)
	var ab: Dictionary = fish.get("ability", {}) as Dictionary
	if not ab.has("ghost"):
		return false
	var gh: Dictionary = ab["ghost"] as Dictionary
	var period := maxf(0.5, float(gh.get("period", 3.0)))
	var phase := fmod(float(fish.get("ghost_t", 0.0)), period) / period
	return phase > (1.0 - clampf(float(gh.get("on_ratio", 0.3)), 0.0, 1.0))


## 魚在畫面上的實際位置（含上下擺動）。
func fish_position(fish: Dictionary) -> Vector2:
	var base_y := float(fish["y_norm"]) * field_size.y
	var ab: Dictionary = fish.get("ability", {}) as Dictionary
	var amp := clampf(_num(ab, "bob", 8.0), 0.0, 40.0)
	var bob := sin(float(fish["phase"])) * amp
	return Vector2(float(fish["x"]), base_y + bob)


## 底部無魚區上緣（像素）。發射台與工具列都在這條線以下。
func fish_bottom_limit() -> float:
	return field_size.y * (1.0 - FISH_BOTTOM_RATIO)


## 某條魚允許的最大 y_norm：魚身（含上下擺動）不得越過底部無魚區。
## 魚身垂直半徑取 size * 0.85（與 FishingField 的橢圓繪製一致），
## 再加上擺動振幅，確保「魚身與尾巴」整條都在界內。
func fish_y_norm_limit(size: float, amp: float = 8.0) -> float:
	if field_size.y <= 1.0:
		return 1.0 - FISH_BOTTOM_RATIO
	var half_h := maxf(0.0, size) * 0.85
	var bob := clampf(amp, 0.0, 40.0)
	var limit_px := fish_bottom_limit() - half_h - bob
	return clampf(limit_px / field_size.y, 0.02, 1.0 - FISH_BOTTOM_RATIO)


## 一條魚實際會拿幾分（體型 × 速度倍率）。
func fish_score(fish: Dictionary) -> int:
	var key := "%s_%s" % [str(fish.get("size_class", "small")), str(fish.get("speed_class", "slow"))]
	var mult := float(combo_mult.get(key, 1.0))
	return maxi(1, int(round(float(fish.get("base_score", 1)) * mult)))


func get_rarity_color(rarity: String) -> String:
	if rarity == "king":
		return str(king_first_badge.get("color", "#ffd166"))
	for tier: Dictionary in rarity_tiers:
		if str(tier["id"]) == rarity:
			return str(tier["color"])
	return "#9fd6e8"


func get_rarity_name(rarity: String) -> String:
	if rarity == "king":
		return "魚王"
	for tier: Dictionary in rarity_tiers:
		if str(tier["id"]) == rarity:
			return str(tier["name"])
	return rarity


## 稀有度專屬視覺提示：顏色＋光暈強度＋文字線索（UI 畫光環／拖尾用）。
func get_rarity_cue(rarity: String) -> Dictionary:
	for tier: Dictionary in rarity_tiers:
		if str(tier["id"]) == rarity:
			return {
				"rarity": rarity,
				"name": str(tier.get("name", rarity)),
				"color": str(tier.get("color", "#9fd6e8")),
				"cue": str(tier.get("cue", "")),
				"glow": float(tier.get("glow", 0.0)),
			}
	return {"rarity": rarity, "name": rarity, "color": "#9fd6e8", "cue": "", "glow": 0.0}


## 這隻魚目前有沒有特殊能力（隱形／加速），以及是不是正處於該狀態。
func fish_ability_state(fish: Dictionary) -> Dictionary:
	var ab: Dictionary = fish.get("ability", {}) as Dictionary
	return {
		"ghost": ab.has("ghost"),
		"ghost_active": fish_is_ghost(fish),
		"burst": ab.has("burst"),
		"burst_active": float(fish.get("burst_left", 0.0)) > 0.0,
		"bob": _num(ab, "bob", 0.0),
	}


## 能力特色的可讀描述（撈獲提示／圖鑑共用）。
func get_ability_text(fish: Dictionary) -> String:
	var ab: Dictionary = fish.get("ability", {}) as Dictionary
	var parts: Array[String] = []
	if ab.has("ghost"):
		parts.append("短暫隱形")
	if _num(ab, "bob", 0.0) > 10.0:
		parts.append("上下漂移")
	if ab.has("burst"):
		parts.append("間歇加速")
	var out := ""
	for i in parts.size():
		if i > 0:
			out += "、"
		out += parts[i]
	return out


## 圖鑑資料：每種魚的稀有度、提示線索、能力與跨系統素材標示。
func get_species_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f: Dictionary in fish_types:
		var rarity := str(f.get("rarity", "common"))
		var mats: Array[String] = []
		for m: Variant in (f.get("materials", []) as Array):
			if typeof(m) == TYPE_DICTIONARY:
				var md: Dictionary = m as Dictionary
				mats.append("%s(%s)" % [str(md.get("key", "")), str(md.get("use", ""))])
		out.append({
			"id": str(f.get("id", "")),
			"name": str(f.get("name", "")),
			"rarity": rarity,
			"rarity_name": get_rarity_name(rarity),
			"cue": str(get_rarity_cue(rarity).get("cue", "")),
			"ability": get_ability_text(f),
			"materials": mats,
			"discovered": discovered_species.has(str(f.get("id", ""))),
		})
	return out


func _type_def(type_id: String) -> Dictionary:
	for f: Dictionary in fish_types:
		if str(f.get("id", "")) == type_id:
			return f
	return {}


## materials 是 JSON 陣列（{key, amount, use}）；格式不對就忽略該筆。
func _read_materials(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item: Variant in (raw as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item as Dictionary
		if str(d.get("key", "")).is_empty():
			continue
		out.append({
			"key": str(d.get("key", "")),
			"amount": maxi(1, int(_num(d, "amount", 1.0))),
			"use": str(d.get("use", "")),
		})
	return out


# ============================================================================
# 魚叉 / 撒網
# ============================================================================

func get_spear_radius() -> float:
	return spear_base_radius + spear_radius_per_level * float(maxi(0, spear_level - 1)) \
		+ get_item_bonus("spear_radius")


## 魚叉實際飛行速度：只作用在 fire_spear 的投射物 speed。
## 不影響 FIRE_COOLDOWN、回收間隔或其他速度參數。
func get_spear_speed() -> float:
	return spear_travel_speed * (1.0 + get_item_bonus("spear_speed"))


## 魚叉本體長度（像素）：碰撞與繪圖共用同一條線段。
func get_spear_length() -> float:
	return 46.0 + 2.5 * float(maxi(0, spear_level - 1))


## 魚叉本體半粗度（像素）：線段判定的容差。
func get_spear_half_width() -> float:
	return 5.0 + 0.6 * float(maxi(0, spear_level - 1))


func get_net_radius() -> float:
	return net_base_radius + net_radius_per_level * float(maxi(0, net_level - 1)) \
		+ get_item_bonus("net_radius")


# ---------------------------------------------------------------------------
# 連擊（TASK 03-A）
#
# 規則（一次「有效操作」＝一次魚叉／一次撒網，各自結算一次）：
#   成功（捕到 >= 1 條）→ combo +1、失敗數歸零；多魚捕獲仍只算 1 次。
#   失敗 → 失敗數 +1；1～2 次保留 combo，達 max_failures（預設 3）立即歸零。
#   距上次有效操作達 idle_seconds（預設 10 秒）→ combo 與失敗數一起歸零。
#   無效點擊／工具切換／購買／開設定不算操作，也不刷新計時。
# 魚叉必須等命中或確定飛完（落空）才結算，擲出當下不判定失敗。
# ---------------------------------------------------------------------------

## 目前連擊數（UI／測試用）。
func get_combo() -> int:
	_tick_combo_idle()
	return combo_chain


func get_combo_failures() -> int:
	_tick_combo_idle()
	return combo_failures


## 是否已達成黃金時間門檻（實際效果由 TASK 03-B 接）。
func is_golden_ready() -> bool:
	return combo_golden_at > 0 and combo_chain >= combo_golden_at


## 連擊用的時鐘（真實秒）。
func _combo_clock() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## 閒置逾時：只在有連擊或有失敗數時才需要歸零，避免每幀白跑。
## 黃金時間期間由 _tick_golden 負責結束，這裡不動它（兩套計時分開管理）。
func _tick_combo_idle() -> void:
	if is_golden_active():
		return
	if combo_chain <= 0 and combo_failures <= 0:
		return
	if not _combo_has_op:
		return
	if _combo_clock() - _combo_last_ts < combo_idle_seconds:
		return
	combo_chain = 0
	combo_failures = 0
	_combo_hit_valid = false
	# 閒置逾時＝安靜收掉，不給位置（UI 不會噴任何特效）。
	combo_changed.emit(combo_chain, combo_failures, Vector2.ZERO)


# ---------------------------------------------------------------------------
# 黃金時間（TASK 03-B）：連擊第 golden_at 次成功即啟動，持續 golden_seconds；
# 每次成功把剩餘時間「重設」（不累加）；失敗 1～2 次不影響，第 3 次立即結束。
# 只作用於捕魚素材（fish）的 ×golden_yield_mult，不影響愛心幣等其他獎勵。
# 視覺／音效用 golden_started / golden_refreshed / golden_ended 三個訊號。
# ---------------------------------------------------------------------------

func is_golden_active() -> bool:
	return _golden_until > 0.0 and _combo_clock() < _golden_until


func golden_seconds_left() -> float:
	if _golden_until <= 0.0:
		return 0.0
	return maxf(0.0, _golden_until - _combo_clock())


## 下一次成功捕獲是否吃得到黃金倍率：
## 已在黃金時間內 → 有；否則若這一發剛好是第 golden_at 次成功 → 也有（本體也享 ×2）。
func _next_success_yield_mult() -> float:
	if is_golden_active():
		return golden_yield_mult
	if combo_golden_at > 0 and combo_chain + 1 == combo_golden_at:
		return golden_yield_mult
	return 1.0


func _fever_node() -> Node:
	return get_node_or_null("/root/FeverSystem")


func _start_golden() -> void:
	if golden_seconds <= 0.0:
		return
	_golden_until = _combo_clock() + golden_seconds
	_golden_max_combo = combo_chain
	var fever := _fever_node()
	if fever != null and fever.has_method("open_window"):
		fever.call("open_window", "fishing", golden_seconds)
	golden_started.emit(combo_chain, golden_seconds)


func _refresh_golden() -> void:
	if not is_golden_active():
		return
	# 重設不是累加：剩餘時間一律回到 golden_seconds。
	_golden_until = _combo_clock() + golden_seconds
	_golden_max_combo = maxi(_golden_max_combo, combo_chain)
	var fever := _fever_node()
	if fever != null and fever.has_method("refresh_window"):
		fever.call("refresh_window", "fishing", golden_seconds)
	golden_refreshed.emit(golden_seconds)


## 結束黃金時間並把連擊／失敗數一起歸零（自然逾時或第 3 次失敗都走這裡）。
func _end_golden(clear_combo: bool = true) -> void:
	if _golden_until <= 0.0:
		return
	var peak := maxi(_golden_max_combo, combo_chain)
	_golden_until = 0.0
	_golden_max_combo = 0
	var fever := _fever_node()
	if fever != null and fever.has_method("close_window"):
		fever.call("close_window", "fishing")
	if clear_combo:
		combo_chain = 0
		combo_failures = 0
		combo_changed.emit(combo_chain, combo_failures, Vector2.ZERO)
	golden_ended.emit(peak)


## 黃金時間自然結束檢查（每幀）。計時用真實秒，切頁／背景不會被凍結也不延長。
func _tick_golden() -> void:
	if _golden_until <= 0.0:
		return
	if _combo_clock() < _golden_until:
		return
	_end_golden(true)


## 一次有效操作的結算入口。caught＝本次捕獲條數（0 代表落空）。
## op_id 由操作發起時配發（投射物 id），同一個 op_id 只結算一次。
func _resolve_combo_op(op_id: int, caught: int, force_fail: bool = false) -> void:
	if op_id == _combo_last_op_id:
		return
	# 閒置逾時要先結算掉，否則「隔很久後第一發成功」會把舊連擊接上去。
	if _combo_has_op and _combo_clock() - _combo_last_ts >= combo_idle_seconds:
		combo_chain = 0
		combo_failures = 0
	_combo_last_op_id = op_id
	_combo_last_ts = _combo_clock()
	_combo_has_op = true
	var hit_pos := _combo_hit_pos if _combo_hit_valid else Vector2.ZERO
	_combo_hit_valid = false

	if not force_fail and caught > 0:
		combo_chain += 1
		combo_failures = 0
		combo_changed.emit(combo_chain, combo_failures, hit_pos)
		if is_golden_active():
			# 成功刷新：剩餘時間重設回滿，次數不限、倍率固定不疊乘。
			_refresh_golden()
		elif combo_chain == combo_golden_at and combo_golden_at > 0:
			golden_ready.emit(combo_chain)
			_start_golden()
		return

	combo_failures += 1
	if combo_failures >= combo_max_failures:
		# 第 3 次失敗：立即結束黃金時間並清空連擊。
		# 先走 _end_golden（它會回報本次達到的最高連擊），沒有黃金時間才自己清。
		if _golden_until > 0.0:
			_end_golden(true)
			return
		combo_chain = 0
		combo_failures = 0
	# 失敗／歸零一律不帶位置：UI 只會安靜收掉，不播誇張懲罰動畫。
	combo_changed.emit(combo_chain, combo_failures, Vector2.ZERO)


## 舊「累計 12 次 → 45 秒狂熱」的入口。
## TASK 03-B 起，漁港黃金時間改由連擊（第 7 次成功）驅動、固定 10 秒，
## 若繼續累計會與新規則同時開兩套窗口（45 秒＋10 秒、倍率互相重疊），
## 因此這裡保留函式與呼叫點、不再累計；其他玩法（礦山／農場／餐廳）不受影響。
func _charge_fever() -> void:
	pass


func can_fire_spear() -> Dictionary:
	if get_spear_count() < 1:
		return {"ok": false, "reason": "魚叉用完了（%d 秒後回 1 支）" % _seconds_per_spear()}
	if cooldown_left() > 0.0:
		# 冷卻不算「失敗」，UI 會直接吞掉這一發（不跳錯誤訊息、不扣魚叉）。
		return {"ok": false, "reason": "", "cooldown": true}
	return {"ok": true, "reason": ""}


## 距離下一發還能射多快（秒）。用真實時間，不吃 GameManager 的開發時間加速——
## 冷卻講的是「手指連點」的體感，不是遊戲內時鐘。
func cooldown_left() -> float:
	if _last_shot_at < 0.0:
		return 0.0
	var elapsed := float(Time.get_ticks_msec()) / 1000.0 - _last_shot_at
	return maxf(0.0, FIRE_COOLDOWN - elapsed)


func _seconds_per_spear() -> int:
	return int(ceil(1.0 / maxf(0.00001, _spear_per_second())))


func can_throw_net() -> Dictionary:
	if get_net_count() < 1:
		return {"ok": false, "reason": "魚網用完了（%d 分鐘後回 1 張）" % int(ceil(float(_seconds_per_net()) / 60.0))}
	return {"ok": true, "reason": ""}


func _seconds_per_net() -> int:
	return int(ceil(1.0 / maxf(0.00001, _net_per_second())))


## 魚叉射擊：扣一支，飛出去。命中在 _move_projectiles 判定。
func fire_spear(from_pos: Vector2, target_pos: Vector2) -> Dictionary:
	var check := can_fire_spear()
	if not bool(check.get("ok", false)):
		return check

	var dir := target_pos - from_pos
	if dir.length() < 1.0:
		dir = Vector2(0, -1)
	dir = dir.normalized()

	_last_shot_at = float(Time.get_ticks_msec()) / 1000.0
	spear_count = maxf(0.0, spear_count - 1.0)
	shots += 1
	_mercy_note_throw(from_pos, target_pos)
	spears_changed.emit(get_spear_count(), get_spear_max())

	var max_dist := maxf(240.0, field_size.length() * 1.05)
	projectiles.append({
		"kind": "spear",
		"id": _next_id,
		"pos": from_pos,
		"dir": dir,
		"speed": get_spear_speed(),
		"traveled": 0.0,
		"max_dist": max_dist,
		"radius": get_spear_radius(),
	})
	_next_id += 1
	return {"ok": true, "remaining": get_spear_count()}


## 撒網：扣一張，網子飛出去；碰到第一隻魚就在那裡張網（沒碰到就飛到落點張網）。
func throw_net(from_pos: Vector2, target_pos: Vector2) -> Dictionary:
	var check := can_throw_net()
	if not bool(check.get("ok", false)):
		return check

	var dir := target_pos - from_pos
	if dir.length() < 1.0:
		dir = Vector2(0, -1)
	dir = dir.normalized()
	var dist := from_pos.distance_to(target_pos)

	net_count = maxf(0.0, net_count - 1.0)
	shots += 1
	_mercy_note_throw(from_pos, target_pos)
	nets_changed.emit(get_net_count(), get_net_max())

	projectiles.append({
		"kind": "net",
		"id": _next_id,
		"pos": from_pos,
		"dir": dir,
		"speed": net_travel_speed,
		"traveled": 0.0,
		"max_dist": maxf(120.0, dist),
		# radius＝爆開後的捕獲半徑；hit_radius＝飛行中的碰撞判定。
		# 碰撞圈刻意做小：網子是一顆「網球」，碰到魚才炸開，
		# 不是一路用捕獲半徑掃過去（那樣幾乎必定命中，撒網就變成無腦武器）。
		"radius": get_net_radius(),
		"hit_radius": net_hit_radius,
	})
	_next_id += 1
	_charge_fever()
	return {"ok": true, "remaining": get_net_count()}


## 魚叉飛出去一直到碰到魚才結算，因此不能穿過魚。
func _move_projectiles(delta: float) -> void:
	if projectiles.is_empty():
		return
	var keep: Array[Dictionary] = []

	for proj: Dictionary in projectiles:
		var step := float(proj["speed"]) * delta
		proj["pos"] = (proj["pos"] as Vector2) + (proj["dir"] as Vector2) * step
		proj["traveled"] = float(proj["traveled"]) + step

		# 網子飛行時用小碰撞圈；魚叉改用本體線段（長度＋粗度）判定。
		if str(proj["kind"]) == "spear":
			var tip_pos: Vector2 = proj["pos"] as Vector2
			var tail_pos := tip_pos - (proj["dir"] as Vector2) * get_spear_length()
			var hit := _find_fish_on_segment(tail_pos, tip_pos, get_spear_half_width())
			if not hit.is_empty():
				_resolve_catch(hit, 1.0, tip_pos)
				_mercy_accumulate_hit()
				_charge_fever()
				# 連擊：魚叉命中才結算成功（擲出當下不判定）。
				_resolve_combo_op(int(proj["id"]), 1)
				continue
		else:
			var probe := float(proj.get("hit_radius", net_hit_radius))
			var net_hit := _find_fish_at(proj["pos"] as Vector2, probe)
			if not net_hit.is_empty():
				# 網子碰到第一隻魚 → 以「那隻魚」為圓心張網，整圈撈。
				_explode_net(fish_position(net_hit), float(proj["radius"]), int(proj["id"]))
				continue

		if float(proj["traveled"]) >= float(proj["max_dist"]):
			# 魚叉飛完沒碰到魚 → 這才是「確定落空」，在這裡才算連擊失敗。
			if str(proj["kind"]) == "spear":
				_resolve_combo_op(int(proj["id"]), 0)
			# 網子空著飛完 → 在落點張網（還是可能撈到東西）
			if str(proj["kind"]) == "net":
				_explode_net(proj["pos"] as Vector2, float(proj["radius"]), int(proj["id"]))
			continue
		keep.append(proj)

	projectiles = keep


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


## 魚叉線段判定：取每條活魚中心到線段的最短距離，回傳最近的一條。
func _find_fish_on_segment(tail_pos: Vector2, tip_pos: Vector2, half_width: float) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	for fish: Dictionary in alive:
		var center := fish_position(fish)
		var nearest := Geometry2D.get_closest_point_to_segment(center, tail_pos, tip_pos)
		var dist := center.distance_to(nearest)
		var reach := half_width + float(fish["size"]) * 0.55
		if dist <= reach and dist < best_dist:
			best_dist = dist
			best = fish
	return best


## 撒網張開：半徑內全抓，分數打折（避免撒網比射魚划算）。
func _explode_net(center: Vector2, radius: float, op_id: int = -1) -> Dictionary:
	var caught: Array[Dictionary] = []
	for fish: Dictionary in alive:
		if fish_position(fish).distance_to(center) <= radius + float(fish["size"]) * 0.5:
			caught.append(fish)

	var gained_total: Dictionary = {}
	var total := 0
	for fish: Dictionary in caught:
		var r := _resolve_catch(fish, net_score_factor, fish_position(fish))
		total += int(r.get("score", 0))
		var g: Dictionary = r.get("gained", {}) as Dictionary
		for key: Variant in g.keys():
			gained_total[str(key)] = int(gained_total.get(str(key), 0)) + int(g[key])
	# 每條魚各自飄一個小分數，再加一個「整網合計」；只飄單魚的話，
	# 一網八條會疊在同一點看不出總共賺多少。
	net_resolved.emit(center, radius, caught.size(), total)
	if caught.size() > 0:
		_mercy_accumulate_hit()
	_track_net_achievement(caught.size())
	# 連擊：一次撒網只結算一次，不管撈到幾條（多魚仍算 1）。
	if op_id >= 0:
		_resolve_combo_op(op_id, caught.size())
	return {"caught": caught.size(), "gained": gained_total, "score": total}


## 彩蛋成就：連續 5 次撒網全空。
## 空網累加、有貨歸零；撈到 1 條以上就代表不是空網。
func _track_net_achievement(caught_count: int) -> void:
	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		return
	if caught_count > 0:
		ach.call("bump", "empty_net_streak", 0, true)
		return
	ach.call("bump", "empty_net_streak", 1)


## 結算一條魚：加分、圖鑑、掉落、移除。
func _resolve_catch(fish: Dictionary, score_factor: float, at: Vector2) -> Dictionary:
	# 連擊特效的落點：這一發第一個被打到的位置（多魚時就只用第一個）。
	if not _combo_hit_valid:
		_combo_hit_pos = at
		_combo_hit_valid = true
	hits += 1
	var gained_score := int(round(float(fish_score(fish)) * score_factor))
	score += gained_score
	total_score_earned += gained_score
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
		gained[str(key)] = amount

	# 魚種定義（JSON）先取出來：下面的幸運魚與稀有獎勵都要看它，
	# 避免同一隻魚被「幸運魚」與「魚種獎勵」各發一次愛心幣／魚叉。
	var type_def := _type_def(type_id)
	var type_has_hearts := int(type_def.get("heart_max", 0)) > 0

	# 特殊魚：抓到必定掉愛心幣（這是牠唯一的產出，也是打牠的理由）。
	if bool(fish.get("special", false)):
		var hearts := _rng.randi_range(special_heart_min, special_heart_max)
		gained["heart_coins"] = int(gained.get("heart_coins", 0)) + hearts

	# 魚王（最終階級）：三層獎勵。
	#   (1) 首次釣獲：圖鑑永久屬性 + 專屬徽章（只給一次）
	#   (2) 跨系統高階關鍵材料（餐廳／突破）
	#   (3) 大量 fish + 15~30 愛心幣 + 魚叉補給
	var is_king := bool(fish.get("king", false)) or type_id == king_id
	var first_king_catch := false
	if is_king:
		_ensure_king_day()
		king_caught_today += 1
		king_cd_until = _now() + king_cooldown_seconds

		first_king_catch = not king_badge_owned
		if first_king_catch:
			king_badge_owned = true
			if _gm != null and not king_first_permanent.is_empty():
				_gm.call("add_permanent_stats", king_first_permanent.duplicate())
			if _gm != null:
				_gm.call("mark_dirty")

		for m: Variant in king_materials:
			if typeof(m) != TYPE_DICTIONARY:
				continue
			var md: Dictionary = m as Dictionary
			var mkey := str(md.get("key", ""))
			if mkey.is_empty():
				continue
			var mamt := maxi(1, int(md.get("amount", 1)))
			# 首次釣獲材料加倍，呼應「初次圖鑑永久加成」。
			if first_king_catch:
				mamt *= 2
			gained[mkey] = int(gained.get(mkey, 0)) + mamt

		gained["fish"] = int(gained.get("fish", 0)) \
			+ _rng.randi_range(king_fish_min, king_fish_max)
		gained["heart_coins"] = int(gained.get("heart_coins", 0)) \
			+ _rng.randi_range(king_heart_min, king_heart_max)
		if not king_scale_id.is_empty() and king_scale_amount > 0:
			gained[king_scale_id] = int(gained.get(king_scale_id, 0)) + king_scale_amount
		if king_spear_bonus > 0:
			spear_count += float(king_spear_bonus)
			spears_changed.emit(get_spear_count(), get_spear_max())

	# 幸運魚（黃金錦鯉／深海巨魷）：低機率出現，額外給高階餐廳素材或 1~2 愛心幣，
	# 並補 3 支魚叉。補魚叉只有手動命中才算（撒網也吃，但要讓玩家有驚喜感）。
	var is_lucky := false
	if lucky_ids.has(type_id) and not type_has_hearts:
		is_lucky = true
		var hearts2 := _rng.randi_range(lucky_heart_min, lucky_heart_max)
		gained["heart_coins"] = int(gained.get("heart_coins", 0)) + hearts2
		if not lucky_materials.is_empty():
			var pick: Dictionary = lucky_materials[_rng.randi_range(0, lucky_materials.size() - 1)]
			var mkey := str(pick.get("key", ""))
			var mamt := maxi(1, int(pick.get("amount", 1)))
			if not mkey.is_empty():
				gained[mkey] = int(gained.get(mkey, 0)) + mamt
		if lucky_spear_bonus > 0:
			spear_count = minf(float(get_spear_max()), spear_count + float(lucky_spear_bonus))
			spears_changed.emit(get_spear_count(), get_spear_max())

	# 稀有魚種獎勵：依 JSON 的 heart_min~max 給愛心幣，並掉跨系統連動素材
	# （餐廳 / 突破用），高階另補魚叉。數值全在 data/fishing.json，程式不寫死。
	if not type_def.is_empty():
		var hmin := int(type_def.get("heart_min", 0))
		var hmax := int(type_def.get("heart_max", 0))
		if hmax >= hmin and hmax > 0:
			var hearts3 := _rng.randi_range(hmin, hmax)
			if hearts3 > 0:
				gained["heart_coins"] = int(gained.get("heart_coins", 0)) + hearts3
		var mats: Array = type_def.get("materials", []) as Array
		for m: Variant in mats:
			if typeof(m) != TYPE_DICTIONARY:
				continue
			var md: Dictionary = m as Dictionary
			var mkey := str(md.get("key", ""))
			if mkey.is_empty():
				continue
			gained[mkey] = int(gained.get(mkey, 0)) + maxi(1, int(md.get("amount", 1)))
		var bonus_spear := int(type_def.get("spear_bonus", 0))
		if bonus_spear > 0:
			spear_count = minf(float(get_spear_max()), spear_count + float(bonus_spear))
			spears_changed.emit(get_spear_count(), get_spear_max())

	# 稀有掉落：遠距離的大魚才吃得到（魚叉或撒網都會擲，撒網機率打折）。
	var rare := _roll_rare_drops(fish, at, score_factor < 1.0)
	_apply_gain(gained)
	for key: Variant in rare.keys():
		gained[str(key)] = int(gained.get(str(key), 0)) + int(rare[key])
	if not gained.has("fish"):
		gained["fish"] = 0
	total_fish_caught += int(gained.get("fish", 0))
	var ach_fish := get_node_or_null("/root/AchievementSystem")
	if ach_fish != null and int(gained.get("fish", 0)) > 0:
		ach_fish.call("bump", "fish_caught", int(gained.get("fish", 0)))
	total_changed.emit(total_fish_caught, total_score_earned)

	var remaining: Array[Dictionary] = []
	for other: Dictionary in alive:
		if int(other["id"]) != int(fish["id"]):
			remaining.append(other)
	alive = remaining

	var report := fish.duplicate(true)
	report["popup_pos"] = at
	report["popup_score"] = gained_score
	# 撈獲提示要能直接顯示稀有度與能力特色（UI 讀這兩個欄位，不必再查表）。
	report["rarity_label"] = get_rarity_name(str(fish.get("rarity", "common")))
	report["ability_text"] = get_ability_text(fish)
	if is_lucky:
		report["lucky"] = true
		report["lucky_bonus"] = {"heart_coins": int(gained.get("heart_coins", 0)),
			"spears": lucky_spear_bonus}
	if is_king:
		report["king"] = true
		report["king_first"] = first_king_catch
		report["king_badge"] = king_first_badge.duplicate()
		report["king_status"] = get_king_status()
		fish_king_caught.emit(report, gained)
	fish_shot.emit(report, gained)
	if _gm != null:
		_gm.call("mark_dirty")
	return {"fish": fish, "gained": gained, "score": gained_score, "report": report}


## 漁港稀有掉落（深海魚油／黃金魚鱗）。
## 只有大魚有機會；距離越遠（正規化 0~1）機率越高；撒網命中機率打折。
func _roll_rare_drops(fish: Dictionary, at: Vector2, via_net: bool) -> Dictionary:
	var table := get_node_or_null("/root/RareDropTable")
	if table == null:
		return {}

	var big := str(fish.get("size_class", "")) == "big"
	if not big:
		return {}

	# 距離正規化：以池塘對角線為滿分，越遠越會噴。
	var span := maxf(1.0, field_size.length())
	var norm := clampf(_muzzle().distance_to(at) / span, 0.0, 1.0)

	var drops: Dictionary = table.call("roll", "fishing", {
		"big": true,
		"distance": norm,
		"net": via_net,
	}) as Dictionary
	if drops.is_empty():
		return {}

	var out: Dictionary = {}
	for key: Variant in drops.keys():
		_gm.call("add_resource_from", "fishing", str(key), int(drops[key]))
		out[str(key)] = int(drops[key])
	return out


func _apply_gain(gained: Dictionary) -> void:
	if _gm == null:
		return
	# 職業（冒險工匠）後場產出加成：魚獲量同樣吃得到。
	var mult := 1.0
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("get_backfield_mult"):
		mult = float(slime.call("get_backfield_mult"))
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("get_stat_modifiers"):
		var cm: Dictionary = codex.call("get_stat_modifiers") as Dictionary
		mult *= 1.0 + _num(cm, "fish_yield_percent", 0.0)
	# 黃金時間素材倍率（TASK 03-B）：只作用在 fish，愛心幣等其他獎勵不動。
	# 取用「下一次成功」的倍率：第 golden_at 次捕獲本身也吃 ×2。
	var golden_mult := _next_success_yield_mult()
	# 漁港只產魚，其他一律交給 ResourceDB 擋。
	for key: Variant in gained.keys():
		var amount := int(gained[key])
		if mult > 1.0:
			amount = int(round(float(amount) * mult))
		if str(key) == "fish" and golden_mult > 1.0:
			amount = int(round(float(amount) * golden_mult))
		_gm.call("add_resource_from", "fishing", str(key), amount)


# ============================================================================
# 升級（只改子彈大小）
# ============================================================================

## names 是 JSON 陣列；型別不對就當作沒有（UI 會退回等級文字）。
func _read_names(cfg: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = cfg.get("names", [])
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item: Variant in (raw as Array):
		var text := str(item).strip_edges()
		if not text.is_empty():
			out.append(text)
	return out


## 第 level 級該叫什麼。名稱數量少於等級時，最後一個名字一路用到滿級。
func _name_for_level(names: Array[String], level: int, max_level: int, fallback: String) -> String:
	if names.is_empty():
		return "%s Lv.%d" % [fallback, level]
	var span := maxf(1.0, float(max_level) / float(names.size()))
	var idx := int(floor(float(maxi(1, level) - 1) / span))
	return names[clampi(idx, 0, names.size() - 1)]


func get_spear_name() -> String:
	return _name_for_level(spear_names, spear_level, spear_max_level, "魚叉")


func get_net_name() -> String:
	return _name_for_level(net_names, net_level, net_max_level, "魚網")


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
	spear_changed.emit(spear_level, get_spear_radius(), get_spear_speed())
	return {"ok": true, "level": spear_level}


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
	net_changed.emit(net_level, get_net_radius())
	return {"ok": true, "level": net_level}


# ============================================================================
# 魚簍（離線自動捕魚）
# ============================================================================

func get_auto_rate_per_hour() -> Dictionary:
	if not auto_enabled or auto_base_fish_per_hour <= 0.0:
		return {}
	var mult := 1.0 + auto_net_yield_bonus_per_level * float(maxi(0, auto_net_level - 1))
	mult *= _auto_privilege_mult()
	var fish_per_hour := int(round(auto_base_fish_per_hour * mult))
	var gold_per_hour := int(round(auto_gold_per_hour))
	var out: Dictionary = {}
	if fish_per_hour > 0:
		out["fish"] = fish_per_hour
	if gold_per_hour > 0:
		out["gold"] = gold_per_hour
	return out


## 自動作業分級倍率（免費 1.0／特權 6.0）。
func _auto_privilege_mult() -> float:
	var priv := get_node_or_null("/root/AutoPrivilegeSystem")
	if priv == null:
		return 1.0
	return float(priv.call("auto_speed_multiplier"))


func get_auto_net_interval() -> float:
	var interval := auto_net_base_interval * pow(auto_net_interval_decay, float(maxi(0, auto_net_level - 1)))
	return maxf(auto_net_min_interval, interval)


func get_auto_net_upgrade_cost() -> Dictionary:
	var cost: Dictionary = {}
	var factor := pow(auto_net_cost_growth, float(maxi(0, auto_net_level - 1)))
	for key: Variant in auto_net_base_cost.keys():
		cost[str(key)] = int(round(_num(auto_net_base_cost, key, 0.0) * factor))
	return cost


func can_upgrade_auto_net() -> Dictionary:
	if auto_net_level >= auto_net_max_level:
		return {"ok": false, "reason": "魚簍已滿級"}
	var cost := get_auto_net_upgrade_cost()
	if _gm != null and not bool(_gm.call("has_resources", cost)):
		return {"ok": false, "reason": "資源不足", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func upgrade_auto_net() -> Dictionary:
	var check := can_upgrade_auto_net()
	if not bool(check.get("ok", false)):
		return check
	var cost: Dictionary = check.get("cost", {})
	for key: Variant in cost.keys():
		if not bool(_gm.call("spend_resource", str(key), int(cost[key]))):
			return {"ok": false, "reason": "資源不足"}
	auto_net_level += 1
	_gm.call("mark_dirty")
	auto_progress_changed.emit(get_auto_pending(), get_auto_rate_per_hour())
	return {"ok": true, "level": auto_net_level}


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
	if _gm != null:
		_gm.call("mark_dirty")
	auto_progress_changed.emit({}, get_auto_rate_per_hour())
	return {"ok": true, "gained": pending}


## 離線結算：回充兩個池子 + 魚簍收穫。
func process_offline_time(elapsed_seconds: float) -> Dictionary:
	if elapsed_seconds <= 0.0:
		return {}
	_refill(elapsed_seconds)

	var out: Dictionary = {}
	# 圖鑑套裝的產出加成：離線也要吃，否則「掛機」反而比手動少。
	var codex_mult := 1.0
	if _gm != null and _gm.has_method("codex_yield_mult"):
		codex_mult = float(_gm.call("codex_yield_mult", "fish"))
	# 自動作業分級：離線套用與否由 privilege 決定（免費版預設仍給基礎產出）。
	if auto_enabled and _offline_auto_allowed():
		var rate := get_auto_rate_per_hour()
		var hours := minf(elapsed_seconds / 3600.0, auto_cap_hours)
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
# 圖鑑
# ============================================================================

func get_species_progress() -> Dictionary:
	return {
		"discovered": discovered_species.size(),
		"total": fish_types.size(),
		"ids": discovered_species.keys(),
	}


func has_discovered(fish_id: String) -> bool:
	return discovered_species.has(fish_id)


func get_total_fish_caught() -> int:
	return total_fish_caught


func get_total_score() -> int:
	return total_score_earned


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

	spear_level = clampi(int(_num(section, "spear_level", float(spear_level))), 1, spear_max_level)
	net_level = clampi(int(_num(section, "net_level", float(net_level))), 1, net_max_level)
	auto_net_level = clampi(int(_num(section, "auto_net_level", float(auto_net_level))), 1, auto_net_max_level)
	total_fish_caught = maxi(0, int(_num(section, "total_fish", 0.0)))
	total_score_earned = maxi(0, int(_num(section, "total_score", 0.0)))

	# 付費道具：只認設定檔裡還存在的 id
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

	discovered_species.clear()
	var saved_species: Variant = section.get("species", [])
	if typeof(saved_species) == TYPE_ARRAY:
		for item: Variant in (saved_species as Array):
			var fish_id := str(item)
			if not fish_id.is_empty():
				discovered_species[fish_id] = true

	var cap_s := float(get_spear_max())
	var cap_n := float(get_net_max())
	refill_bought_today = maxi(0, int(_num(section, "refill_bought", 0.0)))
	net_refill_bought = maxi(0, int(_num(section, "net_refill_bought", 0.0)))
	refill_day_id = str(section.get("refill_day", ""))
	king_badge_owned = bool(section.get("king_badge", false))
	king_caught_today = maxi(0, int(_num(section, "king_caught_today", 0.0)))
	king_day_id = str(section.get("king_day", ""))
	king_cd_until = _num(section, "king_cd_until", 0.0)
	king_pity = clampi(int(_num(section, "king_pity", 0.0)), 0, king_mercy_shots)
	# 上限只限制自動回充；超買的數量（例如 28/20）要原樣保留，不能讀檔時被截掉。
	spear_count = maxf(0.0, _num(section, "spear", cap_s))
	net_count = maxf(0.0, _num(section, "net", cap_n))

	# 離線：魚叉／魚網照時間回充（上限就是滿池）。
	var now := _now()
	var saved_ts := _num(section, "ts", now)
	var offline := clampf(now - saved_ts, 0.0, 86400.0 * 30.0) if saved_ts > 0.0 else 0.0
	if offline > 0.0:
		# 只在未滿時回充，避免離線結算把超買的魚叉壓回上限。
		if spear_count < cap_s:
			spear_count = minf(cap_s, spear_count + offline * _spear_per_second())
		if net_count < cap_n:
			net_count = minf(cap_n, net_count + offline * _net_per_second())
	_ref_ts = now

	auto_last_ts = _num(section, "auto_ts", now)
	if auto_last_ts <= 0.0:
		auto_last_ts = now

	spears_changed.emit(get_spear_count(), get_spear_max())
	nets_changed.emit(get_net_count(), get_net_max())
	spear_changed.emit(spear_level, get_spear_radius(), get_spear_speed())
	net_changed.emit(net_level, get_net_radius())


func _push_save_section() -> void:
	if _gm == null:
		return
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"spear": spear_count,
		"refill_bought": refill_bought_today,
		"net_refill_bought": net_refill_bought,
		"refill_day": refill_day_id,
		"king_badge": king_badge_owned,
		"king_caught_today": king_caught_today,
		"king_day": king_day_id,
		"king_cd_until": king_cd_until,
		"king_pity": king_pity,
		"net": net_count,
		"ts": _now(),
		"species": discovered_species.keys(),
		"spear_level": spear_level,
		"net_level": net_level,
		"auto_net_level": auto_net_level,
		"auto_ts": auto_last_ts,
		"total_fish": total_fish_caught,
		"total_score": total_score_earned,
		"items": item_owned,
	})


# ============================================================================
# 小工具
# ============================================================================

func _now() -> float:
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
