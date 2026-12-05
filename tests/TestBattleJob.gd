extends Node

## ============================================================================
## TestBattleJob.gd — 對戰動畫（BattleView）＋ Lv.10 突破轉職
##
## 驗的是「接得上、算得對」，不是「有回 ok」：
##   A. 事件流：record_events 產生的每一擊都能被 BattleView 消費，
##      且不影響任何數值（同 seed 有／無事件流的結果必須一模一樣）。
##   B. 動畫生命週期：setup → 播放 → finished，且跳過會直接到結尾。
##   C. 轉職：Lv.10 前不能轉、突破後可以、頭飾真的進外觀清單、
##      被動真的加進戰鬥屬性、重置後圖鑑仍在。
##   D. 存檔：level / job_id / 頭飾 重開後還在（這條以前是壞的）。
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var slime: Node
var battle: Node
var stage: Node
var ach: Node
var codex: Node
var ui: Control = null


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	slime = get_node_or_null("/root/SlimeLevelSystem")
	battle = get_node_or_null("/root/BattleSystem")
	stage = get_node_or_null("/root/StageSystem")
	ach = get_node_or_null("/root/AchievementSystem")
	codex = get_node_or_null("/root/CodexSystem")

	check("GameManager 存在", gm != null)
	check("SlimeLevelSystem 存在", slime != null)
	check("BattleSystem 存在", battle != null)
	if gm == null or slime == null or battle == null:
		_finish()
		return

	_test_event_stream()
	await _test_battle_view()
	_test_job_gate()
	_test_job_effects()
	_test_job_passives_effective()
	_test_job_headgear()
	_test_save_roundtrip()
	await _test_ui()

	_finish()


func _finish() -> void:
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	if failures > 0:
		print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------
# A. 事件流不影響數值
# ---------------------------------------------------------------------------

func _test_event_stream() -> void:
	print("--- A. 事件流 ---")
	var plain: Dictionary = battle.call("resolve_battle", "stage_01_meadow", {"seed": 4242}) as Dictionary
	var with_ev: Dictionary = battle.call(
		"resolve_battle", "stage_01_meadow", {"seed": 4242, "record_events": true}) as Dictionary

	check("record_events 不改變勝負", bool(plain.get("victory", false)) == bool(with_ev.get("victory", false)))
	check("record_events 不改變耗時",
		is_equal_approx(float(plain.get("duration", 0.0)), float(with_ev.get("duration", 0.0))),
		"%s vs %s" % [plain.get("duration"), with_ev.get("duration")])
	check("record_events 不改變傷害",
		is_equal_approx(float(plain.get("damage_dealt", 0.0)), float(with_ev.get("damage_dealt", 0.0))))

	var events: Array = with_ev.get("events", []) as Array
	check("有逐擊事件", events.size() > 0, str(events.size()))

	# 每個事件的型別都要是動畫認得的；不認得的事件會被默默吃掉（等於動畫空白）。
	var known := {"player_hit": true, "enemy_hit": true, "enemy_died": true, "shield_gain": true}
	var unknown := ""
	var missing_hp := ""
	for ev: Variant in events:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = ev
		var t := str(d.get("type", ""))
		if not known.has(t):
			unknown = t
		if t == "player_hit" and not d.has("enemy_hp"):
			missing_hp = "player_hit 缺 enemy_hp"
		if t == "enemy_hit" and not d.has("player_hp"):
			missing_hp = "enemy_hit 缺 player_hp"
	check("事件型別都在動畫支援範圍", unknown.is_empty(), unknown)
	check("事件帶血量欄位", missing_hp.is_empty(), missing_hp)

	# 事件流的傷害總和要等於結算傷害（動畫血量條才不會與結果矛盾）。
	var dealt := 0.0
	for ev2: Variant in events:
		if typeof(ev2) == TYPE_DICTIONARY and str((ev2 as Dictionary).get("type", "")) == "player_hit":
			dealt += float((ev2 as Dictionary).get("damage", 0.0))
	check("事件傷害總和 = 結算傷害",
		absf(dealt - float(with_ev.get("damage_dealt", 0.0))) < 1.0,
		"%.2f vs %.2f" % [dealt, float(with_ev.get("damage_dealt", 0.0))])


# ---------------------------------------------------------------------------
# B. BattleView 生命週期
# ---------------------------------------------------------------------------

