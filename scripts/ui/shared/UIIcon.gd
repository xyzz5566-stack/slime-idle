class_name UIIcon
extends Control

## ============================================================================
## UIIcon.gd — 可替換圖檔的圓形圖示
##
## 目的：所有「圓形按鈕」的外觀都走這裡，未來美術給圖只要丟檔案，
## 不必回來改程式。載入順序：
##   1. assets/ui/icons/<key>.png
##   2. assets/ui/icons/<key>.svg
##   3. 內建幾何圖形（data/ui_icons.json 的 fallback 扇角比例 + color）
##
## 圖檔不存在不是錯誤，只是還沒換皮；這裡絕不 push_error。
## ============================================================================

const CONFIG_PATH: String = "res://data/ui_icons.json"

## key -> {"label": String, "color": Color, "fallback": float}
static var _config: Dictionary = {}
static var _loaded: bool = false

var icon_key: String = ""
var icon_size: float = 112.0
## 被選中時在圓外畫一圈亮環。
var highlighted: bool = false
## 只有圖、沒有底色圓（給純圖示用）。
var show_disc: bool = true

var _label_text: String = ""
var _font_size: int = 26
var _texture: Texture2D = null


static func _ensure_config() -> void:
	if _loaded:
		return
	_loaded = true
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	_config = parsed as Dictionary


## 目錄設定（預設 res://assets/ui/icons），由 ui_icons.json 決定。
static func icons_dir() -> String:
	_ensure_config()
	var dir := str((_config as Dictionary).get("icons_dir", "res://assets/ui/icons"))
	return dir if not dir.is_empty() else "res://assets/ui/icons"


static func display_label(key: String) -> String:
	_ensure_config()
	var entry: Variant = (_config.get("icons", {}) as Dictionary).get(key, null)
	if typeof(entry) == TYPE_DICTIONARY:
		var label := str((entry as Dictionary).get("label", ""))
		if not label.is_empty():
			return label
	return key


static func color_of(key: String) -> Color:
	_ensure_config()
	var entry: Variant = (_config.get("icons", {}) as Dictionary).get(key, null)
	if typeof(entry) == TYPE_DICTIONARY:
		var hex := str((entry as Dictionary).get("color", ""))
		if not hex.is_empty():
			return Color(hex)
	return UIStyle.MINT


static func fallback_ratio(key: String) -> float:
	_ensure_config()
	var table: Variant = _config.get("fallback", {})
	if typeof(table) == TYPE_DICTIONARY:
		var value: Variant = (table as Dictionary).get(key, null)
		if value != null:
			return clampf(float(value), 0.0, 1.0)
	return 0.65


## 依約定路徑找圖檔；找不到回 null（這是正常情況，不是錯誤）。
static func texture_for(key: String) -> Texture2D:
	var dir := icons_dir()
	for ext: String in ["png", "svg", "webp"]:
		var path := "%s/%s.%s" % [dir, key, ext]
		if not ResourceLoader.exists(path):
			continue
		var res: Resource = load(path)
		if res is Texture2D:
			return res as Texture2D
	return null


## 資源圖示：走 assets/ui/resources/<id>.png，沒圖檔回 null。
## 資源列用它顯示「金幣／礦石／魚」等小圖，缺圖時畫面自動退回文字。
static func resource_texture(id: String, _size: int = 40) -> Texture2D:
	var dir := icons_dir()
	# icons_dir 是 .../assets/ui/icons，資源圖放在同層的 resources/。
	var base := dir.get_base_dir() + "/resources"
	for ext: String in ["png", "svg", "webp"]:
		var path := "%s/%s.%s" % [base, id, ext]
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				return res as Texture2D
	return null


## 建立一顆圓形圖示。text 為空時只畫圖形。
static func make(key: String, diameter: float, text: String = "", font_size: int = 26) -> UIIcon:
	var node := UIIcon.new()
	node.icon_key = key
	node.icon_size = diameter
	node._label_text = text
	node._font_size = font_size
	node.custom_minimum_size = Vector2(diameter, diameter)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


func _ready() -> void:
	_texture = texture_for(icon_key)
	queue_redraw()


func _draw() -> void:
	var r := icon_size * 0.5
	var center := Vector2(icon_size, icon_size) * 0.5
	var tint := color_of(icon_key)

	if show_disc:
		draw_circle(center, r, tint.darkened(0.55))
		# 內圈亮一階，讓圓有厚度而不只是平塗。
		draw_circle(center, r * 0.86, tint.darkened(0.28))

	if _texture != null:
		# 圖留 12% 邊距，避免貼死在圓邊。
		var inner := r * 0.76
		draw_texture_rect(_texture, Rect2(center - Vector2(inner, inner), Vector2(inner, inner) * 2.0), false)
	elif show_disc:
		# 還沒有圖檔：畫一個扇形當作佔位符，比例由 JSON 決定。
		var ratio := fallback_ratio(icon_key)
		if ratio > 0.0:
			var points := PackedVector2Array([center])
			var steps := 36
			var span := TAU * ratio
			for i in range(steps + 1):
				var a := -PI * 0.5 + span * float(i) / float(steps)
				points.append(center + Vector2(cos(a), sin(a)) * r * 0.74)
			draw_colored_polygon(points, tint)

	if highlighted:
		draw_arc(center, r - 2.0, 0.0, TAU, 64, UIStyle.MINT, 5.0, true)

	# 文字只是「還沒換圖」時的佔位說明：一旦放進圖檔就自動不畫，
	# 免得美術的圖被程式文字壓在上面。
	if not _label_text.is_empty() and _texture == null:
		var font := UIStyle.get_bold_font() if UIStyle.has_cjk_font() else UIStyle.get_font()
		var fs := UIStyle.fs(_font_size)
		var width := font.get_string_size(_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# 字太長就縮字，而不是讓它頂出圓外：三字標籤（史萊姆）在 112px 圓上
		# 用原本字級會直接壓到圓弧外面，看起來像版面壞掉。
		var limit := r * 1.54
		if width > limit and width > 0.0:
			fs = maxi(12, int(floor(float(fs) * limit / width)))
			width = font.get_string_size(_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# 垂直置中：底線從圓心往下推半個字高，字身才會落在圓的視覺中心。
		var baseline := center.y + fs * 0.36
		var text_pos := Vector2(center.x - width * 0.5, baseline)
		# 先畫一層暗色位移當陰影：扇形底色偏亮時純深字會看不清楚。
		draw_string(
			font, text_pos + Vector2(0, 2),
			_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.55)
		)
		draw_string(
			font, text_pos,
			_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UIStyle.TEXT_LIGHT
		)


func set_highlight(on: bool) -> void:
	if highlighted == on:
		return
	highlighted = on
	queue_redraw()


## 熱替換圖檔後呼叫（除錯用）。
func reload_texture() -> void:
	_texture = texture_for(icon_key)
	queue_redraw()
