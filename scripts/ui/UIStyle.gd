class_name UIStyle
extends RefCounted

## ============================================================================
## UIStyle.gd — 共用視覺樣式（純程式，無需 .tres 資源）
##
## 為什麼不用 Theme 資源檔：Theme .tres 是二進位／易手寫錯誤的格式，
## 而且這階段還在改版。用程式建樣式可以版控 diff、也能在測試裡驗證。
## 穩定期後可再匯出成 .tres 給設計師調。
##
## 字型：Godot 內建字型不含中文字，正式版請把 CJK 字型放到 FONT_PATH。
## 找不到時自動退回內建字型（會顯示方框，但不會崩潰）。
## ============================================================================

const FONT_PATH: String = "res://assets/fonts/ui_font.ttf"



## 直屏 1080×1920 的設計基準
const DESIGN_SIZE := Vector2(1080.0, 1920.0)
const SAFE_TOP: int = 96
const SAFE_BOTTOM: int = 64
const PAD: int = 32
const GAP: int = 20
const RADIUS: int = 28

## 全域字級倍率。1080×1920 設計基準在手機上（尤其 6.1 吋）偏小，
## 這裡統一放大：所有 UIStyle.label／title／button 都會乘上此值，
## 個別頁面不需要再各自 +2。改這一個數字就能整體調整。
const FONT_SCALE: float = 1.3

## 依倍率換算字級（四捨五入到整數，避免小數造成排版抖動）。
static func fs(size: int) -> int:
	return maxi(12, int(round(float(size) * FONT_SCALE)))

# --- 調色盤 ---------------------------------------------------------------
const BG_DEEP := Color("#0e1b26")
const BG_PANEL := Color("#17293a")
const BG_PANEL_HI := Color("#20374d")
const CARD := Color("#f6f1e7")
const CARD_DIM := Color("#d9d2c4")
const TEXT_DARK := Color("#1f2d3a")
const TEXT_MUTED := Color("#7c8b99")
## 奶油底卡片（CARD）上的次要文字。
## TEXT_MUTED 在 #f6f1e7 上對比只有 2.8:1，整排「？？？」會糊成一片（實測），
## 所以卡片內一律改用這組深一階的顏色。
const CARD_TEXT_MUTED := Color("#6b6155")
## 奶油底上的「強調金」。GOLD #ffd166 在 #f6f1e7 上對比只有 1.3:1，
## 標題會淡到快看不見（實測），卡片內一律用這支深金。
const CARD_GOLD := Color("#9a6b12")
const TEXT_LIGHT := Color("#eaf2f8")
const MINT := Color("#6ee7b7")
const MINT_DARK := Color("#2fa87c")
const CORAL := Color("#ff8a7a")
const GOLD := Color("#ffd166")
## 挖礦道具主色：炸彈橘、鑽頭藍（大按鈕底色，深色字才好讀）。
const ORANGE := Color("#ff8a4c")
const BLUE := Color("#4fb3d9")
const LOCKED := Color("#42566b")
## 「現在可以按」的亮色塊與「冷卻／不可按」的深灰底：
## 一鍵種滿、一鍵收成、可收成農地／灶台共用同一組，才不會有的亮有的暗。
const ACTION_ON := Color("#6ee7b7")
const ACTION_OFF := Color("#2c3742")
## 烹飪「完成可領取」格：暖金橘。勿與 ACTION_ON 薄荷綠或循環天藍混用。
const COOK_DONE := Color("#F59E0B")
## 烹飪「循環 開」按鈕：天藍；未開啟沿用深灰底。
const COOK_CYCLE_ON := Color("#38BDF8")

static var _font: Font = null
static var _font_loaded: bool = false
## 標題用的粗體字型（可變字型拉 wght 軸）；需為 static 才能在 static func 內存取。
static var _bold_font: Font = null


# ============================================================================
# 字型
# ============================================================================

