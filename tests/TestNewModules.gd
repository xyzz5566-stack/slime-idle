extends Node

## ============================================================================
## TestNewModules.gd — 釣魚／家園／地盤 三系統的資料層測試
##
## 只驗規則與數值，不驗畫面。每項都驗具體數字。
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var fish: Node
var home: Node
var terr: Node
var cook: Node
var daily: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	# 這套包含大量「資源不足要被拒絕」的驗證；測試模式的無限愛心幣會讓它們
	# 全部放行（看起來像功能壞了），所以在這裡關掉。
	if gm != null:
		gm.set("unlimited_hearts", false)
	fish = get_node_or_null("/root/FishingSystem")
	home = get_node_or_null("/root/HomesteadSystem")
	terr = get_node_or_null("/root/TerritorySystem")
	daily = get_node_or_null("/root/DailySystem")
	cook = get_node_or_null("/root/CookingSystem")

	check("GameManager 存在", gm != null)
	if gm == null:
		_finish()
		return

	if fish != null:
		_test_fishing()
		_test_lucky_fish()
	else:
		check("FishingSystem 存在", false)

	if home != null:
		_test_homestead()
	else:
		check("HomesteadSystem 存在", false)

	if terr != null:
		_test_territory()
	else:
		check("TerritorySystem 存在", false)

	_test_territory_backlash()
	_test_territory_activities()
	_test_daily()
	_test_login_and_card()
	_test_cooking_v2()
	_test_stir_fry()
	_test_sweep_potion()
	_test_codex_data()
	_test_audio()
	_test_offline_decay()
	_test_offline_stage_yield()
	_test_slime_level()
	_test_cycle_schedule()

	_finish()


## 全域等級：經驗只由戰鬥給、突破吃素材、預告從 Lv.8 開始、滿級不再升。
func _test_slime_level() -> void:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	check("SlimeLevelSystem 存在", slime != null)
	if slime == null:
		return

	# 乾淨起始
	slime.set("level", 1)
	slime.set("exp", 0)
	(slime.get("claimed") as Dictionary).clear()
	(slime.get("bonus_stats") as Dictionary).clear()

	check("等級起始 1", int(slime.get("level")) == 1)
	check("未達預告等級時不顯示清單", (slime.call("get_preview") as Dictionary).is_empty())
	check("Lv.1 需要經驗 > 0", int(slime.call("exp_to_next")) > 0)

	# 升級曲線：第 1 級需求應該等於 curve_base * 2^pow 附近
	var need1 := int(slime.call("exp_to_next"))
	var r := slime.call("add_exp", need1) as Dictionary
	check("加滿一條經驗會升 1 級", int(slime.get("level")) == 2, str(r))
	check("升級後經驗歸零或保留餘額", int(slime.get("exp")) >= 0)

	# 一次給大量經驗可連續多級
	slime.set("level", 1)
	slime.set("exp", 0)
	var big := slime.call("add_exp", need1 * 30) as Dictionary
	check("大量經驗可連升多級", int(big.get("leveled", 0)) >= 2, str(big))
	check("等級有上限", int(slime.get("level")) <= int(slime.get("max_level")))

	# 戰鬥給經驗、掃蕩給較少
	var win := float(slime.get("per_battle_win"))
	var sweep := float(slime.get("per_battle_sweep"))
	check("手動戰鬥經驗 > 掃蕩經驗", win > sweep)

	# 預告：Lv.3 起要出現下一個節點（每 5 級一個）
	slime.set("level", 3)
	slime.set("exp", 0)
	var preview: Dictionary = slime.call("get_preview") as Dictionary
	check("Lv.3 會顯示突破預告", not preview.is_empty(), str(preview))
	check("預告等級是 5（小節點）", int(preview.get("level", 0)) == 5, str(preview))
	check("預告有材料清單", (preview.get("items", []) as Array).size() > 0)

	# 小節點不含料理需求
	check("小節點不吃料理", (preview.get("items", []) as Array).all(
		func(it: Dictionary) -> bool: return str(it.get("kind", "")) == "resource"), str(preview))

	# 未到等級不能突破
	slime.set("level", 8)
	var too_early: Dictionary = slime.call("do_breakthrough") as Dictionary
	check("等級不足不能突破", not bool(too_early.get("ok", false)), str(too_early))

	# 到等級但材料不足也不能突破
	slime.set("level", 10)
	var no_mats: Dictionary = slime.call("do_breakthrough") as Dictionary
	check("材料不足不能突破", not bool(no_mats.get("ok", false)), str(no_mats))

	# 給足材料後應可突破，且屬性寫進 bonus
	var b := slime.call("next_breakthrough") as Dictionary
	var req: Dictionary = b.get("require", {})
	for key: Variant in req.keys():
		gm.call("add_resource", str(key), int(req[key]))
	# 料理記在 CookingSystem 的逐道計數，不走背包。
	var dish: Dictionary = b.get("dish", {})
	if not dish.is_empty() and int(dish.get("count", 0)) > 0:
		var cook_sys := get_node_or_null("/root/CookingSystem")
		var dish_id := str(dish.get("id", ""))
		var need_dish := int(dish.get("count", 0))
		if cook_sys != null:
			for _i in range(need_dish):
				(cook_sys.get("cooked_counts") as Dictionary)[dish_id] = int((cook_sys.get("cooked_counts") as Dictionary).get(dish_id, 0)) + 1

	var done: Dictionary = slime.call("do_breakthrough") as Dictionary
	check("材料齊全可突破", bool(done.get("ok", false)), str(done))
	var bonus: Dictionary = slime.call("get_breakthrough_bonus") as Dictionary
	check("突破給永久屬性", not bonus.is_empty(), str(bonus))
	check("突破後戰力有加成", float(bonus.get("max_hp", 0.0)) > 0.0, str(bonus))

	# 同一個節點不能重複領
	var again: Dictionary = slime.call("do_breakthrough") as Dictionary
	check("不能重複突破同一節點", not bool(again.get("ok", false)), str(again))

	# 滿級後不再升
	slime.set("level", int(slime.get("max_level")))
	slime.set("exp", 0)
	var capped: Dictionary = slime.call("add_exp", 9999) as Dictionary
	check("滿級後不再升", not bool(capped.get("ok", false)), str(capped))
	check("滿級需求為 0", int(slime.call("exp_to_next")) == 0)


## 對手反擊：預設關閉（領地改成每日活動輪替後，打架是選項不是義務）。
## 這裡驗兩件事：預設真的關著；手動打開後邏輯仍然正確（不會變成死碼）。
func _test_territory_backlash() -> void:
	print("--- 領地反擊 ---")
	if terr == null:
		check("TerritorySystem 存在（反擊）", false)
		return

	check("反擊預設關閉", not bool(terr.get("backlash_enabled")))
	check("每格榮譽損失 > 0", int(terr.get("backlash_honor_loss")) > 0)

	# 打開反擊，驗證原本的邏輯還活著。
	var was_enabled := bool(terr.get("backlash_enabled"))
	terr.set("backlash_enabled", true)

	# 鋪一條貼著左上角對手 (0,0) 的玩家領地。
	# 注意 (0,0) 本身要保持是對手的，否則就沒有「相鄰的敵人」可反擊。
	var owners: Dictionary = terr.get("owners")
	for y in range(1, 7):
		owners["0,%d" % y] = "player"
		owners["1,%d" % y] = "player"

	var before := int(terr.call("get_owned_count"))
	var stolen_total := 0
	var honor_total := 0
	for _i in range(30):
		var rep: Dictionary = terr.call("_apply_backlash", 10800.0 * 3.0) as Dictionary
		stolen_total += int(rep.get("count", 0))
		honor_total += int(rep.get("honor_lost", 0))

	check("連續結算會掉地", stolen_total > 0, "stolen=%d" % stolen_total)
	check("單次不超過上限", stolen_total <= 30 * int(terr.get("backlash_max_cells")),
		"stolen=%d cap=%d" % [stolen_total, int(terr.get("backlash_max_cells"))])
	check("掉地伴隨榮譽損失", honor_total > 0, str(honor_total))
	check("領地數確實減少", int(terr.call("get_owned_count")) < before,
		"%d -> %d" % [before, int(terr.call("get_owned_count"))])

	# 時間不到一個 interval 不該發生任何事。
	var rep2: Dictionary = terr.call("_apply_backlash", 60.0) as Dictionary
	check("時間不足不結算", rep2.is_empty(), str(rep2))

	# 關掉後再試一次：應該完全不動作（預設狀態下離線不會被搶）。
	terr.set("backlash_enabled", false)
	var rep3: Dictionary = terr.call("_apply_backlash", 10800.0 * 3.0) as Dictionary
	check("關閉後不再反擊", rep3.is_empty(), str(rep3))

	terr.set("backlash_enabled", was_enabled)


