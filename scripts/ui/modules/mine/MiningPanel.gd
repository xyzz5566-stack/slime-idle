class_name MiningPanel
extends AutoPanel

## ============================================================================
## MiningPanel.gd — 挖礦掛機面板（純 GDScript，1080×1920 直屏）
##
## 版面：自動採礦卡 → 礦脈階級（10 階）→ 升級礦工 → 鍛造強化
## 所有數值來自 res://data/mining.json；本檔只負責「顯示 + 呼叫系統」。
##
## 與其他三個掛機面板（Fishing / Cooking / Homestead）共用 AutoPanel 骨架，
## 因此四個面板的資源列、卡片間距、按鈕樣式、導覽列完全一致。
## ============================================================================

var _mining: Node = null

var _auto_card: Dictionary = {}
var _miner_card: Dictionary = {}
var _forge_card: Dictionary = {}
var _tier_buttons: Dictionary = {}
var _tier_grid: GridContainer = null


func _panel_title() -> String:
	return "挖礦"


func _systems() -> Array[String]:
	return ["/root/MiningSystem"]


func _panel_resource_keys() -> Array[String]:
	return ["ore"]


func _ready() -> void:
	_mining = get_node_or_null("/root/MiningSystem")
	set_meta("current_page", "mine")
	super._ready()


func _build_cards(container: VBoxContainer) -> void:
	# 1) 自動採礦
	_auto_card = build_auto_card("自動採礦", "")
	container.add_child(_auto_card["card"])
	(_auto_card["button"] as Button).pressed.connect(_on_collect_auto)

	# 2) 礦脈階級
	var tier_card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var tier_box := VBoxContainer.new()
	tier_box.add_theme_constant_override("separation", 10)
	tier_card.add_child(tier_box)
	tier_box.add_child(UIStyle.label("礦石稀有度", 32, UIStyle.TEXT_LIGHT))
	tier_box.add_child(UIStyle.label("挖越深，稀有礦種出現率越高（越高階換算越多礦石）", 24, UIStyle.TEXT_MUTED))

	_tier_grid = GridContainer.new()
	_tier_grid.columns = 2
	_tier_grid.add_theme_constant_override("h_separation", 10)
	_tier_grid.add_theme_constant_override("v_separation", 10)
	tier_box.add_child(_tier_grid)

	if _mining != null:
		var md := get_node_or_null("/root/MineData")
		if md != null:
			for t: Dictionary in (md.get("tiers") as Array):
				var tier_id := str(t.get("id", ""))
				var btn := UIStyle.button("%s　+%d 礦石" % [str(t.get("name", tier_id)), int(t.get("ore", 1))], UIStyle.LOCKED, UIStyle.TEXT_MUTED, 24)
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				btn.disabled = true
				btn.add_theme_color_override("font_color", Color(str(t.get("color", "#ffffff"))))
				btn.set_meta("tier_name", str(t.get("name", tier_id)))
				btn.set_meta("tier_depth", int(t.get("start", 0)))
				_tier_grid.add_child(btn)
				_tier_buttons[tier_id] = btn

	container.add_child(tier_card)

	# 3) 升級礦工
	_miner_card = build_upgrade_card("升級礦工", "升級", UIStyle.MINT)
	container.add_child(_miner_card["card"])
	(_miner_card["button"] as Button).pressed.connect(_on_upgrade_miner)

	# 4) 鍛造強化
	_forge_card = build_upgrade_card("鍛造強化", "強化", UIStyle.GOLD)
	container.add_child(_forge_card["card"])
	(_forge_card["button"] as Button).pressed.connect(_on_upgrade_forge)


func _refresh_all() -> void:
	if _mining == null:
		return
	_refresh_auto()
	_refresh_tiers()
	_refresh_miner()
	_refresh_forge()


