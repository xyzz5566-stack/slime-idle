extends Control

## ============================================================================
## RefillShopPopup.gd — 魚叉／漁網「＋」號的購買小浮窗（TASK 02-D）
##
## 只負責「選組數 + 顯示價錢」；扣款與補數量一律沿用
## FishingSystem.buy_refill / buy_net_refill，價格一律問 RefillShop，
## 這裡不重算任何平衡數值。
##
## 版面規則（owner 定案）：
##   - 錨定在觸發它的「＋」號正上方，靠近螢幕邊緣只做必要水平修正
##   - 卡片最下方就是「確認購買」，離原本的＋號最近，減少手指移動
##   - 全螢幕透明攔截層：點外部＝關閉，同時擋住觸控穿透（不誤射魚叉／誤撒網）
## ============================================================================

signal buy_requested(kind: String, groups: int)
signal closed

const MAX_GROUPS: int = 10
const CARD_W: float = 440.0
const GAP_ABOVE_PLUS: float = 10.0
const EDGE_PAD: float = 32.0

var _kind: String = "spear"
var _fishing: Node = null
var _anchor: Control = null
var _groups: int = 1
## 剛開啟的瞬間吞掉殘留的手指放開／滑鼠放開事件，避免「一打開就關掉」。
var _ignore_until_ms: int = 0

var _catcher: Control = null
var _card: PanelContainer = null
var _title_label: Label = null
var _amount_label: Label = null
var _qty_label: Label = null
var _total_label: Label = null
var _limit_label: Label = null
var _minus: Button = null
var _plus: Button = null
var _buy_btn: Button = null
## 觸控同時送 mouse 與 screen_touch 事件；只允許關一次。
var _closing: bool = false


func setup(kind: String, fishing: Node, anchor: Control) -> void:
	_kind = kind
	_fishing = fishing
	_anchor = anchor