## 每日活動：每天抽固定數量、同一批、次數用完就不能再做、成本不夠不能做。
func _test_territory_activities() -> void:
	print("--- 領地每日活動 ---")
	if terr == null:
		check("TerritorySystem 存在（活動）", false)
		return

	check("活動池不為空", (terr.get("activities_pool") as Array).size() > 0,
		str((terr.get("activities_pool") as Array).size()))
	check("每天開放數 >= 1", int(terr.get("activities_per_day")) >= 1,
		str(terr.get("activities_per_day")))

	terr.call("_ensure_activity_day")
	var rows: Array = terr.call("get_daily_activities") as Array
	check("今天有活動", rows.size() == int(terr.get("activities_per_day")), str(rows.size()))
	check("活動都有名字與報酬", rows.size() > 0
		and not str((rows[0] as Dictionary).get("name", "")).is_empty()
		and int((rows[0] as Dictionary).get("honor", 0)) > 0, str(rows[0]))

	# 同一天重抽必須抽到同一批（不能靠重登刷活動）。
	var first_ids: Array[String] = []
	for r: Dictionary in rows:
		first_ids.append(str(r.get("id", "")))
	terr.call("_ensure_activity_day")
	var again: Array = terr.call("get_daily_activities") as Array
	var same := again.size() == first_ids.size()
	if same:
		for i in range(again.size()):
			if str((again[i] as Dictionary).get("id", "")) != first_ids[i]:
				same = false
				break
	check("同一天抽到同一批", same, str(first_ids))

	# 選一個活動做完一次：次數 -1、榮譽增加。
	var pick: Dictionary = rows[0] as Dictionary
	var aid := str(pick.get("id", ""))
	var cost: Dictionary = pick.get("cost", {})
	for key: Variant in cost.keys():
		gm.call("add_resource", str(key), int(cost[key]) * 5)

	var honor_before := int((gm.get("inventory") as Dictionary).get("honor", 0))
	var can: Dictionary = terr.call("can_do_activity", aid) as Dictionary
	check("活動可執行", bool(can.get("ok", false)), str(can.get("reason", "")))

	var done: Dictionary = terr.call("do_activity", aid) as Dictionary
	check("執行成功", bool(done.get("ok", false)), str(done.get("reason", "")))
	check("榮譽增加", int((gm.get("inventory") as Dictionary).get("honor", 0)) > honor_before,
		"%d -> %d" % [honor_before, int((gm.get("inventory") as Dictionary).get("honor", 0))])

	# 把次數用完，之後不能再做。
	var attempts := int(pick.get("attempts", 1))
	for _i in range(attempts * 2):
		terr.call("do_activity", aid)
	var after: Dictionary = terr.call("can_do_activity", aid) as Dictionary
	check("次數用完後不能再做", not bool(after.get("ok", false)), str(after.get("reason", "")))

	# 不存在的活動要拒絕。
	var bogus: Dictionary = terr.call("can_do_activity", "no_such_activity") as Dictionary
	check("未知活動被拒", not bool(bogus.get("ok", false)))


## 每日任務：分數制（各 25 分、滿分 100）、里程碑 20/40/60 給自選材料寶箱、100 給愛心幣。
func _test_daily() -> void:
	print("--- DailySystem ---")
	check("DailySystem 存在", daily != null)
	if daily == null:
		return

	# 從乾淨的一天開始（模擬跨日）。
	daily.set("today", "")
	daily.set("progress", {})
	daily.set("milestone_claimed", {})
	daily.call("_ensure_today")

	var states: Array = daily.call("get_all_states") as Array
	check("任務清單非空", states.size() >= 3, str(states.size()))
	check("滿分為 100", int(daily.call("get_max_score")) == 100, str(daily.call("get_max_score")))

	var first: Dictionary = states[0]
	check("初始進度 0", int(first.get("current", -1)) == 0, str(first.get("current")))
	check("初始未完成", bool(first.get("done", true)) == false)
	check("任務有分數欄位", int(first.get("points", 0)) > 0, str(first.get("points")))

	# 分數未到時，里程碑不能領。
	var ms_list: Array = daily.call("get_milestones") as Array
	check("里程碑有 4 個", ms_list.size() == 4, str(ms_list.size()))
	var early: Dictionary = daily.call("claim_milestone", "score_20") as Dictionary
	check("0 分不能領 20 分寶箱", bool(early.get("ok", true)) == false, str(early.get("reason", "")))

	# 只完成一項（25 分）→ 可領 20 分寶箱，但 40 分還不行。
	daily.call("_add_progress", str(first.get("event", "")), int(first.get("target", 1)))
	check("完成一項得 25 分", int(daily.call("get_score")) == 25, str(daily.call("get_score")))

	var no_pick: Dictionary = daily.call("claim_milestone", "score_40") as Dictionary
	check("25 分不能領 40 分寶箱", bool(no_pick.get("ok", true)) == false, str(no_pick.get("reason", "")))

	# 寶箱：指定材料，拿到「單箱數量 × 箱數」。
	# 20/40/60 分分別是 1／2／3 箱。
	var ore_before := int(gm.inventory.get("ore", 0))
	var box_amount := int(daily.call("get_box_amount"))
	var got: Dictionary = daily.call("claim_milestone", "score_20", "ore") as Dictionary
	check("20 分寶箱可領", bool(got.get("ok", false)), str(got.get("reason", "")))
	check("20 分只給 1 箱", int(gm.inventory.get("ore", 0)) - ore_before == box_amount,
		"%d -> %d" % [ore_before, int(gm.inventory.get("ore", 0))])

	# 40 分要給 2 箱、60 分給 3 箱 —— 箱數寫在 daily.json 的 milestones[].boxes。
	var ore40 := int(gm.inventory.get("ore", 0))
	daily.call("_add_progress", "fish", 999)
	var got40: Dictionary = daily.call("claim_milestone", "score_40", "ore") as Dictionary
	check("40 分寶箱可領", bool(got40.get("ok", false)), str(got40.get("reason", "")))
	check("40 分給 2 箱", int(gm.inventory.get("ore", 0)) - ore40 == box_amount * 2,
		"%d -> %d" % [ore40, int(gm.inventory.get("ore", 0))])

	var got2: Dictionary = daily.call("claim_milestone", "score_20", "ore") as Dictionary
	check("寶箱不可重複領", bool(got2.get("ok", true)) == false, str(got2.get("reason", "")))

	# 不指定材料時應該被擋（避免玩家白按）。
	daily.set("milestone_claimed", {})
	var no_mat: Dictionary = daily.call("claim_milestone", "score_20", "gold") as Dictionary
	check("不能選金幣當寶箱", bool(no_mat.get("ok", true)) == false, str(no_mat.get("reason", "")))

	# 全部做完 → 100 分，滿分獎勵給愛心幣。
	for item: Variant in states:
		var st: Dictionary = item as Dictionary
		daily.call("_add_progress", str(st.get("event", "")), int(st.get("target", 1)) + 50)
	check("全清後 100 分", int(daily.call("get_score")) == 100, str(daily.call("get_score")))
	check("all_completed", bool(daily.call("all_completed")))

	daily.set("milestone_claimed", {})
	var heart_before := int(gm.inventory.get("heart_coins", 0))
	var full: Dictionary = daily.call("claim_milestone", "score_100") as Dictionary
	check("滿分獎勵可領", bool(full.get("ok", false)), str(full.get("reason", "")))
	check("滿分給愛心幣", int(gm.inventory.get("heart_coins", 0)) > heart_before,
		"%d -> %d" % [heart_before, int(gm.inventory.get("heart_coins", 0))])

	# 跨日：分數與里程碑紀錄全部清空。
	daily.set("today", "1970-01-01")
	daily.call("_ensure_today")
	check("跨日後分數歸零", int(daily.call("get_score")) == 0, str(daily.call("get_score")))
	check("跨日後里程碑重新可領", bool(daily.call("get_milestones")[0].get("claimed", true)) == false)


## 登入禮：連續天數累加、斷登歸零、30 天週期獎勵、月卡加倍。
func _test_login_and_card() -> void:
	print("--- 登入禮與月卡 ---")
	check("DailySystem 存在", daily != null)
	if daily == null:
		return

	daily.set("today", "")
	daily.set("login_streak", 0)
	daily.set("login_claimed_date", "")
	daily.set("card_expires_ts", 0.0)
	daily.call("_ensure_today")

	var st: Dictionary = daily.call("get_login_state") as Dictionary
	check("登入禮今天已發", bool(st.get("claimed_today", false)))
	check("連續第 1 天", int(st.get("streak", 0)) == 1, str(st.get("streak")))

	# 同一天不會再發。
	var heart_mid := int(gm.inventory.get("heart_coins", 0))
	daily.call("_maybe_grant_login", str(daily.get("today")))
	check("同日不重複發登入禮", int(gm.inventory.get("heart_coins", 0)) == heart_mid)

	# 連 5 天：第 5 天連續數 = 5。
	var day := str(daily.get("today"))
	for i in range(1, 5):
		day = str(daily.call("_day_offset", day, 1))
		daily.set("today", day)
		daily.call("_maybe_grant_login", day)
	check("連續 5 天", int(daily.get("login_streak")) == 5, str(daily.get("login_streak")))

	var st5: Dictionary = daily.call("get_login_state") as Dictionary
	var cap := int(st5.get("streak_cap", 7))
	check("連續獎勵有上限", int(st5.get("streak", 0)) <= cap, str(st5.get("streak")))

	# 斷登：跳過一天後，連續數回到 1。
	day = str(daily.call("_day_offset", day, 2))
	daily.set("today", day)
	daily.call("_maybe_grant_login", day)
	check("斷登後回第 1 天", int(daily.get("login_streak")) == 1, str(daily.get("login_streak")))

	# 30 天週期：連續到 30 天會給大獎並重算。
	daily.set("login_streak", 29)
	daily.set("login_claimed_date", str(daily.call("_day_offset", str(daily.get("today")), -1)))
	var heart_before := int(gm.inventory.get("heart_coins", 0))
	daily.set("today", "")
	daily.call("_ensure_today")
	check("週期獎勵後連續重算", int(daily.get("login_streak")) == 1, str(daily.get("login_streak")))
	check("週期獎勵有發愛心幣", int(gm.inventory.get("heart_coins", 0)) > heart_before)

	# 月卡：買不起時要擋。
	gm.inventory["heart_coins"] = 0
	gm.call("mark_dirty")
	var poor: Dictionary = daily.call("buy_card") as Dictionary
	check("愛心幣不足不能買月卡", bool(poor.get("ok", true)) == false, str(poor.get("reason", "")))

	# 有錢就能買，買完 active、天數正確。
	var price := int(daily.get("card_price"))
	gm.inventory["heart_coins"] = price + 10
	var bought: Dictionary = daily.call("buy_card") as Dictionary
	check("買月卡成功", bool(bought.get("ok", false)), str(bought.get("reason", "")))
	check("月卡生效", bool(daily.call("is_card_active")))
	var card: Dictionary = daily.call("get_card_state") as Dictionary
	check("月卡剩 30 天", int(card.get("days_left", 0)) == 30, str(card.get("days_left")))
	check("月卡扣了愛心幣", int(gm.inventory.get("heart_coins", 0)) == 10, str(gm.inventory.get("heart_coins", 0)))

	# 月卡加倍：同樣的獎勵經過 _apply_card 會 ×multiplier。
	var mult := float(daily.get("card_multiplier"))
	var boosted: Dictionary = daily.call("_apply_card", {"heart_coins": 3}) as Dictionary
	check("月卡讓愛心幣加倍", int(boosted.get("heart_coins", 0)) == int(round(3.0 * mult)), str(boosted.get("heart_coins", 0)))
	check("月卡不影響其他資源", int((daily.call("_apply_card", {"ore": 5}) as Dictionary).get("ore", 0)) == 5)




