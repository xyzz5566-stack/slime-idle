extends UIPage

## ============================================================================
## home/page.gd — 主頁分頁：史萊姆 + 排名
##
## 一律從 GameManager 讀即時值並訂閱 signal，不在本地快取數值，
## 避免「顯示的和實際的不同步」這類經典 bug。
##
## 這一頁被包在 home/hub.gd 的分頁外框裡（embedded=true），
## 外框已經提供標題列與資源列，所以這裡只畫史萊姆本身。
## ============================================================================

var _slime: SlimeView = null
var _rank_label: Label = null


func _build_body() -> void:
	var column := content()
	column.add_theme_constant_override("separation", UIStyle.GAP)

	column.add_child(_build_slime_area())


## 中央：史萊姆 + 名字 + 排名
func _build_slime_area() -> Control:
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, 700)

	_slime = SlimeView.new()
	_slime.set_anchors_preset(Control.PRESET_CENTER)
	_slime.custom_minimum_size = Vector2(560, 560)
	_slime.position = Vector2(-280, -280)
	holder.add_child(_slime)

	# 點擊史萊姆 → 跳一下（回饋感）
	var btn := Button.new()
	btn.flat = true
	# 這顆按鈕蓋滿整個史萊姆區，一旦被點到就會拿到焦點，
	# 預設 focus 樣式會在整個區塊外圍畫一圈白框——看起來像版面壞掉。
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(func() -> void:
		if _slime != null:
			_slime.play_bounce(1.0)
	)
	holder.add_child(btn)

	_rank_label = UIStyle.label("排名 —", 30, UIStyle.TEXT_MUTED)
	_rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rank_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_rank_label.offset_top = -96.0
	_rank_label.offset_bottom = -40.0
	holder.add_child(_rank_label)

	return holder


# ============================================================================
# 資料綁定
# ============================================================================

func _connect_signals() -> void:
	if _gm == null:
		push_warning("HomePage: 找不到 GameManager")
		return

	if _gm.has_signal("cosmetics_changed"):
		_gm.connect("cosmetics_changed", _on_cosmetics_changed)
	if _gm.has_signal("game_loaded"):
		_gm.connect("game_loaded", _refresh)

	# 排名隨戰力/進度變動，首頁的「排名 N」要跟著跑，不能等下次重進頁面。
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking != null and cooking.has_signal("rank_updated"):
		cooking.connect("rank_updated", _on_rank_updated)


func _on_rank_updated(_rank: int) -> void:
	_refresh_rank()


func _refresh() -> void:
	if _gm == null:
		return

	_on_cosmetics_changed(_gm.get("cosmetics"))
	_refresh_rank()


func _on_cosmetics_changed(cosmetics: Dictionary) -> void:
	if _slime == null:
		return
	_slime.set_cosmetics(
		str(cosmetics.get("headwear_id", "")),
		str(cosmetics.get("expression_id", ""))
	)


func _refresh_rank() -> void:
	if _rank_label == null:
		return

	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		_rank_label.text = "排名 —"
		return

	var rank := int(cooking.get("player_rank"))
	var threshold := _rank_threshold()

	# 一句話講清楚現在好不好：不要讓玩家自己解釋名次。
	if rank > threshold:
		_rank_label.text = "排名 %d　·　落後了，多煮料理可追上" % rank
		_rank_label.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		_rank_label.text = "排名 %d　·　進度正常" % rank
		_rank_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func _rank_threshold() -> int:
	var gm_node := gm()
	if gm_node != null and gm_node.has_method("get_rank_threshold"):
		return int(gm_node.call("get_rank_threshold"))
	return 50
