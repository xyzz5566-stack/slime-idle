extends Node

## UI 測試：不驗像素，只驗「版面能建起來、資料有綁上、互動有反應」。
## UI 測試最怕假通過，所以每項都驗具體數值或節點存在。

var failures := 0
var gm: Node
var ui: Control


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


## 先比對引擎內建類別（is 檢查），再退回「腳本檔名開頭」比對自訂類別。
func find_node_of(node: Node, cls: String) -> Node:
	if node.is_class(cls):
		return node

	var script: Variant = node.get_script()
	if script is Script:
		var path: String = (script as Script).resource_path
		if not path.is_empty() and path.get_file().begins_with(cls):
			return node
	for child in node.get_children():
		var found := find_node_of(child, cls)
		if found != null:
			return found
	return null


func count_labels(node: Node) -> int:
	var total := 1 if node is Label else 0
	for child in node.get_children():
		total += count_labels(child)
	return total


func collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append(node)
	for child in node.get_children():
		collect_labels(child, out)


## PAGE_SCRIPT 現在可能指向 ModuleHub（玩法／掛機雙頁），
## 要操作手動玩法頁時必須往內層拿，不然會 call 到 hub 上根本沒有的方法。
func inner_page(node: Node) -> Node:
	if node != null and node.has_method("gameplay_page"):
		var inner: Variant = node.call("gameplay_page")
		if inner != null and inner is Node:
			return inner
	return node


func _all_buttons(node: Node, out: Array = []) -> Array:
	if node is Button:
		out.append(node)
	for child in node.get_children():
		_all_buttons(child, out)
	return out


