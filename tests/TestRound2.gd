extends Node

## ============================================================================
## TestRound2.gd — 第二輪內容：作物等級／配方等級／稀有掉落／體型成長
##
## 這份測試存在的理由：這四個系統彼此咬合（作物等級吃稀有物、配方突破吃
## 稀有物、餵食推體型、體型看等級），任何一邊漏接都不會報錯，只會讓玩家
## 覺得「練了半天沒感覺」。所以每一項都驗具體數字，不驗「有回 ok」。
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var db: Node
var table: Node
var home: Node
var cook: Node
var slime: Node
var stage: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	db = get_node_or_null("/root/ResourceDB")
	table = get_node_or_null("/root/RareDropTable")
	home = get_node_or_null("/root/HomesteadSystem")
	cook = get_node_or_null("/root/CookingSystem")
	slime = get_node_or_null("/root/SlimeLevelSystem")
	stage = get_node_or_null("/root/StageSystem")

	check("GameManager 存在", gm != null)
	check("RareDropTable 存在", table != null)
	if gm == null or table == null:
		_finish()
		return

	_test_table()
	_test_homestead_levels()
	_test_recipe_levels()
	_test_recipe_gate()
	_test_body()
	_test_stage_boss()
	_test_mining_cells()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------
# 1. 稀有掉落表
# ---------------------------------------------------------------------------

func _test_table() -> void:
	for section in ["battle", "fishing", "mining", "homestead"]:
		check("稀有表有 %s 分區" % section, bool(table.call("has_section", section)))

	var ids: Array = table.call("ids_for", "battle") as Array
	check("戰鬥掉落 2 種", ids.size() == 2, str(ids))

	# 每個稀有物都要在 ResourceDB，而且 domain 跟分區一致（不得跨區漏料）。
	var all_rare: Array = []
	for section in ["battle", "fishing", "mining", "homestead"]:
		for id: Variant in (table.call("ids_for", section) as Array):
			var rid := str(id)
			all_rare.append(rid)
			check("%s 有註冊" % rid, db.call("all_ids").has(rid))
			check("%s 產地是 %s" % [rid, section],
				str(db.call("domain_of", rid)) == section, str(db.call("domain_of", rid)))
			check("%s 不出現在資源列" % rid,
				not bool((db.call("get_definition", rid) as Dictionary).get("show_in_bar", true)))
	check("八種稀有物互不重複", all_rare.size() == 8, str(all_rare.size()))

	# 挖礦：深度不到或沒炸到特殊岩塊 → 一定不噴。
	var low: Dictionary = table.call("roll", "mining", {"special": true, "depth": 10}) as Dictionary
	check("挖礦淺層不掉稀有", low.is_empty(), str(low))
	var not_special: Dictionary = table.call("roll", "mining", {"special": false, "depth": 500}) as Dictionary
	check("挖礦沒炸特殊岩塊不掉稀有", not_special.is_empty(), str(not_special))

	var cells: Array = table.call("special_cells", "mining") as Array
	check("特殊岩塊清單來自 JSON", cells.has("hard_rock") and cells.has("obsidian"), str(cells))


# ---------------------------------------------------------------------------
# 2. 作物等級
# ---------------------------------------------------------------------------

