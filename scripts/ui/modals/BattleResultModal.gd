class_name BattleResultModal
extends UIModal

## ============================================================================
## BattleResultModal.gd — 戰鬥結果彈窗
##
## 必要性：戰鬥成敗只靠 2 秒 toast 顯示，玩家常還沒看清就消失，
## 也看不到是輸在哪（被打死還是超時）。這裡把關鍵數字留在書面上。
##
## tone: "win" / "lose"
## ============================================================================

var _title: String = ""
var _lines: Array = []
var _tone: String = "win"
var _action_label: String = ""
var _action: Callable = Callable()


func setup(
	title: String, lines: Array, tone: String = "win",
	action_label: String = "", action: Callable = Callable()
) -> BattleResultModal:
	_title = title
	_lines = lines
	_tone = tone
	_action_label = action_label
	_action = action
	return self


func _build_content(box: VBoxContainer) -> void:
	# 輸了要更陰沉一點，贏了亮一點——遮罩深淺是玩家第一眼分辨勝敗的線索。
	_dim.color = Color(0, 0, 0, 0.82)

	var accent := UIStyle.MINT_DARK if _tone == "win" else UIStyle.CORAL

	var title_label := UIStyle.label(_title, 48, accent)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title_label)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	for line: Variant in _lines:
		var text := str(line)
		if text.is_empty():
			continue
		box.add_child(UIStyle.label(text, 30, UIStyle.TEXT_DARK))

	box.add_child(UIStyle.spacer(8))

	# 輸了最常見的下一步是「去煮東西變強」。讓玩家按一下就過去，
	# 不用自己找導覽列——失敗畫面上多繞一圈最傷手感。
	if not _action_label.is_empty() and _action.is_valid():
		add_secondary_button(box, _action_label, _action)

	add_primary_button(box, "確定",
		UIStyle.MINT if _tone == "win" else UIStyle.CORAL)
