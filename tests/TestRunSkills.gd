extends Node

## ============================================================================
## TestRunSkills.gd — 任務 6-2：局內三選一技能與生活屬性連動
##
## 驗的重點（真實 RunSkillPool + BattleField + GameManager）：
##   1. 三選一抽出 3 個不重複候選；升級、滿級、is_new 正確
##   2. 技能折算：攻速／多重／穿透／暴擊數值確實加總
##   3. BattleField 收到技能後真的多射箭、能貫穿、傷害吃暴擊
##   4. 生活四系統加成集中在一份 breakdown，戰鬥屬性確實吃到
##      （烹飪圖鑑加 max_hp 後，戰鬥屬性同步上升）
## ============================================================================

const PoolScript := preload("res://scripts/RunSkillPool.gd")
const BattleFieldScript := preload("res://scripts/BattleField.gd")

var failures := 0
var passes := 0
var gm: Node
var battle: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	gm = get_node_or_null("/root/GameManager")
	battle = get_node_or_null("/root/BattleSystem")
	check("GameManager 存在", gm != null)
	check("BattleSystem 存在", battle != null)
	if gm == null or battle == null:
		_finish()
		return

	_test_pool_draft_and_levels()
	_test_modifier_aggregation()
	_test_battlefield_multi_shot()
	_test_battlefield_pierce()
	_test_battlefield_crit()
	_test_life_bonus_breakdown()
	_test_life_bonus_feeds_combat_stats()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _dummy(id: String, hp: float) -> Dictionary:
	return {"id": id, "name": id, "max_hp": hp, "hp": hp}


func _place(f: Node2D, index: int, pos: Vector2) -> void:
	var es: Array = f.get("enemies")
	es[index]["pos"] = pos


func _new_field(enemies: Array) -> Node2D:
	var f: Node2D = BattleFieldScript.new()
	add_child(f)
	f.call("setup", "", {"enemies": enemies})
	return f


# ---------------------------------------------------------------------------

func _test_pool_draft_and_levels() -> void:
	var pool: RefCounted = PoolScript.new(1234)
	check("技能池載入 4 個技能", (pool.get("skills") as Array).size() == 4,
		str((pool.get("skills") as Array).size()))
	check("預設抽 3 張", int(pool.get("draft_choices")) == 3)

	var draft: Array = pool.call("draft")
	check("抽到 3 個候選", draft.size() == 3, str(draft.size()))
	var ids: Array = []
	for d: Dictionary in draft:
		ids.append(str(d.get("id", "")))
		check("候選都是 Lv.1 新技能", bool(d.get("is_new", false)), str(d.get("id")))
	check("候選不重複", ids.size() == 3 and (ids[0] != ids[1] and ids[1] != ids[2] and ids[0] != ids[2]),
		str(ids))

	var picked: Dictionary = pool.call("pick", "pierce")
	check("選技能成功", bool(picked.get("ok", false)), str(picked))
	check("等級為 1", int(picked.get("level", 0)) == 1)
	pool.call("pick", "pierce")
	check("再選同技能升到 2", int(pool.call("level_of", "pierce")) == 2)

	# 滿級後不再出現在候選裡。
	for _i in range(10):
		pool.call("pick", "pierce")
	check("滿級封頂", int(pool.call("level_of", "pierce")) == int(pool.get("max_level")))
	var again: Dictionary = pool.call("pick", "pierce")
	check("滿級不能再選", not bool(again.get("ok", true)))
	var draft2: Array = pool.call("draft", 4)
	var has_pierce := false
	for d: Dictionary in draft2:
		if str(d.get("id", "")) == "pierce":
			has_pierce = true
	check("滿級技能不再出現", not has_pierce)
	pool.call("clear")
	check("clear 後歸零", int(pool.call("level_of", "pierce")) == 0)


func _test_modifier_aggregation() -> void:
	var pool: RefCounted = PoolScript.new(99)
	pool.call("pick", "attack_speed")
	pool.call("pick", "attack_speed")
	pool.call("pick", "multi_shot")
	pool.call("pick", "pierce")
	pool.call("pick", "crit")
	var mods: Dictionary = pool.call("get_modifiers")
	check("攻速疊加 12%×2", is_equal_approx(float(mods.get("atk_speed_percent", 0.0)), 0.24),
		str(mods.get("atk_speed_percent")))
	check("多重射擊 +1 支", int(mods.get("extra_projectiles", 0)) == 1,
		str(mods.get("extra_projectiles")))
	check("穿透 +1", int(mods.get("pierce", 0)) == 1)
	check("暴擊率 +6%", is_equal_approx(float(mods.get("crit_rate", 0.0)), 0.06),
		str(mods.get("crit_rate")))
	check("冷卻倍率 = 1/1.24", is_equal_approx(float(pool.call("cooldown_multiplier")), 1.0 / 1.24),
		str(pool.call("cooldown_multiplier")))