func _test_homestead_levels() -> void:
	check("HomesteadSystem 存在", home != null)
	if home == null:
		return

	var crop_id := "wheat"
	var crop_ids: Array = []
	for row: Variant in (home.get("crops") as Array):
		crop_ids.append(str((row as Dictionary).get("id", "")))
	check("作物清單非空", not crop_ids.is_empty(), str(crop_ids))
	if not crop_ids.has(crop_id):
		crop_id = str(crop_ids[0])

	check("作物起始等級 1", int(home.call("get_crop_level", crop_id)) == 1)
	check("1 級產量倍率 1.0", is_equal_approx(float(home.call("get_crop_yield_mult", crop_id)), 1.0))
	check("1 級沒有稀有加成", is_equal_approx(float(home.call("get_crop_rare_bonus", crop_id)), 0.0))

	# 價格只吃 crops + gold（自給自足，不吃跨系統素材）。
	var cost: Dictionary = home.call("get_crop_upgrade_cost", crop_id) as Dictionary
	check("升級價格只有 crops 與 gold", cost.has("crops") and cost.has("gold") and cost.size() == 2, str(cost))

	# 沒資源不能升，且不能扣到負數。
	gm.inventory["crops"] = 0
	gm.inventory["gold"] = 0
	var bad: Dictionary = home.call("upgrade_crop", crop_id) as Dictionary
	check("資源不足時升級失敗", bool(bad.get("ok", true)) == false, str(bad.get("reason", "")))
	check("升級失敗不掉等級", int(home.call("get_crop_level", crop_id)) == 1)

	# 給夠資源 → 升到 2 級，產量 +10%。
	gm.inventory["crops"] = int(cost["crops"]) + 500
	gm.inventory["gold"] = int(cost["gold"]) + 500
	var ok: Dictionary = home.call("upgrade_crop", crop_id) as Dictionary
	check("資源夠就能升級", bool(ok.get("ok", false)), str(ok.get("reason", "")))
	check("升級後等級 2", int(home.call("get_crop_level", crop_id)) == 2)
	check("2 級產量倍率 1.1", is_equal_approx(float(home.call("get_crop_yield_mult", crop_id)), 1.1))
	check("2 級仍未到稀有節點", is_equal_approx(float(home.call("get_crop_rare_bonus", crop_id)), 0.0))

	# 直接推到 6 級，驗「每 5 級 1 個節點 → +5%」。
	home.crop_levels[crop_id] = 6
	check("6 級有 1 個稀有節點", int(home.call("get_crop_node_count", crop_id)) == 1)
	check("6 級稀有加成 0.05", is_equal_approx(float(home.call("get_crop_rare_bonus", crop_id)), 0.05))
	check("6 級產量倍率 1.5", is_equal_approx(float(home.call("get_crop_yield_mult", crop_id)), 1.5))
	home.crop_levels[crop_id] = 11
	check("11 級有 2 個稀有節點", int(home.call("get_crop_node_count", crop_id)) == 2)
	check("11 級稀有加成 0.10", is_equal_approx(float(home.call("get_crop_rare_bonus", crop_id)), 0.10))
	home.crop_levels[crop_id] = 1

	# 升級價格隨等級變貴。
	var c1: Dictionary = home.call("get_crop_upgrade_cost", crop_id) as Dictionary
	home.crop_levels[crop_id] = 5
	var c5: Dictionary = home.call("get_crop_upgrade_cost", crop_id) as Dictionary
	check("等級越高越貴", int(c5["gold"]) > int(c1["gold"]), "%d -> %d" % [int(c1["gold"]), int(c5["gold"])])
	home.crop_levels[crop_id] = 1

	# 收成要真的變多（不是只有倍率函式好看）。
	var plots: Array = home.get("plots") as Array
	check("有農地可測", plots.size() > 0, str(plots.size()))
	var index := 0 if plots.size() > 0 else -1
	var crop_def: Dictionary = (home.get("crop_by_id") as Dictionary).get(crop_id, {}) as Dictionary
	if index >= 0:
		var base_yield := int((crop_def.get("yield", {}) as Dictionary).get("crops", 0))
		check("作物基礎收成 > 0", base_yield > 0, str(base_yield))

		home.crop_levels[crop_id] = 1
		(home.get("plots") as Array)[index] = {"crop_id": crop_id, "ready_at": 0.0}
		var low_gain: Dictionary = home.call("harvest", index) as Dictionary
		var low_amount := int((low_gain.get("gained", {}) as Dictionary).get("crops", 0))
		check("1 級收成 = 基礎量", low_amount == base_yield, "%d vs %d" % [low_amount, base_yield])

		home.crop_levels[crop_id] = 6
		(home.get("plots") as Array)[index] = {"crop_id": crop_id, "ready_at": 0.0}
		var high_gain: Dictionary = home.call("harvest", index) as Dictionary
		var high_amount := int((high_gain.get("gained", {}) as Dictionary).get("crops", 0))

		check("6 級收成約為 1 級的 1.5 倍",
			high_amount >= int(round(float(low_amount) * 1.5)) - 1, "%d vs %d" % [low_amount, high_amount])
		home.crop_levels[crop_id] = 1


