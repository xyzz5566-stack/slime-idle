class_name FarmPlotModal
extends UIModal

## ============================================================================
## FarmPlotModal.gd — 農地格詳情
##
## 九宮格格子只顯示「空地 / 作物名 + 倒數」，其餘都收進這裡：
## 空地 → 選作物（列出成熟時間與成本）；生長中 → 進度與加速價；可收成 → 收成。
## ============================================================================

var _homestead: Node = null
var _index: int = -1
var _inner: VBoxContainer = null


func setup(homestead: Node, index: int) -> FarmPlotModal:
	_homestead = homestead
	_index = index
	return self


func _build_content(box: VBoxContainer) -> void:
	_inner = box
	_render()


func _render() -> void:
	for child in _inner.get_children():
		_inner.remove_child(child)
		child.queue_free()
	if _homestead == null:
		return

	var state := int(_homestead.call("get_plot_state", _index))
	if state == int(_homestead.get("PLOT_EMPTY")):
		_render_picker()
	elif state == int(_homestead.get("PLOT_GROWING")):
		_render_growing()
	else:
		_render_ready()


func _plot() -> Dictionary:
	return _homestead.call("get_plot", _index) as Dictionary


func _crop_of(plot: Dictionary) -> Dictionary:
	var cid := str(plot.get("crop_id", ""))
	return (_homestead.get("crop_by_id") as Dictionary).get(cid, {}) as Dictionary


func _render_picker() -> void:
	var title := UIStyle.label("選一種作物", 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)
	_inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 820)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inner.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	var lv := int(_homestead.call("get_level"))
	for c: Variant in (_homestead.get("crops") as Array):
		var crop: Dictionary = c as Dictionary
		var cid := str(crop.get("id", ""))
		var unlocked := lv >= int(crop.get("unlock_level", 1))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		# 明寫「這包種子收成後拿到什麼」：玩家選種子時要能比較產出，
		# 不是只看到名稱跟時間。
		var output := str(_homestead.call("get_crop_output_text", cid))
		var info := UIStyle.label(
			"%s　%s\n產出 %s" % [
				str(crop.get("name", cid)),
				UIStyle.fmt_clock(float(int(crop.get("grow_minutes", 0))) * 60.0),
				output,
			],
			24, UIStyle.TEXT_DARK if unlocked else UIStyle.TEXT_MUTED)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)

		if unlocked:
			var check: Dictionary = _homestead.call("can_plant", _index, cid) as Dictionary
			var can := bool(check.get("ok", false))
			var go := UIStyle.button("種" if can else "不足", UIStyle.MINT if can else UIStyle.LOCKED,
				UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 24)
			go.custom_minimum_size = Vector2(96, 76)
			go.disabled = not can
			go.pressed.connect(func() -> void:
				var result: Dictionary = _homestead.call("plant", _index, cid) as Dictionary
				if not bool(result.get("ok", false)):
					UIBridge.toast(self, str(result.get("reason", "無法種植")))
					return
				close()
			)
			row.add_child(go)
		else:
			row.add_child(UIStyle.label("Lv.%d" % int(crop.get("unlock_level", 1)), 22, UIStyle.TEXT_MUTED))
		list.add_child(row)

	add_secondary_button(_inner, "關閉", func() -> void: pass)


func _render_growing() -> void:
	var plot := _plot()
	var crop := _crop_of(plot)

	var title := UIStyle.label(str(crop.get("name", "作物")), 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)

	var secs := int(_homestead.call("seconds_to_ready", _index))
	_inner.add_child(UIStyle.label("剩餘 " + UIStyle.fmt_clock(float(secs)), 32, UIStyle.GOLD))

	var rush := int(_homestead.call("get_rush_cost", _index))
	var btn := UIStyle.button("加速成熟 %d 心" % rush if rush > 0 else "加速成熟",
		UIStyle.GOLD, UIStyle.TEXT_DARK, 32)
	btn.custom_minimum_size = Vector2(0, 96)
	btn.disabled = rush <= 0
	btn.pressed.connect(func() -> void:
		var result: Dictionary = _homestead.call("rush_plot", _index) as Dictionary
		if not bool(result.get("ok", false)):
			UIBridge.toast(self, str(result.get("reason", "無法加速")))
			return
		_render()
	)
	_inner.add_child(btn)
	add_secondary_button(_inner, "關閉", func() -> void: pass)


func _render_ready() -> void:
	var plot := _plot()
	var crop := _crop_of(plot)

	var title := UIStyle.label(str(crop.get("name", "作物")), 42, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inner.add_child(title)
	_inner.add_child(UIStyle.label("可以收成了", 30, UIStyle.MINT_DARK))

	var take := UIStyle.button("收成", UIStyle.MINT, UIStyle.TEXT_DARK, 34)
	take.custom_minimum_size = Vector2(0, 100)
	take.pressed.connect(func() -> void:
		var result: Dictionary = _homestead.call("harvest", _index) as Dictionary
		if not bool(result.get("ok", false)):
			UIBridge.toast(self, str(result.get("reason", "無法收成")))
			return
		var gained: Dictionary = result.get("gained", {}) as Dictionary
		var parts: Array[String] = []
		for key: Variant in gained.keys():
			parts.append("%s +%d" % [UIStyle.stat_display_name(str(key)), int(gained[key])])
		if not parts.is_empty():
			UIBridge.toast(self, "收成　" + "　".join(parts))
		close()
	)
	_inner.add_child(take)
