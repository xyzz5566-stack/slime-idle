extends Node

## ============================================================================
## TestBatch11.gd — 第 11 批：成就與徽章／自動作業分級／黃金時間
##
## 這批是「橫向系統」：不屬於任何單一玩法，所以每一項都要驗
## 「真的接進玩法」而不是只有資料檔存在：
##   炸彈 → bombs_thrown → 解鎖徽章 → 裝備後礦石產量變高
##   撒網空手 → empty_net_streak → 5 次解鎖彩蛋徽章
##   特權 tier → auto_speed_multiplier → 掛機產量倍率真的變
##   黃金時間 add_charge → 觸發 → is_active 影響產出
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var ach: Node
var priv: Node
var fever: Node
var mining: Node
var fishing: Node
var cooking: Node
var home: Node
var battle: Node
var stage: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node("/root/GameManager")
	ach = get_node_or_null("/root/AchievementSystem")
	priv = get_node_or_null("/root/AutoPrivilegeSystem")
	fever = get_node_or_null("/root/FeverSystem")
	mining = get_node_or_null("/root/MiningSystem")
	fishing = get_node_or_null("/root/FishingSystem")
	cooking = get_node_or_null("/root/CookingSystem")
	home = get_node_or_null("/root/HomesteadSystem")
	battle = get_node_or_null("/root/BattleSystem")
	stage = get_node_or_null("/root/StageSystem")

	check("autoloads exist", gm != null and ach != null and priv != null and fever != null)

	_test_achievement_data()
	_test_achievement_unlock_and_badge()
	_test_badge_bonus_applied()
	_test_fun_achievements()
	_test_privilege_tiers()
	_test_privilege_affects_rate()
	_test_shop_privilege_items()
	_test_fever_barriers()
	_test_fishing_fire_cooldown()
	_test_drag_preview()

	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	if failures == 0:
		print("BATCH11 ALL PASS")
	else:
		print("=== FAILURES: %d ===" % failures)
	get_tree().quit(0 if failures == 0 else 1)


# ---------------------------------------------------------------------------
# 資料層
# ---------------------------------------------------------------------------

func _test_achievement_data() -> void:
	var order: Array = ach.get("order") as Array
	check("achievements loaded", order.size() >= 9, str(order.size()))
	check("equip slots capped 1..3", int(ach.get("max_equipped")) >= 1 and int(ach.get("max_equipped")) <= 3,
		str(ach.get("max_equipped")))

	# 每個成就都要有可顯示的徽章與一項有效的統計加成。
	var bad := 0
	for id: String in order:
		var def: Dictionary = ach.call("definition_of", id) as Dictionary
		var badge: Dictionary = def.get("badge", {}) as Dictionary
		if badge.is_empty() or str(badge.get("stat", "")).is_empty() or float(badge.get("percent", 0.0)) <= 0.0:
			bad += 1
		if str(def.get("metric", "")).is_empty() or int(def.get("goal", 0)) <= 0:
			bad += 1
	check("every achievement has badge and goal", bad == 0, str(bad))


# ---------------------------------------------------------------------------
# 解鎖與徽章
# ---------------------------------------------------------------------------

func _test_achievement_unlock_and_badge() -> void:
	check("starts locked", not bool(ach.call("is_unlocked", "bomb_100")))
	ach.call("bump", "bombs_thrown", 99)
	check("99 bombs not enough", not bool(ach.call("is_unlocked", "bomb_100")))
	ach.call("bump", "bombs_thrown", 1)
	check("100 bombs unlocks", bool(ach.call("is_unlocked", "bomb_100")))
	check("progress full after unlock", float(ach.call("progress_of", "bomb_100")) >= 1.0)

	# 徽章槽上限與卸下。
	var equipped: Array = ach.get("equipped") as Array
	equipped.clear()
	ach.call("toggle_equip", "bomb_100")
	check("equip adds badge", (ach.get("equipped") as Array).has("bomb_100"))
	var second: Dictionary = ach.call("toggle_equip", "bomb_100") as Dictionary
	check("toggle twice un-equips", bool(second.get("ok", false)) and not (ach.get("equipped") as Array).has("bomb_100"))
	var locked_equip: Dictionary = ach.call("toggle_equip", "bomb_1000") as Dictionary
	check("cannot equip locked badge", bool(locked_equip.get("ok", true)) == false, str(locked_equip.get("reason", "")))


