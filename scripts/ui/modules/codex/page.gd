extends UIPage

## ============================================================================
## codex/page.gd — 圖鑑（多分頁）
##
## 資料全部來自 CodexSystem（永久進度，重置職業不會清）。
## 這一頁只負責顯示與呼叫 claim()，不自己判斷解鎖條件——
## 條件只有一份（CodexSystem），UI 自己再判一次必定會不同步。
##
## 分頁（任務 3-2）：
##   四大收集：魚類 / 礦石 / 料理 / 種子（走 category_entries）
##   舊有分類：職業 / 技能（走 entries_of，獎勵仍在，不能藏起來）
##
## 每列固定顯示：
##   已解鎖 → 稀有度色塊、名稱、說明、來源提示、領取鍵
##   未解鎖 → 剪影「？」、名稱「？？？」、解鎖條件、來源提示（不洩漏定位描述）
## ============================================================================

const CATEGORY_TABS: Array[Dictionary] = [
	{"id": "fish", "name": "魚類", "source": "出海取得"},
	{"id": "ore", "name": "礦石", "source": "探勘取得"},
	{"id": "recipe", "name": "料理", "source": "料理解鎖"},
	{"id": "seed", "name": "種子", "source": "種植解鎖"},
	{"id": "crop", "name": "農作", "source": "收成取得"},
	{"id": "jobs", "name": "職業", "source": "轉職解鎖"},
	{"id": "skills", "name": "技能", "source": "戰鬥取得"},
	{"id": "core", "name": "核心", "source": "取得解鎖"},
	{"id": "clothes", "name": "衣服", "source": "取得解鎖"},
	{"id": "accessories", "name": "飾品", "source": "取得解鎖"},
]

## 走舊 entries_of 的分頁；其餘一律走分類查詢。
const LEGACY_TABS: Array[String] = ["jobs", "skills", "crop"]

## 取得即永久生效的裝備分類：這一頁要顯示每件的永久屬性加成與累計總加成。
const PERMANENT_TABS: Array[String] = ["core", "clothes", "accessories"]

## 永久屬性加成文字表（與面板上的 key 對應；查不到就原樣顯示 key）。
const STAT_NAMES: Dictionary = {
	"attack_percent": "攻擊力",
	"max_hp_percent": "最大生命",
	"defense_percent": "防禦（減傷）",
	"battle_exp_percent": "戰鬥經驗",
	"battle_loot_percent": "戰鬥掉落",
	"cooking_gain_percent": "料理效果",
	"farm_yield_percent": "農莊產出",
	"fish_yield_percent": "漁場產出",
	"mine_yield_percent": "礦場產出",
}

const RARITY_COLORS: Dictionary = {
	"N": "#9aa7b4",
	"R": "#6ee7b7",
	"SR": "#8ecae6",
	"SSR": "#c9a4ff",
	"UR": "#ffd166",
}

var _codex: Node = null
var _active_tab: String = "fish"
var _tab_buttons: Dictionary = {}
var _list_box: VBoxContainer = null
var _summary_label: Label = null
var _set_label: Label = null
var _sets_box: VBoxContainer = null
var _tab_progress: Dictionary = {}   ## tab_id -> Label（分頁上的 x/y）


# ----------------------------------------------------------------------------
# 安全存取：CodexSystem 可能尚未註冊、方法可能不存在、回傳可能是 null。
# 只要任何一處直接 .call() / as Dictionary 爆掉，_build_body 之後的卡片迴圈
# 就不會跑完，畫面看起來就是「整個分頁全空白」。
# ----------------------------------------------------------------------------

func _codex_node() -> Node:
	if _codex != null and is_instance_valid(_codex):
		return _codex
	_codex = get_node_or_null("/root/CodexSystem")
	if _codex == null and is_inside_tree():
		var root := get_tree().root
		if root != null:
			_codex = root.get_node_or_null("CodexSystem")
	return _codex


func _call_codex(method: StringName, args: Array = []) -> Variant:
	var node := _codex_node()
	if node == null or not node.has_method(method):
		return null
	return node.callv(method, args)


func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value as Dictionary
	return {}


func _as_array(value: Variant) -> Array:
	if value is Array:
		return value as Array
	return []


func _num(value: Variant) -> float:
	if value is int or value is float:
		return float(value)
	return 0.0


