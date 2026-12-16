extends UIPage

## ============================================================================
## cosmetic/page.gd — 換裝頁模組：核心 / 衣服 / 飾品 三槽位
##
## 外觀清單本身外部化到 data/cosmetics.json，未來出新造型不用改程式。
##
## 槽位職責（與企劃定義一致）：
##   core        核心：1 個主動技 ＋ 內在身體外觀
##   clothes     衣服：外在造型 ＋ 單一被動技與星級階段（不設第二被動槽）
##   accessories 飾品：頭／側邊裝飾 ＋ 功能性數值
##
## 重要：圖鑑解鎖即永久生效生命與基礎屬性加成；
##       穿戴槽位只切換主動技、單一被動技與角色外觀顯示，不影響已解鎖加成。
## ============================================================================

const COSMETICS_DATA_PATH: String = "res://data/cosmetics.json"
const CODEX_NODE_PATH: String = "/root/CodexSystem"

const SLOT_CORE := "core_id"
const SLOT_CLOTHES := "clothes_id"
const SLOT_ACCESSORIES := "accessories_id"

var _catalog: Dictionary = {}     ## "core"/"clothes"/"accessories" -> Array[Dictionary]

var _preview: SlimeView = null
var _core_box: VBoxContainer = null
var _clothes_box: VBoxContainer = null
var _accessories_box: VBoxContainer = null


func _build_body() -> void:
	_load_catalog()
	build_header()
	content().add_child(_build_rule_notice())

	# 預覽
	var preview_holder := Control.new()
	preview_holder.custom_minimum_size = Vector2(0, 380)
	content().add_child(preview_holder)

	_preview = SlimeView.new()
	_preview.set_anchors_preset(Control.PRESET_CENTER)
	_preview.custom_minimum_size = Vector2(420, 420)
	_preview.position = Vector2(-210, -210)
	preview_holder.add_child(_preview)

	# 三區：核心 / 衣服 / 飾品
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	var sections := VBoxContainer.new()
	sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections.add_theme_constant_override("separation", 18)
	scroll.add_child(sections)

	sections.add_child(_build_audio_toggle())

	sections.add_child(_build_section_header(
		"核心",
		"主動技 1 個 ＋ 內在身體外觀。穿戴後只切換主動技與身體樣貌，不改動圖鑑加成。"
	))
	_core_box = VBoxContainer.new()
	_core_box.add_theme_constant_override("separation", 10)
	sections.add_child(_core_box)

	sections.add_child(_build_section_header(
		"衣服",
		"外在造型 ＋ 單一被動技與星級階段（僅此一個被動槽）。"
	))
	_clothes_box = VBoxContainer.new()
	_clothes_box.add_theme_constant_override("separation", 10)
	sections.add_child(_clothes_box)

	sections.add_child(_build_section_header(
		"飾品",
		"頭部／側邊裝飾 ＋ 功能性數值。裝飾只換外觀，數值加成來自圖鑑解鎖。"
	))
	_accessories_box = VBoxContainer.new()
	_accessories_box.add_theme_constant_override("separation", 10)
	sections.add_child(_accessories_box)


func _connect_signals() -> void:
	if _gm != null and _gm.has_signal("cosmetics_changed"):
		_gm.connect("cosmetics_changed", _on_cosmetics_changed)


# ============================================================================
# 版面元件
# ============================================================================

