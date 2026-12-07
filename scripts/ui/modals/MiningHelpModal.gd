class_name MiningHelpModal
extends UIModal

const TutorialReplayScript := preload("res://scripts/ui/shared/TutorialReplay.gd")

## ============================================================================
## MiningHelpModal.gd — 挖礦規則與礦物機率（問號彈窗）
##
## 為什麼要搬出來：原本礦區上方那條六階色塊（煤炭／鐵礦／金礦／鑽石／
## 秘銀／星塵）沒人看得懂，礦區下方還有一行操作提示，兩者一起吃掉直屏
## 好幾百 px。改成標題旁一顆「?」，想看的人自己點開，主畫面只留礦坑。
##
## 機率一律即時算：資料在 data/ore_tiers.json，這裡不寫死任何數字。
## ============================================================================

const MINE_PATH: String = "/root/MiningSystem"
## 用來估計機率的取樣深度（跟玩家實際挖到哪一層差不多）。
const SAMPLE_DEPTHS: Array[int] = [0, 50, 150, 300, 500, 800]


func _build_content(box: VBoxContainer) -> void:
	_dim.color = Color(0, 0, 0, 0.80)

	var title := UIStyle.label("挖礦規則", 46, UIStyle.TEXT_DARK)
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

	for line: String in [
		"亮的格子代表可以挖：上下左右任一面通了就能繼續往下推進。",
		"鎬子：挖一格耗 1 點能量，能量滿了就回滿（每 8 小時）。",
		"炸彈：中心 3×3 九宮格，上下左右各再多炸一格（共 13 格），可炸穿黑曜石。",
		"鑽頭：點一欄，從最上面還沒挖開的格子往下貫穿一整條。",
		"越深越容易遇到高階礦，但機率有上限，不會無限變好。",
		_pity_rule_text(),
		"驚喜方塊：礦層會低機率出現金幣袋（直接噴金幣）、神秘寶箱（高階種子／加速券／礦坑能量 +5）與愛心結晶（1~2 顆愛心幣），挖開或炸開都會立刻生效。",
	]:
		var label := UIStyle.label(line, 24, UIStyle.TEXT_DARK)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inner.add_child(label)

	inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	_build_unlock_table(inner)
	inner.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.10)))
	_build_tier_table(inner)

	add_primary_button(box, "知道了", UIStyle.BG_PANEL_HI)
	box.add_child(TutorialReplayScript.make_button("mine"))


## 保底規則一句話：直接從 ore_tiers.json 的 pity_depth 組出來，
## 不寫死數字（實際寫死過一次，新增秘銀／星塵後這行就變成錯的）。
func _pity_rule_text() -> String:
	var md := get_node_or_null("/root/MineData")
	if md == null or typeof(md.get("tiers")) != TYPE_ARRAY:
		return "保底：每一階都有指定深度，到達時必定至少挖到 1 顆。"
	var parts: Array[String] = []
	for raw: Variant in (md.get("tiers") as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var t: Dictionary = raw
		var pity := int(t.get("pity_depth", 0))
		if pity > 0:
			parts.append("%s %dm" % [str(t.get("name", "")), pity])
	if parts.is_empty():
		return "保底：每一階都有指定深度，到達時必定至少挖到 1 顆。"
	return "保底：%s；到達該深度必定至少挖到 1 顆，每階只給一次。" % "、".join(parts)


## 稀有礦綁戰鬥進度：列出各稀有度的解鎖關卡門檻與目前狀態。
## 玩家常問「為什麼挖不到秘銀」，這裡直接寫清楚要打到第幾關。
func _build_unlock_table(box: VBoxContainer) -> void:
	var md := get_node_or_null("/root/MineData")
	if md == null or typeof(md.get("tiers")) != TYPE_ARRAY:
		return
	var tiers: Array = md.get("tiers") as Array
	var gated: Array[Dictionary] = []
	for raw: Variant in tiers:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var t: Dictionary = raw
		if int(t.get("unlock_stage", 0)) > 0:
			gated.append(t)
	if gated.is_empty():
		return

	var cleared := int(md.call("get_cleared_stages"))
	var heading := UIStyle.label("稀有礦解鎖門檻（依戰鬥進度）", 26, UIStyle.TEXT_DARK)
	box.add_child(heading)

	for t: Dictionary in gated:
		var need := int(t.get("unlock_stage", 0))
		var ok := cleared >= need
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(24, 24)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_theme_stylebox_override("panel", UIStyle.panel(Color(str(t.get("color", "#9aa7b4"))), 12))
		row.add_child(dot)

		var name_label := UIStyle.label(str(t.get("name", "")), 24,
			UIStyle.TEXT_DARK if ok else UIStyle.TEXT_MUTED)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)

		var state := "已解鎖" if ok else "通關第 %d 關" % need
		row.add_child(UIStyle.label(state, 22, UIStyle.MINT_DARK if ok else UIStyle.CORAL))
		box.add_child(row)

	var now := UIStyle.label("目前已通關 %d 關" % cleared, 22, UIStyle.CARD_TEXT_MUTED)
	box.add_child(now)


