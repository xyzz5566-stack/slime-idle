extends UIModal

## ============================================================================
## JobSelectModal.gd — Lv.10 突破後的「轉職覺醒」彈窗
##
## 為什麼要重做：
##   舊版只是三張卡＋一顆確認鍵，玩家看不出「轉職到底改變了什麼」。
##   Lv.10 是這款遊戲第一個真正的分岔點（被動天賦＋戰鬥技能流派＋職業頭飾），
##   所以這裡把「選職業 → 看專精 → 確認覺醒」拆成三個步驟，
##   並且把實際生效的數字（不是只有文案）印出來給玩家核對。
##
## 鐵則：
##   - 不點背景關閉、不給「稍後再說」：突破完成就是要選一個。
##     （重置後的路徑允許稍後，因為玩家是主動來重選的。）
##   - 數值一律問 SlimeLevelSystem，這裡不自己算加成。
## ============================================================================

signal job_confirmed(job_id: String)

var cancel_allowed: bool = false
var _slime: Node = null
var _selected: String = ""
var _cards: Dictionary = {}
var _confirm_btn: Button = null
var _hint: Label = null
## 目前顯示的步驟：0 = 選職業，1 = 專精確認。
var _step: int = 0
var _detail_box: VBoxContainer = null
var _card_box: VBoxContainer = null
var _card_scroll: ScrollContainer = null
var _title: Label = null
var _sub: Label = null


func _ready() -> void:
	_slime = get_node_or_null("/root/SlimeLevelSystem")
	super._ready()
	_card.custom_minimum_size = Vector2(940, 0)