func _build_body() -> void:
	_codex = get_node_or_null("/root/CodexSystem")
	build_header()
	_build_top()
	_build_tabs()
	_build_sets_panel()

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content().add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_list_box)

	# 圖鑑資料可能在玩家逛別的頁面時變動（戰鬥抽到新技能、收成新作物）。
	# 沒有這個連線，玩家得自己切換分頁才會看到新條目亮起來。
	if _codex != null and _codex.has_signal("codex_changed"):
		_codex.connect("codex_changed", _on_codex_changed)
	_refresh_all()


func _on_codex_changed() -> void:
	if is_visible_in_tree():
		_refresh_all()


# ----------------------------------------------------------------------------
# 頂部：進度摘要 + 總加成按鈕
# ----------------------------------------------------------------------------

func _build_top() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)

	_summary_label = UIStyle.label("", 26, UIStyle.TEXT_LIGHT)
	col.add_child(_summary_label)

	_set_label = UIStyle.label("", 22, UIStyle.MINT)
	_set_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_set_label)

	# 玩家最常問的一句：這要不要穿上？答案是不要。
	var note := UIStyle.label("取得即永久生效，無需手動穿戴", 18, UIStyle.TEXT_MUTED)
	note.name = "PermanentNote"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(note)

	# 按鈕往左收：右上角有四顆圓形快捷鍵（每日/地盤/市集/商店），
	# 貼齊右緣會被蓋掉（實測截圖就是這樣）。
	var bonus_btn := UIStyle.button("圖鑑總加成", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	bonus_btn.custom_minimum_size = Vector2(200, 70)
	bonus_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bonus_btn.add_theme_constant_override("outline_size", 0)
	bonus_btn.pressed.connect(_open_bonus_modal)

	var btn_holder := MarginContainer.new()
	btn_holder.add_theme_constant_override("margin_right", 96)
	btn_holder.add_theme_constant_override("margin_top", 4)
	btn_holder.add_child(bonus_btn)
	row.add_child(btn_holder)


# ----------------------------------------------------------------------------
# 分頁列
# ----------------------------------------------------------------------------

## 六個分頁排成 3×2：直屏一行放六顆會窄到按不到。
func _build_tabs() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var tab_holder := MarginContainer.new()
	tab_holder.add_theme_constant_override("margin_right", 130)
	tab_holder.add_child(grid)
	content().add_child(tab_holder)

	for tab: Dictionary in CATEGORY_TABS:
		var key := str(tab.get("id", ""))
		var btn := UIStyle.button(str(tab.get("name", key)), UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 70)
		btn.pressed.connect(_on_tab.bind(key))
		grid.add_child(btn)
		_tab_buttons[key] = btn


func _on_tab(key: String) -> void:
	_active_tab = key
	_refresh_all()


func _refresh_all() -> void:
	_refresh_tabs()
	_refresh_summary()
	_refresh_sets()
	_refresh_list()


func _refresh_tabs() -> void:
	for key: Variant in _tab_buttons.keys():
		var btn: Button = _tab_buttons[key] as Button
		var active := str(key) == _active_tab
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if active else UIStyle.BG_PANEL_HI,
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT,
			false)
		# 分頁按鈕直接顯示進度，玩家不必逐頁點開才知道哪裡有東西。
		if _codex != null:
			var block := _block_of(str(key))
			btn.text = "%s %d/%d" % [
				_tab_title(str(key)), int(block.get("unlocked", 0)), int(block.get("total", 0))]


func _tab_title(key: String) -> String:
	for tab: Dictionary in CATEGORY_TABS:
		if str(tab.get("id", "")) == key:
			return str(tab.get("name", key))
	return key


func _source_of(key: String) -> String:
	for tab: Dictionary in CATEGORY_TABS:
		if str(tab.get("id", "")) == key:
			return str(tab.get("source", ""))
	return ""


# ----------------------------------------------------------------------------
# 資料存取（一律經 CodexSystem，不在 UI 重判條件）
# ----------------------------------------------------------------------------