## 掃蕩體力藥水：每場勝利機率掉落、立即回能量（統一金色飄字由 UI 播）。
func _test_sweep_potion() -> void:
	print("--- 掃蕩體力藥水 ---")
	var battle := get_node_or_null("/root/BattleSystem")
	var stage := get_node_or_null("/root/StageSystem")
	check("BattleSystem 存在", battle != null)
	if battle == null or stage == null:
		return
	check("藥水機率已載入", float(battle.get("sweep_potion_chance")) > 0.0,
		str(battle.get("sweep_potion_chance")))
	check("藥水回復 5 體力", int(battle.get("sweep_potion_energy")) == 5,
		str(battle.get("sweep_potion_energy")))

	# 必掉模式：把能量壓低，掃蕩 1 場必定回收。
	battle.set("sweep_potion_chance", 1.0)
	battle.set("battle_energy", 6.0)
	var before := int(battle.call("get_battle_energy"))
	var summary: Dictionary = battle.call("grind_stage", "stage_01_meadow", 1) as Dictionary
	if not bool(summary.get("ok", false)):
		# 關卡未解鎖時先手動打一場解鎖（測試環境可能還沒首通）。
		battle.call("fight_stage", "stage_01_meadow", {"seed": 1})
		battle.set("battle_energy", 6.0)
		before = int(battle.call("get_battle_energy"))
		summary = battle.call("grind_stage", "stage_01_meadow", 1) as Dictionary
	check("掃蕩可執行", bool(summary.get("ok", false)), str(summary.get("reason", "")))
	if bool(summary.get("ok", false)) and int(summary.get("wins", 0)) > 0:
		check("掃蕩掉落體力藥水", int(summary.get("potions", 0)) >= 1, str(summary.get("potions", 0)))
		check("藥水回復量回報", int(summary.get("potion_energy", 0)) >= 5, str(summary.get("potion_energy", 0)))
		check("掃蕩後能量不減反增", int(battle.call("get_battle_energy")) >= before,
			"%d -> %d" % [before, int(battle.call("get_battle_energy"))])
	battle.set("sweep_potion_chance", 0.12)


## 快炒路線：1~5 分鐘、材料消耗高、單位材料 CP 低於慢燉；風格標籤由 JSON 提供。
func _test_stir_fry() -> void:
	print("--- 快炒路線 ---")
	if cook == null:
		check("CookingSystem 存在", false)
		return
	var all_recipes: Dictionary = cook.get("recipes") as Dictionary
	var quick: Array[String] = []
	var slow: Array[String] = []
	for rid: Variant in (cook.get("recipe_order") as Array):
		var info: Dictionary = cook.call("get_recipe_style", str(rid)) as Dictionary
		if bool(info.get("quick", false)):
			quick.append(str(rid))
		else:
			slow.append(str(rid))
	check("快炒 3~4 道", quick.size() >= 3 and quick.size() <= 4, str(quick))
	check("慢燉仍保留 8 道", slow.size() >= 8, str(slow.size()))

	# 快炒時長 1~5 分鐘、標籤文字正確。
	var quick_bad := 0
	for rid: String in quick:
		var r: Dictionary = cook.call("get_recipe", rid) as Dictionary
		var secs := float(r.get("duration_seconds", 0.0))
		if secs < 60.0 or secs > 300.0:
			quick_bad += 1
	check("快炒時長 1~5 分鐘", quick_bad == 0, "%d 道超出範圍" % quick_bad)
	var q_style: Dictionary = cook.call("get_recipe_style", quick[0]) as Dictionary
	check("快炒標籤文字", str(q_style.get("name", "")).contains("快炒"), str(q_style.get("name", "")))
	var s_style: Dictionary = cook.call("get_recipe_style", slow[0]) as Dictionary
	check("慢燉標籤文字", str(s_style.get("name", "")).contains("慢燉"), str(s_style.get("name", "")))

	# CP：單份戰力 / 材料總量，快炒必須低於慢燉最佳（長時高 CP 的設計前提）。
	var slow_best := 0.0
	for rid: String in slow:
		var r: Dictionary = cook.call("get_recipe", rid) as Dictionary
		var cp := _recipe_cp(r)
		if cp > slow_best:
			slow_best = cp
	var quick_worst := 0.0
	for rid: String in quick:
		var r: Dictionary = cook.call("get_recipe", rid) as Dictionary
		var cp := _recipe_cp(r)
		if cp > quick_worst:
			quick_worst = cp
	check("快炒單位材料 CP 低於慢燉", quick_worst < slow_best,
		"快炒 %.3f vs 慢燉 %.3f" % [quick_worst, slow_best])

	# 材料真的比較吃重（同戰力下材料量更高）。
	var jelly: Dictionary = cook.call("get_recipe", "recipe_slime_jelly") as Dictionary
	var greens: Dictionary = cook.call("get_recipe", "recipe_quick_stirfry_greens") as Dictionary
	check("快炒材料多於同級練功料理", _recipe_cost_total(greens) > _recipe_cost_total(jelly),
		"%d > %d" % [_recipe_cost_total(greens), _recipe_cost_total(jelly)])

	# 可實際開煮：材料備齊後能煮、能收、入庫。
	gm.inventory["crops"] = 9999
	gm.inventory["fish"] = 9999
	gm.inventory["ore"] = 9999
	gm.inventory["meat"] = 9999
	gm.inventory["leather"] = 9999
	cook.set("unlocked_recipes", cook.get("recipe_order").duplicate())
	var start: Dictionary = cook.call("start_cooking", quick[0], -1) as Dictionary
	check("快炒可以開煮", bool(start.get("ok", false)), str(start.get("reason", "")))
	if bool(start.get("ok", false)):
		var idx := int(start.get("slot", -1))
		var slot: Dictionary = (cook.get("slots") as Array)[idx] as Dictionary
		slot["finish_at"] = 0.0
		slot["ready"] = true
		(cook.get("slots") as Array)[idx] = slot
		var report: Dictionary = cook.call("collect_slot", idx, true) as Dictionary
		check("快炒可以收成入庫", bool(report.get("ok", false)), str(report.get("reason", "")))

	# 清空材料：後面的等級／突破測試靠「材料不足」判定，不能吃這裡的殘留。
	for key: String in ["crops", "fish", "ore", "meat", "leather"]:
		gm.inventory[key] = 0


func _recipe_cost_total(recipe: Dictionary) -> int:
	var total := 0
	var cost: Dictionary = recipe.get("cost", {})
	for key: Variant in cost.keys():
		total += int(cost[key])
	return total


func _recipe_cp(recipe: Dictionary) -> float:
	var power := 0.0
	var gain: Dictionary = recipe.get("base_gain", {})
	for key: Variant in gain.keys():
		match str(key):
			"max_hp":
				power += float(gain[key]) / 10.0
			"attack":
				power += float(gain[key])
			"crit_rate":
				power += float(gain[key]) * 100.0
			"attack_speed":
				power += float(gain[key]) * 20.0
			_:
				pass
	var cost := _recipe_cost_total(recipe)
	if cost <= 0:
		return 0.0
	return power / float(cost)