func _build_content(box: VBoxContainer) -> void:
	_title = UIStyle.title("轉職覺醒", 46, UIStyle.CARD_GOLD)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)

	_sub = UIStyle.label("", 22, UIStyle.CARD_TEXT_MUTED)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_sub)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	# 步驟 0：職業卡清單。用 ScrollContainer 包起來，
	# 三張卡加上被動說明在 1920 高的直屏上剛好會頂到按鈕。
	var scroll := ScrollContainer.new()
	# 760 是「三張卡剛好不頂到按鈕」的高度。步驟 1 一定要把它收起來，
	# 否則專精頁上方會留一大片空白（scroll 的 min height 還在）。
	scroll.custom_minimum_size = Vector2(0, 760)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	_card_box = VBoxContainer.new()
	_card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_card_box)
	_card_scroll = scroll

	# 步驟 1：專精確認（只顯示被選中的那個職業的完整內容）。
	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 10)
	_detail_box.visible = false
	box.add_child(_detail_box)

	_hint = UIStyle.label("請選擇一個職業", 22, UIStyle.CARD_TEXT_MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint)

	_confirm_btn = UIStyle.button("下一步：查看專精", UIStyle.LOCKED, Color("#c3d0db"), 32)
	_confirm_btn.custom_minimum_size = Vector2(0, 88)
	_confirm_btn.disabled = true
	_confirm_btn.pressed.connect(_on_confirm)
	box.add_child(_confirm_btn)

	if cancel_allowed:
		var back := UIStyle.button("稍後再選", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
		back.pressed.connect(close)
		box.add_child(back)

	_refresh_step()


func _refresh_step() -> void:
	if _slime == null:
		return
	var jobs: Array = _slime.call("get_jobs") as Array
	var unlock := int(_slime.get("job_unlock_level"))
	if _step == 0:
		_title.text = "轉職覺醒"
		_sub.text = "Lv.%d 突破完成！職業決定常駐被動、戰鬥技能流派與專屬頭飾。" % unlock \
			+ "轉職後可花 %d 愛心幣重置（圖鑑與等級不受影響）。" % int(_slime.call("effective_reset_cost"))
		_card_scroll.visible = true
		_card_box.visible = true
		_detail_box.visible = false
		_build_cards(jobs)
		_refresh_selection()
	else:
		_title.text = "確認專精"
		_sub.text = "覺醒後會立刻套用被動天賦。技能會在戰鬥中三選一抽到。"
		_card_scroll.visible = false
		_card_box.visible = false
		_detail_box.visible = true
		_build_detail()
		_refresh_selection()


func _build_cards(jobs: Array) -> void:
	for child in _card_box.get_children():
		child.queue_free()
	_cards.clear()
	for job: Variant in jobs:
		if typeof(job) != TYPE_DICTIONARY:
			continue
		_card_box.add_child(_job_card(job as Dictionary))


func _job_card(job: Dictionary) -> Control:
	var jid := str(job.get("id", ""))
	var color := Color(str(job.get("color", "#6ee7b7")))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL_HI, 20))
	card.mouse_filter = Control.MOUSE_FILTER_STOP

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	card.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	pad.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	# 職業色圓點：沒有職業圖時最起碼認得出顏色。
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(38, 38)
	dot.add_theme_stylebox_override("panel", UIStyle.panel(color, 19))
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(dot)

	var name_label := UIStyle.title(str(job.get("name", jid)), 31, color)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)

	# 副標題不放在標題列右側：卡片右緣會被右側那排圓形捷徑鍵蓋住，
	# 右對齊的字剛好整段被吃掉（實測「近戰坦傷／護盾反擊」整句不見）。
	var role := UIStyle.label(str(job.get("title", "")), 19, UIStyle.TEXT_LIGHT)
	role.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(role)

	var passive: Dictionary = job.get("passive", {}) as Dictionary
	var passive_line := UIStyle.label(
		"【%s】%s" % [str(passive.get("name", "")), str(passive.get("desc", ""))],
		20, UIStyle.MINT)
	passive_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 一定要給 EXPAND_FILL：ScrollContainer 會用子節點的「最小寬度」排版，
	# 不設定的話長句會撐出卡片再被裁掉（實測「同等最…」被切）。
	passive_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(passive_line)

	# 專屬技能方向：列出三個技能名，玩家一眼看出流派。
	var names: Array[String] = []
	for skill: Variant in (job.get("skills", []) as Array):
		if typeof(skill) == TYPE_DICTIONARY:
			names.append(str((skill as Dictionary).get("name", "")))
	if not names.is_empty():
		var skills_line := UIStyle.label("專屬技能：%s" % "、".join(names), 19, UIStyle.TEXT_LIGHT)
		skills_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		skills_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(skills_line)

	card.gui_input.connect(_on_card_input.bind(jid))
	_cards[jid] = card
	return card


