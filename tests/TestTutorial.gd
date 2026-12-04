extends Node

## ============================================================================
## TestTutorial.gd — 階段性新手教學
##
## 驗六件事：
##   1. 步驟順序與資料檔一致，且「一次只開一個系統」
##   2. 導覽鎖：未解鎖頁面 is_page_unlocked=false，且 goto_page 會被擋
##   3. 進度來自各系統的既有計數（不靠 UI 回報）
##   4. 完成後自動推進下一步，並發放愛心幣
##   5. 老存檔一次補完（不會叫老玩家重打第 1 關）
##   6. 圖鑑分頁鎖（教學最後一步才開）
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var tut: Node
var ui: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _finish() -> void:
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	if failures > 0:
		print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	tut = get_node_or_null("/root/TutorialSystem")

	check("GameManager 存在", gm != null)
	check("TutorialSystem 存在", tut != null)
	if gm == null or tut == null:
		_finish()
		return

	_test_config()
	_test_locks()
	_test_progress_drives()
	_test_save_roundtrip()
	_test_veteran_skip()
	_test_old_save_catchup()
	# _test_ui 內有 await：一定要 await，不然 _finish() 會先跑，
	# UI 那一段全部不會被執行（看起來「全綠」其實一項都沒驗）。
	await _test_ui()
	_finish()


# ---------------------------------------------------------------------------
# 1. 設定
# ---------------------------------------------------------------------------

func _test_config() -> void:
	print("--- 設定 ---")
	tut.call("reset_all")
	check("教學啟用", bool(tut.get("enabled")))
	var steps: Array = tut.get("steps") as Array
	check("步驟數 >= 6", steps.size() >= 6, str(steps.size()))

	var first: Dictionary = tut.call("current_step") as Dictionary
	check("第一步是戰鬥", str(first.get("id", "")) == "battle", str(first.get("id", "")))
	check("第一步目標 1 場", int(first.get("target", 0)) == 1)
	check("第一步獎勵是愛心幣",
		int((first.get("reward", {}) as Dictionary).get("heart_coins", 0)) > 0)
	# 金幣只能由戰鬥產出：教學獎勵不得給金幣。
	var no_gold := true
	for step: Dictionary in steps:
		var reward: Dictionary = step.get("reward", {}) as Dictionary
		if int(reward.get("gold", 0)) > 0:
			no_gold = false
	check("教學獎勵不給金幣", no_gold)

	# 每個步驟都要有能實際導到的頁面（不然按了「前往」會卡住）。
	var bad_page := ""
	for step: Dictionary in steps:
		var page := str(step.get("page", ""))
		if page.is_empty():
			bad_page = str(step.get("id", "?"))
	check("每步都有目標頁面", bad_page.is_empty(), bad_page)


# ---------------------------------------------------------------------------
# 2. 導覽鎖
# ---------------------------------------------------------------------------

func _test_locks() -> void:
	print("--- 導覽鎖 ---")
	tut.call("reset_all")
	check("戰鬥頁解鎖（第一步）", bool(tut.call("is_page_unlocked", "stage")))
	check("釣魚頁鎖住", not bool(tut.call("is_page_unlocked", "fish")))
	check("挖礦頁鎖住", not bool(tut.call("is_page_unlocked", "mine")))
	check("烹飪頁鎖住", not bool(tut.call("is_page_unlocked", "cook")))
	check("農場頁鎖住", not bool(tut.call("is_page_unlocked", "homestead")))
	check("爭奪頁鎖住", not bool(tut.call("is_page_unlocked", "territory")))
	check("圖鑑分頁鎖住", not bool(tut.call("is_tab_unlocked", "home", "codex")))
	# 不在教學清單裡的頁面（市集／商店／每日／外觀）不受教學影響。
	check("市集不受教學限制", bool(tut.call("is_page_unlocked", "market")))
	check("每日不受教學限制", bool(tut.call("is_page_unlocked", "daily")))
	check("主頁永遠可進", bool(tut.call("is_page_unlocked", "home")))

	var reason := str(tut.call("lock_reason", "fish"))
	check("鎖住提示提到步驟名", reason.contains("釣魚"), reason)

	# 全部完成後全開。
	tut.call("complete_all")
	var all_open := true
	for page_id in ["stage", "fish", "mine", "cook", "homestead", "territory"]:
		if not bool(tut.call("is_page_unlocked", page_id)):
			all_open = false
	check("完成後全部解鎖", all_open)
	check("完成後圖鑑分頁解鎖", bool(tut.call("is_tab_unlocked", "home", "codex")))
	check("完成後 is_done", bool(tut.call("is_done")))