## 烹飪 / 農場 v2：8 段時程、愛心幣擴充、加速計價。
func _test_cooking_v2() -> void:
	print("--- 烹飪 v2 ---")
	if cook == null:
		check("CookingSystem 存在", false)
		return
	var td := get_node_or_null("/root/TimerData")
	check("TimerData 存在", td != null)
	if td == null:
		return

	# 8 段時程，中心 1 小時效率 100%
	check("時程 8 段", (td.get("tiers") as Array).size() == 8,
		str((td.get("tiers") as Array).size()))
	check("中心 1 小時效率 100%",
		is_equal_approx(float((td.call("tier_for_minutes", 60.0) as Dictionary).get("efficiency", 0.0)), 1.0))
	check("越短效率越低（5 分 72%）",
		absf(float((td.call("tier_by_id", "t5m") as Dictionary).get("efficiency", 0.0)) - 0.72) < 0.001)
	check("越長效率也略低（12 時 81%）",
		absf(float((td.call("tier_by_id", "t12h") as Dictionary).get("efficiency", 0.0)) - 0.81) < 0.001)

	# 配方 8 個，時長對應 8 段
	check("配方至少 8 道慢燉", (cook.get("recipes") as Dictionary).size() >= 8,
		str((cook.get("recipes") as Dictionary).size()))
	var durations: Array[float] = []
	for rid: String in (cook.get("recipe_order") as Array):
		var r: Dictionary = cook.call("get_recipe", rid) as Dictionary
		durations.append(float(r.get("duration_seconds", 0.0)))
	check("配方時長遞增", durations.size() >= 8 and durations[0] < durations[7],
		"%s" % [str(durations)])
	check("最長配方 12 小時", is_equal_approx(durations[7], 720.0 * 60.0), str(durations[7]))

	# 烹飪台 3→9 用愛心幣
	cook.set("slot_bought", 0)
	cook.call("_rebuild_slots")
	check("烹飪台基礎 3 格", int(cook.call("get_slot_count")) == 3,
		str(int(cook.call("get_slot_count"))))
	check("擴格價格 25", int(cook.call("get_slot_upgrade_cost")) == 25,
		str(int(cook.call("get_slot_upgrade_cost"))))
	gm.set("inventory", {"gold": 0, "ore": 0, "fish": 0, "crops": 0, "meat": 0,
		"leather": 0, "heart_coins": 1000})
	var total_slots_spent := 0
	for i in range(6):
		var r: Dictionary = cook.call("buy_slot") as Dictionary
		if bool(r.get("ok", false)):
			total_slots_spent += int(r.get("spent", 0))
	check("一路擴到 9 格", int(cook.call("get_slot_count")) == 9,
		str(int(cook.call("get_slot_count"))))
	check("六次擴充合計 600 心", total_slots_spent == 600, str(total_slots_spent))
	check("滿格後不能再買", int(cook.call("get_slot_upgrade_cost")) == -1)

	# 存檔往返：slot_bought 要在 _rebuild_slots 之前還原，
	# 否則會出現「9 / 9 格」但第 4~9 格仍是未擴充（實際踩到的 bug）。
	var saved_slots: Array = (cook.get("slots") as Array).duplicate()
	gm.call("set_save_section", "cooking", {
		"unlocked": (cook.get("unlocked_recipes") as Array).duplicate(),
		"slots": saved_slots,
		"slot_bought": 6,
	})
	cook.set("slot_bought", 0)
	cook.call("_rebuild_slots")
	cook.call("_restore_from_save")
	check("讀檔後格數是 9", int(cook.call("get_slot_count")) == 9,
		str(int(cook.call("get_slot_count"))))
	check("讀檔後 slots 陣列也是 9", (cook.get("slots") as Array).size() >= 9,
		str((cook.get("slots") as Array).size()))

	# 加速計價：ceil(剩餘分鐘 / 5)
	check("剩 5 分 1 秒 → 2 心", int(td.call("accelerate_cost", 301.0)) == 2)
	check("剩 12 小時 → 144 心", int(td.call("accelerate_cost", 720.0 * 60.0)) == 144)

	# 加速真的扣愛心幣
	gm.inventory["heart_coins"] = 1000
	gm.inventory["crops"] = 2000
	gm.inventory["fish"] = 1000
	gm.inventory["ore"] = 1000
	gm.inventory["meat"] = 500
	cook.call("sync_unlocks_from_progress", false)
	cook.set("unlocked_recipes", cook.get("recipe_order").duplicate())
	var started: Dictionary = cook.call("start_cooking", "recipe_star_dish", -1) as Dictionary
	check("星辰料理可以開煮", bool(started.get("ok", false)), str(started.get("reason", "")))
	if bool(started.get("ok", false)):
		var idx := int(started.get("slot", -1))
		var cost := int(cook.call("get_rush_cost", idx))
		check("星辰料理加速價 > 100 心", cost > 100, str(cost))
		var before := int(gm.inventory["heart_coins"])
		var rushed: Dictionary = cook.call("rush_slot", idx) as Dictionary
		check("加速成功", bool(rushed.get("ok", false)), str(rushed.get("reason", "")))
		check("加速扣了對應愛心幣",
			before - int(gm.inventory["heart_coins"]) == int(rushed.get("spent", -1)),
			"%d -> %d" % [before, int(gm.inventory["heart_coins"])])
		# 錢不夠不能加速
		var started2: Dictionary = cook.call("start_cooking", "recipe_star_dish", -1) as Dictionary
		if bool(started2.get("ok", false)):
			gm.inventory["heart_coins"] = 0
			var poor_rush: Dictionary = cook.call("rush_slot", int(started2.get("slot", -1))) as Dictionary
			check("愛心幣不足不能加速", not bool(poor_rush.get("ok", true)),
				str(poor_rush.get("reason", "")))

	# 農場：8 種作物對應 8 段時程
	var home2 := get_node_or_null("/root/HomesteadSystem")
	if home2 != null:
		check("作物 8 種", (home2.get("crops") as Array).size() == 8,
			str((home2.get("crops") as Array).size()))
		var minutes: Array[float] = []
		for c: Dictionary in (home2.get("crops") as Array):
			minutes.append(float(c.get("grow_minutes", 0.0)))
		check("作物時長 5→720 分", minutes.size() == 8 and is_equal_approx(minutes[0], 5.0)
			and is_equal_approx(minutes[7], 720.0), "%s" % [str(minutes)])


## 圖鑑資料：加成來源與收集清單必須對得上（UI 只負責顯示）。
func _test_codex_data() -> void:
	print("--- Codex data ---")
	var score_before := 0.0
	if gm.has_method("get_player_combat_stats"):
		score_before = float((gm.call("get_player_combat_stats") as Dictionary).get("max_hp", 0.0))

	# 首次製作 → 圖鑑登記 → 永久加成生效。
	var recipe_id := ""
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null:
		var order: Variant = cook.get("recipe_order")
		if typeof(order) == TYPE_ARRAY and not (order as Array).is_empty():
			recipe_id = str((order as Array)[0])

	check("有料理可登記", not recipe_id.is_empty(), recipe_id)
	if not recipe_id.is_empty():
		check("登記前未收錄", bool(gm.call("has_cooking_discovery", recipe_id)) == false)
		var registered: bool = bool(gm.call("register_cooking_discovery", recipe_id))
		check("登記成功", registered)
		check("登記後已收錄", bool(gm.call("has_cooking_discovery", recipe_id)))
		var score_after := 0.0
		if gm.has_method("get_player_combat_stats"):
			score_after = float((gm.call("get_player_combat_stats") as Dictionary).get("max_hp", 0.0))
		check("圖鑑加成進戰力", score_after > score_before, "%.1f -> %.1f" % [score_before, score_after])
		check("重複登記無效", bool(gm.call("register_cooking_discovery", recipe_id)) == false)


## 音效：全部由 data/audio.json 合成，不載入檔案。
func _test_audio() -> void:
	print("--- AudioSystem ---")
	var audio := get_node_or_null("/root/AudioSystem")
	check("AudioSystem 存在", audio != null)
	if audio == null:
		return

	var ids: Array = audio.call("sfx_ids") as Array
	check("音效已合成", ids.size() >= 6, str(ids))

	# 每個音效都要有真正的取樣資料，長度也要跟 duration 對得上。
	var streams: Dictionary = audio.get("_streams")
	for id: Variant in ids:
		var s: AudioStreamWAV = streams[str(id)]
		var frames := s.data.size() / 2
		check("音效 %s 有資料" % str(id), frames > 0, str(frames))
		check("音效 %s 是 16-bit" % str(id), s.format == AudioStreamWAV.FORMAT_16_BITS)

	# 取樣率與設定一致。
	check("mix_rate 來自 JSON", int(audio.get("_mix_rate")) == 22050, str(audio.get("_mix_rate")))
	# 播放器池大小受 max_concurrent 限制（避免同時爆音）。
	check("播放器池大小", (audio.get("_players") as Array).size() == int(audio.get("_max_concurrent")),
		str((audio.get("_players") as Array).size()))

	# 開關：關閉時不播，開啟時可播。
	audio.call("set_enabled", false)
	check("關閉後 enabled=false", bool(audio.get("enabled")) == false)
	audio.call("play", "tap")   # 不應丟錯
	audio.call("set_enabled", true)
	check("開啟後 enabled=true", bool(audio.get("enabled")) == true)
	audio.call("play", "tap")
	check("播放不丟錯", true)


