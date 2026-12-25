extends Control

## ============================================================================
## UIRoot.gd — 外殼：只負責「組裝」
##
## 職責（刻意收窄）：
##   1. 掃描 scripts/ui/modules/*/module.gd，自動組出頁面與導覽列
##   2. 提供全域服務（toast、彈窗層、頁面切換）給頁面呼叫
##   3. 處理離線獎勵彈窗的時機
##
## 它**不知道**有哪些頁面：新增頁面不需要改這個檔案。
## 它**不碰**任何遊戲數值。
##
## 場景結構（Main.tscn，執行時由本檔組出來）：
##   UIRoot (Control, full rect)
##   ├── Background      純色底 + 漸層
##   ├── Root VBox
##   │   ├── PageHost    頁面容器
##   │   └── NavBar      底部導覽列（由模組自動產生）
##   ├── ModalLayer      彈窗層
##   └── Toast           短訊息
## ============================================================================

const MODULES_DIR: String = "res://scripts/ui/modules"
## 新手教學開場彈窗。用 preload 而不是 class_name：新加的 class_name 要等
## 編輯器重建 global_script_class_cache 才認得，headless／Web 匯出會 parse error。
const TutorialIntroModalScript := preload("res://scripts/ui/modals/TutorialIntroModal.gd")## 匯出後 DirAccess 無法列舉 res://，改由這份清單註冊頁面。
const TutorialChoiceModalScript := preload("res://scripts/ui/modals/TutorialChoiceModal.gd")
const PageTutorialPointersScript := preload("res://scripts/ui/shared/PageTutorialPointers.gd")
const BattleViewScript := preload("res://scripts/ui/shared/BattleView.gd")
const ManualBattleViewScript := preload("res://scripts/ui/shared/ManualBattleView.gd")
const QuickSettingsModalScript := preload("res://scripts/ui/modals/QuickSettingsModal.gd")
const MODULE_MANIFEST_PATH: String = "res://data/ui_modules.json"
## 超過這個頁數就改排兩列（一列最多幾個）。11 頁塞一列會窄到按不到。
const NAV_SINGLE_ROW_MAX: int = 3

var current_page: String = ""
var pages: Dictionary = {}          ## page_id -> Control
var nav_buttons: Dictionary = {}    ## page_id -> Button
var nav_frames: Dictionary = {}     ## page_id -> PanelContainer（目前頁的外框高亮）

var _modules: Array[Dictionary] = []   ## 依 NAV_ORDER 排好的模組資料
## "dir" = 從 modules/ 目錄掃出來；"manifest" = 讀 data/ui_modules.json；
## "fallback" = 兩者都失敗時用的內建清單。
var modules_source: String = ""
var _page_host: Control = null
var _nav_bar: Container = null
var _nav_scroll: ScrollContainer = null
var _nav_panel: PanelContainer = null
## 右上角的圓形快速鍵（主頁／每日／爭奪／市集）。做成陣列是為了方便未來
## 直接從 data 增減項目，而不是每次都要改版面程式。
## 三顆就好：市集已經在底部六格裡，再放一顆角落鍵會變成同一個頁面兩個入口。
## 「home（史萊姆）」已收進底部導覽第一格，右上角不再放重複入口。
## 留著只會讓玩家以為那是另一個功能，實際點下去跟底部第一格一樣。
var _corner_keys: Array[String] = ["daily", "territory", "market", "shop"]
var _corner_icons: Dictionary = {}   ## key -> UIIcon
var _corner_wrappers: Dictionary = {}   ## key -> Button（控制顯示/隱藏）
var _corner_locks: Dictionary = {}   ## key -> PanelContainer（教學未解鎖的鎖頭）
var _corner_holder: Control = null
## 左上角固定小圖示列（設定／重看教學／音效）。刻意與玩法泡泡列分開：
## 它不隨頁面內容長高，也不會被推到畫面下方。
var _utility_holder: Control = null
var _utility_sound_btn: Button = null
## 右側功能頁（每日／地盤／市集／商店）的返回鍵：一律回到「史萊姆」主頁。
## 這四頁沒有底部導覽可回，玩家只能按手機返回鍵，等於迷路。
var _back_btn: Button = null
var _modal_layer: Control = null
var _toast: Label = null
var _toast_timer: float = 0.0
var _gm: Node = null
## 目前是否處於全螢幕（UI 外框已收起）狀態。
var _chrome_hidden: bool = false
## 啟動離線彈窗只檢查一次：避免場景初始化與聚焦事件各彈一次。
var _offline_popup_checked: bool = false


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	add_to_group("ui_root")

	_discover_modules()
	_build_layout()
	_build_pages()
	_build_nav()

	# 開場固定回史萊姆頁：那是玩家的「家」，不是排序第一的玩法頁。
	if pages.has("home"):
		_show_page("home")
	elif not _modules.is_empty():
		_show_page(str(_modules[0]["id"]))

	_connect_signals()
	# 全部 UI 都建好、所有 autoload 也都 _ready 了，才算啟動時的離線收益。
	# 太早算會拿不到關卡進度與各系統存檔，彈窗只得礦石與魚。
	if _gm != null and _gm.has_method("settle_initial_offline"):
		_gm.call("settle_initial_offline")
	call_deferred("_maybe_show_offline_reward")
	call_deferred("_maybe_show_tutorial_choice")
	call_deferred("_maybe_show_tutorial_intro")