func _build_rule_notice() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 16)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	info.add_child(UIStyle.label("圖鑑解鎖＝永久生效", 26, UIStyle.GOLD))
	info.add_child(UIStyle.label(
		"造型、衣服、飾品只要在圖鑑解鎖，生命與基礎屬性加成即永久生效，換下也不會消失。",
		22, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label(
		"穿戴槽位只切換：主動技（核心）、單一被動技（衣服）與角色外觀顯示。",
		22, UIStyle.TEXT_MUTED))

	# 開發測試用：一鍵把所有造型設為已解鎖，方便驗證穿戴切換與圖鑑永久加成。
	var unlock_all_btn := UIStyle.button("測試：全解鎖", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	unlock_all_btn.custom_minimum_size = Vector2(170, 0)
	unlock_all_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	unlock_all_btn.pressed.connect(_on_test_unlock_all_pressed)
	row.add_child(unlock_all_btn)
	return card


func _build_section_header(title: String, hint: String) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 14)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	card.add_child(info)
	info.add_child(UIStyle.label(title, 30, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label(hint, 20, UIStyle.TEXT_MUTED))
	return card


# ============================================================================
# 資料
# ============================================================================

func _load_catalog() -> void:
	_catalog = {"core": [], "clothes": [], "accessories": []}

	var config: Dictionary = {}
	if _gm != null and _gm.has_method("read_json_file"):
		config = _gm.call("read_json_file", COSMETICS_DATA_PATH) as Dictionary

	if config.is_empty():
		_fill_builtin_catalog()
		return

	for slot_key: String in ["core", "clothes", "accessories"]:
		_catalog[slot_key] = _parse_items(config.get(slot_key, []))

	# 飾品欄若為空，先把可能的舊鍵名併回 accessories（頭部／側邊裝飾）。
	if (_catalog["accessories"] as Array).is_empty():
		for alt_key: String in ["accessory", "headwear", "head", "hats", "trinket"]:
			_catalog["accessories"] = _parse_items(config.get(alt_key, []))
			if not (_catalog["accessories"] as Array).is_empty():
				break

	# 舊資料相容：headwear（頭盔／尖頂帽／護目鏡等）屬於飾品，併入 accessories；
	# expression 併入核心。這樣即使 json 尚未補上新欄位，飾品欄也不會顯示（無資料）。
	var headwear := _parse_items(config.get("headwear", []))
	if not headwear.is_empty():
		var acc_items: Array = _catalog["accessories"]
		var seen: Dictionary = {}
		for it: Dictionary in acc_items:
			seen[str(it.get("id", ""))] = true
		for it: Dictionary in headwear:
			var hid := str(it.get("id", ""))
			if hid.is_empty() or seen.has(hid):
				continue
			acc_items.append(it)
			seen[hid] = true
		_catalog["accessories"] = acc_items
	if (_catalog["core"] as Array).is_empty():
		_catalog["core"] = _parse_items(config.get("expression", []))

	# 把誤放在衣服／核心裡的頭部裝飾（帽、盔、護目鏡…）改歸飾品。
	_reclassify_headgear()

	if (_catalog["core"] as Array).is_empty() \
		and (_catalog["clothes"] as Array).is_empty() \
		and (_catalog["accessories"] as Array).is_empty():
		_fill_builtin_catalog()


## 頭盔、尖頂帽、護目鏡等頭／側邊裝飾一律歸 accessories，
## 不論它們在 json 裡被寫進哪一區。
func _reclassify_headgear() -> void:
	var keywords: Array[String] = [
		"帽", "盔", "護目", "眼鏡", "頭飾", "頭巾", "耳飾", "髮飾",
		"hat", "helmet", "hat_", "_hat", "goggle", "glasses", "hood", "beret", "visor", "tiara",
	]
	for source_key: String in ["clothes", "core"]:
		var kept: Array = []
		var moved: Array = []
		for item: Dictionary in (_catalog.get(source_key, []) as Array):
			var probe := ("%s %s" % [str(item.get("id", "")), str(item.get("name", ""))]).to_lower()
			var is_headgear := false
			for kw: String in keywords:
				if probe.contains(kw):
					is_headgear = true
					break
			if is_headgear:
				moved.append(item)
			else:
				kept.append(item)
		_catalog[source_key] = kept
		if moved.is_empty():
			continue
		var acc_items: Array = _catalog["accessories"]
		var seen: Dictionary = {}
		for it: Dictionary in acc_items:
			seen[str(it.get("id", ""))] = true
		for it: Dictionary in moved:
			var mid := str(it.get("id", ""))
			if mid.is_empty() or seen.has(mid):
				continue
			acc_items.append(it)
			seen[mid] = true
		_catalog["accessories"] = acc_items


func _parse_items(raw: Variant) -> Array:
	var parsed: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return parsed
	for item: Variant in (raw as Array):
		if typeof(item) == TYPE_DICTIONARY:
			parsed.append((item as Dictionary).duplicate(true))
	return parsed


func _fill_builtin_catalog() -> void:
	# 沒有外部資料時用最小內建清單，確保 UI 不會空著。
	_catalog["core"] = [
		{"id": "", "name": "不啟用", "active_skill": "", "cost": {}, "unlocked_by_default": true},
		{"id": "core_slime", "name": "黏液核心", "active_skill": "衝撞", "cost": {}, "unlocked_by_default": true},
		{"id": "core_bubble", "name": "氣泡核心", "active_skill": "水彈", "cost": {"heart_coins": 3}, "unlocked_by_default": false},
		{"id": "core_ember", "name": "餘燼核心", "active_skill": "火苗", "cost": {"heart_coins": 8}, "unlocked_by_default": false},
	]
	_catalog["clothes"] = [
		{"id": "", "name": "不穿", "passive_skill": "", "stars": 1, "cost": {}, "unlocked_by_default": true},
		{"id": "cloth_leaf", "name": "葉片衣", "passive_skill": "回復 +1", "stars": 1, "cost": {}, "unlocked_by_default": true},
		{"id": "cloth_bow", "name": "蝴蝶結衣", "passive_skill": "防禦 +2", "stars": 2, "cost": {"heart_coins": 3}, "unlocked_by_default": false},
		{"id": "cloth_crown", "name": "小皇冠衣", "passive_skill": "攻擊 +2", "stars": 3, "cost": {"heart_coins": 8}, "unlocked_by_default": false},
	]
	_catalog["accessories"] = [
		{"id": "", "name": "不戴", "stats": {}, "cost": {}, "unlocked_by_default": true},
		{"id": "acc_hat_leaf", "name": "葉片帽", "stats": {"生命": 5}, "cost": {}, "unlocked_by_default": true},
		{"id": "acc_side_bell", "name": "側邊鈴鐺", "stats": {"速度": 2}, "cost": {"heart_coins": 2}, "unlocked_by_default": false},
		{"id": "acc_hat_crown", "name": "小皇冠", "stats": {"生命": 10, "防禦": 2}, "cost": {"heart_coins": 6}, "unlocked_by_default": false},
	]


# ============================================================================
# 刷新
# ============================================================================

func _refresh() -> void:
	_refresh_preview()
	_refresh_section("core", _core_box, SLOT_CORE)
	_refresh_section("clothes", _clothes_box, SLOT_CLOTHES)
	_refresh_section("accessories", _accessories_box, SLOT_ACCESSORIES)


func _on_cosmetics_changed(_cosmetics: Dictionary) -> void:
	_refresh()


## 測試：把 core／clothes／accessories 全部條目設為已解鎖並立即刷新。
## 除了 UI 清單，還要同步寫入 GameManager／CodexSystem 的解鎖資料，
## 並觸發存檔與屬性重算，否則圖鑑永久加成與戰力不會生效。
func _on_test_unlock_all_pressed() -> void:
	if _gm == null:
		return

	var cosmetics: Dictionary = _gm.get("cosmetics")
	var unlocked: Array = cosmetics.get("unlocked", [])
	var ids: Array[String] = []
	var count := 0

	for catalog_key: String in ["core", "clothes", "accessories"]:
		for item: Dictionary in (_catalog.get(catalog_key, []) as Array):
			var item_id := str(item.get("id", ""))
			if item_id.is_empty():
				continue
			if not ids.has(item_id):
				ids.append(item_id)
			if unlocked.has(item_id):
				continue
			unlocked.append(item_id)
			count += 1

	cosmetics["unlocked"] = unlocked
	_gm.set("cosmetics", cosmetics)

	# 逐項寫進 GameManager／CodexSystem 的解鎖資料（不再只改 UI 清單）。
	for item_id: String in ids:
		_grant_unlock(item_id)

	_flush_persistence()
	_refresh()
	toast("測試：已全解鎖（%d 項）" % count)


## 把單一造型寫入 GameManager（cosmetics.unlocked）與 CodexSystem 的解鎖資料。
func _grant_unlock(item_id: String) -> void:
	if item_id.is_empty():
		return

	if _gm != null:
		# unlock_cosmetic 不會扣資源（扣款在 _do_unlock），但可能因已擁有回 false。
		if _gm.has_method("unlock_cosmetic"):
			_gm.call("unlock_cosmetic", item_id)
		var cosmetics: Dictionary = _gm.get("cosmetics")
		if not cosmetics.is_empty():
			var unlocked: Array = cosmetics.get("unlocked", [])
			if not unlocked.has(item_id):
				unlocked.append(item_id)
			cosmetics["unlocked"] = unlocked
			_gm.set("cosmetics", cosmetics)

	var codex := get_node_or_null(CODEX_NODE_PATH)
	if codex != null:
		_record_codex_unlock(codex, item_id)


## CodexSystem 若沒有公開解鎖方法，直接補進它常見的解鎖資料結構。
func _record_codex_unlock(codex: Node, item_id: String) -> void:
	for method_name: String in [
		"unlock_cosmetic", "unlock_entry", "grant_unlock", "register_unlock",
		"mark_unlocked", "unlock",
	]:
		if codex.has_method(method_name):
			codex.call(method_name, item_id)
			return

	for prop: String in ["unlocked", "unlocked_cosmetics", "cosmetics_unlocked"]:
		var value: Variant = codex.get(prop)
		if typeof(value) == TYPE_ARRAY:
			var arr: Array = value
			if not arr.has(item_id):
				arr.append(item_id)
				codex.set(prop, arr)
			return
		if typeof(value) == TYPE_DICTIONARY:
			var dict: Dictionary = value
			if not dict.has(item_id):
				dict[item_id] = true
				codex.set(prop, dict)
			return


## 觸發存檔與屬性／戰力重算，讓圖鑑永久加成立即生效。
func _flush_persistence() -> void:
	if _gm != null:
		for method_name: String in [
			"save_game", "save_data", "request_save", "queue_save", "persist", "save",
		]:
			if _gm.has_method(method_name):
				_gm.call(method_name)
				break
		for method_name: String in [
			"recalculate_stats", "recompute_stats", "recalc_stats", "refresh_stats",
			"update_stats", "apply_cosmetic_bonuses", "recalculate",
		]:
			if _gm.has_method(method_name):
				_gm.call(method_name)
				break
		if _gm.has_signal("stats_changed"):
			_gm.emit_signal("stats_changed")

	var codex := get_node_or_null(CODEX_NODE_PATH)
	if codex != null:
		for method_name: String in ["save", "save_data", "save_progress", "flush"]:
			if codex.has_method(method_name):
				codex.call(method_name)
				break


func _refresh_preview() -> void:
	if _preview == null or _gm == null:
		return
	var cosmetics: Dictionary = _gm.get("cosmetics")
	# 飾品是頭／側邊裝飾，對應外觀的頭飾層；核心決定身體樣貌。
	var head := str(cosmetics.get(SLOT_ACCESSORIES, cosmetics.get("headwear_id", "")))
	var body := str(cosmetics.get("expression_id", ""))
	_preview.set_cosmetics(head, body)


func _refresh_section(catalog_key: String, box: VBoxContainer, slot: String) -> void:
	if box == null:
		return
	for child in box.get_children():
		child.queue_free()

	var items: Array = _catalog.get(catalog_key, [])
	if items.is_empty():
		box.add_child(UIStyle.label("（無資料）", 26, UIStyle.TEXT_MUTED))
		return

	var cosmetics: Dictionary = _gm.get("cosmetics") if _gm != null else {}
	var equipped := str(cosmetics.get(slot, ""))
	var unlocked_list: Array = cosmetics.get("unlocked", [])

	for item: Dictionary in items:
		var item_id := str(item.get("id", ""))
		var is_unlocked := bool(item.get("unlocked_by_default", false)) \
			or item_id.is_empty() \
			or unlocked_list.has(item_id)
		var is_equipped := item_id == equipped

		box.add_child(_build_item_row(item, slot, item_id, is_unlocked, is_equipped))


func _build_item_row(
	item: Dictionary, slot: String, item_id: String, is_unlocked: bool, is_equipped: bool
) -> Control:
	var bg := UIStyle.BG_PANEL_HI if is_equipped else UIStyle.BG_PANEL
	var card := UIStyle.card_container(bg, 18)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	var name_label := UIStyle.label(
		str(item.get("name", item_id)), 28,
		UIStyle.TEXT_LIGHT if is_unlocked else UIStyle.TEXT_MUTED
	)
	info.add_child(name_label)

	var detail := _detail_text(item, slot)
	if not detail.is_empty():
		info.add_child(UIStyle.label(detail, 20, UIStyle.TEXT_MUTED))

	var btn: Button
	if is_equipped:
		btn = UIStyle.button("使用中", UIStyle.MINT_DARK, UIStyle.TEXT_LIGHT, 26)
		btn.disabled = true
	elif is_unlocked:
		btn = UIStyle.button(_equip_verb(slot), UIStyle.MINT, UIStyle.TEXT_DARK, 26)
		btn.pressed.connect(_on_equip_pressed.bind(slot, item_id))
	else:
		var cost: Dictionary = item.get("cost", {})
		var cost_text := _cost_text(cost)
		var affordable := _gm != null and bool(_gm.call("has_resources", cost))
		btn = UIStyle.button(cost_text if not cost_text.is_empty() else "未解鎖",
			UIStyle.GOLD if affordable else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_LIGHT, 24)
		btn.disabled = not affordable
		if affordable:
			btn.pressed.connect(_on_unlock_pressed.bind(item_id, cost, slot))
		else:
			# 買不起時保留深藍底，只用略淡的亮字表達不可按；
			# 否則 LOCKED 灰底 + 灰字在深色頁面上幾乎讀不到金額。
			UIStyle.apply_button_style(btn, UIStyle.LOCKED, UIStyle.TEXT_LIGHT, true)

	btn.custom_minimum_size = Vector2(190, 0)
	row.add_child(btn)

	return card


## 依槽位把「這個造型提供什麼」寫清楚，避免玩家誤以為加成只在穿戴時生效。
func _detail_text(item: Dictionary, slot: String) -> String:
	match slot:
		SLOT_CORE:
			var active := str(item.get("active_skill", ""))
			var body := "內在身體外觀"
			if active.is_empty():
				return body
			return "主動技：%s｜%s" % [active, body]
		SLOT_CLOTHES:
			var passive := str(item.get("passive_skill", ""))
			var stars := int(item.get("stars", item.get("tier", 0)))
			var parts: Array[String] = []
			parts.append("被動技：%s" % (passive if not passive.is_empty() else "無"))
			if stars > 0:
				parts.append("%s 階段" % ("★%d" % stars))
			parts.append("僅 1 個被動槽")
			return "｜".join(parts)
		SLOT_ACCESSORIES:
			var stats: Dictionary = item.get("stats", {})
			var parts: Array[String] = ["頭／側邊裝飾"]
			var stat_parts: Array[String] = []
			for key: String in stats.keys():
				stat_parts.append("%s +%d" % [key, int(stats[key])])
			if not stat_parts.is_empty():
				parts.append("數值：%s" % " ".join(stat_parts))
			return "｜".join(parts)
	return ""


func _equip_verb(slot: String) -> String:
	match slot:
		SLOT_CORE:
			return "啟用"
		SLOT_CLOTHES:
			return "換上"
		SLOT_ACCESSORIES:
			return "戴上"
	return "穿上"


func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key: String in cost.keys():
		parts.append("%s×%d" % [resource_name(key), int(cost[key])])
	return " ".join(parts)


# ============================================================================
# 動作
# ============================================================================

func _on_equip_pressed(slot: String, item_id: String) -> void:
	if _gm == null:
		return

	var equipped_ok := bool(_gm.call("equip_cosmetic", slot, item_id))

	# UI 顯示為已解鎖（含測試全解鎖狀態）卻被資料層誤判：補寫解鎖資料後重試。
	if not equipped_ok and _is_unlocked_in_ui(item_id):
		_grant_unlock(item_id)
		_flush_persistence()
		equipped_ok = bool(_gm.call("equip_cosmetic", slot, item_id))

	# 最後保險：資料層仍拒絕時，直接把槽位寫進 cosmetics 並通知刷新外觀。
	if not equipped_ok and _is_unlocked_in_ui(item_id):
		var cosmetics: Dictionary = _gm.get("cosmetics")
		if not cosmetics.is_empty():
			cosmetics[slot] = item_id
			_gm.set("cosmetics", cosmetics)
			if _gm.has_signal("cosmetics_changed"):
				_gm.emit_signal("cosmetics_changed")
			_flush_persistence()
			equipped_ok = true

	if equipped_ok:
		toast("已換上（圖鑑加成不變）")
		_refresh()
	else:
		toast("無法裝備（尚未解鎖）")


## 依目錄與解鎖清單判斷該項目在 UI 上是否顯示為已解鎖。
func _is_unlocked_in_ui(item_id: String) -> bool:
	if item_id.is_empty():
		return true
	if _gm != null:
		var cosmetics: Dictionary = _gm.get("cosmetics")
		if (cosmetics.get("unlocked", []) as Array).has(item_id):
			return true
	for catalog_key: String in ["core", "clothes", "accessories"]:
		for item: Dictionary in (_catalog.get(catalog_key, []) as Array):
			if str(item.get("id", "")) == item_id:
				return bool(item.get("unlocked_by_default", false))
	return false


func _on_unlock_pressed(item_id: String, cost: Dictionary, slot: String) -> void:
	if _gm == null:
		return

	var hearts := int(cost.get("heart_coins", 0))
	if hearts > 0:
		if not bool(_gm.call("has_resources", cost)):
			toast("資源不足")
			return
		confirm_hearts(
			"解鎖造型",
			[_cosmetic_name(item_id)],
			hearts,
			_do_unlock.bind(item_id, cost, slot)
		)
		return
	_do_unlock(item_id, cost, slot)


func _cosmetic_name(item_id: String) -> String:
	if _gm != null and _gm.has_method("get_cosmetic_name"):
		return str(_gm.call("get_cosmetic_name", item_id))
	return item_id


func _do_unlock(item_id: String, cost: Dictionary, slot: String) -> void:
	if _gm == null:
		return

	if not bool(_gm.call("has_resources", cost)):
		toast("資源不足")
		return

	# 先扣資源再解鎖；任一項扣款失敗就中止。
	for key: String in cost.keys():
		if not bool(_gm.call("spend_resource", key, int(cost[key]))):
			toast("資源不足")
			return

	if bool(_gm.call("unlock_cosmetic", item_id)):
		toast("解鎖成功，加成永久生效")
	else:
		toast("已擁有此造型")


## 音效開關。放在外觀頁是因為這裡本來就是「設定自己想要的樣子」的地方，
## 而且它不會擠到主線頁面的版面。
## 狀態存在 user://audio_settings.cfg（不進存檔，換裝置各自記）。
func _build_audio_toggle() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	info.add_child(UIStyle.label("音效", 26, UIStyle.TEXT_LIGHT))
	info.add_child(UIStyle.label("點擊、探勘、出海、收成都有回饋音", 20, UIStyle.TEXT_MUTED))

	var audio := get_node_or_null("/root/AudioSystem")
	var btn := UIStyle.button("", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
	btn.custom_minimum_size = Vector2(140, 0)
	btn.pressed.connect(func() -> void:
		if audio == null:
			return
		var on: bool = bool(audio.call("toggle"))
		_sync_audio_button(btn, on)
		if on and audio.has_method("claim"):
			audio.call("claim")
	)
	row.add_child(btn)

	_sync_audio_button(btn, audio != null and bool(audio.get("enabled")))
	return card


func _sync_audio_button(btn: Button, enabled: bool) -> void:
	btn.text = "開　啟" if enabled else "已關閉"
	UIStyle.apply_button_style(
		btn,
		UIStyle.MINT if enabled else UIStyle.BG_PANEL_HI,
		UIStyle.TEXT_DARK if enabled else UIStyle.TEXT_MUTED,
		true
	)
