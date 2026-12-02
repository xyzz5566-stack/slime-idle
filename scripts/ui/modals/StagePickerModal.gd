class_name StagePickerModal
extends UIModal

## ============================================================================
## StagePickerModal.gd — 左右滑動選關
##
## 為什麼改成這裡：戰鬥頁原本是一條 10 列的垂直清單，直屏上整頁被
## 「尚未解鎖」佔滿，玩家看不到自己在哪一關、也看不到關卡長什麼樣。
## 現在主頁只放當前關卡的大圖示，點下去才開這個橫向輪播：
##   已通關（灰薄荷）／可挑戰（亮邊）／尚未解鎖（灰暗＋鎖頭）
## 選定後按「就用這關」，主頁那張戰前資訊卡會跟著換。
## ============================================================================

signal picked(index: int)

const CARD_W: int = 400
const CARD_H: int = 560

var _stage: Node = null
var _selected: int = 0
var _cards: Array[Dictionary] = []
var _scroll: ScrollContainer = null


func setup(stage: Node, selected: int) -> StagePickerModal:
	_stage = stage
	_selected = selected
	return self


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.82)

	var title := UIStyle.label("選擇關卡", 46, UIStyle.MINT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	if _stage == null:
		box.add_child(UIStyle.label("關卡資料未就緒", 26, UIStyle.TEXT_DARK))
		add_primary_button(box, "關閉", UIStyle.MINT)
		return

	var count := int(_stage.call("get_stage_count"))

	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(0, CARD_H + 30)
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	box.add_child(_scroll)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_scroll.add_child(row)

	for i in range(count):
		var card := _build_card(i)
		row.add_child(card["root"])
		_cards.append(card)

	# 點卡片就是選定：直接回報並關閉，不再多一顆「就用這關」。
	# 多一顆確認鍵在直屏上要多點一次，而且卡片本身已經選中就換色，
	# 玩家會以為「已經選好了」卻沒生效。
	add_secondary_button(box, "關閉", Callable())

	# 一開就捲到目前選取的那一關，玩家不必自己找。
	call_deferred("_center_selected")


func _build_card(index: int) -> Dictionary:
	var stage_data: Dictionary = _stage.call("get_stage_by_index", index) as Dictionary
	var unlocked := bool(_stage.call("is_stage_unlocked", index))
	var cleared_through: int = int(_stage.get("highest_cleared"))

	var bg := UIStyle.BG_PANEL_HI if unlocked else UIStyle.LOCKED
	var btn := UIStyle.button("", bg, UIStyle.TEXT_LIGHT, 30)
	btn.custom_minimum_size = Vector2(CARD_W, CARD_H)
	btn.clip_contents = true

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 16
	box.offset_right = -16
	box.offset_top = 16
	box.offset_bottom = -16
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(box)

	# 主題圖（沒有圖就編號大字佔位）
	var art_holder := Control.new()
	art_holder.custom_minimum_size = Vector2(0, CARD_H - 220)
	art_holder.clip_contents = true
	art_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(art_holder)

	var placeholder := UIStyle.title("%02d" % (index + 1), 110, Color(1, 1, 1, 0.18))
	placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	art_holder.add_child(placeholder)

	var tex := _stage_texture(str(stage_data.get("id", "")))
	if tex != null:
		var art := TextureRect.new()
		art.texture = tex
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_holder.add_child(art)

	var num := UIStyle.label("%02d" % (index + 1), 30,
		UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED)
	box.add_child(num)

	var name_label := UIStyle.label(str(stage_data.get("name", "未命名")), 34,
		UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(name_label)

	var status := "尚未解鎖"
	var status_color := UIStyle.TEXT_MUTED
	if unlocked:
		if index <= cleared_through:
			status = "已通關"
		else:
			status = "可挑戰"
			status_color = UIStyle.GOLD
	box.add_child(UIStyle.label(status, 24, status_color))

	var index_copy := index
	btn.pressed.connect(func() -> void: _pick(index_copy))
	return {"root": btn, "btn": btn}


func _select(index: int) -> void:
	_selected = index
	for i in range(_cards.size()):
		var btn: Button = _cards[i]["btn"] as Button
		var active := i == index
		UIStyle.apply_button_style(
			btn,
			UIStyle.MINT if active else (UIStyle.BG_PANEL_HI if _is_unlocked(i) else UIStyle.LOCKED),
			UIStyle.TEXT_DARK if active else UIStyle.TEXT_LIGHT,
			true
		)


## 點一張已解鎖的卡片：立刻生效並關閉；未解鎖的只顯示提示。
func _pick(index: int) -> void:
	if not _is_unlocked(index):
		if _stage != null:
			UIBridge.toast(self, "尚未解鎖，請先通關前一關")
		return
	_selected = index
	picked.emit(index)
	close()


func _is_unlocked(index: int) -> bool:
	if _stage == null:
		return false
	return bool(_stage.call("is_stage_unlocked", index))


func _center_selected() -> void:
	if _scroll == null or _cards.is_empty():
		return
	var clamped := clampi(_selected, 0, _cards.size() - 1)
	var target := (CARD_W + 16) * clamped
	_scroll.scroll_horizontal = maxi(0, target - 40)
	_select(clamped)


func _stage_texture(stage_id: String) -> Texture2D:
	if stage_id.is_empty():
		return null
	for ext: String in ["png", "svg", "webp", "jpg"]:
		var path := "res://assets/stages/%s.%s" % [stage_id, ext]
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				return res as Texture2D
	return null