## 教程分流：tutorial_mode 未選（全新帳號）時彈一次選擇框。
## 舊存檔在 GuideSystem 遷移時已標成「跳過」，不會再被問一次。
func _maybe_show_tutorial_choice() -> void:
	var guide := get_node_or_null("/root/GuideSystem")
	if guide == null or not guide.has_method("has_chosen_mode"):
		return
	if bool(guide.call("has_chosen_mode")):
		return
	if _modal_layer == null or _modal_layer.get_child_count() > 0:
		return
	var modal: Control = TutorialChoiceModalScript.new()
	modal.connect("mode_chosen", func(skip: bool) -> void:
		guide.call("choose_tutorial", skip)
	)
	_modal_layer.add_child(modal)


## 分頁「重播操作教學」：在彈窗層最上面蓋一層指引卡。
func replay_tutorial(page_id: String) -> void:
	if _modal_layer == null:
		return
	for child: Node in _modal_layer.get_children():
		if child is Control and child.get("_page_id") != null and str(child.get("_page_id")) == page_id:
			return
	var pointers: Control = PageTutorialPointersScript.new()
	pointers.call("setup", page_id)
	_modal_layer.add_child(pointers)


## 新手教學開場說明：只跳一次。等離線獎勵彈窗先處理完再跳，
## 兩個彈窗疊在一起會變成「關掉一個又冒出一個」，玩家以為當機。
func _maybe_show_tutorial_intro() -> void:
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial == null or not tutorial.has_method("should_show_intro"):
		return
	if not bool(tutorial.call("should_show_intro")):
		return
	# 離線彈窗優先：等它關掉再跳，兩個彈窗疊在一起會變成
	# 「關掉一個又冒出一個」，玩家以為當機。最多等 20 秒，
	# 等不到就放棄（下次啟動再試，intro_seen 還沒寫就不會漏掉）。
	for _i in range(20):
		if _modal_layer == null or _modal_layer.get_child_count() == 0:
			break
		await get_tree().create_timer(1.0).timeout
	if _modal_layer != null and _modal_layer.get_child_count() > 0:
		return
	var modal := TutorialIntroModalScript.new()
	var step: Dictionary = tutorial.call("current_step") as Dictionary
	modal.setup(str(step.get("title", "")))
	modal.closed.connect(func() -> void: tutorial.call("mark_intro_seen"))
	_modal_layer.add_child(modal)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast != null:
			_toast.visible = false


# ============================================================================
# 模組探索
# ============================================================================

## 決定要顯示哪些頁面。
##
## 順序很重要：**先讀 data/ui_modules.json，讀不到才掃目錄**。
## 反過來做過，結果在 Web 匯出版踩到災難：pck 裡的目錄結構只回傳 8 個
## 子資料夾（11 個模組中的市集／每日／圖鑑整個消失），而且 DirAccess
## 不會報錯，畫面看起來「正常」只是少了幾頁——最難查的那種 bug。
## 清單檔是明確宣告的真相來源，目錄掃描只當編輯器／桌面版的備援。
func _discover_modules() -> void:
	_modules.clear()
	var found: Array[Dictionary] = []
	var seen: Dictionary = {}

	# 三個來源全部讀，用 id 去重合併，任何一份缺少的頁面都會被補回來。
	# 這裡踩過最惡毒的 bug：Web 匯出版三份來源各缺一角
	# （清單檔讀不到、目錄只列 8 個），結果是「頁面默默消失、完全不報錯」。
	# 所以順序不是「先 A 後 B 當備援」，而是三份互補。
	for entry: Dictionary in _builtin_modules():
		_add_unique(found, seen, entry)

	var manifest_entries := _read_module_manifest()
	if not manifest_entries.is_empty():
		modules_source = "manifest"
	for entry: Dictionary in manifest_entries:
		_add_unique(found, seen, entry)

	var dir_entries := _scan_modules_dir()
	if not dir_entries.is_empty():
		if modules_source.is_empty():
			modules_source = "dir"
	for entry: Dictionary in dir_entries:
		_add_unique(found, seen, entry)

	if modules_source.is_empty():
		modules_source = "builtin"

	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["order"]) < int(b["order"])
	)
	print("UIRoot: %d 個模組（來源 %s）：%s" % [
		found.size(), modules_source, ", ".join(found.map(func(m): return str(m["id"])))
	])
	_modules = found


func _add_unique(found: Array[Dictionary], seen: Dictionary, entry: Dictionary) -> void:
	var id := str(entry.get("id", ""))
	if id.is_empty() or seen.has(id):
		return
	seen[id] = true
	found.append(entry)


## 內建頁面清單：這是「一定要存在」的底線，不是備援。
func _builtin_modules() -> Array[Dictionary]:
	var paths: Array[String] = [
		"res://scripts/ui/modules/home/module.gd",
		"res://scripts/ui/modules/daily/module.gd",
		"res://scripts/ui/modules/codex/module.gd",
		"res://scripts/ui/modules/stage/module.gd",
		"res://scripts/ui/modules/market/module.gd",
		"res://scripts/ui/modules/cook/module.gd",
		"res://scripts/ui/modules/fish/module.gd",
		"res://scripts/ui/modules/home_stead/module.gd",
		"res://scripts/ui/modules/mine/module.gd",
		"res://scripts/ui/modules/territory/module.gd",
		"res://scripts/ui/modules/cosmetic/module.gd",
		"res://scripts/ui/modules/shop/module.gd",
	]
	var result: Array[Dictionary] = []
	for path: String in paths:
		var folder := path.get_base_dir().get_file()
		var entry := _read_module(path, folder)
		if not entry.is_empty():
			result.append(entry)
	return result