# ---------------------------------------------------------------------------
# 3. 進度由系統計數驅動
# ---------------------------------------------------------------------------

func _test_progress_drives() -> void:
	print("--- 進度推進 ---")
	tut.call("reset_all")
	gm.inventory["heart_coins"] = 0
	var before := int(gm.inventory.get("heart_coins", 0))

	# 戰鬥：StageSystem 的 total_clears 是唯一真相。
	var stage := get_node_or_null("/root/StageSystem")
	check("StageSystem 存在", stage != null)
	if stage == null:
		return
	stage.set("total_clears", 1)
	tut.call("refresh")
	check("打過 1 場 → 戰鬥步完成",
		bool((tut.get("completed") as Dictionary).get("battle", false)))
	var gained := int(gm.inventory.get("heart_coins", 0)) - before
	check("完成戰鬥步發愛心幣 20", gained == 20, str(gained))

	var cur: Dictionary = tut.call("current_step") as Dictionary
	check("下一步變釣魚", str(cur.get("id", "")) == "fish", str(cur.get("id", "")))
	check("釣魚頁解鎖", bool(tut.call("is_page_unlocked", "fish")))

	# 釣魚：用真實的 get_total_fish_caught。
	var fishing := get_node_or_null("/root/FishingSystem")
	check("FishingSystem 存在", fishing != null)
	if fishing != null:
		fishing.set("total_fish_caught", 1)
		tut.call("refresh")
		check("抓到 1 條 → 釣魚步完成",
			bool((tut.get("completed") as Dictionary).get("fish", false)))
		cur = tut.call("current_step") as Dictionary
		check("下一步變挖礦", str(cur.get("id", "")) == "mine", str(cur.get("id", "")))

	# 挖礦：需要 5 格。
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null:
		var dug: Dictionary = mining.get("dug") as Dictionary
		dug.clear()
		for i in range(4):
			dug[Vector2i(i, 0)] = true
		tut.call("refresh")
		check("挖 4 格還沒完成（需 5）",
			not bool((tut.get("completed") as Dictionary).get("mine", false)))
		var prog: Dictionary = tut.call("current_progress") as Dictionary
		check("進度顯示 4/5", int(prog.get("have", 0)) == 4 and int(prog.get("need", 0)) == 5,
			"%d/%d" % [int(prog.get("have", 0)), int(prog.get("need", 0))])
		dug[Vector2i(4, 0)] = true
		tut.call("refresh")
		check("挖滿 5 格 → 挖礦步完成",
			bool((tut.get("completed") as Dictionary).get("mine", false)))

	# 農場：harvest_total（排在烹飪之前：先有作物才煮得動）。
	var farm := get_node_or_null("/root/HomesteadSystem")
	if farm != null:
		farm.set("harvest_total", 1)
		tut.call("refresh")
		check("收成 1 次 → 農場步完成",
			bool((tut.get("completed") as Dictionary).get("homestead", false)))
		cur = tut.call("current_step") as Dictionary
		check("下一步變烹飪", str(cur.get("id", "")) == "cook", str(cur.get("id", "")))

	# 烹飪：cooked_lifetime。
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null:
		cook.set("cooked_total", 1)
		tut.call("refresh")
		check("煮過 1 道 → 烹飪步完成",
			bool((tut.get("completed") as Dictionary).get("cook", false)))

	# 爭奪：起始 2×2 共 4 格（依地圖生成可能 3～4 格），delta 步驟比的是「再多佔幾塊」。
	var territory := get_node_or_null("/root/TerritorySystem")
	if territory != null:
		var owned := int(territory.call("get_owned_parcel_count"))
		check("爭奪有起始地盤", owned >= 2, str(owned))
		# 先記下起始值（delta 基準），再模擬多佔 1 塊。
		tut.call("refresh")
		check("起始地盤不算完成",
			not bool((tut.get("completed") as Dictionary).get("territory", false)))
		var parcels: Array = territory.get("parcels") as Array
		for p: Variant in parcels:
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var pd: Dictionary = p
			if str(pd.get("owner", "")) != "player" and not bool(pd.get("base", false)) \
				and not bool(pd.get("palace", false)):
				pd["owner"] = "player"
				break
		tut.call("refresh")
		check("多佔 1 塊 → 爭奪步完成",
			bool((tut.get("completed") as Dictionary).get("territory", false)))

	# 圖鑑：unlocked 計數。
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null:
		var unlocked: Dictionary = codex.get("unlocked") as Dictionary
		unlocked.clear()
		unlocked["job:knight"] = true
		unlocked["recipe:recipe_slime_jelly"] = true
		tut.call("refresh")
		check("圖鑑 2 項還沒完成（需 3）",
			not bool((tut.get("completed") as Dictionary).get("codex", false)))
		unlocked["crop:wheat"] = true
		tut.call("refresh")
		check("圖鑑 3 項 → 教學全部完成", bool(tut.call("is_done")))
		check("完成後 current_step 為空", (tut.call("current_step") as Dictionary).is_empty())