func _refresh_auto() -> void:
	var rate: Dictionary = _mining.call("get_auto_rate_per_hour") as Dictionary
	var pending: Dictionary = _mining.call("get_auto_pending") as Dictionary
	var cap_hours := float(_mining.get("auto_cap_hours"))
	var level := int(_mining.get("miner_level"))
	var tier: Dictionary = _mining.call("current_tier") as Dictionary

	refresh_auto_card(
		_auto_card, rate, pending, cap_hours,
		"每小時約 %s 礦石　·　礦工 Lv.%d" % [
			UIStyle.fmt_num(int(rate.get("ore", 0))), level
		]
	)

	var note := _auto_card.get("note") as Label
	if note != null:
		note.text = "%s · %d m" % [str(tier.get("name", "—")), int(_mining.call("get_max_depth_reached"))]


func _refresh_tiers() -> void:
	if _mining == null:
		return
	var deepest := int(_mining.call("get_max_depth_reached"))
	var current_tier: Dictionary = _mining.call("current_tier") as Dictionary
	var current_id := str(current_tier.get("id", ""))
	var md := get_node_or_null("/root/MineData")

	for tier_id: Variant in _tier_buttons.keys():
		var btn: Button = _tier_buttons[tier_id]
		var min_depth := int(btn.get_meta("tier_depth", 0))
		var tier_name := str(btn.get_meta("tier_name", str(tier_id)))
		var ore := 1
		if md != null:
			ore = int((md.call("tier_by_id", str(tier_id)) as Dictionary).get("ore", 1))
		var unlocked := deepest >= min_depth
		var mark := "▶ " if str(tier_id) == current_id else ""
		btn.text = "%s%s　+%d 礦石（%d m）" % [mark, tier_name, ore, min_depth]
		# 純資訊展示：切換由挖到的深度自動決定，所以一律禁用但保留辨識色。
		UIStyle.apply_button_style(
			btn,
			UIStyle.BG_PANEL_HI if unlocked else UIStyle.LOCKED,
			UIStyle.TEXT_LIGHT if unlocked else UIStyle.TEXT_MUTED,
			true
		)


func _refresh_miner() -> void:
	var level := int(_mining.get("miner_level"))
	var max_level := int(_mining.get("miner_max_level"))
	var interval := float(_mining.call("get_miner_interval"))
	var mult := float(_mining.call("get_miner_yield_mult"))
	var check: Dictionary = _mining.call("can_upgrade_miner") as Dictionary
	refresh_upgrade_card(
		_miner_card, level, max_level,
		["每 %.0f 秒採一次　·　產量 ×%.2f" % [interval, mult]],
		check, "升級", UIStyle.MINT, "已達最高等級"
	)


func _refresh_forge() -> void:
	var level := int(_mining.get("forge_level"))
	var max_level := int(_mining.get("forge_max_level"))
	var bonus: Dictionary = _mining.call("get_forge_bonus") as Dictionary
	var check: Dictionary = _mining.call("can_upgrade_forge") as Dictionary
	refresh_upgrade_card(
		_forge_card, level, max_level,
		[
			"攻擊 +%d　·　爆擊傷害 +%.0f%%" % [
				int(bonus.get("attack", 0)), float(bonus.get("crit_dmg", 0.0)) * 100.0
			],
			"（直接計入戰鬥屬性，永久有效）",
		],
		check, "強化", UIStyle.GOLD, "已達最高階級"
	)


func _on_collect_auto() -> void:
	if _mining == null:
		return
	var result: Dictionary = _mining.call("collect_auto") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "領取 " + gains_text(result.get("gained", {})))
	else:
		UIBridge.toast(self, str(result.get("reason", "沒有可領取的產出")))
	refresh()


func _on_upgrade_miner() -> void:
	if _mining == null:
		return
	var result: Dictionary = _mining.call("upgrade_miner") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "礦工升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法升級")))
	refresh()


func _on_upgrade_forge() -> void:
	if _mining == null:
		return
	var result: Dictionary = _mining.call("upgrade_forge") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "鍛造提升到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法強化")))
	refresh()
