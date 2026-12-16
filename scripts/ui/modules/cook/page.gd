extends UIPage

const PageHelpModalScript := preload("res://scripts/ui/modals/PageHelpModal.gd")

## ============================================================================
## cook/page.gd — 料理頁模組：欄位狀態 + 配方清單
##
## 倒數由本頁自己用 _process 更新（只改 Label 文字），
## 不依賴 CookingSystem 每幀發訊號——那是效能陷阱。
## ============================================================================

const ConfirmModalScript := preload("res://scripts/ui/modals/ConfirmModal.gd")
const MysteryNotesModalScript := preload("res://scripts/ui/modals/MysteryNotesModal.gd")

var _cooking: Node = null

var _slot_grid: GridContainer = null
var _recipe_box: VBoxContainer = null
var _rank_label: Label = null
var _slot_widgets: Array[Dictionary] = []   ## 每格 {root, recipe_label, time_label, btn}
var _slot_info: Label = null
var _collect_all_btn: Button = null
var _collect_hint: Label = null
var _collect_ready_seen: int = -1
var _expand_btn: Button = null
## 從突破料理「前往製作」跳過來時要高亮的食譜 id。
## 只影響下一次重建的外觀，重整後就清掉（避免每次進廚房都亮著）。
var _highlight_recipe: String = ""
## recipe_id -> 卡片節點，供跳轉後捲到正確位置。
var _recipe_card_nodes: Dictionary = {}
var _recommended_id: String = ""

## 神祕研究的 3 個材料槽（空字串 = 該槽未選）。
var _research_slots: Array[String] = ["", "", ""]
var _research_slot_btns: Array[Button] = []
var _research_btn: Button = null
var _research_hint: Label = null
## 「今天第一次重複研究已解鎖配方」的兩段式確認狀態。
var _research_confirm_pending: bool = false
## 「📝 筆記」按鈕與未讀紅點。
var _notes_btn: Button = null
var _notes_dot: Label = null

var _stew_label: Label = null
var _stew_btn: Button = null
var _trade_btn: Button = null
var _trade_pick_btn: Button = null
var _trade_target: String = ""

const RESEARCH_CANDIDATES: Array[String] = [
	"crops", "fish", "meat", "herb_leaf", "salt_crystal",
	"magma_core", "mutant_fruit", "crown_shard", "mutation_essence",
]
const TRADE_CANDIDATES: Array[String] = [
	"herb_leaf", "salt_crystal", "magma_core", "mutant_fruit",
	"crown_shard", "golden_scale", "fish_king_scale",
]


func _build_body() -> void:
	_cooking = get_node_or_null("/root/CookingSystem")

	var header := build_header()
	_rank_label = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	_rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_rank_label)

	_build_fever_bar()
	_build_collect_card()
	_build_mystery_section()

	# 配方材料看不見就得憑記憶猜，直接在頁面上給資源列。

	# 料理欄位
	var slot_card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(slot_card)

	# PanelContainer 只吃一個子節點，內容要先包一層 VBox 才不會互相覆蓋。
	var slot_stack := VBoxContainer.new()
	slot_stack.add_theme_constant_override("separation", 12)
	slot_card.add_child(slot_stack)

	# 3 欄九宮格：跟農莊用同一種框，玩家不必為了「第幾格」四處找按鈕。
	_slot_grid = GridContainer.new()
	_slot_grid.columns = 3
	_slot_grid.add_theme_constant_override("h_separation", 10)
	_slot_grid.add_theme_constant_override("v_separation", 10)
	slot_stack.add_child(_slot_grid)

	# 料理台格數：3 格免費，愛心幣擴到 9 格。
	var expand_row := HBoxContainer.new()
	expand_row.add_theme_constant_override("separation", 12)
	slot_stack.add_child(expand_row)

	_slot_info = UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	_slot_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	expand_row.add_child(_slot_info)

	_expand_btn = UIStyle.button("擴充", UIStyle.GOLD, UIStyle.TEXT_DARK, 24)
	_expand_btn.custom_minimum_size = Vector2(190, 76)
	_expand_btn.pressed.connect(_on_expand_slots)
	expand_row.add_child(_expand_btn)

	# 配方標題列（收成鍵已移到頁面頂端，與農莊同一位置）。
	var recipe_head := HBoxContainer.new()
	recipe_head.add_theme_constant_override("separation", 10)
	content().add_child(recipe_head)

	var recipe_title := UIStyle.label("配方", 32, UIStyle.TEXT_MUTED)
	recipe_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recipe_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	recipe_head.add_child(recipe_title)

	# 整頁捲動就好：卡片內再嵌一層 ScrollContainer 會讓內層高度塌掉，
	# 擴充列被裁在卡片邊界外（實際踩過的畫面）。
	_recipe_box = VBoxContainer.new()
	_recipe_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipe_box.add_theme_constant_override("separation", 12)
	content().add_child(_recipe_box)

	enable_scroll()
	# 料理頁：按住卡片／標籤／空白處都能上下拖曳捲頁。
	enable_blank_drag_scroll()
	_soften_mouse(content())


## 外部跳轉入口：史萊姆頁點「突破料理不足」時呼叫。
## 只負責「定位 + 高亮 + 講清楚還缺什麼」，不自動開煮 ——
## 自動開煮會直接扣材料，玩家只是想看看要準備什麼就被扣光會很火。
func open_recipe(recipe_id: String) -> void:
	if _cooking == null or recipe_id.is_empty():
		return
	_highlight_recipe = recipe_id
	_rebuild_recipes()
	# 重建是同步的，但版面高度要等一個 frame 才算完，
	# 這裡立刻 ensure_control_visible 會捲到舊位置。
	call_deferred("_scroll_to_recipe", recipe_id)


func _scroll_to_recipe(recipe_id: String) -> void:
	var card := _recipe_card_nodes.get(recipe_id, null) as Control
	if card == null:
		return
	var sc := scroll_container()
	if sc == null:
		return
	# 不要用 ensure_control_visible：它只保證「看得到」，卡片常被推到頂端
	# 緊貼標題列，甚至被上方資源列壓住一半（實際截圖踩到）。
	# 也不能用 global_position 相減 —— 捲動時卡片和容器一起位移，差值永遠是 0。
	# 正解是拿「卡片相對內容頂端」的距離，那才是 scroll_vertical 要的值。
	var content_top := card.get_parent()
	var offset := 0.0
	while content_top != null and content_top != sc:
		offset += (content_top as Control).position.y
		content_top = content_top.get_parent()
	offset += card.position.y
	# 留 120px 呼吸空間，卡片才不會貼死在標題列下緣。
	sc.scroll_vertical = maxi(0, int(round(offset)) - 120)


