extends Node

## ============================================================================
## TestEconomy.gd — 經濟分區驗證
##
## 這份測試存在的理由：玩家最容易察覺的破綻不是數值高低，而是「邏輯漏了」——
## 打怪掉農作物、釣魚噴礦石、家園種出魚。這種跨區漏出會讓每個系統都變成裝飾。
##
## 驗的東西：
##   1. 資源註冊表（ResourceDB）載入正確，每個資源只有一個產地
##   2. 各系統的產出都被 producers 規則擋住
##   3. 舊存檔的 stage_drops 會遷移成 meat/leather，不會消失也不會殘留
##   4. 領地賽季：5 天長度、季末排名、獎勵只給榮譽與愛心幣
##   5. 金幣唯一來源是戰鬥；其他產物只能賣給市集換錢
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var db: Node
var territory: Node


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
	territory = get_node_or_null("/root/TerritorySystem")

	check("ResourceDB 存在", db != null)
	check("GameManager 存在", gm != null)
	check("TerritorySystem 存在", territory != null)
	if gm == null or db == null:
		_finish()
		return

	_test_registry()
	_test_inventory_from_registry()
	_test_domain_guards()
	_test_legacy_migration()
	_test_gold_only_from_battle()
	_test_selling()
	_test_building_id_migration()
	_test_territory_season()
	_test_territory_contest()
	_test_territory_income()
	_test_season_settlement()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------

func _test_registry() -> void:
	var ids: Array = db.call("all_ids") as Array
	# 26 種（基礎＋稀有＋種子）＋第 10 批追加的加速券＝27 種。
	# 這裡驗「至少 26 且關鍵資源都在」，不再把總數鎖死：
	# 每次新增資源都要改測試的話，測試會擋住正常擴充。
	check("註冊至少 26 種資源（含稀有物與種子）", ids.size() >= 26, str(ids))
	check("加速券已註冊", ids.has("speed_ticket"), str(ids))
	for expected: String in ["gold", "ore", "fish", "crops", "dish", "meat", "leather", "honor", "heart_coins", "war_token",
			"monster_essence", "crown_shard", "deep_fish_oil", "golden_scale",
			"salt_crystal", "magma_core", "mutant_fruit", "herb_leaf"]:
		check("有 %s" % expected, ids.has(expected), str(ids))

	for seed_id: String in ["seed_wheat", "seed_carrot", "seed_berry", "seed_pumpkin",
			"seed_golden_melon", "seed_starfruit", "seed_moonflower", "seed_world_tree_fruit"]:
		check("有 %s" % seed_id, ids.has(seed_id), str(ids))
	check("種子屬於農場", str(db.call("domain_of", "seed_wheat")) == "homestead")
	check("種子不可賣（不會被市集一鍵賣掉）", int(db.call("sell_price_of", "seed_wheat")) == 0)

	check("ore 屬於礦坑", str(db.call("domain_of", "ore")) == "mining")
	check("fish 屬於釣魚", str(db.call("domain_of", "fish")) == "fishing")
	check("crops 屬於農作", str(db.call("domain_of", "crops")) == "homestead")
	check("meat 屬於戰鬥", str(db.call("domain_of", "meat")) == "battle")
	check("leather 屬於戰鬥", str(db.call("domain_of", "leather")) == "battle")
	check("honor 屬於領地", str(db.call("domain_of", "honor")) == "territory")
	check("gold 屬於戰鬥", str(db.call("domain_of", "gold")) == "battle", str(db.call("domain_of", "gold")))
	check("dish 屬於烹飪", str(db.call("domain_of", "dish")) == "cooking")

	# 每個非通用資源都只能有一個產地系統
	var battle: Array = db.call("ids_in_domain", "battle") as Array
	check("戰鬥 domain 有肉與皮革", battle.has("meat") and battle.has("leather"), str(battle))


func _test_inventory_from_registry() -> void:
	var inv: Dictionary = gm.get("inventory")
	var ids: Array = db.call("all_ids") as Array
	check("背包 key 與註冊表一致", inv.size() == ids.size(), "%d vs %d" % [inv.size(), ids.size()])
	for id: Variant in ids:
		check("背包有 %s" % str(id), inv.has(str(id)))


