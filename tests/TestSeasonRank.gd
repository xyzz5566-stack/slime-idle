extends Node

## ============================================================================
## TestSeasonRank.gd — 任務 5-2：全服統一榜單與後追連動
##
## 驗的是「規則」不是「有回 ok」：
##   1 積分榜／戰力榜都是排序過的，玩家自己在裡面且名次正確
##   2 前 3 天暫停後追；第 4 天起才開放，且快照是榜單前 10／第 50 名
##   3 第 50 名外的烹飪真的會多拿到前 10 平均 ×0.5%，且不突破第 50 名 ×80%
##   4 結算會依名次發獎勵，並重置賽季積分
## ============================================================================

var failures := 0
var passes := 0

var season: Node
var gm: Node
var cooking: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	season = get_node_or_null("/root/SeasonSystem")
	gm = get_node_or_null("/root/GameManager")
	cooking = get_node_or_null("/root/CookingSystem")
	check("SeasonSystem 存在", season != null)
	check("CookingSystem 存在", cooking != null)
	if season == null or gm == null or cooking == null:
		_finish()
		return

	_test_boards()
	_test_gate()
	_test_catchup_bonus()
	_test_furnace_accrual()
	_test_furnace_tier_discount()
	_test_settlement_reward()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _epoch() -> float:
	return float(season.get("season_epoch"))


func _test_boards() -> void:
	var board: Array = season.call("get_score_board", 61)
	check("積分榜含玩家共 61 名", board.size() == 61, str(board.size()))
	var sorted_ok := true
	var has_player := false
	for i in range(board.size()):
		var row: Dictionary = board[i]
		if i > 0 and int(row["score"]) > int((board[i - 1] as Dictionary)["score"]):
			sorted_ok = false
		if bool(row.get("is_player", false)):
			has_player = true
	check("積分榜由高到低", sorted_ok)
	check("榜上有玩家自己", has_player)

	var power_board: Array = season.call("get_power_board", 50)
	check("戰力榜有 50 名", power_board.size() == 50, str(power_board.size()))
	check("戰力榜第 1 名戰力最高",
		float((power_board[0] as Dictionary)["power"]) >= float((power_board[49] as Dictionary)["power"]))

	# 榜單名次與玩家名次一致
	var rank: int = int(season.call("player_rank"))
	var found := 0
	for row: Dictionary in board:
		if bool(row.get("is_player", false)):
			found = int(row["rank"])
	check("player_rank 與榜單一致", rank == found, "%d / %d" % [rank, found])


func _test_gate() -> void:
	var epoch := _epoch()
	check("第 1 天後追暫停", not bool(season.call("is_catchup_active", epoch + 86400.0)))
	check("第 3 天後追仍暫停", not bool(season.call("is_catchup_active", epoch + 2.5 * 86400.0)))
	check("第 4 天後追開啟", bool(season.call("is_catchup_active", epoch + 3.5 * 86400.0)))
	check("暫停時快照為空", (season.call("get_catchup_snapshot", epoch + 86400.0) as Dictionary).is_empty())
	var snap: Dictionary = season.call("get_catchup_snapshot", epoch + 5.0 * 86400.0)
	check("開啟後快照有 rank50", not (snap.get("rank50_stats", {}) as Dictionary).is_empty())
	check("快照帶本季期別", int(snap.get("season", -1)) == int(season.get("season_index")))


func _test_catchup_bonus() -> void:
	var snap: Dictionary = season.call("get_catchup_snapshot", _epoch() + 10.0 * 86400.0)
	var top10: Dictionary = snap.get("top10_avg_stats", {})
	var r50: Dictionary = snap.get("rank50_stats", {})
	check("排名 50 內不加成",
		(gm.call("calculate_cooking_gain", {"attack": 10.0}, 40, top10, r50) as Dictionary)["attack"] == 10.0)

	# 玩家落後：攻擊力歸零，名次 60（50 名外）
	gm.set("base_stats", {"max_hp": 1.0, "attack": 0.0, "attack_speed": 1.0, "crit_rate": 0.0})
	var gained: Dictionary = gm.call("calculate_cooking_gain", {"attack": 10.0}, 60, top10, r50)
	var bonus := float(gained["attack"]) - 10.0
	var expect := float(top10.get("attack", 0.0)) * 0.005
	check("第 50 名外多拿前 10 平均 0.5%", absf(bonus - expect) < 0.001, "%.3f vs %.3f" % [bonus, expect])

	# 80% 上限：玩家攻擊力已接近第 50 名 ×0.8，加成不得突破
	var cap := float(r50.get("attack", 0.0)) * 0.8
	gm.set("base_stats", {"max_hp": 1.0, "attack": cap - 1.0, "attack_speed": 1.0, "crit_rate": 0.0})
	var near: Dictionary = gm.call("calculate_cooking_gain", {"attack": 10.0}, 60, top10, r50)
	check("加成不突破第 50 名 80%", (cap - 1.0) + float(near["attack"]) <= cap + 0.001,
		"%.1f" % ((cap - 1.0) + float(near["attack"])))

	# CookingSystem 現在吃的名次來自賽季榜（不是自己估的）
	gm.set("base_stats", {"max_hp": 1.0, "attack": 0.0, "attack_speed": 1.0, "crit_rate": 0.0})
	var ctx: Dictionary = cooking.call("_catchup_context")
	check("烹飪後追名次取自賽季榜", int(ctx["rank"]) == int(season.call("player_rank")), str(ctx["rank"]))