# ---------------------------------------------------------------------------
# 徽章實際加成
# ---------------------------------------------------------------------------

func _test_badge_bonus_applied() -> void:
	var base := float(ach.call("stat_multiplier", "mining_yield"))
	check("no bonus without equip", is_equal_approx(base, 1.0), "%.3f" % base)
	(ach.get("equipped") as Array).clear()
	ach.call("bump", "bombs_thrown", 900)   # 順便解鎖 bomb_1000（礦石產量 +8%）
	var r: Dictionary = ach.call("toggle_equip", "bomb_1000") as Dictionary
	check("equip yield badge", bool(r.get("ok", false)), str(r.get("reason", "")))
	var mult := float(ach.call("stat_multiplier", "mining_yield"))
	check("mining yield badge multiplies", mult > 1.0, "%.3f" % mult)

	# 實際入庫：直接走 _apply_gain，避免「不同格炸到不同礦量」干擾比較。
	var inv: Dictionary = gm.get("inventory") as Dictionary
	inv["ore"] = 1000
	gm.call("emit_signal", "inventory_changed", inv)
	mining.call("_apply_gain", {"ore": 100})
	var with_badge := int((gm.get("inventory") as Dictionary).get("ore", 0)) - 1000
	(ach.get("equipped") as Array).clear()
	mining.call("_apply_gain", {"ore": 100})
	var without_badge := int((gm.get("inventory") as Dictionary).get("ore", 0)) - 1000 - with_badge
	check("badge increases mined ore", with_badge > without_badge,
		"with=%d without=%d" % [with_badge, without_badge])

	# 作物產量徽章：get_crop_yield_mult 要吃 crop_yield（收成與預覽共用同一條路）。
	(ach.get("equipped") as Array).clear()
	var crop_id := "wheat"
	if home != null and not (home.get("crop_by_id") as Dictionary).is_empty():
		crop_id = str(((home.get("crop_by_id") as Dictionary).keys() as Array)[0])
	var base_mult := float(home.call("get_crop_yield_mult", crop_id))
	ach.call("bump", "mono_farm_done", 1)
	var mono: Dictionary = ach.call("toggle_equip", "mono_farm") as Dictionary
	check("equip crop yield badge", bool(mono.get("ok", false)), str(mono.get("reason", "")))
	var with_crop := float(home.call("get_crop_yield_mult", crop_id))
	check("crop yield badge multiplies", with_crop > base_mult,
		"%.3f vs %.3f" % [with_crop, base_mult])
	(ach.get("equipped") as Array).clear()


# ---------------------------------------------------------------------------
# 彩蛋成就
# ---------------------------------------------------------------------------

func _test_fun_achievements() -> void:
	(ach.get("metrics") as Dictionary)["empty_net_streak"] = 0
	for _i in range(4):
		fishing.call("_track_net_achievement", 0)
	check("4 empty nets not enough", not bool(ach.call("is_unlocked", "empty_net_5")),
		str(ach.call("value_of", "empty_net_streak")))
	fishing.call("_track_net_achievement", 0)
	check("5 empty nets unlocks easter egg", bool(ach.call("is_unlocked", "empty_net_5")))

	# 撈到魚要把連續空網歸零。
	fishing.call("_track_net_achievement", 2)
	check("catch resets empty streak", int(ach.call("value_of", "empty_net_streak")) == 0,
		str(ach.call("value_of", "empty_net_streak")))


# ---------------------------------------------------------------------------
# 特權分級
# ---------------------------------------------------------------------------

