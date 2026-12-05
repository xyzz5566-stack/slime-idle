extends Node

## 把 UIRoot 實際渲染後截圖，用來肉眼檢查版面（headless 測不到「醜」）。
## 執行：godot --path . --headless -- --shot=/tmp/home.png --page=home
## 注意：headless 沒有真正的 renderer，需用 --display-driver dummy + 手動 viewport。
## 因此這裡改用「非 headless + xvfb」執行；此檔只在有顯示環境時有效。

var target_page := "home"
var target_tab := ""
var _scroll_to := ""
var _level := 0
var _res_arg := ""
var out_path := "/tmp/shot.png"
var _confirm_arg := ""
var _picker_arg := ""   ## --picker=N：開選關彈窗並停在第 N 張卡
var _modal_arg := ""    ## --modal=mining_help|fishing_help：開對應的 ? 說明彈窗
var _feed_arg := ""
var _recipe_level := 0
var _cooked_arg := ""
var _jobach_arg := ""
var _jobach_anchor := ""   ## --jobach=demo：解鎖職業里程碑成就，驗證領取鍵
var _badges_arg := ""    ## --badges=demo：解鎖並裝備幾枚徽章，驗證展示槽與排行榜小圓片
var _stock_arg := ""     ## --stock=id:count,...：塞料理庫存，驗證食物欄
var _drain_arg := ""
var _codex_arg := ""   ## --codex=jobs,knight|all：預先解鎖圖鑑條目
var _jump_arg := ""      ## --jump=recipe_id：模擬「前往製作」跳轉（驗高亮與解鎖說明）
var _tut_arg := ""       ## --tut=step_id|done|off：把教學推進到指定步驟（截圖用）
var ui: Control = null


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--page="):
			target_page = arg.substr(7)
		elif arg.begins_with("--shot="):
			out_path = arg.substr(7)
		elif arg.begins_with("--tab="):
			target_tab = arg.substr(6)
		elif arg.begins_with("--stats="):
			_apply_stats(arg.substr(8))
		elif arg.begins_with("--progress="):
			_apply_progress(int(arg.substr(11)))
		elif arg.begins_with("--scroll="):
			_scroll_to = arg.substr(9)
		elif arg.begins_with("--res="):
			_res_arg = arg.substr(6)
		elif arg.begins_with("--level="):
			_level = arg.substr(8).to_int()
		elif arg.begins_with("--confirm="):
			_confirm_arg = arg.substr(10)
		elif arg.begins_with("--cooked="):
			_cooked_arg = arg.substr(9)
		elif arg.begins_with("--recipe-level="):
			_recipe_level = arg.substr(15).to_int()
		elif arg.begins_with("--feed="):
			_feed_arg = arg.substr(7)
		elif arg.begins_with("--used="):
			_apply_used_budget(float(arg.substr(7)))
		elif arg.begins_with("--picker="):
			_picker_arg = arg.substr(9)
		elif arg.begins_with("--modal="):
			_modal_arg = arg.substr(8)
		elif arg.begins_with("--jobach="):
			_jobach_arg = arg.substr(9)
			# --jobach=demo:mid → 捲到中段（驗證 Lv.5 三連那一區）。
			if _jobach_arg.begins_with("demo:"):
				_jobach_anchor = _jobach_arg.substr(5)
				_jobach_arg = "demo"
		elif arg.begins_with("--badges="):
			_badges_arg = arg.substr(9)
		elif arg.begins_with("--stock="):
			_stock_arg = arg.substr(8)
		elif arg.begins_with("--codex="):
			_codex_arg = arg.substr(8)
		elif arg.begins_with("--jump="):
			_jump_arg = arg.substr(7)
		elif arg.begins_with("--drain="):
			_drain_arg = arg.substr(8)
		elif arg.begins_with("--tut="):
			_tut_arg = arg.substr(6)

	# 截圖時不要被離線收益彈窗蓋住版面。
	var gm_node := get_node_or_null("/root/GameManager")
	if gm_node != null:
		gm_node.set("offline_min_seconds_to_show", 99999999)
		if gm_node.has_method("take_offline_report"):
			gm_node.call("take_offline_report")

	# --tut=step_id：把教學推進到指定步驟之前全部完成（截圖用）。
	# done = 全部完成；off = 教學關閉。
	if not _tut_arg.is_empty():
		_apply_tutorial(_tut_arg)

	var root_script: Script = load("res://scripts/ui/UIRoot.gd")
	ui = Control.new()
	ui.set_script(root_script)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ui)

	await get_tree().process_frame
	await get_tree().process_frame
	ui.call("_show_page", target_page)

	# 雙頁模組（掛機／玩法）可指定要看哪一個分頁。
	if not target_tab.is_empty():
		var pages: Dictionary = ui.get("pages")
		if pages.has(target_page):
			var page: Control = pages[target_page]
			if page.has_method("show_tab"):
				page.call("show_tab", target_tab)

	# 讓版面與 SlimeView 的 _draw 跑幾幀
	for _i in range(8):
		await get_tree().process_frame

	# 截圖工具不需要離線結算彈窗擋版面。
	_clear_offline_popups(ui)

	# --res=gold:100,ore:5：塞資源，驗證資源列有量時的顏色。
	if not _res_arg.is_empty():
		var gm_res := get_node_or_null("/root/GameManager")
		if gm_res != null:
			var inv: Dictionary = gm_res.get("inventory") as Dictionary
			for pair in _res_arg.split(","):
				var kv := pair.split(":")
				if kv.size() == 2 and inv.has(kv[0]):
					inv[kv[0]] = kv[1].to_int()
			gm_res.emit_signal("inventory_changed", inv)
			for _i3 in range(3):
				await get_tree().process_frame

	# --codex=...：先解鎖圖鑑條目（要在頁面建立前套用，列表才會亮）。
	if _codex_arg != "":
		_apply_codex(_codex_arg)
		for _icx in range(2):
			await get_tree().process_frame

	# --jobach=demo：解鎖職業里程碑（含頭飾獎勵），驗證「領取」鍵與獎勵文字。
	if _jobach_arg == "demo":
		var slime_a := get_node_or_null("/root/SlimeLevelSystem")
		if slime_a != null:
			# 用 job_history 讓圖鑑認得這個職業（職業解鎖是永久的）。
			slime_a.set("job_id", "knight")
			var hist: Array = (slime_a.get("job_history") as Array).duplicate()
			if not hist.has("knight"):
				hist.append("knight")
			slime_a.set("job_history", hist)
		var ach_a := get_node_or_null("/root/AchievementSystem")
		if ach_a != null:
			ach_a.call("bump", "job_knight_wins", 5, true)
			ach_a.call("bump", "knight_guard_triggered", 100, true)
		for _ija in range(3):
			await get_tree().process_frame

	# --badges=demo：直接解鎖並裝備前三枚徽章（驗證展示槽／排行榜小圓片）。
	if _badges_arg == "demo":
		var ach := get_node_or_null("/root/AchievementSystem")
		if ach != null:
			var ids: Array = (ach.get("order") as Array).duplicate()
			for i in range(mini(3, ids.size())):
				var aid := str(ids[i])
				var def: Dictionary = ach.call("definition_of", aid) as Dictionary
				ach.call("bump", str(def.get("metric", "")), int(def.get("goal", 1)), true)
				ach.call("toggle_equip", aid)
			for _ib in range(3):
				await get_tree().process_frame
			# 徽章是在頁面建好後才裝備的：重刷一次頁面讓展示槽／排行榜重畫。
			ui.call("_show_page", target_page)
			for _ic in range(4):
				await get_tree().process_frame

	# --level=N：把史萊姆等級設成 N（驗證突破卡與經驗條）。
	if _level > 0:
		var slime := get_node_or_null("/root/SlimeLevelSystem")
		if slime != null:
			slime.set("level", _level)
			slime.set("exp", 0)
			# 把比目標等級低的節點全部標成已突破，否則 next_breakthrough()
			# 會一直指向 Lv.5 那個小節點，驗不到 Lv.10 的料理需求。
			var claimed_now: Dictionary = slime.get("claimed") as Dictionary
			for entry: Variant in (slime.get("breakthroughs") as Array):
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var lv := int((entry as Dictionary).get("level", 0))
				if lv < _level:
					claimed_now[lv] = true
			slime.emit_signal("level_changed", _level, 0, int(slime.call("exp_to_next")))
			for _i2 in range(3):
				await get_tree().process_frame

	# --cooked=id:count,id:count：設定某料理「做過幾份」（驗大突破的料理需求）。
	if not _cooked_arg.is_empty():
		var cook_c := get_node_or_null("/root/CookingSystem")
		if cook_c != null:
			var counts: Dictionary = cook_c.get("cooked_counts") as Dictionary
			for pair in _cooked_arg.split(","):
				var kv := pair.split(":")
				if kv.size() == 2:
					counts[kv[0]] = kv[1].to_int()
			for _ic in range(3):
				await get_tree().process_frame

	# --recipe-level=N：把每道已解鎖配方設成 N 級（驗證配方等級卡與突破鈕）。
	if _recipe_level > 0:
		var cook_node := get_node_or_null("/root/CookingSystem")
		if cook_node != null:
			var unlocked: Array = cook_node.call("get_unlocked_recipe_ids") as Array
			for rid: Variant in unlocked:
				cook_node.set("recipe_levels", (cook_node.get("recipe_levels") as Dictionary))
				(cook_node.get("recipe_levels") as Dictionary)[str(rid)] = _recipe_level
			cook_node.emit_signal("recipe_level_changed", str(unlocked[0]) if not unlocked.is_empty() else "", _recipe_level)
			for _ir in range(3):
				await get_tree().process_frame

	# --feed=N：餵體型經驗（驗證立繪放大、體重／倍率顯示）。
	if not _feed_arg.is_empty():
		var slime_feed := get_node_or_null("/root/SlimeLevelSystem")
		if slime_feed != null and slime_feed.has_method("add_shape_exp"):
			slime_feed.call("add_shape_exp", float(_feed_arg.to_int()), "shot")
			for _if in range(3):
				await get_tree().process_frame

	# --stock=id:count,...：塞料理庫存（驗證食物欄與餵食）。
	if not _stock_arg.is_empty():
		var cook_s := get_node_or_null("/root/CookingSystem")
		if cook_s != null:
			var stock: Dictionary = {}
			for pair in _stock_arg.split(","):
				var kv := pair.split(":")
				if kv.size() == 2:
					stock[kv[0]] = kv[1].to_int()
			cook_s.set("dish_stock", stock)
			# UI 是訂閱 slot_collected 才重建食物欄，直接塞資料不會自己更新。
			cook_s.emit_signal("slot_collected", 0, {"ok": true, "recipe_id": ""})
			for _is in range(3):
				await get_tree().process_frame

	# --jump=recipe_id：走真正的「前往製作」路徑（首頁 → 廚房 → 定位）。
	if not _jump_arg.is_empty():
		var pages_j: Dictionary = ui.get("pages")
		var home_hub: Node = pages_j.get("home", null) as Node
		if home_hub != null and home_hub.has_method("tab_page"):
			var home_page: Node = home_hub.call("tab_page", "home") as Node
			if home_page != null and home_page.has_method("open_cook_recipe"):
				home_page.call("open_cook_recipe", _jump_arg)
		for _ij in range(6):
			await get_tree().process_frame

	# --drain=1：把鎬子能量與魚叉都打到很低，驗證「補充購買」按鈕的價格顯示。
	if not _drain_arg.is_empty():
		var mine_d := get_node_or_null("/root/MiningSystem")
		if mine_d != null:
			mine_d.set("energy", 4.0)
			mine_d.emit_signal("energy_changed", 4, int(mine_d.call("get_energy_max")))
		var fish_d := get_node_or_null("/root/FishingSystem")
		if fish_d != null:
			fish_d.set("spear_count", 1.0)
			fish_d.emit_signal("spears_changed", 1.0, float(fish_d.call("get_spear_max")))
		for _id in range(3):
			await get_tree().process_frame

	# --scroll=bottom：把頁面捲到最底，驗證最後一張卡片能不能看到。
	if not _scroll_to.is_empty():
		# 只捲目標頁面本身；UIRoot 的導覽列也是 ScrollContainer，
		# 從 root 遞迴會捲錯那一個（實際踩過）。
		var pages_now: Dictionary = ui.get("pages")
		var target: Node = pages_now.get(target_page, null) as Node
		var scroll_node: Node = target if target != null else ui
		# 內容高度要等版面算完才知道，所以捲兩次：先觸發排版，再真的捲到底。
		_scroll_page(scroll_node, _scroll_to)
		for _i in range(4):
			await get_tree().process_frame
		_scroll_page(scroll_node, _scroll_to)
		for _i in range(4):
			await get_tree().process_frame

	# --picker=N：開「選擇關卡」彈窗，驗證大圖示卡片與（不存在的）二次確認鍵。
	if not _picker_arg.is_empty():
		var stage_sys := get_node_or_null("/root/StageSystem")
		var pages_p: Dictionary = ui.get("pages")
		var stage_page: Node = pages_p.get("stage", null) as Node
		if stage_sys != null and stage_page != null:
			var modal: Control = load("res://scripts/ui/modals/StagePickerModal.gd").new()
			var pick := _picker_arg.to_int()
			modal.call("setup", stage_sys, pick, pick + 1)
			ui.call("show_modal", modal)
			for _ip in range(6):
				await get_tree().process_frame

	# --modal=mining_help|fishing_help：驗證 ? 說明彈窗的標題對比與內容。
	if not _modal_arg.is_empty():
		var path := ""
		if _modal_arg == "mining_help":
			path = "res://scripts/ui/modals/MiningHelpModal.gd"
		elif _modal_arg == "fishing_help":
			path = "res://scripts/ui/modals/FishingHelpModal.gd"
		elif _modal_arg == "battle_result":
			# 驗證掉落摘要很長時卡片會不會撐破螢幕（曾經會）。
			var result_modal: Control = load("res://scripts/ui/modals/BattleResultModal.gd").new()
			result_modal.call("setup", "草原入口 首次通關！", [
				"耗時：19.0 秒",
				"剩餘生命：53 / 101",
				"獲得：金幣 +133, 小麥種 +2, 胡蘿蔔種 +1, 魔物精華 +1, 戰鬥經驗 +12",
			], "win", "前往第 02 關", Callable())
			ui.call("show_modal", result_modal)
			for _ir in range(6):
				await get_tree().process_frame
			path = ""
		elif _modal_arg == "recipe_levels":
			var rl: Control = load("res://scripts/ui/modals/RecipeLevelModal.gd").new()
			ui.call("show_modal", rl)
			for _irl in range(6):
				await get_tree().process_frame
			path = ""
		elif _modal_arg == "badges":
			var bm: Control = load("res://scripts/ui/modals/BadgeShelfModal.gd").new()
			ui.call("show_modal", bm)
			for _ibm in range(6):
				await get_tree().process_frame
			path = ""
		elif _modal_arg == "job_detail":
			var jd: Control = load("res://scripts/ui/modals/JobDetailModal.gd").new()
			ui.call("show_modal", jd)
			for _ijd in range(6):
				await get_tree().process_frame
			path = ""
		elif _modal_arg == "job_select" or _modal_arg == "job_spec":
			var js: Control = load("res://scripts/ui/modals/JobSelectModal.gd").new()
			ui.call("show_modal", js)
			for _ijs in range(6):
				await get_tree().process_frame
			# --modal=job_spec：選好職業並切到「確認專精」那一步。
			if _modal_arg == "job_spec":
				var slime_js := get_node_or_null("/root/SlimeLevelSystem")
				if slime_js != null:
					slime_js.set("level", 10)
					var claimed_js: Dictionary = slime_js.get("claimed") as Dictionary
					claimed_js[10] = true
					js.call("_on_card_input", _fake_click_event(), "knight")
					js.call("_on_confirm")
				for _ijs2 in range(8):
					await get_tree().process_frame
			path = ""
		elif _modal_arg == "battle_view":
			# 對戰動畫：用真實戰鬥結果（含逐擊事件）播到中段截圖。
			var bs := get_node_or_null("/root/BattleSystem")
			var st := get_node_or_null("/root/StageSystem")
			if bs != null and st != null:
				var sd: Dictionary = st.call("get_stage_by_id", "stage_01_meadow") as Dictionary
				var en: Array = bs.call("build_enemies", sd) as Array
				var res: Dictionary = bs.call("resolve_battle", "stage_01_meadow",
					{"seed": 2024, "record_events": true}) as Dictionary
				var view: Control = ui.call("show_battle_view", "草原入口", en,
					{"ok": true, "battle": res})
				# 讓它播到中段（血條有變化、飄字還在）。
				await get_tree().create_timer(1.6).timeout
				if view != null and is_instance_valid(view):
					view.set_process(false)
			path = ""
		elif _modal_arg == "seed_shop":
			# 農場右上圓形鍵開的種子商店彈窗（含庫存 ×N 與雙向兌換鍵）。
			var home_sys := get_node_or_null("/root/HomesteadSystem")
			if home_sys != null:
				var gm_s := get_node_or_null("/root/GameManager")
				if gm_s != null:
					var inv_s: Dictionary = gm_s.get("inventory") as Dictionary
					inv_s["seed_wheat"] = 17
					inv_s["seed_carrot"] = 6
					inv_s["seed_pumpkin"] = 3
					inv_s["gold"] = 999999
				var seed_modal: Control = load("res://scripts/ui/modals/SeedShopModal.gd").new()
				seed_modal.call("setup", home_sys, "shop", -1)
				ui.call("show_modal", seed_modal)
				for _iss in range(6):
					await get_tree().process_frame
			path = ""
		elif _modal_arg == "seed_pick":
			# 點空農地時的「選一種作物」彈窗。
			var home_sys2 := get_node_or_null("/root/HomesteadSystem")
			if home_sys2 != null:
				var seed_modal2: Control = load("res://scripts/ui/modals/SeedShopModal.gd").new()
				seed_modal2.call("setup", home_sys2, "plant", 0)
				ui.call("show_modal", seed_modal2)
				for _isp in range(6):
					await get_tree().process_frame
			path = ""
		elif _modal_arg == "auto_help":
			# 商店「自動作業特權」標題旁的 ? 說明彈窗。
			var auto_modal: Control = load("res://scripts/ui/modals/AutoPrivilegeHelpModal.gd").new()
			ui.call("show_modal", auto_modal)
			for _iah in range(6):
				await get_tree().process_frame
			path = ""
		elif _modal_arg == "achievements":
			# 驗證成就清單的版面（徽章方塊／進度條／裝備鍵）。
			var ach_modal: Control = load("res://scripts/ui/modals/AchievementsModal.gd").new()
			ui.call("show_modal", ach_modal)
			for _ia in range(6):
				await get_tree().process_frame
			# 職業里程碑在清單最後，捲到底才看得到「領取」鍵。
			if not _jobach_arg.is_empty():
				var ach_scroll := _find_scroll(ach_modal)
				var pos := 100000
				if _jobach_anchor == "mid":
					pos = 1900
				for _isa in range(4):
					if ach_scroll != null:
						ach_scroll.set_deferred("scroll_vertical", pos)
					await get_tree().process_frame
			path = ""
		if not path.is_empty() and ResourceLoader.exists(path):
			var help_modal: Control = load(path).new()
			ui.call("show_modal", help_modal)
			for _im in range(6):
				await get_tree().process_frame

	# --confirm=<標題>|<內文>|<金額>：驗證「扣愛心幣」確認彈窗的版面。
	if not _confirm_arg.is_empty():
		var parts := _confirm_arg.split("|")
		var modal: Control = load("res://scripts/ui/modals/ConfirmModal.gd").new()
		modal.call("setup", parts[0] if parts.size() > 0 else "確認",
			[parts[1]] if parts.size() > 1 else [], int(parts[2]) if parts.size() > 2 else 25)
		ui.call("show_modal", modal)
		for _i4 in range(4):
			await get_tree().process_frame

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out_path)
	print("SHOT ", out_path, " -> ", error_string(err), " size=", img.get_size())
	get_tree().quit(0 if err == OK else 1)


