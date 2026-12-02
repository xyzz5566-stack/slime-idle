extends Node

## ============================================================================
## ResourceDB.gd — 資源註冊表的唯一入口（Autoload）
##
## 為什麼要這一層：
##   原本資源是誰想加就加（GameManager 寫死 6 個 key、每個系統各自 add_resource），
##   結果釣魚掛機會噴 stage_drops、挖礦副產物會給魚和農作、戰鬥掉「關卡掉落物」
##   這種誰都不是的東西。玩家看到「打怪掉農作」只會覺得遊戲沒邏輯。
##
## 設計：
##   1. 資源定義只在 data/resources.json；改數值不用碰程式。
##   2. 每個資源屬於一個 domain（產地）。系統要產出前先問 can_produce()，
##      越界在開發時 push_warning，正式版仍允許（避免卡死存檔遷移）。
##   3. 金幣唯一來源是戰鬥；其他資源本身不能當錢用，只能依 sell_price 賣給市集。
##   3. GameManager 的 inventory 由本表建立，不再寫死 key。
##
## Autoload 順序：必須排在 GameManager 之前（GameManager 要跟它拿資源清單）。
## ============================================================================

const RESOURCES_PATH: String = "res://data/resources.json"
const RULES_PATH: String = "res://data/resource_rules.json"

signal registry_loaded()

## id -> 定義
var definitions: Dictionary = {}
## 依 JSON 順序，UI 照這個順序排
var order: Array[String] = []
## domain -> [resource id]
var by_domain: Dictionary = {}
## system id -> [resource id]
var producers: Dictionary = {}
## 舊 key -> {new_key: ratio}（存檔遷移用）
var legacy_map: Dictionary = {}

var _loaded: bool = false


func _ready() -> void:
	_load()
	_loaded = true
	registry_loaded.emit()


func _load() -> void:
	definitions.clear()
	order.clear()
	by_domain.clear()

	var config := _read_json(RESOURCES_PATH)
	var list: Variant = config.get("resources", [])
	if typeof(list) != TYPE_ARRAY or (list as Array).is_empty():
		push_warning("ResourceDB: %s 不可用，改用內建備援表。" % RESOURCES_PATH)
		list = _fallback_list()

	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item
		var id := str(entry.get("id", ""))
		if id.is_empty() or definitions.has(id):
			continue
		var domain := str(entry.get("domain", "common"))
		definitions[id] = {
			"id": id,
			"name": str(entry.get("name", id)),
			"short": str(entry.get("short", entry.get("name", id))),
			"domain": domain,
			"color": str(entry.get("color", "#ffffff")),
			"show_in_bar": bool(entry.get("show_in_bar", true)),
			"sell_price": maxi(0, int(entry.get("sell_price", 0))),
			# 圖示路徑是預留欄位：美術把檔案丟到這個路徑就會自動套用，
			# 沒有檔案時 UI 走內建色塊／文字，不算錯誤。
			"icon": str(entry.get("icon", "")),
		}
		order.append(id)
		if not by_domain.has(domain):
			by_domain[domain] = []
		(by_domain[domain] as Array).append(id)

	legacy_map.clear()
	var legacy: Variant = config.get("legacy_map", {})
	if typeof(legacy) == TYPE_DICTIONARY:
		for old_key: Variant in (legacy as Dictionary).keys():
			if str(old_key).begins_with("_"):
				continue
			var target: Variant = (legacy as Dictionary)[old_key]
			if typeof(target) == TYPE_DICTIONARY:
				legacy_map[str(old_key)] = (target as Dictionary).duplicate(true)

	_load_rules()


func _load_rules() -> void:
	producers.clear()
	var rules := _read_json(RULES_PATH)
	var map: Variant = rules.get("producers", {})
	if typeof(map) == TYPE_DICTIONARY:
		for system_id: Variant in (map as Dictionary).keys():
			if str(system_id).begins_with("_"):
				continue
			var keys: Variant = (map as Dictionary)[system_id]
			if typeof(keys) != TYPE_ARRAY:
				continue
			var clean: Array[String] = []
			for k: Variant in (keys as Array):
				clean.append(str(k))
			producers[str(system_id)] = clean

	if producers.is_empty():
		# 沒有規則檔就從 domain 推：domain 本身也能當 system id 用。
		for domain: Variant in by_domain.keys():
			producers[str(domain)] = (by_domain[domain] as Array).duplicate()


func _fallback_list() -> Array:
	return [
		{"id": "gold", "name": "金幣", "short": "金幣", "domain": "common"},
		{"id": "ore", "name": "礦石", "short": "礦石", "domain": "mining"},
		{"id": "fish", "name": "魚獲", "short": "魚", "domain": "fishing"},
		{"id": "crops", "name": "農作物", "short": "農作", "domain": "homestead"},
		{"id": "meat", "name": "肉類", "short": "肉", "domain": "battle"},
		{"id": "leather", "name": "皮革", "short": "皮革", "domain": "battle"},
		{"id": "honor", "name": "領地榮譽", "short": "榮譽", "domain": "territory"},
		{"id": "heart_coins", "name": "愛心幣", "short": "愛心", "domain": "meta"},
	]