## 掃 modules/ 目錄（編輯器／桌面版用）。
func _scan_modules_dir() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(MODULES_DIR):
		return result
	var dir := DirAccess.open(MODULES_DIR)
	if dir == null:
		return result
	for folder: String in dir.get_directories():
		if folder == "shared":
			continue
		var meta_path := "%s/%s/module.gd" % [MODULES_DIR, folder]
		if not ResourceLoader.exists(meta_path):
			continue
		var entry := _read_module(meta_path, folder)
		if not entry.is_empty():
			result.append(entry)
	return result


## 從 data/ui_modules.json 讀模組路徑清單（匯出後的可靠來源）。
func _read_module_manifest() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var file := FileAccess.open(MODULE_MANIFEST_PATH, FileAccess.READ)
	if file == null:
		push_warning("UIRoot: 無法讀取模組清單 %s (err=%d)" % [
			MODULE_MANIFEST_PATH, FileAccess.get_open_error()
		])
		return result
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("UIRoot: 模組清單格式錯誤")
		return result

	var list: Variant = (parsed as Dictionary).get("modules", [])
	if typeof(list) != TYPE_ARRAY:
		return result

	for item: Variant in (list as Array):
		var path := str(item)
		if path.is_empty():
			continue
		# 這裡刻意「不」用 ResourceLoader.exists() 當守門員。
		# Web 匯出版對 .gd remap 路徑的 exists() 會回 false（pck 內是 .gdc），
		# 但它其實 load() 得動。加了 exists() 就等於把所有頁面濾掉，
		# 而且不會報錯——UIRoot 只會退回目錄掃描，重新變回少頁的狀態。
		var folder := path.get_base_dir().get_file()
		var entry := _read_module(path, folder)
		if entry.is_empty():
			push_warning("UIRoot: 模組載入失敗 %s" % path)
			continue
		result.append(entry)

	return result


## 讀 module.gd 的常數。用 load() 拿 Script，再讀 const 值。
func _read_module(meta_path: String, folder: String) -> Dictionary:
	var script: Script = load(meta_path)
	if script == null:
		push_warning("UIRoot: 無法載入模組 %s" % meta_path)
		return {}

	var id := str(script.get("PAGE_ID")) if script.get("PAGE_ID") != null else folder
	if id.is_empty():
		id = folder

	return {
		"id": id,
		"title": str(script.get("PAGE_TITLE")) if script.get("PAGE_TITLE") != null else id,
		"script": str(script.get("PAGE_SCRIPT")) if script.get("PAGE_SCRIPT") != null else "",
		"order": int(script.get("NAV_ORDER")) if script.get("NAV_ORDER") != null else 50,
		"in_nav": bool(script.get("IN_NAV")) if script.get("IN_NAV") != null else true,
	}


# ============================================================================
# 版面
# ============================================================================