func _test_battlefield_multi_shot() -> void:
	var f := _new_field([_dummy("a", 100000.0)])
	var center: Vector2 = f.get("player_pos")
	_place(f, 0, center + Vector2(300.0, 0.0))
	f.call("apply_run_skills", {"extra_projectiles": 2, "spread_deg": 20.0})
	check("場地記錄額外箭數", int(f.call("get_extra_projectiles")) == 2)
	f.call("release_joystick")
	var shot: Dictionary = f.call("fire_at", "a")
	check("發射成功", bool(shot.get("ok", false)), str(shot))
	check("一次射出 3 支箭", (f.get("projectiles") as Array).size() == 3,
		str((f.get("projectiles") as Array).size()))
	check("回傳箭數為 3", int(shot.get("shots", 0)) == 3, str(shot.get("shots")))


func _test_battlefield_pierce() -> void:
	var f := _new_field([_dummy("e1", 100000.0), _dummy("e2", 100000.0)])
	var center: Vector2 = f.get("player_pos")
	_place(f, 0, center + Vector2(180.0, 0.0))
	_place(f, 1, center + Vector2(360.0, 0.0))
	f.call("apply_run_skills", {"pierce": 1})
	f.call("release_joystick")
	f.call("fire_at", "e1")
	for _i in range(60):
		f.call("tick", 0.02)
	var es: Array = f.get("enemies")
	var hp1 := float(es[0].get("hp", 100000.0))
	var hp2 := float(es[1].get("hp", 100000.0))
	check("第一隻被命中", hp1 < 100000.0, str(hp1))
	check("穿透後第二隻也被命中", hp2 < 100000.0, str(hp2))


func _test_battlefield_crit() -> void:
	var f := _new_field([_dummy("c", 100000.0)])
	var center: Vector2 = f.get("player_pos")
	_place(f, 0, center + Vector2(300.0, 0.0))
	# 暴擊率 100%、暴擊傷害 +50% → 每箭必暴。
	f.call("apply_run_skills", {"crit_rate": 1.0, "crit_dmg_percent": 0.5})
	f.call("release_joystick")
	var shot: Dictionary = f.call("fire_at", "c")
	var dmg := float(shot.get("damage", 0.0))
	var base := float(f.get("_base_atk"))
	check("暴擊傷害高於基礎攻擊", dmg > base, "%s > %s" % [dmg, base])
	check("暴擊倍率 = 基礎 × 2.5", is_equal_approx(dmg, base * 2.5), str(dmg))
	f.queue_free()


func _test_life_bonus_breakdown() -> void:
	var breakdown: Dictionary = gm.call("get_life_bonus_breakdown") as Dictionary
	for key: String in ["mining", "fishing", "homestead", "cooking", "totals"]:
		check("breakdown 有 %s" % key, breakdown.has(key))
	var totals: Dictionary = breakdown.get("totals", {}) as Dictionary
	for key2: String in ["max_hp_flat", "attack_flat", "attack_percent", "atk_speed_flat",
			"move_speed_flat", "crit_dmg_flat", "hp_regen_flat"]:
		check("totals 有 %s" % key2, totals.has(key2))
	# 四系統明細都要能對上 totals（釣魚＋農場是最容易漏的兩條）。
	var fishing: Dictionary = breakdown.get("fishing", {}) as Dictionary
	var homestead: Dictionary = breakdown.get("homestead", {}) as Dictionary
	check("atk_speed_flat 來自釣魚",
		is_equal_approx(float(totals.get("atk_speed_flat", 0.0)),
			float(fishing.get("atk_speed_flat", 0.0))))
	check("attack_percent 來自農場",
		is_equal_approx(float(totals.get("attack_percent", 0.0)),
			float(homestead.get("attack_percent", 0.0))))


func _test_life_bonus_feeds_combat_stats() -> void:
	var before: Dictionary = gm.call("get_player_combat_stats") as Dictionary
	var before_break: Dictionary = gm.call("get_life_bonus_breakdown") as Dictionary
	var before_hp := float(before.get("max_hp", 0.0))

	# 直接塞一道「已發現料理」，料理圖鑑每道 +8 max_hp（data/progression.json）。
	var discovered: Dictionary = gm.get("cooking_discovered") as Dictionary
	var had := discovered.has("__test_recipe__")
	discovered["__test_recipe__"] = true
	var after: Dictionary = gm.call("get_player_combat_stats") as Dictionary
	var after_break: Dictionary = gm.call("get_life_bonus_breakdown") as Dictionary
	var after_hp := float(after.get("max_hp", 0.0))

	var delta_total := float((after_break.get("totals", {}) as Dictionary).get("max_hp_flat", 0.0)) \
		- float((before_break.get("totals", {}) as Dictionary).get("max_hp_flat", 0.0))
	check("新料理讓 breakdown max_hp_flat 上升", delta_total > 0.0, str(delta_total))
	check("戰鬥屬性 max_hp 同步上升", is_equal_approx(after_hp - before_hp, delta_total),
		"%s vs %s" % [after_hp - before_hp, delta_total])

	# 還原，避免污染同一輪其他測試。
	if not had:
		discovered.erase("__test_recipe__")
	check("測試資料已還原", not (gm.get("cooking_discovered") as Dictionary).has("__test_recipe__"))
