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
## 暗黑料理台詞輪替用（每次餵食換一句）。
var _taunt_index: int = 0
## 試毒演出前的體色，用來還原。
var _slime_color_before: Color = Color("#6ee7b7")
var _rank_label: Label = null
var _level_label: Label = null
var _exp_bar: ProgressBar = null
var _exp_label: Label = null
var _body_label: Label = null
var _body_bar: ProgressBar = null
var _break_card: PanelContainer = null
var _break_title: Label = null
var _break_box: VBoxContainer = null
var _break_btn: Button = null
var _feed_shelf: Control = null
## 進食演出排隊：連餵 0.15 秒一份比一趟演出（約 1.5 秒）短很多，
## 直接播會三顆食物疊在嘴裡；改成「前一顆演完才播下一顆」。
var _feed_queue: Array[Color] = []
var _feed_busy: bool = false
## 玩家可關掉的演出開關（老玩家嫌慢）。持久化在 GameManager 的 dev_config 旁。
var _show_feed_fx: bool = true
var _feed_fx_box: CheckBox = null
## 演出開關的持久化位置。刻意獨立成 ui_prefs.cfg，不碰 GameManager 的存檔版本
## （SAVE_VERSION 升版要處理遷移，為了 UI 偏好不值得）。
const UI_PREFS_PATH: String = "user://ui_prefs.cfg"
const FEED_SFX_MIN_GAP: float = 0.06
## 除錯快捷鍵開關。Web 匯出後 OS.is_debug_build() 一律 false，
## 所以另外開這個常數讓線上版也能測動作。**出正式版前改成 false**。
const DEBUG_HOTKEYS: bool = true
var _feed_sfx_cd: float = 0.0
## 連點偵測（三下把史萊姆嚇跑）。時間用 msec，不需要額外 timer。
var _poke_ms: int = 0
var _poke_hits: int = 0
## 全螢幕模式的舞台容器（史萊姆與食物的座標基準）。
var _stage: Control = null
var _next_card: Control = null
var _tutorial_card: Control = null
var _guide_banner: Control = null
var _badge_dot: PanelContainer = null
var _codex_btn: Button = null
var _job_badge: PanelContainer = null
var _job_badge_label: Label = null
## 迷你史萊姆指路（掛在 UIRoot 上，才不會被頁面的捲動容器裁掉）。
var _pointer: Control = null
## 全螢幕模式：被收起來的頁面區塊與左側抽屜。
var _drawer: PanelContainer = null
var _drawer_scroll: ScrollContainer = null
var _drawer_idx: int = -1
var _sections: Array[Control] = []
var _badge_row: Control = null
var _tut_card: Control = null
var _level_card: Control = null
var _feed_card: Control = null
## 中央黃色球球（食物庫存入口）與它的選單。
var _food_marker: Control = null
var _food_picker: PanelContainer = null
## 點窗外關閉用的全螢幕遮罩（有面板開著才顯示）。
var _backdrop: Button = null
## 左側泡泡列（抽屜打開時要往右讓開，否則會被 430px 的抽屜蓋住點不到）。
var _bubble_col: VBoxContainer = null
## 手感調整面板（丟出速度／反彈／體型）。owner 2026-12-29：直接給滑桿自己調。
var _tune_panel: PanelContainer = null
var _tune_btn: Button = null
## 左上角三條浮空資訊（物資／狀態／突破）。owner 2026-12-26 手繪定案。
var _hud: Control = null
const SlimePointerGuideScript := preload("res://scripts/ui/shared/SlimePointerGuide.gd")
const HomeHUDScript := preload("res://scripts/ui/modules/home/home_hud.gd")


## ===== 全螢幕模式（owner 2026-12-25）=====
## 主頁改成「只有史萊姆 + 一顆食物」的展示畫面，其餘 UI 全部先隱藏。
## 開關集中在 FULLSCREEN_HOME，未來要改回一般版面時改這一個常數即可。
## 觸發方式：史萊姆頁再多加兩顆按鈕之外的入口都在右上角泡泡圈（占位）。
const FULLSCREEN_HOME: bool = true


func _build_body() -> void:
	if FULLSCREEN_HOME:
		_build_fullscreen_body()
		return
	var column := content()
	column.add_theme_constant_override("separation", UIStyle.GAP)

	# 主線引導條放「最上面」：新手第一眼先看到這一步要做什麼。
	_guide_banner = _build_guide_banner()
	column.add_child(_guide_banner)
	column.add_child(_build_slime_area())
	# 新手引導卡放最上面（在下一步推薦之前）：還在教學中的玩家
	# 只需要讀「現在這一步」，不需要同時看到六條推薦規則。
	column.add_child(_build_tutorial_card())
	column.add_child(_build_next_step_card())
	column.add_child(_build_level_card())
	column.add_child(_build_badge_row())
	_break_card = _build_breakthrough_card()
	column.add_child(_break_card)
	# 舊的「食物欄」卡片已移除（owner 2026-12-29）：餵食入口統一收進
	# 金色食物球開啟的庫存頁，一頁只留一個入口。

	# 史萊姆區固定 700px，加上兩張卡片一定會超過可視高度，
	# 不捲動的話等級卡會直接被導覽列切掉一半。
	enable_scroll()
	_hide_sound_icon()


## 全螢幕主頁：畫面只留史萊姆與一顆食物，其餘入口收進右上角泡泡圈。
## 泡泡圈只是占位（點了會 toast），等之後真的接上各頁時再換成 goto()。
func _build_fullscreen_body() -> void:
	var column := content()
	column.add_theme_constant_override("separation", 0)

	# 全螢幕容器：蓋滿整個頁面，史萊姆用版面比例算大小而不是固定像素，
	# 這樣 720p 手機到 1080p 桌面的相對比例一致。
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	column.add_child(stage)
	_stage = stage

	_slime = SlimeView.new()
	_slime.set_anchors_preset(Control.PRESET_FULL_RECT)
	_slime.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_slime)
	# 中心放在畫面偏下（0.58）：上方留給泡泡圈，下方留給地面。
	_slime.center_ratio = Vector2(0.5, 0.56)
	_slime.base_radius_px = 0.0

	stage.resized.connect(func() -> void:
		if _slime == null:
			return
		# 半徑 = 舞台寬 14%（owner 2026-12-29 定案）：實機約 19.6mm，
		# 剛好比大拇指寬一點。只用寬度，橫豎視窗才不會一大一小。
		_slime.base_radius_px = stage.size.x * 0.14
		_slime.set_field(stage.get_global_rect())
	)
	_sync_field_later(stage)

	# 點擊史萊姆：輕點＝跳一下，連三下＝嚇跑。
	var btn := Button.new()
	btn.flat = true
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(_on_stage_pressed)
	stage.add_child(btn)

	_build_backdrop(stage)
	_build_food_marker(stage)
	# 左上角三條浮空資訊：透明背景 + 深色描邊字，直接浮在舞臺上。
	_hud = HomeHUDScript.new() as Control
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_hud)
	# 右側泡泡圈已移除：那 6 個系統本來就在底部導覽上，重複只是擋住角落鍵。
	# 改成左側一列「本頁被收起來的區塊」入口。
	_build_left_bubbles(stage)
	_build_section_drawer(stage)
	_build_tune_button(stage)
	_load_tune_prefs()


## 中央的一顆食物（占位美術）：目前用程序畫的金色圓，
## 換成正式素材時只要把 _draw 那段換成 texture 即可。
func _build_food_marker(stage: Control) -> void:
	var marker: Control = load("res://scripts/ui/modules/home/food_marker.gd").new()
	marker.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	marker.mouse_filter = Control.MOUSE_FILTER_STOP
	marker.custom_minimum_size = Vector2(220, 220)
	# 離底部 18%：與示意圖（大圓在下方中央）一致。
	marker.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	# 縮小後（半徑 48）用 128 見方的熱區就夠，避免一大塊透明區吃掉舞台點擊。
	marker.custom_minimum_size = Vector2(128, 128)
	marker.offset_bottom = -96
	marker.offset_top = -96 - 128
	marker.offset_left = -64
	marker.offset_right = 64
	marker.gui_input.connect(_on_food_marker_input)
	stage.add_child(marker)
	_food_marker = marker


func _on_food_marker_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_toggle_food_picker()


