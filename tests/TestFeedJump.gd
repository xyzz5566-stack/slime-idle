extends Node

## ============================================================================
## TestFeedJump.gd — 食物欄（廚房收成 → 史萊姆餵食）與突破料理跳轉
##
## 驗三件事：
##   1. collect_slot(store_only=true) 只入庫，屬性與體型經驗「不」套用
##   2. feed_slime / feed_all 真的套用屬性，且保留突破需求量
##   3. 預告從「距節點 2 級」就出現，且 get_breakthrough_dish_need 給得出食譜 id
## ============================================================================

var failures := 0
var passes := 0

var gm: Node
var cook: Node
var slime: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	cook = get_node_or_null("/root/CookingSystem")
	slime = get_node_or_null("/root/SlimeLevelSystem")

	check("GameManager 存在", gm != null)
	check("CookingSystem 存在", cook != null)
	check("SlimeLevelSystem 存在", slime != null)
	if gm == null or cook == null or slime == null:
		_finish()
		return

	_test_store_only()
	_test_feed_applies()
	_test_reserve()
	_test_preview_window()
	_test_refill_ladder()
	_finish()


# ---------------------------------------------------------------------------
# 1. 收取只入庫
# ---------------------------------------------------------------------------

func _test_store_only() -> void:
	print("--- 收取只入庫 ---")
	cook.set("dish_stock", {})
	var hp_before := float(gm.base_stats.get("max_hp", 0.0))
	var shape_before := float(slime.get("shape_exp"))

	gm.inventory["crops"] = 200
	var start: Dictionary = cook.call("start_cooking", "recipe_slime_jelly", -1) as Dictionary
	check("開煮成功", bool(start.get("ok", false)), str(start.get("reason", "")))
	var slot := int(start.get("slot", -1))
	cook.call("rush_slot", slot, true)

	var report: Dictionary = cook.call("collect_slot", slot, true) as Dictionary
	check("入庫成功", bool(report.get("ok", false)), str(report.get("reason", "")))
	check("入庫標記 store_only", bool(report.get("store_only", false)) == true)
	check("庫存 +1", int(cook.call("get_dish_amount", "recipe_slime_jelly")) == 1,
		str(cook.call("get_dish_amount", "recipe_slime_jelly")))
	check("入庫不套用屬性", is_equal_approx(float(gm.base_stats.get("max_hp", 0.0)), hp_before),
		"%.2f -> %.2f" % [hp_before, float(gm.base_stats.get("max_hp", 0.0))])
	check("入庫不給體型經驗", is_equal_approx(float(slime.get("shape_exp")), shape_before),
		"%.2f -> %.2f" % [shape_before, float(slime.get("shape_exp"))])
	check("歷史份數照算（突破用）", int(cook.call("get_cooked_count", "recipe_slime_jelly")) >= 1,
		str(cook.call("get_cooked_count", "recipe_slime_jelly")))


# ---------------------------------------------------------------------------
# 2. 餵食才套用
# ---------------------------------------------------------------------------

func _test_feed_applies() -> void:
	print("--- 餵食才套用 ---")
	cook.set("dish_stock", {})
	# 餵食需求只看庫存，先塞 3 份。
	cook.set("dish_stock", {"recipe_slime_jelly": 3})

	var hp_before := float(gm.base_stats.get("max_hp", 0.0))
	var shape_before := float(slime.get("shape_exp"))

	var r: Dictionary = cook.call("feed_slime", "recipe_slime_jelly", 2) as Dictionary
	check("餵 2 份成功", bool(r.get("ok", false)), str(r.get("reason", "")))
	check("餵食回報數量 2", int(r.get("count", 0)) == 2, str(r.get("count", 0)))
	check("庫存剩 1", int(cook.call("get_dish_amount", "recipe_slime_jelly")) == 1,
		str(cook.call("get_dish_amount", "recipe_slime_jelly")))
	check("餵食套用屬性（增加）", float(gm.base_stats.get("max_hp", 0.0)) > hp_before,
		"%.2f -> %.2f" % [hp_before, float(gm.base_stats.get("max_hp", 0.0))])
	check("餵食給體型經驗", float(slime.get("shape_exp")) > shape_before,
		"%.2f -> %.2f" % [shape_before, float(slime.get("shape_exp"))])

	# 一鍵餵全部
	cook.set("dish_stock", {"recipe_slime_jelly": 2, "recipe_berry_stew": 1})
	var all: Dictionary = cook.call("feed_all") as Dictionary
	check("一鍵餵食成功", bool(all.get("ok", false)), str(all.get("reason", "")))
	check("一鍵餵食共 3 份", int(all.get("count", 0)) == 3, str(all.get("count", 0)))
	check("餵完庫存清空", (cook.call("get_dish_stock") as Dictionary).is_empty(),
		str(cook.call("get_dish_stock")))
	check("沒貨時餵食被拒", not bool((cook.call("feed_slime", "recipe_slime_jelly", 1) as Dictionary).get("ok", true)))