# ---------------------------------------------------------------------------
# 3. 配方等級（熟練度自動升級）
# ---------------------------------------------------------------------------

## 做一份料理並收成（走真實 start/rush/collect 流程）。
func _cook_once(recipe_id: String) -> Dictionary:
	gm.inventory["crops"] = int(gm.inventory.get("crops", 0)) + 200
	var start: Dictionary = cook.call("start_cooking", recipe_id) as Dictionary
	if not bool(start.get("ok", false)):
		return start
	var slot := int(start.get("slot", -1))
	cook.call("rush_slot", slot, true)
	return cook.call("collect_slot", slot) as Dictionary


func _test_recipe_levels() -> void:
	check("CookingSystem 存在", cook != null)
	if cook == null:
		return

	var rid := "recipe_slime_jelly"
	check("食譜初始 1 級", int(cook.call("get_recipe_level", rid)) == 1)
	check("食譜初始熟練度 0", int(cook.call("get_recipe_mastery", rid)) == 0)
	check("1 級倍率 1.0", is_equal_approx(float(cook.call("get_recipe_mult", rid)), 1.0))
	check("第 1 級需 3 份", int(cook.call("get_mastery_required", 1)) == 3)
	check("升級需求隨等級增加", int(cook.call("get_mastery_required", 2)) > 3)

	cook.player_rank = 1

	# 做 3 份 → 自動升到 2 級，熟練度歸零。
	for _i in range(3):
		var r: Dictionary = _cook_once(rid)
		check("烹飪成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("3 份後升到 2 級", int(cook.call("get_recipe_level", rid)) == 2,
		str(cook.call("get_recipe_level", rid)))
	check("升級後熟練度歸零", int(cook.call("get_recipe_mastery", rid)) == 0,
		str(cook.call("get_recipe_mastery", rid)))
	check("2 級倍率 1.06", is_equal_approx(float(cook.call("get_recipe_mult", rid)), 1.06))

	# 等級真的反映在屬性上：1 級時 max_hp +12，2 級 +12.72。
	gm.base_stats["max_hp"] = 100.0
	var before := float(gm.base_stats["max_hp"])
	var rep: Dictionary = _cook_once(rid)
	var after := float(gm.base_stats["max_hp"])
	check("2 級料理屬性有加成", after > before + 12.0,
		"%.2f" % (after - before))
	check("收成報告帶等級資訊", int(rep.get("recipe_level", 0)) == 2, str(rep.get("recipe_level", 0)))

	# 熟練度會推進，不是只有升級那一刻才有數字。
	gm.base_stats["max_hp"] = 100.0
	var r2: Dictionary = _cook_once(rid)
	check("熟練度隨製作推進", int(r2.get("mastery", -1)) >= 1, str(r2.get("mastery", -1)))
	check("報告帶下一級需求", int(r2.get("mastery_need", 0)) > 0, str(r2.get("mastery_need", 0)))


# ---------------------------------------------------------------------------
# 4. 配方節點突破
# ---------------------------------------------------------------------------