## 黃金時間能量條：下鍋／出菜／加速累計。
func _build_fever_bar() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 12)
	content().add_child(card)
	var bar: Control = load("res://scripts/ui/shared/FeverBar.gd").new()
	bar.call("setup", "cooking")
	card.add_child(bar)


## 頂端一鍵收成：跟農莊同一位置，也有同一套「有東西可收才亮」的邏輯。
func _build_collect_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 14)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(info)
	_collect_hint = info

	_collect_all_btn = UIStyle.button("一鍵收成", UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, 24)
	_collect_all_btn.custom_minimum_size = Vector2(220, 76)
	_collect_all_btn.pressed.connect(_on_collect_all)
	row.add_child(_collect_all_btn)
	content().add_child(card)
	return card


## 「配方等級」改成標題旁一顆按鈕：原本那張常駐卡片把食譜清單推到好幾屏。
func make_header_action() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var help := UIStyle.button("?", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	help.custom_minimum_size = Vector2(56, 64)
	help.pressed.connect(func() -> void:
		var modal: Control = PageHelpModalScript.new()
		modal.setup("cook", "料理", [
			"選一道配方放進空閒欄位開始料理。",
			"倒數結束後點欄位收成。",
			"料理可餵給史萊姆提升體型。",
		])
		var root := get_node_or_null("/root/UIRoot")
		if root != null and root.has_method("show_modal"):
			root.call("show_modal", modal)
	)
	row.add_child(help)
	var btn := UIStyle.button("配方等級", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	btn.custom_minimum_size = Vector2(0, 64)
	btn.pressed.connect(_on_recipe_levels_pressed)
	row.add_child(btn)
	return row


func _on_recipe_levels_pressed() -> void:
	var modal := RecipeLevelModal.new()
	var root := get_node_or_null("/root/UIRoot")
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)
	else:
		var scene := get_tree().current_scene
		if scene != null:
			scene.add_child(modal)


func _process(_delta: float) -> void:
	_update_slot_timers()


# ============================================================================
# 資料綁定
# ============================================================================

func _connect_signals() -> void:
	if _cooking == null:
		return

	if _cooking.has_signal("slot_started"):
		_cooking.connect("slot_started", _on_slot_changed)
	if _cooking.has_signal("slot_ready"):
		_cooking.connect("slot_ready", _on_slot_ready)
	if _cooking.has_signal("slot_collected"):
		_cooking.connect("slot_collected", _on_slot_collected)
	if _cooking.has_signal("recipes_changed"):
		_cooking.connect("recipes_changed", _on_recipes_changed)
	if _cooking.has_signal("rank_updated"):
		_cooking.connect("rank_updated", _on_rank_updated)
	if _cooking.has_signal("recipe_level_changed"):
		_cooking.connect("recipe_level_changed", _on_recipe_level_changed)

	if _gm != null and _gm.has_signal("inventory_changed"):
		_gm.connect("inventory_changed", _on_inventory_changed)


func _refresh() -> void:
	_rebuild_slots()
	_refresh_slot_expand()
	_rebuild_recipes()
	_refresh_rank()
	_refresh_collect_button()
	_refresh_mystery()


# ============================================================================
# 神秘研究 & 圖鑑食補
# ============================================================================

func _build_mystery_section() -> void:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	# 標題列：左邊標題、右邊「📝 筆記」；有未讀線索時按鈕旁亮紅點。
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	box.add_child(title_row)
	var mystery_title := UIStyle.title("三格神秘研究", 30, Color("#c084fc"))
	mystery_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(mystery_title)
	_notes_dot = UIStyle.label("●", 22, UIStyle.CORAL)
	_notes_dot.visible = false
	title_row.add_child(_notes_dot)
	_notes_btn = UIStyle.button("📝 筆記", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
	_notes_btn.pressed.connect(_on_notes_pressed)
	title_row.add_child(_notes_btn)
	var desc := UIStyle.label(
		"投入 3 種材料賭一道隱藏食譜。失敗退還 90% 稀有素材（保底 1 個）並產出暗黑料理；"
		+ "連續失敗 5 次史萊姆會幫忙找線索。",
		20, UIStyle.TEXT_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(desc)

	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 10)
	box.add_child(slot_row)

	_research_slot_btns.clear()
	for i in range(3):
		var slot_btn := UIStyle.button("＋材料", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
		slot_btn.custom_minimum_size = Vector2(0, 72)
		slot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_btn.pressed.connect(_on_research_slot_pressed.bind(i))
		slot_row.add_child(slot_btn)
		_research_slot_btns.append(slot_btn)

	_research_hint = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	_research_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_research_hint)

	_research_btn = UIStyle.button("開始研究", Color("#8b5cf6"), UIStyle.TEXT_LIGHT, 26)
	_research_btn.custom_minimum_size = Vector2(0, 80)
	_research_btn.pressed.connect(_on_research_pressed)
	box.add_child(_research_btn)

	# --- 圖鑑食補鍋 -------------------------------------------------------
	var stew_card := UIStyle.card_container(UIStyle.BG_PANEL, 20)
	content().add_child(stew_card)
	var stew_box := VBoxContainer.new()
	stew_box.add_theme_constant_override("separation", 10)
	stew_card.add_child(stew_box)
	stew_box.add_child(UIStyle.title("圖鑑驅動・變異食補鍋", 30, UIStyle.MINT))
	_stew_label = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	_stew_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stew_box.add_child(_stew_label)
	_stew_btn = UIStyle.button("一鍵最大投入", UIStyle.MINT, UIStyle.TEXT_DARK, 26)
	_stew_btn.custom_minimum_size = Vector2(0, 80)
	_stew_btn.pressed.connect(_on_stew_pressed)
	stew_box.add_child(_stew_btn)

	var trade_row := HBoxContainer.new()
	trade_row.add_theme_constant_override("separation", 10)
	stew_box.add_child(trade_row)
	_trade_pick_btn = UIStyle.button("選擇素材", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 22)
	_trade_pick_btn.custom_minimum_size = Vector2(0, 72)
	_trade_pick_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trade_pick_btn.pressed.connect(_on_trade_pick_pressed)
	trade_row.add_child(_trade_pick_btn)
	_trade_btn = UIStyle.button("稀有素材貼補", UIStyle.GOLD, UIStyle.TEXT_DARK, 22)
	_trade_btn.custom_minimum_size = Vector2(0, 72)
	_trade_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trade_btn.pressed.connect(_on_trade_pressed)
	trade_row.add_child(_trade_btn)


## 開啟研究筆記便條紙彈窗。
func _on_notes_pressed() -> void:
	if _cooking == null:
		return
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null or not shell.has_method("show_modal"):
		return
	var modal: Control = MysteryNotesModalScript.new()
	modal.setup(_cooking)
	shell.call("show_modal", modal)
	# 開啟即視為已讀：紅點立刻熄掉（存檔在關閉時寫入）。
	if _notes_dot != null:
		_notes_dot.visible = false


func _refresh_mystery() -> void:
	if _research_btn == null or _cooking == null:
		return
	# 未讀紅點：有新的線索紙條或方向提示就亮。
	if _notes_dot != null:
		var notes: Dictionary = _cooking.call("get_mystery_notes") as Dictionary
		_notes_dot.visible = bool(notes.get("has_unread_note", false))
	var inv: Dictionary = {}
	if gm() != null:
		inv = gm().get("inventory") as Dictionary

	for i in range(_research_slot_btns.size()):
		var btn := _research_slot_btns[i]
		var key := _research_slots[i]
		if key.is_empty():
			btn.text = "＋材料"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT)
		else:
			btn.text = "%s ×%d" % [ResourceNames.short(key), int(inv.get(key, 0))]
			UIStyle.apply_button_style(btn, Color("#4c1d95"), UIStyle.TEXT_LIGHT)

	var filled := 0
	for key in _research_slots:
		if not key.is_empty():
			filled += 1
	if filled < 3:
		_research_hint.text = "還要選 %d 格材料" % (3 - filled)
		_research_btn.disabled = true
	else:
		var amounts := _research_slot_amounts()
		# has_resources 在 GameManager 上，不是 CookingSystem。
		var can := bool(gm().call("has_resources", amounts)) if gm() != null else false
		_research_btn.disabled = not can
		if gm() != null and not bool(can):
			_research_hint.text = "材料不足，先確認背包數量"
		elif _research_confirm_pending:
			_research_hint.text = "這組今天已中過：再按一次「確定重做」才會扣材料"
		else:
			_research_hint.text = "材料齊全，可以開火"
	_research_btn.text = "確定重做" if _research_confirm_pending else "開始研究"

	_refresh_stew(inv)


func _refresh_stew(inv: Dictionary) -> void:
	if _cooking == null or _stew_label == null:
		return
	var prof: Dictionary = _cooking.call("get_essence_stew_profile") as Dictionary
	var owned := int(inv.get("mutation_essence", 0))
	# 常數不在執行期屬性表上，要用 script 的 constant map 讀，否則 get() 只會拿到 null。
	var consts: Dictionary = {}
	var script: Variant = _cooking.get_script()
	if script != null and script.has_method("get_script_constant_map"):
		consts = script.call("get_script_constant_map") as Dictionary
	var total_cap := int(consts.get("ESSENCE_STEW_TOTAL_CAP", 1000))
	var trade_cap := int(consts.get("ESSENCE_TRADE_DAILY_CAP", 3))
	_stew_label.text = "目前上限 %d 精華／次　·　性價比 ×%.2f　·　耗時 ×%.2f　·　剩餘總量 %d／%d　·　持有 %d" % [
		int(prof.get("max_essence", 2)), float(prof.get("efficiency", 1.0)),
		float(prof.get("time_mult", 1.0)), int(prof.get("remaining_cap", 0)),
		total_cap, owned,
	]
	_stew_btn.text = "一鍵最大投入（%d 精華）" % int(prof.get("max_essence", 2))

	var all_unlocked := bool(_cooking.call("is_all_hidden_unlocked"))
	_trade_pick_btn.visible = all_unlocked
	_trade_btn.visible = all_unlocked
	if not all_unlocked:
		return
	if _trade_target.is_empty():
		_trade_target = TRADE_CANDIDATES[0]
	_trade_pick_btn.text = ResourceNames.short(_trade_target)
	var used := int(_cooking.get("essence_trade_count_today"))
	_trade_btn.text = "5 精華換 1 個（今日剩 %d/%d）" % [maxi(0, trade_cap - used), trade_cap]
	_trade_btn.disabled = used >= trade_cap


func _research_slot_amounts() -> Dictionary:
	var amounts: Dictionary = {}
	for key in _research_slots:
		if key.is_empty():
			continue
		amounts[key] = int(amounts.get(key, 0)) + 1
	return amounts


## 點材料槽循環切換：只列背包裡有的候選素材，最後一輪回到「未選」。
func _on_research_slot_pressed(index: int) -> void:
	if index < 0 or index >= _research_slots.size() or gm() == null:
		return
	var inv: Dictionary = gm().get("inventory") as Dictionary
	var owned: Array[String] = []
	for key in RESEARCH_CANDIDATES:
		if int(inv.get(key, 0)) > 0:
			owned.append(key)
	if owned.is_empty():
		toast("背包裡沒有可研究的素材")
		return
	var cur := _research_slots[index]
	var next := ""
	if cur.is_empty():
		next = owned[0]
	else:
		var at := owned.find(cur)
		next = owned[at + 1] if at >= 0 and at + 1 < owned.size() else ""
	# 同一種素材最多重複兩格，避免三格全同而浪費。
	var same := 0
	for j in range(_research_slots.size()):
		if j != index and _research_slots[j] == next:
			same += 1
	if not next.is_empty() and same >= 2:
		next = ""
	_research_slots[index] = next
	_research_confirm_pending = false
	_refresh_mystery()


func _on_research_pressed() -> void:
	if _cooking == null:
		return
	for key in _research_slots:
		if key.is_empty():
			toast("請先選滿 3 格材料")
			return
	var slots: Array[String] = []
	for key in _research_slots:
		slots.append(key)

	# 命中已解鎖配方：當天第一次要確認，免得手滑把材料再花一次。
	if not _research_confirm_pending and bool(_cooking.call("should_warn_repeat_research")):
		var matched := str(_cooking.call("match_mystery_combo", slots))
		if not matched.is_empty() and bool(_cooking.call("is_unlocked", matched)):
			_research_confirm_pending = true
			_refresh_mystery()
			toast("這組已經解鎖過了，再按一次確認重做")
			return

	# 只有在「重做已解鎖配方」時才消耗當天的警告額度；
	# 首次發現若也吃掉額度，同一天之後重做就不會再提醒。
	var repeating := _research_confirm_pending
	var result: Dictionary = _cooking.call("research_mystery", slots, _research_slot_amounts()) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "研究失敗")))
		return

	_research_confirm_pending = false
	if repeating:
		_cooking.call("mark_repeat_research_warned")
	for i in range(_research_slots.size()):
		_research_slots[i] = ""

	if bool(result.get("discovered", false)):
		var rid := str(result.get("recipe_id", ""))
		var recipe: Dictionary = _cooking.call("get_recipe", rid) as Dictionary
		var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
		FloatingText.spawn_center_top(shell, "解鎖隱藏食譜：%s" % str(recipe.get("name", rid)), Color("#c084fc"))
		toast("研究成功！已解鎖「%s」" % str(recipe.get("name", rid)))
	elif bool(result.get("basic_draw", false)):
		# 全基礎素材：抽到對應基礎料理（1.5 倍素材、不加熟練度），別講成失敗。
		var notice := str(result.get("notice", ""))
		toast(notice if not notice.is_empty() else "基礎素材抽獎獲得料理 ×1")
	else:
		# 未命中：產出暗黑料理並退還稀有素材，退款明細一併告訴玩家。
		var clue := str(result.get("clue", ""))
		var refunded: Dictionary = result.get("refunded", {}) as Dictionary
		var parts: Array[String] = []
		for key: Variant in refunded.keys():
			parts.append("%s×%d" % [resource_name(str(key)), int(refunded[key])])
		var refund_msg := ""
		if not parts.is_empty():
			refund_msg = "（退還稀有素材：%s）" % "、".join(parts)
		var base := clue if not clue.is_empty() else "研發未命中，產出【暗黑料理】×1"
		toast(base + refund_msg)
	_refresh()