## 只捲「看得到」的捲動區：雙頁模組（掛機／玩法）兩頁都建在樹上，
## 沒顯示的那一頁 size 是 0，先撞到它就會捲錯（實際踩過：拍掛機頁時捲到底
## 的其實是隱藏的玩法頁，畫面看起來完全沒動）。
## 找出節點底下第一個 ScrollContainer（彈窗內容用）。
func _find_scroll(node: Node) -> ScrollContainer:
	for child: Node in node.get_children():
		if child is ScrollContainer:
			return child as ScrollContainer
		var deeper := _find_scroll(child)
		if deeper != null:
			return deeper
	return null


func _scroll_page(node: Node, mode: String) -> bool:
	var hit := false
	for child in node.get_children():
		if child is ScrollContainer:
			var sc := child as ScrollContainer
			if sc.size.y <= 0.0:
				continue
			var vbar := sc.get_v_scroll_bar()
			if vbar != null:
				sc.scroll_vertical = int(vbar.max_value) if mode == "bottom" else mode.to_int()
			hit = true
			continue
		if _scroll_page(child, mode):
			hit = true
	return hit


func _fake_click_event() -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	return mb


func _clear_offline_popups(node: Node) -> void:
	var popup_script: Script = load("res://scripts/ui/modals/OfflineRewardPopup.gd")
	var intro_script: Script = load("res://scripts/ui/modals/TutorialIntroModal.gd")
	for child in node.get_children():
		if child.get_script() == popup_script or child.get_script() == intro_script:
			node.remove_child(child)
			child.queue_free()
		else:
			_clear_offline_popups(child)


