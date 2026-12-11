extends RefCounted

## 掃蕩相關：可用次數、戰敗退回橫幅、建議戰力與掃蕩執行。

const SWEEP_RUNS: int = 5

var page = null


func setup(host) -> void:
	page = host


func fight_energy_cost() -> int:
	if page._battle == null:
		return 1
	return maxi(1, int(page._battle.get("battle_fight_cost")))


func has_stamina() -> bool:
	if page._battle == null:
		return false
	if page._battle.has_method("has_battle_energy"):
		return bool(page._battle.call("has_battle_energy"))
	var cur := int(page._battle.call("get_battle_energy"))
	return cur >= fight_energy_cost()


func runs_available() -> int:
	var cost := fight_energy_cost()
	var cur := 0
	if page._battle != null:
		cur = int(page._battle.call("get_battle_energy"))
	if cost <= 0:
		return SWEEP_RUNS
	return clampi(cur / cost, 1, SWEEP_RUNS)


func build_fallback_banner(fallback: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.GOLD, 12))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	var failed_index := int(fallback.get("failed_index", 0))
	var back_index := int(fallback.get("back_index", 0))
	var power := int(fallback.get("power", 0))
	var main_text := "第 %d 關掃蕩未通過，已自動退回第 %d 關" % [failed_index + 1, back_index + 1]
	if power > 0:
		main_text += "（建議戰力：%d）" % power

	var main := UIStyle.label(main_text, 22, UIStyle.TEXT_DARK)
	main.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(main)

	var hint := UIStyle.label("可前往烹飪或強化提升戰力", 20, UIStyle.TEXT_DARK)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.custom_minimum_size = Vector2(150, 0)
	row.add_child(hint)
	return panel


func recommended_power(stage_id: String) -> int:
	var host = page
	if host._battle == null or host._stage == null:
		return 0
	var stage_data: Dictionary = host._stage.call("get_stage_by_id", stage_id) as Dictionary
	if stage_data.is_empty():
		return 0
	var clear_seconds := maxf(1.0, float(stage_data.get("clear_seconds", 60)))
	var preview: Dictionary = host._battle.call("preview_battle", stage_id) as Dictionary
	var total_hp := float(preview.get("total_enemy_hp", 0.0))
	if total_hp <= 0.0:
		return 0
	var required_dps := total_hp / clear_seconds
	var player_hp := float(preview.get("player_max_hp", 0.0))
	return int(ceil(required_dps * 1.15 + player_hp / 10.0))


func apply_fallback(stage_id: String, runs: int, wins: int) -> void:
	var host = page
	var failed_index := int(host._stage.call("get_stage_index", stage_id))
	if failed_index < 0:
		failed_index = host._selected_index
	var back_index := maxi(0, failed_index - 1)
	host._sweep_fallback = {
		"failed_index": failed_index,
		"back_index": back_index,
		"power": recommended_power(stage_id),
		"runs": runs,
		"wins": wins,
	}
	host._selected_index = back_index


func run_grind(stage_id: String) -> void:
	var host = page
	if host._busy:
		return
	if not has_stamina():
		host._dismiss_result_modal_and_warn("戰鬥體力不足")
		return
	host._busy = true

	var summary: Dictionary = host._battle.call("grind_stage", stage_id, host._sweep_runs) as Dictionary
	host._busy = false

	if int(summary.get("runs", 0)) == 0:
		var stopped := str(summary.get("stopped_reason", ""))
		host._dismiss_result_modal_and_warn(stopped if stopped != "" else "戰鬥體力不足")
		return

	if not bool(summary.get("ok", true)):
		var reason := str(summary.get("reason", "掃蕩失敗"))
		if reason.contains("體力"):
			var shell := host.get_tree().get_first_node_in_group(UIBridge.GROUP)
			if shell != null and shell.has_method("show_battle_result"):
				var modal_lines: Array = [
					"目前體力 %d / %d，打一場需要 1 點。" % [
						int(host._battle.call("get_battle_energy")) if host._battle != null else 0,
						int(host._battle.call("get_battle_energy_max")) if host._battle != null else 0,
					],
					"等它回復，或先去別的地方賺資源提升戰力。",
				]
				var modal: Control = load("res://scripts/ui/modals/BattleResultModal.gd").new()
				modal.call("setup", "戰鬥體力不足", modal_lines, "lose",
					"前往廚房烹飪", func() -> void: host.goto("cook"))
				modal.call("add_action", "前往礦坑挖礦", func() -> void: host.goto("mine"))
				shell.call("show_modal", modal)
			else:
				host.toast("戰鬥體力不足")
			host._refresh()
			return
		host.toast(reason)
		host._refresh()
		return

	var runs := int(summary.get("runs", 0))
	var wins := int(summary.get("wins", 0))
	var drops: Dictionary = summary.get("total_drops", {})

	if bool(summary.get("lost", false)):
		apply_fallback(stage_id, runs, wins)
		host.toast("掃蕩第 %d 場戰敗，已退回第 %d 關（勝 %d 場）" % [
			runs, host._selected_index + 1, wins])
		host._refresh()
		return

	var lines: Array[String] = [
		"勝利 %d 場 · 獲得：%s" % [wins, host._drops_summary(drops)],
	]
	var boss_runs := int(summary.get("boss_runs", 0))
	if boss_runs > 0:
		lines.append("★ 包含 Boss 關卡加成（%d 場）" % boss_runs)
	var potions := int(summary.get("potions", 0))
	if potions > 0:
		lines.append("體力藥水 ×%d（回復 %d 體力）" % [potions, int(summary.get("potion_energy", 0))])
		if host.shell_for_float() != null:
			FloatingText.spawn_center_top(host.shell_for_float(),
				"體力藥水 ×%d +%d 體力" % [potions, int(summary.get("potion_energy", 0))], UIStyle.GOLD)
	host.battle_result(
		"掃蕩完成！連續碾壓 %d 場" % runs, lines, "win",
		"繼續掃蕩", Callable(host, "_on_grind_pressed").bind(stage_id)
	)
	host._refresh()