func _on_stew_pressed() -> void:
	if _cooking == null:
		return
	var prof: Dictionary = _cooking.call("get_essence_stew_profile") as Dictionary
	var result: Dictionary = _cooking.call("cook_essence_stew", int(prof.get("max_essence", 2))) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法開鍋")))
		return
	toast("投入 %d 精華：最大生命 +%d、攻擊 +%d" % [
		int(result.get("spent", 0)),
		int((result.get("gain", {}) as Dictionary).get("max_hp", 0.0)),
		int((result.get("gain", {}) as Dictionary).get("attack", 0.0)),
	])
	_refresh()


func _on_trade_pick_pressed() -> void:
	var at := TRADE_CANDIDATES.find(_trade_target)
	_trade_target = TRADE_CANDIDATES[(at + 1) % TRADE_CANDIDATES.size()] if at >= 0 else TRADE_CANDIDATES[0]
	_refresh_mystery()


func _on_trade_pressed() -> void:
	if _cooking == null or _trade_target.is_empty():
		return
	var result: Dictionary = _cooking.call("trade_essence_for_rare", _trade_target) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法兌換")))
		return
	toast("已兌換 %s ×1（今日還可 %d 次）" % [
		ResourceNames.short(_trade_target), int(result.get("remaining_today", 0))])
	_refresh()