## --stats=hp,atk,spd,crit：調戰力看版面。
## --progress=N:設定關卡進度（N=已通關的最高索引，-1 = 未通關）。
func _apply_stats(spec: String) -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm == null:
		return
	var parts := spec.split(",")
	var keys := ["max_hp", "attack", "attack_speed", "crit_rate"]
	for i in range(mini(parts.size(), keys.size())):
		gm.base_stats[keys[i]] = float(parts[i])
	if gm.has_method("mark_dirty"):
		gm.call("mark_dirty")


## 預先解鎖圖鑑條目（截圖用）：不做真實轉職流程，直接寫 CodexSystem 的解鎖表。
func _apply_codex(spec: String) -> void:
	var codex := get_node_or_null("/root/CodexSystem")
	if codex == null:
		return
	var unlocked: Dictionary = codex.get("unlocked") as Dictionary
	if spec == "all":
		for section: Variant in ["jobs", "skills", "recipes", "gathering"]:
			for entry: Dictionary in (codex.call("entries_of", str(section)) as Array):
				unlocked[str(entry.get("id", ""))] = true
	else:
		for part: Variant in spec.split(","):
			unlocked[str(part)] = true
	codex.call("refresh")
	codex.emit_signal("codex_changed")


func _apply_progress(cleared_index: int) -> void:
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null and stage.has_method("debug_set_progress"):
		stage.call("debug_set_progress", cleared_index)