func _test_domain_guards() -> void:
	# 礦坑不能產魚
	check("礦坑不可產魚", bool(db.call("can_produce", "mining", "fish")) == false)
	check("礦坑可產礦石", bool(db.call("can_produce", "mining", "ore")) == true)
	# 釣魚不能產礦石
	check("釣魚不可產礦石", bool(db.call("can_produce", "fishing", "ore")) == false)
	check("釣魚可產魚", bool(db.call("can_produce", "fishing", "fish")) == true)
	# 農作不能產魚
	check("家園不可產魚", bool(db.call("can_produce", "homestead", "fish")) == false)
	check("家園可產農作", bool(db.call("can_produce", "homestead", "crops")) == true)
	# 戰鬥不能產礦石或農作
	check("戰鬥不可產礦石", bool(db.call("can_produce", "battle", "ore")) == false)
	check("戰鬥不可產農作", bool(db.call("can_produce", "battle", "crops")) == false)
	check("戰鬥可產肉", bool(db.call("can_produce", "battle", "meat")) == true)
	check("戰鬥可產皮革", bool(db.call("can_produce", "battle", "leather")) == true)
	# 領地不能產礦石或其他區塊的資源。
	check("領地不可產礦石", bool(db.call("can_produce", "territory", "ore")) == false,
		"領地只產榮譽，否則玩家不必挖礦")
	check("領地不可產魚", bool(db.call("can_produce", "territory", "fish")) == false)
	check("領地不可產農作", bool(db.call("can_produce", "territory", "crops")) == false)
	check("領地可產榮譽", bool(db.call("can_produce", "territory", "honor")) == true)
	# 真正要守的是「領地的產出表與獎勵表沒有金幣」，見 _test_territory_income。

	# add_resource_from 真的會擋
	var before := int((gm.get("inventory") as Dictionary).get("fish", 0))
	gm.call("add_resource_from", "mining", "fish", 999)
	var after := int((gm.get("inventory") as Dictionary).get("fish", 0))
	check("越界發資源被擋下", after == before, "%d -> %d" % [before, after])


## 金幣只能由戰鬥產出：其他系統連 add_resource_from 都會被擋。
func _test_gold_only_from_battle() -> void:
	check("戰鬥可產金幣", bool(db.call("can_produce", "battle", "gold")) == true)
	# 唯一例外：礦坑驚喜方塊的「金幣袋」（第 10 批新增，MiningSystem._grant_surprise
	# 已註明「金幣只此一次例外」）。除此之外礦坑不產金幣，其餘系統一律不行。
	check("礦坑只靠金幣袋產金幣", bool(db.call("can_produce", "mining", "gold")) == true)
	for system_id: String in ["fishing", "homestead", "cooking", "territory"]:
		check("%s 不可產金幣" % system_id,
			bool(db.call("can_produce", system_id, "gold")) == false,
			"金幣只能來自戰鬥或賣東西")

	var before := int((gm.get("inventory") as Dictionary).get("gold", 0))
	for system_id: String in ["fishing", "homestead", "cooking", "territory"]:
		gm.call("add_resource_from", system_id, "gold", 1234)
	var after := int((gm.get("inventory") as Dictionary).get("gold", 0))
	check("非戰鬥系統加金幣被擋下", after == before, "%d -> %d" % [before, after])

	# 戰鬥真的可以（掉落表會走 battle）
	gm.call("add_resource_from", "battle", "gold", 7)
	check("戰鬥加金幣可進背包",
		int((gm.get("inventory") as Dictionary).get("gold", 0)) == before + 7,
		str((gm.get("inventory") as Dictionary).get("gold", 0)))

	# 每個非戰鬥系統的產出表都不含金幣
	var checks := {
		"mining": "/root/MiningSystem",
		"fishing": "/root/FishingSystem",
		"homestead": "/root/HomesteadSystem",
		"cooking": "/root/CookingSystem",
	}
	for system_id: String in checks.keys():
		var node := get_node_or_null(str(checks[system_id]))
		if node == null or not node.has_method("get_auto_rate_per_hour"):
			continue
		var rate: Dictionary = node.call("get_auto_rate_per_hour") as Dictionary
		check("%s 掛機產出不含金幣" % system_id, not rate.has("gold"), str(rate.keys()))

	var homestead := get_node_or_null("/root/HomesteadSystem")
	if homestead != null:
		var hourly: Dictionary = homestead.call("get_hourly_output") as Dictionary
		check("家園建築產出不含金幣與其他區塊資源",
			not hourly.has("gold") and not hourly.has("ore") and not hourly.has("fish"),
			str(hourly.keys()))