## 有煮好的料理才亮薄荷並顯示鍋數；沒有就壓暗不可點。
## 倒數刷新每幀都會走到這裡，所以數量沒變就不重上樣式。
func _refresh_collect_button() -> void:
	if _collect_all_btn == null:
		return
	var ready := int(_cooking.call("count_ready_slots")) if _cooking != null else 0
	if ready == _collect_ready_seen:
		return
	_collect_ready_seen = ready
	_collect_all_btn.disabled = ready <= 0
	if ready > 0:
		_collect_all_btn.text = "一鍵收成 ×%d" % ready
		UIStyle.apply_button_style(_collect_all_btn, UIStyle.ACTION_ON, UIStyle.TEXT_DARK, true)
		if _collect_hint != null:
			_collect_hint.text = "有 %d 鍋煮好了，按右鍵一次收進食物欄" % ready
			_collect_hint.add_theme_color_override("font_color", UIStyle.MINT)
	else:
		_collect_all_btn.text = "一鍵收成"
		UIStyle.apply_button_style(_collect_all_btn, UIStyle.ACTION_OFF, UIStyle.TEXT_MUTED, true)
		if _collect_hint != null:
			_collect_hint.text = "目前沒有煮好的料理"
			_collect_hint.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


## 擴充列：顯示目前格數與下一格價格。
func _refresh_slot_expand() -> void:
	if _slot_info == null or _expand_btn == null or _cooking == null:
		return
	var cur := int(_cooking.call("get_slot_count"))
	var max_slots := int(_cooking.get("max_slot_count"))
	_slot_info.text = "料理台 %d / %d 格　·　累計 %d 份" % [
		cur, max_slots, int(_cooking.call("get_cooked_lifetime"))
	]

	var cost := int(_cooking.call("get_slot_upgrade_cost"))
	if cost < 0:
		_expand_btn.text = "已滿"
		_expand_btn.disabled = true
		UIStyle.apply_button_style(_expand_btn, UIStyle.LOCKED, UIStyle.TEXT_MUTED, false)
		return

	var affordable := _gm != null and bool(_gm.call("has_resources", {"heart_coins": cost}))
	_expand_btn.text = "%d 心擴充" % cost
	_expand_btn.disabled = not affordable
	UIStyle.apply_button_style(
		_expand_btn,
		UIStyle.GOLD if affordable else UIStyle.LOCKED,
		UIStyle.TEXT_DARK if affordable else UIStyle.TEXT_MUTED,
		false
	)


func _on_expand_slots() -> void:
	if _cooking == null:
		return
	var cost := int(_cooking.call("get_slot_upgrade_cost"))
	if cost < 0:
		toast("料理台已經全開了")
		return
	if gm() == null or not bool(gm().call("has_resources", {"heart_coins": cost})):
		# 缺額用紅字講清楚：只說「不足」玩家還得自己算。
		var have := 0
		if gm() != null:
			var inv: Dictionary = gm().get("inventory") as Dictionary
			have = int(inv.get("heart_coins", 0))
		_slot_info.text = "愛心幣不足：還缺 %d（需要 %d，現有 %d）" % [
			maxi(0, cost - have), cost, have,
		]
		_slot_info.add_theme_color_override("font_color", UIStyle.CORAL)
		return
	_slot_info.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
	var next_slot := int(_cooking.call("get_slot_count")) + 1
	confirm_hearts(
		"擴充料理台",
		["第 %d 個料理格" % next_slot, "擴充後可同時多煮一道料理，永久保留。"],
		cost,
		_do_expand_slots
	)


func _do_expand_slots() -> void:
	var result: Dictionary = _cooking.call("buy_slot") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法擴充")))
		return
	toast("料理台擴充到 %d 格" % int(result.get("slots", 0)))
	_refresh()