func _block_of(tab_id: String) -> Dictionary:
	if _codex_node() == null:
		return {"id": tab_id, "name": tab_id, "total": 0, "unlocked": 0, "entries": []}
	if LEGACY_TABS.has(tab_id):
		var source_id := "gathering" if tab_id == "crop" else tab_id
		var entries: Array = []
		for raw_entry: Variant in _as_array(_call_codex("entries_of", [source_id])):
			if not (raw_entry is Dictionary):
				continue
			var e: Dictionary = raw_entry as Dictionary
			# 農作分頁只收作物；魚／礦各有自己的分頁，不能重複列。
			if tab_id == "crop" and not str(e.get("id", "")).begins_with("crop:"):
				continue
			entries.append(e)
		var got := 0
		for e: Dictionary in entries:
			if bool(e.get("unlocked", false)):
				got += 1
		return {"id": tab_id, "name": _tab_title(tab_id),
			"total": entries.size(), "unlocked": got, "entries": entries}
	var block: Dictionary = _as_dict(_call_codex("category_entries", [tab_id]))
	if block.is_empty():
		return {"id": tab_id, "name": _tab_title(tab_id), "total": 0, "unlocked": 0, "entries": []}
	if not (block.get("entries", []) is Array):
		block["entries"] = []
	if not block.has("total"):
		block["total"] = (block.get("entries", []) as Array).size()
	if not block.has("unlocked"):
		var unlocked := 0
		for raw_entry: Variant in (block.get("entries", []) as Array):
			if raw_entry is Dictionary and bool((raw_entry as Dictionary).get("unlocked", false)):
				unlocked += 1
		block["unlocked"] = unlocked
	return block


func _refresh_summary() -> void:
	if _summary_label == null:
		return
	var total := 0
	var got := 0
	var claimable := 0
	for tab: Dictionary in CATEGORY_TABS:
		var block := _block_of(str(tab.get("id", "")))
		total += int(block.get("total", 0))
		got += int(block.get("unlocked", 0))
		for raw_entry: Variant in _as_array(block.get("entries", [])):
			if not (raw_entry is Dictionary):
				continue
			var entry: Dictionary = raw_entry as Dictionary
			if bool(entry.get("unlocked", false)) and not bool(entry.get("claimed", false)):
				claimable += 1
	var text := "圖鑑進度 %d / %d" % [got, total]
	if claimable > 0:
		text += "　·　🔴 %d 項可領取" % claimable
	_summary_label.text = text

	var sets := _as_array(_call_codex("active_sets"))
	if sets.is_empty():
		_set_label.text = "尚未啟動任何套裝加成"
		_set_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	else:
		var names: Array[String] = []
		for raw_set: Variant in sets:
			if not (raw_set is Dictionary):
				continue
			names.append("【%s】" % str((raw_set as Dictionary).get("name", "")))
		_set_label.text = "已啟動：%s" % "".join(names)
		_set_label.add_theme_color_override("font_color", UIStyle.MINT)


# ----------------------------------------------------------------------------
# 套裝進度（任務 4-2）
# ----------------------------------------------------------------------------

## 每個分頁要顯示哪一組套裝。
## category = 用 require_category 宣告的新式套裝；domain = require_domain 的
## 舊式全收集套裝（農莊／漁場／礦場）。兩者都不寫＝整個 section 的套裝。
## 為什麼要分開：gathering 一個 section 同時裝了農／漁／礦三組，
## 只靠 section 過濾會讓「魚類」分頁列出農莊套裝（實測 5 列 vs 應有 2 列）。
const TAB_SET_FILTERS: Dictionary = {
	"fish": {"category": "fish", "domain": "fish"},
	"ore": {"category": "ore", "domain": "mine"},
	"seed": {"category": "seed", "domain": "farm"},
	"recipe": {"category": "recipe", "sections": ["recipes"]},
	"crop": {"domain": "farm"},
	"jobs": {"sections": ["jobs"]},
	"skills": {"sections": ["skills"]},
	"core": {"category": "core"},
	"clothes": {"category": "clothes"},
	"accessories": {"category": "accessories"},
}


func _build_sets_panel() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	content().add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)
	head.add_child(UIStyle.label("套裝進度", 24, UIStyle.GOLD))
	var more := UIStyle.button("加成總覽", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 20)
	more.custom_minimum_size = Vector2(170, 56)
	more.pressed.connect(_open_bonus_modal)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(more)

	_sets_box = VBoxContainer.new()
	_sets_box.add_theme_constant_override("separation", 8)
	col.add_child(_sets_box)


