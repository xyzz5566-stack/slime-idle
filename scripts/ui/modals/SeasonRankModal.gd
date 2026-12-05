class_name SeasonRankModal
extends UIModal

## ============================================================================
## SeasonRankModal.gd — 賽季排行榜彈窗（任務 5-3）
##
## 顯示：剩餘天數倒數、前 50 名積分榜、個人當前名次、結算獎勵預覽。
## 資料全部來自 SeasonSystem（含後追狀態），這裡不寫任何數值。
## ============================================================================

const SEASON_PATH: String = "/root/SeasonSystem"
const LIST_LIMIT: int = 50

var _season: Node = null


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)
	_card.custom_minimum_size = Vector2(940, 0)
	_season = get_node_or_null(SEASON_PATH)

	var title := UIStyle.label("賽季榜", 46, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	if _season == null:
		box.add_child(UIStyle.label("賽季系統尚未就緒", 26, UIStyle.TEXT_DARK))
		add_primary_button(box, "知道了", UIStyle.MINT)
		return

	var info: Dictionary = _season.call("get_season_info") as Dictionary
	var rank: int = maxi(1, int(_season.call("player_rank")))
	var preview: Dictionary = _season.call("preview_reward", rank) as Dictionary

	# --- 倒數 + 個人名次 ---
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)

	var left := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var left_box := VBoxContainer.new()
	left_box.add_theme_constant_override("separation", 6)
	left.add_child(left_box)
	left_box.add_child(UIStyle.label("第 %d 季" % int(info.get("index", 0)), 22, UIStyle.TEXT_MUTED))
	left_box.add_child(UIStyle.label("剩餘 %d 天" % int(info.get("days_left", 0)), 40, UIStyle.TEXT_DARK))
	left_box.add_child(UIStyle.label(_hms(int(info.get("seconds_left", 0))), 20, UIStyle.TEXT_MUTED))
	head.add_child(left)

	var right := UIStyle.card_container(UIStyle.BG_PANEL, 18)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 6)
	right.add_child(right_box)
	right_box.add_child(UIStyle.label("我的名次", 22, UIStyle.TEXT_MUTED))
	right_box.add_child(UIStyle.label("第 %d 名" % rank, 40, UIStyle.TEXT_DARK))
	right_box.add_child(UIStyle.label("積分 %d" % int(info.get("score", 0)), 20, UIStyle.TEXT_MUTED))
	head.add_child(right)
	box.add_child(head)

	# --- 結算獎勵預覽 ---
	box.add_child(_reward_row(preview, rank))

	# --- 後追狀態（前 3 天暫停） ---
	var gate_days: int = int(_season.get("catchup_gate_days"))
	var gm := get_node_or_null("/root/GameManager")
	var rank_gate: int = 50
	if gm != null and gm.has_method("get_rank_threshold"):
		rank_gate = int(gm.call("get_rank_threshold"))
	if bool(_season.call("is_catchup_active")):
		box.add_child(UIStyle.label("第 %d 名外烹飪可獲取前 10 名平均 0.5%% 追趕加成（上限第 %d 名 80%%）" % [rank_gate, rank_gate], 20, UIStyle.TEXT_MUTED))
	else:
		box.add_child(UIStyle.label("賽季前 %d 天暫停後追，第 %d 天起開放" % [gate_days, gate_days + 1], 20, UIStyle.TEXT_MUTED))

	# --- 榜單 ---
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 760)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 6)
	scroll.add_child(inner)

	var rows: Array = _season.call("get_score_board", LIST_LIMIT)
	if rows.is_empty():
		inner.add_child(UIStyle.label("本季尚無資料", 24, UIStyle.TEXT_MUTED))
	for raw: Variant in rows:
		inner.add_child(_rank_row(raw as Dictionary))

	add_primary_button(box, "關閉", UIStyle.MINT)


func _rank_row(row: Dictionary) -> Control:
	var is_player := bool(row.get("is_player", false))
	var bg: Color = UIStyle.MINT if is_player else UIStyle.BG_PANEL
	var card := UIStyle.card_container(bg, 12)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 16)
	card.add_child(line)

	var rank_label := UIStyle.label("%d" % int(row.get("rank", 0)), 26, UIStyle.TEXT_DARK)
	rank_label.custom_minimum_size = Vector2(64, 0)
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(rank_label)

	var name_label := UIStyle.label(str(row.get("name", "")), 26, UIStyle.TEXT_DARK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name_label)

	var score_label := UIStyle.label("%d 分" % int(row.get("score", 0)), 26, UIStyle.TEXT_DARK)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(score_label)

	var power_label := UIStyle.label("戰力 %d" % int(float(row.get("power", 0.0))), 20, UIStyle.TEXT_MUTED)
	power_label.custom_minimum_size = Vector2(170, 0)
	power_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(power_label)
	return card


func _reward_row(preview: Dictionary, rank: int) -> Control:
	var reward: Dictionary = preview.get("reward", {}) as Dictionary
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 14)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var head := UIStyle.label("結算獎勵預覽（第 %d 名・%s）" % [rank, str(preview.get("title", ""))], 22, UIStyle.TEXT_LIGHT)
	box.add_child(head)

	var parts: Array[String] = []
	for raw_key: Variant in reward.keys():
		parts.append("%s ×%d" % [str(raw_key), int(reward[raw_key])])
	box.add_child(UIStyle.label("　".join(parts) if not parts.is_empty() else "本季無獎勵", 24, UIStyle.TEXT_LIGHT))
	return card


func _hms(total_seconds: int) -> String:
	var s := maxi(0, total_seconds)
	var days := s / 86400
	s %= 86400
	return "%d 天 %02d:%02d:%02d" % [days, s / 3600, (s % 3600) / 60, s % 60]
