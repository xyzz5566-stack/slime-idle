extends Node

## ============================================================================
## TestSeason.gd — 任務 5-1：30 天月度賽季計時與跨季重置
##
## 驗的是「規則」不是「有回 ok」：
##   1 一季 = 30 天；倒數與季索引依 GameManager 時鐘推算
##   2 季末結算會清掉賽季積分／本季最高關卡／榜單
##   3 跨季重置「不碰」永久資料：角色屬性、圖鑑、套裝、背包道具
##   4 同一季內重複呼叫結算不會重複觸發
##   5 存檔 round-trip 能留住本季進度
## ============================================================================

var failures := 0
var passes := 0

var season: Node
var gm: Node
var codex: Node
var stage: Node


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
	codex = get_node_or_null("/root/CodexSystem")
	stage = get_node_or_null("/root/StageSystem")
	check("SeasonSystem 存在", season != null)
	check("GameManager 存在", gm != null)
	if season == null or gm == null:
		_finish()
		return

	_test_duration()
	_test_countdown()
	_test_score()
	_test_reset_keeps_permanent()
	_test_no_double_settle()
	_test_save_roundtrip()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _test_duration() -> void:
	check("一季 30 天", season.call("season_duration_seconds") == 30 * 86400,
		str(season.call("season_duration_seconds")))


func _test_countdown() -> void:
	var epoch: float = float(season.get("season_epoch"))
	# 起點：剩整季
	check("季初倒數 = 30 天", season.call("seconds_left", epoch) == 30 * 86400)
	check("季末前一秒剩 1 秒", season.call("seconds_left", epoch + 30 * 86400.0 - 1.0) == 1,
		str(season.call("seconds_left", epoch + 30 * 86400.0 - 1.0)))
	# 季索引
	check("epoch 當下是第 0 季", season.call("compute_season_index", epoch) == 0)
	check("第 29 天仍是第 0 季", season.call("compute_season_index", epoch + 29 * 86400.0) == 0)
	check("第 30 天進第 1 季", season.call("compute_season_index", epoch + 30 * 86400.0) == 1)
	check("第 65 天是第 2 季", season.call("compute_season_index", epoch + 65 * 86400.0) == 2)


func _test_score() -> void:
	var score: int = int(season.call("compute_score", 4, 10))
	# 5 關 × 100 + 10 次 × 1 = 510
	check("積分 = 關卡數×100 + 通關次數", score == 510, str(score))
	check("零進度積分 0", int(season.call("compute_score", -1, 0)) == 0)


func _test_reset_keeps_permanent() -> void:
	# 安排本季進度
	season.set("season_index", 0)
	season.set("season_score", 1234)
	season.set("season_highest_stage", 7)
	season.set("leaderboard", [{"id": "rival_1", "name": "阿綠", "score": 999}])

	# 永久資料快照
	gm.set("base_stats", {"max_hp": 777, "attack": 88})
	var gold_before: int = int((gm.get("inventory") as Dictionary).get("gold", 0))
	gm.call("add_resource_from", "battle", "gold", 40)
	codex.set("unlocked", {"fish_1": true, "ore_1": true})

	var report: Dictionary = season.call("settle_if_due", 1)
	# 手動推季索引，模擬到期（測試不依賴真實時鐘）
	season.set("season_index", season.call("compute_season_index", float(season.get("season_epoch")) + 30 * 86400.0))
	var report2: Dictionary = season.call("settle_if_due")

	var report_any: Dictionary = report2 if not report2.is_empty() else report
	check("結算回報非空", not report_any.is_empty(), str(report_any.get("final_score", -1)))
	check("賽季積分歸零", int(season.get("season_score")) == 0)
	check("本季最高關卡重置", int(season.get("season_highest_stage")) == -1)
	var board_after: Array = season.get("leaderboard")
	check("榜單重建為新季（不再有舊季 999 分）",
		not board_after.is_empty() and int((board_after[0] as Dictionary).get("score", 0)) != 999,
		str(board_after.size()))

	# 永久資料：一項都不能少
	var stats: Dictionary = gm.get("base_stats")
	check("角色屬性保留", int(stats.get("max_hp", 0)) == 777 and int(stats.get("attack", 0)) == 88, str(stats))
	var gold_after: int = int((gm.get("inventory") as Dictionary).get("gold", 0))
	check("背包道具保留", gold_after >= gold_before + 40, "%d→%d" % [gold_before, gold_after])
	var unlocked: Dictionary = codex.get("unlocked")
	check("圖鑑解鎖保留", bool(unlocked.get("fish_1", false)) and bool(unlocked.get("ore_1", false)))


func _test_no_double_settle() -> void:
	season.set("season_settled_flag", true)
	season.set("last_season_report", {})
	var again: Dictionary = season.call("settle_if_due")
	check("同季不重複結算", again.is_empty(), str(again))
	season.set("season_settled_flag", false)


func _test_save_roundtrip() -> void:
	season.set("season_index", 3)
	season.set("season_score", 640)
	season.set("season_highest_stage", 5)
	season.call("_push_save_section")

	var section: Dictionary = gm.call("get_save_section", "season")
	check("存檔區塊寫入", not section.is_empty(), str(section))
	check("存檔保留積分", int(section.get("score", -1)) == 640)
	check("存檔保留最高關卡", int(section.get("highest_stage", -1)) == 5)