# ---------------------------------------------------------------------------
# 4. 存檔往返（教學進度不能因為重開就重來）
# ---------------------------------------------------------------------------

func _test_save_roundtrip() -> void:
	print("--- 存檔往返 ---")
	tut.set("veteran_skip_clears", 0)
	tut.set("_veteran_checked", true)
	tut.call("reset_all")

	var stage := get_node_or_null("/root/StageSystem")
	if stage == null:
		return
	stage.set("total_clears", 1)
	tut.call("refresh")
	var before_done: Dictionary = (tut.get("completed") as Dictionary).duplicate()
	check("存檔前已完成戰鬥步", bool(before_done.get("battle", false)))

	gm.call("save_game")
	var section: Dictionary = gm.call("get_save_section", "tutorial") as Dictionary
	check("存檔寫入 tutorial 區塊", not section.is_empty())
	var saved: Dictionary = section.get("completed", {}) as Dictionary
	check("存檔包含已完成步驟", bool(saved.get("battle", false)))

	# 模擬重開：清掉記憶體狀態再從存檔還原。
	tut.set("completed", {})
	tut.set("baselines", {})
	tut.set("intro_seen", false)
	tut.call("_restore_from_save")
	var after_done: Dictionary = tut.get("completed") as Dictionary
	check("讀檔還原已完成步驟", bool(after_done.get("battle", false)))
	check("讀檔後不會回到第一步",
		str((tut.call("current_step") as Dictionary).get("id", "")) != "battle",
		str((tut.call("current_step") as Dictionary).get("id", "")))

	# 開場說明也耍存：不然每次重開都跳一次。
	tut.call("mark_intro_seen")
	gm.call("save_game")
	section = gm.call("get_save_section", "tutorial") as Dictionary
	check("開場說明已記錄", bool(section.get("intro_seen", false)))


