class_name ResourceNames
extends RefCounted

## ============================================================================
## ResourceNames.gd — 資源 key → 中文名稱
##
## 為什麼要集中：這個對照表原本在 UIRoot、HomePage、StagePage、CookPage、
## CosmeticPage 各複製了一份，而且彼此不一致（「魚」/「魚類」、「農作」/「農作物」）。
## 玩家在冒險頁看到「魚 +2」、切到烹飪頁看到「魚類×5」，會以為是兩種東西。
##
## 現在名稱的唯一真相是 data/resources.json（經 ResourceDB）。
## 本檔保留 static API，讓既有呼叫端不用改；沒有 ResourceDB 時退回內建表。
## ============================================================================

const FALLBACK_FULL: Dictionary = {
	"gold": "金幣",
	"ore": "礦石",
	"fish": "魚獲",
	"crops": "農作物",
	"meat": "肉類",
	"leather": "皮革",
	"honor": "領地榮譽",
	"heart_coins": "愛心幣",
}

const FALLBACK_SHORT: Dictionary = {
	"gold": "金幣",
	"ore": "礦石",
	"fish": "魚",
	"crops": "農作",
	"meat": "肉",
	"leather": "皮革",
	"honor": "榮譽",
	"heart_coins": "愛心",
}

## 舊專案引用的常數名，保留以免既有程式碼壞掉。
const FULL_NAMES: Dictionary = FALLBACK_FULL
const SHORT_NAMES: Dictionary = FALLBACK_SHORT


static func _db() -> Node:
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		return (tree as SceneTree).root.get_node_or_null("ResourceDB")
	return null


## 完整名稱；未登記的 key 原樣回傳，方便外部 JSON 直接加新資源。
static func full(key: String) -> String:
	var db := _db()
	if db != null:
		return str(db.call("name_of", key))
	return str(FALLBACK_FULL.get(key, key))


## 短名；沒有短名就用完整名稱。
static func short(key: String) -> String:
	var db := _db()
	if db != null:
		return str(db.call("short_name", key))
	return str(FALLBACK_SHORT.get(key, FALLBACK_FULL.get(key, key)))


## 全部資源 id（依 JSON 順序）。
static func all_ids() -> Array[String]:
	var db := _db()
	if db != null:
		var out: Array[String] = []
		for id: Variant in db.call("all_ids") as Array:
			out.append(str(id))
		return out
	var out: Array[String] = []
	for key: String in FALLBACK_FULL.keys():
		out.append(key)
	return out


## 資源列要顯示的 id（依 data/resources.json 的 show_in_bar，料理之類不擠進來）。
static func bar_ids() -> Array[String]:
	var db := _db()
	if db != null:
		var out: Array[String] = []
		for id: Variant in db.call("bar_ids") as Array:
			out.append(str(id))
		return out
	return all_ids()


## 某個 domain 的資源（例：battle → meat, leather）。
static func ids_in_domain(domain: String) -> Array[String]:
	var db := _db()
	if db != null:
		var out: Array[String] = []
		for id: Variant in db.call("ids_in_domain", domain) as Array:
			out.append(str(id))
		return out
	var out: Array[String] = []
	for key: String in FALLBACK_FULL.keys():
		if key in ["meat", "leather"] and domain == "battle":
			out.append(key)
	return out