func _refresh_sets() -> void:
	if _sets_box == null:
		return
	for child in _sets_box.get_children():
		child.queue_free()

	var filter: Dictionary = _as_dict(TAB_SET_FILTERS.get(_active_tab, {}))
	var shown := 0
	for raw: Variant in _as_array(_call_codex("set_progress")):
		if not (raw is Dictionary):
			continue
		var st: Dictionary = raw as Dictionary
		if not _set_matches(st, filter):
			continue
		_sets_box.add_child(_set_row(st))
		shown += 1
	if shown == 0:
		_sets_box.add_child(UIStyle.label("這個分頁還沒有套裝目標", 20, UIStyle.TEXT_MUTED))


## 這組套裝屬不屬於目前分頁。
## 三種宣告方式互斥，任一命中即可；都沒有宣告的（舊式 require_ids）用 section 判。
func _set_matches(st: Dictionary, filter: Dictionary) -> bool:
	var cat := str(st.get("category", ""))
	var dom := str(st.get("domain", ""))
	var sections: Array = filter.get("sections", []) as Array
	if cat.is_empty() and dom.is_empty() and not sections.is_empty():
		return sections.has(str(st.get("section_id", "")))
	if not cat.is_empty() and cat == str(filter.get("category", "")):
		return true
	if not dom.is_empty() and dom == str(filter.get("domain", "")):
		return true
	return false


func _set_row(st: Dictionary) -> Control:
	var active := bool(st.get("active", false))
	var need := int(st.get("need", 0))
	var have := int(st.get("have", 0))

	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	row.add_child(line)
	var name_label := UIStyle.label(str(st.get("name", "")), 22,
		UIStyle.MINT if active else UIStyle.TEXT_LIGHT)
	name_label.name = "SetName"
	line.add_child(name_label)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(gap)
	var progress_label := UIStyle.label("%d / %d" % [have, need], 20,
		UIStyle.MINT if active else UIStyle.TEXT_MUTED)
	progress_label.name = "SetProgress"
	line.add_child(progress_label)

	var bar := ProgressBar.new()
	bar.name = "SetBar"
	bar.custom_minimum_size = Vector2(0, 10)
	bar.show_percentage = false
	bar.max_value = float(maxi(need, 1))
	bar.value = float(have)
	bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 5))
	bar.add_theme_stylebox_override("fill",
		UIStyle.panel(UIStyle.MINT if active else UIStyle.GOLD, 5))
	row.add_child(bar)

	var bonus := UIStyle.label(
		("已啟動　" if active else "") + str(st.get("bonus_text", "")), 18,
		UIStyle.MINT if active else UIStyle.TEXT_MUTED)
	bonus.name = "SetBonus"
	bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(bonus)
	return row


func _refresh_list() -> void:
	if _list_box == null:
		return
	for child in _list_box.get_children():
		child.queue_free()

	var block := _block_of(_active_tab)
	var entries: Array = []
	for raw_entry: Variant in _as_array(block.get("entries", [])):
		if raw_entry is Dictionary:
			entries.append(raw_entry)
	if entries.is_empty():
		_list_box.add_child(UIStyle.label("這一頁還沒有資料", 26, UIStyle.TEXT_MUTED))
		return

	# 裝備分類先給一張「累計永久加成」卡：玩家不必逐件加總。
	if PERMANENT_TABS.has(_active_tab):
		_list_box.add_child(_permanent_summary_card(entries))

	# 有可領取的排前面：玩家一打開就看到「有事可做」。
	entries.sort_custom(func(a: Variant, b: Variant) -> bool:
		if not (a is Dictionary) or not (b is Dictionary):
			return false
		var ca := bool(a.get("unlocked", false)) and not bool(a.get("claimed", false))
		var cb := bool(b.get("unlocked", false)) and not bool(b.get("claimed", false))
		if ca != cb:
			return ca
		if bool(a.get("unlocked", false)) != bool(b.get("unlocked", false)):
			return bool(a.get("unlocked", false))
		return str(a.get("name", "")) < str(b.get("name", ""))
	)

	var source := _source_of(_active_tab)
	for raw_entry: Variant in entries:
		if raw_entry is Dictionary:
			_list_box.add_child(_entry_row(raw_entry as Dictionary, source))