## 專精確認頁：把「這個職業實際上給你什麼」寫清楚。
func _build_detail() -> void:
	for child in _detail_box.get_children():
		child.queue_free()
	if _selected.is_empty():
		return
	var job: Dictionary = _slime.call("get_job", _selected) as Dictionary
	if job.is_empty():
		return
	var color := Color(str(job.get("color", "#6ee7b7")))

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_detail_box.add_child(head)
	var nm := UIStyle.title(str(job.get("name", "")), 38, color)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(nm)
	var tag := UIStyle.label("專精：%s" % str(job.get("title", "")), 20, UIStyle.CARD_TEXT_MUTED)
	head.add_child(tag)

	# 被動：數字全部換算成「實際生效值」，跟主頁的職業詳情同一組來源。
	var passive: Dictionary = job.get("passive", {}) as Dictionary
	_detail_box.add_child(UIStyle.label(
		"常駐被動【%s】" % str(passive.get("name", "")), 26, UIStyle.CARD_GOLD))
	var desc := UIStyle.label(str(passive.get("desc", "")), 22, UIStyle.TEXT_DARK)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_box.add_child(desc)

	var mods: Dictionary = _slime.call("get_job_modifiers") as Dictionary
	# 注意：get_job_modifiers() 讀的是「目前的 job_id」，選職業前還沒套用。
	# 所以這裡直接從被動資料算，避免顯示上一個職業的數字。
	var lines: Array[String] = []
	var hp := float(passive.get("max_hp_percent", 0.0))
	if hp > 0.0:
		lines.append("最大生命 +%d%%" % int(round(hp * 100.0)))
	var cdr := float(passive.get("cooldown_reduction", 0.0))
	if cdr > 0.0:
		lines.append("技能冷卻 -%d%%" % int(round(cdr * 100.0)))
	var elem := float(passive.get("element_damage_percent", 0.0))
	if elem > 0.0:
		lines.append("元素傷害 +%d%%" % int(round(elem * 100.0)))
	var loot := float(passive.get("battle_material_percent", 0.0))
	if loot > 0.0:
		lines.append("戰鬥素材 +%d%%" % int(round(loot * 100.0)))
	var back := float(passive.get("backfield_percent", 0.0))
	if back > 0.0:
		lines.append("後場產出 +%d%%" % int(round(back * 100.0)))
	var shield_chance := float(passive.get("shield_chance", 0.0))
	if shield_chance > 0.0:
		lines.append("受擊 %d%% 機率獲得護盾" % int(round(shield_chance * 100.0)))
	if not lines.is_empty():
		var live := UIStyle.label("實際生效：%s" % "　·　".join(lines), 22, UIStyle.MINT_DARK)
		live.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(live)

	# 技能：列名稱 + 第一級的效果摘要，讓玩家知道抽到會變什麼。
	var skills: Array = job.get("skills", []) as Array
	if not skills.is_empty():
		_detail_box.add_child(UIStyle.label("戰鬥中可抽到的專屬技能", 24, UIStyle.TEXT_DARK))
		for skill: Variant in skills:
			if typeof(skill) != TYPE_DICTIONARY:
				continue
			var s: Dictionary = skill as Dictionary
			var row := VBoxContainer.new()
			row.add_theme_constant_override("separation", 2)
			_detail_box.add_child(row)
			row.add_child(UIStyle.label(
				"・%s（%s）" % [str(s.get("name", "")), str(s.get("tag", ""))],
				22, UIStyle.CARD_GOLD))
			var sdesc := UIStyle.label(str(s.get("desc", "")), 20, UIStyle.TEXT_DARK)
			sdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.add_child(sdesc)

	var gear := UIStyle.label("專屬頭飾：%s（轉職後自動解鎖）" % str(job.get("headgear", "")),
		22, UIStyle.CARD_TEXT_MUTED)
	_detail_box.add_child(gear)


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

	var has := not _selected.is_empty()
	_confirm_btn.disabled = not has
	var label := "請選擇一個職業"
	if has:
		var job: Dictionary = _slime.call("get_job", _selected) as Dictionary
		label = "已選擇：%s" % str(job.get("name", _selected))
		if _step == 1:
			label = "確認覺醒為【%s】" % str(job.get("name", _selected))
	UIStyle.apply_button_style(
		_confirm_btn,
		UIStyle.MINT if has else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if has else Color("#c3d0db"),
		not has)
	_confirm_btn.text = "下一步：查看專精" if _step == 0 else "確認覺醒"
	_hint.text = label
	_hint.add_theme_color_override(
		"font_color", UIStyle.CARD_GOLD if has else UIStyle.CARD_TEXT_MUTED)


func _on_confirm() -> void:
	if _selected.is_empty() or _slime == null:
		return
	# 先看專精再確認：避免玩家手滑就選了一個自己沒看懂的職業。
	if _step == 0:
		_step = 1
		_refresh_step()
		return

	var result: Dictionary = _slime.call("choose_job", _selected) as Dictionary
	if not bool(result.get("ok", false)):
		_hint.text = str(result.get("reason", "轉職失敗"))
		_hint.add_theme_color_override("font_color", UIStyle.CORAL)
		return
	job_confirmed.emit(_selected)
	close()
