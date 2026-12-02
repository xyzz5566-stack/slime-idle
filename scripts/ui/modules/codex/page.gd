extends UIPage

## ============================================================================
## codex/page.gd — 圖鑑頁
##
## 存在的理由：魚拓圖鑑與美食圖鑑的永久加成早就在 GameManager 裡算進戰力，
## 但玩家看不到。沒有這一頁，玩家只會覺得「數字自己變大了」，
## 收集這件事就完全沒有回饋。
##
## 這一頁只讀資料，不改任何狀態：
##   - 魚拓：FishingSystem.fish_types + discovered_species
##   - 美食：CookingSystem.recipes + GameManager.has_cooking_discovery()
##   - 加成：data/progression.json 的 permanent_bonus（實際套用的數字）
## 未解鎖的項目用灰字剪影呈現，讓玩家知道「還有幾個沒拿到」。
## ============================================================================

const RARITY_NAMES: Dictionary = {
	"common": "普通",
	"uncommon": "少見",
	"rare": "稀有",
	"legendary": "傳說",
}

const RARITY_COLORS: Dictionary = {
	"common": UIStyle.TEXT_MUTED,
	"uncommon": UIStyle.MINT,
	"rare": UIStyle.GOLD,
	"legendary": UIStyle.CORAL,
}

var _fish: Node = null
var _cook: Node = null
var _db: Node = null
var _progression: Dictionary = {}

## 摘要文字（進度 N/M 與目前總加成）。
var _fish_summary: Label = null
var _recipe_summary: Label = null
var _bonus_box: VBoxContainer = null
var _fish_grid: GridContainer = null
var _recipe_grid: GridContainer = null


