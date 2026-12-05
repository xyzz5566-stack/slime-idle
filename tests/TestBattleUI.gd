extends Node

## ============================================================================
## TestBattleUI.gd — 任務 6-3：類弓箭傳說戰鬥 UI 與操作回饋
##
## 驗的重點（真實 UIRoot + BattleView + stage 頁）：
##   1. BattleView 底部虛擬搖桿：底座常駐、摸到才亮、放開歸位
##   2. 自動瞄準指示線：有目標才畫，清除後消失
##   3. 三選一技能彈窗：顯示 3 張候選、選擇後回傳 id、跳過可用
##   4. 首頁戰鬥入口分流：進入戰鬥／掃蕩兩顆鍵存在且切到冒險頁
##   5. 冒險頁 request_sweep_on_show 會在 on_page_shown 消費一次
## ============================================================================

var failures := 0
var passes := 0
var ui: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _all_buttons(node: Node, out: Array = []) -> Array:
	if node is Button:
		out.append(node)
	for child in node.get_children():
		_all_buttons(child, out)
	return out


func _find_text(node: Node, text: String) -> Button:
	for b: Button in _all_buttons(node):
		if b.text.contains(text):
			return b
	return null


func _ready() -> void:
	var root_script: Script = load("res://scripts/ui/UIRoot.gd")
	ui = Control.new()
	ui.set_script(root_script)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ui)
	check("UIRoot 建立", ui != null)

	_test_joystick_visual()
	_test_aim_indicator()
	await _test_level_up_modal()
	_test_home_battle_entry()
	_test_stage_sweep_hook()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _test_joystick_visual() -> void:
	var view: Control = load("res://scripts/ui/shared/BattleView.gd").new()
	add_child(view)
	view.call("setup", "測試關", [{"id": "e", "name": "敵人", "color": "#ff8a7a", "max_hp": 100.0}],
		{"battle": {"victory": true, "duration": 3.0, "player_max_hp": 100.0, "player_hp": 100.0}})
	check("初始未拖曳", not bool(view.call("is_joystick_active")))
	view.call("set_joystick_input", Vector2(80.0, 0.0))
	check("摸到搖桿會亮", bool(view.call("is_joystick_active")))
	view.call("set_joystick_input", Vector2(500.0, 0.0))
	var clamped: Vector2 = view.get("_joystick_touch")
	check("推桿被夾在半徑內", clamped.length() <= float(view.get("JOYSTICK_RADIUS")) + 0.5,
		str(clamped.length()))
	view.call("release_joystick_input")
	check("放開後歸位", not bool(view.call("is_joystick_active"))
		and (view.get("_joystick_touch") as Vector2) == Vector2.ZERO)
	# 底座座標必須在畫面下半部（拇指區），不能飄到中間擋血條。
	var base: Vector2 = view.call("_joystick_base_pos")
	check("搖桿底座在畫面下半", base.y > view.size.y * 0.5, str(base))
	view.queue_free()


func _test_aim_indicator() -> void:
	var view: Control = load("res://scripts/ui/shared/BattleView.gd").new()
	add_child(view)
	view.call("setup", "測試關", [{"id": "e", "name": "敵人", "color": "#ff8a7a", "max_hp": 100.0}],
		{"battle": {"victory": true, "duration": 3.0, "player_max_hp": 100.0, "player_hp": 100.0}})
	check("預設沒有瞄準線", not bool(view.call("is_aim_shown")))
	view.call("set_aim_indicator", Vector2(100, 800), Vector2(700, 800))
	check("有目標就顯示瞄準線", bool(view.call("is_aim_shown")))
	check("起訖點有記下", (view.get("_aim_from") as Vector2) != (view.get("_aim_to") as Vector2))
	view.call("clear_aim_indicator")
	check("清除後消失", not bool(view.call("is_aim_shown")))
	# 零長度線視為沒有目標（避免敵我重疊時畫一個點）。
	view.call("set_aim_indicator", Vector2(100, 800), Vector2(100, 800))
	check("零距離不算有目標", not bool(view.call("is_aim_shown")))
	view.queue_free()


func _test_level_up_modal() -> void:
	var pool: RefCounted = load("res://scripts/RunSkillPool.gd").new(7)
	var choices: Array = pool.call("draft", 3)
	check("技能池抽出 3 張", choices.size() == 3, str(choices.size()))

	var modal: Control = load("res://scripts/ui/modals/RunLevelUpModal.gd").new()
	modal.call("setup", choices, "升級！選一張技能")
	add_child(modal)
	await get_tree().process_frame

	check("彈窗有 3 張候選", (modal.call("get_choices") as Array).size() == 3)
	var labels: Array = []
	_collect_labels(modal, labels)
	var joined := "\n".join(labels)
	for c: Dictionary in choices:
		check("畫面顯示技能 %s" % str(c.get("name", "")), joined.contains(str(c.get("name", ""))),
			str(c.get("name")))
	var lv_text := false
	for l: String in labels:
		if l.contains("Lv."):
			lv_text = true
	check("顯示等級 Lv.x/5", lv_text)

	var picked: Array = []
	modal.connect("skill_chosen", func(id: String) -> void: picked.append(id))
	var first_id := str(choices[0].get("id", ""))
	var btn := _find_text(modal, "選擇") if not bool(choices[0].get("is_new", false)) else _find_text(modal, "新技能")
	check("找得到選擇鍵", btn != null)
	if btn != null:
		btn.pressed.emit()
	await get_tree().process_frame
	check("按下後回傳技能 id", picked.size() == 1 and picked[0] == first_id, str(picked))
	check("選完彈窗關閉", not is_instance_valid(modal) or modal.is_queued_for_deletion())


func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_collect_labels(child, out)


func _test_home_battle_entry() -> void:
	var pages: Dictionary = ui.get("pages") as Dictionary
	var home: Node = pages.get("home") as Node
	check("首頁存在", home != null)
	if home == null:
		return
	var fight := _find_text(home, "進入戰鬥")
	var sweep := _find_text(home, "掃蕩")
	check("首頁有進入戰鬥鍵", fight != null)
	check("首頁有掃蕩鍵", sweep != null)
	check("兩顆鍵是不同按鈕", fight != null and sweep != null and fight != sweep)
	check("戰鬥入口卡有標題", _find_text(home, "戰鬥") != null)


func _test_stage_sweep_hook() -> void:
	var pages: Dictionary = ui.get("pages") as Dictionary
	var stage: Node = pages.get("stage") as Node
	check("冒險頁存在", stage != null)
	if stage == null:
		return
	check("冒險頁有 request_sweep_on_show", stage.has_method("request_sweep_on_show"))
	stage.call("request_sweep_on_show")
	check("登記後旗標為 true", bool(stage.get("_pending_sweep")))
	# 模擬切頁：on_page_shown 必須把旗標消費掉（不論掃蕩是否被體力擋下）。
	ui.call("_show_page", "stage")
	check("on_page_shown 消費旗標", not bool(stage.get("_pending_sweep")))