## 左側泡泡列：把「本頁被收起來的區塊」做成圓形入口。
## 點泡泡 = 從左側滑出抽屜並跳到那個區塊；再點一次收起來。
func _build_left_bubbles(stage: Control) -> void:
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	col.offset_left = 10
	col.offset_top = -170
	col.add_theme_constant_override("separation", 10)
	# 容器本身設 IGNORE：只有裡面那幾顆按鈕吃事件，
	# 否則整條隱形欄位會蓋住左半邊，點旁邊關不掉抽屜。
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(col)
	_bubble_col = col

	# 「食物欄」已移除：與中央黃色球球的食物庫存重複（owner 2026-12-25）。
	var entries := [
		["⭐", "等級"],
		["⚡", "突破"],
		["📖", "教學"],
		["🧭", "指引"],
		["🏅", "徽章"],
	]
	for i in range(entries.size()):
		var e: Array = entries[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(62, 62)
		b.flat = true
		b.text = "%s\n%s" % [str(e[0]), str(e[1])]
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var idx := i
		b.pressed.connect(func() -> void: _open_section(idx))
		col.add_child(b)


## ===== 手感調整（owner 2026-12-29）：右側一顆鈕開一張面板，三條滑桿 =====
## 丟出速度／牆壁反彈／體型都直接改 SlimeView 的倍率，存到 ui_prefs.cfg，
## 不進 GameManager 存檔（SAVE_VERSION 不用升版）。
const TUNE_SPEED_DEF: float = 2.0
const TUNE_BOUNCE_DEF: float = 2.0
const TUNE_SIZE_DEF: float = 0.55


func _build_tune_button(stage: Control) -> void:
	var b := Button.new()
	b.text = "⚙ 手感"
	b.custom_minimum_size = Vector2(120, 74)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	b.offset_left = -132
	b.offset_right = -12
	b.offset_top = -37
	b.offset_bottom = 37
	b.pressed.connect(_toggle_tune_panel)
	stage.add_child(b)
	_tune_btn = b


func _toggle_tune_panel() -> void:
	if _tune_panel != null and is_instance_valid(_tune_panel):
		_save_tune_prefs()
		_tune_panel.queue_free()
		_tune_panel = null
		_refresh_backdrop()
		return
	if _slime == null:
		return

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel(Color(0.06, 0.09, 0.14, 0.98), 18))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(660, 430)
	panel.offset_left = -330
	panel.offset_right = 330
	panel.offset_top = -215
	panel.offset_bottom = 215
	_stage.add_child(panel)
	_tune_panel = panel
	_refresh_backdrop()

	# StyleBoxFlat 的 content margin 是 0，內距改由 MarginContainer 給。
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)

	box.add_child(UIStyle.label("手感調整", 30, UIStyle.GOLD))
	_add_tune_row(box, "丟出速度", 0.5, 3.0, _slime.throw_speed_mult,
		func(v: float) -> void: _slime.throw_speed_mult = v)
	_add_tune_row(box, "牆壁反彈", 0.5, 3.0, _slime.bounce_mult,
		func(v: float) -> void: _slime.bounce_mult = v)
	_add_tune_row(box, "史萊姆體型", 0.3, 1.2, _slime.body_size_mult,
		func(v: float) -> void: _slime.body_size_mult = v)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	box.add_child(foot)
	var reset := UIStyle.button("回復預設", UIStyle.TEXT_MUTED, UIStyle.TEXT_LIGHT, 22)
	reset.custom_minimum_size = Vector2(0, 62)
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(func() -> void:
		_slime.throw_speed_mult = TUNE_SPEED_DEF
		_slime.bounce_mult = TUNE_BOUNCE_DEF
		_slime.body_size_mult = TUNE_SIZE_DEF
		_save_tune_prefs()
		_toggle_tune_panel()
		_toggle_tune_panel())
	foot.add_child(reset)
	var close := UIStyle.button("關閉", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
	close.custom_minimum_size = Vector2(0, 62)
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(_toggle_tune_panel)
	foot.add_child(close)


func _add_tune_row(box: VBoxContainer, title: String, lo: float, hi: float,
		value: float, apply: Callable) -> void:
	var head := HBoxContainer.new()
	box.add_child(head)
	var lab := UIStyle.label(title, 24, UIStyle.TEXT_LIGHT)
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(lab)
	var val := UIStyle.label("%.2f×" % value, 24, UIStyle.MINT)
	head.add_child(val)

	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = 0.05
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 56)
	box.add_child(slider)
	slider.value_changed.connect(func(v: float) -> void:
		val.text = "%.2f×" % v
		apply.call(v))


func _load_tune_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(UI_PREFS_PATH) != OK or _slime == null:
		return
	_slime.throw_speed_mult = float(cfg.get_value("tune", "throw_speed", TUNE_SPEED_DEF))
	_slime.bounce_mult = float(cfg.get_value("tune", "bounce", TUNE_BOUNCE_DEF))
	_slime.body_size_mult = float(cfg.get_value("tune", "body_size", TUNE_SIZE_DEF))


func _save_tune_prefs() -> void:
	if _slime == null:
		return
	var cfg := ConfigFile.new()
	cfg.load(UI_PREFS_PATH)
	cfg.set_value("tune", "throw_speed", _slime.throw_speed_mult)
	cfg.set_value("tune", "bounce", _slime.bounce_mult)
	cfg.set_value("tune", "body_size", _slime.body_size_mult)
	cfg.save(UI_PREFS_PATH)


## 抽屜：這些區塊本來就是頁面內容，只是全螢幕模式下收起來。
## 不重寫內容 —— 直接把原本的 _build_* 產物塞進來，_refresh() 才會照常更新。
## 點「當前視窗以外」一律關閉（抽屜與食物庫存都適用）。
## 用一片幾乎透明的全螢幕按鈕當遮罩，比逐層判斷誰吃掉事件可靠：
## 只要有東西開著，遮罩就墊在它下面、蓋住整個舞台，點哪都收。
func _build_backdrop(stage: Control) -> void:
	var bd := Button.new()
	bd.flat = true
	bd.focus_mode = Control.FOCUS_NONE
	bd.set_anchors_preset(Control.PRESET_FULL_RECT)
	bd.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	bd.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	bd.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	bd.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	bd.visible = false
	bd.pressed.connect(_close_overlays)
	stage.add_child(bd)
	_backdrop = bd


func _close_overlays() -> void:
	_set_drawer_open(false)
	_close_food_picker()
	if _tune_panel != null and is_instance_valid(_tune_panel):
		_save_tune_prefs()
		_tune_panel.queue_free()
		_tune_panel = null
	_refresh_backdrop()


func _set_drawer_open(on: bool) -> void:
	if _drawer == null:
		return
	_drawer.visible = on
	_refresh_backdrop()


func _refresh_backdrop() -> void:
	if _backdrop == null or not is_instance_valid(_backdrop):
		return
	var drawer_open := _drawer != null and is_instance_valid(_drawer) and _drawer.visible
	var picker_open := _food_picker != null and is_instance_valid(_food_picker)
	var tune_open := _tune_panel != null and is_instance_valid(_tune_panel)
	var open := drawer_open or picker_open or tune_open
	_backdrop.visible = open
	# 抽屜寬 430，泡泡在 x=10 會被完全蓋住 —— 點不到就等於「關不掉」。
	# 打開時把泡泡列推到抽屜右緣外。
	if _bubble_col != null and is_instance_valid(_bubble_col):
		_bubble_col.offset_left = 442.0 if drawer_open else 10.0
	if open:
		# 遮罩要壓在兩個面板下面，但蓋住舞台與泡泡列。
		_backdrop.move_to_front()
		if drawer_open:
			_drawer.move_to_front()
		if picker_open:
			_food_picker.move_to_front()
		if tune_open:
			_tune_panel.move_to_front()


func _build_section_drawer(stage: Control) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel(Color(0.06, 0.09, 0.14, 0.97), 18))
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.anchor_right = 0.0
	panel.offset_left = 0
	panel.offset_right = 430
	panel.offset_top = 0
	panel.offset_bottom = 0
	panel.visible = false
	stage.add_child(panel)
	_drawer = panel

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	_drawer_scroll = scroll

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", UIStyle.GAP)
	scroll.add_child(box)

	# 依序建立（順序 = 泡泡順序），每一段都記下來以支援「跳到該段」。
	_sections.clear()
	_guide_banner = _build_guide_banner()
	_add_section(box, _guide_banner)        # 指引 = index 4
	_badge_row = _build_badge_row()
	_add_section(box, _badge_row)           # 徽章 = index 5
	_next_card = _build_next_step_card()
	_add_section(box, _next_card)           # 教學/下一步
	_tut_card = _build_tutorial_card()
	_add_section(box, _tut_card)
	_level_card = _build_level_card()
	_add_section(box, _level_card)          # 等級
	_break_card = _build_breakthrough_card()
	_add_section(box, _break_card)          # 突破
	# 食物欄不放進來：中央黃色球球就是食物入口，兩份是重複的。

	# 底部固定一顆「重播本頁操作教學」：owner 定案新手可自由中斷，
	# 所以複習入口要在看得到的地方，不能只藏在左上 ↻（很多人不會發現）。
	var replay := UIStyle.button("▶ 重播本頁操作教學", UIStyle.MINT, UIStyle.TEXT_DARK, 24)
	replay.custom_minimum_size = Vector2(0, 76)
	replay.pressed.connect(func() -> void: _replay_page_tutorial())
	box.add_child(replay)


## 叫出「目前這一頁」的操作教學。實際掛載交給 UIRoot，頁面不管節點結構。
func _replay_page_tutorial() -> void:
	var root := get_tree().get_first_node_in_group("ui_root")
	if root == null:
		root = get_tree().root.get_node_or_null("UIRoot")
	if root != null and root.has_method("replay_tutorial"):
		root.call("replay_tutorial", "home")
		_set_drawer_open(false)
		return
	toast("找不到教學入口", 1.8)


func _add_section(box: VBoxContainer, node: Control) -> void:
	if node == null:
		return
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(node)
	_sections.append(node)