func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = UIStyle.BG_DEEP
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# 漸層底：避免純色 ColorRect 與上方光塊之間出現硬邊接縫
	var gradient := Gradient.new()
	gradient.set_color(0, UIStyle.BG_PANEL_HI)
	gradient.set_color(1, UIStyle.BG_DEEP)
	gradient.add_point(0.42, UIStyle.BG_PANEL_HI.lerp(UIStyle.BG_DEEP, 0.35))

	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.fill_from = Vector2(0.5, 0.0)
	gradient_texture.fill_to = Vector2(0.5, 1.0)
	gradient_texture.width = 8
	gradient_texture.height = 512

	var glow := TextureRect.new()
	glow.texture = gradient_texture
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	root.offset_top = UIStyle.SAFE_TOP
	root.offset_bottom = -UIStyle.SAFE_BOTTOM
	add_child(root)

	_page_host = Control.new()
	_page_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 頁面內容（尤其固定高度的礦場／射擊場）可能比可用高度還高；
	# 不裁切的話會直接畫到底部導覽列下面，看起來像導覽列壓在卡片上。
	_page_host.clip_contents = true
	root.add_child(_page_host)

	# 導覽列仍用 ScrollContainer 包住：按鈕會依頁數收窄塞進 1080，
	# 但若有超長標題或更多頁，捲動是最後一道保險。
	var nav_height := _nav_height()
	_nav_scroll = ScrollContainer.new()
	_nav_scroll.custom_minimum_size = Vector2(0, nav_height)
	_nav_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 橫向捲軸關掉：格寬已經算到剛好塞滿 1048，
	# 留著 AUTO 只會在底部多一條捲軸、把第二列往下擠出畫面。
	_nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 左右留 16 內距，否則最左／最右那顆按鈕的標題會貼死在螢幕邊緣。
	var nav_margin := MarginContainer.new()
	nav_margin.add_theme_constant_override("margin_left", 16)
	nav_margin.add_theme_constant_override("margin_right", 16)
	nav_margin.custom_minimum_size = Vector2(0, nav_height)
	root.add_child(nav_margin)
	nav_margin.add_child(_nav_scroll)

	# 頁數超過一列塞得下的數量時（現在 11 頁）改排兩列；
	# 硬塞成一列會讓每格窄到按不到，兩列反而好點。
	_nav_bar = _make_nav_container()
	_nav_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# ScrollContainer 只會給子節點「最小尺寸」，不會拉寬；
	# 不指定寬度的話六格會擠成 168px 貼在左邊（實際踩過）。
	_nav_bar.custom_minimum_size = Vector2(NAV_CONTENT_W, 0)
	_nav_scroll.add_child(_nav_bar)

	_nav_panel = PanelContainer.new()
	_nav_panel.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL, 0))

	_modal_layer = Control.new()
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modal_layer)

	_build_corner_buttons()
	_build_utility_bar()
	_build_back_button()

	# ModalLayer 目前排在 corner 按鈕之前，但右上那四顆圓鍵若後加就會蓋在彈窗上：
	# 彈窗右緣（卡片寬 900+ 時）會被「每日／地盤／市集／商店」壓住並吃掉點擊。
	# 把 modal layer 移到最低、只留 toast 在它上面，彈窗才會真的在最上層。
	move_child(_modal_layer, get_child_count() - 1)

	_toast = UIStyle.title("", 36, UIStyle.TEXT_LIGHT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 提示字一定有底色對比：深色描邊＋陰影，亮背景上也讀得清楚。
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
	_toast.add_theme_constant_override("outline_size", 10)
	_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	_toast.add_theme_constant_override("shadow_offset_x", 3)
	_toast.add_theme_constant_override("shadow_offset_y", 4)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_top = 140.0
	_toast.offset_left = -400.0
	_toast.offset_right = 400.0
	_toast.visible = false
	add_child(_toast)


## 右上角：主頁 / 每日 / 爭奪 / 市集 四個圓形鍵，垂直排列。
##
## 為什麼要獨立於底部導覽：底部只留「玩法入口」（出海、戰鬥、探勘、料理、
## 市集、家園），而主頁、每日、地盤是「隨時要能回去看一眼」的功能，
## 擺在角落才不會跟玩法搶位置。
## 全螢幕模式：把底部導覽、右上圓形鍵、左上小圖示列、返回鍵全部收起來，
## 只留畫面內容。主頁（史萊姆）會呼叫這個，其他頁面切回去時要還原。
## 只動可見性，不動版面結構，所以切換是零成本的。
func set_chrome_visible(on: bool) -> void:
	_chrome_hidden = not on
	if _nav_scroll != null and is_instance_valid(_nav_scroll):
		# 導覽列外層是 MarginContainer；只藏 ScrollContainer 會留下空白高度。
		var nav_parent := _nav_scroll.get_parent()
		if nav_parent is Control:
			(nav_parent as Control).visible = on
		_nav_scroll.visible = on
	if _corner_holder != null and is_instance_valid(_corner_holder):
		_corner_holder.visible = on
	if _utility_holder != null and is_instance_valid(_utility_holder):
		_utility_holder.visible = on
	if _back_btn != null and is_instance_valid(_back_btn):
		_back_btn.visible = on


func is_chrome_hidden() -> bool:
	return _chrome_hidden


func _build_corner_buttons() -> void:
	# 用明確的錨點偏移而不是 MarginContainer：
	# MarginContainer 當 root 的直接子節點時，尺寸會隨子節點最小尺寸跑掉，
	# 實測會被推到畫面外（圓形鍵完全不見）。這裡直接算 offset。
	var count := _corner_keys.size()
	var spacing := 10
	var total_h := int(CORNER_SIZE.y) * count + spacing * (count - 1)

	var holder := Control.new()
	# 錨在右上角：右緣往內 24、頂端 SAFE_TOP-42。
	holder.set_anchors_preset(Control.PRESET_TOP_RIGHT, true)
	holder.offset_left = -(CORNER_SIZE.x + 24.0)
	holder.offset_right = -24.0
	holder.offset_top = float(UIStyle.SAFE_TOP - 42)
	holder.offset_bottom = holder.offset_top + float(total_h)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_corner_holder = holder
	add_child(holder)

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", spacing)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(column)

	for key: String in _corner_keys:
		var wrapper := Button.new()
		wrapper.flat = true
		wrapper.custom_minimum_size = CORNER_SIZE
		wrapper.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		wrapper.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		wrapper.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		wrapper.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		wrapper.pressed.connect(_on_nav_pressed.bind(key))

		var icon := UIIcon.make(key, CORNER_SIZE.x, UIIcon.display_label(key), 24)
		# 一定要 FULL_RECT：Button 不是 Container，用 PRESET_TOP_LEFT 會把
		# offsets 歸零、尺寸變成 0，圖示就完全畫不出來（實際踩過）。
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		wrapper.add_child(icon)
		column.add_child(wrapper)
		_corner_icons[key] = icon
		_corner_wrappers[key] = wrapper

		# 教學鎖：右上圓形鍵也要有鎖頭，否則底部導覽顯示「鎖」、
		# 右上卻還能點進去，兩邊規則不一致。
		var lock := PanelContainer.new()
		lock.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		lock.offset_left = -40.0
		lock.offset_top = -40.0
		lock.offset_right = -4.0
		lock.offset_bottom = -4.0
		lock.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.CORAL, 18))
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lock.visible = false
		var lock_label := UIStyle.label("鎖", 16, UIStyle.TEXT_DARK)
		lock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lock.add_child(lock_label)
		wrapper.add_child(lock)
		_corner_locks[key] = lock


const CORNER_SIZE := Vector2(112, 112)
const UTILITY_SIZE := 64.0