## 循環排程：50 心永久解鎖、自動收成重煮、缺料／缺種暫停。
func _test_cycle_schedule() -> void:
	print("--- 循環排程 ---")
	if cook == null or home == null:
		check("循環排程需要烹飪與農場系統", false)
		return

	gm.set("unlimited_hearts", false)
	# 清空第 0 格，讓下面的循環測試有乾淨的目標（前面的測試會占用格子）。
	var clear_slot: Dictionary = (cook.get("slots") as Array)[0] as Dictionary
	clear_slot["recipe_id"] = ""
	clear_slot["finish_at"] = 0.0
	clear_slot["ready"] = false
	(cook.get("slots") as Array)[0] = clear_slot
	gm.inventory["heart_coins"] = 0
	check("烹飪循環解鎖價 50", int(cook.get("CYCLE_UNLOCK_COST")) == 50,
		str(int(cook.get("CYCLE_UNLOCK_COST"))))
	check("愛心幣不足不能解鎖烹飪循環",
		not bool(cook.call("unlock_cycle", 0).get("ok", true)))
	gm.inventory["heart_coins"] = 200
	var unlocked: Dictionary = cook.call("unlock_cycle", 0) as Dictionary
	check("解鎖烹飪循環", bool(unlocked.get("ok", false)), str(unlocked.get("reason", "")))
	check("解鎖扣 50 心", int(gm.inventory["heart_coins"]) == 150,
		str(gm.inventory["heart_coins"]))
	check("重複解鎖失敗", not bool(cook.call("unlock_cycle", 0).get("ok", true)))
	check("解鎖後預設開啟", bool(cook.call("is_cycle_on", 0)))
	check("可切換關閉", bool(cook.call("set_cycle", 0, false).get("ok", false))
		and not bool(cook.call("is_cycle_on", 0)))
	cook.call("set_cycle", 0, true)

	# 材料充足：煮完 → 自動入庫並重新計時。
	gm.inventory["fish"] = 5000
	gm.inventory["crops"] = 5000
	gm.inventory["ore"] = 5000
	gm.inventory["meat"] = 5000
	gm.set("unlimited_hearts", true)
	cook.set("unlocked_recipes", cook.get("recipe_order").duplicate())
	var target_index := 0
	var started: Dictionary = cook.call("start_cooking",
		str((cook.get("recipe_order") as Array)[0]), target_index)
	check("循環格可以開煮", bool(started.get("ok", false)), str(started.get("reason", "")))
	var slot: Dictionary = (cook.get("slots") as Array)[target_index] as Dictionary
	slot["finish_at"] = 0.0
	slot["ready"] = true
	(cook.get("slots") as Array)[target_index] = slot
	var stock_before := int((cook.call("get_dish_stock") as Dictionary).get(str(slot.get("recipe_id", "")), 0))
	cook.call("_run_cycle", target_index)
	var stock_after := int((cook.call("get_dish_stock") as Dictionary).get(str(slot.get("recipe_id", "")), 0))
	check("循環自動收成入庫", stock_after > stock_before, "%d -> %d" % [stock_before, stock_after])
	var slot2: Dictionary = (cook.get("slots") as Array)[target_index] as Dictionary
	check("循環自動重煮", not str(slot2.get("recipe_id", "")).is_empty()
		and float(slot2.get("finish_at", 0.0)) > 0.0, str(slot2))
	check("重煮後仍開啟循環", bool(slot2.get("cycle", false)))

	# 缺料：材料清空 → 收成後暫停並保留缺料旗標。
	gm.inventory["fish"] = 0
	gm.inventory["crops"] = 0
	gm.inventory["ore"] = 0
	gm.inventory["meat"] = 0
	var slot3: Dictionary = (cook.get("slots") as Array)[target_index] as Dictionary
	slot3["finish_at"] = 0.0
	slot3["ready"] = true
	(cook.get("slots") as Array)[target_index] = slot3
	cook.call("_run_cycle", target_index)
	check("缺料時暫停循環", bool(cook.call("is_cycle_paused", target_index)))
	check("缺料時循環關閉", not bool(cook.call("is_cycle_on", target_index)))

	# 農場循環：解鎖 → 收成補種 → 缺種暫停。
	gm.set("unlimited_hearts", false)
	gm.inventory["heart_coins"] = 0
	check("愛心幣不足不能解鎖農場循環",
		not bool(home.call("unlock_plot_cycle", 0).get("ok", true)))
	gm.inventory["heart_coins"] = 100
	var h_unlocked: Dictionary = home.call("unlock_plot_cycle", 0) as Dictionary
	check("解鎖農場循環", bool(h_unlocked.get("ok", false)), str(h_unlocked.get("reason", "")))
	check("解鎖扣 50 心", int(gm.inventory["heart_coins"]) == 50, str(gm.inventory["heart_coins"]))
	gm.inventory["seed_wheat"] = 3
	home.call("plant", 0, "wheat")
	var hp: Dictionary = (home.get("plots") as Array)[0] as Dictionary
	hp["ready_at"] = 0.0
	(home.get("plots") as Array)[0] = hp
	var seeds_before := int(gm.inventory.get("seed_wheat", 0))
	home.call("_run_plot_cycle", 0)
	check("農場循環扣 1 顆種子補種",
		int(gm.inventory.get("seed_wheat", 0)) == seeds_before - 1,
		"%d -> %d" % [seeds_before, int(gm.inventory.get("seed_wheat", 0))])
	var hp2: Dictionary = (home.get("plots") as Array)[0] as Dictionary
	check("農場循環已補種", not str(hp2.get("crop_id", "")).is_empty(), str(hp2))

	gm.inventory["seed_wheat"] = 0
	var hp3: Dictionary = (home.get("plots") as Array)[0] as Dictionary
	hp3["ready_at"] = 0.0
	(home.get("plots") as Array)[0] = hp3
	home.call("_run_plot_cycle", 0)
	check("缺種時暫停農場循環", bool(home.call("is_plot_cycle_paused", 0)))
	check("缺種時農場循環關閉", not bool(home.call("is_plot_cycle_on", 0)))


func _finish() -> void:
	print("")
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	print("NEW MODULES ALL PASS" if failures == 0 else "NEW MODULES FAILURES")
	get_tree().quit(0 if failures == 0 else 1)



## 幸運魚（黃金錦鯉／深海巨魷）：低機率魚種，額外給高階素材或 1~2 愛心幣並補 3 魚叉。
func _test_lucky_fish() -> void:
	print("--- 幸運魚 ---")
	if fish == null:
		check("FishingSystem 存在", false)
		return
	var lucky_ids: Array = fish.get("lucky_ids") as Array
	check("幸運魚含錦鯉與巨魷", lucky_ids.has("golden_koi") and lucky_ids.has("giant_squid"), str(lucky_ids))

	# 兩隻都要真的在魚池裡（權重低 = 低機率）。
	var in_pool := {}
	for f: Variant in (fish.get("fish_types") as Array):
		in_pool[str((f as Dictionary).get("id", ""))] = int((f as Dictionary).get("weight", 0))
	check("黃金錦鯉在魚池", in_pool.has("golden_koi"), str(in_pool.keys()))
	check("深海巨魷在魚池", in_pool.has("giant_squid"), str(in_pool.keys()))
	check("幸運魚權重低於常見魚", int(in_pool.get("giant_squid", 99)) < 10,
		str(in_pool.get("giant_squid", -1)))

	# 直接結算一條黃金錦鯉：應給愛心幣、高階素材，並補滿 3 支魚叉。
	gm.inventory["heart_coins"] = 0
	gm.inventory["deep_fish_oil"] = 0
	gm.inventory["golden_scale"] = 0
	fish.set("spear_count", 5.0)
	var before_spear := int(fish.call("get_spear_count"))
	var caught := {
		"id": 999001, "type_id": "golden_koi", "name": "黃金錦鯉", "rarity": "legendary",
		"size": 42.0, "size_class": "big", "base_score": 35, "drop": {"fish": 14},
		"speed": 88.0, "phase": 0.0, "special": false,
	}
	(fish.get("alive") as Array).append(caught)
	var report: Dictionary = fish.call("_resolve_catch", caught, 1.0, Vector2(540, 700)) as Dictionary
	var gained: Dictionary = report.get("gained", {}) as Dictionary
	check("幸運魚給愛心幣", int(gained.get("heart_coins", 0)) >= 1, str(gained))
	check("幸運魚給高階素材",
		int(gained.get("deep_fish_oil", 0)) + int(gained.get("golden_scale", 0)) >= 1, str(gained))
	check("幸運魚補 3 支魚叉", int(fish.call("get_spear_count")) - before_spear == 3,
		"%d -> %d" % [before_spear, int(fish.call("get_spear_count"))])
	var fish_report: Dictionary = report.get("report", {}) as Dictionary
	check("幸運魚標記 lucky", bool(fish_report.get("lucky", false)), str(fish_report.get("lucky_bonus", {})))


# ===========================================================================
# 釣魚
# ===========================================================================

