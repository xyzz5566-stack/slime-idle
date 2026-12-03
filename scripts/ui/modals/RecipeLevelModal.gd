class_name RecipeLevelModal
extends UIModal

## ============================================================================
## RecipeLevelModal.gd — 配方等級一覽（彈窗）
##
## 為什麼搬出來：原本「配方等級」是一張常駐卡片，每道料理一列加材料明細，
## 八道料理就把烹飪頁推到好幾屏，玩家要煮東西還得先滑過一大段數字。
## 現在收進「烹飪」標題旁的按鈕，想看等級的人自己點開。
##
## 數值全部即時問 CookingSystem，這裡不寫死任何等級或材料。
## ============================================================================

func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.82)
	box.custom_minimum_size = Vector2(0, 0)

	var cooking := get_node_or_null("/root/CookingSystem")

	var title := UIStyle.label("配方等級", 46, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 1080)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 10)
	scroll.add_child(inner)

	if cooking == null:
		inner.add_child(UIStyle.label("烹飪系統未就緒", 26, UIStyle.CARD_TEXT_MUTED))
		add_primary_button(box, "關閉", UIStyle.MINT)
		return

	var ids: Array = cooking.call("get_unlocked_recipe_ids")
	if ids.is_empty():
		inner.add_child(UIStyle.label(
			"解鎖配方後，做滿指定份數就會自動升級。", 24, UIStyle.CARD_TEXT_MUTED))
		add_primary_button(box, "關閉", UIStyle.MINT)
		return

	var any_gate := false
	for recipe_id: Variant in ids:
		var rid := str(recipe_id)
		var recipe: Dictionary = cooking.call("get_recipe", rid) as Dictionary
		var level := int(cooking.call("get_recipe_level", rid))
		var max_level := int(cooking.get("recipe_max_level"))
		var mastery := int(cooking.call("get_recipe_mastery", rid))
		var need := int(cooking.call("get_mastery_need", rid))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var text := "%s　Lv.%d/%d" % [str(recipe.get("name", rid)), level, max_level]
		if need > 0:
			text += "　·　%d/%d 份" % [mastery, need]
		else:
			text += "　·　滿級"
		var label := UIStyle.label(text, 26, UIStyle.TEXT_DARK)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)

		var gate: Dictionary = cooking.call("get_recipe_breakthrough", rid) as Dictionary
		if not gate.is_empty():
			any_gate = true
			var check: Dictionary = cooking.call("can_breakthrough_recipe", rid) as Dictionary
			var can := bool(check.get("ok", false))
			var btn := UIStyle.button("突破",
				UIStyle.GOLD if can else UIStyle.LOCKED,
				UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 22)
			btn.custom_minimum_size = Vector2(150, 66)
			btn.disabled = not can
			btn.pressed.connect(_on_breakthrough.bind(rid, btn))
			row.add_child(btn)

		inner.add_child(row)

		if not gate.is_empty():
			inner.add_child(_gate_materials(gate))

	if any_gate:
		var hint := UIStyle.label(
			"每 5 級需節點突破，突破材料來自其他玩法。", 22, UIStyle.CARD_TEXT_MUTED)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inner.add_child(hint)

	add_primary_button(box, "關閉", UIStyle.MINT)


## 突破素材明細（金幣 + 稀有物），不足的缺額用紅字標出來。
func _gate_materials(gate: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)

	var db := get_node_or_null("/root/ResourceDB")
	var gm_node := get_node_or_null("/root/GameManager")
	var costs: Dictionary = (gate.get("rare", {}) as Dictionary).duplicate()
	var gold := int(gate.get("gold", 0))
	if gold > 0:
		costs["gold"] = gold

	var parts: Array[String] = []
	for key: Variant in costs.keys():
		var id := str(key)
		var need := int(costs[key])
		var have := 0
		if gm_node != null:
			have = int((gm_node.get("inventory") as Dictionary).get(id, 0))
		var res_name := id
		if db != null:
			res_name = str(db.call("short_name", id))
		var mark := "" if have >= need else "（缺 %d）" % (need - have)
		parts.append("%s %d/%d%s" % [res_name, have, need, mark])

	var label := UIStyle.label("　·　".join(parts), 22,
		UIStyle.TEXT_DARK if parts.size() > 0 else UIStyle.CARD_TEXT_MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(label)
	return box


func _on_breakthrough(recipe_id: String, btn: Button) -> void:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return
	var result: Dictionary = cooking.call("breakthrough_recipe", recipe_id) as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "配方突破到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法突破")))
	# 內容是即時建的，重開一次比就地補節點單純（而且不會留著舊材料數）。
	close()
