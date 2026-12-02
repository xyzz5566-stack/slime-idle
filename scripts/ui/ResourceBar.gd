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
var _grid: GridContainer = null

## 每一列的資源之間、每一列之間的間距（與 GridContainer 的 override 一致）。
const H_SEP: int = 16
const V_SEP: int = 8


func _init() -> void:
	# 面板要留內距：先前用零內距，文字會貼著卡片邊緣（看起來像被裁掉）。
	var box := UIStyle.panel(UIStyle.BG_PANEL, 18)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	add_theme_stylebox_override("panel", box)


func filter_domains(list: Array[String]) -> ResourceBar:
	domains = list
	return self


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_db = get_node_or_null("/root/ResourceDB")

	# 為什麼不用 HFlowContainer：FlowContainer 的最小高度只算「一行」，
	# 父層 VBox 就只配置一行的高度，實際換行後第二行會被裁掉（實測 1080 寬
	# 也會，因為右上圓形鍵保留區讓可用寬度只剩 840）。
	# 改用 GridContainer：欄數自己算，最小高度就是「行數 × 列高」，不會被切。
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", H_SEP)
	_grid.add_theme_constant_override("v_separation", V_SEP)
	_grid.columns = 4
	add_child(_grid)
	resized.connect(_update_columns)

	# ResourceDB 是 autoload，但 UI 可能比它先 _ready（實測 11 個 ResourceBar
	# 全部在 definitions 還是空的時候就建好，於是整條資源列變成一條空白）。
	# 所以先建好容器，等 registry 真的載入後再補 chips；已載入就直接補。
	if _db != null and _db.has_signal("registry_loaded"):
		_db.connect("registry_loaded", _on_registry_loaded)
	if _db != null and (_db.get("definitions") as Dictionary).is_empty():
		call_deferred("_populate")
	else:
		_populate()

	if _gm != null and _gm.has_signal("inventory_changed"):
		_gm.connect("inventory_changed", _on_inventory_changed)

	_update_columns()
	_refresh()


func _on_registry_loaded() -> void:
	_populate()
	_refresh()


## 建立每一項資源的 chip。可重複呼叫：先清空再加，避免 registry 補上時重複。
func _populate() -> void:
	if _grid == null:
		return
	if not _labels.is_empty():
		return
	if _db != null and (_db.get("definitions") as Dictionary).is_empty():
		return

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
		# 測試模式下點愛心幣即補滿：方便驗證開墾／商店，不必等每日任務。
		if key == "heart_coins" and _gm != null and bool(_gm.get("unlimited_hearts")):
			value_label.gui_input.connect(_on_heart_clicked)
		chip.add_child(value_label)

		_labels[key] = value_label
		_chips[key] = chip
		_grid.add_child(chip)

	_update_columns()


## 依目前寬度與每一項的實際寬度決定欄數：能塞一列就一列，塞不下才換行。
## 這樣 1080 的正式版仍是一列，窄螢幕自動變兩列以上，而且高度都算得準。
func _update_columns() -> void:
	if _grid == null:
		return
	var total := _grid.get_child_count()
	if total <= 0:
		return
	var usable := size.x - 36.0   # 扣掉左右內距
	if usable <= 0.0:
		return
	var cols := 1
	var acc := (_grid.get_child(0) as Control).get_combined_minimum_size().x
	for i in range(1, total):
		var w := (_grid.get_child(i) as Control).get_combined_minimum_size().x
		if acc + H_SEP + w > usable:
			break
		acc += H_SEP + w
		cols += 1
	_grid.columns = clampi(cols, 1, total)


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
		# color_of 回傳的是 Color，不要再 str() 後重組——那會變成
		# "(1.0, 0.82, ...)" 餵給 Color() 而報 Invalid color name，
		# 顏色就永遠掉回預設色。
		var c: Variant = _db.call("color_of", key)
		if c is Color:
			return c as Color
	return UIStyle.TEXT_LIGHT


func _short_name(key: String) -> String:
	if _db != null:
		return str(_db.call("short_name", key))
	var fallback := {
		"gold": "金幣", "ore": "礦石", "fish": "魚", "crops": "農作",
		"meat": "肉", "leather": "皮革", "honor": "榮譽", "heart_coins": "愛心",
	}
	return str(fallback.get(key, key))


func _on_heart_clicked(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if _gm != null:
			_gm.call("refill_heart_coins")


func _on_inventory_changed(inventory: Dictionary) -> void:
	_refresh(inventory)


func _refresh(inventory: Variant = null) -> void:
	var data: Dictionary = {}
	if inventory is Dictionary:
		data = inventory
	elif _gm != null:
		data = _gm.get("inventory")

	var hearts_infinite := _gm != null and bool(_gm.get("unlimited_hearts"))

	for key: String in _labels.keys():
		var amount := int(data.get(key, 0))
		var label: Label = _labels[key]
		# 測試模式：愛心幣固定 999999，六位數字會把整列撐爆（實測「1.00M」直接
		# 被右上圓形鍵蓋掉），這裡改印無限符號，一眼就知道是測試模式。
		if key == "heart_coins" and hearts_infinite:
			label.text = "∞"
		else:
			label.text = UIStyle.fmt_num(amount)
		# 有量用資源代表色、沒量才淡出：一眼就能看出「哪一項是 0」。
		var accent := _color_of(key)
		label.add_theme_color_override("font_color",
			accent if amount > 0 else UIStyle.TEXT_MUTED)

		var chip: Control = _chips[key]
		chip.visible = show_zero or amount > 0

	# 數字變長（例如 999 → 1.2K）會讓每一項變寬，欄數要跟著重算。
	# 但 set_text 之後最小尺寸是下一個 frame 才更新，這裡同步量到的還是舊值
	# （實測：愛心幣 999999 直接擠出畫面右緣、被圓形鍵蓋掉），所以延後再算一次。
	_update_columns()
	call_deferred("_update_columns")