func _ready() -> void:
	_ignore_until_ms = Time.get_ticks_msec() + 200
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# 透明攔截層：吃掉所有落在浮窗以外的觸控，避免點到下面的池塘變成誤射。
	_catcher = Control.new()
	_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	# 讓頁面的「空白拖曳捲頁」不要把浮窗當空白（否則會在浮窗上滑動捲到下層卡片）。
	_catcher.set_meta("no_drag_scroll", true)
	_catcher.gui_input.connect(_on_catcher_input)
	add_child(_catcher)

	_card = UIStyle.card_container(UIStyle.BG_PANEL, 24)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.set_meta("no_drag_scroll", true)
	_card.custom_minimum_size = Vector2(CARD_W, 0)
	add_child(_card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_card.add_child(box)

	_title_label = UIStyle.title("", 30, UIStyle.TEXT_LIGHT)
	box.add_child(_title_label)

	_amount_label = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	box.add_child(_amount_label)

	box.add_child(_qty_row())

	_total_label = UIStyle.title("", 28, UIStyle.GOLD)
	box.add_child(_total_label)

	_limit_label = UIStyle.label("", 20, UIStyle.TEXT_MUTED)
	box.add_child(_limit_label)

	# 確認購買固定在卡片最下方（＝最靠近＋號）。
	_buy_btn = UIStyle.button("購買", UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	_buy_btn.custom_minimum_size = Vector2(0, 84)
	_buy_btn.focus_mode = Control.FOCUS_NONE
	_buy_btn.pressed.connect(_on_buy)
	box.add_child(_buy_btn)

	resized.connect(_relayout)
	_refresh()
	call_deferred("_relayout")


## 「－／組數／＋」。
func _qty_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	_minus = UIStyle.button("－", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_minus.custom_minimum_size = Vector2(92, 72)
	_minus.focus_mode = Control.FOCUS_NONE
	_minus.pressed.connect(_on_step.bind(-1))
	row.add_child(_minus)

	_qty_label = UIStyle.title("1 組", 28, UIStyle.TEXT_LIGHT)
	_qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_qty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_qty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_qty_label.custom_minimum_size = Vector2(0, 72)
	row.add_child(_qty_label)

	_plus = UIStyle.button("＋", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_plus.custom_minimum_size = Vector2(92, 72)
	_plus.focus_mode = Control.FOCUS_NONE
	_plus.pressed.connect(_on_step.bind(1))
	row.add_child(_plus)

	return row


func _on_step(delta: int) -> void:
	_groups = clampi(_groups + delta, 1, MAX_GROUPS)
	_refresh()


func _on_catcher_input(event: InputEvent) -> void:
	if _closing:
		accept_event()
		return
	if Time.get_ticks_msec() < _ignore_until_ms:
		accept_event()
		return
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		close()
		accept_event()
		return
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		close()
		accept_event()


func _on_buy() -> void:
	if _buy_btn.disabled:
		return
	buy_requested.emit(_kind, _groups)


func close() -> void:
	if _closing:
		return
	_closing = true
	closed.emit()
	queue_free()


## 外部（頁面）買完一輪後請浮窗重算價錢與剩餘次數。
func refresh_content() -> void:
	_refresh()


# ---------------------------------------------------------------------------
# 內容
# ---------------------------------------------------------------------------

func _price_for_kind(bought_today: int) -> Dictionary:
	if _kind == "net":
		return RefillShop.net_price_for(bought_today)
	return RefillShop.price_for(bought_today)


func _refresh() -> void:
	if _fishing == null:
		return
	var spear := _kind != "net"
	var title_name := str(_fishing.call("get_spear_name" if spear else "get_net_name"))
	var per := int(_fishing.get("net_refill_amount"))
	var bought := int(_fishing.call("get_net_refill_bought"))
	var gold_left := int(_fishing.call("get_net_refill_gold_left"))
	var unit := "支" if spear else "張"
	if spear:
		per = int(_fishing.call("get_refill_amount"))
		bought = int(_fishing.call("get_refill_bought_today"))
		gold_left = int(_fishing.call("get_refill_gold_left"))

	_title_label.text = "補充%s" % title_name
	_amount_label.text = "共 %d %s（每組 %d %s）" % [_groups * per, unit, per, unit]
	_qty_label.text = "%d 組" % _groups

	# 總價：逐組問 RefillShop，金幣用完那組會自動變愛心幣，可能混幣別。
	var gold_total := 0
	var heart_total := 0
	for i in range(_groups):
		var p := _price_for_kind(bought + i)
		if str(p.get("currency", "gold")) == "gold":
			gold_total += int(p.get("amount", 0))
		else:
			heart_total += int(p.get("amount", 0))
	var parts := PackedStringArray()
	if gold_total > 0:
		parts.append("金幣 %s" % UIStyle.fmt_num(gold_total))
	if heart_total > 0:
		parts.append("愛心幣 %s" % UIStyle.fmt_num(heart_total))
	if parts.is_empty():
		_total_label.text = "總價　—"
	else:
		_total_label.text = "總價　" + " ＋ ".join(parts)

	if gold_left > 0:
		_limit_label.text = "今日金幣次數剩 %d 次" % gold_left
	else:
		_limit_label.text = "今日金幣次數已用完，改扣愛心幣"

	# 錢不夠就先把按鈕擋掉（實際扣款仍由系統再檢查一次）。
	var gm := get_node_or_null("/root/GameManager")
	var affordable := true
	if gm != null:
		if gold_total > 0 and not bool(gm.call("has_resources", {"gold": gold_total})):
			affordable = false
		if heart_total > 0 and not bool(gm.call("has_resources", {"heart_coins": heart_total})):
			affordable = false
	_buy_btn.disabled = not affordable
	if affordable:
		UIStyle.apply_button_style(_buy_btn, UIStyle.MINT, UIStyle.TEXT_DARK)
		_buy_btn.text = "購買"
	else:
		UIStyle.apply_button_style(_buy_btn, UIStyle.LOCKED, UIStyle.TEXT_LIGHT, true)
		_buy_btn.text = "金幣／愛心幣不足"

	_minus.disabled = _groups <= 1
	_plus.disabled = _groups >= MAX_GROUPS
	for node in [_minus, _plus]:
		var btn: Button = node as Button
		if btn == null:
			continue
		UIStyle.apply_button_style(
			btn, UIStyle.BG_PANEL_HI if not btn.disabled else UIStyle.LOCKED,
			UIStyle.TEXT_LIGHT, true)

	_relayout()


# ---------------------------------------------------------------------------
# 定位：＋號正上方；貼邊只做必要水平修正
# ---------------------------------------------------------------------------

func _relayout() -> void:
	if _card == null:
		return
	# 字級會被 FONT_SCALE 放大，中文文案容易比 CARD_W 還寬；寧可加寬卡片也不裁字。
	var need := _card.get_combined_minimum_size()
	var target := Vector2(maxf(CARD_W, need.x), need.y)
	var w := target.x
	if _card.size != target:
		_card.size = target
	if _anchor == null or not _anchor.is_inside_tree():
		return
	var inv := get_global_transform().affine_inverse()
	var r := _anchor.get_global_rect()
	var tl: Vector2 = inv * r.position
	var br: Vector2 = inv * (r.position + r.size)
	var cx := (tl.x + br.x) * 0.5
	var area_w := size.x if size.x > 1.0 else 1080.0
	var x := cx - w * 0.5
	x = clampf(x, EDGE_PAD, maxf(EDGE_PAD, area_w - EDGE_PAD - w))
	var y := maxf(EDGE_PAD, tl.y - GAP_ABOVE_PLUS - target.y)
	_card.position = Vector2(round(x), round(y))
