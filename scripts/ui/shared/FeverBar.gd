extends HBoxContainer

## ============================================================================
## FeverBar.gd — 生活頁的「黃金時間」能量條（共用元件）
##
## 一行式：名稱＋狀態文字＋細能量條。狂熱中整條轉亮、文字變成倒數。
## 只用 Panel/Label/ProgressBar，沒有圖檔也能跑。
## ============================================================================

var domain: String = ""
var _fever: Node = null
var _title: Label = null
var _status: Label = null
var _bar: ProgressBar = null
var _accent: Color = UIStyle.GOLD
var _t: float = 0.0


func setup(domain_id: String) -> Control:
	domain = domain_id
	return self


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	custom_minimum_size = Vector2(0, 44)
	_fever = get_node_or_null("/root/FeverSystem")
	var _effect_text := ""
	if _fever != null:
		var cfg: Dictionary = (_fever.get("domains") as Dictionary).get(domain, {}) as Dictionary
		var hex := str(cfg.get("color", ""))
		if not hex.is_empty():
			_accent = Color(hex)
		_effect_text = str(cfg.get("effect", ""))

	# 標題直接寫出觸發效果（例：「黃金時間（烹飪速度 ×2）」）。
	# 只寫「黃金時間」玩家永遠不知道加的是什麼，得去翻說明。
	var title_text := "黃金時間"
	if not _effect_text.is_empty():
		title_text = "黃金時間（%s）" % _effect_text
	# 標題要放得下「黃金時間（漁獲與分數 ×2）」這種長字串，
	# 給 250px 會變成「黃金時間（收成 +5…」，效果等於沒寫。
	_title = UIStyle.label(title_text, 19, UIStyle.TEXT_MUTED)
	_title.custom_minimum_size = Vector2(330, 0)
	_title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_title)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 18)
	_bar.show_percentage = false
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.max_value = 1.0
	_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 9))
	_bar.add_theme_stylebox_override("fill", UIStyle.panel(_accent, 9))
	add_child(_bar)

	_status = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_status.custom_minimum_size = Vector2(210, 0)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_status)

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_process(true)
	_refresh()


func _process(delta: float) -> void:
	# 每 0.2 秒更新一次就夠（倒數以秒為單位，畫面上不需要每幀重繪）。
	_t += delta
	if _t < 0.2:
		return
	_t = 0.0
	_refresh()


func _refresh() -> void:
	if _fever == null or _bar == null:
		return
	if not bool(_fever.call("has_domain", domain)):
		visible = false
		return
	visible = true
	var active := bool(_fever.call("is_active", domain))
	_bar.value = float(_fever.call("progress_of", domain))
	_status.text = str(_fever.call("status_text", domain))
	if active:
		_status.add_theme_color_override("font_color", UIStyle.GOLD)
		_title.add_theme_color_override("font_color", UIStyle.GOLD)
		var need := maxi(1, int(_fever.call("threshold_of", domain)))
		var frac := clampf(float(_fever.call("seconds_left", domain)) / float(need), 0.0, 1.0)
		_bar.value = frac
	else:
		_status.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
		_title.add_theme_color_override("font_color", UIStyle.TEXT_MUTED)
