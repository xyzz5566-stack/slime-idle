class_name MiningPanel
extends AutoPanel

## ============================================================================
## MiningPanel.gd — 挖礦掛機面板（純 GDScript，1080×1920 直屏）
##
## 版面：自動採礦卡 → 升級礦工 → 鍛造強化
## 礦石稀有度那張表已收進標題旁「?」彈窗（MiningHelpModal），
## 掛機頁只留會影響產出的卡片。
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

	# 2) 升級礦工
	_miner_card = build_upgrade_card("升級礦工", "升級", UIStyle.MINT)
	container.add_child(_miner_card["card"])
	(_miner_card["button"] as Button).pressed.connect(_on_upgrade_miner)

	# 3) 鍛造強化
	_forge_card = build_upgrade_card("鍛造強化", "強化", UIStyle.GOLD)
	container.add_child(_forge_card["card"])
	(_forge_card["button"] as Button).pressed.connect(_on_upgrade_forge)


func _refresh_all() -> void:
	if _mining == null:
		return
	_refresh_auto()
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
