class_name QuickSettingsModal
extends UIModal

## ============================================================================
## QuickSettingsModal.gd — 頂角「設定」彈窗
##
## 只放三個最常動的項目：音效開關、音量加減、重播教學。
## 其他規則說明一律收在「?」PageHelpModal，不在此堆文字。
## 研究筆記已改放料理頁「三格神秘研究」標題列（📝 筆記），這裡不再重複入口。
## ============================================================================

const TutorialReplayScript := preload("res://scripts/ui/shared/TutorialReplay.gd")

var _page_id: String = ""
var _sound_btn: Button = null
var _volume_label: Label = null


func setup(page_id: String) -> void:
	_page_id = page_id


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.title("設定", 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var sound_row := HBoxContainer.new()
	sound_row.add_theme_constant_override("separation", 12)
	box.add_child(sound_row)
	sound_row.add_child(UIStyle.label("音效", 28, UIStyle.TEXT_DARK))
	_sound_btn = UIStyle.button("開", UIStyle.MINT, UIStyle.TEXT_DARK, 26)
	_sound_btn.custom_minimum_size = Vector2(140, 68)
	_sound_btn.pressed.connect(_on_sound_pressed)
	sound_row.add_child(_sound_btn)

	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 12)
	box.add_child(vol_row)
	vol_row.add_child(UIStyle.label("音量", 28, UIStyle.TEXT_DARK))
	var minus := UIStyle.button("－", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	minus.custom_minimum_size = Vector2(88, 68)
	minus.pressed.connect(_on_volume.bind(-0.1))
	vol_row.add_child(minus)
	_volume_label = UIStyle.label("100%", 28, UIStyle.TEXT_DARK)
	_volume_label.custom_minimum_size = Vector2(120, 0)
	_volume_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vol_row.add_child(_volume_label)
	var plus := UIStyle.button("＋", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	plus.custom_minimum_size = Vector2(88, 68)
	plus.pressed.connect(_on_volume.bind(0.1))
	vol_row.add_child(plus)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	add_primary_button(box, "重播操作教學", UIStyle.MINT,
		func() -> void:
			close()
			TutorialReplayScript.start(_page_id))

	_refresh()


func _audio() -> Node:
	return get_node_or_null("/root/AudioSystem")


func _refresh() -> void:
	var audio := _audio()
	if audio == null:
		return
	if _sound_btn != null:
		var on := bool(audio.get("enabled"))
		_sound_btn.text = "開" if on else "關"
		UIStyle.apply_button_style(_sound_btn, UIStyle.MINT if on else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if on else UIStyle.TEXT_MUTED, true)
	if _volume_label != null:
		_volume_label.text = "%d%%" % int(round(float(audio.get("volume_scale")) * 100.0))


func _on_sound_pressed() -> void:
	var audio := _audio()
	if audio == null:
		return
	audio.call("toggle")
	_refresh()


func _on_volume(delta: float) -> void:
	var audio := _audio()
	if audio == null:
		return
	audio.call("set_volume", clampf(float(audio.get("volume_scale")) + delta, 0.0, 1.0))
	_refresh()