# ---------------------------------------------------------------------------
# 3. 突破保留量
# ---------------------------------------------------------------------------

func _test_reserve() -> void:
	print("--- 突破保留量 ---")
	cook.set("dish_stock", {"recipe_slime_jelly": 5})
	# 手動造出「Lv.8 預告 Lv.10、需 2 份果凍」的情境。
	var claimed: Dictionary = slime.get("claimed") as Dictionary
	claimed[5] = true
	slime.set("preview_from_level", 99)
	slime.set("level", 8)

	# 需求份數直接問系統，不寫死（資料檔改了測試才不會假性失敗）。
	var reserve := int(cook.call("get_feed_reserve", "recipe_slime_jelly"))
	check("保留量 > 0", reserve > 0, str(reserve))
	var expect_feedable := maxi(0, 5 - reserve)
	check("可餵數量扣掉保留", int(cook.call("get_feedable_amount", "recipe_slime_jelly")) == expect_feedable,
		"%d vs %d" % [int(cook.call("get_feedable_amount", "recipe_slime_jelly")), expect_feedable])

	var r: Dictionary = cook.call("feed_slime", "recipe_slime_jelly", 10) as Dictionary
	check("超量餵食被夾到可餵量", int(r.get("count", 0)) == expect_feedable, str(r.get("count", 0)))
	check("保留的份數還在", int(cook.call("get_dish_amount", "recipe_slime_jelly")) == reserve,
		str(cook.call("get_dish_amount", "recipe_slime_jelly")))
	check("全保留時餵不動", not bool((cook.call("feed_slime", "recipe_slime_jelly", 1) as Dictionary).get("ok", true)))

	slime.set("level", 1)
	cook.set("dish_stock", {})


# ---------------------------------------------------------------------------
# 4. 提前兩級預告
# ---------------------------------------------------------------------------

func _test_preview_window() -> void:
	print("--- 提前兩級預告 ---")
	cook.set("dish_stock", {})

	# 實際到 Lv.8 時 Lv.5 那個小節點一定早就領過了，先標記掉，
	# 否則 next_breakthrough() 會一直指向 Lv.5（測試自己踩過的坑）。
	var claimed: Dictionary = slime.get("claimed") as Dictionary
	claimed[5] = true

	# 把基準門檻調高，單獨驗「差 2 級就預告」這條規則。
	# （正式資料 preview_from_level=3 會更早顯示，那是原本就有的設計。）
	slime.set("preview_from_level", 99)
	slime.set("level", 7)
	check("差 3 級不預告", (slime.call("get_preview") as Dictionary).is_empty(),
		str(slime.call("get_preview")))

	# Lv.8 = 差 2 級 → 開始預告，而且要帶出 Lv.10 的料理需求。
	slime.set("level", 8)
	var preview: Dictionary = slime.call("get_preview") as Dictionary
	check("Lv.8 提前預告", not preview.is_empty(), str(preview.get("level", -1)))
	check("預告節點是 Lv.10", int(preview.get("level", 0)) == 10, str(preview.get("level", 0)))

	var need: Dictionary = slime.call("get_breakthrough_dish_need") as Dictionary
	check("帶出突破料理需求", not need.is_empty(), str(need))
	slime.set("preview_from_level", 3)
	check("有食譜 id", not str(need.get("recipe_id", "")).is_empty(), str(need.get("recipe_id", "")))
	check("需要份數 > 0", int(need.get("need", 0)) > 0, str(need.get("need", 0)))

	# 預告階段 CookingSystem 要回報保留量（即時查詢 SlimeLevelSystem）。
	var rid := str(need.get("recipe_id", ""))
	check("保留量等於需求量",
		int(cook.call("get_feed_reserve", rid)) == int(need.get("need", 0)),
		str(cook.call("get_feed_reserve", rid)))

	# 回到未到預告的等級 → 保留量要歸零，不能卡著永遠餵不了。
	slime.set("level", 1)
	check("退回低等不留保留", int(cook.call("get_feed_reserve", rid)) == 0,
		str(cook.call("get_feed_reserve", rid)))


# ---------------------------------------------------------------------------
# 5. 補充購買階梯（挖礦／釣魚共用）
# ---------------------------------------------------------------------------