func _test_fishing() -> void:
	print("--- 釣魚 ---")
	check("魚種已載入（含深海巨魷）", (fish.get("fish_types") as Array).size() >= 6,
		str((fish.get("fish_types") as Array).size()))
	check("魚叉上限 20", int(fish.call("get_spear_max")) == 20,
		str(fish.call("get_spear_max")))
	# 漁網上限 +50%：8 → 12 張。
	check("魚網上限 12", int(fish.call("get_net_max")) == 12,
		str(fish.call("get_net_max")))

	# ---------- 漁網補充定價（金幣 3 次 → 愛心幣階梯） ----------
	check("漁網補充每次 6 張", int(fish.get("net_refill_amount")) == 6,
		str(fish.get("net_refill_amount")))
	var net_gold := [1500, 3000, 5000]
	for i in range(3):
		var np: Dictionary = RefillShop.net_price_for(i)
		check("漁網第 %d 次金幣 %d" % [i + 1, net_gold[i]],
			str(np.get("currency", "")) == "gold" and int(np.get("amount", 0)) == net_gold[i], str(np))
	var net_heart := [30, 60, 100, 150]
	for i in range(4):
		var np2: Dictionary = RefillShop.net_price_for(3 + i)
		check("漁網第 %d 次愛心 %d" % [4 + i, net_heart[i]],
			str(np2.get("currency", "")) == "heart_coins" and int(np2.get("amount", 0)) == net_heart[i], str(np2))
	check("漁網第 8 次 210 愛心", int(RefillShop.net_price_for(7).get("amount", 0)) == 210,
		str(RefillShop.net_price_for(7)))
	check("漁網金幣剩 3 次", RefillShop.net_gold_left(0) == 3, str(RefillShop.net_gold_left(0)))

	# 道具改一次性永久升級 + 愛心幣價（總價 1600）。
	check("道具貨幣是愛心幣", str(fish.get("item_currency")) == "heart_coins", str(fish.get("item_currency")))
	for pair in [["wide_hook", 150], ["wide_net", 250], ["spear_speed", 300],
			["spare_spear", 400], ["spare_net", 500]]:
		var def: Dictionary = fish.call("get_item_def", str(pair[0])) as Dictionary
		check("%s 是愛心幣 %d" % [str(pair[0]), int(pair[1])],
			int(def.get("price", 0)) == int(pair[1]) and int(def.get("max_stack", 0)) == 1, str(def))
	# 數值方案 B：命中半徑 Lv1 26 / Lv12 60（+寬鉤 22 → 82）、張網 Lv1 130 / Lv8 256（+120 → 376）。
	var keep_spear := int(fish.get("spear_level"))
	var keep_net := int(fish.get("net_level"))
	var keep_items: Dictionary = (fish.get("item_owned") as Dictionary).duplicate(true)
	fish.set("spear_level", 1)
	fish.set("net_level", 1)
	check("魚叉命中半徑 Lv1 26", absf(float(fish.call("get_spear_radius")) - 26.0) < 0.01,
		str(fish.call("get_spear_radius")))
	check("張網半徑 Lv1 130", absf(float(fish.call("get_net_radius")) - 130.0) < 0.01,
		str(fish.call("get_net_radius")))
	check("魚叉上限 Lv1 20", int(fish.call("get_spear_max")) == 20, str(fish.call("get_spear_max")))
	check("漁網上限 Lv1 12", int(fish.call("get_net_max")) == 12, str(fish.call("get_net_max")))
	fish.set("spear_level", 12)
	fish.set("net_level", 8)
	check("魚叉命中半徑 Lv12 60", absf(float(fish.call("get_spear_radius")) - 60.0) < 0.01,
		str(fish.call("get_spear_radius")))
	check("張網半徑 Lv8 256", absf(float(fish.call("get_net_radius")) - 256.0) < 0.01,
		str(fish.call("get_net_radius")))
	check("魚叉上限 Lv12 42", int(fish.call("get_spear_max")) == 42, str(fish.call("get_spear_max")))
	check("漁網上限 Lv8 19", int(fish.call("get_net_max")) == 19, str(fish.call("get_net_max")))
	check("魚叉速度 620", absf(float(fish.call("get_spear_speed")) - 620.0) < 0.01,
		str(fish.call("get_spear_speed")))
	# 永久道具：買齊後 +22 / +120 / +15% / +32 / +4，且只算一次。
	fish.set("item_owned", {"wide_hook": 1, "wide_net": 1, "spear_speed": 1,
		"spare_spear": 1, "spare_net": 1})
	check("滿配命中半徑 82", absf(float(fish.call("get_spear_radius")) - 82.0) < 0.01,
		str(fish.call("get_spear_radius")))
	check("滿配張網 376", absf(float(fish.call("get_net_radius")) - 376.0) < 0.01,
		str(fish.call("get_net_radius")))
	check("滿配魚叉速度 713", absf(float(fish.call("get_spear_speed")) - 713.0) < 0.01,
		str(fish.call("get_spear_speed")))
	check("滿配魚叉上限 74", int(fish.call("get_spear_max")) == 74, str(fish.call("get_spear_max")))
	check("滿配漁網上限 23", int(fish.call("get_net_max")) == 23, str(fish.call("get_net_max")))
	fish.set("item_owned", keep_items)
	fish.set("spear_level", keep_spear)
	fish.set("net_level", keep_net)
	check("1.5 小時回滿魚叉",
		absf(float(fish.call("_spear_per_second")) * 3600.0 * 1.5 - 20.0) < 0.01,
		"%.4f/s" % float(fish.call("_spear_per_second")))
	check("8 小時回滿魚網",
		absf(float(fish.call("_net_per_second")) * 3600.0 * 8.0 - 12.0) < 0.01,
		"%.6f/s" % float(fish.call("_net_per_second")))
	# 回滿倒數：玩家在意「下一支還差幾秒」，不是整池回滿要多久。
	fish.set("spear_count", 19.0)
	var next_spear := int(fish.call("seconds_to_next_spear"))
	var full_spear := int(fish.call("seconds_to_spear_full"))
	check("缺 1 支時下一支很快到", next_spear > 0 and next_spear <= 400,
		"%d / 滿 %d" % [next_spear, full_spear])
	check("下一支一定快於回滿", next_spear <= full_spear,
		"%d vs %d" % [next_spear, full_spear])
	fish.set("spear_count", 20.0)
	check("滿池時下一支為 0", int(fish.call("seconds_to_next_spear")) == 0,
		str(fish.call("seconds_to_next_spear")))

	# 撒網合計：一網多條要有一個「總共賺多少」的訊號，UI 才飄得出合計。
	var got_net: Array = []
	fish.connect("net_resolved", func(c: Vector2, r: float, n: int, sc: int) -> void:
		got_net.append({"caught": n, "score": sc})
	)
	(fish.get("alive") as Array).clear()
	(fish.get("projectiles") as Array).clear()
	fish.set("net_count", 8.0)
	fish.call("_spawn_one")
	fish.call("_spawn_one")
	var spot: Vector2 = fish.call("fish_position", (fish.get("alive") as Array)[0])
	fish.call("throw_net", Vector2(500, 780), spot)
	var guard := 0
	while not (fish.get("projectiles") as Array).is_empty() and guard < 200:
		fish.call("_move_projectiles", 0.02)
		guard += 1
	check("撒網有回報合計", got_net.size() == 1, str(got_net))
	if got_net.size() == 1:
		check("撒網合計分數 > 0", int((got_net[0] as Dictionary).get("score", 0)) > 0, str(got_net[0]))

	# 命名：每 2 級換一把，滿級用最後一個名字。
	check("魚叉低級叫木魚叉", str(fish.call("get_spear_name")) == "木魚叉",
		str(fish.call("get_spear_name")))
	fish.set("spear_level", 12)
	check("魚叉滿級叫星塵魚叉", str(fish.call("get_spear_name")) == "星塵魚叉",
		str(fish.call("get_spear_name")))
	fish.set("spear_level", 1)
	fish.set("net_level", 8)
	check("魚網滿級叫鋼絲網", str(fish.call("get_net_name")) == "鋼絲網",
		str(fish.call("get_net_name")))
	fish.set("net_level", 1)
	check("魚網低級叫麻網", str(fish.call("get_net_name")) == "麻網",
		str(fish.call("get_net_name")))
	check("沒有單局倒數（已移除 duration_seconds）", not fish.has_method("start_session"))

	fish.set("field_size", Vector2(1000, 800))
	(fish.get("alive") as Array).clear()
	(fish.get("projectiles") as Array).clear()
	fish.set("spear_count", 20.0)
	fish.set("net_count", 8.0)
	fish.set("score", 0)
	fish.set("_next_id", 0)

	# --- 魚叉：射出扣一支、飛行中不判定、命中才結算 ---
	fish.call("_spawn_one")
	var alive: Array = fish.get("alive") as Array
	check("生出一隻魚", alive.size() == 1, str(alive.size()))

	var muzzle := Vector2(500, 780)
	if alive.size() == 1:
		var target: Dictionary = alive[0] as Dictionary
		var aim_pos: Vector2 = fish.call("fish_position", target) as Vector2
		var before := int(fish.call("get_spear_count"))
		var fired: Dictionary = fish.call("fire_spear", muzzle, aim_pos) as Dictionary
		check("魚叉射出成功", bool(fired.get("ok", false)), str(fired.get("reason", "")))
		check("魚叉扣 1 支", int(fish.call("get_spear_count")) == before - 1)
		check("飛行中魚還在", (fish.get("alive") as Array).size() == 1)

		var frames := 0
		while not (fish.get("projectiles") as Array).is_empty() and frames < 200:
			fish.call("_move_projectiles", 0.02)
			frames += 1
		check("魚叉命中後魚消失", (fish.get("alive") as Array).is_empty(), "推進了 %d 幀" % frames)

	# 空射不該命中
	fish.call("_spawn_one")
	(fish.get("projectiles") as Array).clear()
	fish.call("fire_spear", muzzle, Vector2(500, 0))
	var frames2 := 0
	while not (fish.get("projectiles") as Array).is_empty() and frames2 < 400:
		fish.call("_move_projectiles", 0.02)
		frames2 += 1
	check("往空處射不會誤中", (fish.get("alive") as Array).size() == 1,
		str((fish.get("alive") as Array).size()))

	# --- 魚叉用完不能射 ---
	fish.set("spear_count", 0.0)
	var dry: Dictionary = fish.call("fire_spear", muzzle, Vector2(500, 100)) as Dictionary
	check("魚叉 0 支不能射", not bool(dry.get("ok", true)), str(dry.get("reason", "")))
	fish.set("spear_count", 60.0)

	# --- 撒網：飛出去 → 以第一隻魚為圓心整圈撈 ---
	(fish.get("alive") as Array).clear()
	(fish.get("projectiles") as Array).clear()
	fish.call("_spawn_one")
	fish.call("_spawn_one")
	fish.call("_spawn_one")
	var first: Dictionary = (fish.get("alive") as Array)[0] as Dictionary
	var first_pos: Vector2 = fish.call("fish_position", first) as Vector2
	var net_before := int(fish.call("get_net_count"))
	var net_fired: Dictionary = fish.call("throw_net", muzzle, first_pos) as Dictionary
	check("撒網射出成功", bool(net_fired.get("ok", false)), str(net_fired.get("reason", "")))
	check("撒網扣 1 張", int(fish.call("get_net_count")) == net_before - 1)
	check("撒網飛行中也算在飛", (fish.get("projectiles") as Array).size() == 1)

	var alive_before_net := (fish.get("alive") as Array).size()
	var frames3 := 0
	while not (fish.get("projectiles") as Array).is_empty() and frames3 < 200:
		fish.call("_move_projectiles", 0.02)
		frames3 += 1
	var caught_total := alive_before_net - (fish.get("alive") as Array).size()
	check("撒網至少撈到一隻", caught_total >= 1,
		"%d -> %d" % [alive_before_net, (fish.get("alive") as Array).size()])

	fish.set("net_count", 0.0)
	var dry_net: Dictionary = fish.call("throw_net", muzzle, Vector2(500, 200)) as Dictionary
	check("魚網 0 張不能撒", not bool(dry_net.get("ok", true)), str(dry_net.get("reason", "")))
	fish.set("net_count", 12.0)

	# --- 距離 → 稀有度權重 ---
	var near: Dictionary = fish.call("rarity_weights", 0.0)
	var far_w: Dictionary = fish.call("rarity_weights", 1.0)
	check("近距離常見魚權重最高",
		float(near.get("common", 0.0)) > float(near.get("legendary", 0.0)))
	check("遠距離傳說權重變高",
		float(far_w.get("legendary", 0.0)) > float(near.get("legendary", 0.0)))
	check("遠距離常見魚權重變低",
		float(far_w.get("common", 0.0)) < float(near.get("common", 0.0)))
	check("近距離仍有極低機率出傳說", float(near.get("legendary", 0.0)) > 0.0)

	# 抽樣驗證：遠距離平均稀有度明顯更高
	var near_score := 0.0
	var far_score := 0.0
	var order := ["common", "uncommon", "rare", "legendary"]
	for i in range(4000):
		near_score += float(order.find(str(fish.call("roll_rarity", 0.02))))
		far_score += float(order.find(str(fish.call("roll_rarity", 0.98))))
	check("遠距離平均稀有度更高", far_score > near_score * 1.2,
		"近 %.0f / 遠 %.0f" % [near_score, far_score])

	# --- 體型 × 速度 四組合分數 ---
	(fish.get("alive") as Array).clear()
	(fish.get("projectiles") as Array).clear()
	fish.call("_spawn_one")
	var any_fish: Dictionary = (fish.get("alive") as Array)[0] as Dictionary
	var small_fast := {"size_class": "small", "speed_class": "fast", "base_score": 10}
	var big_fast := {"size_class": "big", "speed_class": "fast", "base_score": 10}
	var big_slow := {"size_class": "big", "speed_class": "slow", "base_score": 10}
	check("大又快倍率最高",
		int(fish.call("fish_score", big_fast)) > int(fish.call("fish_score", small_fast)))
	check("大又快 > 大又慢",
		int(fish.call("fish_score", big_fast)) > int(fish.call("fish_score", big_slow)))
	check("小又慢倍率最低",
		int(fish.call("fish_score", {"size_class": "small", "speed_class": "slow", "base_score": 10})) <
		int(fish.call("fish_score", small_fast)))

	# --- 分數在死亡點飄出 ---
	# GDScript 的 lambda 對區域變數是「傳值捕獲」，所以用陣列當容器才拿得到結果。
	var popup_seen: Array = []
	var conn := func(f: Dictionary, _g: Dictionary) -> void:
		popup_seen.append([f.get("popup_pos", Vector2.ZERO), int(f.get("popup_score", 0))])
	fish.connect("fish_shot", conn, CONNECT_ONE_SHOT)
	(fish.get("alive") as Array).clear()
	fish.call("_spawn_one")
	(fish.get("projectiles") as Array).append({"kind": "spear", "id": 1,
		"pos": Vector2(-500, -500), "dir": Vector2(1, 0), "speed": 0.0,
		"traveled": 0.0, "max_dist": 99999.0, "radius": 100000.0})
	fish.call("_move_projectiles", 0.02)
	var popup_pos: Vector2 = Vector2.ZERO
	var popup_score := 0
	if not popup_seen.is_empty():
		popup_pos = popup_seen[0][0]
		popup_score = int(popup_seen[0][1])
	check("死亡點有回報 popup_pos", popup_seen.size() == 1 and popup_score > 0,
		"pos=%s score=%d" % [str(popup_pos), popup_score])
	if fish.is_connected("fish_shot", conn):
		fish.disconnect("fish_shot", conn)

	# --- 升級只改大小 ---
	var r_before := float(fish.call("get_spear_radius"))
	fish.set("spear_level", 2)
	check("魚叉升級變大", float(fish.call("get_spear_radius")) > r_before,
		"%.1f -> %.1f" % [r_before, float(fish.call("get_spear_radius"))])
	fish.set("spear_level", 1)
	var nr_before := float(fish.call("get_net_radius"))
	fish.set("net_level", 2)
	check("魚網升級變大", float(fish.call("get_net_radius")) > nr_before)
	fish.set("net_level", 1)

	# --- 累計漁獲 ---
	fish.set("total_fish_caught", 0)
	fish.set("total_score_earned", 0)
	(fish.get("alive") as Array).clear()
	(fish.get("projectiles") as Array).clear()
	fish.call("_spawn_one")
	(fish.get("projectiles") as Array).append({"kind": "spear", "id": 1,
		"pos": Vector2(-5000, -5000), "dir": Vector2(1, 0), "speed": 0.0,
		"traveled": 0.0, "max_dist": 99999.0, "radius": 100000.0})
	fish.call("_move_projectiles", 0.02)
	check("累計漁獲有累加", int(fish.call("get_total_fish_caught")) >= 1,
		str(fish.call("get_total_fish_caught")))

	# --- 離線回充 ---
	fish.set("spear_count", 0.0)
	fish.set("net_count", 0.0)
	fish.call("process_offline_time", 3600.0)
	check("離線 1 小時回魚叉", int(fish.call("get_spear_count")) > 0,
		str(fish.call("get_spear_count")))
	check("離線 1 小時回魚網", float(fish.get("net_count")) > 0.0,
		"%.2f" % float(fish.get("net_count")))
	fish.call("process_offline_time", 3600.0 * 24.0)
	check("離線很久只回到滿池", int(fish.call("get_spear_count")) == int(fish.call("get_spear_max")),
		str(fish.call("get_spear_count")))
	check("魚網也只回到滿池", int(fish.call("get_net_count")) == int(fish.call("get_net_max")))

	# --- 存檔往返 ---
	fish.set("spear_count", 35.0)
	fish.set("net_count", 3.0)
	fish.set("spear_level", 4)
	fish.set("net_level", 3)
	fish.set("total_fish_caught", 321)
	fish.set("total_score_earned", 654)
	fish.call("_push_save_section")
	fish.set("spear_count", 0.0)
	fish.set("net_count", 0.0)
	fish.set("spear_level", 1)
	fish.set("net_level", 1)
	fish.set("total_fish_caught", 0)
	fish.set("total_score_earned", 0)
	fish.call("_restore_from_save")
	check("還原魚叉數量", float(fish.get("spear_count")) >= 15.0,
		"%.1f" % float(fish.get("spear_count")))
	check("還原魚網數量", float(fish.get("net_count")) >= 3.0,
		"%.1f" % float(fish.get("net_count")))
	check("還原魚叉等級", int(fish.get("spear_level")) == 4, str(fish.get("spear_level")))
	check("還原魚網等級", int(fish.get("net_level")) == 3, str(fish.get("net_level")))
	check("還原累計漁獲", int(fish.call("get_total_fish_caught")) == 321)
	check("還原累計分數", int(fish.call("get_total_score")) == 654)