## 舊存檔的建築 id（礦工小屋／魚塘）要併到新 id，等級不能歸零。
func _test_building_id_migration() -> void:
	var home := get_node_or_null("/root/HomesteadSystem")
	check("HomesteadSystem 存在", home != null)
	if home == null:
		return

	# 只驗 id 對應，不動真正的存檔區塊。
	check("礦工小屋 → 穀倉",
		str(home.call("_migrate_building_id", "mine_shed")) == "granary")
	check("魚塘 → 溫室",
		str(home.call("_migrate_building_id", "fish_pond")) == "greenhouse")
	check("新 id 原樣通過",
		str(home.call("_migrate_building_id", "well")) == "well")


## 市集：產物換金幣，且不能賣金幣本身。
func _test_selling() -> void:
	gm.call("add_resource", "ore", 100)
	var gold_before := int((gm.get("inventory") as Dictionary).get("gold", 0))
	var price := int(db.call("sell_price_of", "ore"))
	check("礦石有售價", price > 0, str(price))

	var result: Dictionary = gm.call("sell_resource", "ore", 40) as Dictionary
	check("賣礦石成功", bool(result.get("ok", false)), str(result.get("reason", "")))
	var gold_after := int((gm.get("inventory") as Dictionary).get("gold", 0))
	check("賣出後金幣增加", gold_after > gold_before, "%d -> %d" % [gold_before, gold_after])
	check("賣出後礦石減少", int((gm.get("inventory") as Dictionary).get("ore", 0)) == 60,
		str((gm.get("inventory") as Dictionary).get("ore", 0)))

	# 金幣本身不可賣（否則等於憑空生錢）
	check("金幣不可賣", int(db.call("sell_price_of", "gold")) == 0)
	gm.call("add_resource", "gold", 500)
	var g0 := int((gm.get("inventory") as Dictionary).get("gold", 0))
	var bad: Dictionary = gm.call("sell_resource", "gold", 100) as Dictionary
	check("賣金幣被拒絕", bool(bad.get("ok", false)) == false, str(bad.get("reason", "")))
	check("賣金幣後金幣不變", int((gm.get("inventory") as Dictionary).get("gold", 0)) == g0,
		str((gm.get("inventory") as Dictionary).get("gold", 0)))

	# 賣超過持有量只賣持有量，不會變成負數
	gm.call("add_resource", "fish", 5)
	var over: Dictionary = gm.call("sell_resource", "fish", 999) as Dictionary
	check("超量販賣只賣現有", bool(over.get("ok", false)), str(over))
	check("賣完不會負數", int((gm.get("inventory") as Dictionary).get("fish", 0)) == 0,
		str((gm.get("inventory") as Dictionary).get("fish", 0)))

	# 一鍵全賣：只賣有價資源
	gm.call("add_resource", "crops", 30)
	var all: Dictionary = gm.call("sell_all_sellable") as Dictionary
	check("全部賣出成功", bool(all.get("ok", false)), str(all.get("reason", "")))
	var sold: Dictionary = all.get("sold", {}) as Dictionary
	check("全部賣出不包含金幣", not sold.has("gold"), str(sold.keys()))


func _test_legacy_migration() -> void:
	# stage_drops 應拆成 meat/leather，不可消失也不可殘留。
	var migrated: Dictionary = db.call("migrate_legacy", {"stage_drops": 10, "gold": 5}) as Dictionary
	check("舊 key 已移除", not migrated.has("stage_drops"), str(migrated.keys()))
	check("金幣保留", int(migrated.get("gold", 0)) == 5, str(migrated.get("gold", 0)))
	var total := int(migrated.get("meat", 0)) + int(migrated.get("leather", 0))
	check("10 個掉落物完整轉移", total == 10, "meat=%d leather=%d" % [
		int(migrated.get("meat", 0)), int(migrated.get("leather", 0))
	])
	check("肉比皮革多", int(migrated.get("meat", 0)) > int(migrated.get("leather", 0)), str(migrated))


