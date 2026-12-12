extends PanelContainer

## ============================================================================
## GuideBanner.gd — 主頁最上方的「新手主線」任務條
##
## 顯示 GuideSystem 的當前步驟：步驟編號、名稱、進度條、獎勵。
##   未完成 → 點整條卡切到目標分頁
##   已完成 → 按鈕亮起「領取獎勵」，點擊領獎並推進下一步
##   8 步全部領完 → 整條自動隱藏
##
## 為何不跟 TutorialCard 合併：TutorialSystem 管「解鎖」，
## GuideSystem 管「主線目標」，兩者生命週期不同，合併會互相蓋狀態。
## ============================================================================

signal action_pressed(step: Dictionary)

const FADE_TIME: float = 0.9

var _tag: Label = null
var _title: Label = null
var _goal: Label = null
var _bar: ProgressBar = null
var _count: Label = null
var _reward: Label = null
var _btn: Button = null
var _guide: Node = null
var _claiming: bool = false


func _ready() -> void:
	add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL_HI, 20))
	mouse_filter = Control.MOUSE_FILTER_STOP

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

	_tag = UIStyle.label("主線", 22, UIStyle.CORAL)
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

	_reward = UIStyle.label("", 22, UIStyle.GOLD)
	box.add_child(_reward)

	_btn = UIStyle.button("前往", UIStyle.BG_PANEL, UIStyle.TEXT_LIGHT, 28)
	_btn.custom_minimum_size = Vector2(0, 76)
	_btn.pressed.connect(_on_pressed)
	box.add_child(_btn)

	_guide = get_node_or_null("/root/GuideSystem")
	if _guide != null and _guide.has_signal("guide_changed"):
		_guide.connect("guide_changed", refresh)
	refresh()


## 指路用：迷你史萊姆要對準這顆「前往／領取獎勵」。
func action_button() -> Button:
	return _btn


func refresh() -> void:
	if _guide == null:
		visible = false
		return

	var step: Dictionary = _guide.call("current_step") as Dictionary
	if step.is_empty():
		# 8 步全部領完：整條收起來，主頁不留空殼。
		visible = false
		return

	visible = true
	var index := int(_guide.call("current_index"))
	var total := int(_guide.call("total_steps"))
	var progress: Dictionary = _guide.call("current_progress") as Dictionary
	var have := int(progress.get("have", 0))
	var need := int(progress.get("need", 1))
	var done := have >= need

	_tag.text = "主線 %d/%d" % [index + 1, total]
	_title.text = str(step.get("title", ""))
	_goal.text = str(step.get("goal", ""))
	_count.text = "%d/%d" % [have, need]
	_bar.value = clampf(float(have) / maxf(1.0, float(need)), 0.0, 1.0)
	# 進度條在完成時轉金色，跟「可領取」的按鈕一致。
	_bar.add_theme_stylebox_override(
		"fill", UIStyle.panel(UIStyle.GOLD if done else UIStyle.MINT, 8))
	_reward.text = "獎勵：" + _reward_text(progress.get("reward", {}))

	_btn.text = "領取獎勵" if done else "前往"
	UIStyle.apply_button_style(
		_btn,
		UIStyle.GOLD if done else UIStyle.BG_PANEL,
		UIStyle.TEXT_DARK if done else UIStyle.TEXT_LIGHT
	)


func _reward_text(reward: Variant) -> String:
	if typeof(reward) != TYPE_DICTIONARY:
		return "無"
	var parts: Array[String] = []
	for key: Variant in (reward as Dictionary).keys():
		var amount := int((reward as Dictionary)[key])
		if amount <= 0:
			continue
		parts.append("%s ×%d" % [ResourceNames.short(str(key)), amount])
	return "、".join(parts) if not parts.is_empty() else "無"


func _on_pressed() -> void:
	if _guide == null or _claiming:
		return
	var step: Dictionary = _guide.call("current_step") as Dictionary
	if step.is_empty():
		return
	var progress: Dictionary = _guide.call("current_progress") as Dictionary
	if int(progress.get("have", 0)) < int(progress.get("need", 1)):
		# 未完成：整條卡就是「帶我去做」的入口。
		action_pressed.emit(step)
		return

	_claiming = true
	var result: Dictionary = _guide.call("claim_and_advance") as Dictionary
	_claiming = false
	if not bool(result.get("ok", false)):
		return
	_show_fade("領取成功！" + str(result.get("next_title", "")))
	refresh()


## 領獎後的漸淡提示（自行建立、自行消滅，不依賴外殼）。
func _show_fade(text: String) -> void:
	if not is_inside_tree():
		return
	var label := UIStyle.title(text, 30, UIStyle.GOLD)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(label)
	label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	label.position.y = 4
	label.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(label, "modulate:a", 1.0, 0.15)
	tween.tween_interval(FADE_TIME)
	tween.tween_property(label, "modulate:a", 0.0, 0.45)
	tween.tween_callback(label.queue_free)
