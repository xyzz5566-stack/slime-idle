extends RefCounted

## 手動出戰結算：首勝加成、中途陣亡保底掉落、升級連續三選一視窗。

var page = null


func setup(host) -> void:
	page = host


## 目前選取（主線）關卡的 id；深淵等非清單關卡不顯示「下一關」。
func selected_stage_id() -> String:
	var host = page
	if host._stage == null:
		return ""
	var data: Dictionary = host._stage.call("get_stage_by_index", host._selected_index) as Dictionary
	return str(data.get("id", ""))


func slime_level() -> int:
	var slime = page.get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return 1
	return int(slime.get("level"))


func manual_battle(stage_id: String) -> void:
	var host = page
	if host._busy:
		return
	# 以關卡 id 檢查（深淵泡泡不改變目前選取的主線關卡）。
	var gate: Dictionary = host._gate_for_stage(stage_id)
	if not bool(gate.get("ok", false)):
		host._dismiss_result_modal_and_warn(str(gate.get("reason", "無法挑戰")))
		return

	var shell: Node = host.get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null or not shell.has_method("show_manual_battle"):
		host.toast("無法進入手動戰鬥")
		host._refresh()
		return

	host._busy = true
	# 免體力關卡（stamina_cost <= 0，如深淵測試關）不檢查也不扣除體力。
	var free_stage: bool = host.stage_ignores_stamina(stage_id)
	var paid: bool = true
	if not free_stage:
		paid = bool(host._battle.call("consume_battle_energy"))
	host._busy = false
	if not paid:
		host._dismiss_result_modal_and_warn("戰鬥體力不足")
		return

	host._stage.call("mark_manual_fight")

	var level_before := slime_level()
	var stage_name: String = host._stage_name({"stage_id": stage_id})
	var view_ref: Array = [null]
	var view_ctrl: Variant = shell.call("show_manual_battle", stage_name, stage_id,
		func(cleared: bool) -> void:
			# 手動出戰不經過 fight_stage()，也就不會 emit battle_finished；
			# 連敗線索要在這裡補記，否則玩家只打手動永遠拿不到第 5 敗紙條。
			var cooking: Node = host.get_node_or_null("/root/CookingSystem")
			if cooking != null and cooking.has_method("record_battle_outcome"):
				cooking.call("record_battle_outcome", cleared)
			if slime_level() > level_before:
				show_run_level_up(shell, slime_level() - level_before)
			if cleared:
				var bonus_mult := 1.0
				if bool(host._stage.call("consume_daily_bonus")):
					bonus_mult = float(host._stage.get("daily_bonus_multiplier"))
				var loot_mult := 1.0
				var stats: Variant = host._battle.call("get_combat_stats")
				if stats is Dictionary:
					loot_mult = float((stats as Dictionary).get("loot_multiplier", 1.0))
				var cleared_info: Dictionary = host._stage.call(
					"complete_stage", stage_id, 1.0, bonus_mult, loot_mult) as Dictionary
				if not bool(cleared_info.get("ok", false)):
					host.toast(str(cleared_info.get("reason", "結算失敗")))
					host._refresh()
					return
				host._sweep_fallback = {}
				var drops: Dictionary = cleared_info.get("drops", {}) as Dictionary
				var prefix := "首次通關！" if bool(cleared_info.get("first_clear", false)) else "勝利！"
				var win_lines: Array = [
					"全 7 小關制霸 · 獲得：%s" % host._drops_summary(drops),
				]
				if bonus_mult > 1.0:
					win_lines.append("★ 每日首勝加成")
				var next_index: int = int(host._stage.call(
					"get_adjacent_main_stage_index", host._selected_index, 1)) if host._stage != null else -1
				var has_next: bool = bool(cleared_info.get("first_clear", false)) \
					and stage_id == selected_stage_id() \
					and host._stage != null and next_index >= 0 \
					and bool(host._stage.call("is_stage_unlocked", next_index))
				var next_label := ""
				var next_action := Callable()
				if has_next:
					next_label = "前往第 %02d 關" % (next_index + 1)
					next_action = func() -> void:
						host._selected_index = next_index
						host._refresh()
				host.battle_result("%s %s" % [stage_name, prefix], win_lines, "win",
					next_label, next_action)
			else:
				var w_cleared := 0
				var w_max := 7
				if view_ref[0] != null and is_instance_valid(view_ref[0]):
					var v: Node = view_ref[0]
					if v.has_method("get_waves_cleared"):
						w_cleared = int(v.call("get_waves_cleared"))
					if v.has_method("get_max_waves"):
						w_max = int(v.call("get_max_waves"))
				if w_cleared > 0:
					var partial := grant_partial_wave_loot(stage_id, w_cleared, w_max)
					var lines: Array = [
						"進度：通過 %d / %d 小關（未擊破第 %d 關首領）" % [w_cleared, w_max, w_max],
					]
					if not partial.is_empty():
						lines.append("保底掉落：%s" % host._drops_summary(partial))
					else:
						lines.append("本關無常規保底掉落")
					host.battle_result("%s 中途結束" % stage_name, lines, "lose",
						"去料理", func() -> void: host.goto("cook"))
				else:
					host.toast("挑戰失敗（尚未通過第 1 小關）")
			host._refresh()
	)
	if view_ctrl is Node:
		view_ref[0] = view_ctrl