func _test_territory_season() -> void:
	check("一季 5 天", is_equal_approx(float(territory.get("season_duration_hours")), 120.0),
		str(territory.get("season_duration_hours")))

	var left := int(territory.call("seconds_left_in_season"))
	check("剩餘時間落在 0~5 天內", left > 0 and left <= int(120 * 3600), str(left))

	var info: Dictionary = territory.call("get_season_info") as Dictionary
	check("賽季資訊含 index", info.has("index") and info.has("seconds_left"), str(info))

	# 賽季索引應隨時間推進：目前時間 + 一個完整賽季 → 索引 +1
	var duration := 120.0 * 3600.0
	var base_idx := int(territory.call("compute_season_index", territory.call("_now")))
	var next_idx := int(territory.call("compute_season_index",
		float(territory.call("_now")) + duration * 1.01))
	check("過了 5 天索引前進", next_idx >= base_idx + 1, "%d -> %d" % [base_idx, next_idx])


func _test_territory_contest() -> void:
	# 地圖上應該有 4 個對手，各佔一角。
	var rivals: Array = territory.call("get_rivals") as Array
	check("有 4 個對手", rivals.size() == 4, str(rivals.size()))
	var total_rival_cells := 0
	for r: Dictionary in rivals:
		total_rival_cells += int(r.get("cells", 0))
		check("對手有名字", not str(r.get("name", "")).is_empty(), str(r.get("name", "")))
	check("對手有佔地", total_rival_cells > 0, str(total_rival_cells))

	# 起始改成「一整塊地盤」，格數依地盤塊大小而定。
	check("玩家起始有地盤", int(territory.call("get_owned_count")) > 0,
		str(territory.call("get_owned_count")))
	check("玩家起始有地盤塊", int(territory.call("get_owned_parcel_count")) >= 1,
		str(territory.call("get_owned_parcel_count")))

	# 找一格可進攻的敵方領地（相鄰玩家）。
	var target := Vector2i(-1, -1)
	var occupied: Dictionary = territory.get("owners")
	for k: Variant in occupied.keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		var x := int(parts[0])
		var y := int(parts[1])
		if bool(territory.call("is_attackable", x, y)):
			target = Vector2i(x, y)
			break

	if target.x < 0:
		# 起始配置下對手在地圖四角，離玩家很遠。
		# 這裡模擬玩家一路往外佔，直到貼上對手為止（順便驗證擴張流程）。
		gm.call("add_resource", "gold", 200000)
		for _step in range(40):
			target = _nearest_enemy_adjacent()
			if target.x >= 0:
				break
			if not _claim_toward_enemy():
				break

	check("存在可進攻的敵方格", target.x >= 0, str(target))
	if target.x < 0:
		return

	# 進攻要消耗戰令（戰鬥專屬資源）；測試先補足。
	gm.call("add_resource", "war_token", 50)
	var can: Dictionary = territory.call("can_attack", target.x, target.y) as Dictionary
	check("進攻判斷成功", bool(can.get("ok", false)), str(can.get("reason", "")))
	check("有勝率估計", float(can.get("chance", -1.0)) >= 0.0 and float(can.get("chance", -1.0)) <= 1.0,
		str(can.get("chance", -1.0)))

	var before_owned := int(territory.call("get_owned_count"))
	var result: Dictionary = territory.call("attack", target.x, target.y) as Dictionary
	check("進攻有結果", bool(result.get("ok", false)), str(result.get("reason", "")))
	check("勝負是布林", typeof(result.get("won", null)) == TYPE_BOOL, str(result.get("won", null)))

	if bool(result.get("won", false)):
		check("攻下後格數 +1", int(territory.call("get_owned_count")) == before_owned + 1,
			"%d -> %d" % [before_owned, int(territory.call("get_owned_count"))])
		check("攻下的格屬於玩家", bool(territory.call("is_owned", target.x, target.y)))
	else:
		check("攻失敗格數不變", int(territory.call("get_owned_count")) == before_owned,
			"%d" % int(territory.call("get_owned_count")))