func _entry_row(entry: Dictionary, source_hint: String) -> Control:
	var unlocked := bool(entry.get("unlocked", false))
	var claimed := bool(entry.get("claimed", false))
	var rarity := str(entry.get("rarity", "N"))
	var color := Color(str(RARITY_COLORS.get(rarity, "#9aa7b4")))

	var card := PanelContainer.new()
	var bg := UIStyle.BG_PANEL if unlocked else UIStyle.BG_DEEP
	card.add_theme_stylebox_override("panel", UIStyle.panel(bg, 16))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	card.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	pad.add_child(row)

	# 左：稀有度色塊；未解鎖是純剪影（連稀有度都不透露，不然就是提示）。
	var chip := PanelContainer.new()
	chip.custom_minimum_size = Vector2(76, 76)
	chip.add_theme_stylebox_override("panel",
		UIStyle.panel(color if unlocked else UIStyle.LOCKED, 14))
	row.add_child(chip)
	var chip_label := UIStyle.label(rarity if unlocked else "？", 24,
		UIStyle.TEXT_DARK if unlocked else UIStyle.TEXT_MUTED)
	chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(chip_label)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	var name_text := str(entry.get("name", ""))
	var name_label := UIStyle.label(
		name_text if unlocked else "？？？", 26,
		UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED)
	name_label.name = "EntryName"
	col.add_child(name_label)

	# 未解鎖只給「怎麼解鎖」，不顯示定位描述——不然「？？？」旁邊
	# 直接寫「遠程爆發／控場清怪」，等於把答案講出來了。
	var desc_text := str(entry.get("desc", ""))
	if not unlocked:
		desc_text = str(entry.get("unlock_hint", "尚未解鎖"))
	var desc := UIStyle.label(desc_text, 20,
		UIStyle.TEXT_MUTED if not unlocked else UIStyle.TEXT_LIGHT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.name = "EntryDesc"
	col.add_child(desc)

	# 來源提示：玩家要知道「去哪打／去哪採」才收集得到。
	if not source_hint.is_empty():
		var src := UIStyle.label("來源：%s" % source_hint, 18, UIStyle.TEXT_MUTED)
		src.name = "EntrySource"
		col.add_child(src)

	# 裝備分類：顯示這一件的永久屬性加成（未解鎖不洩漏數值）。
	if PERMANENT_TABS.has(_active_tab):
		var bonus_line := _entry_bonus_line(entry, unlocked)
		if not bonus_line.is_empty():
			var bl := UIStyle.label(bonus_line, 18,
				UIStyle.GOLD if unlocked else UIStyle.TEXT_MUTED)
			bl.name = "EntryBonus"
			bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(bl)

	# 技能條目顯示歷史最高等級。
	var progress := int(_num(entry.get("progress", 0)))
	var max_progress := int(_num(entry.get("max_progress", 1)))
	if max_progress > 1:
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 12)
		bar.show_percentage = false
		bar.max_value = float(max_progress)
		bar.value = float(progress)
		bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 6))
		bar.add_theme_stylebox_override("fill", UIStyle.panel(color, 6))
		col.add_child(bar)

	# 右：領取鍵 / 紅點
	var reward := int(_num(entry.get("reward", 0)))
	if unlocked:
		if claimed:
			row.add_child(UIStyle.label("已領取", 22, UIStyle.TEXT_MUTED))
		elif reward > 0:
			var btn := UIStyle.button("領取 +%d" % reward, UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
			btn.custom_minimum_size = Vector2(190, 70)
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			btn.pressed.connect(_on_claim.bind(str(entry.get("id", "")), reward))
			row.add_child(btn)
			# 紅點：一眼看到有東西可領。
			var dot := PanelContainer.new()
			dot.custom_minimum_size = Vector2(16, 16)
			dot.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.CORAL, 8))
			btn.add_child(dot)
	return card


## ----------------------------------------------------------------------------
## 永久屬性加成（core / clothes / accessories）
## ----------------------------------------------------------------------------

func _stat_label(key: String) -> String:
	return str(STAT_NAMES.get(key, key))


## 條目上的加成數值：相容幾種常見欄位名，取第一個非空的字典。
func _entry_bonus_values(entry: Dictionary) -> Dictionary:
	for holder: String in ["stats", "bonuses", "stat_bonus", "permanent_stats", "bonus"]:
		var raw: Variant = entry.get(holder, null)
		if raw is Dictionary and not (raw as Dictionary).is_empty():
			return (raw as Dictionary).duplicate()
	return {}


func _format_stat(key: String, value: float) -> String:
	var label := _stat_label(key)
	if key.contains("percent"):
		return "%s +%d%%" % [label, int(round(value * 100.0))]
	if is_equal_approx(value, round(value)):
		return "%s +%d" % [label, int(round(value))]
	return "%s +%.1f" % [label, value]