## 各礦物出現機率：以取樣深度算出權重後正規化成百分比。
## 玩家在意的是「我這層會挖到什麼」，所以一層一個小區塊，不列滿六階。
func _build_tier_table(box: VBoxContainer) -> void:
	var md := get_node_or_null("/root/MineData")
	if md == null or typeof(md.get("tiers")) != TYPE_ARRAY:
		return
	var tiers: Array = md.get("tiers") as Array
	if tiers.is_empty():
		return

	var heading := UIStyle.label("各礦物出現機率（依目前深度）", 26, UIStyle.TEXT_DARK)
	box.add_child(heading)

	var mining := get_node_or_null(MINE_PATH)
	var depth := 0
	if mining != null:
		depth = int(mining.call("get_max_depth_reached"))

	var current := 0
	for i: int in range(SAMPLE_DEPTHS.size()):
		if depth >= SAMPLE_DEPTHS[i]:
			current = i

	var weights: Array = md.call("tier_weights", depth) as Array
	var total := 0.0
	for w: Variant in weights:
		total += float(w)

	# 目前深度：一條一條列出（名稱＋色點＋百分比）。
	var now_title := UIStyle.label("目前深度 %d m" % depth, 24, UIStyle.TEXT_MUTED)
	box.add_child(now_title)

	for i: int in range(tiers.size()):
		var t: Dictionary = tiers[i] as Dictionary
		var pct := 0.0
		if total > 0.0:
			pct = float(weights[i]) / total * 100.0
		box.add_child(_tier_row(t, pct))

	box.add_child(UIStyle.spacer(6))

	# 里程碑：讓玩家看得到「再挖多深會出現什麼」。
	var miles := UIStyle.label("各階段解鎖深度", 24, UIStyle.TEXT_MUTED)
	box.add_child(miles)
	var parts: Array[String] = []
	for t: Dictionary in tiers:
		if typeof(t) != TYPE_DICTIONARY:
			continue
		var pity := int(t.get("pity_depth", 0))
		if pity > 0:
			parts.append("%s 保底 %dm" % [str(t.get("name", "")), pity])
		else:
			parts.append("%s %dm" % [str(t.get("name", "")), int(t.get("start", 0))])
	var line := UIStyle.label("　·　".join(parts), 22, UIStyle.CARD_TEXT_MUTED)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(line)


func _tier_row(tier: Dictionary, pct: float) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(24, 24)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", UIStyle.panel(Color(str(tier.get("color", "#9aa7b4"))), 12))
	row.add_child(dot)

	var name_label := UIStyle.label(
		"%s　×%d 礦石" % [str(tier.get("name", "")), int(tier.get("ore", 1))],
		24, UIStyle.TEXT_DARK
	)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var pct_label := UIStyle.label("%.1f%%" % pct, 24, UIStyle.TEXT_DARK)
	row.add_child(pct_label)
	return row
