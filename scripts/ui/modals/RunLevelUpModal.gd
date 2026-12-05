class_name RunLevelUpModal
extends UIModal

## ============================================================================
## RunLevelUpModal.gd — 任務 6-3：局內升級三選一技能彈窗
##
## 為什麼要獨立成一個 modal：
##   三選一是弓箭傳說的核心節奏（打一打 → 停下來選一張 → 繼續），
##   塞進戰鬥畫面會擋住血條與搖桿；獨立彈窗可以在選完後直接關掉。
##
## 只負責 UI：抽取由 RunSkillPool.draft() 決定，選中的結果由呼叫端
## 套到 BattleField / RunSkillPool。這裡不做任何數值計算。
## ============================================================================

signal skill_chosen(skill_id: String)
signal skipped

var _choices: Array = []
var _title_text: String = "升級！選一張技能"


func setup(choices: Array, title_text: String = "") -> RunLevelUpModal:
	_choices = choices.duplicate(true)
	if not title_text.is_empty():
		_title_text = title_text
	return self


func get_choices() -> Array:
	return _choices.duplicate(true)


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.78)

	var title := UIStyle.label(_title_text, 46, UIStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var hint := UIStyle.label("本場有效　·　選一張立刻生效", 24, UIStyle.CARD_TEXT_MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	if _choices.is_empty():
		var empty := UIStyle.label("所有技能都已滿級", 30, UIStyle.TEXT_DARK)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(empty)
		add_primary_button(box, "繼續", UIStyle.MINT)
		return

	for raw: Variant in _choices:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = raw
		box.add_child(_build_choice_card(c))

	var skip_btn := UIStyle.button("跳過這次升級", UIStyle.BG_PANEL, UIStyle.TEXT_LIGHT, 26)
	skip_btn.pressed.connect(func() -> void:
		skipped.emit()
		close()
	)
	box.add_child(skip_btn)


func _build_choice_card(c: Dictionary) -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	card.add_child(inner)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	inner.add_child(head)

	var name_label := UIStyle.label(str(c.get("name", "技能")), 32, UIStyle.TEXT_LIGHT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)

	var lv := int(c.get("level", 1))
	var max_lv := int(c.get("max_level", 5))
	var tag_text := str(c.get("tag", ""))
	if not tag_text.is_empty():
		tag_text = "【%s】" % tag_text
	var lv_label := UIStyle.label("%s Lv.%d/%d" % [tag_text, lv, max_lv], 24,
		UIStyle.GOLD if bool(c.get("is_new", false)) else UIStyle.TEXT_MUTED)
	head.add_child(lv_label)

	var desc := UIStyle.label(str(c.get("desc", "")), 26, UIStyle.TEXT_LIGHT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(desc)

	var sid := str(c.get("id", ""))
	var pick_btn := UIStyle.button("選擇" if not bool(c.get("is_new", false)) else "新技能！",
		UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	pick_btn.pressed.connect(func() -> void:
		skill_chosen.emit(sid)
		close()
	)
	inner.add_child(pick_btn)
	return card