## 數值字典 → 「攻擊力 +10%　最大生命 +50」；空字典回空字串。
func _format_stats(values: Dictionary) -> String:
	var parts: Array[String] = []
	var keys: Array = values.keys()
	keys.sort()
	for k: Variant in keys:
		var v := _num(values[k])
		if is_zero_approx(v):
			continue
		parts.append(_format_stat(str(k), v))
	return "　".join(parts)


## 有些條目只給一句現成文字（沒有結構化數值），那就直接沿用。
func _entry_bonus_text(entry: Dictionary) -> String:
	for key: String in ["bonus_text", "stat_text", "bonus_desc"]:
		var t := str(entry.get(key, ""))
		if not t.is_empty():
			return t
	return ""


func _entry_bonus_line(entry: Dictionary, unlocked: bool) -> String:
	if not unlocked:
		return ""
	var text := _format_stats(_entry_bonus_values(entry))
	if text.is_empty():
		text = _entry_bonus_text(entry)
	if text.is_empty():
		return ""
	return "永久加成：%s" % text


## 這一分類已取得條目的加成總和；順便列出無法加總的文字型加成。
func _permanent_summary_card(entries: Array) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 16)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	card.add_child(col)

	col.add_child(UIStyle.label("本頁累計永久加成", 24, UIStyle.GOLD))

	var totals: Dictionary = {}
	var texts: Array[String] = []
	var count := 0
	for raw: Variant in entries:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw as Dictionary
		if not bool(entry.get("unlocked", false)):
			continue
		count += 1
		var values := _entry_bonus_values(entry)
		for k: Variant in values.keys():
			totals[str(k)] = _num(totals.get(str(k), 0.0)) + _num(values[k])
		if values.is_empty():
			var t := _entry_bonus_text(entry)
			if not t.is_empty():
				texts.append(t)

	var line := _format_stats(totals)
	if line.is_empty() and texts.is_empty():
		col.add_child(UIStyle.label("尚未取得任何永久加成", 20, UIStyle.TEXT_MUTED))
	else:
		if not line.is_empty():
			var main := UIStyle.label(line, 22, UIStyle.MINT)
			main.name = "PermanentTotal"
			main.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(main)
		if not texts.is_empty():
			var extra := UIStyle.label("其他：%s" % "　".join(texts), 18, UIStyle.TEXT_LIGHT)
			extra.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(extra)

	var tip := UIStyle.label("已取得 %d 件　·　取得即永久生效，無需手動穿戴" % count,
		18, UIStyle.TEXT_MUTED)
	tip.name = "PermanentTip"
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tip)
	return card


func _on_claim(entry_id: String, reward: int) -> void:
	var result: Dictionary = _as_dict(_call_codex("claim", [entry_id]))
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "領取失敗")))
		return
	toast("圖鑑獎勵：愛心幣 +%d" % int(result.get("reward", reward)))
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	FloatingText.spawn_center_top(shell, "愛心幣 +%d" % int(result.get("reward", reward)),
		UIStyle.GOLD)
	_on_tab(_active_tab)


# ----------------------------------------------------------------------------
# 總加成彈窗
# ----------------------------------------------------------------------------

func _open_bonus_modal() -> void:
	if _codex_node() == null:
		return
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(900, 0)
	card.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL, 24))
	center.add_child(card)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 24)
	card.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	pad.add_child(box)

	var title := UIStyle.title("圖鑑總加成", 38, UIStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var mods: Dictionary = _as_dict(_call_codex("get_stat_modifiers"))
	var any := false
	for key: Variant in mods.keys():
		var v := _num(mods[key])
		if v <= 0.0:
			continue
		any = true
		box.add_child(UIStyle.label(
			"%s　+%d%%" % [_stat_label(str(key)), int(round(v * 100.0))],
			26, UIStyle.MINT))
	if not any:
		box.add_child(UIStyle.label("尚未啟動任何圖鑑加成", 26, UIStyle.TEXT_MUTED))

	var hint := UIStyle.label("取得即永久生效，無需手動穿戴", 20, UIStyle.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.1)))
	for line: Variant in _as_array(_call_codex("summary_lines")):
		var l := UIStyle.label(str(line), 22, UIStyle.TEXT_LIGHT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)

	var close := UIStyle.button("關閉", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 28)
	close.pressed.connect(func() -> void:
		shade.queue_free()
		center.queue_free())
	box.add_child(close)

	add_child(shade)
	add_child(center)