# ============================================================================
# 查詢
# ============================================================================

func is_loaded() -> bool:
	return _loaded


func all_ids() -> Array[String]:
	return order.duplicate()


func has(id: String) -> bool:
	return definitions.has(id)


func get_definition(id: String) -> Dictionary:
	var value: Variant = definitions.get(id, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return (value as Dictionary).duplicate(true)


func name_of(id: String) -> String:
	return str((definitions.get(id, {}) as Dictionary).get("name", id))


func short_name(id: String) -> String:
	var d: Dictionary = definitions.get(id, {}) as Dictionary
	return str(d.get("short", d.get("name", id)))


func color_of(id: String) -> Color:
	var text := str((definitions.get(id, {}) as Dictionary).get("color", ""))
	if text.is_empty():
		return Color.WHITE
	return Color(text)


func domain_of(id: String) -> String:
	return str((definitions.get(id, {}) as Dictionary).get("domain", ""))


## 資源圖示路徑（可能為空字串）；檔案不存在時呼叫端應退回色塊。
func icon_of(id: String) -> String:
	return str((definitions.get(id, {}) as Dictionary).get("icon", ""))


## 這個資源在市集一單位能換多少金幣。0 = 不可賣（金幣本身、榮譽、愛心幣）。
func sell_price_of(id: String) -> int:
	return maxi(0, int((definitions.get(id, {}) as Dictionary).get("sell_price", 0)))


## 可以賣的資源（sell_price > 0），依 JSON 順序。
func sellable_ids() -> Array[String]:
	var out: Array[String] = []
	for id in order:
		if sell_price_of(id) > 0:
			out.append(id)
	return out


## 資源列要顯示哪些（依 JSON 順序）。
func bar_ids() -> Array[String]:
	var out: Array[String] = []
	for id in order:
		if bool((definitions[id] as Dictionary).get("show_in_bar", true)):
			out.append(id)
	return out


## 某個 domain 底下的資源（例：battle → [meat, leather]）。
func ids_in_domain(domain: String) -> Array[String]:
	var value: Variant = by_domain.get(domain, [])
	if typeof(value) != TYPE_ARRAY:
		return []
	var out: Array[String] = []
	for k: Variant in (value as Array):
		out.append(str(k))
	return out


## 某個系統可以產出哪些資源。
func producible(system_id: String) -> Array[String]:
	var value: Variant = producers.get(system_id, [])
	if typeof(value) != TYPE_ARRAY:
		return []
	var out: Array[String] = []
	for k: Variant in (value as Array):
		out.append(str(k))
	return out


func can_produce(system_id: String, resource_id: String) -> bool:
	# 金幣只有戰鬥會掉；釣魚／挖礦／家園／烹飪只能靠賣東西換錢。
	var allowed := producible(system_id)
	if allowed.is_empty():
		# 沒登記的系統不阻擋（舊系統相容），但會 push_warning 方便發現漏登記。
		return true
	return allowed.has(resource_id)


## 把一個系統想發的獎勵過濾成「它真的可以產出的」。
## source_id 省略時只做「已知資源」過濾。
func filter_for(system_id: String, gains: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in gains.keys():
		var id := str(key)
		if not definitions.has(id):
			push_warning("ResourceDB: 未知資源 %s（來自 %s），已忽略。" % [id, system_id])
			continue
		if not can_produce(system_id, id):
			push_warning("ResourceDB: %s 不該產出 %s，已忽略。" % [system_id, id])
			continue
		var amount := int(gains[key])
		if amount > 0:
			out[id] = amount
	return out


## 舊存檔遷移：stage_drops → meat/leather。
func migrate_legacy(inventory: Dictionary) -> Dictionary:
	var out := inventory.duplicate(true)
	for old_key: Variant in legacy_map.keys():
		var amount := int(out.get(str(old_key), 0))
		if amount <= 0:
			out.erase(str(old_key))
			continue
		var targets: Dictionary = legacy_map[old_key] as Dictionary
		var remaining := amount
		var keys: Array = targets.keys()
		for i in range(keys.size()):
			var target_id := str(keys[i])
			var ratio := float(targets[keys[i]])
			var share := int(round(float(amount) * ratio))
			if i == keys.size() - 1:
				share = remaining
			share = mini(share, remaining)
			if share > 0 and definitions.has(target_id):
				out[target_id] = int(out.get(target_id, 0)) + share
				remaining -= share
		out.erase(str(old_key))
	return out


# ============================================================================
# 小工具
# ============================================================================

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("ResourceDB: 無法讀取 %s（錯誤碼 %d）" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ResourceDB: %s 格式錯誤" % path)
		return {}
	return parsed as Dictionary
