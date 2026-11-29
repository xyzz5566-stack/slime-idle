class_name OfflineRewardModal
extends UIModal

## ============================================================================
## OfflineRewardModal.gd — 離線獎勵彈窗
##
## 原本寫死在 UIRoot._show_offline_popup()，現在獨立成一個檔案，
## 改文案或改排版不會動到外殼。
## ============================================================================

var _report: Dictionary = {}


func setup(report: Dictionary) -> OfflineRewardModal:
	_report = report
	return self


func _build_content(box: VBoxContainer) -> void:
	var seconds := int(_report.get("seconds", 0))
	var rewards: Dictionary = _report.get("rewards", {})
	var capped := bool(_report.get("capped", false))

	var title := UIStyle.label("歡迎回來！", 52, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var duration_text := str(_report.get("duration_text", _format_duration(seconds)))
	var sub_text := "離線 %s" % duration_text
	if capped:
		sub_text += "（已達 12 小時上限）"
	var sub := UIStyle.label(sub_text, 30, UIStyle.TEXT_MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	for key: String in rewards.keys():
		var amount := int(rewards[key])
		if amount <= 0:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)

		var name_label := UIStyle.label(ResourceNames.full(key), 32, UIStyle.TEXT_DARK)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)

		var amount_label := UIStyle.label("+%s" % UIStyle.fmt_num(amount), 32, UIStyle.MINT_DARK)
		amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(amount_label)

		box.add_child(row)

	box.add_child(UIStyle.spacer(8))
	add_primary_button(box, "收下")


func _format_duration(seconds: int) -> String:
	var hours := seconds / 3600
	var minutes := (seconds % 3600) / 60
	if hours > 0:
		return "%d 小時 %d 分" % [hours, minutes]
	return "%d 分" % minutes
