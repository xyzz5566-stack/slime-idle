extends Node

## ============================================================================
## TestDevClock.gd — 開發用時間加速（data/dev_config.json）行為驗證
##
## 驗的重點不是「有沒有跳」，而是「跳完之後每個系統都同意現在幾點」：
##   1. enabled=false 時 now_unix() 必須完全等於系統時間（正式版不受影響）
##   2. enabled=true 時每個系統的 _now() 與 GameManager 一致
##   3. dev_advance 之後離線包裹算得出來、領得到
##   4. 時間跳躍不會被誤判成「時鐘回調」
## ============================================================================

var failures := 0
var passes := 0
var gm: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	check("GameManager 存在", gm != null)
	if gm == null:
		_finish()
		return

	_test_disabled_is_real_time()
	_test_enabled_moves_all_clocks()
	_test_offline_bundle_after_jump()
	_test_no_rollback_false_positive()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _test_disabled_is_real_time() -> void:
	gm.set("dev_time_enabled", false)
	gm.set("dev_time_offset", 9999.0)
	var sys_now := Time.get_unix_time_from_system()
	var got := float(gm.call("now_unix"))
	check("關閉時 now_unix 等於系統時間", absf(got - sys_now) < 2.0, "%.1f" % (got - sys_now))


func _test_enabled_moves_all_clocks() -> void:
	gm.set("dev_time_enabled", true)
	gm.set("dev_time_offset", 3600.0)

	# 關閉狀態下的基準（先算一次，避免受上一項影響）
	var base := float(gm.call("now_unix"))
	check("開啟後 now_unix 前進 1 小時",
		absf(base - (Time.get_unix_time_from_system() + 3600.0)) < 3.0,
		"%.1f" % (base - Time.get_unix_time_from_system()))

	# 各系統的 _now 必須跟 GameManager 一致（誤差 < 2 秒）。
	for path: String in ["/root/MiningSystem", "/root/FishingSystem", "/root/CookingSystem",
			"/root/HomesteadSystem", "/root/TerritorySystem"]:
		var node := get_node_or_null(path)
		if node == null:
			check("系統存在 %s" % path, false)
			continue
		var t := float(node.call("_now"))
		check("%s 使用同一個虛擬時鐘" % path.get_slice("/", 2), absf(t - base) < 2.0, "%.1f" % (t - base))


func _test_offline_bundle_after_jump() -> void:
	gm.set("dev_time_offset", 0.0)
	gm.set("last_logout_timestamp", float(gm.call("now_unix")))
	gm.set("time_high_water", float(gm.call("now_unix")))
	gm.set("clock_rollback_detected", false)

	# 模擬「離線 4 小時」：把時鐘往前推，然後跑一次結算。
	gm.call("dev_advance", 4.0 * 3600.0)
	gm.call("_apply_offline_progress")

	var report: Dictionary = gm.call("take_offline_report")
	var seconds := int(report.get("seconds", 0))
	check("4h 離線有算出秒數", seconds >= 14390 and seconds <= 14410, str(seconds))

	var total: Dictionary = report.get("total", {})
	# 金幣唯一來源是戰鬥，所以離線包裹的金幣必須標在 battle 底下。
	check("離線包裹有金幣（來自戰鬥）", int(total.get("gold", 0)) > 0, str(total.get("gold", 0)))

	var by_system: Dictionary = report.get("by_system", {})
	check("離線包裹分得出系統來源", by_system.size() >= 2, str(by_system.keys()))
	check("離線金幣標記為戰鬥產出", by_system.has("battle"), str(by_system.keys()))
	if by_system.has("battle"):
		var battle_src: Dictionary = by_system["battle"] as Dictionary
		check("戰鬥離線產出含金幣", int(battle_src.get("gold", 0)) > 0, str(battle_src))

	# 領取後入庫（背包原本是 0 的情況不保證，所以驗「增加了」）
	var before := int((gm.get("inventory") as Dictionary).get("gold", 0))
	var claimed: Dictionary = gm.call("claim_offline_bundle", report, 1)
	check("離線包裹可領取", bool(claimed.get("ok", false)), str(claimed.get("reason", "")))
	var after := int((gm.get("inventory") as Dictionary).get("gold", 0))
	check("領取後金幣增加", after > before, "%d -> %d" % [before, after])


func _test_no_rollback_false_positive() -> void:
	# 時間往前跳不該被當成「時鐘回調」。回調偵測只看負的 elapsed。
	gm.set("clock_rollback_detected", false)
	gm.set("last_logout_timestamp", float(gm.call("now_unix")))
	gm.set("time_high_water", float(gm.call("now_unix")))
	gm.call("dev_advance", 600.0)
	gm.call("_apply_offline_progress")
	check("往前跳不算時鐘回調", bool(gm.get("clock_rollback_detected")) == false)

	# 真的往回調時仍要抓到。
	gm.set("clock_rollback_detected", false)
	gm.set("time_high_water", float(gm.call("now_unix")) + 7200.0)
	gm.set("last_logout_timestamp", float(gm.call("now_unix")) - 3600.0)
	gm.call("_apply_offline_progress")
	check("往回調仍會標記", bool(gm.get("clock_rollback_detected")) == true)