## 左上角固定小圖示列：設定（含音效）、重播教學、音效開關。
## 放左上而不是右上：右上已被「每日／地盤／市集／商店」佔滿，
## 且玩法泡泡列是頁面內容，兩者混在一起會把泡泡往下推、越長越低。
func _build_utility_bar() -> void:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	holder.offset_left = 24.0
	holder.offset_right = 24.0 + UTILITY_SIZE * 3.0 + 8.0 * 2.0
	holder.offset_top = float(UIStyle.SAFE_TOP - 46)
	holder.offset_bottom = holder.offset_top + UTILITY_SIZE
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_utility_holder = holder
	add_child(holder)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(row)

	row.add_child(_make_utility_button("⚙", func() -> void: _open_quick_settings()))
	row.add_child(_make_utility_button("↻", func() -> void:
		replay_tutorial(current_page if not current_page.is_empty() else "home")))
	_utility_sound_btn = _make_utility_button("♪", func() -> void:
		var audio := get_node_or_null("/root/AudioSystem")
		if audio != null and audio.has_method("toggle"):
			audio.call("toggle")
		_refresh_utility_bar())
	row.add_child(_utility_sound_btn)
	_refresh_utility_bar()


func _make_utility_button(glyph: String, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = glyph
	btn.custom_minimum_size = Vector2(UTILITY_SIZE, UTILITY_SIZE)
	btn.add_theme_font_override("font", UIStyle.get_bold_font())
	btn.add_theme_font_size_override("font_size", 26)
	btn.add_theme_color_override("font_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_color_override("font_hover_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_color_override("font_pressed_color", UIStyle.TEXT_LIGHT)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var normal := UIStyle.panel(UIStyle.BG_PANEL_HI, 32, Color(1, 1, 1, 0.16), 2)
	var hover := UIStyle.panel(UIStyle.BG_PANEL_HI.lightened(0.12), 32, Color(1, 1, 1, 0.26), 2)
	var pressed := UIStyle.panel(UIStyle.BG_PANEL_HI.darkened(0.15), 32, Color(1, 1, 1, 0.16), 2)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.pressed.connect(on_press)
	return btn


## 音效小圖示要即時反映開／關（至少字色與透明感不同）。
func _refresh_utility_bar() -> void:
	if _utility_sound_btn == null:
		return
	var audio := get_node_or_null("/root/AudioSystem")
	var on := true
	if audio != null:
		on = bool(audio.get("enabled"))
	_utility_sound_btn.text = "♪" if on else "✕"
	_utility_sound_btn.modulate = Color(1, 1, 1, 1.0) if on else Color(1, 1, 1, 0.55)


func _open_quick_settings() -> void:
	var modal: Control = QuickSettingsModalScript.new()
	modal.call("setup", current_page if not current_page.is_empty() else "home")
	_modal_layer.add_child(modal)


## 右上角返回鍵：只在右側四個功能頁出現。
func _build_back_button() -> void:
	_back_btn = UIStyle.button("← 返回", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 24)
	_back_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT, true)
	_back_btn.offset_left = -200.0
	_back_btn.offset_right = -24.0
	_back_btn.offset_top = float(UIStyle.SAFE_TOP - 42)
	_back_btn.offset_bottom = float(UIStyle.SAFE_TOP - 42 + 68)
	_back_btn.visible = false
	_back_btn.pressed.connect(func() -> void: _show_page("home"))
	add_child(_back_btn)


## 哪些頁面需要返回鍵（右側快捷入口的那四頁）。
const BACK_PAGES: Array[String] = ["daily", "territory", "market", "shop"]


## 主頁時三顆都在；其他頁面只留一顆「回主畫面」的圓形鍵，
## 免得快捷鍵一直浮在內容上擋字。
func _refresh_corner_buttons() -> void:
	var sub_page := not current_page.is_empty() and current_page != "home"
	if _back_btn != null:
		_back_btn.visible = BACK_PAGES.has(current_page)
	var tutorial := get_node_or_null("/root/TutorialSystem")
	for key: String in _corner_icons.keys():
		var icon: UIIcon = _corner_icons[key]
		icon.set_highlight(key == current_page)
		var wrapper: Variant = _corner_wrappers.get(key, null)
		if wrapper is Control:
			(wrapper as Control).visible = not sub_page
		# 鎖頭：只有教學管到的頁面才可能顯示（市集／商店／每日不受限）。
		var lock: Variant = _corner_locks.get(key, null)
		if lock is Control:
			var locked := false
			if tutorial != null and tutorial.has_method("is_page_unlocked"):
				locked = not bool(tutorial.call("is_page_unlocked", key))
			(lock as Control).visible = locked
			if locked:
				# 有鎖頭的圓鍵仍然點得下去（會跳提示），但視覺上要區分。
				(wrapper as Control).modulate = Color(1, 1, 1, 0.55)
			elif (wrapper as Control).visible:
				(wrapper as Control).modulate = Color(1, 1, 1, 1.0)
	# 五顆比四顆高，留白要跟著加，不然最下面那顆會壓到資源列。
	_refresh_corner_geometry()


## 依當前顯示的圓形鍵重新計算高度（隱藏的不算）。
func _refresh_corner_geometry() -> void:
	var holder := _corner_holder
	if holder == null:
		return
	var visible_count := 0
	for key: String in _corner_wrappers.keys():
		var w: Variant = _corner_wrappers[key]
		if w is Control and (w as Control).visible:
			visible_count += 1
	var spacing := 10
	var total_h := int(CORNER_SIZE.y) * visible_count + spacing * maxi(0, visible_count - 1)
	holder.offset_bottom = holder.offset_top + float(total_h)


func _build_pages() -> void:
	for module: Dictionary in _modules:
		var script_path := str(module["script"])
		if script_path.is_empty():
			push_error("UIRoot: 模組沒有 page 腳本")
			continue

		var script := load(script_path)
		if script == null:
			push_error("UIRoot: 無法載入 %s" % script_path)
			continue

		var page: Control = Control.new()
		page.set_script(script)
		page.name = str(module["id"])
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.visible = false
		# 模組身分交給頁面自己保管，頁面就不需要知道資料夾名稱。
		if page.has_method("setup"):
			page.call("setup", str(module["id"]), str(module["title"]))
		_page_host.add_child(page)
		pages[str(module["id"])] = page


## 每列最多幾個頁籤。11 頁排 6+5 兩列，每格還有 168px 好按；
## 硬塞一列會讓每格窄到只剩 90px、標題被切掉。
const NAV_PER_ROW_MAX: int = 3
const NAV_BUTTON_H: int = 112
const NAV_GAP: int = 8
## 可用的設計寬度（1080 減左右各 16 的內距）。
const NAV_CONTENT_W: int = 1048


func _nav_count() -> int:
	var count := 0
	for module: Dictionary in _modules:
		if bool(module["in_nav"]):
			count += 1
	return count


func _nav_rows() -> int:
	var count := _nav_count()
	if count <= NAV_SINGLE_ROW_MAX:
		return 1
	return int(ceil(float(count) / float(NAV_PER_ROW_MAX)))


## 導覽列高度完全由列數算出來，不要寫死。
## 寫死 260 的版本在 3 列時第二列會被螢幕底部切掉。
func _nav_height() -> int:
	var rows := _nav_rows()
	var height := rows * NAV_BUTTON_H + maxi(rows - 1, 0) * NAV_GAP
	return height + 24   # 上下各留 12 的呼吸空間


## 依頁數選單列或網格容器。
func _make_nav_container() -> Container:
	# 固定 3 欄網格：6 個入口排成上下各 3 格，手指好按、間距也固定。
	var grid := GridContainer.new()
	grid.columns = NAV_PER_ROW_MAX
	grid.add_theme_constant_override("h_separation", NAV_GAP)
	grid.add_theme_constant_override("v_separation", NAV_GAP)
	# 讓網格自己填滿寬度，三欄均分；之前 SHRINK_BEGIN 會讓六格擠在左側。
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return grid


## 導覽列完全由模組清單產生：加頁面不用改這裡。
func _build_nav() -> void:
	var nav_ids: Array[String] = []
	for module: Dictionary in _modules:
		if bool(module["in_nav"]):
			nav_ids.append(str(module["id"]))

	if nav_ids.is_empty():
		_nav_bar.visible = false
		return

	# 頁面變多後固定 132 寬會超出 1080 設計寬（8 頁 = 1112 > 1080），
	# 最後一頁被擠到畫面外只能橫向滑動，等於看不到。
	# 依頁數自動收窄，最少 96 保證點擊區域。
	# 扣掉按鈕間距（separation=8）再均分，否則 8 頁剛好 8*128+56 > 1080，
	# 最左／最右的標題會被切掉。
	var count := maxi(nav_ids.size(), 1)
	# 每列固定 3 格，最後一列不滿就留空。
	var per_row := mini(NAV_PER_ROW_MAX, count)
	var gaps := NAV_GAP * (per_row - 1)
	# 扣掉間距後均分；上限 344 = 3 格剛好填滿 1048 設計寬，
	# 之前卡在 168 會讓六格擠在畫面左半邊（實際踩過）。
	var slot := clampi(int(float(NAV_CONTENT_W - gaps) / float(per_row)), 96, 344)
	# 標題字級跟著格寬縮，寧可小一點也不要顯示半個字。
	var font_size := 26
	if slot < 120:
		font_size = 22
	elif slot < 150:
		font_size = 24
	for page_id: String in nav_ids:
		var btn := UIStyle.button(_title_of(page_id), UIStyle.BG_PANEL, UIStyle.TEXT_MUTED, font_size)
		btn.custom_minimum_size = Vector2(slot, NAV_BUTTON_H)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_nav_pressed.bind(page_id))
		# 包一層面板：目前頁用「外框＋高亮」表示，而不是只改字色。
		var wrapper := PanelContainer.new()
		wrapper.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL, UIStyle.RADIUS, Color(1, 1, 1, 0.06), 2))
		wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wrapper.add_child(btn)
		_nav_bar.add_child(wrapper)
		nav_buttons[page_id] = btn
		nav_frames[page_id] = wrapper