func _test_recipe_gate() -> void:
	if cook == null:
		return

	var rid := "recipe_slime_jelly"
	# 推到 5 級、熟練度 0，驗證「下一級是節點」。
	cook.recipe_levels[rid] = 5
	cook.recipe_mastery[rid] = 0

	check("Lv.5 的下一個是節點", bool(cook.call("is_breakthrough_gate", 6)))
	check("Lv.4 不是節點", not bool(cook.call("is_breakthrough_gate", 5)))
	var gate: Dictionary = cook.call("get_recipe_breakthrough", rid) as Dictionary
	check("節點有突破條件", not gate.is_empty())
	check("節點要吃稀有物", not (gate.get("rare", {}) as Dictionary).is_empty(), str(gate.get("rare", {})))
	check("節點要花金幣", int(gate.get("gold", 0)) > 0, str(gate.get("gold", 0)))
	for id: Variant in (gate.get("rare", {}) as Dictionary).keys():
		check("%s 是稀有掉落物" % str(id), db.call("all_ids").has(str(id)))

	# 熟練度沒滿 → 不能突破。
	for id: Variant in (gate.get("rare", {}) as Dictionary).keys():
		gm.inventory[str(id)] = int(gate["rare"][str(id)]) + 5
	gm.inventory["gold"] = int(gate["gold"]) + 500
	var early: Dictionary = cook.call("breakthrough_recipe", rid) as Dictionary
	check("熟練度不足不能突破", bool(early.get("ok", true)) == false, str(early.get("reason", "")))
	check("失敗不會升等級", int(cook.call("get_recipe_level", rid)) == 5)

	# 熟練度滿了但材料不夠 → 擋下。
	cook.recipe_mastery[rid] = int(cook.call("get_mastery_need", rid))
	gm.inventory["gold"] = 0
	var poor: Dictionary = cook.call("breakthrough_recipe", rid) as Dictionary
	check("材料不足不能突破", bool(poor.get("ok", true)) == false, str(poor.get("reason", "")))

	# 補齊材料 → 突破到 6 級，且材料真的被扣掉。
	gm.inventory["gold"] = int(gate["gold"])
	for id: Variant in (gate.get("rare", {}) as Dictionary).keys():
		gm.inventory[str(id)] = int(gate["rare"][str(id)])
	var ok: Dictionary = cook.call("breakthrough_recipe", rid) as Dictionary
	check("材料齊全可突破", bool(ok.get("ok", false)), str(ok.get("reason", "")))
	check("突破後 6 級", int(cook.call("get_recipe_level", rid)) == 6)
	check("突破扣光金幣", int(gm.inventory.get("gold", -1)) == 0, str(gm.inventory.get("gold", -1)))
	for id: Variant in (gate.get("rare", {}) as Dictionary).keys():
		check("突破扣光 %s" % str(id), int(gm.inventory.get(str(id), -1)) == 0)

	# 突破後下一級不再是節點（7 級）。
	check("突破後不需要連跳", (cook.call("get_recipe_breakthrough", rid) as Dictionary).is_empty())
	cook.recipe_levels[rid] = 1
	cook.recipe_mastery[rid] = 0


# ---------------------------------------------------------------------------
# 5. 史萊姆體型與外觀
# ---------------------------------------------------------------------------

