class_name TutorialIntroModal
extends UIModal

## ============================================================================
## TutorialIntroModal.gd — 新手教學開場說明
##
## 只跳一次（存檔記 intro_seen）。目的是先講清楚「接下來會一個一個解鎖」，
## 玩家才不會以為遊戲壞了、只剩一顆戰鬥鍵能按。
##
## 不列全部七步：列出來等於又一次資訊過載。只講規則與第一步。
## ============================================================================

var _first_title: String = ""


func setup(first_title: String) -> void:
	_first_title = first_title


func _build_content(box: VBoxContainer) -> void:
	var title := UIStyle.title("歡迎來到史萊姆牧場", 38, UIStyle.CARD_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var body := UIStyle.label(
		"這款遊戲有七個系統，但一開始只會開一個。\n"
		+ "完成畫面上的引導後，下一個系統才會解鎖——\n"
		+ "這樣你就不用一次面對七個看不懂的按鈕。",
		26, UIStyle.CARD_TEXT_MUTED)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(body)

	var first := _first_title if not _first_title.is_empty() else "第一場戰鬥"
	var step_label := UIStyle.label("第一步：%s" % first, 30, UIStyle.CARD_GOLD)
	step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(step_label)

	var hint := UIStyle.label(
		"主頁最上面那張卡會一直告訴你現在該做什麼；\n"
		+ "還沒解鎖的頁籤會顯示「鎖」，點下去也會提示要先完成哪一步。",
		24, UIStyle.CARD_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	add_primary_button(box, "開始冒險", UIStyle.MINT)