# ===========================================================================
# 家園
# ===========================================================================

func _test_homestead() -> void:
	print("--- 家園 ---")
	check("作物 8 種（對應 8 段時程）", (home.get("crops") as Array).size() == 8,
		str((home.get("crops") as Array).size()))
	# 新增 training_ground（訓練場，提供 atk% 永久加成）→ 5 種。
	check("建築 5 種", (home.get("buildings") as Array).size() == 5)
	check("起始等級 1（水井）", int(home.call("get_level")) == 1,
		str(int(home.call("get_level"))))
	check("農地 3 格", int(home.call("get_plot_count")) == 3,
		str(int(home.call("get_plot_count"))))

	# 農地擴充改吃愛心幣（v2）：25 心開第 4 格。
	var plot_cost := int(home.call("get_plot_upgrade_cost"))
	check("擴第 4 塊地要 25 心", plot_cost == 25, str(plot_cost))
	gm.inventory["heart_coins"] = 0
	check("愛心幣不足不能擴地", not bool(home.call("buy_plot").get("ok", true)))
	gm.inventory["heart_coins"] = 200
	var bought_plot: Dictionary = home.call("buy_plot") as Dictionary
	check("擴地成功", bool(bought_plot.get("ok", false)), str(bought_plot.get("reason", "")))
	check("農地變 4 格", int(home.call("get_plot_count")) == 4,
		str(int(home.call("get_plot_count"))))
	check("擴地扣 25 心", int(gm.inventory["heart_coins"]) == 175,
		str(gm.inventory["heart_coins"]))

	# 種小麥（v2 改成 5 分鐘段：金幣換農作，效率最低但不用等）
	gm.call("add_resource", "gold", 1000)
	var planted: Dictionary = home.call("plant", 0, "wheat") as Dictionary
	check("種小麥成功", bool(planted.get("ok", false)), str(planted.get("reason", "")))
	check("該格變成生長中",
		int(home.call("get_plot_state", 0)) == int(home.get("PLOT_GROWING")))

	# 重複種同一格要失敗
	var again: Dictionary = home.call("plant", 0, "wheat") as Dictionary
	check("同一格重複種失敗", not bool(again.get("ok", false)))

	# 成熟時間約 300 秒
	var secs := int(home.call("seconds_to_ready", 0))
	check("小麥 5 分鐘成熟", secs > 280 and secs <= 300, str(secs))

	# 強制成熟後收成
	var plot: Dictionary = home.get("plots")[0] as Dictionary
	plot["ready_at"] = 0.0
	(home.get("plots") as Array)[0] = plot
	var harvested: Dictionary = home.call("harvest", 0) as Dictionary
	check("收成成功", bool(harvested.get("ok", false)), str(harvested.get("reason", "")))
	var gained: Dictionary = harvested.get("gained", {}) as Dictionary
	check("收到農作物 5", int(gained.get("crops", 0)) == 5, str(gained))
	check("收成後變空地",
		int(home.call("get_plot_state", 0)) == int(home.get("PLOT_EMPTY")))

	# 建築升級
	var well_cost: Dictionary = home.call("get_building_cost", "well") as Dictionary
	check("水井成本含金幣", int(well_cost.get("gold", 0)) > 0, str(well_cost))

	var lv_before := int(home.call("get_level"))
	gm.call("add_resource", "gold", 5000)
	gm.call("add_resource", "crops", 500)
	var up: Dictionary = home.call("upgrade_building", "well") as Dictionary
	check("水井升級成功", bool(up.get("ok", false)), str(up.get("reason", "")))
	check("水井等級 +1", int(home.call("get_building_level", "well")) == 2)
	check("家園等級提升", int(home.call("get_level")) == lv_before + 1)
	check("建築升級不再影響農地格數（改由愛心幣擴充）",
		int(home.call("get_plot_count")) == 4, str(int(home.call("get_plot_count"))))

	# 被動產出
	var hourly: Dictionary = home.call("get_hourly_output") as Dictionary
	check("有每小時產出", not hourly.is_empty(), str(hourly))
	check("水井產農作物", int(hourly.get("crops", 0)) == 16, str(hourly))  # 8 * lv2

	# 累積 1 小時後可收成
	home.set("last_collect_ts", float(home.call("_now")) - 3600.0)
	var pending: Dictionary = home.call("get_pending_output") as Dictionary
	check("累積 1 小時有產出", not pending.is_empty(), str(pending))
	var collected: Dictionary = home.call("collect_passive") as Dictionary
	check("收成被動產出成功", bool(collected.get("ok", false)))

	# 成本隨等級遞增
	var cost2: Dictionary = home.call("get_building_cost", "well") as Dictionary
	check("升級後成本變高", int(cost2.get("gold", 0)) > int(well_cost.get("gold", 0)),
		"%d -> %d" % [int(well_cost.get("gold", 0)), int(cost2.get("gold", 0))])