func _reset_counters() -> void:
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null:
		stage.set("total_clears", 0)
		stage.set("highest_cleared", -1)
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		fishing.set("total_fish_caught", 0)
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null:
		(mining.get("dug") as Dictionary).clear()
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null:
		cook.set("cooked_total", 0)
	var farm := get_node_or_null("/root/HomesteadSystem")
	if farm != null:
		farm.set("harvest_total", 0)
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null:
		(codex.get("unlocked") as Dictionary).clear()


# ---------------------------------------------------------------------------
# 5. 老帳號直接跳過
# ---------------------------------------------------------------------------

func _test_veteran_skip() -> void:
	print("--- 老帳號跳過 ---")
	tut.set("veteran_skip_clears", 3)
	tut.call("reset_all")
	tut.set("_veteran_checked", false)
	var stage := get_node_or_null("/root/StageSystem")
	if stage == null:
		return
	stage.set("total_clears", 30)
	tut.call("refresh")
	check("老帳號直接視為完成", bool(tut.call("is_done")))
	check("老帳號不跳開場說明", not bool(tut.call("should_show_intro")))
	check("老帳號全部頁面解鎖", bool(tut.call("is_page_unlocked", "territory")))

	# 新帳號不能被跳過。
	tut.call("reset_all")
	tut.set("_veteran_checked", false)
	stage.set("total_clears", 0)
	tut.call("refresh")
	check("新帳號不會被跳過", not bool(tut.call("is_done")))
	tut.set("veteran_skip_clears", 0)
	tut.set("_veteran_checked", true)


# ---------------------------------------------------------------------------
# 6. 老存檔一次補完
# ---------------------------------------------------------------------------

func _test_old_save_catchup() -> void:
	print("--- 老存檔補完 ---")
	tut.call("reset_all")
	gm.inventory["heart_coins"] = 0

	# 模擬一個已經玩很久的帳號：所有計數都遠超門檻。
	# 注意：老帳號規則會在第一次 refresh 就整段跳過，所以這裡先關掉它。
	tut.set("veteran_skip_clears", 0)
	tut.set("_veteran_checked", true)
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null:
		stage.set("total_clears", 40)
	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null:
		fishing.set("total_fish_caught", 300)
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null:
		(mining.get("dug") as Dictionary).clear()
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null:
		cook.set("cooked_total", 25)
	var farm := get_node_or_null("/root/HomesteadSystem")
	if farm != null:
		farm.set("harvest_total", 60)
	var territory := get_node_or_null("/root/TerritorySystem")
	if territory != null:
		var parcels: Array = territory.get("parcels") as Array
		var gave := 0
		for p: Variant in parcels:
			if gave >= 3:
				break
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var pd: Dictionary = p
			if str(pd.get("owner", "")) != "player" and not bool(pd.get("base", false)) \
				and not bool(pd.get("palace", false)):
				pd["owner"] = "player"
				gave += 1
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null:
		var unlocked: Dictionary = codex.get("unlocked") as Dictionary
		unlocked.clear()
		for i in range(6):
			unlocked["test:%d" % i] = true

	tut.call("refresh")
	var done: Dictionary = tut.get("completed") as Dictionary
	# 挖礦那步沒有真的挖格（dug 清空），所以會停在 mine。
	check("老存檔自動補完戰鬥", bool(done.get("battle", false)))
	check("老存檔自動補完釣魚", bool(done.get("fish", false)))
	check("老存檔停在第一個未達標的步驟",
		str((tut.call("current_step") as Dictionary).get("id", "")) == "mine",
		str((tut.call("current_step") as Dictionary).get("id", "")))

	# 補完的步驟獎勵要真的發（不是只打勾）。
	var hearts := int(gm.inventory.get("heart_coins", 0))
	check("補完有發獎勵（20+20）", hearts >= 40, str(hearts))


# ---------------------------------------------------------------------------
# 5. UI
# ---------------------------------------------------------------------------

