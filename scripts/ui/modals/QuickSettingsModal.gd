class_name QuickSettingsModal
extends UIModal

## 玩家偏好（preload 不用等 class_name 快取重建）。
const UiPrefsScript := preload("res://scripts/ui/shared/UiPrefs.gd")

## ============================================================================
## QuickSettingsModal.gd — 頂角「設定」彈窗
##
## 四個最常動的項目：音效開關、音量加減、大額確認、重播教學；
## TASK 02-F 起再加「捕魚教學」：原本掛在捕魚頁標題列的 ? 說明搬到這裡，
## 沿用同一份 FishingHelpModal 內容，捕魚頁不再有自己的音訊／教學按鈕。
## 其他規則說明一律收在「?」PageHelpModal，不在此堆文字。
## 研究筆記已改放餐廳頁「三格神秘研究」標題列（📝 筆記），這裡不再重複入口。
## ============================================================================

const TutorialReplayScript := preload("res://scripts/ui/shared/TutorialReplay.gd")
const FishingHelpModalScript := preload("res://scripts/ui/modals/FishingHelpModal.gd")

var _page_id: String = ""
var _sound_btn: Button = null
var _volume_label: Label = null
var _confirm_btn: Button = null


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

	# 愛心幣大額支出確認：「100 心以上要再按一次」可以關掉，
	# 常買大東西的玩家不必每次都被彈窗擋一次。
	var confirm_row := HBoxContainer.new()
	confirm_row.add_theme_constant_override("separation", 12)
	box.add_child(confirm_row)
	confirm_row.add_child(UIStyle.label("大額確認", 28, UIStyle.TEXT_DARK))
	_confirm_btn = UIStyle.button("開", UIStyle.MINT, UIStyle.TEXT_DARK, 26)
	_confirm_btn.custom_minimum_size = Vector2(140, 68)
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	confirm_row.add_child(_confirm_btn)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	add_primary_button(box, "重播操作教學", UIStyle.MINT,
		func() -> void:
			close()
			TutorialReplayScript.start(_page_id))

	# 捕魚教學：玩法說明本身（不是重播指引），搬到設定裡統一入口。
	var fishing_btn := UIStyle.button("捕魚教學", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 32)
	fishing_btn.pressed.connect(_on_fishing_help)
	box.add_child(fishing_btn)

	_build_test_section(box)
	_refresh()


## 測試資源入口（TASK 07-E）：只在 data/dev_config.json 開啟
## test_unlimited_resources 時才出現，正式版（預設 false）完全看不到這兩顆按鈕。
func _build_test_section(box: VBoxContainer) -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not bool(gm.get("test_unlimited_resources")):
		return
	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	box.add_child(UIStyle.label("測試資源（僅測試版）", 24, UIStyle.TEXT_MUTED))
	var refill_res := UIStyle.button("資源全滿", UIStyle.GOLD, UIStyle.TEXT_DARK, 30)
	refill_res.pressed.connect(_on_test_refill_resources)
	box.add_child(refill_res)
	var refill_tools := UIStyle.button("魚叉／漁網補滿", UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	refill_tools.pressed.connect(_on_test_refill_tools)
	box.add_child(refill_tools)


func _on_test_refill_resources() -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("refill_test_resources"):
		gm.call("refill_test_resources")


func _on_test_refill_tools() -> void:
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null and fishing.has_method("refill_all_for_test"):
		fishing.call("refill_all_for_test")


## 關掉本彈窗，再把漁港玩法說明掛到同一層（ModalLayer），沿用原有內容。
func _on_fishing_help() -> void:
	var layer := get_parent()
	var modal: Control = FishingHelpModalScript.new()
	close()
	if layer != null and is_instance_valid(layer):
		layer.add_child(modal)


func _audio() -> Node:
	return get_node_or_null("/root/AudioSystem")


func _refresh() -> void:
	# 大額確認開關不吃 AudioSystem：先更新，避免音效系統缺席時整列不刷新。
	if _confirm_btn != null:
		var guard := UiPrefsScript.hearts_confirm_enabled()
		_confirm_btn.text = "開" if guard else "關"
		UIStyle.apply_button_style(_confirm_btn, UIStyle.MINT if guard else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if guard else UIStyle.TEXT_MUTED, true)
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


func _on_confirm_pressed() -> void:
	UiPrefsScript.set_hearts_confirm_enabled(not UiPrefsScript.hearts_confirm_enabled())
	_refresh()