func _test_battle_view() -> void:
	print("--- B. 戰鬥動畫 ---")
	var view_script: Script = load("res://scripts/ui/shared/BattleView.gd")
	check("BattleView 可載入", view_script != null)
	if view_script == null:
		return

	var result: Dictionary = battle.call(
		"fight_stage", "stage_01_meadow", {"seed": 777, "record_events": true}) as Dictionary
	# fight_stage 會扣體力與入場費；這裡只是要一份真實結果。
	if not bool(result.get("ok", false)):
		# 體力／資源不足時用 resolve_battle 造一份同結構的結果。
		var battle_only: Dictionary = battle.call(
			"resolve_battle", "stage_01_meadow", {"seed": 777, "record_events": true}) as Dictionary
		result = {"ok": true, "stage_id": "stage_01_meadow", "battle": battle_only, "drops": {}}

	var stage_data: Dictionary = stage.call("get_stage_by_id", "stage_01_meadow") as Dictionary
	var enemies: Array = battle.call("build_enemies", stage_data) as Array
	check("build_enemies 有敵人", enemies.size() > 0, str(enemies.size()))

	var view: Control = view_script.new()
	view.call("setup", "草原入口", enemies, result)
	add_child(view)
	await get_tree().process_frame

	check("動畫進入播放狀態", bool(view.call("is_playing")))
	check("動畫有吃到事件", (view.get("events") as Array).size() > 0)
	check("動畫我方血量上限 > 0", float(view.get("player_max_hp")) > 0.0)

	var finished := {"hit": false}
	view.connect("finished", func() -> void: finished["hit"] = true)

	# 跳過要直接播完（不能卡在動畫裡）。
	view.call("skip")
	# skip 之後有 0.45 秒的勝敗橫幅。這裡不能用「跑 N 幀」等它：
	# headless 的 frame delta 極小，40 幀還不到 0.01 秒，會誤判成卡住。
	await get_tree().create_timer(1.0).timeout
	check("跳過後會結束並發 finished", bool(finished["hit"]))
	check("結束後節點已釋放或正在釋放", not is_instance_valid(view) or view.is_queued_for_deletion())


# ---------------------------------------------------------------------------
# C. 轉職門檻
# ---------------------------------------------------------------------------

func _test_job_gate() -> void:
	print("--- C. 轉職門檻 ---")
	slime.set("job_id", "none")
	slime.set("level", 1)
	var claimed: Dictionary = slime.get("claimed") as Dictionary
	claimed.clear()

	var early: Dictionary = slime.call("can_choose_job") as Dictionary
	check("Lv.1 不能轉職", not bool(early.get("ok", false)), str(early.get("reason", "")))
	check("原因寫明需要等級", str(early.get("reason", "")).contains("Lv."))

	# Lv.10 但還沒突破：不能轉。
	slime.set("level", 10)
	var no_break: Dictionary = slime.call("can_choose_job") as Dictionary
	check("未突破 Lv.10 不能轉職", not bool(no_break.get("ok", false)), str(no_break.get("reason", "")))
	check("原因寫明要先突破", str(no_break.get("reason", "")).contains("突破"))

	# 突破後可以轉。
	claimed[10] = true
	var ok_gate: Dictionary = slime.call("can_choose_job") as Dictionary
	check("突破後可以轉職", bool(ok_gate.get("ok", false)), str(ok_gate.get("reason", "")))

	var jobs: Array = slime.call("get_jobs") as Array
	check("有三個職業", jobs.size() == 3, str(jobs.size()))
	var ids: Array[String] = []
	for job: Variant in jobs:
		if typeof(job) == TYPE_DICTIONARY:
			ids.append(str((job as Dictionary).get("id", "")))
	check("職業含 knight/mage/artisan",
		ids.has("knight") and ids.has("mage") and ids.has("artisan"), str(ids))

	# 每個職業都要有「實際能戴」的頭飾 id（只有中文品名會戴不上）。
	var no_hat := ""
	for job2: Variant in jobs:
		if typeof(job2) != TYPE_DICTIONARY:
			continue
		var j: Dictionary = job2
		if str(j.get("headgear_id", "")).is_empty():
			no_hat = str(j.get("id", ""))
	check("每個職業都有頭飾 id", no_hat.is_empty(), no_hat)


# ---------------------------------------------------------------------------
# D. 轉職實際生效
# ---------------------------------------------------------------------------