func _test_ui() -> void:
	print("--- UI ---")
	tut.set("veteran_skip_clears", 0)
	tut.set("_veteran_checked", true)
	tut.call("reset_all")
	gm.inventory["heart_coins"] = 0
	# 前面的測試把各系統計數推高了；UI 測試要從零開始，
	# 不然一 reset 就會直接跳到後面好幾步。
	_reset_counters()

	var root_script: Script = load("res://scripts/ui/UIRoot.gd")
	ui = Control.new()
	ui.set_script(root_script)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ui)
	await get_tree().process_frame
	await get_tree().process_frame

	var pages: Dictionary = ui.get("pages") as Dictionary
	check("UIRoot 建出頁面", pages.has("home") and pages.has("stage"))

	var nav_buttons: Dictionary = ui.get("nav_buttons") as Dictionary
	var fish_btn: Button = nav_buttons.get("fish", null) as Button
	check("釣魚導覽鍵存在", fish_btn != null)
	check("釣魚導覽鍵顯示鎖", fish_btn != null and fish_btn.text.contains("鎖"),
		"" if fish_btn == null else fish_btn.text)
	var stage_btn: Button = nav_buttons.get("stage", null) as Button
	check("戰鬥導覽鍵沒鎖", stage_btn != null and not stage_btn.text.contains("鎖"),
		"" if stage_btn == null else stage_btn.text)

	# 從側門 goto_page 也要被擋。
	ui.call("goto_page", "fish")
	check("goto_page 被教學擋下", str(ui.get("current_page")) == "home", str(ui.get("current_page")))

	# 主頁引導卡：教學中要看得到，且顯示第一步。
	# pages["home"] 是 hub（TabbedHub 外框），引導卡在內層的 home 分頁上。
	var hub: Control = pages.get("home", null) as Control
	check("主頁 hub 存在", hub != null)
	var home: Control = null
	if hub != null and hub.has_method("tab_page"):
		home = hub.call("tab_page", "home") as Control
	check("主頁分頁存在", home != null)
	var card: Control = home.get("_tutorial_card") as Control if home != null else null
	check("引導卡存在", card != null)
	check("引導卡可見", card != null and card.visible)

	# 完成戰鬥 → 引導卡換成釣魚。
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null:
		stage.set("total_clears", 1)
	tut.call("refresh")
	await get_tree().process_frame
	var title_label: Label = card.get("_title") as Label if card != null else null
	check("引導卡換成釣魚", title_label != null and title_label.text.contains("釣魚"),
		"" if title_label == null else title_label.text)

	# 引導卡的「前往」要真的導到該步的頁面（此時是釣魚）。
	var step_now: Dictionary = tut.call("current_step") as Dictionary
	home.call("_on_tutorial_action", step_now)
	await get_tree().process_frame
	check("引導卡前往鍵導到釣魚頁", str(ui.get("current_page")) == "fish",
		str(ui.get("current_page")))
	ui.call("_show_page", "home")
	await get_tree().process_frame

	# 完成全部 → 引導卡隱藏、下一步推薦卡接手。
	tut.call("complete_all")
	tut.emit_signal("tutorial_changed")
	await get_tree().process_frame
	check("全部完成後引導卡隱藏", card != null and not card.visible)
	var next_card: Control = home.get("_next_card") as Control if home != null else null
	check("下一步推薦卡接手", next_card != null and next_card.visible)

	# 圖鑑分頁：鎖住時切不過去，解鎖後可以。
	tut.call("reset_all")
	ui.call("_show_page", "home")
	check("hub 有 show_tab", hub != null and hub.has_method("show_tab"))
	if hub != null and hub.has_method("show_tab"):
		hub.call("show_tab", "codex")
		check("圖鑑分頁被鎖住", str(hub.call("current_tab")) != "codex",
			str(hub.call("current_tab")))
		tut.call("complete_all")
		hub.call("show_tab", "codex")
		check("解鎖後可切到圖鑑", str(hub.call("current_tab")) == "codex",
			str(hub.call("current_tab")))