## 泡泡點擊：開抽屜並捲到對應區塊。索引對照 entries。
func _open_section(idx: int) -> void:
	if _drawer == null:
		return
	if _drawer.visible and _drawer_idx == idx:
		_set_drawer_open(false)
		return
	_drawer_idx = idx
	_set_drawer_open(true)
	# entries → _sections 的實際索引（指引/徽章/教學...建構順序與泡泡不同）
	# sections 實際順序：0 指引、1 徽章、2 下一步、3 教學、4 等級、5 突破
	var map := [4, 5, 3, 0, 1]
	var si: int = int(map[clampi(idx, 0, map.size() - 1)])
	if si < 0 or si >= _sections.size():
		return
	await get_tree().process_frame
	if _drawer_scroll != null:
		var target: Control = _sections[si]
		_drawer_scroll.scroll_vertical = int(target.position.y)


## 右下角黃色球球 = 食物庫存。列出目前有的料理，點一道就丟一顆進場。
func _toggle_food_picker() -> void:
	if _food_picker != null and is_instance_valid(_food_picker):
		_close_food_picker()
		return
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		toast("料理系統還沒載入", 2.0)
		return
	var stock: Dictionary = cooking.call("get_dish_stock") as Dictionary

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel(Color(0.06, 0.09, 0.14, 0.98), 18))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(560, 0)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -240
	panel.offset_bottom = 240
	_stage.add_child(panel)
	_food_picker = panel

	_refresh_backdrop()

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	var title := UIStyle.label("食物庫存", 28, UIStyle.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	# 一鍵餵食固定在 header（scroll 外面），玩家上下滑食物清單時不會被推走。
	var all_btn := UIStyle.button("一鍵餵食", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
	all_btn.custom_minimum_size = Vector2(150, 56)
	all_btn.pressed.connect(_on_feed_all)
	head.add_child(all_btn)
	var close := UIStyle.button("關閉", UIStyle.TEXT_MUTED, UIStyle.TEXT_LIGHT, 20)
	close.pressed.connect(_close_food_picker)
	head.add_child(close)

	if stock.is_empty():
		box.add_child(UIStyle.label("目前沒有做好的料理，先去廚房煮。", 22, UIStyle.TEXT_MUTED))
		# owner 2026-12-29：庫存空的時候整頁完全沒有餵食入口，
		# 連帶看不到觸手／捕食動作，沒辦法驗證動畫。
		# 這裡補一顆「測試食物」：不扣庫存、不結算，只把食物丟到場上演一次捕食。
		var test_btn := UIStyle.button("丟一顆測試食物", UIStyle.MINT, UIStyle.TEXT_DARK, 22)
		test_btn.custom_minimum_size = Vector2(0, 60)
		test_btn.pressed.connect(func() -> void:
			_close_food_picker()
			_drop_food_on_field(Color("#ff8a7a"))
		)
		box.add_child(test_btn)
		return

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 360)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	for recipe_id: Variant in stock.keys():
		var rid := str(recipe_id)
		var count := int(stock[recipe_id])
		var recipe: Dictionary = cooking.call("get_recipe", rid) as Dictionary
		var nm := str(recipe.get("name", rid))
		var col := Color(str(recipe.get("color", "#ffd166")))
		var is_dark := bool(recipe.get("is_dark", false))
		var row := Button.new()
		row.custom_minimum_size = Vector2(0, 62)
		row.text = ("☠ %s   x%d" % [nm, count]) if is_dark else ("%s   x%d" % [nm, count])
		row.add_theme_font_size_override("font_size", 22)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# 暗黑料理混在一般食物裡（owner 2026-12-29）：靠紫黑底 ＋ ☠ 標記辨識，
		# 吃掉會演噁心，所以不能長得跟一般料理一樣。
		if is_dark:
			row.add_theme_stylebox_override("normal", UIStyle.panel(Color("#221026"), 12, Color("#8b5cf6"), 2))
			row.add_theme_stylebox_override("hover", UIStyle.panel(Color("#2e1636"), 12, Color("#a78bfa"), 2))
			row.add_theme_stylebox_override("pressed", UIStyle.panel(Color("#3a1c44"), 12, Color("#c084fc"), 2))
		else:
			row.add_theme_stylebox_override("normal", UIStyle.panel(col.darkened(0.55), 12))
			row.add_theme_stylebox_override("hover", UIStyle.panel(col.darkened(0.35), 12))
			row.add_theme_stylebox_override("pressed", UIStyle.panel(col.darkened(0.25), 12))
		row.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var c := col
		var dark := is_dark
		row.pressed.connect(func() -> void: _drop_dish_to_field(rid, c, dark))
		list.add_child(row)


func _close_food_picker() -> void:
	if _food_picker != null and is_instance_valid(_food_picker):
		_food_picker.queue_free()
	_food_picker = null
	_refresh_backdrop()


## 從庫存丟一顆到場上：真正扣庫存與結算屬性都走 CookingSystem，
## 這裡只負責把「食物出現在畫面」演出來。演出順序（先扣再飛）是刻意的，
## 避免玩家連點兩下時庫存被扣成負數。
## is_dark：暗黑料理吃到會演噁心（owner 2026-12-29），一般料理不會。
func _drop_dish_to_field(recipe_id: String, color: Color, is_dark: bool = false) -> void:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return
	var report: Dictionary = cooking.call("feed_slime", recipe_id, 1) as Dictionary
	if not bool(report.get("ok", false)):
		toast(str(report.get("reason", "這道不能餵")), 2.0)
		return
	_close_food_picker()
	if _slime == null:
		return
	var c := _slime.body_center_global() - _slime.global_position
	var ang := randf() * TAU
	var dist := _slime.body_radius_now() * randf_range(1.6, 2.8)
	var p := c + Vector2(cos(ang), sin(ang) * 0.6) * dist
	_slime.drop_food(p, color, 1, "", "dark" if is_dark else "")
	toast("丟了一顆 %s" % _dish_name(recipe_id), 1.6)


func _dish_name(recipe_id: String) -> String:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return recipe_id
	var recipe: Dictionary = cooking.call("get_recipe", recipe_id) as Dictionary
	return str(recipe.get("name", recipe_id))


## 右上角泡泡圈：5 個主要入口的占位按鈕。
## 用 CircleButton 風格（圓形 + 圖示 + 文字），之後接頁面時只改 on_press。
func _build_bubble_ring(stage: Control) -> void:
	var ring := VBoxContainer.new()
	ring.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	ring.add_theme_constant_override("separation", 12)
	ring.offset_right = -18
	ring.offset_top = 18
	stage.add_child(ring)

	var entries := [
		["🍽", "廚房", "cook"],
		["🎣", "捕魚", "fish"],
		["⛏", "探勘", "mine"],
		["⚔", "戰鬥", "battle"],
		["🏠", "地盤", "territory"],
		["📈", "能力", "stats"],
	]
	for e: Array in entries:
		var b := Button.new()
		b.custom_minimum_size = Vector2(64, 64)
		b.flat = true
		b.text = "%s\n%s" % [str(e[0]), str(e[1])]
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var key := str(e[2])
		b.pressed.connect(func() -> void: toast("%s　（施工中）" % str(e[1])))
		ring.add_child(b)


## 目前還沒有真正的食物資料來源，先從固定的幾個顏色裡挑，
## 等接上 CookingSystem 的料理色時，把這支換掉即可（其餘不動）。
func _random_food_color() -> Color:
	var palette := ["#ff8a7a", "#ffd166", "#a8e6cf", "#8fd8e8", "#c9a0ff", "#ffb86b"]
	return Color(str(palette[randi() % palette.size()]))


## 收起／還原 UIRoot 的固定外框（導覽列、角落鍵、左側圖示列）。
func _set_chrome_visible(on: bool) -> void:
	var root := get_tree().get_first_node_in_group("ui_root")
	if root != null and root.has_method("set_chrome_visible"):
		root.call("set_chrome_visible", on)


## 全螢幕模式：點空白處＝丟一顆食物到那個位置，點到史萊姆＝跳一下／嚇跑。
## 不這樣做的話，餵食面板被收起來後就完全沒辦法丟食物了。
func _on_stage_pressed() -> void:
	# 物資提示框開著時，點畫面任何地方都先關它（owner 規格：空白處提前關閉）。
	if _hud != null and bool(_hud.call("has_open_tip")):
		_hud.call("close_tip")
		return
	if _slime == null:
		return
	var mouse: Vector2 = _slime.get_global_mouse_position()
	if FULLSCREEN_HOME:
		# 用 SlimeView 自己算的中心/半徑（含舞台中心線與深度縮放），
		# 不然 0.56 與 0.42 兩條公式會差一整顆頭。
		var body_c: Vector2 = _slime.body_center_global()
		var body_r: float = _slime.body_radius_now()
		# owner 2026-12-29：點空處「不要有反應」，只有點在身體附近才算逗她。
		# 判定半徑略大於身體（1.3R），太遠就當作沒點到。
		if mouse.distance_to(body_c) > body_r * 1.30:
			return
	var now := Time.get_ticks_msec()
	if now - _poke_ms < 700:
		_poke_hits += 1
	else:
		_poke_hits = 1
	_poke_ms = now
	if _poke_hits >= 3:
		_poke_hits = 0
		_slime.flee(_slime.get_global_mouse_position())
		return
	_slime.play_bounce(1.0)
	# 全螢幕模式下鎖住的入口改用 toast 提示，不要變成「按了沒反應」。
	if FULLSCREEN_HOME:
		toast("肚子餓了嗎？先用右上角丟一顆食物", 1.8)


## 主頁不需要左上角的音符（音效）小圖示：那顆是 UIRoot 的固定圖示列，
## 音效仍可在設定／外觀頁調整，這裡只把圖示藏起來讓介面精簡。
func _hide_sound_icon() -> void:
	var root := get_tree().get_first_node_in_group("ui_root")
	if root == null:
		return
	_hide_sound_icon_in(root)


func _hide_sound_icon_in(node: Node) -> void:
	for child in node.get_children():
		if child is Button:
			var text := (child as Button).text
			if text.contains("♪") or text.contains("🎵") or text.contains("🔊") or text.contains("🔇"):
				(child as Button).visible = false
		_hide_sound_icon_in(child)


## 迷你史萊姆指路：對準「現在該按的那一顆」。
## 教學還在跑就指教學卡的「前往」；教學完成後改指主線条的「前往／領取獎勵」。
## 目標按鈕被卡片隱藏或整頁不可見時，指路自動收起（不會指著空氣）。
func _refresh_pointer() -> void:
	if _pointer == null or not is_instance_valid(_pointer):
		return
	var target: Control = null
	var text := "點這裡！"
	if _tutorial_card != null and _tutorial_card.visible \
			and _tutorial_card.has_method("action_button"):
		target = _tutorial_card.call("action_button") as Control
		text = "先做這一步！"
	if target == null and _guide_banner != null and _guide_banner.visible \
			and _guide_banner.has_method("action_button"):
		target = _guide_banner.call("action_button") as Control
		var guide := get_node_or_null("/root/GuideSystem")
		if guide != null and guide.has_method("current_progress"):
			var progress: Dictionary = guide.call("current_progress") as Dictionary
			if int(progress.get("have", 0)) >= int(progress.get("need", 1)):
				text = "可以領獎了！"
			else:
				text = "去這裡完成目標！"
	if target == null or not target.is_visible_in_tree():
		_pointer.call("set_target", null)
		return
	_pointer.call("set_target", target, text)


func _ensure_pointer() -> void:
	if _pointer != null and is_instance_valid(_pointer):
		return
	var root := get_tree().get_first_node_in_group("ui_root")
	if root == null:
		return
	_pointer = SlimePointerGuideScript.new()
	root.add_child(_pointer)
	_refresh_pointer()


func _build_guide_banner() -> Control:
	var banner: Control = load("res://scripts/ui/modules/home/guide_banner.gd").new()
	banner.connect("action_pressed", _on_guide_action)
	var guide := get_node_or_null("/root/GuideSystem")
	if guide != null and guide.has_signal("guide_changed"):
		guide.connect("guide_changed", _refresh_pointer)
	return banner


## 點主線任務條 → 切到該步驟的目標分頁（fishing/farm/cooking/home/battle/mining）。
func _on_guide_action(step: Dictionary) -> void:
	var guide := get_node_or_null("/root/GuideSystem")
	if guide == null or not guide.has_method("target_page_id_of"):
		return
	var page_id := str(guide.call("target_page_id_of", step))
	if not page_id.is_empty():
		goto(page_id)


## 主頁不再放戰鬥入口卡（owner 2026-12-07）：首頁中央只留史萊姆，
## 下方直接接節點與推薦卡，戰鬥入口統一在冒險頁。


## 徽章展示槽：放在等級卡下面，點一下開成就清單。
## 沒有成就系統（單頁測試）時整列隱藏，不留空位。
func _build_badge_row() -> Control:
	var holder := VBoxContainer.new()
	holder.add_theme_constant_override("separation", 6)

	var ach := get_node_or_null("/root/AchievementSystem")
	if ach == null:
		holder.visible = false
		return holder

	var label := UIStyle.label("徽章展示", 22, UIStyle.TEXT_MUTED)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	holder.add_child(label)

	var shelf: Control = load("res://scripts/ui/shared/BadgeShelf.gd").new()
	shelf.connect("pressed", _on_badge_shelf_pressed)
	holder.add_child(shelf)
	return holder


func _on_badge_shelf_pressed() -> void:
	var modal: Control = (load("res://scripts/ui/modals/AchievementsModal.gd") as GDScript).new()
	if not UIBridge.open_modal(self, modal):
		modal.queue_free()
		UIBridge.toast(self, "找不到彈窗外殼")


## 中央：史萊姆 + 名字 + 排名
func _build_slime_area() -> Control:
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, 460)

	_slime = SlimeView.new()
	_slime.set_anchors_preset(Control.PRESET_CENTER)
	_slime.custom_minimum_size = Vector2(420, 420)
	_slime.position = Vector2(-210, -210)
	holder.add_child(_slime)
	# 軟牆：用史萊姆所在區塊的大小當活動範圍（真實位移，owner 定案）。
	# 這裡給的是 global 座標，SlimeView 內部會自己換算。
	# 注意：holder 這時還沒進場景樹，get_global_rect() 會是 (0,0,0,0)，
	# 直接 set 會把活動範圍鎖成一個點（史萊姆就動不了），所以延後一帧再設。
	holder.resized.connect(func() -> void:
		if _slime != null:
			_slime.set_field(holder.get_global_rect())
	)
	_sync_field_later(holder)

	# 點擊史萊姆 → 跳一下（回饋感）
	var btn := Button.new()
	btn.flat = true
	# 這顆按鈕蓋滿整個史萊姆區，一旦被點到就會拿到焦點，
	# 預設 focus 樣式會在整個區塊外圍畫一圈白框——看起來像版面壞掉。
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(func() -> void:
		if _slime != null:
			# 連點三下 = 把牠嚇到（owner 定案：亂跑不可被打斷）。
			var now := Time.get_ticks_msec()
			if now - _poke_ms < 700:
				_poke_hits += 1
			else:
				_poke_hits = 1
			_poke_ms = now
			if _poke_hits >= 3:
				_poke_hits = 0
				_slime.flee(_slime.get_global_mouse_position())
			else:
				_slime.play_bounce(1.0)
	)
	holder.add_child(btn)

	# 右下角兩顆功能鍵：圖鑑、徽章／外觀。
	# 放在史萊姆區而不是底部導覽，因為這兩件事都是「看/換自己的收藏」，
	# 跟玩法入口（戰鬥、探勘…）不是同一類。
	var tools := HBoxContainer.new()
	tools.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tools.offset_left = -716
	tools.offset_right = -16
	tools.offset_top = -96
	tools.offset_bottom = -16
	tools.add_theme_constant_override("separation", 10)

	var codex_btn := UIStyle.button("圖鑑", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	codex_btn.custom_minimum_size = Vector2(130, 72)
	codex_btn.pressed.connect(func() -> void: _open_codex())
	tools.add_child(codex_btn)
	_codex_btn = codex_btn

	var badge_btn := UIStyle.button("徽章", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	badge_btn.custom_minimum_size = Vector2(200, 72)
	badge_btn.pressed.connect(func() -> void: _open_badge_shelf())
	tools.add_child(badge_btn)

	# 史萊姆樂園：獨立 JS 互動頁（2.5D 甩投 + 餵食 + 11 色）。
	var park_btn := UIStyle.button("樂園", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	park_btn.custom_minimum_size = Vector2(130, 72)
	park_btn.pressed.connect(func() -> void: _open_slime_park())
	tools.add_child(park_btn)

	# 賽季榜入口：放在收藏鍵旁邊，跟「看自己的進度」是同一類。
	var season_btn := UIStyle.button("賽季榜", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	season_btn.custom_minimum_size = Vector2(130, 72)
	season_btn.pressed.connect(func() -> void: _open_season_rank())
	tools.add_child(season_btn)

	_badge_dot = PanelContainer.new()
	_badge_dot.custom_minimum_size = Vector2(16, 16)
	_badge_dot.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.CORAL, 8))
	_badge_dot.position = Vector2(-8, 8)
	_badge_dot.visible = false
	badge_btn.add_child(_badge_dot)

	holder.add_child(tools)

	return holder


## 史萊姆樂園：打開獨立 JS 互動頁（deploy/slime_play/index.html）。
## Web 版用 JavaScriptBridge 開新分頁；桌面版用 OS.shell_open 開資料夾內的檔案。
func _open_slime_park() -> void:
	if OS.has_feature("web"):
		if not Engine.has_singleton("JavaScriptBridge"):
			toast("此版本不支援開新分頁")
			return
		var js := Engine.get_singleton("JavaScriptBridge")
		# 相對於目前頁面（index.html 同層的 slime_play/）。
		js.eval("window.open('slime_play/index.html','_blank')", true)
		return
	var abs_path := ProjectSettings.globalize_path("res://web/slime_play/index.html")
	if not FileAccess.file_exists(abs_path):
		toast("找不到樂園頁面")
		return
	OS.shell_open(abs_path)


## 主頁的圖鑑入口：直接切到圖鑑分頁（Hub 內建 tab 切換）。
## 教學還沒解鎖圖鑑時只提示，不切頁（Hub 本身也會擋，這裡先講比較清楚）。
func _open_codex() -> void:
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_method("is_tab_unlocked"):
		if not bool(tutorial.call("is_tab_unlocked", "home", "codex")):
			toast(str(tutorial.call("lock_reason", "home")))
			return
	var hub := get_parent()
	while hub != null and not hub.has_method("show_tab"):
		hub = hub.get_parent()
	if hub != null and hub.has_method("show_tab"):
		hub.call("show_tab", "codex")
		return
	goto("codex")


## 徽章／外觀：開徽章佩戴 + 頭飾切換。
func _open_badge_shelf() -> void:
	var modal: Control = load("res://scripts/ui/modals/BadgeShelfModal.gd").new()
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell != null and shell.has_method("show_modal"):
		shell.call("show_modal", modal)
	else:
		modal.queue_free()


## 賽季榜：剩餘天數、前 50 名、個人名次與結算獎勵預覽。
func _open_season_rank() -> void:
	var modal: Control = (load("res://scripts/ui/modals/SeasonRankModal.gd") as GDScript).new()
	if not UIBridge.open_modal(self, modal):
		modal.queue_free()
		UIBridge.toast(self, "找不到彈窗外殼")


## 等級卡：Lv.N + 經驗條。經驗只由戰鬥給，所以在這裡寫清楚「去打戰鬥」。
func _build_level_card() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	box.add_child(head)
	_level_label = UIStyle.label("Lv.1", 40, UIStyle.GOLD)
	head.add_child(_level_label)

	# 職業徽章：等級旁的一個小色塊（頭盔/尖帽/護目鏡的預留位）。
	# 用文字＋職業色而不是貼圖：素材還沒到，先用可辨識的標記，
	# 換成圖檔時只要把這個 PanelContainer 的內容改成 TextureRect。
	_job_badge = PanelContainer.new()
	_job_badge.mouse_filter = Control.MOUSE_FILTER_STOP
	_job_badge.gui_input.connect(_on_job_badge_input)
	_job_badge.visible = false
	head.add_child(_job_badge)

	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	_exp_label = UIStyle.label("0 / 0", 26, UIStyle.TEXT_MUTED)
	head.add_child(_exp_label)

	_exp_bar = ProgressBar.new()
	_exp_bar.custom_minimum_size = Vector2(0, 26)
	_exp_bar.show_percentage = false
	_exp_bar.max_value = 1.0
	_exp_bar.value = 0.0
	_exp_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 13))
	_exp_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.GOLD, 13))
	box.add_child(_exp_bar)

	# 體型成長：餵料理會長大，這裡顯示倍率與體重。
	var body_row := HBoxContainer.new()
	body_row.add_theme_constant_override("separation", 10)
	box.add_child(body_row)
	body_row.add_child(UIStyle.label("體型", 24, UIStyle.TEXT_MUTED))
	_body_label = UIStyle.label("—", 24, UIStyle.MINT)
	_body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_row.add_child(_body_label)

	_body_bar = ProgressBar.new()
	_body_bar.custom_minimum_size = Vector2(0, 18)
	_body_bar.show_percentage = false
	_body_bar.max_value = 1.0
	_body_bar.value = 0.0
	_body_bar.add_theme_stylebox_override("background", UIStyle.panel(UIStyle.BG_DEEP, 9))
	_body_bar.add_theme_stylebox_override("fill", UIStyle.panel(UIStyle.MINT_DARK, 9))
	box.add_child(_body_bar)

	return card


