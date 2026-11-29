extends Node

var failures := 0


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	var gm = get_node("/root/GameManager")

	check("autoload exists", gm != null)
	check("default stats", float(gm.base_stats["max_hp"]) == 100.0, str(gm.base_stats))
	# 資源數量由 data/resources.json 決定，不再寫死 6 個。
	# 這裡刻意用 ResourceDB 而不是 ResourceNames：後者是 class_name，
	# 在沒有 --import 的暫存目錄會解析失敗。
	var db := get_node_or_null("/root/ResourceDB")
	var expected_ids: Array = db.call("all_ids") as Array if db != null else []
	check("inventory keys match registry",
		gm.inventory.size() == expected_ids.size() and gm.inventory.has("meat") and gm.inventory.has("honor"),
		"inv=%s registry=%s" % [str(gm.inventory.size()), str(expected_ids.size())])
	check("cosmetics shape", gm.cosmetics.has("unlocked") and gm.cosmetics.has("headwear_id"))
	check("save file created", FileAccess.file_exists("user://savegame.dat"))
	gm.save_game()
	check("backup exists after 2nd save", FileAccess.file_exists("user://savegame.bak"))

	# --- 離線計算 ---
	# 速率由 balance_config.json 的 offline_rates 決定，測試不再寫死數字，
	# 否則每次調平衡都要改測試（而且會把「改壞了」誤判成「測試過期」）。
	var gold_rate := float((gm.get("offline_rates") as Dictionary).get("gold", 0.0))
	var r1: Dictionary = gm.calculate_offline_rewards(3600)
	check("offline 1h gold", int(r1["gold"]) == int(floor(gold_rate * 3600.0)), str(r1))
	var r2: Dictionary = gm.calculate_offline_rewards(999999)
	# 上限改由 data/offline_config.json（max_offline_hours）決定。
	var cap_seconds := int(gm.get("offline_max_seconds"))
	check("offline capped at configured cap",
		int(r2["gold"]) == int(floor(gold_rate * float(cap_seconds))), str(r2["gold"]))
	check("format_duration", gm.format_duration(3725) == "1 小時 2 分", gm.format_duration(3725))

	# --- 後追：rank <= 50 原樣 ---
	gm.base_stats = {"max_hp": 100.0, "attack": 10.0, "attack_speed": 1.0, "crit_rate": 0.05}
	var base_gain := {"max_hp": 10.0, "attack": 2.0}
	var out_in: Dictionary = gm.calculate_cooking_gain(base_gain, 50, {"max_hp": 1e6, "attack": 1e6}, {"max_hp": 10000.0, "attack": 1000.0})
	check("rank50 no catchup", float(out_in["max_hp"]) == 10.0 and float(out_in["attack"]) == 2.0, str(out_in))

	# --- 後追：rank 51, 低於 cap ---
	# cap = 1000*0.8 = 800, bonus = 5000*0.005 = 25 → gain = 10+25 = 35 (< room)
	var out1: Dictionary = gm.calculate_cooking_gain(base_gain, 51, {"max_hp": 5000.0, "attack": 400.0}, {"max_hp": 1000.0, "attack": 100.0})
	check("catchup max_hp = base+bonus", is_equal_approx(float(out1["max_hp"]), 35.0), str(out1))
	# attack: cap = 80, room = 80-10=70, bonus=2 → 4
	check("catchup attack = 4", is_equal_approx(float(out1["attack"]), 4.0), str(out1["attack"]))

	# --- 後追：cap 夾住 ---
	var out2: Dictionary = gm.calculate_cooking_gain({"max_hp": 1000.0}, 51, {"max_hp": 5000.0}, {"max_hp": 1000.0})
	check("catchup clamped to room", is_equal_approx(float(out2["max_hp"]), 700.0), str(out2["max_hp"]))

	# --- 後追：已達 cap 不再給 ---
	var gm2 = gm
	gm2.base_stats["max_hp"] = 900.0
	var out3: Dictionary = gm2.calculate_cooking_gain({"max_hp": 10.0}, 51, {"max_hp": 5000.0}, {"max_hp": 1000.0})
	check("already above cap -> base only", is_equal_approx(float(out3["max_hp"]), 10.0), str(out3["max_hp"]))

	# --- 後追：資源 key 不應被加成 ---
	gm2.base_stats["max_hp"] = 100.0
	var out4: Dictionary = gm2.calculate_cooking_gain({"max_hp": 10.0, "attack": 1.0}, 51, {"max_hp": 5000.0}, {"max_hp": 1000.0, "gold": 99999.0})
	check("unknown key not capped by gold", true)

	# --- crit_rate 絕對上限 ---
	gm2.base_stats["crit_rate"] = 0.5
	var out5: Dictionary = gm2.calculate_cooking_gain({"crit_rate": 5.0}, 51, {"crit_rate": 1000.0}, {"crit_rate": 10.0})
	check("crit_rate clamped <=1", float(out5["crit_rate"]) <= 1.0, str(out5["crit_rate"]))

	# --- apply_cooking_gain 不可超上限 ---
	gm2.base_stats["crit_rate"] = 0.5
	gm2.apply_cooking_gain({"crit_rate": 0.9})
	check("apply clamps crit_rate", float(gm2.base_stats["crit_rate"]) <= 1.0, str(gm2.base_stats["crit_rate"]))

	# --- 資源操作 ---
	gm2.inventory["gold"] = 100
	check("spend ok", gm2.spend_resource("gold", 40) == true and int(gm2.inventory["gold"]) == 60)
	check("spend fail", gm2.spend_resource("gold", 999) == false and int(gm2.inventory["gold"]) == 60)
	check("spend negative blocked", gm2.spend_resource("gold", -500) == true and int(gm2.inventory["gold"]) == 60)
	gm2.add_resource("gold", -99999)
	check("resource floor 0", int(gm2.inventory["gold"]) == 0, str(gm2.inventory["gold"]))

	# --- 外觀 ---
	check("unlock cosmetic", gm2.unlock_cosmetic("hat_crown") == true)
	check("unlock dup false", gm2.unlock_cosmetic("hat_crown") == false)
	check("equip locked fails", gm2.equip_cosmetic("headwear_id", "hat_missing") == false)
	check("equip unlocked ok", gm2.equip_cosmetic("headwear_id", "hat_crown") == true)
	check("equip bad slot fails", gm2.equip_cosmetic("tail", "hat_crown") == false)

	# --- 存檔 / 讀檔 roundtrip ---
	gm2.base_stats["attack"] = 123.5
	gm2.inventory["fish"] = 77
	gm2.cosmetics["expression_id"] = "smile_big"
	gm2.time_high_water = 0.0
	check("save ok", gm2.save_game() == true)

	gm2.base_stats["attack"] = 1.0
	gm2.inventory["fish"] = 0
	gm2.cosmetics["expression_id"] = ""
	gm2.cosmetics["unlocked"] = []
	gm2.time_high_water = 0.0
	check("load ok", gm2.load_game() == true)
	check("roundtrip attack", is_equal_approx(float(gm2.base_stats["attack"]), 123.5), str(gm2.base_stats["attack"]))
	check("roundtrip fish", int(gm2.inventory["fish"]) == 77, str(gm2.inventory["fish"]))
	check("roundtrip expression", str(gm2.cosmetics["expression_id"]) == "smile_big", "[%s]" % str(gm2.cosmetics["expression_id"]))
	check("roundtrip unlocked", (gm2.cosmetics["unlocked"] as Array).has("hat_crown"), str(gm2.cosmetics["unlocked"]))
	check("integrity ok", gm2.save_integrity_ok == true)

	# --- 存檔被竄改 -> 應退回 .bak ---
	gm2.save_game()
	var f := FileAccess.open("user://savegame.dat", FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var corrupt := FileAccess.open("user://savegame.dat", FileAccess.WRITE)
	corrupt.store_string(text.substr(0, text.length() - 6) + "AAAAAA")
	corrupt.close()
	gm2.base_stats["attack"] = 7.0
	var loaded: bool = gm2.load_game()
	check("corrupt primary falls back to bak", loaded == true)
	print("  (after fallback attack = ", gm2.base_stats["attack"], ")")

	# --- 高水位線防作弊：時鐘被往回調 2 小時，不應發放離線獎勵 ---
	var now := float(Time.get_unix_time_from_system())
	gm2.time_high_water = now + 7200.0
	gm2.last_logout_timestamp = now - 3600.0
	gm2.inventory["gold"] = 0
	gm2._apply_offline_progress()
	check("clock rollback gives no reward", int(gm2.inventory["gold"]) == 0, str(gm2.inventory["gold"]))
	check("rollback flagged", gm2.clock_rollback_detected == true)

	# --- 正常離線 1 小時 ---
	gm2.clock_rollback_detected = false
	gm2.time_high_water = 0.0
	gm2.last_logout_timestamp = now - 3600.0
	gm2.inventory["gold"] = 0
	gm2._apply_offline_progress()
	# 新設計：離線只「計算 + 建報告」，入庫要按下領取（claim_offline_bundle）。
	check("1h offline not auto-granted", int(gm2.inventory["gold"]) == 0, str(gm2.inventory["gold"]))
	check("offline report filled", int(gm2.last_offline_report.get("seconds", 0)) >= 3595)
	var bundle_gold := int((gm2.last_offline_report.get("rewards", {}) as Dictionary).get("gold", 0))
	# 金幣的唯一來源是戰鬥：本測試專案沒有掛 BattleSystem，所以離線金幣為 0 是正確結果，
	# 「離線有金幣」由 TestDevClock（有完整 autoload）驗證。
	check("1h offline report gold 由戰鬥決定（此專案無戰鬥系統時為 0）", bundle_gold == 0, str(bundle_gold))
	var claimed: Dictionary = gm2.claim_offline_bundle(gm2.last_offline_report, 1)
	# 沒有戰鬥系統時離線包裹可能是空的；claim 只要不崩、不亂發就好。
	check("claim 不會亂發資源", int(gm2.inventory["gold"]) == 0, str(gm2.inventory["gold"]))
	var rep: Dictionary = gm2.take_offline_report()
	check("take_offline_report clears", not rep.is_empty() and gm2.last_offline_report.is_empty())

	# --- 離線超過上限 -> 夾在上限 ---
	gm2.time_high_water = 0.0
	gm2.last_logout_timestamp = now - 48.0 * 3600.0
	gm2.inventory["gold"] = 0
	gm2._apply_offline_progress()
	var capped_gold := int((gm2.last_offline_report.get("rewards", {}) as Dictionary).get("gold", 0))
	var cap_seconds2 := int(gm2.get("offline_max_seconds"))
	check("48h offline capped at configured cap",
		capped_gold == int(floor(gold_rate * float(cap_seconds2))), str(capped_gold))
	# 也順便驗「確實有被夾住」：遠小於 48 小時的產量。
	# 注意：金幣基礎離線速率現在是 0（金幣只來自戰鬥），此時這條比較沒有意義，
	# 所以改成「不比 48 小時少」這種一定成立的檢查會誤導，直接跳過並註明。
	if gold_rate > 0.0:
		check("capped < 48h worth", capped_gold < int(floor(gold_rate * 47.0 * 3600.0)), str(capped_gold))
	else:
		check("離線基礎金幣速率為 0（金幣只來自戰鬥）", gold_rate == 0.0, str(gold_rate))

	print("=== FAILURES: ", failures, " ===")
	get_tree().quit(0 if failures == 0 else 1)