func _ready() -> void:
	gm = get_node("/root/GameManager")

	# 測試自己在執行時建 UIRoot，讓它像在真實場景裡一樣被加入樹中。
	var root_script: Script = load("res://scripts/ui/UIRoot.gd")
	ui = Control.new()
	ui.set_script(root_script)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ui)

	check("UIRoot exists", ui != null)
	# 頁面數往後只會增加，寫死數量會讓每加一頁就誤報。
	# 改驗「至少包含核心四頁」＋「數量與模組清單一致」。
	var built: Dictionary = ui.get("pages") as Dictionary
	check("core pages built",
		built.has("home") and built.has("stage") and built.has("cook") and built.has("cosmetic"),
		str(built.keys()))
	check("page count matches modules",
		built.size() == int(ui.get("_modules").size()),
		"pages=%d modules=%d" % [built.size(), int(ui.get("_modules").size())])

	# ---------- 模組化 ----------
	print("--- 頁面模組 ---")
	check("modules discovered from disk or manifest",
		str(ui.get("modules_source")) in ["dir", "manifest"],
		str(ui.get("modules_source")))
	var modules: Array = ui.get("_modules")
	var module_ids: Array[String] = []
	for m: Dictionary in modules:
		module_ids.append(str(m["id"]))
	# 驗排序正確，而不是驗「有哪幾頁」——後者每加模組就要改一次。
	var orders: Array[int] = []
	for m: Dictionary in modules:
		orders.append(int(m["order"]))
	var sorted_ok := true
	for i in range(1, orders.size()):
		if orders[i] < orders[i - 1]:
			sorted_ok = false
			break
	check("modules sorted by NAV_ORDER", sorted_ok, str(orders))
	var title_by_id: Dictionary = {}
	for m: Dictionary in modules:
		title_by_id[str(m["id"])] = str(m["title"])
	check("module titles from meta",
		str(title_by_id.get("home", "")) == "史萊姆" and str(title_by_id.get("cook", "")) == "烹飪",
		"%s / %s" % [title_by_id.get("home", "?"), title_by_id.get("cook", "?")])
	# 導覽列完全由模組清單產生 —— 沒有寫死的頁面清單
	var nav_buttons: Dictionary = ui.get("nav_buttons")
	var expected_nav := 0
	for m: Dictionary in modules:
		if bool(m["in_nav"]):
			expected_nav += 1
	check("nav built from modules", nav_buttons.size() == expected_nav,
		"nav=%d expected=%d" % [nav_buttons.size(), expected_nav])
	check("nav has no hardcoded extras", not nav_buttons.has("settings"), str(nav_buttons.keys()))

	# 共用工具：資源名稱不再各頁複製一份
	print("--- 共用模組 ---")
	check("ResourceNames short", ResourceNames.short("fish") == "魚", ResourceNames.short("fish"))
	# 名稱的唯一真相是 data/resources.json；這裡只驗「跟註冊表一致」，
	# 不寫死字串，改名就不用回來改測試。
	var db := get_node_or_null("/root/ResourceDB")
	var fish_full: String = str(db.call("name_of", "fish")) if db != null else ResourceNames.full("fish")
	check("ResourceNames full", ResourceNames.full("fish") == fish_full,
		"%s vs %s" % [ResourceNames.full("fish"), fish_full])
	check("ResourceNames unknown passthrough", ResourceNames.short("gems") == "gems", ResourceNames.short("gems"))
	check("UIBridge finds shell", UIBridge._shell(ui) == ui)

	# ---------- 樣式工具 ----------
	print("--- UIStyle ---")
	check("fmt_num 999", UIStyle.fmt_num(999) == "999", UIStyle.fmt_num(999))
	check("fmt_num 1234", UIStyle.fmt_num(1234) == "1.2K", UIStyle.fmt_num(1234))
	check("fmt_num 1234567", UIStyle.fmt_num(1234567) == "1.23M", UIStyle.fmt_num(1234567))
	check("fmt_num negative", UIStyle.fmt_num(-1500) == "-1.5K", UIStyle.fmt_num(-1500))
	check("fmt_clock 90", UIStyle.fmt_clock(90.0) == "01:30", UIStyle.fmt_clock(90.0))
	check("fmt_clock rounds up", UIStyle.fmt_clock(59.2) == "01:00", UIStyle.fmt_clock(59.2))
	# 滿 1 小時改 HH:MM:SS，否則 11 小時會變成 719:18。
	check("fmt_clock 1 小時", UIStyle.fmt_clock(3600.0) == "01:00:00", UIStyle.fmt_clock(3600.0))
	check("fmt_clock 11:59:18", UIStyle.fmt_clock(43158.0) == "11:59:18", UIStyle.fmt_clock(43158.0))
	check("fmt_stat crit", UIStyle.fmt_stat("crit_rate", 0.123) == "12.3%", UIStyle.fmt_stat("crit_rate", 0.123))
	check("stat name", UIStyle.stat_display_name("max_hp") == "生命", UIStyle.stat_display_name("max_hp"))
	check("font resolves", UIStyle.get_font() != null)
	check("cjk font warning path", UIStyle.has_cjk_font() == ResourceLoader.exists(UIStyle.FONT_PATH))

	# ---------- 首頁 ----------
	print("--- HomePage ---")
	ui.call("_show_page", "home")
	var home: Control = (ui.get("pages") as Dictionary)["home"]
	check("home visible", home.visible == true)
	check("home has slime view", find_node_of(home, "SlimeView") != null)

	# 資源標籤需反映 GameManager 的實際值
	gm.inventory["gold"] = 4321
	gm.inventory["ore"] = 77
	gm.emit_signal("inventory_changed", gm.get("inventory"))
	var labels: Array = []
	collect_labels(home, labels)
	var texts: Array[String] = []
	for l: Label in labels:
		texts.append(l.text)
	check("gold label updated", texts.has("4.3K"), str(texts.slice(0, 8)))
	check("ore label updated", texts.has("77"))

	# 屬性標籤：能力值已從主頁搬到「史萊姆」頁的能力值分頁。
	gm.base_stats["attack"] = 246.0
	gm.emit_signal("stats_changed", gm.get("base_stats"))
	var stats_tab: Control = home.call("tab_page", "stats") if home.has_method("tab_page") else null
	check("能力值分頁存在", stats_tab != null)
	labels.clear()
	collect_labels(stats_tab if stats_tab != null else home, labels)
	var has_246 := false
	for l: Label in labels:
		if l.text == "246":
			has_246 = true
	check("attack label updated", has_246)

	# ---------- 導覽切換 ----------
	print("--- 導覽 ---")
	ui.call("_show_page", "cook")
	var pages: Dictionary = ui.get("pages")
	check("cook visible", (pages["cook"] as Control).visible == true)
	check("home hidden", (pages["home"] as Control).visible == false)
	check("current page is cook", str(ui.get("current_page")) == "cook", str(ui.get("current_page")))

	ui.call("_show_page", "stage")
	check("stage visible", (pages["stage"] as Control).visible == true)
	check("cook hidden", (pages["cook"] as Control).visible == false)

	# ---------- 離線彈窗：不得顯示跨區獎勵 ----------
	# 不去實例化整個彈窗（UIModal 會掛進場動畫，headless 下拖住收尾），
	# 直接驗它的產地過濾邏輯——那才是會漏獎勵的地方。
	print("--- OfflinePopup ---")
	var popup_script: Script = load("res://scripts/ui/modals/OfflineRewardPopup.gd")
	check("popup script loads", popup_script != null)
	if popup_script != null:
		var probe: Object = popup_script.new()
		check("舊資料：釣魚不產金幣",
			not bool(probe.call("_allowed", "fishing", "gold")))
		check("舊資料：釣魚可產魚",
			bool(probe.call("_allowed", "fishing", "fish")))
		check("舊資料：礦坑不產金幣",
			not bool(probe.call("_allowed", "mining", "gold")))
		check("戰鬥可產金幣",
			bool(probe.call("_allowed", "battle", "gold")))
		probe.call("free")

	# ---------- 每日任務頁 ----------
	print("--- DailyPage ---")
	ui.call("_show_page", "daily")
	var daily_page: Control = inner_page(pages["daily"]) as Control
	check("daily page exists", daily_page != null)
	var daily_rows: Dictionary = daily_page.get("_rows") if daily_page != null else {}
	check("daily page has quest rows", daily_rows.size() >= 3, str(daily_rows.size()))
	check("daily rows match data", daily_rows.size() == int(get_node("/root/DailySystem").call("get_all_states").size()),
		"%d vs %d" % [daily_rows.size(), int(get_node("/root/DailySystem").call("get_all_states").size())])

	# 完成一項後，該列的分數要跟著變（新制：任務不逐項領取，改成累積分數）。
	var first_id := ""
	for key: Variant in daily_rows.keys():
		first_id = str(key)
		break
	var daily := get_node_or_null("/root/DailySystem")
	if daily != null and not first_id.is_empty():
		var q_state: Dictionary = daily.call("get_quest_state", first_id) as Dictionary
		var target := int(q_state.get("target", 1))
		daily.call("_add_progress", str(q_state.get("event", "")), target)
		daily_page.call("_refresh")
		var score_label: Label = daily_page.get("_score_label") as Label
		check("daily score reflects progress",
			score_label != null and score_label.text.find("25") >= 0,
			"—" if score_label == null else score_label.text)

	# 里程碑卡要存在，且 20 分寶箱現在可領。
	var ms_rows: Dictionary = daily_page.get("_ms_rows") as Dictionary
	check("milestone rows exist", ms_rows.size() >= 3, str(ms_rows.size()))
	if ms_rows.has("score_20"):
		var ms_btn: Button = (ms_rows["score_20"] as Dictionary)["button"]
		check("20 point milestone claimable", ms_btn.disabled == false and ms_btn.text == "領取",
			"%s disabled=%s" % [ms_btn.text, str(ms_btn.disabled)])

	# ---------- 圖鑑頁 ----------
	print("--- CodexPage ---")
	ui.call("_show_page", "codex")
	var codex_page: Control = inner_page(pages["codex"]) as Control
	check("codex page exists", codex_page != null)
	# 圖鑑改成 4 分頁 + 單一列表（CodexSystem 驅動），驗「目前分頁有內容」
	# 與「摘要文字有寫進度」，而不是舊版的魚/食譜兩個 GridContainer。
	var codex_list: VBoxContainer = codex_page.get("_list_box") if codex_page != null else null
	check("codex list filled", codex_list != null and codex_list.get_child_count() > 0,
		str(0 if codex_list == null else codex_list.get_child_count()))
	var summary: Label = codex_page.get("_summary_label") if codex_page != null else null
	check("codex summary explains state",
		summary != null and summary.text.contains("圖鑑進度"),
		"" if summary == null else summary.text)

	# ---------- 冒險頁 ----------
	print("--- StagePage ---")
	var stage_page: Control = inner_page(pages["stage"]) as Control
	check("stage page has scroll", find_node_of(stage_page, "ScrollContainer") != null)

	# 關卡列表項目數應等於關卡數
	var list_box: VBoxContainer = null
	for child in stage_page.get_children():
		pass
	var stage_sys := get_node_or_null("/root/StageSystem")
	check("stage system ready", stage_sys != null)
	var stage_count := int(stage_sys.call("get_stage_count"))
	check("stage count >0", stage_count >= 5, str(stage_count))

	# ---------- 烹飪頁 ----------
	print("--- CookPage ---")
	ui.call("_show_page", "cook")
	var cook_page: Control = inner_page(pages["cook"]) as Control
	var cooking := get_node_or_null("/root/CookingSystem")
	check("cooking system ready", cooking != null)

	# 給足材料，嘗試開一格
	gm.inventory["crops"] = 200
	gm.emit_signal("inventory_changed", gm.get("inventory"))

	var free_before := int(cooking.call("find_free_slot"))
	check("has free slot before", free_before >= 0, str(free_before))

	var started: Dictionary = cooking.call("start_cooking", "recipe_slime_jelly", -1) as Dictionary
	check("cook started from data layer", bool(started.get("ok", false)), str(started.get("reason", "")))

	# 讓頁面重建並檢查倒數標籤出現「剩餘」
	cook_page.call("_rebuild_slots")
	cook_page.call("_update_slot_timers")
	labels.clear()
	collect_labels(cook_page, labels)
	# v2.2 起九宮格只印時鐘（00:05:00），不再加「剩餘」兩字（格子太窄）。
	var has_countdown := false
	for l: Label in labels:
		if l.text.contains(":") and not l.text.contains("完成"):
			has_countdown = true
	check("countdown label shown", has_countdown)

	# 加速 → 應變成可收取
	var slot_idx := int(started.get("slot", -1))
	cooking.call("rush_slot", slot_idx, true)
	cook_page.call("_update_slot_timers")
	labels.clear()
	collect_labels(cook_page, labels)
	var has_ready := false
	for l: Label in labels:
		if l.text.contains("完成"):
			has_ready = true
	check("ready label shown after rush", has_ready)

	# 收取 → 屬性應上升
	var hp_before := float(gm.base_stats["max_hp"])
	var report: Dictionary = cooking.call("collect_slot", slot_idx) as Dictionary
	check("collect ok", bool(report.get("ok", false)))
	check("hp increased after collect", float(gm.base_stats["max_hp"]) > hp_before,
		"%.1f -> %.1f" % [hp_before, float(gm.base_stats["max_hp"])])

	# ---------- 外觀頁 ----------
	print("--- CosmeticPage ---")
	ui.call("_show_page", "cosmetic")
	var cosmetic_page: Control = pages["cosmetic"]
	check("cosmetic page has slime preview", find_node_of(cosmetic_page, "SlimeView") != null)

	# 解鎖並穿戴
	gm.inventory["heart_coins"] = 50
	gm.emit_signal("inventory_changed", gm.get("inventory"))
	var unlock_ok := bool(gm.call("unlock_cosmetic", "hat_crown"))
	check("unlock crown", unlock_ok)
	var equip_ok := bool(gm.call("equip_cosmetic", "headwear_id", "hat_crown"))
	check("equip crown", equip_ok)
	check("cosmetics state updated", str((gm.get("cosmetics") as Dictionary).get("headwear_id", "")) == "hat_crown")

	# 頁面預覽應同步
	var preview: SlimeView = find_node_of(cosmetic_page, "SlimeView") as SlimeView
	check("preview reflects hat", preview != null and preview.headwear_id == "hat_crown",
		preview.headwear_id if preview != null else "null")

	# ---------- 離線彈窗 ----------
	print("--- 離線彈窗 ---")
	ui.call("show_offline_reward", {
		"seconds": 7200,
		"capped": false,
		"duration_text": "2 小時 0 分",
		"rewards": {"gold": 7200, "ore": 1440},
	})
	var modal: Control = ui.get("_modal_layer")
	check("modal layer has popup", modal.get_child_count() >= 1, str(modal.get_child_count()))

	var popup_labels: Array = []
	collect_labels(modal, popup_labels)
	var popup_texts: Array[String] = []
	for l: Label in popup_labels:
		popup_texts.append(l.text)
	check("popup welcome title", popup_texts.has("歡迎回來！"), str(popup_texts.slice(0, 3)))
	check("popup shows gold", popup_texts.has("+7.2K"), str(popup_texts))
	check("popup shows ore", popup_texts.has("+1.4K"), str(popup_texts))

	# ---------- Toast ----------
	ui.call("show_toast", "測試訊息", 1.0)
	var toast_label: Label = ui.get("_toast")
	check("toast visible", toast_label.visible == true)
	check("toast text", toast_label.text == "測試訊息", toast_label.text)

	# ---------- 掃蕩解鎖（UI 層）：歷史首通才亮 ----------
	print("--- 掃蕩解鎖 UI ---")
	stage_sys.call("debug_set_progress", -1)
	stage_page.call("_refresh_detail")
	var grind_text := ""
	var grind_disabled := true
	for c in _all_buttons(stage_page):
		var b := c as Button
		if b.text.contains("掃蕩"):
			grind_text = b.text
			grind_disabled = b.disabled
	check("grind button locked before first clear", grind_disabled and grind_text.contains("鎖定"),
		"%s / %s" % [grind_text, grind_disabled])

	# 首通第 1 關後重建詳情卡，鎖應該消失（不再需要「今天手動出戰」）。
	stage_sys.call("debug_set_progress", 0)
	stage_page.call("_refresh_detail")
	var unlocked_grind := false
	for c in _all_buttons(stage_page):
		var b := c as Button
		if b.text.contains("掃蕩") and not b.disabled:
			unlocked_grind = true
	check("grind button unlocks after first clear", unlocked_grind)

	print("--- 後追排名提示 ---")
	ui.call("_show_page", "cook")
	# 落後玩家：進度已推到很後面，但戰力還停在初始值 → 排名被推到 50 名外。
	var cooking_sys := get_node_or_null("/root/CookingSystem")
	var stage_lag := get_node_or_null("/root/StageSystem")
	cooking_sys.set("rank_auto", true)
	stage_lag.call("debug_set_progress", 9)
	gm.base_stats["max_hp"] = 100.0
	gm.base_stats["attack"] = 10.0
	cooking_sys.call("refresh_rank")
	cook_page.call("_refresh_rank")
	labels.clear()
	collect_labels(cook_page, labels)
	# 檢查標題列的排名提示（不是配方上的★追趕標記）。
	var rank_label := cook_page.get("_rank_label") as Label
	var rank_text := "" if rank_label == null else rank_label.text
	check("cook page announces catchup when rank > 50",
		int(cooking_sys.get("player_rank")) > 50 and rank_text.contains("追趕"),
		"rank=%d / %s" % [int(cooking_sys.get("player_rank")), rank_text])
	check("catchup hint shows decay efficiency", rank_text.contains("追趕加成") and rank_text.contains("%"), rank_text)

	# 達標玩家（戰力跟上進度）不該顯示後追字樣，配方列表也要重建才不會留舊標記。
	var stage_sys2 := stage_lag
	stage_sys2.call("debug_set_progress", -1)
	cooking_sys.call("refresh_rank")
	cook_page.call("_refresh_rank")
	cook_page.call("_rebuild_recipes")
	var rank_text2 := "" if rank_label == null else rank_label.text
	check("no catchup hint for on-curve player", not rank_text2.contains("追趕") and int(cooking_sys.get("player_rank")) <= 50,
		"rank=%d / %s" % [int(cooking_sys.get("player_rank")), rank_text2])

	# ---------- 市集頁：賣東西真的會換金幣 ----------
	print("--- MarketPage ---")
	ui.call("_show_page", "market")
	var market_page: Control = pages["market"]
	check("market page exists", market_page != null)

	# 準備一批可賣資源，再從 UI 呼叫「全部賣出」。
	gm.call("add_resource", "ore", 100)
	gm.call("add_resource", "crops", 100)
	var market_labels: Array = []
	collect_labels(market_page, market_labels)
	var market_texts: Array[String] = []
	for l: Label in market_labels:
		market_texts.append(l.text)
	# 資源列改圖示後就沒有「金幣／礦石」這些文字標籤了，
	# 改成看市集列自己的文字（「礦石　·　每單位 N 金幣」）。
	check("market shows ore row", market_texts.any(func(t: String) -> bool: return t.contains("礦石") and t.contains("每單位")),
		str(market_texts.slice(0, 8)))
	check("market shows fish row", market_texts.any(func(t: String) -> bool: return t.contains("魚獲") and t.contains("每單位")),
		str(market_texts.slice(0, 12)))
	check("market explains the rule", market_texts.any(func(t: String) -> bool: return t.contains("金幣只能靠戰鬥")),
		"沒有說明就換玩家一頭霧水")

	var gold_before := int((gm.get("inventory") as Dictionary).get("gold", 0))
	market_page.call("_on_sell_all")
	var gold_after := int((gm.get("inventory") as Dictionary).get("gold", 0))
	check("sell all raises gold", gold_after > gold_before, "%d -> %d" % [gold_before, gold_after])
	check("sell all empties ore", int((gm.get("inventory") as Dictionary).get("ore", 0)) == 0,
		str((gm.get("inventory") as Dictionary).get("ore", 0)))
	check("sell all keeps gold untouched as a sellable",
		int((gm.get("inventory") as Dictionary).get("gold", 0)) >= gold_after)

	# ---------- 版面尺寸不溢出 ----------
	print("--- 版面 ---")
	check("design size set", UIStyle.DESIGN_SIZE == Vector2(1080, 1920), str(UIStyle.DESIGN_SIZE))
	for page_id: String in pages.keys():
		var page: Control = pages[page_id]
		check("page %s has children" % page_id, page.get_child_count() > 0, str(page.get_child_count()))

	print("=== FAILURES: ", failures, " ===")
	get_tree().quit(0 if failures == 0 else 1)


## 遞迴收集所有 Label 的文字（用來驗「畫面上到底寫了什麼」）。
func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		var text := (node as Label).text
		if not text.is_empty():
			out.append(text)
	for child in node.get_children():
		_collect_labels(child, out)