func _title_of(page_id: String) -> String:
	for module: Dictionary in _modules:
		if str(module["id"]) == page_id:
			return str(module["title"])
	return page_id


# ============================================================================
# 頁面切換
# ============================================================================

func _show_page(page_id: String) -> void:
	if not pages.has(page_id):
		push_warning("UIRoot: 頁面不存在 %s" % page_id)
		return

	if not current_page.is_empty() and pages.has(current_page):
		var old: Control = pages[current_page]
		if old.has_method("on_page_hidden"):
			old.call("on_page_hidden")

	for id: String in pages.keys():
		pages[id].visible = (id == page_id)

	current_page = page_id
	_refresh_nav()
	_refresh_corner_buttons()

	var page: Control = pages[page_id]
	if page.has_method("on_page_shown"):
		page.call("on_page_shown")


func _refresh_nav() -> void:
	var guide := get_node_or_null("/root/GuideSystem")
	for page_id: String in nav_buttons.keys():
		var btn: Button = nav_buttons[page_id]
		var active := page_id == current_page
		# 目前頁：薄荷綠外框＋淡底；其他頁只留細灰框，不搶視覺。
		var frame: PanelContainer = nav_frames.get(page_id) as PanelContainer
		if frame != null:
			if active:
				frame.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.MINT.lerp(UIStyle.BG_PANEL, 0.78), UIStyle.RADIUS, UIStyle.MINT, 4))
			else:
				frame.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL, UIStyle.RADIUS, Color(1, 1, 1, 0.06), 2))
		btn.add_theme_color_override("font_color",
			UIStyle.MINT if active else UIStyle.TEXT_MUTED)
		btn.modulate = Color(1, 1, 1, 1.0 if active else 0.75)
		# 教程分流鎖：未解鎖顯示鎖頭並壓暗，點下去提示解鎖條件。
		if guide != null and guide.has_method("is_tab_unlocked"):
			var tab_open := bool(guide.call("is_tab_unlocked", page_id))
			btn.text = _title_of(page_id) if tab_open else "🔒 " + _title_of(page_id)
			if not tab_open and not active:
				btn.add_theme_color_override("font_color", UIStyle.LOCKED)
		# 教學鎖：未解鎖的入口直接改寫成「戰鬥 鎖」並壓暗，
		# 玩家在按下去之前就知道這頁還不能玩，不用先被 toast 打斷。
		var tutorial := get_node_or_null("/root/TutorialSystem")
		if tutorial != null and tutorial.has_method("is_page_unlocked"):
			var unlocked := bool(tutorial.call("is_page_unlocked", page_id))
			btn.text = _title_of(page_id) if unlocked else str(tutorial.call("nav_label", _title_of(page_id)))
			if not unlocked and not active:
				btn.add_theme_color_override("font_color", UIStyle.LOCKED)

	# 導覽列現在所有頁籤都在畫面上，不需要再捲動；
	# 留著 ensure_control_visible 反而會在切頁時把整列橫向推移，看起來像跳動。