func _build_body() -> void:
	_fish = get_node_or_null("/root/FishingSystem")
	_cook = get_node_or_null("/root/CookingSystem")
	_db = get_node_or_null("/root/ResourceDB")
	_progression = _read_progression()

	build_header()
	add_below_header(ResourceBar.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", UIStyle.GAP)
	scroll.add_child(column)

	column.add_child(_build_bonus_card())
	column.add_child(_build_fish_card())
	column.add_child(_build_recipe_card())


# ============================================================================
# 加成總覽
# ============================================================================

func _build_bonus_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	box.add_child(UIStyle.label("圖鑑加成（已計入戰力）", 30, UIStyle.TEXT_LIGHT))

	_bonus_box = VBoxContainer.new()
	_bonus_box.add_theme_constant_override("separation", 6)
	box.add_child(_bonus_box)

	return card


## 把 progression.json 的 permanent_bonus 換算成「目前實際拿到多少」。
## 不重算公式，只把已知的規則乘上當前數量——與 GameManager 同一份資料來源。
func _refresh_bonus() -> void:
	if _bonus_box == null:
		return

	# 先把每一行算成 (文字, 顏色) 再重建。
	# 不能一邊 queue_free 一邊用 get_child_count() 判斷「有沒有內容」——
	# queue_free 是延後的，剛清掉的子節點還算在數量裡，結果就是整張卡空白。
	var lines: Array[Dictionary] = []
	var bonus: Dictionary = _read_dict(_progression, "permanent_bonus")

	# --- 美食圖鑑：每個首次製作的料理 + 每 3 道再加一份 ---
	var cooking_rules: Dictionary = _read_dict(bonus, "cooking")
	var per_recipe: Dictionary = _read_dict(cooking_rules, "per_recipe_discovered")
	var discovered := _cooking_discovered_count()
	if discovered > 0 and not per_recipe.is_empty():
		var hp := _num(per_recipe, "max_hp", 0.0) * float(discovered)
		var regen := _num(per_recipe, "hp_regen", 0.0) * float(discovered)
		var parts: Array[String] = []
		if hp > 0.0:
			parts.append("最大生命 +%s" % _fmt(hp))
		if regen > 0.0:
			parts.append("回血 +%s" % _fmt(regen))
		if not parts.is_empty():
			lines.append({
				"text": "美食圖鑑 %d 道：%s" % [discovered, "、".join(parts)],
				"size": 24,
				"color": UIStyle.MINT,
			})

	var milestone_every := int(_num(cooking_rules, "milestone_every", 0.0))
	if milestone_every > 0 and discovered >= milestone_every:
		var tiers := discovered / milestone_every
		var milestone: Dictionary = _read_dict(cooking_rules, "milestone_bonus")
		var mhp := _num(milestone, "max_hp", 0.0) * float(tiers)
		if mhp > 0.0:
			lines.append({
				"text": "　里程碑 ×%d：最大生命 +%s" % [tiers, _fmt(mhp)],
				"size": 22,
				"color": UIStyle.TEXT_MUTED,
			})

	# --- 魚拓圖鑑：每種魚一份，稀有度再加碼 ---
	var fishing_rules: Dictionary = _read_dict(bonus, "fishing")
	var per_species: Dictionary = _read_dict(fishing_rules, "per_species")
	var species := _fish_discovered_count()
	if species > 0 and not per_species.is_empty():
		var speed := _num(per_species, "atk_speed", 0.0) * float(species)
		var move := _num(per_species, "move_speed", 0.0) * float(species)
		var parts: Array[String] = []
		if speed > 0.0:
			parts.append("攻速 +%s" % _fmt(speed))
		if move > 0.0:
			parts.append("移速 +%s" % _fmt(move))
		if not parts.is_empty():
			lines.append({
				"text": "魚拓圖鑑 %d 種：%s" % [species, "、".join(parts)],
				"size": 24,
				"color": UIStyle.MINT,
			})

	# 稀有度加碼逐項列出，讓玩家知道「釣到傳說魚」為什麼特別。
	var rarity_bonus: Dictionary = _read_dict(fishing_rules, "rarity_bonus")
	var rarity_counts := _rarity_counts()
	for rarity: String in ["legendary", "rare", "uncommon"]:
		var count := int(rarity_counts.get(rarity, 0))
		if count <= 0:
			continue
		var r: Dictionary = _read_dict(rarity_bonus, rarity)
		if r.is_empty():
			continue
		var parts: Array[String] = []
		if _num(r, "atk_speed", 0.0) > 0.0:
			parts.append("攻速 +%s" % _fmt(_num(r, "atk_speed", 0.0) * float(count)))
		if _num(r, "move_speed", 0.0) > 0.0:
			parts.append("移速 +%s" % _fmt(_num(r, "move_speed", 0.0) * float(count)))
		if not parts.is_empty():
			lines.append({
				"text": "　%s ×%d：%s" % [str(RARITY_NAMES.get(rarity, rarity)), count, "、".join(parts)],
				"size": 22,
				"color": UIStyle.TEXT_MUTED,
			})

	if lines.is_empty():
		lines.append({
			"text": "還沒有任何圖鑑加成。釣魚、做菜各一次就會開始累積。",
			"size": 24,
			"color": UIStyle.TEXT_MUTED,
		})

	for child in _bonus_box.get_children():
		_bonus_box.remove_child(child)
		child.queue_free()
	for line: Dictionary in lines:
		_bonus_box.add_child(UIStyle.label(
			str(line["text"]), int(line["size"]), line["color"]
		))


# ============================================================================
# 魚拓圖鑑
# ============================================================================

func _build_fish_card() -> Control:
	var card := UIStyle.card_container(UIStyle.CARD, 24)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	_fish_summary = UIStyle.label("魚拓圖鑑", 30, UIStyle.TEXT_DARK)
	box.add_child(_fish_summary)

	_fish_grid = GridContainer.new()
	_fish_grid.columns = 2
	_fish_grid.add_theme_constant_override("h_separation", 16)
	_fish_grid.add_theme_constant_override("v_separation", 10)
	box.add_child(_fish_grid)

	return card


func _refresh_fish() -> void:
	if _fish_grid == null:
		return
	for child in _fish_grid.get_children():
		_fish_grid.remove_child(child)
		child.queue_free()

	var types: Array = []
	if _fish != null:
		var raw: Variant = _fish.get("fish_types")
		if typeof(raw) == TYPE_ARRAY:
			types = raw as Array

	var discovered := 0
	for entry: Variant in types:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var fish: Dictionary = entry as Dictionary
		var id := str(fish.get("id", ""))
		var found := _fish_has(id)
		if found:
			discovered += 1
		_fish_grid.add_child(_build_fish_cell(fish, found))

	if _fish_summary != null:
		_fish_summary.text = "魚拓圖鑑　%d / %d" % [discovered, types.size()]


## 一格 = 名字 +（下面一行）稀有度。
## 不用「名字靠左、稀有度靠右」的橫排：兩欄並排時會變成四段文字，
## 看起來像四個項目，玩家分不出哪個稀有度屬於哪個名字。
func _build_fish_cell(fish: Dictionary, found: bool) -> Control:
	var rarity := str(fish.get("rarity", "common"))
	# 未發現的名字用「半透明 TEXT_MUTED」在奶油底上幾乎看不到（實測整片空白），
	# 改成不透明的暖灰：一眼看得出是「還沒拿到」，但字仍然讀得到。
	var name_color: Color = UIStyle.TEXT_DARK if found else UIStyle.CARD_TEXT_MUTED

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# 未釣到用「？」代替名字，比灰字更能表達「這裡有東西沒拿到」。
	var name_text := str(fish.get("name", fish.get("id", "?"))) if found else "？？？"
	box.add_child(UIStyle.label(name_text, 24, name_color))

	var tag_color: Color = RARITY_COLORS.get(rarity, UIStyle.CARD_TEXT_MUTED) if found else UIStyle.CARD_TEXT_MUTED
	box.add_child(UIStyle.label("　" + str(RARITY_NAMES.get(rarity, rarity)), 18, tag_color))

	return box


# ============================================================================
# 美食圖鑑
# ============================================================================

func _build_recipe_card() -> Control:
	var card := UIStyle.card_container(UIStyle.CARD, 24)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	_recipe_summary = UIStyle.label("美食圖鑑", 30, UIStyle.TEXT_DARK)
	box.add_child(_recipe_summary)

	_recipe_grid = GridContainer.new()
	_recipe_grid.columns = 1
	_recipe_grid.add_theme_constant_override("v_separation", 10)
	box.add_child(_recipe_grid)

	return card


func _refresh_recipe() -> void:
	if _recipe_grid == null:
		return
	for child in _recipe_grid.get_children():
		_recipe_grid.remove_child(child)
		child.queue_free()

	var order: Array = []
	if _cook != null:
		var raw: Variant = _cook.get("recipe_order")
		if typeof(raw) == TYPE_ARRAY:
			order = raw as Array

	var discovered := 0
	for item: Variant in order:
		var recipe_id := str(item)
		var recipe: Dictionary = _recipe_of(recipe_id)
		if recipe.is_empty():
			continue
		var found := _recipe_has(recipe_id)
		if found:
			discovered += 1
		_recipe_grid.add_child(_build_recipe_row(recipe, found))

	if _recipe_summary != null:
		_recipe_summary.text = "美食圖鑑　%d / %d" % [discovered, order.size()]


func _build_recipe_row(recipe: Dictionary, found: bool) -> Control:
	# 同 _build_fish_cell：半透明文字在奶油底上等於看不見，改不透明暖灰。
	var color: Color = UIStyle.TEXT_DARK if found else UIStyle.CARD_TEXT_MUTED
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)

	var name_text := str(recipe.get("name", recipe.get("id", "?"))) if found else "？？？（尚未製作）"
	box.add_child(UIStyle.label(name_text, 24, color))

	# 首次製作給的屬性寫出來——這正是玩家不知道自己拿到了什麼的地方。
	var gain: Dictionary = _read_dict(recipe, "base_gain")
	if found and not gain.is_empty():
		var parts: Array[String] = []
		for key: Variant in gain.keys():
			parts.append("%s +%s" % [
				UIStyle.stat_display_name(str(key)), _fmt(_num(gain, str(key), 0.0))
			])
		if not parts.is_empty():
			box.add_child(UIStyle.label("　" + "、".join(parts), 20, UIStyle.MINT_DARK))
	elif not found:
		var unlock := int(_num(recipe, "unlock_stage", 0.0))
		box.add_child(UIStyle.label(
			"　通關第 %d 關解鎖" % (unlock + 1), 20, UIStyle.CARD_TEXT_MUTED
		))

	return box