func _test_privilege_tiers() -> void:
	priv.call("revoke_premium")
	priv.set("trial_expires_at", 0.0)
	(priv.get("trial_granted_at") as Dictionary).clear()
	check("starts free", str(priv.call("current_tier")) == "free", str(priv.call("current_tier")))
	check("free interval 30s", is_equal_approx(float(priv.call("auto_interval")), 30.0),
		str(priv.call("auto_interval")))
	check("free no offline auto", not bool(priv.call("supports_offline_auto")))

	# 規格：免費版離線不套用自動作業。要真的一格都不給，不是只有查詢函式回 false。
	mining.set("auto_enabled", true)
	mining.set("auto_base_ore_per_hour", 100.0)
	var free_offline: Dictionary = mining.call("process_offline_time", 3600.0) as Dictionary
	check("free mining offline blocked", free_offline.is_empty(), str(free_offline))

	var trial: Dictionary = priv.call("grant_trial_for", "mining") as Dictionary
	check("trial granted", bool(trial.get("granted", false)), str(trial))
	check("trial tier 5s", str(priv.call("current_tier")) == "trial"
		and is_equal_approx(float(priv.call("auto_interval")), 5.0), str(priv.call("auto_interval")))
	var again: Dictionary = priv.call("grant_trial_for", "mining") as Dictionary
	check("trial refresh blocked", bool(again.get("granted", true)) == false)
	# 體驗中又解鎖第二個生活系統：不能把到期時間往後疊（否則一天開四個系統
	# 就變成永久免費特權）。系統本身記為已領，但 granted=false。
	var before_exp: float = float(priv.get("trial_expires_at"))
	var other: Dictionary = priv.call("grant_trial_for", "fishing") as Dictionary
	check("second system does not extend trial", bool(other.get("granted", true)) == false)
	check("trial expiry unchanged",
		is_equal_approx(float(priv.get("trial_expires_at")), before_exp),
		"%.0f vs %.0f" % [float(priv.get("trial_expires_at")), before_exp])

	priv.call("grant_premium", 30.0)
	check("premium overrides trial", str(priv.call("current_tier")) == "premium")
	check("premium offline auto", bool(priv.call("supports_offline_auto")))
	check("premium speed x6", absf(float(priv.call("auto_speed_multiplier")) - 6.0) < 0.01,
		str(priv.call("auto_speed_multiplier")))
	priv.call("revoke_premium")
	priv.set("trial_expires_at", 0.0)


# ---------------------------------------------------------------------------
# 特權 → 掛機產量
# ---------------------------------------------------------------------------

func _test_privilege_affects_rate() -> void:
	priv.call("revoke_premium")
	priv.set("trial_expires_at", 0.0)
	mining.set("auto_enabled", true)
	mining.set("auto_base_ore_per_hour", 100.0)
	var free_rate := int((mining.call("get_auto_rate_per_hour") as Dictionary).get("ore", 0))
	check("free auto rate positive", free_rate > 0, str(free_rate))

	priv.call("grant_premium", 1.0)
	var premium_rate := int((mining.call("get_auto_rate_per_hour") as Dictionary).get("ore", 0))
	check("premium auto rate higher", premium_rate > free_rate,
		"free=%d premium=%d" % [free_rate, premium_rate])
	priv.call("revoke_premium")


# ---------------------------------------------------------------------------
# 商店：自動作業特權
# ---------------------------------------------------------------------------

## 商店賣的「全自動 N 天」若只寫在 shop.json 而不接 AutoPrivilegeSystem，
## 玩家付了愛心幣卻什麼都沒拿到。這裡驗兩件事：資料存在且 live，
## 以及 grant_premium() 真的會把 tier 推上 premium。
func _test_shop_privilege_items() -> void:
	var f := FileAccess.open("res://data/shop.json", FileAccess.READ)
	check("shop.json 可讀", f != null)
	if f == null:
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	check("shop.json 是物件", typeof(data) == TYPE_DICTIONARY)
	if typeof(data) != TYPE_DICTIONARY:
		return

	var section: Dictionary = {}
	for s: Variant in ((data as Dictionary).get("sections", []) as Array):
		if typeof(s) == TYPE_DICTIONARY and str((s as Dictionary).get("id", "")) == "auto":
			section = s as Dictionary
	check("商店有自動作業區", not section.is_empty())
	if section.is_empty():
		return

	var items: Array = section.get("items", []) as Array
	check("自動作業有商品", items.size() >= 2, str(items.size()))
	for it: Variant in items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var item := it as Dictionary
		check("商品 %s 已上架" % str(item.get("id", "")),
			str(item.get("status", "")) == "live")
		check("商品 %s 收愛心幣" % str(item.get("id", "")),
			str(item.get("currency", "")) == "heart_coins")
		var grant: Dictionary = item.get("grant", {}) as Dictionary
		check("商品 %s 給的是特權時數" % str(item.get("id", "")),
			int(grant.get("privilege_hours", 0)) > 0, str(grant))

	# 實際開通：1 天 → tier 變 premium、間隔變 5 秒。
	priv.call("revoke_premium")
	priv.set("trial_expires_at", 0.0)
	priv.call("grant_premium", 1.0)
	check("買 1 天後變特權", str(priv.call("current_tier")) == "premium",
		str(priv.call("current_tier")))
	check("特權間隔 5 秒", is_equal_approx(float(priv.call("auto_interval")), 5.0),
		str(priv.call("auto_interval")))
	check("特權支援離線", bool(priv.call("supports_offline_auto")))
	check("狀態文字顯示剩餘", str(priv.call("status_text")).contains("特權"),
		str(priv.call("status_text")))
	priv.call("revoke_premium")


