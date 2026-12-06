extends Node

## ============================================================================
## TestDataLayer.gd — v2 第 1 批（資料層）驗證
##
## 驗證重點：
##   1. 四個新資料檔都能載入（ore_tiers / mine_cells / timers / slime_level）
##   2. 礦石機率曲線：未達 start 深度為 0、深到底不超過 cap、單調遞增
##   3. 時程表：中心 1 小時效率最高、8 段齊全
##   4. 加速費用：1 心 = 5 分鐘、無條件進位
##   5. 擴充價：3→9 共 6 次、合計 600 心
##   6. 等級經驗曲線與突破資料
##   7. 存檔遷移：SlimeLevelSystem 區塊可存可讀
## ============================================================================

var _pass: int = 0
var _fail: int = 0


func _ready() -> void:
	await get_tree().process_frame
	print("=== TestDataLayer 開始 ===")
	_test_ore_tiers()
	_test_mine_cells()
	_test_timer_tiers()
	_test_accelerate()
	_test_slot_costs()
	_test_slime_level_data()
	_test_slime_level_runtime()
	_test_save_section()
	print("=== TestDataLayer 結束：%d pass / %d fail ===" % [_pass, _fail])
	if _fail > 0:
		print("FAIL 共 %d 項" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("FAIL " + msg)


func _near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


# ---------------------------------------------------------------------------

func _test_ore_tiers() -> void:
	# 稀有礦綁戰鬥進度（ore_tiers.json 的 unlock_stage）：沒推進就全是 0 權重，
	# 測到的會是「未解鎖」而不是機率曲線。先把關卡進度拉到全通。
	var stage := get_node_or_null("/root/StageSystem")
	if stage != null and stage.has_method("debug_set_progress"):
		stage.call("debug_set_progress", 60)

	var md := get_node_or_null("/root/MineData")
	_ok(md != null, "MineData autoload 存在")
	if md == null:
		return
	_ok(md.tiers.size() == 6, "六階礦種（實際 %d）" % md.tiers.size())

	var ids: Array = []
	for t: Dictionary in md.tiers:
		ids.append(str(t["id"]))
	# 礦石換算與定案一致
	# 第 10 批重新定價：稀有度越高單顆礦石越多（藍晶 2 / 紫晶 3 / 金 4 / 秘銀 6 / 星塵 8）
	var expect := {"coal": 1, "iron": 2, "gold_ore": 4, "diamond": 3, "mithril": 6, "stardust": 8}
	for t: Dictionary in md.tiers:
		var id := str(t["id"])
		if expect.has(id):
			_ok(int(t["ore"]) == int(expect[id]), "%s 換算礦石 %d" % [id, int(expect[id])])

	# 深度 0：只有 coal 有權重（其餘 start > 0，且還沒進保底暖身區間）
	var w0: Array[float] = md.tier_weights(0)
	_ok(w0[0] > 0.0, "深度 0 有煤炭權重")
	for i: int in range(1, w0.size()):
		var start := int(md.tiers[i].get("start", 0))
		if start <= 0:
			continue
		_ok(w0[i] == 0.0, "深度 0 第 %d 階無權重（未達 start）" % i)

	# 深到底：每階都不超過 cap
	var deep: Array[float] = md.tier_weights(100000)
	for i: int in range(md.tiers.size()):
		var tier: Dictionary = md.tiers[i]
		var cap := float(tier["cap"])
		_ok(deep[i] <= cap + 0.0001, "%s 深處不超過 cap" % str(md.tiers[i]["id"]))
		# 深度階梯淘汰：100m 去 N、250m 去 N/R，被淘汰的階權重固定 0。
		if md.is_rarity_excluded(str(tier.get("rarity", "")), 100000):
			_ok(deep[i] == 0.0, "%s 深處已被淘汰（權重 0）" % str(tier["id"]))
			continue
		_ok(deep[i] > cap * 0.99, "%s 深處逼近 cap" % str(md.tiers[i]["id"]))

	# 單調遞增：100 → 500 → 2000 每一步都不減（被淘汰後是 0，不在此列）
	for i: int in range(md.tiers.size()):
		var a := float(md.tier_weights(100)[i])
		var b := float(md.tier_weights(500)[i])
		var c := float(md.tier_weights(2000)[i])
		# 只要在 2000m 已被淘汰（權重歸 0），單調性就不再適用。
		if md.is_rarity_excluded(str((md.tiers[i] as Dictionary).get("rarity", "")), 2000):
			continue
		_ok(b >= a - 0.0001 and c >= b - 0.0001, "%s 權重隨深度單調遞增" % str(md.tiers[i]["id"]))

	# 星塵 520 層才開始（第 10 批前段機率提升後把深層階級往前挪）
	var star: Dictionary = md.tier_by_id("stardust")
	var star_start := int(star.get("start", 0))
	_ok(star_start == 520, "星塵 520 層起（實際 %d）" % star_start)
	# 星塵有保底深度 520：前一層開始進入暖身區間（極小權重），但不會超過 cap。
	_ok(float(md.tier_weights(star_start - 1)[5]) < float(star.get("cap", 1.0)), "星塵暖身權重小於 cap")
	_ok(float(md.tier_weights(star_start + 1)[5]) > 0.0, "星塵起始後一層有星塵")

	# 保底深度：藍晶 15 / 紫晶 40 / 金 80
	_ok(int(md.tier_by_id("iron").get("pity_depth", 0)) == 15, "藍晶保底 15m")
	_ok(int(md.tier_by_id("diamond").get("pity_depth", 0)) == 40, "紫晶保底 40m")
	_ok(int(md.tier_by_id("gold_ore").get("pity_depth", 0)) == 80, "金礦保底 80m")
	var pity: Dictionary = md.pity_tier_for_depth(14)
	_ok(str(pity.get("id", "")) == "iron", "第 15 層觸發藍晶保底")

	# 抽樣 5000 次：深度 1000 時至少會出現好幾種
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var seen: Dictionary = {}
	for i: int in range(5000):
		var t: Dictionary = md.roll_tier(1000, rng)
		seen[str(t.get("id", ""))] = int(seen.get(str(t.get("id", "")), 0)) + 1
	# 1000m 早已淘汰 N（煤炭）與 R（藍晶），只該剩 SR 以上。
	_ok(not seen.has("coal"), "深度 1000 抽不到煤炭（100m 起淘汰 N）")
	_ok(not seen.has("iron"), "深度 1000 抽不到藍晶（250m 起淘汰 R）")
	_ok(seen.has("mithril"), "深度 1000 抽得到秘銀")
	_ok(seen.has("stardust"), "深度 1000 抽得到星塵（機率低但存在）")


func _test_mine_cells() -> void:
	var md := get_node_or_null("/root/MineData")
	if md == null:
		return
	_ok(md.row_width == 7, "每列 7 格")
	_ok(md.guaranteed_dirt == 2, "保底 2 格泥土（實際 %d）" % md.guaranteed_dirt)
	_ok(md.guaranteed_dirt < md.row_width, "保底泥土不會佔滿整列")

	# 第 10 批追加三種驚喜方塊（gold_bag／mystery_chest／heart_crystal），
	# 所以是 4 種基本格 ＋ 3 種驚喜格；基本四種必須仍在。
	_ok(md.cells.size() == 7, "七種格子類型（實際 %d）" % md.cells.size())
	for base_id: String in ["dirt", "vein", "hard_rock", "obsidian"]:
		_ok(md.cell_by_id(base_id) != null, "仍有基本格 %s" % base_id)
	var total_chance := 0.0
	for c: Dictionary in md.cells:
		total_chance += float(c["chance"])
	_ok(_near(total_chance, 1.0), "擲骰機率合計 1.0（實際 %.3f）" % total_chance)

	var obsidian: Dictionary = md.cell_by_id("obsidian")
	_ok(int(obsidian.get("dig_cost", 0)) == -1, "黑曜石鎬子挖不動（dig_cost=-1）")
	var hard: Dictionary = md.cell_by_id("hard_rock")
	_ok(int(hard.get("dig_cost", 1)) == 3, "硬岩石耗 3 下")
	var vein: Dictionary = md.cell_by_id("vein")
	_ok(bool(vein.get("yield", false)), "礦脈格有產出")

	_ok(md.energy_max == 150, "鎬子滿池 150（實際 %d）" % md.energy_max)
	_ok(_near(md.refill_hours, 8.0), "8 小時填滿")
	# 8 小時填滿 150 → 每小時 18.75
	_ok(_near(md.energy_per_second() * 3600.0, 150.0 / 8.0, 0.01), "回充速率 = 150/8h")


func _test_timer_tiers() -> void:
	var td := get_node_or_null("/root/TimerData")
	_ok(td != null, "TimerData autoload 存在")
	if td == null:
		return
	_ok(td.tiers.size() == 8, "8 段時程（實際 %d）" % td.tiers.size())

	var expect_minutes := [5, 15, 30, 60, 120, 240, 480, 720]
	for i: int in range(mini(8, td.tiers.size())):
		_ok(int(td.tiers[i]["minutes"]) == int(expect_minutes[i]),
			"第 %d 段是 %d 分鐘" % [i, int(expect_minutes[i])])

	# 1 小時效率最高
	var center: Dictionary = td.tier_for_minutes(60.0)
	_ok(_near(float(center["efficiency"]), 1.0), "1 小時效率 100%")
	for t: Dictionary in td.tiers:
		if int(t["minutes"]) != 60:
			_ok(float(t["efficiency"]) < 1.0, "%d 分鐘效率低於 100%%" % int(t["minutes"]))

	# 越短效率越低（5 < 15 < 30 < 60）
	_ok(float(td.tier_for_minutes(5)["efficiency"]) < float(td.tier_for_minutes(15)["efficiency"]), "5 分比 15 分更虧")
	_ok(float(td.tier_for_minutes(15)["efficiency"]) < float(td.tier_for_minutes(30)["efficiency"]), "15 分比 30 分更虧")

	# 總量：12 小時 > 8 小時 > 1 小時
	_ok(td.yield_factor(720) > td.yield_factor(480), "12 小時總量 > 8 小時")
	_ok(td.yield_factor(480) > td.yield_factor(60), "8 小時總量 > 1 小時")
	# 12 小時總量約為 1 小時的 9.7 倍
	_ok(_near(td.yield_factor(720) / td.yield_factor(60), 9.72, 0.05), "12 小時 = 1 小時的 9.72 倍")


func _test_accelerate() -> void:
	var td := get_node_or_null("/root/TimerData")
	if td == null:
		return
	_ok(td.accelerate_cost(0.0) == 0, "已完成不用錢")
	_ok(td.accelerate_cost(60.0) == 1, "剩 1 分鐘 = 1 心")
	_ok(td.accelerate_cost(300.0) == 1, "剩 5 分鐘 = 1 心")
	_ok(td.accelerate_cost(301.0) == 2, "剩 5 分 1 秒 = 2 心（進位）")
	_ok(td.accelerate_cost(3600.0) == 12, "剩 1 小時 = 12 心")
	_ok(td.accelerate_cost(720.0 * 60.0) == 144, "12 小時全加速 = 144 心")


func _test_slot_costs() -> void:
	var td := get_node_or_null("/root/TimerData")
	if td == null:
		return
	_ok(td.slots_free == 3, "免費 3 格")
	_ok(td.slots_max == 9, "上限 9 格")
	_ok(td.upgrade_costs.size() == 6, "6 次擴充（3→9）")
	var expect := [25, 40, 65, 100, 150, 220]
	for i: int in range(6):
		_ok(td.upgrade_costs[i] == int(expect[i]), "第 %d 次擴充 %d 心" % [i + 1, int(expect[i])])

	_ok(td.next_slot_cost(3) == 25, "3→4 要 25 心")
	_ok(td.next_slot_cost(8) == 220, "8→9 要 220 心")
	_ok(td.next_slot_cost(9) == -1, "已滿格不能再擴")
	_ok(td.total_cost_to(9) == 600, "全開合計 600 心（實際 %d）" % td.total_cost_to(9))


func _test_slime_level_data() -> void:
	var sl := get_node_or_null("/root/SlimeLevelSystem")
	_ok(sl != null, "SlimeLevelSystem autoload 存在")
	if sl == null:
		return
	_ok(sl.max_level == 60, "最高 60 級")
	_ok(sl.preview_from_level == 3, "Lv.3 起顯示預告")
	_ok(sl.per_battle_win == 16, "戰鬥勝利 16 經驗")
	# 每 5 級一個節點：奇數 5 級是小節點（只吃素材），10 的倍數是大突破（多一道料理）。
	_ok(sl.breakthroughs.size() == 11, "11 個節點（5/10/15/…/55）")
	for i: int in range(sl.breakthroughs.size()):
		var b: Dictionary = sl.breakthroughs[i]
		var expect_lv := 5 * (i + 1)
		_ok(int(b["level"]) == expect_lv, "第 %d 個節點在 Lv.%d" % [i + 1, expect_lv])
		_ok(not (b["require"] as Dictionary).is_empty(), "Lv.%d 有素材需求" % expect_lv)
		_ok(not (b["reward"] as Dictionary).is_empty(), "Lv.%d 有獎勵" % expect_lv)
		var is_major := expect_lv % 10 == 0
		_ok(str(b.get("kind", "")) == ("major" if is_major else "minor"),
			"Lv.%d 節點類型正確（%s）" % [expect_lv, str(b.get("kind", ""))])
		if is_major:
			_ok(not (b["dish"] as Dictionary).is_empty(), "Lv.%d 有料理需求" % expect_lv)

	# 經驗曲線：Lv1→2 需要 12*2^1.35
	var need: int = int(sl.exp_to_next())
	_ok(need == int(round(12.0 * pow(2.0, 1.35))), "Lv1→2 需要 %d 經驗（實際 %d）" % [int(round(12.0 * pow(2.0, 1.35))), need])


func _test_slime_level_runtime() -> void:
	var sl := get_node_or_null("/root/SlimeLevelSystem")
	var gm := get_node_or_null("/root/GameManager")
	if sl == null or gm == null:
		return

	# 重設到初始狀態
	sl.level = 1
	sl.exp = 0
	sl.claimed.clear()
	sl.bonus_stats.clear()

	# 打一場戰鬥
	var r: Dictionary = sl.add_battle_exp("battle")
	_ok(bool(r.get("ok", false)), "戰鬥勝利獲得經驗")
	_ok(sl.exp == 16, "獲得 16 經驗（實際 %d）" % sl.exp)

	# 掃蕩給較少
	var r2: Dictionary = sl.add_battle_exp("sweep")
	_ok(bool(r2.get("ok", false)), "掃蕩獲得經驗")
	_ok(sl.exp == 20, "掃蕩 +4 → 共 20（實際 %d）" % sl.exp)

	# Lv.2 時不顯示預告（preview_from_level=3）
	sl.level = 2
	_ok(sl.get_preview().is_empty(), "Lv.2 不顯示突破預告")
	# Lv.3 顯示 Lv.5 小節點預告
	sl.level = 3
	var pv: Dictionary = sl.get_preview()
	_ok(not pv.is_empty(), "Lv.3 顯示突破預告")
	_ok(int(pv.get("level", 0)) == 5, "預告的是 Lv.5 小節點")
	_ok(not (pv.get("items", []) as Array).is_empty(), "預告含材料清單")

	# 等級不足時不能突破
	var fail: Dictionary = sl.do_breakthrough()
	_ok(not bool(fail.get("ok", true)), "Lv.3 不能直接突破 Lv.5")

	# 小節點：只吃素材，先過關才輪到大突破
	sl.level = 5
	gm.set("inventory", {"meat": 100, "leather": 50})
	var minor_ok: Dictionary = sl.do_breakthrough()
	_ok(bool(minor_ok.get("ok", false)), "Lv.5 小節點只吃素材即可突破（%s）" % str(minor_ok.get("reason", "")))
	_ok(sl.claimed.has(5), "Lv.5 已記錄")
	_ok(int((gm.get("inventory") as Dictionary).get("leather", 0)) == 46, "皮革扣 4 → 剩 46")

	# Lv.10 但材料不足
	sl.level = 10
	var fail2: Dictionary = sl.do_breakthrough()
	_ok(not bool(fail2.get("ok", true)), "材料不足不能突破")

	# 給足材料後可突破。
	# 料理不是背包資源：同一道菜做幾份記在 CookingSystem.cooked_counts，
	# 所以這裡要直接補計數器，不能塞進 inventory。
	var cook_sys := get_node_or_null("/root/CookingSystem")
	if cook_sys != null:
		var counts: Dictionary = cook_sys.get("cooked_counts") as Dictionary
		counts["recipe_slime_jelly"] = 3
	gm.set("inventory", {"meat": 100, "leather": 50, "dish": 10})
	var ok3: Dictionary = sl.do_breakthrough()
	_ok(bool(ok3.get("ok", false)), "材料足夠可突破（原因：%s）" % str(ok3.get("reason", "")))
	_ok(sl.claimed.has(10), "Lv.10 突破已記錄")
	_ok(int((gm.get("inventory") as Dictionary).get("meat", 0)) == 60, "肉扣 40 → 剩 60")
	_ok(not sl.get_breakthrough_bonus().is_empty(), "突破產生永久加成")

	# 不能重複突破
	var dup: Dictionary = sl.do_breakthrough()
	_ok(not bool(dup.get("ok", true)), "同一個突破不能重複領")

	# 加成有進戰鬥屬性
	sl.bonus_stats = {"max_hp": 100.0, "attack": 50.0}
	var stats: Dictionary = gm.call("get_player_combat_stats")
	_ok(float(stats.get("max_hp", 0.0)) >= 200.0, "突破 max_hp 加成進戰鬥屬性（%.1f）" % float(stats.get("max_hp", 0.0)))
	_ok(float(stats.get("atk", 0.0)) >= 60.0, "突破 atk 加成進戰鬥屬性（%.1f）" % float(stats.get("atk", 0.0)))


func _test_save_section() -> void:
	var sl := get_node_or_null("/root/SlimeLevelSystem")
	var gm := get_node_or_null("/root/GameManager")
	if sl == null or gm == null:
		return
	sl.level = 12
	sl.exp = 34
	sl.claimed = {10: true}
	sl.bonus_stats = {"max_hp": 40.0, "attack": 4.0}
	sl._push_save_section()

	var sec: Dictionary = gm.call("get_save_section", "slime_level") as Dictionary
	_ok(int(sec.get("level", 0)) == 12, "存檔區塊記錄等級")
	_ok(int(sec.get("exp", 0)) == 34, "存檔區塊記錄經驗")
	_ok((sec.get("claimed", []) as Array).has(10), "存檔區塊記錄已突破")
	_ok(_near(float((sec.get("bonus", {}) as Dictionary).get("max_hp", 0.0)), 40.0), "存檔區塊記錄加成")

	# 還原
	sl.level = 1
	sl.exp = 0
	sl.claimed.clear()
	sl.bonus_stats.clear()
	sl._restore_from_save()
	_ok(sl.level == 12, "還原等級 = 12（實際 %d）" % sl.level)
	_ok(sl.exp == 34, "還原經驗 = 34（實際 %d）" % sl.exp)
	_ok(sl.claimed.has(10), "還原已突破記錄")
	_ok(_near(float(sl.bonus_stats.get("max_hp", 0.0)), 40.0), "還原加成")