func grant_partial_wave_loot(stage_id: String, waves_cleared: int, max_waves: int) -> Dictionary:
	var host = page
	var granted: Dictionary = {}
	if host._stage == null or waves_cleared <= 0 or max_waves <= 0:
		return granted
	var stage_data: Dictionary = host._stage.call("get_stage_by_id", stage_id) as Dictionary
	if stage_data.is_empty():
		return granted
	var ratio := clampf(float(waves_cleared) / float(max_waves), 0.1, 0.9)
	var gm_node: Node = host.get_node_or_null("/root/GameManager")
	if gm_node == null or not gm_node.has_method("add_resource"):
		return granted
	var table: Variant = stage_data.get("drop_table", [])
	if table is Array:
		for raw: Variant in (table as Array):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw
			var id := str(entry.get("id", ""))
			if id.is_empty():
				continue
			var min_amt := int(entry.get("min", entry.get("amount", 1)))
			var max_amt := int(entry.get("max", min_amt))
			var base_amt := maxi(1, int(round(float(min_amt + max_amt) * 0.5 * ratio)))
			gm_node.call("add_resource", id, base_amt)
			granted[id] = int(granted.get(id, 0)) + base_amt
	return granted


func show_run_level_up(shell: Node, gained: int) -> void:
	var pool: RefCounted = load("res://scripts/RunSkillPool.gd").new()
	var field := _active_field()
	var levels_left := gained
	var open_next := func() -> void: pass
	open_next = func() -> void:
		if levels_left <= 0:
			return
		levels_left -= 1
		var choices: Array = pool.call("draft")
		var modal: Control = load("res://scripts/ui/modals/RunLevelUpModal.gd").new()
		modal.call("setup", choices, "升級！選一張技能")
		modal.connect("skill_chosen", func(id: String) -> void:
			pool.call("pick", id)
			if field != null and field.has_method("apply_run_skills"):
				field.call("apply_run_skills", pool.call("get_modifiers"))
			open_next.call()
		)
		modal.connect("skipped", func() -> void:
			open_next.call()
		)
		if shell != null and shell.has_method("show_modal"):
			shell.call("show_modal", modal)
	open_next.call()


func _active_field() -> Node:
	var shell: Node = page.get_tree().get_first_node_in_group(UIBridge.GROUP)
	if shell == null:
		return null
	for child: Node in shell.get_children():
		var found: Node = _find_field(child)
		if found != null:
			return found
	return null


func _find_field(node: Node) -> Node:
	if node.get_script() != null and str(node.get_script().resource_path).ends_with("BattleField.gd"):
		return node
	for c: Node in node.get_children():
		var found: Node = _find_field(c)
		if found != null:
			return found
	return null


func show_result(result: Dictionary) -> void:
	var host = page
	if not bool(result.get("ok", false)):
		host.toast(str(result.get("reason", "戰鬥失敗")))
		return

	var battle: Dictionary = result.get("battle", {})
	var won := bool(battle.get("victory", false))
	var elapsed := float(battle.get("duration", 0.0))
	var hp_left := float(battle.get("player_hp", 0.0))
	var max_hp := float(battle.get("player_max_hp", 0.0))

	if not won:
		var reason := str(battle.get("reason", "timeout"))
		var why := "時間耗盡" if reason == "timeout" else "史萊姆倒下了"
		var lines: Array = [
			"失敗原因：%s" % why,
			"剩餘生命：%d / %d" % [int(hp_left), int(max_hp)],
		]
		if reason == "timeout":
			lines.append("建議：先烹煮食物提升攻擊力再回來。")
		else:
			lines.append("建議：先提升生命或攻擊，再挑戰。")
		host.battle_result(
			"%s 挑戰失敗" % host._stage_name(result), lines, "lose",
			"去料理", func() -> void: host.goto("cook")
		)
		return

	var drops: Dictionary = result.get("drops", {})
	host._sweep_fallback = {}
	var prefix := "首次通關！" if bool(result.get("first_clear", false)) else "勝利！"
	var win_lines: Array = [
		"耗時：%.1f 秒" % elapsed,
		"剩餘生命：%d / %d" % [int(hp_left), int(max_hp)],
		"獲得：%s" % host._drops_summary(drops),
	]
	var next_index: int = int(host._stage.call(
		"get_adjacent_main_stage_index", host._selected_index, 1)) if host._stage != null else -1
	var has_next: bool = bool(result.get("first_clear", false)) \
		and str(result.get("stage_id", "")) == selected_stage_id() \
		and host._stage != null and next_index >= 0 \
		and bool(host._stage.call("is_stage_unlocked", next_index))

	var next_label := ""
	var next_action := Callable()
	if has_next:
		next_label = "前往第 %02d 關" % (next_index + 1)
		next_action = func() -> void:
			host._selected_index = next_index
			host._refresh()

	host.battle_result("%s %s" % [host._stage_name(result), prefix], win_lines, "win",
		next_label, next_action)