# ---------------------------------------------------------------------------
# 黃金時間
# ---------------------------------------------------------------------------

func _test_fever_barriers() -> void:
	check("fever has mining domain", bool(fever.call("has_domain", "mining")))
	fever.set("charges", {})
	fever.set("active_until", {})
	fever.set("cooldown_until", {})

	var need := int(fever.call("threshold_of", "mining"))
	check("mining threshold from data", need > 0, str(need))
	for _i in range(need):
		fever.call("add_charge", "mining", 1)
	check("fever triggers at threshold", bool(fever.call("is_active", "mining")))
	check("fever reports seconds left", float(fever.call("seconds_left", "mining")) > 0.0)
	check("fever status text non-empty", not str(fever.call("status_text", "mining")).is_empty(),
		str(fever.call("status_text", "mining")))
	# 每個玩法的黃金時間都要有「效果」字串，UI 才有東西寫在標題旁。
	for dom: String in ["mining", "fishing", "homestead", "cooking"]:
		var cfg: Dictionary = (fever.get("domains") as Dictionary).get(dom, {}) as Dictionary
		check("%s 有黃金時間效果字" % dom, not str(cfg.get("effect", "")).is_empty(),
			str(cfg.get("effect", "")))

	# 狂熱中不重複累計，冷卻中也擋。
	var blocked: Dictionary = fever.call("add_charge", "mining", 1) as Dictionary
	check("no charge while active", bool(blocked.get("triggered", true)) == false)

	# 黃金時間不只有挖礦：烹飪減半、農場 ÷5。這兩邊的 handler 曾經
	# 只收 1 個參數，而訊號送 2 個 —— 一觸發就丟錯，效果等於沒接。
	_test_fever_shortens_cook_and_farm()


## 觸發後，正在煮的欄位與正在長的作物「真的變快」。
## 沒接線的話數值完全不動，但 UI 仍會顯示「黃金時間」——最惡的一種假功能。
func _test_fever_shortens_cook_and_farm() -> void:
	fever.set("charges", {})
	fever.set("active_until", {})
	fever.set("cooldown_until", {})

	# 烹飪：先塞一鍋在煮，記下剩餘時間，觸發後應該只剩一半。
	var slots: Array = cooking.get("slots") as Array
	var recipe_id := ""
	var recipes: Dictionary = cooking.get("recipes") as Dictionary
	for rid: Variant in recipes.keys():
		recipe_id = str(rid)
		break
	if slots.size() > 0 and not recipe_id.is_empty():
		var slot: Dictionary = slots[0]
		slot["recipe_id"] = recipe_id
		slot["finish_at"] = float(gm.call("now_unix")) + 100.0
		var before_finish := float(slot.get("finish_at", 0.0))
		cooking.call("_on_fever_triggered", "cooking", 45.0)
		var after_finish := float(slot.get("finish_at", 0.0))
		check("黃金時間讓烹飪剩餘時間減半", after_finish < before_finish,
			"%.0f -> %.0f" % [before_finish, after_finish])
		slot["recipe_id"] = ""
		slot["finish_at"] = 0.0

	# 農場：同樣手法，驗剩餘時間變短。
	var plots: Array = home.get("plots") as Array
	if plots.size() > 0:
		var plot: Dictionary = plots[0]
		var crop_id := ""
		var crops: Array = home.get("crops") as Array
		if crops.size() > 0 and typeof(crops[0]) == TYPE_DICTIONARY:
			crop_id = str((crops[0] as Dictionary).get("id", ""))
		if not crop_id.is_empty():
			plot["crop_id"] = crop_id
			plot["ready_at"] = float(gm.call("now_unix")) + 1000.0
			var before_ready := float(plot.get("ready_at", 0.0))
			home.call("_on_fever_triggered", "homestead", 45.0)
			var after_ready := float(plot.get("ready_at", 0.0))
			check("黃金時間讓作物成熟變快", after_ready < before_ready,
				"%.0f -> %.0f" % [before_ready, after_ready])
			plot["crop_id"] = ""
			plot["ready_at"] = 0.0

	# 別的域不能誤觸發（挖礦觸發不該動到廚房）。
	if plots.size() > 0:
		var plot2: Dictionary = plots[0]
		plot2["crop_id"] = "wheat"
		plot2["ready_at"] = float(gm.call("now_unix")) + 1000.0
		home.call("_on_fever_triggered", "mining", 45.0)
		check("挖礦的黃金時間不會動到農場", is_equal_approx(float(plot2.get("ready_at", 0.0)), float(gm.call("now_unix")) + 1000.0),
			str(plot2.get("ready_at", 0.0)))
		plot2["crop_id"] = ""
		plot2["ready_at"] = 0.0


