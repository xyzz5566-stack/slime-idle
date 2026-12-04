extends UIModal

## ============================================================================
## JobSelectModal.gd — Lv.10 突破後（或重置後）的「選擇轉職職業」彈窗
##
## 規則（owner）：不能點背景關閉，必須選一個。
## UIModal 的遮罩本來就不吃點擊關閉，這裡也不加返回鍵（cancel_allowed 才加）。
## ============================================================================

signal job_confirmed(job_id: String)

var cancel_allowed: bool = false
var _slime: Node = null
var _selected: String = ""
var _cards: Dictionary = {}
var _confirm_btn: Button = null
var _hint: Label = null


func _ready() -> void:
	_slime = get_node_or_null("/root/SlimeLevelSystem")
	super._ready()
	_card.custom_minimum_size = Vector2(920, 0)


func _build_content(box: VBoxContainer) -> void:
	var title := UIStyle.title("選擇轉職職業", 44, UIStyle.CARD_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var sub := UIStyle.label(
		"Lv.10 突破完成！職業決定被動天賦與戰鬥技能流派，轉職後可花 %d 愛心幣重置。"
		% int(_slime.get("job_reset_cost") if _slime != null else 50),
		22, UIStyle.CARD_TEXT_MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(sub)

	if _slime != null:
		for job: Dictionary in (_slime.call("get_jobs") as Array):
			box.add_child(_job_card(job))

	_hint = UIStyle.label("請選擇一個職業", 22, UIStyle.CARD_TEXT_MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint)

	_confirm_btn = UIStyle.button("確認轉職", UIStyle.LOCKED, Color("#c3d0db"), 34)
	_confirm_btn.custom_minimum_size = Vector2(0, 88)
	_confirm_btn.disabled = true
	_confirm_btn.pressed.connect(_on_confirm)
	box.add_child(_confirm_btn)

	if cancel_allowed:
		var back := UIStyle.button("稍後再選（已扣款，可從主頁再次選擇）",
			UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
		back.pressed.connect(close)
		box.add_child(back)


func _job_card(job: Dictionary) -> Control:
	var jid := str(job.get("id", ""))
	var color := Color(str(job.get("color", "#6ee7b7")))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL_HI, 20))
	card.mouse_filter = Control.MOUSE_FILTER_STOP

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 16)
	card.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	pad.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var name_label := UIStyle.title(str(job.get("name", jid)), 34, color)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)

	# 副標題不放在標題列右側：卡片右緣會被右側那排圓形捷徑鍵蓋住，
	# 右對齊的字剛好整段被吃掉（實測「近戰坦傷／護盾反擊」整句不見）。
	var role := UIStyle.label(str(job.get("title", "")), 20, UIStyle.TEXT_LIGHT)
	box.add_child(role)

	var passive: Dictionary = job.get("passive", {}) as Dictionary
	var passive_line := UIStyle.label(
		"【%s】%s" % [str(passive.get("name", "")), str(passive.get("desc", ""))],
		22, UIStyle.MINT)
	passive_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(passive_line)

	# 專屬技能方向：列出三個技能名，玩家一眼看出流派。
	var names: Array[String] = []
	for skill: Variant in (job.get("skills", []) as Array):
		if typeof(skill) == TYPE_DICTIONARY:
			names.append(str((skill as Dictionary).get("name", "")))
	if not names.is_empty():
		var skills_line := UIStyle.label("專屬技能：%s" % "、".join(names), 20, UIStyle.TEXT_LIGHT)
		skills_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(skills_line)

	card.gui_input.connect(_on_card_input.bind(jid))
	_cards[jid] = card
	return card


func _on_card_input(event: InputEvent, job_id: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	accept_event()
	_selected = job_id
	_refresh_selection()


func _refresh_selection() -> void:
	for jid: Variant in _cards.keys():
		var card: PanelContainer = _cards[jid] as PanelContainer
		var active := str(jid) == _selected
		var style := UIStyle.panel(
			Color("#243f57") if active else UIStyle.BG_PANEL_HI, 20,
			UIStyle.GOLD if active else Color(0, 0, 0, 0), 3 if active else 0)
		card.add_theme_stylebox_override("panel", style)

	_confirm_btn.disabled = _selected.is_empty()
	var label := "請選擇一個職業"
	if not _selected.is_empty():
		var job: Dictionary = _slime.call("get_job", _selected) as Dictionary
		label = "已選擇：%s" % str(job.get("name", _selected))
	UIStyle.apply_button_style(
		_confirm_btn,
		UIStyle.MINT if not _selected.is_empty() else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if not _selected.is_empty() else Color("#c3d0db"),
		_selected.is_empty())
	_hint.text = label
	_hint.add_theme_color_override(
		"font_color", UIStyle.CARD_GOLD if not _selected.is_empty() else UIStyle.CARD_TEXT_MUTED)


func _on_confirm() -> void:
	if _selected.is_empty() or _slime == null:
		return
	var result: Dictionary = _slime.call("choose_job", _selected) as Dictionary
	if not bool(result.get("ok", false)):
		_hint.text = str(result.get("reason", "轉職失敗"))
		_hint.add_theme_color_override("font_color", UIStyle.CORAL)
		return
	job_confirmed.emit(_selected)
	close()
