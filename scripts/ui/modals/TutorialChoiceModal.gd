class_name TutorialChoiceModal
extends UIModal

## ============================================================================
## TutorialChoiceModal.gd — 開場教程分流選擇
##
## tutorial_mode 尚未選擇時（全新帳號）彈一次：
##   「新手教程」= 只開 home + battle，其餘分頁依里程碑解鎖。
##   「跳過教程」= 五個分頁全開，並發起步禮包（金幣300／小麥種子5／炸彈2／魚叉5）。
## ============================================================================

signal mode_chosen(skip: bool)


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.86)

	var title := UIStyle.title("第一次玩？", 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var body := UIStyle.label(
		"想一步步學會釣魚、農場、烹飪與挖礦，選「新手教程」；\n"
		+ "已經熟悉這類遊戲，選「跳過教程」直接開五個分頁並領起步禮包。",
		26, UIStyle.TEXT_DARK)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(body)

	var newbie := UIStyle.button("新手教程", UIStyle.MINT, UIStyle.TEXT_DARK, 34)
	newbie.pressed.connect(func() -> void: _choose(false))
	box.add_child(newbie)

	var skip := UIStyle.button("跳過教程（領起步禮包）", UIStyle.GOLD, UIStyle.TEXT_DARK, 32)
	skip.pressed.connect(func() -> void: _choose(true))
	box.add_child(skip)

	var gift := UIStyle.label("起步禮包：金幣 300、小麥種子 5、炸彈 2、魚叉 5", 22, UIStyle.LOCKED)
	gift.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gift.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(gift)


func _choose(skip: bool) -> void:
	mode_chosen.emit(skip)
	close()


## 測試／無互動流程用：不經按鈕直接套用選擇。
func apply_choice(skip: bool) -> void:
	_choose(skip)