# ============================================================================
# 基礎設施
# ============================================================================

func _connect_signals() -> void:
	if _fish != null and _fish.has_signal("species_discovered"):
		_fish.connect("species_discovered", _on_any_changed)
	if _cook != null and _cook.has_signal("slot_collected"):
		_cook.connect("slot_collected", _on_slot_collected)
	if _gm != null and _gm.has_signal("game_loaded"):
		_gm.connect("game_loaded", _refresh)


func _on_any_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	_refresh()


func _on_slot_collected(_slot: int, _report: Dictionary) -> void:
	_refresh()


func _refresh() -> void:
	_refresh_bonus()
	_refresh_fish()
	_refresh_recipe()


func _read_progression() -> Dictionary:
	var gm_node := gm()
	if gm_node == null:
		return {}
	return gm_node.call("read_json_file", "res://data/progression.json") as Dictionary


func _fish_has(fish_id: String) -> bool:
	if _fish == null or fish_id.is_empty():
		return false
	if _fish.has_method("has_discovered"):
		return bool(_fish.call("has_discovered", fish_id))
	var raw: Variant = _fish.get("discovered_species")
	if typeof(raw) == TYPE_DICTIONARY:
		return (raw as Dictionary).has(fish_id)
	return false


func _fish_discovered_count() -> int:
	if _fish == null or not _fish.has_method("get_species_progress"):
		return 0
	var progress: Dictionary = _fish.call("get_species_progress") as Dictionary
	return int(progress.get("discovered", 0))