## 節點卡：Lv.3 起顯示下一個節點（每 5 級小節點／每 10 級大突破）的清單與持有量。
func _build_breakthrough_card() -> PanelContainer:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 22)
	# PanelContainer 只能有一個子節點，所以先建 VBox 再往裡面塞。
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	card.add_child(outer)

	_break_title = UIStyle.label("", 30, UIStyle.GOLD)
	_break_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_break_title)

	_break_box = VBoxContainer.new()
	_break_box.add_theme_constant_override("separation", 8)
	outer.add_child(_break_box)

	_break_btn = UIStyle.button("突破", UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	_break_btn.custom_minimum_size = Vector2(0, 84)
	_break_btn.pressed.connect(_on_breakthrough_pressed)
	outer.add_child(_break_btn)
	return card


## 新手引導卡（教學完成後自動隱藏）。
func _build_tutorial_card() -> Control:
	var card: Control = load("res://scripts/ui/shared/TutorialCard.gd").new()
	card.connect("action_pressed", _on_tutorial_action)
	_tutorial_card = card
	return card


func _on_tutorial_action(step: Dictionary) -> void:
	var page := str(step.get("page", "stage"))
	var tab := str(step.get("tab", ""))
	goto(page)
	if tab.is_empty():
		return
	# 圖鑑掛在「史萊姆」頁的分頁：要再往內切一層。
	var root := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if root == null:
		return
	var pages: Dictionary = root.get("pages")
	if not pages.has(page):
		return
	var hub: Control = pages[page]
	if hub.has_method("show_tab"):
		hub.call("show_tab", tab)


## 下一步推薦卡（含離線領取）。
func _build_next_step_card() -> Control:
	var card: Control = load("res://scripts/ui/shared/NextStepCard.gd").new()
	card.connect("action_pressed", _on_next_step)
	_next_card = card
	return card


func _on_next_step(kind: String) -> void:
	match kind:
		"offline":
			_claim_offline_now()
		"cook_collect", "cook_start":
			goto("cook")
		"battle":
			goto("stage")
		"mine":
			goto("mine")
		_:
			goto("stage")


## 直接領取離線收益（不開彈窗）：這顆鍵的意義就是「一鍵收下」。
func _claim_offline_now() -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not gm.has_method("has_pending_offline_report"):
		return
	if not bool(gm.call("has_pending_offline_report")):
		toast("沒有待領的離線收益")
		return
	# take 會清掉報告；先取出來才知道要給什麼，再用同一份去領。
	var report: Dictionary = gm.call("take_offline_report") as Dictionary
	if report.is_empty():
		toast("沒有待領的離線收益")
		return
	var total: Dictionary = report.get("total", {}) as Dictionary
	var granted: Dictionary = {}
	for key: Variant in total.keys():
		var amount := int(total[key])
		if amount <= 0:
			continue
		gm.call("add_resource", str(key), amount)
		granted[str(key)] = amount
	if granted.is_empty():
		toast("這次沒有可領的資源")
		return
	gm.call("save_game")
	var parts: Array[String] = []
	for key: Variant in granted.keys():
		parts.append("%s +%d" % [resource_name(str(key)), int(granted[key])])
	toast("已領取：%s" % "　".join(parts))
	_flash_gains(granted)
	_refresh()


## 領取後把數值提示打出來：固定位置膠囊（連續領取會合併數字）。
func _flash_gains(granted: Dictionary) -> void:
	var lines: Array[String] = []
	for key: Variant in granted.keys():
		lines.append("%s +%d" % [resource_name(str(key)), int(granted[key])])
	if lines.is_empty():
		return
	UIBridge.reward(self, "　".join(lines), UIStyle.ACTION_ON)


## 身上料理存在這裡，餵食才真的生效。
## 放在突破卡下面而不是最上面：玩家進首頁第一眼要看的是史萊姆長大了沒，
## 食物欄是「下一步該做什麼」的補充。
func _build_feed_section() -> Control:
	var card := UIStyle.card_container(UIStyle.BG_PANEL_HI, 18)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := UIStyle.label("食物欄", 28, UIStyle.TEXT_LIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)

	_feed_fx_box = CheckBox.new()
	_feed_fx_box.text = "演出"
	_show_feed_fx = _load_feed_fx_pref()
	_feed_fx_box.button_pressed = _show_feed_fx
	_feed_fx_box.add_theme_font_size_override("font_size", 22)
	_feed_fx_box.toggled.connect(func(on: bool) -> void:
		_show_feed_fx = on
		_save_feed_fx_pref(on)
		if not on:
			_feed_queue.clear()
			_feed_busy = false
	)
	head.add_child(_feed_fx_box)

	var all_btn := UIStyle.button("一鍵餵食", UIStyle.MINT, UIStyle.TEXT_DARK, 24)
	all_btn.custom_minimum_size = Vector2(180, 72)
	all_btn.pressed.connect(_on_feed_all)
	head.add_child(all_btn)

	_feed_shelf = load("res://scripts/ui/shared/FeedShelf.gd").new()
	_feed_shelf.set("cooking", get_node_or_null("/root/CookingSystem"))
	_feed_shelf.connect("feed_one", _on_feed_one)
	_feed_shelf.connect("feed_hold", _on_feed_one)
	# 暗黑料理由 FeedShelf 直接呼叫 feed_dark_dish，這裡只接收結果做演出。
	_feed_shelf.connect("dark_fed", _on_dark_fed)
	box.add_child(_feed_shelf)
	return card


func _on_feed_one(recipe_id: String) -> void:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return
	var report: Dictionary = cooking.call("feed_slime", recipe_id, 1) as Dictionary
	_after_feed(report)


## 暗黑料理：紫色→綠色的「試毒」演出，再走一般餵食結算顯示。
func _on_dark_fed(report: Dictionary) -> void:
	if not bool(report.get("ok", false)):
		toast(str(report.get("reason", "沒有暗黑料理")))
		return
	if _slime != null:
		# 記下原本體色（可能來自外觀），演出結束要還原而不是硬設白色。
		_slime_color_before = _slime.body_color
		_slime.set_body_color(Color("#8b5cf6"))
		_slime.play_bounce(1.0)
		var tw := create_tween()
		tw.tween_callback(func() -> void:
			if _slime != null:
				_slime.set_body_color(Color("#4ade80"))
		).set_delay(0.35)
		tw.tween_callback(_restore_slime_color).set_delay(0.9)
	var taunts := [
		"史萊姆：這味道……我好像看到祖先了。",
		"史萊姆：沒事，只是舌頭暫時失去記憶。",
		"史萊姆：好吃！……大概吧。",
		"史萊姆：身體在發光，這算好事嗎？",
	]
	if _slime != null:
		FloatingText.spawn_center_top(
			get_tree().get_first_node_in_group(UIBridge.GROUP),
			taunts[_taunt_index % taunts.size()], Color("#c084fc"))
	_taunt_index += 1
	_after_feed(report)


func _restore_slime_color() -> void:
	if _slime != null and _slime.has_method("set_body_color"):
		_slime.set_body_color(_slime_color_before)


func _on_feed_all() -> void:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return
	var report: Dictionary = cooking.call("feed_all") as Dictionary
	_after_feed(report)


## 把這次餵食換成「幾顆食物」丟進佇列。一次餵 N 份 → N 顆；
## feed_all 的彙總報告沒有逐道料理，就用平均色丟一顆大的特寫。
func _enqueue_feed_fx(report: Dictionary) -> void:
	if not _show_feed_fx or _slime == null:
		return

	var rid := str(report.get("recipe_id", ""))
	var count := int(report.get("count", 1))
	var col := _dish_color(rid)
	# feed_all 沒有單一 recipe_id，改吃它帶回來的代表色。
	var rep_hex := str(report.get("color", ""))
	if not rep_hex.is_empty():
		col = Color(rep_hex)

	if bool(report.get("all", false)) or rid.is_empty():
		# 一鍵餵全部：一堆食物一次吞入的特寫。
		_slime.show_food_burst(col)
		_feed_busy = false
		_feed_queue.clear()
		_play_feed_sfx("gulp")
		return

	# 改成「丟進場上」，由 SlimeView 自己決定用嘴吸／觸手／撲食／爬過去
	# （docs/PLAN_deform_v1.md §3）。不再排隊直接播咀嚼——那是舊行為。
	var n := clampi(count, 1, 8)
	for i in range(n):
		_drop_food_on_field(col)
	_feed_queue.clear()
	_feed_busy = false


## 把食物「丟進場景」（owner 定案：任意位置、玩家挑選先丟再吃）。
## 位置刻意避開身體正中央，否則一丟就被嘴吸走，看不到走位與觸手。
func _drop_food_on_field(col: Color) -> void:
	if _slime == null:
		return
	var rect: Rect2 = _slime.get_global_rect()
	var body_c: Vector2 = _slime.body_center_global()
	var body_r: float = _slime.body_radius_now()
	var pos := body_c
	# 最多試 8 次，找一個離身體至少 0.8 身寬的位置。
	for _i in range(8):
		var ang := randf() * TAU
		var dist := randf_range(body_r * 1.8, body_r * 3.2)
		var cand := body_c + Vector2(cos(ang), sin(ang)) * dist
		cand.x = clampf(cand.x, rect.position.x + 30.0, rect.position.x + rect.size.x - 30.0)
		cand.y = clampf(cand.y, rect.position.y + 30.0, rect.position.y + rect.size.y - 30.0)
		pos = cand
		if cand.distance_to(body_c) >= body_r * 1.6:
			break
	_slime.drop_food(pos - rect.position, col, 1)


func _load_feed_fx_pref() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(UI_PREFS_PATH) != OK:
		return true
	return bool(cfg.get_value("feed", "show_fx", true))


func _save_feed_fx_pref(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(UI_PREFS_PATH)
	cfg.set_value("feed", "show_fx", on)
	cfg.save(UI_PREFS_PATH)


func _dish_color(recipe_id: String) -> Color:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking != null and cooking.has_method("get_recipe"):
		var r: Dictionary = cooking.call("get_recipe", recipe_id) as Dictionary
		var hex := str(r.get("color", ""))
		if not hex.is_empty():
			return Color(hex)
	return Color("#ffb86b")


func _play_feed_sfx(id: String) -> void:
	if _feed_sfx_cd > 0.0:
		return
	_feed_sfx_cd = FEED_SFX_MIN_GAP
	var audio := get_node_or_null("/root/AudioSystem")
	if audio != null and audio.has_method("play"):
		audio.call("play", id)


## 排隊播放：前一顆演完（is_digesting 變 false）才播下一顆。
## UIPage 本身沒有 _process，所以這裡自己宣告不會蓋掉任何既有邏輯。
func _process(delta: float) -> void:
	_tick_feed_fx(delta)


func _tick_feed_fx(delta: float) -> void:
	if _feed_sfx_cd > 0.0:
		_feed_sfx_cd -= delta
	if not _show_feed_fx or _slime == null:
		return
	if _feed_queue.is_empty():
		_feed_busy = false
		return
	if _slime.is_digesting():
		return
	var col: Color = _feed_queue.pop_front()
	_slime.show_food(col)
	_feed_busy = not _feed_queue.is_empty()
	_play_feed_sfx("eat")


## 餵食演出：史萊姆跳一下 + 屬性飄字 + 更新食物欄。
func _after_feed(report: Dictionary) -> void:
	if not bool(report.get("ok", false)):
		toast(str(report.get("reason", "沒有可餵的料理")))
		return
	if _slime != null:
		# 連餵時每份都跳會變成抽動；強度收斂一點，看起來像「咀嚼」。
		_slime.play_bounce(0.6)
		# Q 彈回饋：0.25 秒 1.0 → 1.15 → 1.0（owner 指定的手感）。
		_pop_slime()
	_enqueue_feed_fx(report)
	_float_feed_gain(report)
	_refresh_feed()
	_refresh_breakthrough()
	_refresh_body()


## 餵食的 Q 彈縮放：只動 SlimeView 的 Node2D 縮放，不改版面尺寸，
## 所以卡片高度不會跟著抽動。
func _pop_slime() -> void:
	if _slime == null:
		return
	var holder: Control = _slime.get_parent() as Control
	if holder == null:
		return
	_slime.pivot_offset = _slime.size * 0.5
	var tween := create_tween()
	tween.tween_property(_slime, "scale", Vector2(1.15, 1.15), 0.1) 		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_slime, "scale", Vector2.ONE, 0.15) 		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## 餵食屬性跳字：綠色，畫面中央偏上。
func _float_feed_gain(report: Dictionary) -> void:
	var gain: Dictionary = report.get("gain", {}) as Dictionary
	var parts: Array[String] = []
	for key: Variant in gain.keys():
		var amount := float(gain[key])
		if amount <= 0.0:
			continue
		parts.append("%s +%s" % [
			UIStyle.stat_display_name(str(key)).to_upper() if str(key) == "attack" else UIStyle.stat_display_name(str(key)),
			UIStyle.fmt_stat(str(key), amount),
		])
	if parts.is_empty():
		return
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	FloatingText.spawn_center_top(shell, "　".join(parts), UIStyle.MINT)


func _refresh_feed() -> void:
	if _feed_shelf != null and _feed_shelf.has_method("refresh"):
		_feed_shelf.call("refresh")


# ============================================================================
# 資料綁定
# ============================================================================

func _connect_signals() -> void:
	if _gm == null:
		push_warning("HomePage: 找不到 GameManager")
		return

	if _gm.has_signal("cosmetics_changed"):
		_gm.connect("cosmetics_changed", _on_cosmetics_changed)
	# 廚房收成 → 食物欄要立刻補上新菜，不能等玩家重進頁面。
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null:
		if cook.has_signal("slot_collected"):
			cook.connect("slot_collected", _on_slot_collected_for_feed)
		if cook.has_signal("slot_ready"):
			cook.connect("slot_ready", _on_slot_ready_for_feed)
	if _gm.has_signal("game_loaded"):
		_gm.connect("game_loaded", _refresh)

	# 教學推進時，引導卡要立刻換下一步（不能等玩家重進主頁）。
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_signal("tutorial_changed"):
		tutorial.connect("tutorial_changed", _on_tutorial_changed)

	# 排名隨戰力/進度變動，首頁的「排名 N」要跟著跑，不能等下次重進頁面。
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking != null and cooking.has_signal("rank_updated"):
		cooking.connect("rank_updated", _on_rank_updated)

	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null:
		if slime.has_signal("level_changed"):
			slime.connect("level_changed", _on_level_changed)
		if slime.has_signal("breakthrough_preview_changed"):
			slime.connect("breakthrough_preview_changed", _on_breakthrough_preview)
		if slime.has_signal("shape_changed"):
			slime.connect("shape_changed", _on_shape_changed)
		if slime.has_signal("looks_changed"):
			slime.connect("looks_changed", _on_looks_changed)
		if slime.has_signal("job_changed"):
			slime.connect("job_changed", _on_job_changed)
		if slime.has_signal("job_prompt_requested"):
			slime.connect("job_prompt_requested", _on_job_prompt_requested)


func _on_rank_updated(_rank: int) -> void:
	_refresh_rank()


func _on_tutorial_changed() -> void:
	if _tutorial_card != null and _tutorial_card.has_method("refresh"):
		_tutorial_card.call("refresh")
	_refresh_tutorial_visibility()
	_refresh_codex_button()
	_refresh_pointer()


## 圖鑑鍵的鎖頭：教學還沒到那一步就壓暗並寫「圖鑑 鎖」。
func _refresh_codex_button() -> void:
	if _codex_btn == null:
		return
	var tutorial := get_node_or_null("/root/TutorialSystem")
	var locked := false
	if tutorial != null and tutorial.has_method("is_tab_unlocked"):
		locked = not bool(tutorial.call("is_tab_unlocked", "home", "codex"))
	_codex_btn.text = "圖鑑 鎖" if locked else "圖鑑"
	_codex_btn.modulate = Color(1, 1, 1, 0.55) if locked else Color(1, 1, 1, 1)


func _on_slot_collected_for_feed(_slot_index: int, _report: Dictionary) -> void:
	_refresh_feed()


func _on_slot_ready_for_feed(_slot_index: int, _recipe_id: String) -> void:
	_refresh_feed()


func _refresh() -> void:
	if _gm == null:
		return

	_on_cosmetics_changed(_gm.get("cosmetics"))
	_refresh_rank()
	_refresh_level()
	_refresh_job_badge()
	_refresh_breakthrough()
	_refresh_body()
	_refresh_feed()
	_refresh_tutorial_visibility()
	_refresh_codex_button()
	if _hud != null:
		_hud.call("refresh")
	if _next_card != null and _next_card.has_method("refresh"):
		_next_card.call("refresh")


## 教學還在跑的時候，把「下一步推薦」收起來：
## 兩張卡同時在講「你該做什麼」，新手只會互相抵銷。
## 教學全部完成後才把它接回來當日常指引。
func _refresh_tutorial_visibility() -> void:
	var tutorial := get_node_or_null("/root/TutorialSystem")
	var teaching := tutorial != null and bool(tutorial.call("is_active"))
	if _tutorial_card != null:
		_tutorial_card.visible = teaching
	if _next_card != null:
		_next_card.visible = not teaching
	_refresh_pointer()


# ---------------------------------------------------------------------------
# 等級與突破
# ---------------------------------------------------------------------------

## 每次切回主頁都要重新指路：剛進頁時按鈕還沒完成版面，
## 這裡等一幀再量位置，否則史萊姆會指在上一頁的舊座標。
func on_page_shown() -> void:
	super.on_page_shown()
	_ensure_pointer()
	_hide_sound_icon()
	call_deferred("_refresh_pointer")


func on_page_hidden() -> void:
	if _pointer != null and is_instance_valid(_pointer):
		_pointer.call("set_target", null)
	super.on_page_hidden()


func _on_level_changed(level: int, exp: int, exp_to_next: int) -> void:
	_refresh_level_values(level, exp, exp_to_next)
	_refresh_breakthrough()
	# 等級也會推體型（滿級給 +0.6 倍），所以升級要一起更新那一列。
	_refresh_body()


func _on_breakthrough_preview(_info: Dictionary) -> void:
	_refresh_breakthrough()


func _on_shape_changed(_scale: float, _weight: float, _exp: float) -> void:
	_refresh_body()


func _on_looks_changed(_looks: Array) -> void:
	_refresh_body()


## 體型資訊：倍率 / 體重 / 下一階段外觀，並同步放大史萊姆立繪。
func _refresh_body() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	var info: Dictionary = slime.call("get_body_info") as Dictionary
	if info.is_empty():
		return

	if _slime != null:
		# 全螢幕模式體型固定，不隨等級放大（畫面上已經很大了）。
		if not FULLSCREEN_HOME:
			_slime.set_body_scale(float(info.get("scale", 1.0)))
		_slime.set_looks(info.get("looks", []) as Array)

	if _body_label == null:
		return
	var scale := float(info.get("scale", 1.0))
	var weight := float(info.get("weight_kg", 0.0))
	_body_label.text = "倍率 %.2fx / %.1fx　·　體重 %.1f kg" % [
		scale, float(info.get("scale_max", 1.8)), weight]
	if _body_bar != null:
		# 條要反映「離最大體型還多遠」，不是單看餵食經驗。
		_body_bar.value = clampf(float(info.get("scale_ratio", 0.0)), 0.0, 1.0)


func _refresh_level() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	_refresh_level_values(
		int(slime.get("level")),
		int(slime.get("exp")),
		int(slime.call("exp_to_next"))
	)


## 職業徽章：有職業才顯示（顏色＋頭飾名），沒職業時整塊隱藏。
func _refresh_job_badge() -> void:
	if _job_badge == null:
		return
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null or not bool(slime.call("has_job")):
		_job_badge.visible = false
		return
	var job: Dictionary = slime.call("get_job") as Dictionary
	if job.is_empty():
		_job_badge.visible = false
		return

	var color := Color(str(job.get("color", "#6ee7b7")))
	_job_badge.add_theme_stylebox_override("panel", UIStyle.panel(color, 14))
	_job_badge.visible = true

	if _job_badge_label == null:
		var pad := MarginContainer.new()
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_theme_constant_override("margin_left", 10)
		pad.add_theme_constant_override("margin_right", 10)
		pad.add_theme_constant_override("margin_top", 2)
		pad.add_theme_constant_override("margin_bottom", 2)
		_job_badge.add_child(pad)
		_job_badge_label = UIStyle.label("", 22, UIStyle.TEXT_DARK)
		_job_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_job_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pad.add_child(_job_badge_label)

	_job_badge_label.text = "%s　%s" % [
		str(job.get("headgear", "")), str(job.get("name", "")),
	]


func _on_job_badge_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	accept_event()
	open_job_detail()


## 開啟當前職業詳情（含重置）。沒有職業時引導去轉職。
func open_job_detail() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and not bool(slime.call("has_job")):
		var gate: Dictionary = slime.call("can_choose_job") as Dictionary
		toast(str(gate.get("reason", "尚未解鎖轉職")))
		return
	var modal: Control = load("res://scripts/ui/modals/JobDetailModal.gd").new()
	modal.connect("reset_done", _on_job_reset)
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell != null and shell.has_method("show_modal"):
		shell.call("show_modal", modal)
	else:
		modal.queue_free()
		toast("找不到介面外殼")


func _on_job_reset() -> void:
	_refresh_job_badge()
	_refresh()


## 轉職完成後：整個首頁的數值都要重算（生命 +25% 之類）。
func _on_job_changed(_job_id: String) -> void:
	_refresh_job_badge()
	_refresh()


## 突破 Lv.10 完成 → 立刻彈三選一，玩家不必自己找入口。
func _on_job_prompt_requested() -> void:
	open_job_select()


func open_job_select() -> void:
	var modal: Control = load("res://scripts/ui/modals/JobSelectModal.gd").new()
	modal.connect("job_confirmed", _on_job_confirmed)
	var shell := get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell != null and shell.has_method("show_modal"):
		shell.call("show_modal", modal)
	else:
		modal.queue_free()


func _on_job_confirmed(_job_id: String) -> void:
	_refresh_job_badge()
	_refresh()


func _refresh_level_values(level: int, exp: int, exp_to_next: int) -> void:
	if _level_label == null or _exp_bar == null:
		return
	_level_label.text = "Lv.%d" % level
	if exp_to_next <= 0:
		_exp_bar.value = 1.0
		_exp_label.text = "已滿級"
		return
	_exp_bar.value = clampf(float(exp) / float(exp_to_next), 0.0, 1.0)
	_exp_label.text = "%d / %d" % [exp, exp_to_next]


## 突破卡：沒到預告等級就整張藏起來，避免首頁一開就一堆看不懂的材料清單。
func _refresh_breakthrough() -> void:
	if _break_card == null or _break_box == null:
		return
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		_break_card.visible = false
		return

	var info: Dictionary = slime.call("get_preview") as Dictionary
	if info.is_empty():
		# 預告從 Lv.3 起出現；這裡再分兩種情況：還有節點但等級未到，
		# 以及全部突破都已完成（後者要講清楚，不然玩家以為壞了）。
		var any_left := not (slime.call("next_breakthrough") as Dictionary).is_empty()
		if any_left:
			_break_card.visible = false
		else:
			_break_card.visible = true
			_break_title.text = "所有突破都已完成"
			_clear_children(_break_box)
			_break_btn.visible = false
		return

	_break_card.visible = true
	var need_level := int(info.get("level", 0))
	var current := int(info.get("current_level", 1))
	var can_break := bool(info.get("can_break", false))
	# 每 5 級是小節點（只吃戰鬥素材）、10 的倍數是大突破（多一道料理）。
	# 不區分的話玩家會以為每個節點都要煮菜，看到「材料都有卻不能突破」時一頭霧水。
	var is_major := need_level % 10 == 0

	_clear_children(_break_box)

	var items: Array = info.get("items", [])
	var node_text := "突破" if is_major else "節點"
	if not can_break:
		_break_title.text = "Lv.%d %s　·　還差 %d 級" % [need_level, node_text, need_level - current]
	else:
		_break_title.text = "Lv.%d %s　·　%s" % [
			need_level, node_text,
			"餵史萊姆吃飯" if is_major else "餵史萊姆素材",
		]

	for raw: Variant in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		_break_box.add_child(_material_row(raw as Dictionary, need_level))

	# 大突破會解鎖進階外觀：先講清楚，不然玩家只看到屬性、不知道造型也變了。
	var look_name := _look_name(str(info.get("look", "")))
	if is_major and not look_name.is_empty():
		var look_line := UIStyle.label("解鎖外觀：%s" % look_name, 24, UIStyle.GOLD)
		_break_box.add_child(look_line)

	_break_btn.visible = true
	_break_btn.text = "%s Lv.%d" % ["突破" if is_major else "強化", need_level]
	var ready := bool(info.get("ready", false))
	_break_btn.disabled = not ready
	UIStyle.apply_button_style(_break_btn, UIStyle.MINT if ready else UIStyle.LOCKED, UIStyle.TEXT_DARK)


## 一列素材：小圖示＋完整名稱＋持有/需求（不足時缺額用紅字）＋取得來源。
## 只寫「香草葉 3/6」玩家還是不知道去哪裡生，所以來源一定要寫出來。
func _material_row(row: Dictionary, break_level: int = 0) -> Control:
	var need := int(row.get("need", 0))
	var have := int(row.get("have", 0))
	var enough := have >= need
	var id := str(row.get("id", ""))
	var display := str(row.get("name", id))
	var kind := str(row.get("kind", "resource"))

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	# 料理不足的整列可以點：直接跳廚房那道食譜。
	# 素材（獸肉）沒有這種捷徑 —— 它只能打關卡，跳過去也沒東西可按。
	var tappable := kind == "dish" and not enough
	if tappable:
		line.mouse_filter = Control.MOUSE_FILTER_STOP
		line.gui_input.connect(_on_dish_row_input.bind(id, break_level))

	# 小圖示：有圖檔就用圖，沒有就用資源色圓點（不 push_error）。
	var icon_path := ""
	var res_color := UIStyle.MINT
	var db := get_node_or_null("/root/ResourceDB")
	if db != null:
		icon_path = str(db.call("icon_of", id))
		res_color = Color(db.call("color_of", id))
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		var tex := TextureRect.new()
		tex.texture = load(icon_path) as Texture2D
		tex.custom_minimum_size = Vector2(40, 40)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(tex)
	else:
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(28, 28)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_theme_stylebox_override("panel", UIStyle.panel(res_color, 14))
		line.add_child(dot)

	# 需求／庫存分開放：庫存不足時只把「需求」的數字轉紅字，庫存維持原色，
	# 玩家一眼看出是「材料不夠」而不是「這一行壞了」。
	var name_label := UIStyle.label("%s  " % display, 24, UIStyle.TEXT_LIGHT)
	name_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(name_label)

	line.add_child(UIStyle.label("需求 ", 22, UIStyle.TEXT_MUTED))
	var need_label := UIStyle.label(str(need), 24, UIStyle.TEXT_LIGHT if enough else UIStyle.CORAL)
	need_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(need_label)

	line.add_child(UIStyle.label(" · 庫存 ", 22, UIStyle.TEXT_MUTED))
	var have_label := UIStyle.label(str(have), 24, UIStyle.TEXT_LIGHT)
	have_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(have_label)

	var filler := Control.new()
	filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(filler)

	if not enough:
		# 缺額另外一顆紅字：混在同一串「3/6」裡容易被略過。
		var lack := UIStyle.label("缺 %d" % (need - have), 24, UIStyle.CORAL)
		lack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(lack)

	if tappable:
		# 「＋ 前往製作」徽章：比單純一行紅字更明確告訴玩家這可以按。
		var go := UIStyle.label("＋ 前往製作", 22, UIStyle.TEXT_DARK)
		go.mouse_filter = Control.MOUSE_FILTER_IGNORE
		go.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var badge := PanelContainer.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.GOLD, 14))
		var pad := MarginContainer.new()
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_theme_constant_override("margin_left", 10)
		pad.add_theme_constant_override("margin_right", 10)
		pad.add_theme_constant_override("margin_top", 2)
		pad.add_theme_constant_override("margin_bottom", 2)
		pad.add_child(go)
		badge.add_child(pad)
		line.add_child(badge)
	else:
		var src := UIStyle.label(_source_text(id, kind), 20, UIStyle.TEXT_MUTED)
		src.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(src)
	return line