func _refresh_rank() -> void:
	if _rank_label == null or _cooking == null:
		return
	var rank := int(_cooking.get("player_rank"))
	var threshold := 50
	var gm_node := gm()
	if gm_node != null and gm_node.has_method("get_rank_threshold"):
		threshold = int(gm_node.call("get_rank_threshold"))

	if rank > threshold:
		# 追趕會邊吃邊遞減，不講的話玩家會以為「怎麼煮到後來沒加成了」。
		var efficiency := float(_cooking.call("get_catchup_efficiency", "max_hp"))
		_rank_label.text = "排名 %d　·　追趕加成 %d%%" % [rank, int(round(efficiency * 100.0))]
		_rank_label.add_theme_color_override("font_color", UIStyle.GOLD)
	else:
		_rank_label.text = "排名 %d" % rank
		_rank_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)


func _on_rank_updated(_rank: int) -> void:
	_refresh_rank()
	_rebuild_recipes()


func _on_recipe_level_changed(_recipe_id: String, _level: int) -> void:
	_rebuild_recipes()


# ============================================================================
# 欄位
# ============================================================================

func _rebuild_slots() -> void:
	for child in _slot_grid.get_children():
		_slot_grid.remove_child(child)
		child.queue_free()
	_slot_widgets.clear()

	if _cooking == null:
		_slot_grid.add_child(UIStyle.label("CookingSystem 未就緒", 28, UIStyle.CORAL))
		return

	var slots: Array = _cooking.get("slots")
	for index in range(slots.size()):
		var cell := _build_slot_cell(index)
		_slot_grid.add_child(cell["root"])
		_slot_widgets.append(cell)

	# 未購買的欄位也畫成灰格：只看得到 3 格時，玩家不會知道
	# 「上限 9 格、擴充格往哪長」（農莊頁同理，兩邊保持一致）。
	var max_slots := int(_cooking.get("max_slot_count"))
	for index in range(slots.size(), max_slots):
		_slot_grid.add_child(_build_locked_slot(index))


func _build_locked_slot(index: int) -> Control:
	# 用 Panel + Label 而不是 disabled Button：Button 的 disabled 樣式是引擎
	# 預設的亮灰，會蓋掉自訂色，六格擺起來反而比可用的空格更搶眼（實測）。
	var box := UIStyle.card_container(UIStyle.BG_DEEP, 8)
	box.custom_minimum_size = Vector2(0, 150)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 未擴充的格子要能點：直接跳購買視窗，而不是只能去按下面那顆「擴充」。
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.gui_input.connect(_on_locked_slot_input.bind(index))

	var label := UIStyle.label("未擴充\n第 %d 格" % (index + 1), 22, UIStyle.LOCKED)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(label)
	return box


func _on_locked_slot_input(event: InputEvent, _index: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_on_expand_slots()
			accept_event()


## 一格＝一顆大按鈕：只顯示菜名與倒數，其餘一律點開才看。
## 玩家掃一眼就知道哪格空著、哪格快好了，不必逐格讀小字。
func _build_slot_cell(index: int) -> Dictionary:
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 4)

	var btn := UIStyle.button("", UIStyle.BG_DEEP, UIStyle.TEXT_MUTED, 24)
	btn.custom_minimum_size = Vector2(0, 132)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_on_slot_action.bind(index))
	root.add_child(btn)

	var recipe_label := UIStyle.label("空閒", 22, UIStyle.TEXT_MUTED)
	recipe_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	recipe_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	recipe_label.offset_top = 60.0
	recipe_label.offset_bottom = 100.0
	recipe_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(recipe_label)

	var time_label := UIStyle.label("—", 26, UIStyle.TEXT_MUTED)
	time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	time_label.offset_top = 24.0
	time_label.offset_bottom = 60.0
	time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(time_label)

	# 循環開關：未解鎖顯示鎖頭，解鎖後可切換；缺料暫停時顯示紅字。
	var cycle := UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 18)
	cycle.custom_minimum_size = Vector2(0, 46)
	cycle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cycle.pressed.connect(_on_cycle_pressed.bind(index))
	root.add_child(cycle)

	return {
		"root": root, "recipe_label": recipe_label, "time_label": time_label,
		"btn": btn, "cycle_btn": cycle, "index": index,
	}


func _on_slot_changed(_slot_index: int = -1, _recipe_id: String = "", _finish_at: float = 0.0) -> void:
	_rebuild_slots()
	_update_slot_timers()


func _on_slot_ready(slot_index: int, _recipe_id: String) -> void:
	_update_slot_timers()
	if slot_index >= 0 and slot_index < _slot_widgets.size():
		var widget: Dictionary = _slot_widgets[slot_index]
		(widget["time_label"] as Label).text = "完成"


func _on_slot_collected(slot_index: int, report: Dictionary) -> void:
	var gain: Dictionary = report.get("final_gain", {})
	var parts: Array[String] = []
	for key: String in gain.keys():
		var amount := float(gain[key])
		if amount <= 0.0:
			continue
		parts.append("%s +%s" % [UIStyle.stat_display_name(key), UIStyle.fmt_stat(key, amount)])

	var catchup := "（含追趕加成）" if bool(report.get("catchup_applied", false)) else ""
	toast("收成%s  %s" % [catchup, ", ".join(parts)])

	# 史萊姆吃了會長大；升級時額外講一句，不然玩家不知道熟練度在做什麼。
	var after := int(report.get("level_after", 0))
	var before := int(report.get("recipe_level", 0))
	if after > before:
		toast("%s 升到 Lv.%d！餵食加成變高" % [
			str((_cooking.call("get_recipe", str(report.get("recipe_id", ""))) as Dictionary).get("name", "配方")),
			after
		])

	if _slot_widgets.size() > slot_index and _slot_widgets[slot_index].has("root"):
		var root: Control = _slot_widgets[slot_index]["root"]
		if is_instance_valid(root):
			var slime := _find_slime()
			if slime != null:
				slime.play_bounce(1.2)

	_rebuild_slots()
	_rebuild_recipes()
	_refresh_rank()


