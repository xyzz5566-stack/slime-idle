extends UIPage

## ============================================================================
## codex/page.gd — 圖鑑（4 分頁）
##
## 資料全部來自 CodexSystem（永久進度，重置職業不會清）。
## 這一頁只負責顯示與呼叫 claim()，不自己判斷解鎖條件——
## 條件只有一份（CodexSystem），UI 自己再判一次必定會不同步。
##
## 分頁：職業與外觀 / 戰鬥技能 / 料理食譜 / 採集與魚礦
## ============================================================================

const TABS: Array[Dictionary] = [
	{"id": "jobs", "name": "職業"},
	{"id": "skills", "name": "技能"},
	{"id": "recipes", "name": "食譜"},
	{"id": "gathering", "name": "採集"},
]

const RARITY_COLORS: Dictionary = {
	"N": "#9aa7b4",
	"R": "#6ee7b7",
	"SR": "#8ecae6",
	"SSR": "#c9a4ff",
	"UR": "#ffd166",
}

var _codex: Node = null
var _active_tab: String = "jobs"
var _tab_buttons: Dictionary = {}
var _list_box: VBoxContainer = null
var _summary_label: Label = null
var _set_label: Label = null


func _build_body() -> void:
	_codex = get_node_or_null("/root/CodexSystem")
	build_header()
	_build_top()
	_build_tabs()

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


func _build_tabs() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var tab_holder := MarginContainer.new()
	tab_holder.add_theme_constant_override("margin_right", 130)
	tab_holder.add_child(row)
	content().add_child(tab_holder)

	for tab: Dictionary in TABS:
		var key := str(tab.get("id", ""))
		var btn := UIStyle.button(str(tab.get("name", key)), UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 74)
		btn.pressed.connect(_on_tab.bind(key))
		row.add_child(btn)
		_tab_buttons[key] = btn


func _on_tab(key: String) -> void:
	_active_tab = key
	_refresh_all()


func _refresh_all() -> void:
	_refresh_tabs()
	_refresh_summary()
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


func _refresh_summary() -> void:
	if _codex == null or _summary_label == null:
		return
	var total := 0
	var got := 0
	var claimable := 0
	for tab: Dictionary in TABS:
		for entry: Dictionary in (_codex.call("entries_of", str(tab.get("id", ""))) as Array):
			total += 1
			if bool(entry.get("unlocked", false)):
				got += 1
				if not bool(entry.get("claimed", false)):
					claimable += 1
	var text := "圖鑑進度 %d / %d" % [got, total]
	if claimable > 0:
		text += "　·　🔴 %d 項可領取" % claimable
	_summary_label.text = text

	var sets := _codex.call("active_sets") as Array
	if sets.is_empty():
		_set_label.text = "尚未啟動任何套裝加成"
		_set_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	else:
		var names: Array[String] = []
		for s: Variant in sets:
			names.append("【%s】" % str((s as Dictionary).get("name", "")))
		_set_label.text = "已啟動：%s" % "".join(names)
		_set_label.add_theme_color_override("font_color", UIStyle.MINT)


func _refresh_list() -> void:
	if _list_box == null or _codex == null:
		return
	for child in _list_box.get_children():
		child.queue_free()

	var entries: Array = _codex.call("entries_of", _active_tab) as Array
	if entries.is_empty():
		_list_box.add_child(UIStyle.label("這一頁還沒有資料", 26, UIStyle.TEXT_MUTED))
		return

	# 有可領取的排前面：玩家一打開就看到「有事可做」。
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := bool(a.get("unlocked", false)) and not bool(a.get("claimed", false))
		var cb := bool(b.get("unlocked", false)) and not bool(b.get("claimed", false))
		if ca != cb:
			return ca
		if bool(a.get("unlocked", false)) != bool(b.get("unlocked", false)):
			return bool(a.get("unlocked", false))
		return str(a.get("name", "")) < str(b.get("name", ""))
	)

	for entry: Dictionary in entries:
		_list_box.add_child(_entry_row(entry))


func _entry_row(entry: Dictionary) -> Control:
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

	# 左：稀有度色塊（沒有圖時就是剪影位）
	var chip := PanelContainer.new()
	chip.custom_minimum_size = Vector2(76, 76)
	chip.add_theme_stylebox_override("panel",
		UIStyle.panel(color if unlocked else UIStyle.LOCKED, 14))
	row.add_child(chip)
	var chip_label := UIStyle.label(rarity, 24,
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
	col.add_child(name_label)

	# 未解鎖只給「怎麼解鎖」，不顯示定位描述——不然「？？？」旁邊
	# 直接寫「遠程爆發／控場清怪」，等於把答案講出來了。
	var desc_text := str(entry.get("desc", ""))
	if not unlocked:
		desc_text = str(entry.get("unlock_hint", "尚未解鎖"))
	var desc := UIStyle.label(desc_text, 20,
		UIStyle.TEXT_MUTED if not unlocked else UIStyle.TEXT_LIGHT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)

	# 技能條目顯示歷史最高等級。
	var progress := int(entry.get("progress", 0))
	var max_progress := int(entry.get("max_progress", 1))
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
	var reward := int(entry.get("reward", 0))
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


func _on_claim(entry_id: String, reward: int) -> void:
	if _codex == null:
		return
	var result: Dictionary = _codex.call("claim", entry_id) as Dictionary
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
	if _codex == null:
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

	var mods: Dictionary = _codex.call("get_stat_modifiers") as Dictionary
	var names: Dictionary = {
		"attack_percent": "攻擊力",
		"max_hp_percent": "最大生命",
		"defense_percent": "防禦（減傷）",
		"battle_exp_percent": "戰鬥經驗",
		"battle_loot_percent": "戰鬥掉落",
		"cooking_gain_percent": "料理效果",
		"farm_yield_percent": "農場產出",
		"fish_yield_percent": "漁場產出",
		"mine_yield_percent": "礦場產出",
	}
	var any := false
	for key: Variant in mods.keys():
		var v := float(mods[key])
		if v <= 0.0:
			continue
		any = true
		box.add_child(UIStyle.label(
			"%s　+%d%%" % [str(names.get(str(key), str(key))), int(round(v * 100.0))],
			26, UIStyle.MINT))
	if not any:
		box.add_child(UIStyle.label("尚未啟動任何圖鑑加成", 26, UIStyle.TEXT_MUTED))

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.1)))
	for line: Variant in (_codex.call("summary_lines") as Array):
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