## 點「料理不足」那一列 → 切到廚房並定位到該食譜。
func _on_dish_row_input(event: InputEvent, recipe_id: String, break_level: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	accept_event()
	open_cook_recipe(recipe_id, break_level)


## 公開：跳廚房。抽成函式是因為截圖腳本與 deep link 也會用同一條路徑。
func open_cook_recipe(recipe_id: String, break_level: int = 0) -> void:
	var root := get_tree().get_first_node_in_group("ui_root")
	if root == null:
		toast("找不到導覽列，無法跳轉")
		return
	root.call("goto_page", "cook")

	var cook_hub := (root.get("pages") as Dictionary).get("cook", null) as Control
	if cook_hub == null:
		toast("廚房頁尚未建立")
		return
	# 廚房是「玩法 / 掛機」雙頁，先切回玩法才看得到食譜。
	if cook_hub.has_method("show_tab"):
		cook_hub.call("show_tab", "play")
	if not cook_hub.has_method("gameplay_page"):
		toast("廚房頁尚未就緒")
		return
	var page: Control = cook_hub.call("gameplay_page") as Control
	if page == null or not page.has_method("open_recipe"):
		toast("廚房頁尚未就緒")
		return
	page.call("open_recipe", recipe_id)


## 素材來源：資源表有 domain，直接對應成玩家聽得懂的地名。
func _source_text(id: String, kind: String) -> String:
	if kind == "dish":
		return "料理"
	var domain := ""
	var db := get_node_or_null("/root/ResourceDB")
	if db != null:
		domain = str(db.call("domain_of", id))
	match domain:
		"battle":
			return "戰鬥掉落"
		"mining":
			return "探勘"
		"fishing":
			return "出海"
		"homestead":
			return "農莊"
		"cooking":
			return "料理"
		"territory":
			return "地盤"
		_:
			return "其他"


## 外觀 id → 顯示名稱（資料在 data/slime_level.json 的 looks）。
func _look_name(look_id: String) -> String:
	if look_id.is_empty():
		return ""
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("look_name"):
		return str(slime.call("look_name", look_id))
	return look_id


func _on_breakthrough_pressed() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return
	var res: Dictionary = slime.call("do_breakthrough") as Dictionary
	if bool(res.get("ok", false)):
		_toast("突破成功，屬性永久提升！", UIStyle.MINT)
	else:
		_toast(str(res.get("reason", "突破失敗")), UIStyle.CORAL)
	_refresh_breakthrough()


func _toast(text: String, _color: Color) -> void:
	UIBridge.toast(self, text)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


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


## 版面要等節點進樹才算得準；延後到 idle 再取一次 global rect。
func _sync_field_later(holder: Control) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _slime != null and is_instance_valid(holder):
		_slime.set_field(holder.get_global_rect())


## 除錯快捷鍵（只在 debug build）：不用等隨機就能一個一個看動作。
## 注意：Web（HTML5）匯出後 OS.is_debug_build() 一律回 false，
## 所以額外開了 DEBUG_HOTKEYS 常數讓線上版也能測。
##   1 嘴吸　2 觸手　3 撲食　4 爬行　5 亂跑　0 暴風吸入
##   F  在隨機位置丟一顆食物（測真正的捕食決策）
##   Y/U/I/O/P 固定觸手姿態（全伸右／半伸右／右上／右下／反側左），K 取消
## 正式版不會進來，所以不必擔心誤觸。
func _unhandled_input(event: InputEvent) -> void:
	if not (OS.is_debug_build() or DEBUG_HOTKEYS):
		return
	if _slime == null:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var rect: Rect2 = _slime.get_global_rect()
	var c: Vector2 = rect.get_center()
	var r: float = _slime.body_radius_now()
	var far: Vector2 = c + Vector2(r * 3.0, 0.0)
	var near: Vector2 = c + Vector2(r * 1.1, r * 0.4)
	match key.keycode:
		KEY_1: _slime.debug_force("absorb", near, Color("#ff8a7a"))
		KEY_2: _slime.debug_force("tentacle", far, Color("#8fd8e8"))
		KEY_3: _slime.debug_force("pounce", far, Color("#ffd166"))
		KEY_4: _slime.debug_force("crawl", c + Vector2(r * 5.0, -r * 0.5), Color("#a8e6cf"))
		KEY_5: _slime.debug_force("flee", c, Color.WHITE)
		KEY_0: _slime.debug_force("storm", c, Color("#9aa7b4"))
		KEY_F: _drop_food_on_field(Color("#ff8a7a"))
		# 觸手渲染驗收（固定姿態截圖用）：Y 全伸右 / U 半伸右 /
		# I 右上斜 / O 右下斜 / P 反側左 / K 收回（放開固定）。
		KEY_Y: _slime.debug_tentacle_hold(1.0, 0.0)
		KEY_U: _slime.debug_tentacle_hold(0.5, 0.0)
		KEY_I: _slime.debug_tentacle_hold(1.0, -28.0)
		KEY_O: _slime.debug_tentacle_hold(1.0, 28.0)
		KEY_P: _slime.debug_tentacle_hold(1.0, 180.0)
		KEY_K: _slime.debug_tentacle_release()