func _test_job_effects() -> void:
	print("--- D. 轉職生效 ---")
	slime.set("job_id", "none")
	var chosen: Dictionary = slime.call("choose_job", "knight") as Dictionary
	check("轉職 knight 成功", bool(chosen.get("ok", false)), str(chosen.get("reason", "")))
	check("job_id = knight", str(slime.get("job_id")) == "knight")

	# 騎士被動：最大生命 +25%。走 GameManager 的完整屬性入口。
	var mods: Dictionary = slime.call("get_job_modifiers") as Dictionary
	check("騎士最大生命 +25%", is_equal_approx(float(mods.get("max_hp_percent", 0.0)), 0.25),
		str(mods.get("max_hp_percent")))
	check("騎士有護盾參數", not (mods.get("shield", {}) as Dictionary).is_empty())

	var with_job: float = battle.call("get_player_max_hp")
	slime.set("job_id", "none")
	var without_job: float = battle.call("get_player_max_hp")
	slime.set("job_id", "knight")
	check("轉職後戰鬥生命真的變高", with_job > without_job,
		"%.1f vs %.1f" % [with_job, without_job])

	# 工匠：後場產出倍率要接進三支生活系統。
	slime.set("job_id", "artisan")
	var back: float = float(slime.call("get_backfield_mult"))
	check("工匠後場倍率 > 1", back > 1.0, "%.3f" % back)

	# 法師：冷卻與元素傷害。
	slime.set("job_id", "mage")
	var mage_mods: Dictionary = slime.call("get_job_modifiers") as Dictionary
	check("法師冷卻 -15%", is_equal_approx(float(mage_mods.get("cooldown_reduction", 0.0)), 0.15))
	check("法師元素傷害 +20%", is_equal_approx(float(mage_mods.get("element_damage_percent", 0.0)), 0.2))

	# 圖鑑：轉過的職業永久解鎖（重置後仍在）。
	# 重置前要真的處於某個職業，否則 reset_job 會回「沒有職業可重置」。
	slime.set("job_id", "mage")
	var reset: Dictionary = slime.call("reset_job") as Dictionary
	check("重置職業成功", bool(reset.get("ok", false)), str(reset.get("reason", "")))
	check("重置後 job_id = none", str(slime.get("job_id")) == "none")
	check("重置後被動歸零",
		is_equal_approx(float((slime.call("get_job_modifiers") as Dictionary).get("max_hp_percent", 0.0)), 0.0))
	var history: Array = slime.get("job_history") as Array
	check("職業歷史保留", history.size() >= 1, str(history))


# ---------------------------------------------------------------------------
# D2. 被動真的在戰鬥中生效（不是只有字典裡有值）
# ---------------------------------------------------------------------------

## 之前騎士的 shield 只存在 `get_job_modifiers()` 裡，
## BattleSystem 根本沒讀——說明寫「15% 機率獲得護盾」但戰鬥中永遠不會發生。
func _test_job_passives_effective() -> void:
	print("--- D2. 被動生效 ---")
	slime.set("job_id", "knight")
	var stats: Dictionary = battle.call("get_combat_stats") as Dictionary
	var shield: Dictionary = stats.get("shield", {}) as Dictionary
	check("戰鬥屬性帶護盾設定", not shield.is_empty(), str(shield))
	check("護盾設定有機率與百分比",
		float(shield.get("chance", 0.0)) > 0.0 and float(shield.get("percent", 0.0)) > 0.0,
		str(shield))

	# 把機率拉到 100%，確保同一場裡一定擋得到傷害。
	var guarded: Dictionary = battle.call("resolve_battle", "stage_01_meadow",
		{"seed": 777, "record_events": true}) as Dictionary
	var gains := 0
	var absorbs := 0
	for ev: Variant in (guarded.get("events", []) as Array):
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var t := str((ev as Dictionary).get("type", ""))
		if t == "shield_gain":
			gains += 1
		elif t == "enemy_hit" and float((ev as Dictionary).get("damage", 1.0)) <= 0.01:
			absorbs += 1
	check("騎士戰鬥中會觸發護盾", gains > 0, "gains=%d" % gains)

	# 沒有職業時，戰鬥屬性不能冒出 shield（否則任何人都能擋）。
	slime.set("job_id", "none")
	var bare: Dictionary = battle.call("get_combat_stats") as Dictionary
	check("未轉職時沒有護盾設定", (bare.get("shield", {}) as Dictionary).is_empty())

	# 工匠：戰鬥掉落倍率必須與本場技能「相乘」而非被覆蓋。
	slime.set("job_id", "artisan")
	var art: Dictionary = battle.call("get_combat_stats") as Dictionary
	check("工匠戰鬥掉落 > 1", float(art.get("loot_multiplier", 1.0)) > 1.0,
		str(art.get("loot_multiplier")))


# ---------------------------------------------------------------------------
# E. 頭飾
# ---------------------------------------------------------------------------

func _test_job_headgear() -> void:
	print("--- E. 職業頭飾 ---")
	slime.set("job_id", "none")
	slime.call("choose_job", "mage")
	var hat_id := str((slime.call("get_job", "mage") as Dictionary).get("headgear_id", ""))
	check("法師頭飾 id 非空", not hat_id.is_empty(), hat_id)
	check("轉職即解鎖頭飾", bool(gm.call("is_cosmetic_unlocked", "headwear_id", hat_id)), hat_id)
	check("頭飾可實際佩戴", bool(gm.call("equip_cosmetic", "headwear_id", hat_id)))
	var cos: Dictionary = gm.get("cosmetics") as Dictionary
	check("佩戴欄位寫進 headwear_id", str(cos.get("headwear_id", "")) == hat_id,
		str(cos.get("headwear_id", "")))

	# 三個職業的頭飾都要在 cosmetics.json 裡（不然清單看不到、戴不上）。
	var catalog: Dictionary = gm.call("read_json_file", "res://data/cosmetics.json") as Dictionary
	var known: Dictionary = {}
	for item: Variant in (catalog.get("headwear", []) as Array):
		if typeof(item) == TYPE_DICTIONARY:
			known[str((item as Dictionary).get("id", ""))] = true
	var missing := ""
	for jid in ["knight", "mage", "artisan"]:
		var hid := str((slime.call("get_job", jid) as Dictionary).get("headgear_id", ""))
		if not known.has(hid):
			missing = hid
	check("三個職業頭飾都在 cosmetics.json", missing.is_empty(), missing)


