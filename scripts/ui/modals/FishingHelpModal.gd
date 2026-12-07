class_name FishingHelpModal
extends UIModal

const TutorialReplayScript := preload("res://scripts/ui/shared/TutorialReplay.gd")

## ============================================================================
## FishingHelpModal.gd — 釣魚玩法說明（問號彈窗）
##
## 為什麼要搬出來：稀有度／體型×速度的說明原本直接印在頁面下方，
## 佔掉一大塊版面，玩家每次進釣魚頁都要滑過一長串數字。
## 改成標題旁一顆「?」，想看的人自己點開，主畫面留給池塘。
## ============================================================================

func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.label("釣魚玩法", 46, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 900)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 12)
	scroll.add_child(inner)

	inner.add_child(_wrap(UIStyle.label(
		"點水面射魚叉，打中第一隻魚就收工。按「撒網」再點水面，網子飛出去碰到第一隻魚後以牠為圓心整圈撈。",
		24, UIStyle.TEXT_DARK)))
	inner.add_child(_wrap(UIStyle.label("魚名顏色代表稀有度。越遠越容易遇到高稀有度。", 24, UIStyle.TEXT_DARK)))

	# 這幾行原本印在釣魚頁上方（點水面射魚…每 N 分回 1 支），
	# 佔掉一大塊版面；改成只放在這裡，主畫面留給池塘。
	var fishing_node := get_node_or_null("/root/FishingSystem")
	if fishing_node != null:
		var per_spear := int(ceil(float(fishing_node.call("_seconds_per_spear")) / 60.0))
		var per_net := int(ceil(float(fishing_node.call("_seconds_per_net")) / 60.0))
		inner.add_child(_wrap(UIStyle.label(
			"魚叉每 %d 分回 1 支、魚網每 %d 分回 1 張，離線也會回。" % [per_spear, per_net],
			24, UIStyle.TEXT_DARK)))
	inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))

	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		_build_legend(inner, fishing)

	add_primary_button(box, "知道了", UIStyle.BG_PANEL_HI)
	# 亮色「重播操作教學」：關閉彈窗後在釣魚頁播操作指引。
	box.add_child(TutorialReplayScript.make_button("fish"))


func _wrap(label: Label) -> Label:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


## 淡色系（金／薄荷／淺紫）在奶油底上對比不足；只調暗到看得清，不改成同一個顏色。
func _readable(c: Color) -> Color:
	if c.get_luminance() > 0.55:
		return c.darkened(0.42)
	return c


## 魚種清單：名稱用稀有度顏色、後面接分數，其餘全刪。
## 玩家只需要「這隻魚值多少」，顏色本身就代表稀有度，不必再寫百分比。
func _build_legend(box: VBoxContainer, fishing: Node) -> void:
	var tiers: Dictionary = {}
	for tier: Variant in (fishing.get("rarity_tiers") as Array):
		var t: Dictionary = tier as Dictionary
		tiers[str(t.get("id", ""))] = Color(str(t.get("color", "#9fd6e8")))

	var combo_table: Dictionary = fishing.get("combo_mult") as Dictionary
	for f: Variant in (fishing.get("fish_types") as Array):
		var fish: Dictionary = f as Dictionary
		var combo := "%s_%s" % [
			str(fish.get("size_class", "small")),
			str(fish.get("speed_class", "slow")),
		]
		var mult := float(combo_table.get(combo, 1.0))
		var color: Color = tiers.get(str(fish.get("rarity", "common")), Color("#9fd6e8"))
		# 彈窗是奶油底：魚種原本用稀有度原色（很淡的藍／紫），在淺底上幾乎看不見。
		# 只把文字壓暗，色相不變，玩家還是能分辨稀有度。
		box.add_child(UIStyle.label(
			"%s　%d 分" % [
				str(fish.get("name", "")),
				int(round(float(fish.get("base_score", 0)) * mult)),
			], 26, _readable(color)
		))