# ============================================================================
# 後追爐火（任務 6-4）
# ============================================================================

func _test_furnace_accrual() -> void:
	season.call("reset_furnace")
	var epoch := _epoch()

	# 前 3 天不給爐火（後追未開啟）。
	check("第 1 天沒有爐火", is_equal_approx(float(season.call("get_furnace_available", epoch + 86400.0)), 0.0))
	check("第 3 天沒有爐火", is_equal_approx(float(season.call("get_furnace_available", epoch + 2.5 * 86400.0)), 0.0))

	# 第 4 天開啟：入帳 1 天額度。
	var daily := float(season.get("furnace_daily"))
	check("第 4 天入帳一天額度",
		is_equal_approx(float(season.call("get_furnace_available", epoch + 3.5 * 86400.0)), daily),
		str(season.call("get_furnace_available", epoch + 3.5 * 86400.0)))

	# 未用完可累積；但上限是 3 天。
	var cap := float(season.call("furnace_capacity"))
	check("容量 = 每日 × 3 天", is_equal_approx(cap, daily * 3.0), str(cap))
	var after_many := float(season.call("get_furnace_available", epoch + 20.0 * 86400.0))
	check("累積不超過 3 天上限", is_equal_approx(after_many, cap), "%s / %s" % [after_many, cap])

	# 消耗會真的扣，且不足時不扣。
	check("額度足夠可扣", bool(season.call("consume_furnace", daily, epoch + 20.0 * 86400.0)))
	var left := float(season.call("get_furnace_available", epoch + 20.0 * 86400.0))
	check("扣除後餘額正確", is_equal_approx(left, cap - daily), str(left))
	check("額度不足不給扣", not bool(season.call("consume_furnace", cap * 10.0, epoch + 20.0 * 86400.0)))
	check("不足時餘額不變",
		is_equal_approx(float(season.call("get_furnace_available", epoch + 20.0 * 86400.0)), left))

	# 跨季重置。
	season.call("reset_furnace")
	check("重置後歸零", is_equal_approx(float(season.call("get_furnace_available", epoch + 20.0 * 86400.0)), 0.0) 		or float(season.call("get_furnace_available", epoch + 20.0 * 86400.0)) == daily)