## 取得 UI 字型；有外部字型就用，否則退回內建。
## 用 static var 快取，避免每個 Label 都重新讀檔。
static func get_font() -> Font:
	if _font_loaded:
		return _font

	_font_loaded = true
	if ResourceLoader.exists(FONT_PATH):
		var loaded: Variant = ResourceLoader.load(FONT_PATH)
		if loaded is Font:
			_font = loaded as Font
			return _font

	push_warning("UIStyle: 找不到 %s，中文會顯示為方框。請放入 CJK 字型。" % FONT_PATH)
	_font = ThemeDB.fallback_font
	return _font


## 粗體：若是可變字型（VariableFont），用 FontVariation 拉字重軸。
## 非可變字型時直接回傳原字型（由係統模擬粗體）。
static func get_bold_font() -> Font:
	var base := get_font()

	if _bold_font != null:
		return _bold_font

	if base is FontFile:
		var variation := FontVariation.new()
		variation.base_font = base
		# OpenType 軸標籤「wght」= 0x77676874（可變字型的字重軸）
		variation.variation_opentype = {0x77676874: 700.0}
		_bold_font = variation
		return _bold_font

	return base


static func has_cjk_font() -> bool:
	return ResourceLoader.exists(FONT_PATH)


# ============================================================================
# 樣式盒
# ============================================================================