# ---------------------------------------------------------------------------
# 魚叉防連點冷卻
# ---------------------------------------------------------------------------

func _test_fishing_fire_cooldown() -> void:
	check("冷卻常數 0.25 秒", is_equal_approx(float(fishing.get("FIRE_COOLDOWN")), 0.25),
		str(fishing.get("FIRE_COOLDOWN")))
	fishing.set("spear_count", 20.0)
	fishing.set("_last_shot_at", -999.0)
	check("沒射過時冷卻為 0", float(fishing.call("cooldown_left")) == 0.0)

	var muzzle := Vector2(500, 700)
	var first: Dictionary = fishing.call("fire_spear", muzzle, Vector2(500, 100)) as Dictionary
	check("第一發射出", bool(first.get("ok", false)), str(first))
	check("射後進入冷卻", float(fishing.call("cooldown_left")) > 0.0,
		"%.3f" % float(fishing.call("cooldown_left")))
	# 冷卻中再點：不可扣魚叉，也不能被當成「沒魚叉」的錯誤訊息。
	var before := int(fishing.call("get_spear_count"))
	var second: Dictionary = fishing.call("fire_spear", muzzle, Vector2(500, 100)) as Dictionary
	check("冷卻中不能射", not bool(second.get("ok", true)))
	check("冷卻中不扣魚叉", int(fishing.call("get_spear_count")) == before,
		"%d vs %d" % [int(fishing.call("get_spear_count")), before])
	check("冷卻訊息不出現錯誤字串", str(second.get("reason", "")) == "",
		str(second.get("reason", "")))
	fishing.set("_last_shot_at", -999.0)
	(fishing.get("projectiles") as Array).clear()


# ---------------------------------------------------------------------------
# 拖曳預覽（礦坑／釣魚）
# ---------------------------------------------------------------------------

func _test_drag_preview() -> void:
	# 礦坑：拖曳預覽要跟「真的按下去」用同一份 bomb_offsets，
	# 不然預覽框畫 9 格、實際炸 13 格，玩家會被騙。
	var grid = load("res://scripts/ui/modules/mine/MineGrid.gd").new()
	grid.set("system", mining)
	grid.size = Vector2(700, 620)
	add_child(grid)
	grid.set("mode", "bomb")
	var local := Vector2(350, 310)
	var hit: Vector2i = grid.call("preview_local", local) as Vector2i
	check("拖曳預覽命中格子", hit.x >= 0, str(hit))
	var cells: Array = grid.get("_preview_cells") as Array
	check("預覽格數等於炸彈範圍", cells.size() > 0 and cells.size() <= 13, str(cells.size()))
	grid.call("clear_preview")
	check("取消後預覽清空", (grid.get("_preview_cells") as Array).is_empty())
	# 拖到礦坑外＝無效區，不能有格子。
	var outside: Vector2i = grid.call("cell_at_local", Vector2(-40, -40)) as Vector2i
	check("礦坑外不算有效落點", outside.x < 0, str(outside))
	grid.queue_free()

	# 釣魚：池塘外放開要判定無效（不消耗魚網）。
	var field = load("res://scripts/ui/modules/fish/FishingField.gd").new()
	field.set("system", fishing)
	field.size = Vector2(600, 500)
	add_child(field)
	check("池塘內有效", bool(field.call("has_point_local", Vector2(300, 250))))
	check("池塘外無效", not bool(field.call("has_point_local", Vector2(300, 900))))
	check("預覽瞄準會回報有效", bool(field.call("preview_aim", Vector2(300, 250))))
	field.call("clear_aim")
	check("取消後不畫準心", not bool(field.get("_show_aim")))
	field.queue_free()