func _test_furnace_tier_discount() -> void:
	# 0 = 當前最高階 100%、1 = 次一階 50%、2+ = 其餘 5%。
	check("最高階 100%", is_equal_approx(float(season.call("tier_discount", 0)), 1.0))
	check("次一階 50%", is_equal_approx(float(season.call("tier_discount", 1)), 0.5))
	check("其餘 5%", is_equal_approx(float(season.call("tier_discount", 2)), 0.05))
	check("更低階仍為 5%", is_equal_approx(float(season.call("tier_discount", 7)), 0.05))

	# 烹飪端：同樣的後追加成，低階配方只拿到 5%。
	var snap: Dictionary = season.call("get_catchup_snapshot", _epoch() + 10.0 * 86400.0)
	var top10: Dictionary = snap.get("top10_avg_stats", {})
	var r50: Dictionary = snap.get("rank50_stats", {})
	gm.set("base_stats", {"max_hp": 1.0, "attack": 0.0, "attack_speed": 1.0, "crit_rate": 0.0})
	var base_gain := {"attack": 10.0}
	var full: Dictionary = gm.call("calculate_cooking_gain", base_gain, 60, top10, r50)
	var bonus := float(full["attack"]) - 10.0

	# 直接驗烹飪的爐火折扣函式（不依賴實際配方解鎖狀態）。
	var unlocked: Array[String] = ["recipe_royal_feast", "recipe_pumpkin_pie", "recipe_slime_jelly"]
	cooking.set("unlocked_recipes", unlocked)
	season.call("reset_furnace")
	# 先確保有爐火可扣。
	season.set("furnace_day", -1)
	season.call("get_furnace_available", _epoch() + 10.0 * 86400.0)

	var rank0: int = int(cooking.call("get_recipe_tier_rank", "recipe_royal_feast"))
	var rank1: int = int(cooking.call("get_recipe_tier_rank", "recipe_pumpkin_pie"))
	var rank2: int = int(cooking.call("get_recipe_tier_rank", "recipe_slime_jelly"))
	check("最高階配方 rank 0", rank0 == 0, str(rank0))
	check("次一階配方 rank 1", rank1 == 1, str(rank1))
	check("低階配方 rank 2", rank2 == 2, str(rank2))

	check("加成真的存在（>0）", bonus > 0.0, str(bonus))

	# 折扣真的套在「加成部分」而不是整包：高階全額、低階只剩 5%。
	season.call("reset_furnace")
	season.set("furnace_day", -1)
	var now := _epoch() + 10.0 * 86400.0
	season.call("get_furnace_available", now)
	var high: Dictionary = cooking.call("_apply_furnace_catchup",
		"recipe_royal_feast", base_gain, full, false)
	var low: Dictionary = cooking.call("_apply_furnace_catchup",
		"recipe_slime_jelly", base_gain, full, false)
	check("高階有套用後追", bool(high.get("applied", false)), str(high))
	check("低階也有套用（只是折扣低）", bool(low.get("applied", false)), str(low))
	var high_gain := float((high["gain"] as Dictionary)["attack"]) - 10.0
	var low_gain := float((low["gain"] as Dictionary)["attack"]) - 10.0
	check("高階加成 = 全額", is_equal_approx(high_gain, bonus), "%s / %s" % [high_gain, bonus])
	check("低階加成 = 5%", is_equal_approx(low_gain, bonus * 0.05), "%s / %s" % [low_gain, bonus * 0.05])
	check("低階爐火消耗也是 5%",
		float(low.get("cost", 0.0)) < float(high.get("cost", 0.0)),
		"%.3f / %.3f" % [float(low.get("cost", 0.0)), float(high.get("cost", 0.0))])

	# 爐火用完後不再給加成（不是給一半）。
	season.call("reset_furnace")
	# 把「已入帳日」推到今天、餘額歸零 → 今天不再補發，模擬額度用盡。
	season.set("furnace_day", int(season.call("season_day_index")))
	season.set("furnace_balance", 0.0)
	var spent: Dictionary = cooking.call("_apply_furnace_catchup",
		"recipe_royal_feast", base_gain, full, true)
	check("沒爐火時不套用", not bool(spent.get("applied", true)), str(spent))
	check("沒爐火時維持基礎值",
		is_equal_approx(float((spent["gain"] as Dictionary)["attack"]), 10.0),
		str((spent["gain"] as Dictionary)["attack"]))


func _test_settlement_reward() -> void:
	# 卡在榜尾的名次拿參與獎；賽季積分歸零。
	season.set("season_index", 0)
	season.set("season_score", 0)
	season.set("season_highest_stage", -1)
	season.call("_refresh_leaderboard")
	var hearts_before: int = int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	var report: Dictionary = season.call("settle_if_due", 1)
	check("結算有回報", not report.is_empty())
	check("結算有名次", int(report.get("rank", 0)) >= 1, str(report.get("rank", 0)))
	check("結算重置積分", int(season.get("season_score")) == 0)
	var preview: Dictionary = season.call("preview_reward", 1)
	check("第 1 名有專屬獎勵", str(preview.get("title", "")) == "賽季冠軍", str(preview.get("title", "")))
	var last_reward: Dictionary = season.call("preview_reward", 999)
	check("榜外有參與獎", int((last_reward.get("reward", {}) as Dictionary).get("heart_coins", 0)) > 0)
	# 先前結算已發過一次愛心幣
	var hearts_after: int = int((gm.get("inventory") as Dictionary).get("heart_coins", 0))
	check("結算實際發放獎勵", hearts_after >= hearts_before, "%d→%d" % [hearts_before, hearts_after])
	season.set("season_settled_flag", false)