func _update_slot_timers() -> void:
	if _cooking == null:
		return

	var slots: Array = _cooking.get("slots")
	var now := Time.get_unix_time_from_system()
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("now_unix"):
		now = float(gm.call("now_unix"))

	for index in range(mini(slots.size(), _slot_widgets.size())):
		var slot: Dictionary = slots[index]
		var widget: Dictionary = _slot_widgets[index]
		var recipe_label: Label = widget["recipe_label"]
		var time_label: Label = widget["time_label"]

		var btn: Button = widget["btn"]

		var recipe_id := str(slot.get("recipe_id", ""))
		if recipe_id.is_empty():
			recipe_label.text = "空閒"
			recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			time_label.text = "—"
			time_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			UIStyle.apply_button_style(btn, UIStyle.BG_DEEP, UIStyle.TEXT_MUTED)
			_set_slot_bold(widget, false)
			continue

		var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
		recipe_label.text = str(recipe.get("name", recipe_id))
		recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)

		if bool(_cooking.call("is_slot_ready", index)):
			time_label.text = "完成"
			time_label.add_theme_color_override("font_color", UIStyle.TEXT_DARK)
			recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_DARK)
			# 完成格：暖金橘底 + 深色粗體字，一眼看出可領取（2026-12-07）。
			UIStyle.apply_button_style(btn, UIStyle.COOK_DONE, UIStyle.TEXT_DARK)
			_set_slot_bold(widget, true)
		else:
			var remaining := float(slot.get("finish_at", 0.0)) - now
			time_label.text = UIStyle.fmt_clock(remaining)
			time_label.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)
			recipe_label.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT)
			# 倒數中要還原成一般字重，避免上一輪「完成」的粗體殘留。
			_set_slot_bold(widget, false)

	_refresh_cycle_buttons()
	_refresh_collect_button()


## 完成格用粗體、其餘一般字重；集中一處避免樣式殘留。
func _set_slot_bold(widget: Dictionary, bold: bool) -> void:
	var font: Font = UIStyle.get_bold_font() if bold else UIStyle.get_font()
	for key: String in ["btn", "time_label", "recipe_label"]:
		var node: Variant = widget.get(key)
		if node is Control and is_instance_valid(node):
			(node as Control).add_theme_font_override("font", font)


## 循環開關：未解鎖 → 50 心確認解鎖；已解鎖 → 直接切換。
func _on_cycle_pressed(slot_index: int) -> void:
	if _cooking == null:
		return
	if bool(_cooking.call("is_cycle_unlocked", slot_index)):
		var res: Dictionary = _cooking.call("set_cycle", slot_index,
			not bool(_cooking.call("is_cycle_on", slot_index))) as Dictionary
		if not bool(res.get("ok", false)):
			toast(str(res.get("reason", "無法切換循環")))
		_rebuild_slots()
		return
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	var confirm: Control = ConfirmModalScript.new()
	# 低於 100 愛心幣由 ConfirmModal 自動放行（confirmed 會自動發射）。
	confirm.setup("解鎖循環排程", [
		"第 %d 格料理台" % (slot_index + 1),
		"開啟後料理完成會自動收成並重煮",
		"材料不足時自動暫停",
	], int(_cooking.get("CYCLE_UNLOCK_COST")))
	confirm.confirmed.connect(func() -> void:
		var res: Dictionary = _cooking.call("unlock_cycle", slot_index) as Dictionary
		if not bool(res.get("ok", false)):
			toast(str(res.get("reason", "解鎖失敗")))
			return
		toast("已解鎖循環排程")
		_rebuild_slots()
	)
	if shell != null and shell.has_method("show_modal"):
		shell.call("show_modal", confirm)


func _refresh_cycle_buttons() -> void:
	if _cooking == null:
		return
	for widget: Dictionary in _slot_widgets:
		var index := int(widget.get("index", -1))
		var btn: Button = widget.get("cycle_btn")
		if btn == null or index < 0:
			continue
		if not bool(_cooking.call("is_cycle_unlocked", index)):
			btn.text = "循環 🔒 %d" % int(_cooking.get("CYCLE_UNLOCK_COST"))
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_MUTED)
			btn.add_theme_font_override("font", UIStyle.get_font())
			continue
		if bool(_cooking.call("is_cycle_paused", index)):
			btn.text = "缺料暫停"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.CORAL)
			btn.add_theme_font_override("font", UIStyle.get_font())
		elif bool(_cooking.call("is_cycle_on", index)):
			btn.text = "循環 開"
			UIStyle.apply_button_style(btn, UIStyle.COOK_CYCLE_ON, UIStyle.TEXT_DARK)
			btn.add_theme_font_override("font", UIStyle.get_bold_font())
		else:
			btn.text = "循環 關"
			UIStyle.apply_button_style(btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT)
			btn.add_theme_font_override("font", UIStyle.get_font())


func _on_slot_action(slot_index: int) -> void:
	if _cooking == null:
		return
	if bool(_cooking.call("is_slot_ready", slot_index)):
		# 收取只「入庫」：屬性與體型經驗留到史萊姆頁餵食才套用
		# （owner 2026-12-04 定義的流程：廚房不出菜、餵食才生效）。
		var report: Dictionary = _cooking.call("collect_slot", slot_index, true) as Dictionary
		if not bool(report.get("ok", false)):
			toast(str(report.get("reason", "收取失敗")))
			return
		var recipe: Dictionary = _cooking.call(
			"get_recipe", str(report.get("recipe_id", ""))) as Dictionary
		toast("收進食物欄：%s ×%d（到史萊姆頁餵食）" % [
			str(recipe.get("name", "料理")), int(report.get("count", 1)),
		])
		# 收成回饋：固定位置膠囊（連續收多鍋會合併成同一個數字）。
		UIBridge.reward(self,
			"%s ×%d" % [str(recipe.get("name", "料理")), int(report.get("count", 1))],
			UIStyle.ACTION_ON)
		return

	var modal := CookingSlotModal.new()
	modal.setup(_cooking, slot_index)
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root != null and root.has_method("show_modal"):
		root.call("show_modal", modal)


# ============================================================================
# 配方清單
# ============================================================================

func _on_recipes_changed(_ids: Array) -> void:
	_rebuild_recipes()


func _on_inventory_changed(_inv: Dictionary) -> void:
	_rebuild_recipes()


func _rebuild_recipes() -> void:
	for child in _recipe_box.get_children():
		# 一定要先 remove_child 再 queue_free：只 queue_free 的話節點會留到
		# 這一幀結束才移除，同幀內新舊卡片並存，容器高度會暴增
		# （實測偏移到 22000px，捲動定位全歪）。
		_recipe_box.remove_child(child)
		child.queue_free()
	_recipe_card_nodes.clear()

	if _cooking == null:
		return

	var free_slot := _find_free_slot()
	_recommended_id = str(_cooking.call("recommended_recipe")) if _cooking.has_method("recommended_recipe") else ""
	var ids: Array = _cooking.call("get_unlocked_recipe_ids")
	var all_order: Array = _cooking.get("recipe_order")

	for recipe_id: String in all_order:
		var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
		if recipe.is_empty():
			continue
		var unlocked := ids.has(recipe_id)
		var card := _build_recipe_card(recipe_id, recipe, unlocked, free_slot)
		if recipe_id == _recommended_id:
			card.add_child(_recommend_badge())
		_recipe_box.add_child(card)
		_recipe_card_nodes[recipe_id] = card


