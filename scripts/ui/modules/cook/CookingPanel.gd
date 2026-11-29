class_name CookingPanel
extends AutoPanel

## ============================================================================
## CookingPanel.gd — 烹飪掛機面板（純 GDScript，1080×1920）
##
## 版面：資源列 → 廚房自動烹飪卡 → 廚房升級卡 → 美食圖鑑 → 導覽列
## 手動烹飪（欄位倒數、收成拿屬性）仍走 cook/page.gd；
## 這張面板是「自動廚房」那條線：只產資源獎勵，屬性成長仍要玩家自己收成。
## ============================================================================

var _cooking: Node = null

var _auto_card: Dictionary = {}
var _kitchen_card: Dictionary = {}
var _catalog_label: Label = null


func _panel_title() -> String:
	return "烹飪"


func _systems() -> Array[String]:
	return ["/root/CookingSystem"]


func _panel_resource_keys() -> Array[String]:
	return ["dish"]


func _ready() -> void:
	_cooking = get_node_or_null("/root/CookingSystem")
	set_meta("current_page", "cook")
	super._ready()


func _build_cards(container: VBoxContainer) -> void:
	_auto_card = build_auto_card("廚房自動烹飪", "")
	container.add_child(_auto_card["card"])
	(_auto_card["button"] as Button).pressed.connect(_on_collect_auto)

	_kitchen_card = build_upgrade_card("升級廚房", "升級", UIStyle.GOLD)
	container.add_child(_kitchen_card["card"])
	(_kitchen_card["button"] as Button).pressed.connect(_on_upgrade_kitchen)

	var catalog_card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var catalog_box := VBoxContainer.new()
	catalog_box.add_theme_constant_override("separation", 8)
	catalog_card.add_child(catalog_box)
	catalog_box.add_child(UIStyle.label("美食圖鑑", 32, UIStyle.TEXT_LIGHT))
	_catalog_label = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	catalog_box.add_child(_catalog_label)
	container.add_child(catalog_card)


func _refresh_all() -> void:
	if _cooking == null:
		return
	_refresh_auto()
	_refresh_kitchen()
	_refresh_catalog()


func _refresh_auto() -> void:
	var rate: Dictionary = _cooking.call("get_auto_rate_per_hour") as Dictionary
	var pending: Dictionary = _cooking.call("get_auto_pending") as Dictionary
	var cap_hours := float(_cooking.get("auto_cap_hours"))
	var level := int(_cooking.get("kitchen_level"))
	var recipe: Dictionary = _cooking.call("get_auto_recipe") as Dictionary
	var recipe_name := str(recipe.get("name", "—"))

	refresh_auto_card(
		_auto_card, rate, pending, cap_hours,
		"自動製作「%s」　·　廚房 Lv.%d" % [recipe_name, level]
	)
	var note := _auto_card.get("note") as Label
	if note != null:
		note.text = recipe_name


func _refresh_kitchen() -> void:
	var level := int(_cooking.get("kitchen_level"))
	var max_level := int(_cooking.get("kitchen_max_level"))
	var interval := float(_cooking.call("get_kitchen_interval"))
	var batches := 3600.0 / maxf(1.0, interval)
	var check: Dictionary = _cooking.call("can_upgrade_kitchen") as Dictionary
	refresh_upgrade_card(
		_kitchen_card, level, max_level,
		[
			"每 %.0f 秒自動煮一輪　·　約 %.0f 輪／小時" % [interval, batches],
		],
		check, "升級", UIStyle.GOLD, "已達最高等級"
	)


func _refresh_catalog() -> void:
	if _catalog_label == null:
		return
	var gm := get_node_or_null("/root/GameManager")
	var discovered := 0
	var total := 0
	if _cooking != null:
		var order: Variant = _cooking.get("recipe_order")
		if typeof(order) == TYPE_ARRAY:
			total = (order as Array).size()
	if gm != null:
		var known: Variant = gm.get("cooking_discovered")
		if typeof(known) == TYPE_DICTIONARY:
			discovered = (known as Dictionary).size()
	_catalog_label.text = "已解鎖風味 %d / %d 道（首次製作提供永久生命與回血）" % [discovered, total]


func _on_collect_auto() -> void:
	if _cooking == null:
		return
	var result: Dictionary = _cooking.call("collect_auto") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "領取 " + gains_text(result.get("gained", {})))
	else:
		UIBridge.toast(self, str(result.get("reason", "廚房還沒有成果")))
	refresh()


func _on_upgrade_kitchen() -> void:
	if _cooking == null:
		return
	var result: Dictionary = _cooking.call("upgrade_kitchen") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "廚房升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法升級")))
	refresh()