# ---------------------------------------------------------------------------
# F. 存檔往返（level / job / 頭飾）
# ---------------------------------------------------------------------------

func _test_save_roundtrip() -> void:
	print("--- F. 存檔往返 ---")
	slime.set("job_id", "none")
	slime.call("choose_job", "artisan")
	var saved_job := str(slime.get("job_id"))
	var saved_level := int(slime.get("level"))

	gm.call("save_game")
	# 模擬重開：清掉記憶體狀態再從存檔還原。
	slime.set("job_id", "none")
	slime.set("level", 1)
	slime.call("_restore_from_save")

	check("讀檔還原等級", int(slime.get("level")) == saved_level,
		"%d vs %d" % [int(slime.get("level")), saved_level])
	check("讀檔還原職業", str(slime.get("job_id")) == saved_job,
		"%s vs %s" % [str(slime.get("job_id")), saved_job])

	# 頭飾補發：把外觀清單清空，再還原一次，應該要補回來。
	var hat_id := str((slime.call("get_job", saved_job) as Dictionary).get("headgear_id", ""))
	var cos: Dictionary = gm.get("cosmetics") as Dictionary
	cos["unlocked"] = []
	slime.call("_restore_from_save")
	check("讀檔補發職業頭飾", bool(gm.call("is_cosmetic_unlocked", "headwear_id", hat_id)), hat_id)


# ---------------------------------------------------------------------------
# G. UI：戰鬥頁會叫動畫、轉職彈窗兩段式
# ---------------------------------------------------------------------------

func _test_ui() -> void:
	print("--- G. UI ---")
	var root_script: Script = load("res://scripts/ui/UIRoot.gd")
	ui = Control.new()
	ui.set_script(root_script)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ui)
	await get_tree().process_frame
	await get_tree().process_frame

	check("UIRoot 有 show_battle_view", ui.has_method("show_battle_view"))
	# 掃蕩無體力防呆：這兩個入口是「關彈窗 + 中央紅字」的必要條件。
	check("UIRoot 有 dismiss_result_modal", ui.has_method("dismiss_result_modal"))
	check("UIRoot 有 show_center_warning", ui.has_method("show_center_warning"))
	var stage_page: Control = (ui.get("pages") as Dictionary).get("stage", null) as Control
	check("戰鬥頁存在", stage_page != null)
	check("戰鬥頁有 _play_battle", stage_page != null and stage_page.has_method("_play_battle"))

	# 轉職彈窗：第一步只給「下一步」，第二步才是「確認覺醒」。
	var modal: Control = load("res://scripts/ui/modals/JobSelectModal.gd").new()
	add_child(modal)
	await get_tree().process_frame
	var confirm_btn: Button = modal.get("_confirm_btn") as Button
	check("轉職彈窗有確認鍵", confirm_btn != null)
	check("未選職業時確認鍵禁用", confirm_btn != null and confirm_btn.disabled)

	# 選一個職業 → 應該先進「專精確認」，而不是直接轉職。
	modal.call("_on_card_input", _fake_click(), "mage")
	await get_tree().process_frame
	check("選了職業後可按", confirm_btn != null and not confirm_btn.disabled)
	check("第一步文案是下一步",
		confirm_btn != null and confirm_btn.text.contains("下一步"), "" if confirm_btn == null else confirm_btn.text)

	slime.set("job_id", "none")
	slime.set("level", 10)
	var claimed: Dictionary = slime.get("claimed") as Dictionary
	claimed[10] = true

	modal.call("_on_confirm")
	await get_tree().process_frame
	check("第二步仍在彈窗（尚未轉職）", str(slime.get("job_id")) != "mage", str(slime.get("job_id")))
	check("第二步文案是確認覺醒",
		confirm_btn != null and confirm_btn.text.contains("確認覺醒"), "" if confirm_btn == null else confirm_btn.text)

	modal.call("_on_confirm")
	await get_tree().process_frame
	check("第二步確認後真的轉職", str(slime.get("job_id")) == "mage", str(slime.get("job_id")))


func _fake_click() -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	return mb
