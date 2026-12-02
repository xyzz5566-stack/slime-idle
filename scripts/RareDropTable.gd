extends Node

## ============================================================================
## RareDropTable.gd — 跨系統稀有掉落物（Autoload）
##
## 為什麼要集中一支：四個玩法都要「機率掉稀有物」，若各自寫死機率，
## 之後��整平衡就得改四個地方，而且很容易漏掉掃蕩／撒網這類折扣規則。
##
## 數值全部來自 res://data/rare_drops.json；本檔只負責擲骰。
## 掉落物本身仍是 ResourceDB 的資源（domain 對應各玩法），
## 發放一律走 GameManager.add_resource_from()，越界會被擋下來。
##
## 使用方式：
##   var drops := RareDropTable.roll("fishing", {"big": true, "distance": 0.9, "net": true})
##   for id in drops.keys(): gm.add_resource_from("fishing", id, drops[id])
## ============================================================================

const CONFIG_PATH: String = "res://data/rare_drops.json"

var _config: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_load_config()


func _load_config() -> void:
	_config.clear()
	if not FileAccess.file_exists(CONFIG_PATH):
		push_warning("RareDropTable: 找不到 %s，稀有掉落停用。" % CONFIG_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("RareDropTable: %s 解析失敗。" % CONFIG_PATH)
		return
	_config = parsed as Dictionary


## 有沒有這組設定（測試／UI 用）。
func has_section(section: String) -> bool:
	var value: Variant = _config.get(section, null)
	return typeof(value) == TYPE_DICTIONARY


## 擲一輪稀有掉落。context 支援的欄位：
##   boss      : bool   戰鬥：是否 Boss 關
##   sweep     : bool   戰鬥：是否掃蕩（機率打折）
##   big       : bool   釣魚：是否大魚
##   distance  : float  釣魚：離槍口的正規化距離 0~1
##   net       : bool   釣魚：是否撒網命中
##   depth     : int    挖礦：目前深度
##   special   : bool   挖礦：這次是否炸到深層特殊岩塊
##   level     : int    農場：該作物的等級（每 5 級加一點機率）
##   extra_chance : float 農場：額外加給（作物等級節點）
## 回傳 {resource_id: amount}，沒中就是空字典。
func roll(section: String, context: Dictionary = {}) -> Dictionary:
	var cfg: Variant = _config.get(section, {})
	if typeof(cfg) != TYPE_DICTIONARY:
		return {}
	var rules: Dictionary = cfg as Dictionary

	# 玩法專屬的前置條件
	if section == "battle" and bool(context.get("sweep", false)):
		pass
	if section == "mining":
		var min_depth := int(rules.get("min_depth", 0))
		if not bool(context.get("special", false)):
			return {}
		if int(context.get("depth", 0)) < min_depth:
			return {}

	var drops: Variant = rules.get("drops", {})
	if typeof(drops) != TYPE_DICTIONARY:
		return {}

	var scale := 1.0
	var flat_bonus := 0.0

	match section:
		"battle":
			if bool(context.get("boss", false)):
				scale *= float(rules.get("boss_multiplier", 1.0))
			if bool(context.get("sweep", false)):
				scale *= float(rules.get("sweep_scale", 1.0))
		"fishing":
			if bool(context.get("net", false)):
				scale *= float(rules.get("net_scale", 1.0))
			if bool(context.get("big", false)):
				var far := clampf(float(context.get("distance", 0.0)), 0.0, 1.0)
				scale *= 1.0 + float(rules.get("far_bonus", 0.0)) * far
		"homestead":
			flat_bonus = maxf(0.0, float(context.get("extra_chance", 0.0)))

	var out: Dictionary = {}
	for raw_id: Variant in (drops as Dictionary).keys():
		var id := str(raw_id)
		var entry: Variant = (drops as Dictionary)[raw_id]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = entry

		if bool(e.get("only_big", false)) and not bool(context.get("big", false)):
			continue

		var chance := maxf(0.0, _num(e, "chance", 0.0)) * scale + flat_bonus
		if chance <= 0.0:
			continue
		if _rng.randf() >= clampf(chance, 0.0, 1.0):
			continue

		var lo := maxi(1, int(_num(e, "min", 1.0)))
		var hi := maxi(lo, int(_num(e, "max", float(lo))))
		out[id] = _rng.randi_range(lo, hi)
	return out


## 這個玩法認定的「特殊岩塊」清單（挖礦用；其他玩法回空陣列）。
func special_cells(section: String) -> Array[String]:
	var out: Array[String] = []
	var cfg: Variant = _config.get(section, {})
	if typeof(cfg) != TYPE_DICTIONARY:
		return out
	var raw: Variant = (cfg as Dictionary).get("special_cells", [])
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item: Variant in (raw as Array):
		out.append(str(item))
	return out


## 只查「這個玩法會掉哪些稀有物」（UI 說明用，不擲骰）。
func ids_for(section: String) -> Array[String]:
	var out: Array[String] = []
	var cfg: Variant = _config.get(section, {})
	if typeof(cfg) != TYPE_DICTIONARY:
		return out
	var drops: Variant = (cfg as Dictionary).get("drops", {})
	if typeof(drops) != TYPE_DICTIONARY:
		return out
	for key: Variant in (drops as Dictionary).keys():
		out.append(str(key))
	return out


func _num(source: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = source.get(key, fallback)
	match typeof(value):
		TYPE_FLOAT, TYPE_INT:
			return float(value)
	return fallback