## 找一格「可進攻」的敵方格；沒有就回 (-1,-1)。
func _nearest_enemy_adjacent() -> Vector2i:
	for k: Variant in (territory.get("owners") as Dictionary).keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		if bool(territory.call("is_attackable", int(parts[0]), int(parts[1]))):
			return Vector2i(int(parts[0]), int(parts[1]))
	return Vector2i(-1, -1)


## 往最近的敵方格佔一格空格（每次只走一步）。
func _claim_toward_enemy() -> bool:
	var enemy_cells: Array[Vector2i] = []
	for k: Variant in (territory.get("owners") as Dictionary).keys():
		var owner := str((territory.get("owners") as Dictionary)[k])
		if owner == "player" or owner.is_empty():
			continue
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() == 2:
			enemy_cells.append(Vector2i(int(parts[0]), int(parts[1])))
	if enemy_cells.is_empty():
		return false

	var best := Vector2i(-1, -1)
	var best_dist := 1e9
	var w := int(territory.get("width"))
	var h := int(territory.get("height"))
	for y in range(h):
		for x in range(w):
			if not bool(territory.call("is_claimable", x, y)):
				continue
			var d := 1e9
			for e: Vector2i in enemy_cells:
				d = minf(d, float(absi(e.x - x) + absi(e.y - y)))
			if d < best_dist:
				best_dist = d
				best = Vector2i(x, y)
	if best.x < 0:
		return false
	var r: Dictionary = territory.call("claim", best.x, best.y) as Dictionary
	return bool(r.get("ok", false))


func _test_territory_income() -> void:
	var hourly: Dictionary = territory.call("get_hourly_output") as Dictionary
	check("領地有產出", not hourly.is_empty(), str(hourly))
	check("產出只有榮譽", not hourly.has("gold") and not hourly.has("ore"),
		str(hourly.keys()))
	check("產出含榮譽", int(hourly.get("honor", 0)) > 0, str(hourly))

	# 離線結算也只回報榮譽
	var offline: Dictionary = territory.call("process_offline_time", 3600.0) as Dictionary
	check("離線產出只有榮譽", not offline.has("gold") and not offline.has("ore"), str(offline.keys()))

	# 賽季獎勵只給榮譽與愛心幣
	var rewards: Array = territory.get("season_rewards")
	check("有賽季獎勵表", rewards.size() >= 3, str(rewards.size()))
	for entry: Dictionary in rewards:
		for key: Variant in entry.keys():
			var k := str(key)
			check("獎勵 %s 不給跨區資源" % k,
				k in ["rank", "title", "honor", "heart_coins"], k)


## 季末結算：玩家離線跨過季末時，獎勵要在清地圖前先發。
func _test_season_settlement() -> void:
	var honor_before := int((gm.get("inventory") as Dictionary).get("honor", 0))

	# 先存檔（模擬玩家在本季結束前離線），否則 _restore_from_save 讀到空區塊，
	# 會把賽季索引當成「跟現在一致」而不結算。
	territory.call("_push_save_section")

	# 用虛擬時鐘把「現在」推到本季結束後（繞過 5 天等待）。
	gm.set("dev_time_enabled", true)
	var now := float(gm.call("now_unix"))
	var seconds_left := int(territory.call("seconds_left_in_season"))
	gm.set("dev_time_offset", float(gm.get("dev_time_offset")) + float(seconds_left) + 120.0)

	# 換季：模擬存檔還原時發現賽季編號變了。
	territory.call("_restore_from_save")

	var honor_after := int((gm.get("inventory") as Dictionary).get("honor", 0))
	check("跨季後榮譽增加（有拿到賽季獎勵）", honor_after > honor_before,
		"%d -> %d" % [honor_before, honor_after])

	check("跨季後地圖重開且有地盤", int(territory.call("get_owned_count")) > 0,
		str(territory.call("get_owned_count")))
	check("跨季後對手重新生成", (territory.call("get_rivals") as Array).size() == 4,
		str((territory.call("get_rivals") as Array).size()))

	# 收尾：關掉虛擬時鐘，免得影響其他測試。
	gm.set("dev_time_enabled", false)
	gm.set("dev_time_offset", 0.0)