func _on_nav_pressed(page_id: String) -> void:
	# 教程分流鎖：先看 GuideSystem 的分頁解鎖，提示條件。
	var guide := get_node_or_null("/root/GuideSystem")
	if guide != null and guide.has_method("is_tab_unlocked"):
		if not bool(guide.call("is_tab_unlocked", page_id)):
			show_toast(str(guide.call("tab_unlock_hint", page_id)))
			return
	# 還沒解鎖的頁面：只提示要先完成哪一步，不切頁。
	# 讓玩家「進去看得到、但什麼都不能按」比直接擋住更挫折。
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_method("is_page_unlocked"):
		if not bool(tutorial.call("is_page_unlocked", page_id)):
			show_toast(str(tutorial.call("lock_reason", page_id)))
			return

	# 已經在這一頁 → 再點一次回主頁（出海裡點出海、農莊裡點農莊都一樣）。
	# 玩家不必先找右上角的圓形鍵，拇指留在下面就好。
	if page_id == current_page:
		_show_page("home")
		return
	_show_page(page_id)


## 供頁面互相導覽（例如戰敗後直接跳去烹煮）。
## 教學還沒解鎖的頁面一律擋下並提示，避免玩家從側門跳進空白頁。
func goto_page(page_id: String) -> void:
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_method("is_page_unlocked"):
		if not bool(tutorial.call("is_page_unlocked", page_id)):
			show_toast(str(tutorial.call("lock_reason", page_id)))
			return
	_show_page(page_id)


## 供料理頁在收成時讓首頁那隻史萊姆跳一下。
func find_slime_view() -> SlimeView:
	for page: Control in pages.values():
		var found := _search_slime(page)
		if found != null:
			return found
	return null


func _search_slime(node: Node) -> SlimeView:
	if node is SlimeView:
		return node
	for child in node.get_children():
		var found := _search_slime(child)
		if found != null:
			return found
	return null


# ============================================================================
# 訊號
# ============================================================================

func _connect_signals() -> void:
	if _gm == null:
		return

	if _gm.has_signal("offline_rewards_calculated"):
		_gm.connect("offline_rewards_calculated", _on_offline_rewards)

	# 音效開關可能被其他頁面改動，回到畫面就同步左上小圖示。
	_refresh_utility_bar()

	# 教學解鎖：導覽列與右上圓形鍵的鎖頭要即時更新。
	var tutorial := get_node_or_null("/root/TutorialSystem")
	if tutorial != null and tutorial.has_signal("tutorial_changed"):
		tutorial.connect("tutorial_changed", _on_tutorial_changed)

	# 教程分流／漸進解鎖：導覽列鎖頭與「解鎖」橫幅。
	var guide := get_node_or_null("/root/GuideSystem")
	if guide != null:
		if guide.has_signal("tabs_changed"):
			guide.connect("tabs_changed", _on_guide_tabs_changed)
		_refresh_nav()


func _on_guide_tabs_changed() -> void:
	_refresh_nav()
	_show_unlock_banner()


## 解鎖瞬間的漸淡橫幅：列出剛開放的頁面，2.4 秒後淡出。
func _show_unlock_banner() -> void:
	var guide := get_node_or_null("/root/GuideSystem")
	if guide == null or not guide.has_method("just_unlocked_titles"):
		return
	var titles: Array = guide.call("just_unlocked_titles") as Array
	if titles.is_empty():
		return
	var text := "新分頁解鎖：" + "、".join(titles)
	var banner := UIStyle.label(text, 30, UIStyle.TEXT_DARK)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_top = 220.0
	banner.offset_left = -420.0
	banner.offset_right = 420.0
	var card := UIStyle.card_container(UIStyle.MINT, 18)
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.offset_top = 200.0
	card.offset_left = -460.0
	card.offset_right = 460.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(banner)
	add_child(card)
	var tween := create_tween()
	tween.tween_interval(1.8)
	tween.tween_property(card, "modulate:a", 0.0, 0.6)
	tween.tween_callback(card.queue_free)


