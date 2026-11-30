class_name ResourceBar
extends PanelContainer

## ============================================================================
## ResourceBar.gd — 可重用的資源列
##
## 為什麼要抽出來：資源原本只顯示在主畫面，但玩家在「冒險」要看得起入場費、
## 在「烹飪」要知道材料夠不夠、在「外觀」要看得起愛心售價——看不到就得一直
## 切回主畫面，這是實測時最明顯的手感摩擦。
##
## 一律訂閱 GameManager.inventory_changed，不在本地快取數值。
##
## 資源清單改由 ResourceDB（data/resources.json）提供：
## 以前這裡寫死 6 個 key，新增肉類／皮革／榮譽就得改三個檔案。
## ============================================================================

## 資源為 0 時是否仍顯示。預設顯示：玩家要看得見「哪一項是 0」才知道
## 剛才花的是什麼、還缺什麼；隱藏反而讓人以為那項不存在。
var show_zero: bool = true

## 只顯示這些 domain 的資源；空陣列 = 全部。
## 模組頁可以用它做「這一頁只看得到自己在用的資源」。
var domains: Array[String] = []

var _gm: Node = null
var _db: Node = null
var _labels: Dictionary = {}   ## resource_key -> Label
var _chips: Dictionary = {}    ## resource_key -> Control


func _init() -> void:
	add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL, 18))


func filter_domains(list: Array[String]) -> ResourceBar:
	domains = list
	return self


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_db = get_node_or_null("/root/ResourceDB")

	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 16)
	flow.add_theme_constant_override("v_separation", 8)
	add_child(flow)

	for key: String in _visible_keys():
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 5)

		# 顏色一律取自 data/resources.json 的 color 欄位，
		# 這樣新增資源時只要改資料，不用再回來改這支畫面程式。
		var accent := _color_of(key)

		# 有圖檔就放圖，沒有就維持純文字（assets/ui/resources/<id>.png 由美術補）。
		var thumb := UIIcon.resource_texture(key, 40)
		if thumb != null:
			var icon_rect := TextureRect.new()
			icon_rect.texture = thumb
			icon_rect.custom_minimum_size = Vector2(40, 40)
			icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			chip.add_child(icon_rect)
		else:
			var name_label := UIStyle.label(_short_name(key), 24, Color(accent, 0.85))
			chip.add_child(name_label)

		var value_label := UIStyle.label("0", 26, accent)
		chip.add_child(value_label)

		_labels[key] = value_label
		_chips[key] = chip
		flow.add_child(chip)

	if _gm != null and _gm.has_signal("inventory_changed"):
		_gm.connect("inventory_changed", _on_inventory_changed)

	_refresh()


func _visible_keys() -> Array[String]:
	if _db == null:
		return ["gold", "ore", "fish", "crops", "meat", "leather", "honor", "heart_coins"]
	var all: Array[String] = []
	for id: String in _db.call("bar_ids") as Array:
		if domains.is_empty() or domains.has(str(_db.call("domain_of", id))):
			all.append(id)
	return all


## 資源代表色（來自 resources.json，找不到時用中性灰）。
func _color_of(key: String) -> Color:
	if _db != null and _db.has_method("color_of"):
		return Color(str(_db.call("color_of", key)))
	return UIStyle.TEXT_LIGHT


func _short_name(key: String) -> String:
	if _db != null:
		return str(_db.call("short_name", key))
	var fallback := {
		"gold": "金幣", "ore": "礦石", "fish": "魚", "crops": "農作",
		"meat": "肉", "leather": "皮革", "honor": "榮譽", "heart_coins": "愛心",
	}
	return str(fallback.get(key, key))


func _on_inventory_changed(inventory: Dictionary) -> void:
	_refresh(inventory)


func _refresh(inventory: Variant = null) -> void:
	var data: Dictionary = {}
	if inventory is Dictionary:
		data = inventory
	elif _gm != null:
		data = _gm.get("inventory")

	for key: String in _labels.keys():
		var amount := int(data.get(key, 0))
		var label: Label = _labels[key]
		label.text = UIStyle.fmt_num(amount)
		# 有量用資源代表色、沒量才淡出：一眼就能看出「哪一項是 0」。
		var accent := _color_of(key)
		label.add_theme_color_override("font_color",
			accent if amount > 0 else UIStyle.TEXT_MUTED)

		var chip: Control = _chips[key]
		chip.visible = show_zero or amount > 0
