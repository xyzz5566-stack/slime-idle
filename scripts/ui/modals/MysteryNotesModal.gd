class_name MysteryNotesModal
extends UIModal

## ============================================================================
## MysteryNotesModal.gd — 三格神秘研究的「📝 研究筆記」便條紙彈窗
##
## 內容三區塊：
##   (a) 已解鎖的隱藏食譜
##   (b) 史萊姆連敗 5 次撿到的線索紙條（存在 CookingSystem 存檔）
##   (c) 最近一次研發的方向提示
## 便條紙配色（淡黃底、暖色字）與一般奶油彈窗區隔，像貼在牆上的備忘。
## ============================================================================

const NOTE_BG := Color("#fdf6d8")
const NOTE_LINE := Color("#e6d9a8")
const NOTE_TEXT := Color("#4a3b1a")

var _notebook: Variant = null


func setup(cooking: Variant) -> MysteryNotesModal:
	_notebook = cooking
	return self


func _build_content(box: VBoxContainer) -> void:
	# 便條紙色帶：以淡黃橫幅標示這是「筆記」，一般奶油彈窗不帶色帶。
	var strip := ColorRect.new()
	strip.color = NOTE_BG
	strip.custom_minimum_size = Vector2(0, 6)
	box.add_child(strip)

	var title := UIStyle.label("📝 研究筆記", 42, NOTE_TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var notes: Dictionary = {}
	if _notebook != null and _notebook.has_method("get_mystery_notes"):
		notes = _notebook.call("get_mystery_notes") as Dictionary

	# (a) 已解鎖隱藏食譜（清單已由 CookingSystem 去重，這裡只負責顯示）
	box.add_child(_section_label("已解鎖的隱藏食譜"))
	var unlocked_names: Array = notes.get("unlocked_hidden_recipes", []) as Array
	if unlocked_names.is_empty():
		box.add_child(_body_label("還沒有解鎖任何隱藏食譜，繼續試吧。"))
	else:
		# 先印總數，玩家一眼知道筆記記了幾道。
		box.add_child(_body_label("共 %d 道" % unlocked_names.size()))
		for name_text: Variant in unlocked_names:
			box.add_child(_body_label("・" + str(name_text)))

	box.add_child(UIStyle.hsep(2, NOTE_LINE))

	# (b) 連敗線索紙條
	box.add_child(_section_label("史萊姆撿到的線索紙條"))
	var clues: Array = notes.get("loss_streak_clues", []) as Array
	if clues.is_empty():
		box.add_child(_body_label("目前沒有線索。連敗 5 次史萊姆會幫忙找紙條。"))
	else:
		for clue: Variant in clues:
			var label := _body_label("・" + str(clue))
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(label)

	box.add_child(UIStyle.hsep(2, NOTE_LINE))

	# (c) 最近一次研發方向
	box.add_child(_section_label("最近一次研發方向"))
	var hint := str(notes.get("last_direction_hint", ""))
	box.add_child(_body_label("・" + (hint if not hint.is_empty() else "還沒記錄任何一次研發。")))

	box.add_child(UIStyle.spacer(8))
	add_primary_button(box, "知道了", UIStyle.GOLD, func() -> void:
		# 關閉後才清紅點：讓玩家真的看到內容，未讀狀態才消失。
		if _notebook != null and _notebook.has_method("mark_mystery_notes_read"):
			_notebook.call("mark_mystery_notes_read")
	)


## 區塊小標：暖色、稍粗。
func _section_label(text: String) -> Label:
	var label := UIStyle.label(text, 26, NOTE_TEXT)
	return label


## 條列本文：淡一階的墨色。
func _body_label(text: String) -> Label:
	var label := UIStyle.label(text, 24, NOTE_TEXT.darkened(0.15))
	return label
