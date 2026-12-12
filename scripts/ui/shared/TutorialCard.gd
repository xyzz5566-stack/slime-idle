extends PanelContainer

## ============================================================================
## TutorialCard.gd — 主頁的「新手引導」卡
##
## 只顯示「現在這一步」：標題、目標、進度條、一顆前往鍵。
## 全部完成後整張卡隱藏（visible=false），主頁回到原本的下一步推薦卡。
##
## 為什麼不放清單：新手一次看到七件事只會更慌；一次一件事，
## 完成後卡片自己換內容，玩家永遠只需要讀一行。
##
## 2026-12-12：卡片底部加一排小鍵「重看教學／重置引導」。
##   重看教學 = 重播當前這一步的操作指引（頁面專屬的 PageTutorialPointers）。
##   重置引導 = 教學與主線進度一起歸零，方便測試「首次進入」的完整流程，
##              不用每次刪存檔或重裝。
## ============================================================================

signal action_pressed(step: Dictionary)

var _tag: Label = null
var _title: Label = null
var _goal: Label = null
var _bar: ProgressBar = null
var _count: Label = null
var _btn: Button = null
var _tutorial: Node = null


func _ready() -> void:
	add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL_HI, 20))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 16)
	add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	pad.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	_tag = UIStyle.label("新手引導", 22, UIStyle.MINT)
	_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_tag)

	_title = UIStyle.title("", 30, UIStyle.GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)

	_count = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	head.add_child(_count)

	_goal = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_goal)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 16)
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.value = 0.0
	_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 8))
	_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT, 8))
	box.add_child(_bar)

	_btn = UIStyle.button("前往", UIStyle.MINT, UIStyle.TEXT_DARK, 28)
	_btn.custom_minimum_size = Vector2(0, 76)
	_btn.pressed.connect(_on_pressed)
	box.add_child(_btn)

	# 測試／回鍋用的小鍵排：不搶「前往」的視覺重量，字級與高度都刻意收小。
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 10)
	box.add_child(tools)

	var replay_btn := UIStyle.button("重看教學", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
	replay_btn.custom_minimum_size = Vector2(0, 54)
	replay_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	replay_btn.pressed.connect(_on_replay_pressed)
	tools.add_child(replay_btn)

	var reset_btn := UIStyle.button("重置引導", UIStyle.CORAL, UIStyle.TEXT_DARK, 22)
	reset_btn.custom_minimum_size = Vector2(0, 54)
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(_on_reset_pressed)
	tools.add_child(reset_btn)

	_tutorial = get_node_or_null("/root/TutorialSystem")
	if _tutorial != null and _tutorial.has_signal("tutorial_changed"):
		_tutorial.connect("tutorial_changed", refresh)
	refresh()


func refresh() -> void:
	if _tutorial == null:
		visible = false
		return
	if not bool(_tutorial.get("enabled")):
		visible = false
		return

	var step: Dictionary = _tutorial.call("current_step") as Dictionary
	if step.is_empty():
		# 全部完成：整張卡收起來，主頁不要留一個「已全部完成」的空殼。
		visible = false
		return

	visible = true
	var index := int(_tutorial.call("current_index"))
	var total := int(_tutorial.call("total_steps"))
	var progress: Dictionary = _tutorial.call("progress_of", step) as Dictionary

	_tag.text = "新手引導 %d/%d" % [index + 1, total]
	_title.text = str(step.get("title", ""))
	_goal.text = str(step.get("goal", ""))
	_count.text = "%d/%d" % [int(progress.get("have", 0)), int(progress.get("need", 1))]
	_bar.value = clampf(
		float(progress.get("have", 0)) / maxf(1.0, float(progress.get("need", 1))), 0.0, 1.0)


func _on_pressed() -> void:
	if _tutorial == null:
		return
	var step: Dictionary = _tutorial.call("current_step") as Dictionary
	if step.is_empty():
		return
	action_pressed.emit(step)


## 指路用：給主頁的迷你史萊姆對準這顆「前往」。
func action_button() -> Button:
	return _btn


## 重播目前這一步的操作指引（直接走 UIRoot 的彈窗層）。
func _on_replay_pressed() -> void:
	if _tutorial == null:
		return
	var step: Dictionary = _tutorial.call("current_step") as Dictionary
	var page_id := str(step.get("page", "home"))
	if page_id == "home":
		page_id = "stage"
	var tree := get_tree()
	if tree == null:
		return
	var root := tree.root.get_node_or_null("UIRoot")
	if root != null and root.has_method("replay_tutorial"):
		root.call("replay_tutorial", page_id)


## 重置教學與主線，回到「第一次玩」的狀態（方便測試首次進入）。
func _on_reset_pressed() -> void:
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_method("reset_all"):
		tutorial.call("reset_all")
	var guide := get_node_or_null("/root/GuideSystem")
	if guide != null:
		if guide.has_method("reset_all"):
			guide.call("reset_all")
		if guide.has_method("reset_tutorial_mode"):
			guide.call("reset_tutorial_mode")
	refresh()
