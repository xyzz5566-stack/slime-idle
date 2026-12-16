extends PanelContainer

## ============================================================================
## FeedShelf.gd — 史萊姆頁的「食物欄」
##
## 只做三件事：列出庫存料理、單擊餵 1 份、長按連續餵。
## 「餵食演出」由外層（home/page.gd）負責，這裡只發訊號，
## 因為演出要動到場上的 SlimeView 與粒子，不該讓這個面板去摸別人的節點。
##
## 手勢規則（owner 2026-12-04）：
##   按下 0.3 秒內放開 → 餵 1 份
##   按住超過 0.3 秒   → 進入連餵，每 0.15 秒自動餵 1 份直到放手或沒貨
## ============================================================================

signal feed_one(recipe_id: String)
signal feed_hold(recipe_id: String)
## 暗黑料理走獨立管線：CookingSystem.feed_dark_dish 自己給隨機永久屬性，
## 不能流入一般 feed_slime（那道料理 base_gain 是空的，餵了等於白丟）。
signal dark_fed(report: Dictionary)

const HOLD_DELAY: float = 0.3
const HOLD_INTERVAL: float = 0.15
const DARK_RECIPE_ID: String = "recipe_dark_dish"

var cooking: Node = null

var _row: VBoxContainer = null
var _hold_timer: float = 0.0
var _hold_next: float = 0.0
var _hold_id: String = ""
var _pressing: bool = false


func _ready() -> void:
	add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL, 18))
	mouse_filter = Control.MOUSE_FILTER_STOP

	_row = VBoxContainer.new()
	_row.add_theme_constant_override("separation", 8)
	add_child(_row)
	set_process(false)


func refresh() -> void:
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()

	if cooking == null:
		_row.add_child(UIStyle.label("CookingSystem 未就緒", 22, UIStyle.CORAL))
		return

	var stock: Dictionary = cooking.call("get_dish_stock") as Dictionary
	if stock.is_empty():
		_row.add_child(UIStyle.label("食物欄是空的　·　去廚房煮點東西", 22, UIStyle.TEXT_MUTED))
		return

	for raw_id: Variant in stock.keys():
		var rid := str(raw_id)
		_row.add_child(_dish_row(rid, int(stock[raw_id])))


func _dish_row(recipe_id: String, amount: int) -> Control:
	var card := PanelContainer.new()
	var recipe: Dictionary = cooking.call("get_recipe", recipe_id) as Dictionary
	var is_dark := bool(recipe.get("is_dark", false)) or recipe_id == DARK_RECIPE_ID
	# 暗黑料理用紫黑邊框獨立標示：混在正常料理裡玩家會誤餵給主力史萊姆。
	if is_dark:
		card.add_theme_stylebox_override("panel",
			UIStyle.panel(Color("#221026"), 14, Color("#8b5cf6"), 3))
	else:
		card.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL_HI, 14))
	card.mouse_filter = Control.MOUSE_FILTER_STOP

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var name := str(recipe.get("name", recipe_id))

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)
	info.add_child(UIStyle.label("%s　×%d" % [name, amount], 26, UIStyle.TEXT_LIGHT))

	if is_dark:
		var tag := UIStyle.label("試毒安慰獎 · 隨機永久屬性", 18, Color("#c084fc"))
		tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(tag)

	# 這道料理一份給什麼：玩家要能比較「餵哪個划算」。
	var gain: Dictionary = recipe.get("base_gain", {}) as Dictionary
	var mult := float(cooking.call("get_recipe_mult", recipe_id))
	var parts: Array[String] = []
	for key: Variant in gain.keys():
		var v := float(gain[key]) * mult
		if v <= 0.0:
			continue
		parts.append("%s+%s" % [UIStyle.stat_display_name(str(key)), UIStyle.fmt_stat(str(key), v)])
	var sub_text := " ".join(parts) if not parts.is_empty() else "—"
	if is_dark and parts.is_empty():
		sub_text = "吃下去才知道會發生什麼"
	var sub := UIStyle.label(sub_text, 20, Color("#c084fc") if is_dark else UIStyle.MINT)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(sub)

	var feedable := int(cooking.call("get_feedable_amount", recipe_id))
	var reserve := int(cooking.call("get_feed_reserve", recipe_id))
	var hint := "按住連餵"
	if feedable < amount and reserve > 0:
		# 保留量要講出來，否則玩家會以為「明明有 5 份怎麼只能餵 2 份」。
		hint = "保留 %d 份給突破" % reserve
	elif feedable <= 0:
		hint = "全數保留給突破"
	var hint_label := UIStyle.label(hint, 18,
		UIStyle.GOLD if feedable <= 0 else UIStyle.TEXT_MUTED)
	hint_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(hint_label)

	card.gui_input.connect(_on_dish_input.bind(recipe_id))
	return card


func _on_dish_input(event: InputEvent, recipe_id: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_pressing = true
			_hold_id = recipe_id
			_hold_timer = 0.0
			_hold_next = 0.0
			set_process(true)
		else:
			var was_holding := _hold_timer >= HOLD_DELAY
			_pressing = false
			_hold_id = ""
			set_process(false)
			# 沒進入長按階段 → 視為單擊，餵 1 份。
			if not was_holding:
				_feed_single(recipe_id)
		accept_event()


## 單份餵食：暗黑料理改走 feed_dark_dish（隨機永久屬性 + 金幣安慰獎）。
func _feed_single(recipe_id: String) -> void:
	if recipe_id == DARK_RECIPE_ID:
		_feed_dark()
		return
	feed_one.emit(recipe_id)


func _feed_dark() -> void:
	if cooking == null:
		return
	var report: Dictionary = cooking.call("feed_dark_dish", 1) as Dictionary
	if not bool(report.get("ok", false)):
		return
	# 這裡可能是在卡片自己的 gui_input 訊號裡被呼叫，直接重建會拆掉正在發訊號的節點。
	call_deferred("refresh")
	dark_fed.emit(report)


func _process(delta: float) -> void:
	if not _pressing:
		set_process(false)
		return
	_hold_timer += delta
	if _hold_timer < HOLD_DELAY:
		return
	_hold_next -= delta
	if _hold_next > 0.0:
		return
	_hold_next = HOLD_INTERVAL
	if _hold_id.is_empty():
		return
	if _hold_id == DARK_RECIPE_ID:
		# 暗黑料理連餵：仍是一份一份呼叫，讓每次隨機屬性各自結算。
		_feed_dark()
		if int(cooking.call("get_dish_amount", DARK_RECIPE_ID)) <= 0:
			_pressing = false
			_hold_id = ""
			set_process(false)
		return
	feed_hold.emit(_hold_id)