static func panel(
	bg: Color = BG_PANEL,
	radius: int = RADIUS,
	border_color: Color = Color(0, 0, 0, 0),
	border_width: int = 0
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(0.0)
	if border_width > 0 and border_color.a > 0.0:
		box.border_color = border_color
		box.set_border_width_all(border_width)
	return box


## 卡片：圓角 + 底部厚邊，做出輕微立體感。
static func card(bg: Color = CARD) -> StyleBoxFlat:
	var box := panel(bg, RADIUS)
	box.shadow_color = Color(0, 0, 0, 0.25)
	box.shadow_size = 6
	box.shadow_offset = Vector2(0, 4)
	return box


# ============================================================================
# 控制項工廠
# ============================================================================

static func label(text: String, size: int, color: Color = TEXT_LIGHT) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_override("font", get_font())
	node.add_theme_font_size_override("font_size", fs(size))
	node.add_theme_color_override("font_color", color)
	return node


static func title(text: String, size: int, color: Color = TEXT_LIGHT) -> Label:
	var node := label(text, size, color)
	node.add_theme_font_override("font", get_bold_font())
	return node


static func button(text: String, bg: Color = MINT, text_color: Color = TEXT_DARK, font_size: int = 34) -> Button:
	var node := Button.new()
	node.text = text
	node.add_theme_font_size_override("font_size", fs(font_size))
	node.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	apply_button_style(node, bg, text_color)
	return node


## 分段切換（玩法／掛機）：膠囊形兩按鈕，選中亮薄荷、未選暗底。
## 為什麼不用 UIStyle.button：button 的圓角是 22 且內距很大，兩顆平排會變成兩塊大方塊，
## 而「玩法／掛機」是常常要切的高頻控制，要一眼看出哪一顆是選中的。
static func tab_pill(text: String, font_size: int = 30) -> Button:
	var node := Button.new()
	node.text = text
	node.add_theme_font_size_override("font_size", fs(font_size))
	node.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	node.custom_minimum_size = Vector2(0, 76)
	apply_tab_pill_style(node, false)
	return node


## 重新上色膠囊分段按鈕。active=true 是選中態。
static func apply_tab_pill_style(node: Button, active: bool) -> void:
	var bg := MINT if active else Color(1, 1, 1, 0.10)
	var text_color := TEXT_DARK if active else TEXT_LIGHT
	node.add_theme_font_override("font", get_bold_font() if active else get_font())
	node.add_theme_color_override("font_color", text_color)
	node.add_theme_color_override("font_hover_color", text_color)
	node.add_theme_color_override("font_pressed_color", text_color)
	node.add_theme_color_override("font_disabled_color", Color(text_color, 0.45))
	for key: String in ["normal", "hover", "pressed", "disabled"]:
		var box := panel(bg, 38)
		box.set_content_margin_all(0.0)
		box.content_margin_left = 34.0
		box.content_margin_right = 34.0
		if key == "hover":
			box.bg_color = bg.lightened(0.10)
		elif key == "pressed":
			box.bg_color = bg.darkened(0.12)
		node.add_theme_stylebox_override(key, box)


## 重新上色既有按鈕。
## 必要性：按鈕建立後若只改 text / disabled，stylebox 仍是舊配色，
## 會出現「已可點擊卻看起來是灰的」這種假禁用外觀。
##
## keep_bg_when_disabled：禁用時仍保留指定底色（只用低透明度文字表達不可按）。
## 用於「看得見但還不能按」的鎖定提示——一律播成灰底會讓文字幾乎讀不到。
static func apply_button_style(
	node: Button, bg: Color, text_color: Color, keep_bg_when_disabled: bool = false
) -> void:
	node.add_theme_font_override("font", get_font())
	node.add_theme_color_override("font_color", text_color)
	node.add_theme_color_override("font_hover_color", text_color)
	node.add_theme_color_override("font_pressed_color", text_color)
	node.add_theme_color_override(
		"font_disabled_color",
		Color(text_color, 0.62) if keep_bg_when_disabled else Color(text_color, 0.45)
	)

	var normal := panel(bg, 22)
	normal.set_content_margin_all(22.0)
	var hover := panel(bg.lightened(0.12), 22)
	hover.set_content_margin_all(22.0)
	var pressed := panel(bg.darkened(0.15), 22)
	pressed.set_content_margin_all(22.0)
	var disabled_bg := bg if keep_bg_when_disabled else LOCKED
	var disabled := panel(disabled_bg, 22)
	disabled.set_content_margin_all(22.0)

	node.add_theme_stylebox_override("normal", normal)
	node.add_theme_stylebox_override("hover", hover)
	node.add_theme_stylebox_override("pressed", pressed)
	node.add_theme_stylebox_override("disabled", disabled)


static func panel_container(style: StyleBox = null) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", style if style != null else card())
	return node


## PanelContainer 的內距要設在 StyleBox 上，這裡做一個便利包裝。
static func card_container(bg: Color = CARD, margin: int = 28) -> PanelContainer:
	var box := card(bg)
	box.set_content_margin_all(float(margin))
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", box)
	return node


static func spacer(height: int) -> Control:
	var node := Control.new()
	node.custom_minimum_size = Vector2(0, height)
	return node


static func hsep(height: int = 1, color: Color = Color(1, 1, 1, 0.08)) -> ColorRect:
	var node := ColorRect.new()
	node.color = color
	node.custom_minimum_size = Vector2(0, height)
	return node


# ============================================================================
# 格式化
# ============================================================================

## 大數字縮寫：1234 → 1.2K、1234567 → 1.23M
static func fmt_num(value: int) -> String:
	var negative := value < 0
	var n := absi(value)
	var text := ""

	if n < 1000:
		text = str(n)
	elif n < 1_000_000:
		text = "%.1fK" % (float(n) / 1000.0)
	elif n < 1_000_000_000:
		text = "%.2fM" % (float(n) / 1_000_000.0)
	else:
		text = "%.2fB" % (float(n) / 1_000_000_000.0)

	return ("-" + text) if negative else text


## 秒數 → mm:ss（給烹飪倒數）
static func fmt_clock(seconds: float) -> String:
	var total := maxi(0, int(ceil(seconds)))
	# 全遊戲倒數統一格式：未滿 1 小時 MM:SS，滿 1 小時 HH:MM:SS。
	# 原本一律 MM:SS，11 小時會變成 719:18，玩家讀不出那是幾小時。
	if total >= 3600:
		return "%02d:%02d:%02d" % [total / 3600, (total % 3600) / 60, total % 60]
	return "%02d:%02d" % [total / 60, total % 60]


## 屬性顯示：比率型別顯示百分比
static func fmt_stat(key: String, value: float) -> String:
	if key == "crit_rate":
		return "%.1f%%" % (value * 100.0)
	if key == "attack_speed":
		return "%.2f" % value
	return "%.0f" % value


static func stat_display_name(key: String) -> String:
	match key:
		"max_hp":
			return "生命"
		"attack":
			return "攻擊"
		"attack_speed":
			return "攻速"
		"crit_rate":
			return "爆擊"
		_:
			return key
