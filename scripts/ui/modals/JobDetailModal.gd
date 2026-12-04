extends UIModal

## ============================================================================
## JobDetailModal.gd — 當前職業詳情 + 重置職業
##
## 從主頁等級旁的職業徽章打開。重置走二次確認（ConfirmModal），
## 費用一律問 SlimeLevelSystem.effective_reset_cost()——
## 成就【全能史萊姆大師】會把它永久減半，按鈕與扣款必須是同一個數字。
## ============================================================================

signal reset_done()

var _slime: Node = null
var _job: Dictionary = {}
var _feedback: Label = null


func _ready() -> void:
	_slime = get_node_or_null("/root/SlimeLevelSystem")
	if _slime != null:
		_job = _slime.call("get_job") as Dictionary
	super._ready()
	_card.custom_minimum_size = Vector2(940, 0)


func _build_content(box: VBoxContainer) -> void:
	if _job.is_empty():
		var empty := UIStyle.label("尚未轉職（Lv.10 突破後可選擇職業）", 28, UIStyle.CARD_TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(empty)
		add_primary_button(box, "關閉", UIStyle.MINT)
		return

	var color := Color(str(_job.get("color", "#6ee7b7")))
	var title := UIStyle.title(str(_job.get("name", "")), 42, color)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var role := UIStyle.label(str(_job.get("title", "")), 24, UIStyle.CARD_TEXT_MUTED)
	role.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(role)

	var passive: Dictionary = _job.get("passive", {}) as Dictionary
	box.add_child(UIStyle.label("常駐被動【%s】" % str(passive.get("name", "")), 26, UIStyle.CARD_GOLD))
	var desc := UIStyle.label(str(passive.get("desc", "")), 22, UIStyle.TEXT_DARK)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(desc)

	# 實際生效的數字（不是只抄說明）：玩家要能核對。
	var mods: Dictionary = _slime.call("get_job_modifiers") as Dictionary
	var lines: Array[String] = []
	var hp := float(mods.get("max_hp_percent", 0.0))
	if hp > 0.0:
		lines.append("最大生命 +%d%%" % int(round(hp * 100.0)))
	var cdr := float(mods.get("cooldown_reduction", 0.0))
	if cdr > 0.0:
		lines.append("技能冷卻 -%d%%" % int(round(cdr * 100.0)))
	var elem := float(mods.get("element_damage_percent", 0.0))
	if elem > 0.0:
		lines.append("元素傷害 +%d%%" % int(round(elem * 100.0)))
	var loot := float(mods.get("battle_material_percent", 0.0))
	if loot > 0.0:
		lines.append("戰鬥素材 +%d%%" % int(round(loot * 100.0)))
	var back := float(mods.get("backfield_percent", 0.0))
	if back > 0.0:
		lines.append("後場產出 +%d%%" % int(round(back * 100.0)))
	if not lines.is_empty():
		var live := UIStyle.label("目前生效：%s" % "　·　".join(lines), 22, UIStyle.MINT_DARK)
		live.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(live)

	var skill_names: Array[String] = []
	for skill: Variant in (_job.get("skills", []) as Array):
		if typeof(skill) == TYPE_DICTIONARY:
			skill_names.append(str((skill as Dictionary).get("name", "")))
	if not skill_names.is_empty():
		var skills := UIStyle.label("專屬技能：%s" % "、".join(skill_names), 22, UIStyle.TEXT_DARK)
		skills.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(skills)

	_feedback = UIStyle.label("", 20, Color("#c0392b"))
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_feedback)

	var cost := int(_slime.call("effective_reset_cost"))
	var reset_btn := UIStyle.button("重置職業（%d 愛心幣）" % cost, UIStyle.CORAL, UIStyle.TEXT_DARK, 30)
	reset_btn.custom_minimum_size = Vector2(0, 80)
	reset_btn.pressed.connect(_on_reset_pressed)
	box.add_child(reset_btn)

	add_primary_button(box, "關閉", UIStyle.MINT)


func _on_reset_pressed() -> void:
	if _job.is_empty():
		return
	var cost := int(_slime.call("effective_reset_cost"))
	var confirm: Control = load("res://scripts/ui/modals/ConfirmModal.gd").new()
	confirm.call("setup", "重置職業",
		["確定花費 %d 愛心幣重置職業並重新選擇嗎？" % cost,
		 "重置後會立刻開啟三選一，史萊姆等級、裝備與圖鑑進度都不受影響。"],
		cost)
	confirm.connect("confirmed", _do_reset)
	var parent := get_parent()
	if parent != null:
		parent.add_child(confirm)
	else:
		confirm.queue_free()


func _do_reset() -> void:
	var result: Dictionary = _slime.call("reset_job") as Dictionary
	if not bool(result.get("ok", false)):
		_feedback.text = str(result.get("reason", "重置失敗"))
		return
	reset_done.emit()
	close()
	# 立刻接著開三選一（重置的目的就是重選）。
	var parent := get_parent()
	if parent != null:
		var picker: Control = load("res://scripts/ui/modals/JobSelectModal.gd").new()
		picker.set("cancel_allowed", true)
		parent.add_child(picker)