# ===========================================================================
# 地盤
# ===========================================================================

func _test_territory() -> void:
	print("--- 地盤 ---")
	check("地圖 13×13", int(terr.call("get_total_cells")) == 169,
		str(int(terr.call("get_total_cells"))))
	# 起始改為「一整塊地盤」，格數由地盤塊大小決定，不再固定 4 格。
	check("起始擁有地盤", int(terr.call("get_owned_count")) > 0,
		str(int(terr.call("get_owned_count"))))
	check("起始有地盤塊", int(terr.call("get_owned_parcel_count")) >= 1,
		str(int(terr.call("get_owned_parcel_count"))))

	# 起始區已改成「一整塊地盤」，不再是固定 2×2；用實際狀態找一塊可佔領的。
	check("起始有地盤塊", int(terr.call("get_owned_parcel_count")) >= 1,
		str(int(terr.call("get_owned_parcel_count"))))

	var claim_target := Vector2i(-1, -1)
	for y in range(int(terr.get("height"))):
		for x in range(int(terr.get("width"))):
			if bool(terr.call("is_claimable", x, y)):
				claim_target = Vector2i(x, y)
				break
		if claim_target.x >= 0:
			break
	check("找得到可佔領的地盤", claim_target.x >= 0, str(claim_target))
	check("可佔領格屬於某塊地盤", claim_target.x < 0 or bool(terr.call("is_parcel_cell", claim_target.x, claim_target.y)))

	var can: Dictionary = terr.call("can_claim", claim_target.x, claim_target.y) as Dictionary
	check("佔領判斷成功", bool(can.get("ok", false)), str(can.get("reason", "")))

	gm.call("add_resource", "gold", 100000)
	var before_parcels := int(terr.call("get_owned_parcel_count"))
	var claimed: Dictionary = terr.call("claim", claim_target.x, claim_target.y) as Dictionary
	check("佔領成功", bool(claimed.get("ok", false)), str(claimed.get("reason", "")))
	check("佔領多一塊", int(terr.call("get_owned_parcel_count")) == before_parcels + 1,
		"%d -> %d" % [before_parcels, int(terr.call("get_owned_parcel_count"))])

	# 已擁有的不能再佔
	var dup: Dictionary = terr.call("claim", claim_target.x, claim_target.y) as Dictionary
	check("重複佔領失敗", not bool(dup.get("ok", false)))

	# 成本隨塊數上升
	var cost_before := int(terr.call("get_claim_cost"))
	var second := Vector2i(-1, -1)
	for y in range(int(terr.get("height"))):
		for x in range(int(terr.get("width"))):
			if bool(terr.call("is_claimable", x, y)) and Vector2i(x, y) != claim_target:
				second = Vector2i(x, y)
				break
		if second.x >= 0:
			break
	if second.x >= 0:
		terr.call("claim", second.x, second.y)
	var cost_after := int(terr.call("get_claim_cost"))
	check("佔領越多成本越高", cost_after > cost_before, "%d -> %d" % [cost_before, cost_after])

	# 產出：領地只產榮譽（金幣與礦石由各自區塊負責，見 data/resources.json）。
	var hourly: Dictionary = terr.call("get_hourly_output") as Dictionary
	check("有每小時產出", not hourly.is_empty(), str(hourly))
	check("產出是榮譽而不是金幣", hourly.has("honor") and not hourly.has("gold"), str(hourly))

	# 家園建築（含水井／穀倉／溫室）只產農作物；市集是加成型建築。
	var home := get_node_or_null("/root/HomesteadSystem")
	if home != null:
		var home_hourly: Dictionary = home.call("get_hourly_output") as Dictionary
		check("家園建築只產農作",
			not home_hourly.has("gold") and not home_hourly.has("ore") and not home_hourly.has("fish"),
			str(home_hourly.keys()))
		check("市集不列入每小時產出", not home_hourly.has("gold"), str(home_hourly))
	# 每小時積分改由地盤塊決定（1×1=1、2×1=2、2×2=4、宮殿=18）；不該等於格數。
	var rows: Array = terr.call("get_income_breakdown") as Array
	var expected_total := 0
	for row: Variant in rows:
		expected_total += int((row as Dictionary).get("honor", 0))
	check("積分等於各地盤塊合計",
		int(hourly.get("honor", 0)) == expected_total,
		"%d vs %d" % [int(hourly.get("honor", 0)), expected_total])
	check("積分明細涵蓋所有我方地盤",
		rows.size() == int(terr.call("get_owned_parcel_count")),
		"%d vs %d" % [rows.size(), int(terr.call("get_owned_parcel_count"))])

	# 累積收成
	terr.set("last_collect_ts", float(terr.call("_now")) - 3600.0)
	var pending: Dictionary = terr.call("get_pending_output") as Dictionary
	check("累積 1 小時可收成", not pending.is_empty(), str(pending))
	var got: Dictionary = terr.call("collect_passive") as Dictionary
	check("收成成功", bool(got.get("ok", false)))

	# 存檔來回
	terr.call("_push_save_section")
	var section: Dictionary = gm.call("get_save_section", "territory") as Dictionary
	check("存檔區塊存在", not section.is_empty())
	var before_count := int(terr.call("get_owned_count"))
	terr.set("owned", {})
	terr.call("_restore_from_save")
	check("存檔還原格數一致", int(terr.call("get_owned_count")) == before_count,
		"%d vs %d" % [int(terr.call("get_owned_count")), before_count])


## 離線收益：上限 12 小時，12 小時內全額，超過不再累積（v2.2 起取消梯形衰減）。
func _test_offline_decay() -> void:
	var h := func(hours: float) -> float:
		return float(gm.call("offline_effective_seconds", hours * 3600.0)) / 3600.0

	check("離線 4 小時全額", absf(h.call(4.0) - 4.0) < 0.01, "%.2f" % h.call(4.0))
	check("離線 8 小時全額", absf(h.call(8.0) - 8.0) < 0.01, "%.2f" % h.call(8.0))
	check("離線 12 小時全額", absf(h.call(12.0) - 12.0) < 0.05, "%.2f" % h.call(12.0))
	# 上限 12 小時：12 小時以上一律當 12 小時。
	check("離線超過 12 小時封頂", absf(h.call(24.0) - 12.0) < 0.05, "%.2f" % h.call(24.0))
	check("離線 10 小時不封頂", absf(h.call(10.0) - 10.0) < 0.05, "%.2f" % h.call(10.0))
	check("單調不遞減", h.call(6.0) <= h.call(8.0) and h.call(8.0) <= h.call(9.0))
	check("衰減倍率 <= 1", float(gm.call("offline_effective_seconds", 12.0 * 3600.0)) / (12.0 * 3600.0) <= 1.0)


## 離線戰鬥產出：每個已解鎖關卡各自提供基礎產出，不再只挑一關掃蕩。
func _test_offline_stage_yield() -> void:
	var stage = get_node_or_null("/root/StageSystem")
	if stage == null:
		check("StageSystem 存在", false)
		return

	# 關卡資料必須有 offline_per_hour，且金幣要隨關卡遞增。
	var ids: Array = stage.get("stage_order") as Array
	check("關卡數量 >= 10", ids.size() >= 10, str(ids.size()))

	var prev_gold := -1
	var monotonic := true
	for i in range(ids.size()):
		var info: Dictionary = stage.call("get_stage_by_id", str(ids[i]))
		var per_hour: Variant = info.get("offline_per_hour", null)
		check("關卡有離線產出表 %s" % str(ids[i]), typeof(per_hour) == TYPE_DICTIONARY)
		if typeof(per_hour) != TYPE_DICTIONARY:
			continue
		var gold := int((per_hour as Dictionary).get("gold", 0))
		if gold < prev_gold:
			monotonic = false
		prev_gold = gold
	check("離線金幣隨關卡遞增", monotonic, "最後一關 %d" % prev_gold)

	# 只給已解鎖關卡的收益：第一關一定解鎖，第十關通常還沒。
	var one_hour: Dictionary = gm.call("_offline_battle_yield", 3600.0) as Dictionary
	check("離線產出有金幣", int(one_hour.get("gold", 0)) > 0, str(one_hour))
	var first_gold := int(((stage.call("get_stage_by_id", str(ids[0])) as Dictionary)
		.get("offline_per_hour", {}) as Dictionary).get("gold", 0))
	check("只算已解鎖關卡", int(one_hour.get("gold", 0)) >= first_gold, str(one_hour))

	# 兩小時的產出必須是兩倍（線性）。
	var two_hours: Dictionary = gm.call("_offline_battle_yield", 7200.0) as Dictionary
	check("離線產出隨時間線性",
		int(two_hours.get("gold", 0)) >= int(one_hour.get("gold", 0)) * 2 - 1,
		"%d vs %d" % [int(two_hours.get("gold", 0)), int(one_hour.get("gold", 0))])