func _test_refill_ladder() -> void:
	print("--- 補充購買階梯 ---")
	var mine := get_node_or_null("/root/MiningSystem")
	var fish := get_node_or_null("/root/FishingSystem")
	if mine == null or fish == null:
		check("MiningSystem/FishingSystem 存在", false)
		return

	# 純定價表：前 5 次金幣；第 6 次起愛心幣階梯 20/40/70/110/160，之後每次 +60。
	var gold := [500, 800, 1200, 1800, 2500]
	for i in range(5):
		var p: Dictionary = RefillShop.price_for(i)
		check("第 %d 次是金幣 %d" % [i + 1, gold[i]],
			str(p.get("currency", "")) == "gold" and int(p.get("amount", 0)) == gold[i], str(p))
	var hearts := [20, 40, 70, 110, 160]
	for i in range(5, 10):
		var p: Dictionary = RefillShop.price_for(i)
		check("第 %d 次是 %d 愛心" % [i + 1, hearts[i - 5]],
			str(p.get("currency", "")) == "heart_coins" and int(p.get("amount", 0)) == hearts[i - 5], str(p))
	var late6: Dictionary = RefillShop.price_for(10)
	check("第 11 次是 220 愛心", int(late6.get("amount", 0)) == 220, str(late6))
	var late7: Dictionary = RefillShop.price_for(11)
	check("第 12 次是 280 愛心", int(late7.get("amount", 0)) == 280, str(late7))

	check("金幣還剩 5 次", RefillShop.gold_left(0) == 5, str(RefillShop.gold_left(0)))
	check("買 3 次後剩 2 次", RefillShop.gold_left(3) == 2, str(RefillShop.gold_left(3)))
	check("買滿 5 次後剩 0 次", RefillShop.gold_left(5) == 0, str(RefillShop.gold_left(5)))

	# 挖礦：真的買 6 次，第 6 次要扣愛心幣。
	gm.set("unlimited_hearts", false)
	gm.inventory["gold"] = 100000
	gm.inventory["heart_coins"] = 500
	mine.set("energy", 0.0)
	mine.set("refill_bought_today", 0)

	var hearts_before := int(gm.inventory["heart_coins"])
	for i in range(5):
		var r: Dictionary = mine.call("buy_refill") as Dictionary
		check("挖礦第 %d 次補充成功" % [i + 1], bool(r.get("ok", false)), str(r.get("reason", "")))
	check("前 5 次沒扣愛心", int(gm.inventory["heart_coins"]) == hearts_before,
		str(gm.inventory["heart_coins"]))
	check("第 6 次轉愛心幣", str((mine.call("get_refill_price") as Dictionary).get("currency", "")) == "heart_coins",
		str(mine.call("get_refill_price")))

	var sixth: Dictionary = mine.call("buy_refill") as Dictionary
	check("第 6 次購買成功", bool(sixth.get("ok", false)), str(sixth.get("reason", "")))
	check("第 6 次扣 20 愛心", int(gm.inventory["heart_coins"]) == hearts_before - 20,
		str(gm.inventory["heart_coins"]))
	check("能量有補上去", float(mine.get("energy")) > 0.0, str(mine.get("energy")))

	# 跨日重置回金幣價。
	mine.set("day_id", "")
	mine.call("_ensure_day")
	check("跨日重置購買次數", int(mine.get("refill_bought_today")) == 0, str(mine.get("refill_bought_today")))
	check("重置後回到金幣價", str((mine.call("get_refill_price") as Dictionary).get("currency", "")) == "gold",
		str(mine.call("get_refill_price")))

	# 釣魚：同一套定價。
	fish.set("spear_count", 0.0)
	# 要先讓 day_id 對上今天，否則 _ensure_refill_day() 會把它歸零
	# ——這正是「跨日重置」的正確行為，測試得先站穩在今天。
	fish.set("refill_day_id", str(fish.call("_refill_day")))
	fish.set("refill_bought_today", 3)
	check("釣魚第 4 次是 1800 金幣",
		int((fish.call("get_refill_price") as Dictionary).get("amount", 0)) == 1800,
		str(fish.call("get_refill_price")))
	var fr: Dictionary = fish.call("buy_refill") as Dictionary
	check("釣魚補充成功", bool(fr.get("ok", false)), str(fr.get("reason", "")))
	check("魚叉補 10 支", is_equal_approx(float(fish.call("get_spear_count")), 10.0),
		str(fish.call("get_spear_count")))


func _finish() -> void:
	print("=== RESULT passes=%d failures=%d ===" % [passes, failures])
	get_tree().quit(0 if failures == 0 else 1)