func _on_tutorial_changed() -> void:
	_refresh_nav()
	_refresh_corner_buttons()


func _on_offline_rewards(report: Dictionary) -> void:
	# GameManager 在 _ready 就先結算過一次，那時 UI 還沒準備好，
	# 所以這裡只處理「遊戲進行中」的離線（例如切回前景）。
	if not is_inside_tree():
		return
	# 啟動階段（尚未做過一次性檢查）交給 _maybe_show_offline_reward，
	# 否則同一次結算會被訊號與 deferred 各彈一次。
	if not _offline_popup_checked:
		return
	show_offline_reward(report)


# ============================================================================
# 全域服務（頁面透過 UIBridge 呼叫）
# ============================================================================

## 頁面要開自製彈窗時走這裡，統一掛在 ModalLayer（才會蓋住底部導覽列）。
func show_modal(modal: Control) -> void:
	if modal == null:
		return
	_modal_layer.add_child(modal)


func show_offline_reward(report: Dictionary) -> void:
	# 用新的結算彈窗：分系統列出收益、可雙倍領取、按下領取才真的入庫。
	# 去重：場景初始化與視窗聚焦可能各觸發一次，這裡只允許一個離線彈窗。
	if _modal_layer == null:
		return
	for child: Node in _modal_layer.get_children():
		if child is OfflineRewardPopup:
			return
	var popup := OfflineRewardPopup.new()
	popup.setup(report)
	_modal_layer.add_child(popup)


func _maybe_show_offline_reward() -> void:
	# 鎖定防呆：_ready 的 deferred 呼叫與後續訊號只能跑一次。
	if _offline_popup_checked:
		return
	_offline_popup_checked = true
	if _gm == null or not _gm.has_method("take_offline_report"):
		return

	var report: Dictionary = _gm.call("take_offline_report") as Dictionary
	if report.is_empty():
		return

	var min_seconds := 60
	if _gm != null and _gm.get("offline_min_seconds_to_show") != null:
		min_seconds = int(_gm.get("offline_min_seconds_to_show"))
	if int(report.get("seconds", 0)) < min_seconds:
		# 太短不值得打斷玩家（門檻由 data/offline_config.json 決定）
		return

	show_offline_reward(report)


## 獎勵膠囊：固定在畫面上方，新獎勵合併進同一顆並延長停留。
var _reward_capsule: Control = null


func show_reward(text: String, color: Color = UIStyle.MINT) -> void:
	if _reward_capsule == null or not is_instance_valid(_reward_capsule):
		_reward_capsule = load("res://scripts/ui/shared/RewardCapsule.gd").new()
		_reward_capsule.set_anchors_preset(Control.PRESET_TOP_WIDE)
		_reward_capsule.offset_top = 180.0
		_reward_capsule.offset_left = 80.0
		_reward_capsule.offset_right = -80.0
		_reward_capsule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_reward_capsule)
	_reward_capsule.call("add_reward", text, color)


func show_toast(text: String, duration: float = 1.8) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.visible = true
	_toast_timer = duration


## 關掉目前的戰鬥結算彈窗（掃蕩體力不足時用）。
## 只關 BattleResultModal，不能整層清空——離線獎勵等彈窗不該被牽連。
func dismiss_result_modal() -> void:
	if _modal_layer == null:
		return
	for child: Node in _modal_layer.get_children():
		if child is BattleResultModal:
			child.queue_free()


## 畫面中央的紅色警示飄字（比 toast 更難忽略，且不會被彈窗蓋住）。
func show_center_warning(text: String) -> void:
	var center := Vector2(get_viewport_rect().size * 0.5)
	FloatText.spawn(self, center, text, UIStyle.CORAL, 60, 140.0, 1.6)


func show_battle_result(
	title: String,
	lines: Array,
	tone: String = "win",
	action_label: String = "",
	action: Callable = Callable()
) -> void:
	var modal := BattleResultModal.new()
	modal.setup(title, lines, tone, action_label, action)
	_modal_layer.add_child(modal)


## 戰鬥動畫：蓋滿整個畫面播完，播完才呼叫 on_finished（通常接結果摘要）。
## 放在 UIRoot 而不是頁面裡：動畫要蓋住底部導覽與右上圓鍵，
## 只有 ModalLayer 在它們之上（見 _build_layout 的 move_child）。
func show_battle_view(
	stage_name: String,
	enemy_list: Array,
	result: Dictionary,
	on_finished: Callable = Callable()
) -> Control:
	var view: Control = BattleViewScript.new()
	view.call("setup", stage_name, enemy_list, result)
	view.connect("finished", func() -> void:
		if on_finished.is_valid():
			on_finished.call()
	)
	_modal_layer.add_child(view)
	return view


## 任務 6-3：類弓箭傳說手動戰鬥（BattleField 實體場地）。
## 與 show_battle_view 的差別：那支只是重播結算事件，這支是真的在玩——
## 拖曳搖桿移動、放開自動射擊，打完（或被離開）才回呼 on_finished。
## 結果沿用同一條戰報流程，所以呼叫端不必分辨是哪一種戰鬥。
func show_manual_battle(
	stage_name: String,
	stage_id: String,
	on_finished: Callable = Callable()
) -> Control:
	var view: Control = ManualBattleViewScript.new()
	view.call("setup", stage_name, stage_id)
	view.connect("finished", func(cleared: bool) -> void:
		if on_finished.is_valid():
			on_finished.call(cleared)
	)
	_modal_layer.add_child(view)
	return view