func _rarity_counts() -> Dictionary:
	var out: Dictionary = {}
	if _fish == null:
		return out
	var raw_types: Variant = _fish.get("fish_types")
	if typeof(raw_types) != TYPE_ARRAY:
		return out
	for entry: Variant in (raw_types as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var fish: Dictionary = entry as Dictionary
		var id := str(fish.get("id", ""))
		if not _fish_has(id):
			continue
		var rarity := str(fish.get("rarity", "common"))
		out[rarity] = int(out.get(rarity, 0)) + 1
	return out


func _recipe_of(recipe_id: String) -> Dictionary:
	if _cook == null or not _cook.has_method("get_recipe"):
		return {}
	return _cook.call("get_recipe", recipe_id) as Dictionary


func _recipe_has(recipe_id: String) -> bool:
	var gm_node := gm()
	if gm_node == null or not gm_node.has_method("has_cooking_discovery"):
		return false
	return bool(gm_node.call("has_cooking_discovery", recipe_id))


func _cooking_discovered_count() -> int:
	var gm_node := gm()
	if gm_node == null:
		return 0
	var raw: Variant = gm_node.get("cooking_discovered")
	if typeof(raw) == TYPE_DICTIONARY:
		return (raw as Dictionary).size()
	return 0


func _read_dict(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return (value as Dictionary).duplicate(true)


func _num(source: Dictionary, key: String, fallback: float) -> float:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	return fallback


## 小數不要印成 0.0500000007。整數就不帶小數點。
func _fmt(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.2f" % value