func _test_body() -> void:
	check("SlimeLevelSystem 存在", slime != null)
	if slime == null:
		return

	var info: Dictionary = slime.call("get_body_info") as Dictionary
	check("體型資訊有倍率", info.has("scale"))
	check("體型資訊有體重", info.has("weight_kg"))
	check("體型資訊有外觀清單", info.has("looks"))
	check("體型資訊有總進度", info.has("scale_ratio"), str(info.get("scale_ratio", -1)))
	check("初始倍率在 1.0~1.1", float(info.get("scale", 0.0)) >= 1.0 and float(info.get("scale", 0.0)) <= 1.1,
		str(info.get("scale", 0.0)))
	check("倍率與體重相符（base 1.2 × scale³）",
		is_equal_approx(float(info["weight_kg"]), 1.2 * pow(float(info["scale"]), 3.0)),
		"%.3f" % float(info["weight_kg"]))

	# 餵食經驗：倍率上升、且不會超過上限。
	var before := float(slime.call("get_body_scale"))
	var gain: Dictionary = slime.call("add_shape_exp", 1200.0, "test") as Dictionary
	var after := float(slime.call("get_body_scale"))
	check("餵食會變大", after > before, "%.3f -> %.3f" % [before, after])
	check("餵食回報長大", bool(gain.get("grew", false)))
	slime.shape_exp = 999999.0
	check("體型不超過上限 1.8", float(slime.call("get_body_scale")) <= 1.8 + 0.0001,
		str(slime.call("get_body_scale")))

	# 等級也會推體型；100% 餵食 + 滿級 = 1.8。
	slime.shape_exp = 0.0
	slime.level = 1
	var at1 := float(slime.call("get_body_scale"))
	slime.level = int(slime.get("max_level"))
	var at_max := float(slime.call("get_body_scale"))
	check("等級越高越大", at_max > at1, "%.3f -> %.3f" % [at1, at_max])
	check("滿級 + 零餵食 = 1.6", is_equal_approx(at_max, 1.6), "%.3f" % at_max)
	slime.shape_exp = float(slime.get("shape_exp_full"))
	check("滿級 + 餵食滿 = 1.8", is_equal_approx(float(slime.call("get_body_scale")), 1.8),
		"%.3f" % float(slime.call("get_body_scale")))
	var full_info: Dictionary = slime.call("get_body_info") as Dictionary
	check("滿體型時總進度 = 1", is_equal_approx(float(full_info.get("scale_ratio", 0.0)), 1.0),
		str(full_info.get("scale_ratio", 0.0)))

	# 大突破要解鎖外觀（look）並存檔。
	slime.shape_exp = 0.0
	slime.level = 1
	slime.looks.clear()
	check("初始沒有進階外觀", not bool(slime.call("has_look", "aura")))

	# 外觀名稱來自資料，UI 不會顯示裸 id。
	check("光環有中文名", str(slime.call("look_name", "aura")) == "光環", str(slime.call("look_name", "aura")))
	check("王冠有中文名", str(slime.call("look_name", "crown")) == "王冠")
	check("未知外觀回 id", str(slime.call("look_name", "zzz")) == "zzz")

	# Lv.40 大突破的預告要帶外觀欄位（UI 靠它顯示「解鎖外觀：王冠」）。
	slime.level = int(slime.get("max_level"))
	var preview: Dictionary = slime.call("get_preview") as Dictionary
	check("預告帶等級", not preview.is_empty())
	if int(preview.get("level", 0)) == 40:
		check("Lv.40 預告帶 look", str(preview.get("look", "")) == "crown", str(preview.get("look", "")))
	slime.level = 1


# ---------------------------------------------------------------------------
# 6. 戰鬥 Boss 關與稀有掉落門檻
# ---------------------------------------------------------------------------

func _test_stage_boss() -> void:
	check("StageSystem 存在", stage != null)
	if stage == null:
		return
	var ruins: Dictionary = stage.call("get_stage_by_id", "stage_05_ruins") as Dictionary
	check("古代遺跡是 Boss 關", bool(ruins.get("boss", false)))
	var throne: Dictionary = stage.call("get_stage_by_id", "stage_10_throne") as Dictionary
	check("史萊姆王座是 Boss 關", bool(throne.get("boss", false)))
	var meadow: Dictionary = stage.call("get_stage_by_id", "stage_01_meadow") as Dictionary
	check("草原入口不是 Boss 關", not bool(meadow.get("boss", false)))


# ---------------------------------------------------------------------------
# 7. 挖礦特殊岩塊（資料驅動）
# ---------------------------------------------------------------------------

func _test_mining_cells() -> void:
	var mining = get_node_or_null("/root/MiningSystem")
	check("MiningSystem 存在", mining != null)
	if mining == null:
		return
	var cells: Array = mining.call("_load_special_cells") as Array
	check("挖礦讀到特殊岩塊清單", cells.has("hard_rock") and cells.has("obsidian"), str(cells))
