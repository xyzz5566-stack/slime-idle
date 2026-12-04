class_name AchievementsModal
extends UIModal

## ============================================================================
## AchievementsModal.gd — 成就清單與徽章裝備
##
## 三個分類（肝度／技術／彩蛋）各自一區，每列顯示進度條與徽章效果。
## 點一列就裝備／卸下該徽章，槽位上限由 AchievementSystem 決定。
## ============================================================================

const ACH_PATH: String = "/root/AchievementSystem"

var _ach: Node = null


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)
	# 成就一列要塞「徽章 + 三行字 + 進度條」，820px 太窄（實測右側進度會被切）。
	_card.custom_minimum_size = Vector2(940, 0)
	_ach = get_node_or_null(ACH_PATH)

	var title := UIStyle.label("成就與徽章", 46, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	if _ach == null:
		box.add_child(UIStyle.label("成就系統尚未就緒", 26, UIStyle.TEXT_DARK))
		add_primary_button(box, "知道了", UIStyle.MINT)
		return

	var summary := UIStyle.label(_summary_text(), 24, UIStyle.TEXT_DARK)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(summary)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 980)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 14)
	scroll.add_child(inner)

	for cat: Dictionary in _categories():
		inner.add_child(_category_head(cat))
		for id: String in _ids_in_category(str(cat.get("id", ""))):
			inner.add_child(_row(id))

	add_primary_button(box, "關閉", UIStyle.MINT)


func _categories() -> Array[Dictionary]:
	# 分類從 achievements.json 讀（AchievementSystem 不另存分類表）。
	var file := FileAccess.open("res://data/achievements.json", FileAccess.READ)
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var out: Array[Dictionary] = []
	for raw: Variant in ((parsed as Dictionary).get("categories", []) as Array):
		if typeof(raw) == TYPE_DICTIONARY:
			out.append(raw)
	return out


## 分類標題：奶油底上直接印亮金色系會幾乎看不見，
## 所以前面放一條原色小色塊，字本身用深色。
func _category_head(cat: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var dot := UIStyle.panel_container(UIStyle.panel(Color(str(cat.get("color", "#ffd166"))), 6))
	dot.custom_minimum_size = Vector2(10, 30)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)

	var head := UIStyle.label(str(cat.get("name", "")), 30, UIStyle.TEXT_DARK)
	head.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(head)
	return row


