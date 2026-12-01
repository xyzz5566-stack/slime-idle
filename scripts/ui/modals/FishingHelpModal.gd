class_name FishingHelpModal
extends UIModal

## ============================================================================
## FishingHelpModal.gd — 釣魚玩法說明（問號彈窗）
##
## 為什麼要搬出來：稀有度／體型×速度的說明原本直接印在頁面下方，
## 佔掉一大塊版面，玩家每次進釣魚頁都要滑過一長串數字。
## 改成標題旁一顆「?」，想看的人自己點開，主畫面留給池塘。
## ============================================================================

func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.label("釣魚玩法", 46, UIStyle.MINT)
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

	inner.add_child(UIStyle.label(
		"點水面射魚叉，打中第一隻魚就收工。按「撒網」再點水面，網子飛出去碰到第一隻魚後以牠為圓心整圈撈。",
		24, UIStyle.TEXT_DARK))
	inner.add_child(UIStyle.label("距離槍口越遠，稀有度權重越高。", 24, UIStyle.TEXT_DARK))
	inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))

	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		_build_legend(inner, fishing)
		inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
		inner.add_child(UIStyle.label(
			"體型與速度一起決定分數：小快 ×1.0、小慢 ×0.8、大慢 ×1.6、大快 ×2.5。分數越高，帶回來的魚獲越多。",
			22, UIStyle.TEXT_MUTED))

	add_primary_button(box, "知道了", UIStyle.MINT)


## 稀有度與魚種清單，數字全部取自 FishingSystem（不寫死）。
func _build_legend(box: VBoxContainer, fishing: Node) -> void:
	for tier: Variant in (fishing.get("rarity_tiers") as Array):
		var t: Dictionary = tier as Dictionary
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var tag := UIStyle.label(str(t.get("name", "")), 24, Color(str(t.get("color", "#9fd6e8"))))
		tag.custom_minimum_size = Vector2(80, 0)
		row.add_child(tag)

		var bar := UIStyle.label("近 %d%%　→　遠 %d%%" % [
			int(round(float(t.get("near", 0)))),
			int(round(float(t.get("far", 0)))),
		], 22, UIStyle.TEXT_DARK)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bar)
		box.add_child(row)

	var combo_table: Dictionary = fishing.get("combo_mult") as Dictionary
	for f: Variant in (fishing.get("fish_types") as Array):
		var fish: Dictionary = f as Dictionary
		var combo := "%s_%s" % [
			str(fish.get("size_class", "small")),
			str(fish.get("speed_class", "slow")),
		]
		var mult := float(combo_table.get(combo, 1.0))
		var text := "　%s　%s×%s　%d 分" % [
			str(fish.get("name", "")),
			"大" if str(fish.get("size_class", "small")) == "big" else "小",
			"快" if str(fish.get("speed_class", "slow")) == "fast" else "慢",
			int(round(float(fish.get("base_score", 0)) * mult)),
		]
		box.add_child(UIStyle.label(text, 22, Color(str(fish.get("color", "#9fd6e8")))))
