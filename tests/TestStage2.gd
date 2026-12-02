extends Node

var failures := 0
var gm: Node
var cooking: Node
var stage: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node("/root/GameManager")
	cooking = get_node("/root/CookingSystem")
	stage = get_node("/root/StageSystem")

	check("autoloads exist", gm != null and cooking != null and stage != null)

	# 本套要驗「資源不足」的拒絕路徑；測試模式的無限愛心幣會讓所有愛心檢查放行，
	# 先在這裡關掉，測完不影響其他套件（每個 suite 都是獨立進程）。
	gm.set("unlimited_hearts", false)

	# ---------- 資料載入 ----------
	# 關卡數會隨內容增加，驗「至少 5 關」而不是寫死，避免每次加關卡就誤報。
	check("stages loaded", stage.get_stage_count() >= 5, str(stage.get_stage_count()))
	check("stage order", str(stage.get_stage_by_index(0).get("id", "")) == "stage_01_meadow")
	check("recipes loaded", cooking.recipes.size() == 8, str(cooking.recipes.keys()))

	# ---------- 未通關時的進度與解鎖 ----------
	check("progress score fresh", stage.get_progress_score() == 1, str(stage.get_progress_score()))
	check("stage0 unlocked", stage.is_stage_unlocked(0) == true)
	check("stage1 locked", stage.is_stage_unlocked(1) == false)
	check("cannot challenge locked", bool(stage.can_challenge("stage_02_forest").get("ok", true)) == false)

	# 只解鎖 unlock_stage == 0 的配方
	var unlocked: Array = cooking.get_unlocked_recipe_ids()
	check("only stage0 recipe unlocked", unlocked.size() == 1 and unlocked.has("recipe_slime_jelly"), str(unlocked))
	check("slot count base", cooking.get_slot_count() == 3, str(cooking.get_slot_count()))

	# ---------- 進入關卡：材料不足 ----------
	gm.inventory["gold"] = 0
	var res: Dictionary = stage.can_challenge("stage_01_meadow")
	check("stage1 no cost ok", bool(res.get("ok", false)) , str(res))

	# 通關第一關
	var first: Dictionary = stage.complete_stage("stage_01_meadow")
	check("stage1 cleared", bool(first.get("ok", false)) == true)
	check("first clear flag", bool(first.get("first_clear", false)) == true)
	check("gold gained", int(gm.inventory["gold"]) > 0, str(gm.inventory["gold"]))
	check("progress advanced", stage.get_progress_score() == 3, str(stage.get_progress_score()))
	check("stage2 now unlocked", stage.is_stage_unlocked(1) == true)

	var again: Dictionary = stage.complete_stage("stage_01_meadow")
	check("repeat clear not first", bool(again.get("first_clear", true)) == false)

	# ---------- 掉落表機率邊界 ----------
	var always := {"drop_table": [{"id": "gold", "min": 5, "max": 5, "chance": 1.0}]}
	for _i in range(20):
		var d: Dictionary = stage.roll_drops(always, 1.0)
		if int(d.get("gold", 0)) != 5:
			check("chance 1.0 always drops 5", false, str(d))
			break
	check("chance 1.0 always drops 5", true)

	var never := {"drop_table": [{"id": "gold", "min": 5, "max": 5, "chance": 0.0}]}
	check("chance 0.0 never drops", (stage.roll_drops(never, 1.0) as Dictionary).is_empty())

	var multi: Dictionary = stage.roll_drops({"drop_table": [{"id": "gold", "min": 1, "max": 1, "chance": 1.0}]}, 10.0)
	check("multiplier 10x = 10 drops", int(multi.get("gold", 0)) == 10, str(multi))

	# ---------- 烹飪：資源不足 ----------
	gm.inventory["crops"] = 0
	var bad: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	check("cook blocked by cost", bool(bad.get("ok", true)) == false and str(bad.get("reason","")) == "材料不足", str(bad.get("reason", "")))
	check("inventory untouched", int(gm.inventory["crops"]) == 0)

	# ---------- 烹飪：正常流程 ----------
	gm.inventory["crops"] = 100
	gm.base_stats["max_hp"] = 100.0
	gm.base_stats["attack"] = 10.0
	cooking.player_rank = 1  # 門檻內，不吃後追

	var start: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	check("cook started", bool(start.get("ok", false)) , str(start))
	# 史萊姆果凍改吃 crops 4（5 分鐘段，最便宜的練功料理）。
	check("cost deducted", int(gm.inventory["crops"]) == 96, str(gm.inventory["crops"]))
	var slot_index := int(start.get("slot", -1))
	check("slot occupied", not str(cooking.slots[slot_index].get("recipe_id", "")).is_empty())
	check("slot not ready yet", cooking.is_slot_ready(slot_index) == false)
	check("collect before ready fails", bool(cooking.collect_slot(slot_index).get("ok", true)) == false)

	# 同一格不能再開
	var dup: Dictionary = cooking.start_cooking("recipe_slime_jelly", slot_index)
	check("slot busy blocked", bool(dup.get("ok", true)) == false, str(dup.get("reason", "")))

	# 加速並收成
	check("rush ok", bool(cooking.rush_slot(slot_index, true).get("ok", false)))
	check("slot ready after rush", cooking.is_slot_ready(slot_index) == true)

	var report: Dictionary = cooking.collect_slot(slot_index)
	check("collect ok", bool(report.get("ok", false)) , str(report.get("reason", "")))
	check("hp applied", is_equal_approx(float(gm.base_stats["max_hp"]), 112.0), str(gm.base_stats["max_hp"]))
	check("attack applied", is_equal_approx(float(gm.base_stats["attack"]), 11.0), str(gm.base_stats["attack"]))
	# 烹飪不再產金幣（金幣唯一來源是戰鬥）：改成產出「料理」，可在市集賣掉。
	check("bonus dish applied", int(gm.inventory.get("dish", 0)) > 0, str(gm.inventory.get("dish", 0)))
	check("no catchup at rank 1", bool(report.get("catchup_applied", true)) == false)
	check("slot freed", str(cooking.slots[slot_index].get("recipe_id", "")) == "")

	# ---------- 烹飪：後追觸發 ----------
	gm.base_stats["max_hp"] = 1000.0   # rank50 9200*0.8 = 7360，遠低於 → 觸發
	gm.base_stats["attack"] = 99999.0  # 高於 1180*0.8=944 → 不觸發
	cooking.player_rank = 80

	var preview: Dictionary = cooking.preview_gain("recipe_slime_jelly")
	var pg: Dictionary = preview.get("final_gain", {})
	# max_hp: base 12 + top10 18500*0.005=92.5 → 104.5
	check("catchup preview hp", is_equal_approx(float(pg.get("max_hp", 0.0)), 104.5), str(pg.get("max_hp")))
	# attack: 已超上限 → 維持 base 1
	check("catchup skips maxed stat", is_equal_approx(float(pg.get("attack", 0.0)), 1.0), str(pg.get("attack")))
	check("catchup flag true", bool(preview.get("catchup_applied", false)) == true)

	# 收成驗證實際套用
	gm.inventory["crops"] = 100
	var s2: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	cooking.rush_slot(int(s2["slot"]), true)
	var r2: Dictionary = cooking.collect_slot(int(s2["slot"]))
	check("catchup applied in collect", bool(r2.get("catchup_applied", false)) == true)
	check("hp after catchup", is_equal_approx(float(gm.base_stats["max_hp"]), 1000.0 + 104.5), str(gm.base_stats["max_hp"]))
	check("attack unchanged (maxed)", is_equal_approx(float(gm.base_stats["attack"]), 99999.0 + 1.0), str(gm.base_stats["attack"]))

	# ---------- 欄位擴充改吃愛心幣（v2）----------
	check("slot 3 免費", cooking.get_slot_count() == 3, str(cooking.get_slot_count()))
	var slot_cost := int(cooking.get_slot_upgrade_cost())
	check("擴第 4 格要 25 心", slot_cost == 25, str(slot_cost))
	gm.inventory["heart_coins"] = 0
	var poor_slot: Dictionary = cooking.buy_slot()
	check("愛心幣不足不能擴格", not bool(poor_slot.get("ok", true)), str(poor_slot.get("reason", "")))
	gm.inventory["heart_coins"] = 1000
	var bought_slot: Dictionary = cooking.buy_slot()
	check("擴格成功", bool(bought_slot.get("ok", false)), str(bought_slot.get("reason", "")))
	check("slot count grows to 4", cooking.get_slot_count() == 4, str(cooking.get_slot_count()))
	check("slots rebuilt to 4", cooking.slots.size() == 4, str(cooking.slots.size()))
	check("擴格扣 25 心", int(gm.inventory["heart_coins"]) == 975, str(gm.inventory["heart_coins"]))

	# 一路擴到上限 9
	for i in range(10):
		cooking.buy_slot()
	check("slot count capped at max", cooking.get_slot_count() == 9, str(cooking.get_slot_count()))
	check("滿了不能再買", int(cooking.get_slot_upgrade_cost()) == -1)

	# 進度推到最高（10 關全通 → 1 + 10*2 = 21），配方才會全開。
	stage.debug_set_progress(99)
	check("進度到頂", stage.get_progress_score() == 21, str(stage.get_progress_score()))

	# ---------- 配方依進度自動解鎖 ----------
	# 進度一變就該即時解鎖達標配方（不必等下次載入存檔），
	# 因此 debug_set_progress 發出的 progress_changed 已經把配方解開了。
	check("recipe auto-unlocked on progress", cooking.is_unlocked("recipe_deep_sea_soup"),
		str(cooking.get_unlocked_recipe_ids()))
	cooking.sync_unlocks_from_progress()
	check("all recipes unlocked at max progress", cooking.is_unlocked("recipe_deep_sea_soup"), str(cooking.get_unlocked_recipe_ids()))

	# ---------- 存檔往返：子系統區塊 ----------
	gm.inventory["gold"] = 4242
	gm.inventory["crops"] = 100
	# 固定名次（模擬已接上真排行榜）：這種模式下名次要原樣往返，不被戰力估算覆寫。
	cooking.rank_auto = false
	cooking.player_rank = 77
	var s3: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	var pending_slot := int(s3["slot"])
	var pending_finish := float(cooking.slots[pending_slot]["finish_at"])
	stage.debug_set_progress(3)

	check("save ok", gm.save_game() == true)

	# 破壞記憶體狀態
	cooking.slots[pending_slot] = {"recipe_id": "", "finish_at": 0.0, "ready": false}
	cooking.unlocked_recipes.clear()
	cooking.player_rank = 1
	stage.highest_cleared = -1
	stage.current_stage_index = 0
	gm.inventory["gold"] = 0

	check("load ok", gm.load_game() == true)
	check("section restored: rank", cooking.player_rank == 77, str(cooking.player_rank))
	check("pinned rank stays pinned after load", cooking.rank_auto == false, str(cooking.rank_auto))
	check("section restored: cleared", stage.highest_cleared == 3, str(stage.highest_cleared))
	check("section restored: pending slot", str(cooking.slots[pending_slot].get("recipe_id", "")) == "recipe_slime_jelly", str(cooking.slots[pending_slot]))
	check("section restored: finish_at", is_equal_approx(float(cooking.slots[pending_slot].get("finish_at", 0.0)), pending_finish))
	check("section restored: unlocked", cooking.unlocked_recipes.size() >= 4, str(cooking.unlocked_recipes.size()))
	check("gold restored", int(gm.inventory["gold"]) == 4242, str(gm.inventory["gold"]))
	check("no double-claim of cooked slot", cooking.is_slot_ready(pending_slot) == false or str(cooking.slots[pending_slot]["recipe_id"]) != "")

	# 舊存檔（只有 rank_auto 欄位、沒有 rank_pinned）必須轉為自動估算。
	# 否則早期版本寫下的 rank_auto=false 會永久黏住，名次永遠停在 1。
	cooking.rank_auto = false
	cooking.player_rank = 1
	var sec: Dictionary = gm.call("get_save_section", cooking.SAVE_SECTION_ID)
	sec.erase("rank_pinned")
	if sec.has("rank_auto"):
		sec.erase("rank_auto")
	gm.call("set_save_section", cooking.SAVE_SECTION_ID, sec)
	cooking.call("_restore_from_save")
	check("legacy save migrates to auto rank", cooking.rank_auto , str(cooking.rank_auto))

	# ---------- 排名更新 API ----------
	cooking.rank_auto = true
	cooking.update_rank_data(12, {}, {})
	check("rank updated", cooking.player_rank == 12, str(cooking.player_rank))
	cooking.update_rank_data(-5, {}, {})
	check("rank clamped to 1", cooking.player_rank == 1, str(cooking.player_rank))

	# ---------- collect_all_ready ----------
	gm.inventory["crops"] = 100
	cooking.player_rank = 1
	# 先清掉先前測試殘留的欄位，並全部加速，確保統計基準乾淨。
	cooking.collect_all_ready()
	for i in range(cooking.slots.size()):
		cooking.slots[i] = {"recipe_id": "", "finish_at": 0.0, "ready": false}

	var started := 0
	for _i in range(cooking.slots.size()):
		if bool(cooking.start_cooking("recipe_slime_jelly").get("ok", false)):
			started += 1

	var ready_count := 0
	for i in range(cooking.slots.size()):
		if not str(cooking.slots[i].get("recipe_id", "")).is_empty():
			cooking.rush_slot(i, true)
			ready_count += 1

	var reports: Array = cooking.collect_all_ready()
	check("collect_all_ready returns all", reports.size() == started and started == ready_count and started > 1, "%d / %d / %d" % [reports.size(), started, ready_count])
	check("all slots freed", cooking.find_free_slot() == 0, str(cooking.find_free_slot()))

	# ---------- 排名估算（後追的前提） ----------
	print("--- 排名估算 ---")
	gm.base_stats["max_hp"] = 100.0
	gm.base_stats["attack"] = 10.0
	gm.base_stats["attack_speed"] = 1.0
	gm.base_stats["crit_rate"] = 0.05
	cooking.rank_auto = true
	check("power score = 20.5 at start", is_equal_approx(float(cooking.call("get_power_score")), 20.5), str(cooking.call("get_power_score")))

	# 進度 1（未通關）時應有戰力就是 20.5；戰力達標 → 排名在門檻內（40）。
	stage.debug_set_progress(-1)
	check("expected power = 20.5 at progress 1", is_equal_approx(float(cooking.call("get_expected_power")), 20.5), str(cooking.call("get_expected_power")))
	check("on-curve player ranks inside threshold", int(cooking.call("estimate_rank")) == 40, str(cooking.call("estimate_rank")))

	# 進度推到 9（progress 11），應有戰力大幅提高；同樣的初始戰力就是「嚴重落後」。
	stage.debug_set_progress(9)
	var expected_high: float = float(cooking.call("get_expected_power"))
	check("expected power grows with progress", expected_high > 20.5 * 5.0, str(expected_high))
	var lagging_rank: int = int(cooking.call("estimate_rank"))
	check("lagging player falls outside threshold", lagging_rank > 50, str(lagging_rank))
	check("rank clamped to max", lagging_rank <= cooking.max_rank, str(lagging_rank))

	# 同樣進度下，戰力達標 → 排名又回到門檻內。戰力與應有水準同比例放大，排名不變。
	var scale: float = expected_high / 20.5
	gm.base_stats["max_hp"] = 100.0 * scale
	gm.base_stats["attack"] = 10.0 * scale
	var on_curve: int = int(cooking.call("estimate_rank"))
	check("on-curve player back inside threshold", on_curve <= 50, str(on_curve))
	gm.base_stats["max_hp"] = 100.0
	gm.base_stats["attack"] = 10.0

	# refresh_rank() 會把估算值寫進 player_rank，並發訊號。
	cooking.player_rank = 1
	var changed: bool = bool(cooking.call("refresh_rank"))
	check("refresh_rank updates player_rank", changed and cooking.player_rank > 50, str(cooking.player_rank))
	check("refresh_rank idempotent", bool(cooking.call("refresh_rank")) == false, str(cooking.player_rank))

	# 實戰情境：落後玩家收成時要真的拿到後追加成。
	gm.base_stats["max_hp"] = 100.0
	gm.base_stats["attack"] = 10.0
	gm.inventory["crops"] = 100
	cooking.rank_auto = true
	cooking.refresh_rank()
	check("rank really > threshold in real flow", cooking.player_rank > 50, str(cooking.player_rank))
	for i in range(cooking.slots.size()):
		cooking.slots[i] = {"recipe_id": "", "finish_at": 0.0, "ready": false}
	var lag_start: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	cooking.rush_slot(int(lag_start["slot"]), true)
	var lag_report: Dictionary = cooking.collect_slot(int(lag_start["slot"]))
	check("lagging collect applies catchup", bool(lag_report.get("catchup_applied", false)) , str(lag_report.get("final_gain", {})))
	check("catchup gave more than base", float((lag_report.get("final_gain", {}) as Dictionary).get("max_hp", 0.0)) > 12.0, str((lag_report.get("final_gain", {}) as Dictionary).get("max_hp", 0.0)))

	# 自動排名可以關掉，或由外部排行榜接管。
	cooking.rank_auto = false
	var fixed_before: int = int(cooking.get("player_rank"))
	gm.base_stats["attack"] = 1.0
	cooking.refresh_rank()
	check("rank_auto=false freezes rank", cooking.player_rank == fixed_before, str(cooking.player_rank))
	cooking.update_rank_data(7, {}, {})
	check("update_rank_data pins rank", cooking.player_rank == 7 and cooking.rank_auto == false, str(cooking.player_rank))

	# ---------- 後追週預算：防「故意不煮」刷加成 ----------
	print("--- 後追週預算 ---")
	cooking.rank_auto = true
	stage.debug_set_progress(9)
	gm.base_stats["max_hp"] = 100.0
	gm.base_stats["attack"] = 10.0
	cooking.refresh_rank()
	check("lagging rank for budget test", cooking.player_rank > 50, str(cooking.player_rank))

	# 軟上限 = rank50 * ratio * soft_cap_ratio = 9200*0.8*0.25 = 1840
	var budget_hp: float = float(cooking.call("get_weekly_budget", "max_hp"))
	check("soft cap = 1840", is_equal_approx(budget_hp, 1840.0), str(budget_hp))
	check("soft cap scales with rank50", is_equal_approx(float(cooking.call("get_weekly_budget", "attack")), 1180.0 * 0.8 * 0.25), str(cooking.call("get_weekly_budget", "attack")))

	# 清空本周用量開始算
	cooking.catchup_week_id = ""
	cooking.catchup_used = {}
	cooking.call("_ensure_week")
	check("week id assigned", not str(cooking.get("catchup_week_id")).is_empty(), str(cooking.get("catchup_week_id")))
	check("fresh week efficiency = 100%", is_equal_approx(float(cooking.call("get_catchup_efficiency", "max_hp")), 1.0), str(cooking.call("get_catchup_efficiency", "max_hp")))

	# 預覽不能消耗額度：看一百次也不該變少。
	for _i in range(5):
		cooking.call("preview_gain", "recipe_slime_jelly")
	check("preview does not consume budget", is_equal_approx(float(cooking.call("get_catchup_efficiency", "max_hp")), 1.0), str(cooking.call("get_catchup_efficiency", "max_hp")))

	# 實際收成才扣：第一次效率 100%，加成 = 92.5（top10 18500*0.005）。
	gm.inventory["crops"] = 500
	for i in range(cooking.slots.size()):
		cooking.slots[i] = {"recipe_id": "", "finish_at": 0.0, "ready": false}
	var b1: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	cooking.rush_slot(int(b1["slot"]), true)
	var br1: Dictionary = cooking.collect_slot(int(b1["slot"]))
	# 配方等級會讓 base_gain 隨製作次數變大（每級 +6%），
	# 所以後追加成的正確驗法是「final - base 要剛好等於 top10×0.5%」，
	# 不能像以前一樣把 base 寫死成 12。
	var base_hp1 := float((br1.get("base_gain", {}) as Dictionary).get("max_hp", 0.0))
	var final_hp1 := float((br1.get("final_gain", {}) as Dictionary).get("max_hp", 0.0))
	check("first collect gets full catchup", is_equal_approx(final_hp1 - base_hp1, 92.5), "base=%.2f final=%.2f" % [base_hp1, final_hp1])
	check("budget consumed by 92.5", is_equal_approx(float(cooking.call("get_weekly_remaining", "max_hp")), 1840.0 - 92.5), str(cooking.call("get_weekly_remaining", "max_hp")))

	# 效率依 exp(-used/budget) 下降：用掉 92.5/1840 → exp(-0.0503) ≈ 0.9510
	var eff1: float = float(cooking.call("get_catchup_efficiency", "max_hp"))
	check("efficiency decays exponentially", is_equal_approx(eff1, exp(-92.5 / 1840.0)), str(eff1))
	check("efficiency just below 100%", eff1 < 1.0 and eff1 > 0.94, str(eff1))

	# 狂吃 40 次：加成越來越少，但永遠 > 0（這就是「還能吃」）。
	var last_bonus := 0.0
	for _i in range(40):
		gm.inventory["crops"] = 500
		for i in range(cooking.slots.size()):
			cooking.slots[i] = {"recipe_id": "", "finish_at": 0.0, "ready": false}
		var s: Dictionary = cooking.start_cooking("recipe_slime_jelly")
		if not bool(s.get("ok", false)):
			continue
		cooking.rush_slot(int(s["slot"]), true)
		var rep: Dictionary = cooking.collect_slot(int(s["slot"]))
		last_bonus = float((rep.get("final_gain", {}) as Dictionary).get("max_hp", 12.0)) - 12.0

	var eff_mid: float = float(cooking.call("get_catchup_efficiency", "max_hp"))
	check("efficiency keeps dropping", eff_mid < eff1, "%.4f -> %.4f" % [eff1, eff_mid])
	check("catchup never fully stops", eff_mid > 0.0, str(eff_mid))
	check("bonus shrinks but stays positive", last_bonus > 0.0 and last_bonus < 92.5, str(last_bonus))

	# 狂吃到軟上限的 4 倍：效率應該趨近 0 但不為 0，且總加成收斂。
	cooking.catchup_used = {"max_hp": 1840.0 * 4.0}
	var eff_far: float = float(cooking.call("get_catchup_efficiency", "max_hp"))
	check("far past soft cap still > 0", eff_far > 0.0 and eff_far < 0.05, str(eff_far))
	check("far efficiency = exp(-4)", is_equal_approx(eff_far, exp(-4.0)), str(eff_far))

	# 基礎屬性永遠不受影響：效率再低也拿得到 base。
	gm.inventory["crops"] = 500
	for i in range(cooking.slots.size()):
		cooking.slots[i] = {"recipe_id": "", "finish_at": 0.0, "ready": false}
	var hp_before_budget: float = float(gm.base_stats["max_hp"])
	var atk_before_budget: float = float(gm.base_stats["attack"])
	var b2: Dictionary = cooking.start_cooking("recipe_slime_jelly")
	cooking.rush_slot(int(b2["slot"]), true)
	var br2: Dictionary = cooking.collect_slot(int(b2["slot"]))
	check("collect ok at near-zero efficiency", bool(br2.get("ok", false)) == true)
	check("base hp untouched by decay", float(gm.base_stats["max_hp"]) - hp_before_budget >= 12.0, str(float(gm.base_stats["max_hp"]) - hp_before_budget))
	check("base attack untouched by decay", float(gm.base_stats["attack"]) - atk_before_budget >= 1.0, str(float(gm.base_stats["attack"]) - atk_before_budget))

	# 累積收斂：狂吃 300 次拿到的總加成，遠低於線性的 300 倍。
	# 這驗「還能吃但吃不動」——不是硬停，而是總量對數成長。
	cooking.catchup_week_id = ""
	cooking.catchup_used = {}
	cooking.call("_ensure_week")
	var full_bonus := 92.5
	var total_bonus := 0.0
	for _i in range(300):
		var b3: Dictionary = cooking.start_cooking("recipe_slime_jelly")
		if not bool(b3.get("ok", false)):
			gm.inventory["crops"] = 500
			continue
		cooking.rush_slot(int(b3["slot"]), true)
		var r3: Dictionary = cooking.collect_slot(int(b3["slot"]))
		total_bonus += float((r3.get("final_gain", {}) as Dictionary).get("max_hp", 12.0)) - 12.0
		gm.inventory["crops"] = 500
	var linear := full_bonus * 300.0
	check("300 collects far below linear", total_bonus < linear * 0.15, "%.0f vs %.0f" % [total_bonus, linear])
	check("300 collects still positive", total_bonus > full_bonus * 20.0, "%.0f" % total_bonus)

	# 跨週重置：把周 ID 改成舊的，效率回到 100%。
	cooking.catchup_week_id = "2000-W01"
	cooking.call("_ensure_week")
	check("new week resets efficiency", is_equal_approx(float(cooking.call("get_catchup_efficiency", "max_hp")), 1.0), str(cooking.call("get_catchup_efficiency", "max_hp")))
	check("week id refreshed", str(cooking.get("catchup_week_id")) != "2000-W01", str(cooking.get("catchup_week_id")))

	# 已用量要進存檔：存 1500 後重讀，效率應該維持 exp(-1500/1840)。
	cooking.catchup_used = {"max_hp": 1500.0}
	var expected_eff := exp(-1500.0 / 1840.0)
	gm.save_game()
	cooking.catchup_used = {}
	cooking.catchup_week_id = ""
	gm.load_game()
	check("catchup_used survives save", is_equal_approx(float(cooking.call("get_catchup_efficiency", "max_hp")), expected_eff), "%f vs %f" % [float(cooking.call("get_catchup_efficiency", "max_hp")), expected_eff])

	print("=== FAILURES: ", failures, " ===")
	get_tree().quit(0 if failures == 0 else 1)