func _find_free_slot() -> int:
	if _cooking == null:
		return -1
	var slots: Array = _cooking.get("slots")
	for index in range(slots.size()):
		if str((slots[index] as Dictionary).get("recipe_id", "")).is_empty():
			return index
	return -1


func _build_recipe_card(
	recipe_id: String, recipe: Dictionary, unlocked: bool, free_slot: int
) -> Control:
	var highlighted := recipe_id == _highlight_recipe
	var card := UIStyle.card_container(
		UIStyle.BG_PANEL_HI if highlighted else UIStyle.BG_PANEL, 20)
	# 高亮框：2px 金色描邊。card_container 沒有 border 參數，
	# 直接覆寫一份同樣的 stylebox 再加邊，才不會吃掉原本的陰影與內距。
	if highlighted:
		var box := UIStyle.card(UIStyle.BG_PANEL_HI)
		box.set_content_margin_all(20.0)
		box.border_color = UIStyle.GOLD
		box.set_border_width_all(3)
		card.add_theme_stylebox_override("panel", box)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	# 名稱改用底色分類：快炒＝暖橘、慢燉＝深青（色碼來自 recipes.json），
	# 不再另外掛膠囊標籤，掃清單就能分出取向。
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	info.add_child(name_row)
	name_row.add_child(_title_chip(recipe_id, str(recipe.get("name", recipe_id))))

	var duration := float(recipe.get("duration_seconds", 0.0))
	var cost: Dictionary = recipe.get("cost", {})
	var inv := {}
	var gm_node := gm()
	if gm_node != null:
		inv = gm_node.get("inventory") as Dictionary
	var cost_keys: Array[String] = []
	for key: String in cost.keys():
		cost_keys.append(key)

	var detail_text := "%s" % UIStyle.fmt_clock(duration)
	var style := _cooking.call("get_recipe_style", recipe_id) as Dictionary
	if bool(style.get("quick", false)):
		detail_text = "%s　·　材料消耗高、CP 略低" % detail_text
	var made := int(_cooking.call("get_cooked_count", recipe_id)) if _cooking.has_method("get_cooked_count") else 0
	if made > 0:
		detail_text += "　·　已做 %d 份" % made
	if unlocked:
		detail_text += "　·　Lv.%d" % int(_cooking.call("get_recipe_level", recipe_id))
	var detail_label := UIStyle.label(detail_text, 22, UIStyle.TEXT_MUTED)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(detail_label)

	# 材料只顯示「單次需求量」（肉 70）：名稱亮灰白，只有數字依庫存上色
	# （足夠鮮綠、不足鮮紅）。顯示現有/需求會讓清單一整排數字難以掃讀。
	if not cost_keys.is_empty():
		var mat_row := HFlowContainer.new()
		mat_row.add_theme_constant_override("h_separation", 18)
		mat_row.add_theme_constant_override("v_separation", 4)
		info.add_child(mat_row)
		for key: String in cost_keys:
			var need := int(cost[key])
			var have := int(inv.get(key, 0))
			var item := HBoxContainer.new()
			item.add_theme_constant_override("separation", 6)
			item.add_child(UIStyle.label(resource_name(key), 22, UIStyle.TEXT_LIGHT))
			item.add_child(UIStyle.label(str(need), 22,
				UIStyle.MINT if have >= need else UIStyle.CORAL))
			mat_row.add_child(item)
	else:
		info.add_child(UIStyle.label("無需材料", 22, UIStyle.TEXT_MUTED))

	# 戰力預估：玩家最想知道「這一鍋煮完我會不會打得過下一關」。
	if unlocked:
		var pw: Dictionary = _cooking.call("preview_power", recipe_id) as Dictionary
		var now_p := float(pw.get("now", 0.0))
		var after_p := float(pw.get("after", 0.0))
		var delta := float(pw.get("delta", 0.0))
		var power_text := "完成後預估戰力：%s → %s（+%s）" % [
			UIStyle.fmt_num(int(round(now_p))),
			UIStyle.fmt_num(int(round(after_p))),
			UIStyle.fmt_num(int(round(delta))),
		]
		var power_label := UIStyle.label(power_text, 22, UIStyle.MINT)
		power_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(power_label)

		# 熟練度還要幾次才升級（owner 要求寫「距離下級還差 X 次」）。
		var lv := int(_cooking.call("get_recipe_level", recipe_id))
		var mx := int(_cooking.get("recipe_max_level"))
		var mastery := int(_cooking.call("get_recipe_mastery", recipe_id))
		var need := int(_cooking.call("get_mastery_need", recipe_id))
		var lv_text := ""
		if lv >= mx:
			lv_text = "Lv.%d（已滿級）" % lv
		elif need > 0:
			lv_text = "Lv.%d（距離下級還差 %d 次）" % [lv, maxi(0, need - mastery)]
		else:
			lv_text = "Lv.%d" % lv
		info.add_child(UIStyle.label(lv_text, 22, UIStyle.TEXT_MUTED))

	# 配方升級進度：幾份 / 下一級要幾份。
	# 玩家最常問的就是「我還要煮幾份才會升級」，直接畫成條比藏在彈窗好。
	if unlocked:
		info.add_child(_mastery_row(recipe_id))

	# 獲得預覽（含追趕加成）
	if unlocked:
		var preview: Dictionary = _cooking.call("preview_gain", recipe_id) as Dictionary
		var gain: Dictionary = preview.get("final_gain", {})
		var gain_parts: Array[String] = []
		for key: String in gain.keys():
			var amount := float(gain[key])
			if amount <= 0.0:
				continue
			gain_parts.append("%s+%s" % [UIStyle.stat_display_name(key), UIStyle.fmt_stat(key, amount)])

		var gain_text := "　".join(gain_parts)
		if bool(preview.get("catchup_applied", false)):
			gain_text += "　★追趕"
		info.add_child(UIStyle.label(gain_text, 22,
			UIStyle.GOLD if bool(preview.get("catchup_applied", false)) else UIStyle.MINT))
	else:
		# 未解鎖時一定要寫「還差多少」，只寫「進度 9 解鎖」玩家得自己算。
		var req := int(recipe.get("unlock_stage", 0))
		var now := int(_cooking.call("get_progress_score")) if _cooking.has_method("get_progress_score") else 0
		var lack := maxi(0, req - now)
		var line := "🔒 關卡進度 %d / %d 解鎖　·　還差 %d" % [now, req, lack]
		var label := UIStyle.label(line, 22, UIStyle.CORAL if highlighted else UIStyle.LOCKED.lightened(0.45))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(label)
		if highlighted:
			var tip := UIStyle.label("先回去打關卡推進度，這道菜就會解鎖", 20, UIStyle.GOLD)
			tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(tip)

	# 按鈕
	var btn: Button
	if not unlocked:
		btn = UIStyle.button("未解鎖", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 26)
		btn.disabled = true
	elif free_slot < 0:
		btn = UIStyle.button("欄位滿", UIStyle.LOCKED, UIStyle.TEXT_MUTED, 26)
		btn.disabled = true
	else:
		var check: Dictionary = _cooking.call("can_start", recipe_id, -1) as Dictionary
		var can := bool(check.get("ok", false))
		btn = UIStyle.button("料理" if can else str(check.get("reason", "無法料理")),
			UIStyle.MINT if can else UIStyle.LOCKED,
			UIStyle.TEXT_DARK if can else UIStyle.TEXT_MUTED, 26)
		btn.disabled = not can
		if can:
			btn.pressed.connect(_on_cook_pressed.bind(recipe_id))

	btn.custom_minimum_size = Vector2(180, 0)
	row.add_child(btn)

	return card


