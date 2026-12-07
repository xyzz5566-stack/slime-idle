class_name PageHelpModal
extends UIModal

## ============================================================================
## PageHelpModal.gd — 通用分頁「?」說明彈窗
##
## 冒險／烹飪／農場原本沒有說明彈窗，只能在頁面上塞一長串文字。
## 統一改成標題旁「?」：規則收進彈窗，底部固定一顆「重播操作教學」。
## ============================================================================

const TutorialReplayScript := preload("res://scripts/ui/shared/TutorialReplay.gd")

var _page_id: String = ""
var _page_title: String = ""
var _lines: Array = []


func setup(page_id: String, page_title: String, lines: Array) -> void:
	_page_id = page_id
	_page_title = page_title
	_lines = lines


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.title("%s說明" % _page_title, 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	for line: Variant in _lines:
		var label := UIStyle.label(str(line), 26, UIStyle.TEXT_DARK)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(label)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	# 亮色按鈕：關閉彈窗後直接播該分頁的操作指引。
	add_primary_button(box, "重播操作教學", UIStyle.MINT,
		func() -> void: TutorialReplayScript.start(_page_id))