func _ids_in_category(category: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in (_ach.get("order") as Array):
		var def: Dictionary = _ach.call("definition_of", id) as Dictionary
		if str(def.get("category", "")) == category:
			out.append(id)
	return out


func _summary_text() -> String:
	var max_slots := int(_ach.get("max_equipped"))
	var equipped: Array = _ach.get("equipped") as Array
	var claimable := 0
	for id: String in (_ach.get("order") as Array):
		if bool(_ach.call("can_claim_reward", id)):
			claimable += 1
	var text := "已解鎖 %d／%d　·　展示槽 %d／%d" % [
		_unlocked_count(), (_ach.get("order") as Array).size(), equipped.size(), max_slots
	]
	if claimable > 0:
		text += "　·　● %d 項可領取" % claimable
	return text


func _unlocked_count() -> int:
	var n := 0
	for id: String in (_ach.get("order") as Array):
		if bool(_ach.call("is_unlocked", id)):
			n += 1
	return n


## 一列：徽章小方塊 + 名稱 / 條件 + 效果，右側顯示狀態或進度。
func _row(id: String) -> Control:
	var def: Dictionary = _ach.call("definition_of", id) as Dictionary
	var badge: Dictionary = def.get("badge", {}) as Dictionary
	var unlocked := bool(_ach.call("is_unlocked", id))
	var equipped := bool(_ach.call("is_equipped", id))
	var progress := float(_ach.call("progress_of", id))

	# 內距一定要自己補：UIStyle.panel() 的 content margin 是 0，
	# 少了這段文字會貼著卡片邊緣（實測連徽章方塊都被切掉一半）。
	var style := UIStyle.panel(UIStyle.BG_PANEL_HI if unlocked else Color("#12222f"), 16)
	style.set_content_margin_all(14.0)
	var panel := UIStyle.panel_container(style)
	panel.custom_minimum_size = Vector2(0, 112)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	var chip := UIStyle.panel_container(UIStyle.panel(
		Color(str(badge.get("color", "#ffd166"))) if unlocked else Color("#22333f"), 14))
	var chip_style := UIStyle.panel(
		Color(str(badge.get("color", "#ffd166"))) if unlocked else Color("#22333f"), 14)
	chip.add_theme_stylebox_override("panel", chip_style)
	chip.custom_minimum_size = Vector2(56, 56)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var chip_label := UIStyle.label(
		str(badge.get("label", "?")), 30,
		UIStyle.TEXT_DARK if unlocked else UIStyle.TEXT_MUTED)
	chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(chip_label)
	row.add_child(chip)

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 窄卡片裡文字才是彈性來源：不給最小寬度，長字串才不會把整列撐出卡外。
	text_box.custom_minimum_size = Vector2(0, 0)
	text_box.add_theme_constant_override("separation", 2)
	row.add_child(text_box)

	var name_label := UIStyle.label(
		str(def.get("name", id)), 26,
		UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_box.add_child(name_label)

	var goal := int(def.get("goal", 1))
	var now := int(_ach.call("value_of", str(def.get("metric", ""))))
	var desc_text := str(def.get("desc", ""))
	# 份數直接寫在說明後面，不再於右側另佔一格：右側固定寬度標籤
	# 在 1080 寬下會被切掉尾巴（實測「0/1.0K」少一個字）。
	if goal > 1:
		desc_text += "（%s / %s）" % [UIStyle.fmt_num(mini(now, goal)), UIStyle.fmt_num(goal)]
	var desc := UIStyle.label(desc_text, 20, UIStyle.TEXT_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_box.add_child(desc)

	var effect := UIStyle.label(_effect_text(badge), 20, UIStyle.MINT)
	effect.visible = not _effect_text(badge).is_empty()
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_box.add_child(effect)

	# 獎勵寫出來，否則「領取」鍵按了什麼都不明顯。
	var reward_text := _reward_text(def)
	if not reward_text.is_empty():
		var reward_label := UIStyle.label(reward_text, 19,
			UIStyle.GOLD if bool(_ach.call("can_claim_reward", id)) else UIStyle.TEXT_MUTED)
		reward_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_box.add_child(reward_label)

	# 進度條塞在文字區裡（不放在右側）。
	# 放右側時「0/1000」這種數字會把整列的最小寬度撐過卡片，
	# 右邊被切掉一格（實測 1080 寬下最後 20px 不見）。
	if not unlocked:
		var prow := HBoxContainer.new()
		prow.add_theme_constant_override("separation", 10)
		text_box.add_child(prow)

		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 14)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = progress
		bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 7))
		bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.GOLD, 7))
		prow.add_child(bar)

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	# 可領取獎勵：紅點 + 「領取」。owner 要求「達成後手動領取」，
	# 所以不能自動發；紅點只在真的還有東西可領時亮。
	if bool(_ach.call("can_claim_reward", id)):
		var claim := UIStyle.button("領取", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
		claim.custom_minimum_size = Vector2(96, 52)
		claim.pressed.connect(func() -> void:
			var r: Dictionary = _ach.call("claim_reward", id) as Dictionary
			if not bool(r.get("ok", false)):
				UIBridge.toast(self, str(r.get("reason", "無法領取")))
				return
			var granted: Dictionary = r.get("granted", {}) as Dictionary
			var coins := int(granted.get("heart_coins", 0))
			if coins > 0:
				UIBridge.toast(self, "已領取 愛心幣 ×%d" % coins)
			else:
				UIBridge.toast(self, "已領取獎勵")
			_refresh_in_place()
		)
		actions.add_child(claim)

	if unlocked:
		var state := "卸下" if equipped else "裝備"
		var color := UIStyle.CORAL if equipped else UIStyle.MINT
		var btn := UIStyle.button(state, color, UIStyle.TEXT_DARK, 24)
		btn.custom_minimum_size = Vector2(96, 56)
		btn.pressed.connect(func() -> void:
			var r: Dictionary = _ach.call("toggle_equip", id) as Dictionary
			if not bool(r.get("ok", false)):
				UIBridge.toast(self, str(r.get("reason", "無法裝備")))
				return
			_refresh_in_place()
		)
		actions.add_child(btn)

	if actions.get_child_count() > 0:
		row.add_child(actions)

	return panel


func _reward_text(def: Dictionary) -> String:
	var reward: Dictionary = def.get("reward", {}) as Dictionary
	if reward.is_empty():
		return ""
	var parts: Array[String] = []
	var coins := int(reward.get("heart_coins", 0))
	if coins > 0:
		parts.append("愛心幣 ×%d" % coins)
	var perm: Variant = reward.get("permanent", {})
	if typeof(perm) == TYPE_DICTIONARY and not (perm as Dictionary).is_empty():
		var names: Dictionary = {"max_hp": "最大生命", "attack": "攻擊力", "defense": "防禦"}
		for key: Variant in (perm as Dictionary).keys():
			var k := str(key)
			var v := float((perm as Dictionary)[key])
			var shown := "+%d" % int(round(v)) if v > 0.0 else "%d" % int(round(v))
			parts.append("%s %s" % [str(names.get(k, k)), shown])
	var hg := str(reward.get("headgear", ""))
	if not hg.is_empty():
		parts.append("解鎖頭飾【%s】" % hg)
	var perk := str(reward.get("perk", ""))
	if not perk.is_empty():
		parts.append("永久特權")
	if parts.is_empty():
		return ""
	return "獎勵：%s" % "、".join(parts)


func _effect_text(badge: Dictionary) -> String:
	var pct := float(badge.get("percent", 0.0))
	if pct <= 0.0:
		return ""
	var stat := str(badge.get("stat", ""))
	var names: Dictionary = {
		"mining_speed": "挖礦速度",
		"mining_yield": "礦石產量",
		"fishing_speed": "釣魚速度",
		"cooking_speed": "烹飪速度",
		"crop_yield": "作物產量",
		"battle_atk": "攻擊力",
		"battle_hp": "生命上限",
		"battle_loot": "戰鬥掉落",
		"all_stats": "全屬性",
	}
	return "%s +%d%%" % [str(names.get(stat, stat)), int(round(pct))]


## 裝備狀態改了要重畫整份清單（進度與槽位一起更新）。
func _refresh_in_place() -> void:
	for child: Node in get_children():
		if child is CenterContainer:
			for card: Node in child.get_children():
				card.queue_free()
			break
	# 最省事的做法：關掉再開一份，避免手動重建一堆節點。
	var parent := get_parent()
	if parent == null:
		return
	var fresh: Control = (load("res://scripts/ui/modals/AchievementsModal.gd") as GDScript).new()
	parent.add_child(fresh)
	close()