## 「推薦」小標籤：貼在卡片右上角。
## 用 Control 疊上去而不是塞進 HBox，才不會把右邊那顆料理鍵往下擠。
## 食譜標題底色：快炒暖橘／慢燉深青，色碼來自 data/recipes.json 的 title_bg。
func _title_chip(recipe_id: String, name_text: String) -> Control:
	var style: Dictionary = _cooking.call("get_recipe_style", recipe_id) as Dictionary
	var bg := Color(str(style.get("title_bg", "#0f4c4c")))
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var box := UIStyle.panel(bg, 12)
	box.set_content_margin_all(10.0)
	chip.add_theme_stylebox_override("panel", box)
	var label := UIStyle.title(name_text, 30, UIStyle.TEXT_LIGHT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(label)
	return chip


## 風格標籤：快炒／慢燉。文字與顏色都來自 data/recipes.json 的 styles，
## UI 不寫死，改平衡表就同步列表與彈窗。
func _style_tag(recipe_id: String) -> Control:
	var style: Dictionary = _cooking.call("get_recipe_style", recipe_id) as Dictionary
	var col := Color(str(style.get("color", "#6ee7b7")))
	var tag := PanelContainer.new()
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := UIStyle.panel(col.darkened(0.3), 10)
	box.set_content_margin_all(8.0)
	tag.add_theme_stylebox_override("panel", box)
	var label := UIStyle.label(str(style.get("name", "慢燉")), 20, col.lightened(0.35))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(label)
	return tag


func _recommend_badge() -> Control:
	var wrap := Control.new()
	wrap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.offset_left = -120
	wrap.offset_right = -8
	wrap.offset_top = 8
	wrap.custom_minimum_size = Vector2(112, 40)

	var badge := PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.set_anchors_preset(Control.PRESET_FULL_RECT)
	badge.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.GOLD, 12))
	wrap.add_child(badge)

	var label := UIStyle.label("推薦", 22, UIStyle.TEXT_DARK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(label)
	return wrap


## 一鍵收成：全部完成的欄位一次收進食物欄。
func _on_collect_all() -> void:
	if _cooking == null:
		return
	var result: Dictionary = _cooking.call("collect_all_to_stock") as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "沒有煮好的料理")))
		return
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	UIBridge.reward(self, "收成 ×%d" % int(result.get("count", 0)), UIStyle.ACTION_ON)
	_refresh()


## 熟練度進度條：本級已做 / 需要量。滿級與卡突破節點各有不同文案。
func _mastery_row(recipe_id: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var level := int(_cooking.call("get_recipe_level", recipe_id))
	var max_level := int(_cooking.get("recipe_max_level"))
	var mastery := int(_cooking.call("get_recipe_mastery", recipe_id))
	var need := int(_cooking.call("get_mastery_need", recipe_id))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	var label: Label
	if level >= max_level:
		label = UIStyle.label("熟練度　已滿級", 20, UIStyle.GOLD)
	elif need <= 0:
		label = UIStyle.label("熟練度　待突破（配方等級 %d）" % level, 20, UIStyle.CORAL)
	else:
		label = UIStyle.label("熟練度　%d / %d" % [mini(mastery, need), need], 20, UIStyle.TEXT_MUTED)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 12)
	bar.show_percentage = false
	bar.max_value = float(maxi(1, need if need > 0 else 1))
	bar.value = float(mini(mastery, need)) if need > 0 else float(maxi(1, need))
	bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 6))
	bar.add_theme_stylebox_override(
		"fill", UIStyle.panel(UIStyle.GOLD if level < max_level else UIStyle.MINT, 6))
	box.add_child(bar)
	return box


func _on_cook_pressed(recipe_id: String) -> void:
	if _cooking == null:
		return

	var result: Dictionary = _cooking.call("start_cooking", recipe_id, -1) as Dictionary
	if not bool(result.get("ok", false)):
		toast(str(result.get("reason", "無法料理")))
		return

	var recipe: Dictionary = _cooking.call("get_recipe", recipe_id) as Dictionary
	toast("開始料理：%s" % str(recipe.get("name", recipe_id)))
	_rebuild_slots()
	_rebuild_recipes()


# ============================================================================
# 工具
# ============================================================================

## 收成時讓首頁那隻史萊姆跳一下。跨頁找節點本來就不該是常態，
## 所以整段包在 has_method 檢查裡，找不到就安靜跳過。
func _find_slime() -> SlimeView:
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null or not shell.has_method("find_slime_view"):
		return null
	return shell.call("find_slime_view") as SlimeView


## 純展示容器（面板、盒狀排版、背景、圖片）不吃滑鼠按住事件，
## 讓拖曳與觸控滑動穿過它們到達捲動層；按鈕等互動元件維持原樣。
func _soften_mouse(node: Node) -> void:
	if node == null:
		return
	if node is Control and not (node is BaseButton) and not bool(node.get_meta("no_drag_scroll", false)):
		var c := node as Control
		if c is PanelContainer or c is BoxContainer or c is MarginContainer or c is ColorRect or c is TextureRect or c is CenterContainer:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in node.get_children():
		_soften_mouse(child)