## --used=N:預設已用多少後追額度（看遞減後的畫面）。
func _apply_used_budget(used: float) -> void:
	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking == null:
		return
	cooking.set("catchup_used", {"max_hp": used, "attack": used / 7.8})


## --tut=<step_id|done|off>：把教學推進到指定步驟（截圖用）。
## step_id = 該步之前全部完成，畫面會停在該步；done = 全完成；off = 關閉教學。
func _apply_tutorial(spec: String) -> void:
	var tut := get_node_or_null("/root/TutorialSystem")
	if tut == null:
		return
	tut.set("veteran_skip_clears", 0)
	tut.set("_veteran_checked", true)
	tut.call("reset_all")
	# 截圖不該被開場說明彈窗蓋住版面。
	tut.call("mark_intro_seen")
	if spec == "off":
		tut.set("enabled", false)
		return
	if spec == "done":
		tut.call("complete_all")
		return
	var steps: Array = tut.get("steps") as Array
	var completed: Dictionary = tut.get("completed") as Dictionary
	for step: Variant in steps:
		if typeof(step) != TYPE_DICTIONARY:
			continue
		var sd: Dictionary = step
		if str(sd.get("id", "")) == spec:
			break
		completed[str(sd.get("id", ""))] = true
	tut.call("refresh")
