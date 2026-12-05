extends Node

## ============================================================================
## TestBattleField.gd — 任務 6-1：類弓箭傳說移動與自動射擊
##
## 驗的重點（真實 BattleField + 真實 BattleSystem，不 mock 數值）：
##   1. 拖曳搖桿會移動、放開立刻停止，方向與速度正確
##   2. 移動被場地邊界夾住，不會走出競技場
##   3. 站定自動鎖定「最近敵人」並發射投射物
##   4. 投射物真的飛過去扣血、擊殺後場地清空
##   5. 移動中不自動射；自動戰鬥模式下移動中仍持續射
##   6. 掃蕩模式沿用 BattleSystem.grind_stage 的回傳格式
## ============================================================================

const BattleFieldScript := preload("res://scripts/BattleField.gd")

var failures := 0
var passes := 0
var field: Node2D
var battle: Node


func check(label: String, cond: bool, extra: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  ", label, " ", extra)
	else:
		failures += 1
		print("FAIL  ", label, " ", extra)


func _ready() -> void:
	battle = get_node_or_null("/root/BattleSystem")
	check("BattleSystem 存在", battle != null)
	if battle == null:
		_finish()
		return

	_test_joystick_move_and_stop()
	_test_boundary_clamp()
	_test_auto_fire_nearest()
	_test_projectile_hits_and_kills()
	_test_auto_battle_moving()
	_test_sweep_compat()
	_finish()


func _finish() -> void:
	print("=== FAILURES: %d ===" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _new_field(enemies: Array, auto_battle: bool = false) -> Node2D:
	if field != null:
		field.queue_free()
	field = BattleFieldScript.new()
	add_child(field)
	field.call("setup", "", {"enemies": enemies, "auto_battle": auto_battle})
	return field


func _dummy(id: String, hp: float) -> Dictionary:
	return {"id": id, "name": id, "max_hp": hp, "hp": hp}


## 把場上第 index 隻敵人的座標搬到指定位置（Dictionary 是參考型別）。
func _place(f: Node2D, index: int, pos: Vector2) -> void:
	var es: Array = f.get("enemies")
	es[index]["pos"] = pos


# ---------------------------------------------------------------------------

func _test_joystick_move_and_stop() -> void:
	var f := _new_field([])
	var start: Vector2 = f.get("player_pos")
	f.call("set_joystick", Vector2(200.0, 0.0))
	check("拖曳中視為移動", bool(f.call("is_moving")))
	check("搖桿向量長度夾到 1", is_equal_approx((f.call("get_joystick") as Vector2).length(), 1.0),
		str(f.call("get_joystick")))
	var speed := float(f.get("move_speed"))
	f.call("tick", 0.25)
	var moved: Vector2 = f.get("player_pos") - start
	check("往右移動距離正確", absf(moved.x - speed * 0.25) < 1.0, str(moved))
	check("沒有垂直位移", absf(moved.y) < 0.01, str(moved.y))

	f.call("release_joystick")
	check("放開即停止", not bool(f.call("is_moving")))
	var before: Vector2 = f.get("player_pos")
	f.call("tick", 0.5)
	check("放開後不再位移", (f.get("player_pos") as Vector2).distance_to(before) < 0.01)


func _test_boundary_clamp() -> void:
	var f := _new_field([])
	var arena: Rect2 = f.get("arena")
	f.call("set_joystick", Vector2(-200.0, 0.0))
	f.call("tick", 30.0)
	var pos: Vector2 = f.get("player_pos")
	var radius := float(f.get("player_radius"))
	check("往左撞牆被夾住", absf(pos.x - (arena.position.x + radius)) < 0.5, str(pos))
	f.call("set_joystick", Vector2(0.0, 200.0))
	f.call("tick", 30.0)
	pos = f.get("player_pos")
	check("往下撞牆被夾住", absf(pos.y - (arena.end.y - radius)) < 0.5, str(pos))


func _test_auto_fire_nearest() -> void:
	var f := _new_field([_dummy("far", 100.0), _dummy("near", 100.0)])
	var center: Vector2 = f.get("player_pos")
	_place(f, 0, center + Vector2(500.0, 0.0))
	_place(f, 1, center + Vector2(180.0, 0.0))

	var nearest: Dictionary = f.call("get_nearest_enemy")
	check("鎖定最近的敵人", str(nearest.get("id", "")) == "near", str(nearest.get("id", "")))

	f.call("release_joystick")
	var shot: Dictionary = f.call("fire_at_nearest")
	check("站定會發射", bool(shot.get("ok", false)), str(shot))
	check("投射物朝最近敵人飛", (shot.get("direction", Vector2.ZERO) as Vector2).x > 0.9,
		str(shot.get("direction")))
	check("場上有一顆投射物", (f.get("projectiles") as Array).size() == 1)
	var second: Dictionary = f.call("fire_at_nearest")
	check("冷卻中不連射", not bool(second.get("ok", false)))


func _test_projectile_hits_and_kills() -> void:
	var f := _new_field([_dummy("target", 5.0)])
	var center: Vector2 = f.get("player_pos")
	_place(f, 0, center + Vector2(200.0, 0.0))
	var killed: Array = []
	f.connect("enemy_killed", func(id: String) -> void: killed.append(id))
	f.call("release_joystick")
	f.call("fire_at", "target")

	var hit := false
	for _i in range(60):
		f.call("tick", 0.02)
		var es: Array = f.get("enemies")
		if float(es[0].get("hp", 5.0)) < 5.0:
			hit = true
			break
	check("投射物命中扣血", hit, str((f.get("enemies") as Array)[0].get("hp")))
	check("敵人血量歸零", float((f.get("enemies") as Array)[0].get("hp", 1.0)) <= 0.0)
	check("擊殺訊號觸發", killed.size() == 1 and str(killed[0]) == "target", str(killed))
	check("擊殺後場地清空", bool(f.call("is_cleared")))
	check("存活數為 0", int(f.call("get_alive_count")) == 0)


func _test_auto_battle_moving() -> void:
	var f := _new_field([_dummy("e1", 100000.0)])
	var center: Vector2 = f.get("player_pos")
	_place(f, 0, center + Vector2(300.0, 0.0))
	f.call("set_joystick", Vector2(200.0, 0.0))
	f.call("set_auto_battle", false)
	f.call("tick", 1.0)
	check("移動中不自動射（手動模式）", (f.get("projectiles") as Array).is_empty(),
		str((f.get("projectiles") as Array).size()))
	f.call("set_auto_battle", true)
	check("自動戰鬥模式已開", bool(f.call("is_auto_battle")))
	f.call("tick", 0.6)
	check("自動戰鬥移動中也會射", (f.get("projectiles") as Array).size() > 0,
		str((f.get("projectiles") as Array).size()))


func _test_sweep_compat() -> void:
	var f := _new_field([])
	f.set("stage_id", "stage_01")
	f.call("set_sweep_mode", true)
	check("掃蕩模式開啟", bool(f.call("is_sweep_mode")))
	var result: Dictionary = f.call("simulate_sweep", 5)
	check("掃蕩回傳有 runs", result.has("runs"), str(result.keys()))
	check("掃蕩回傳有 wins", result.has("wins"))
	check("掃蕩模式不產生投射物", (f.get("projectiles") as Array).is_empty())
