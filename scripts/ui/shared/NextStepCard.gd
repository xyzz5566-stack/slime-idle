extends PanelContainer

## ============================================================================
## NextStepCard.gd — 主頁「下一步推薦」
##
## 為什麼要有這張卡：這遊戲有六個系統，新手（甚至回鍋玩家）常常盯著畫面
## 不知道現在該做什麼。這裡只挑「一件最該做的事」，不要列清單。
##
## 優先順序（owner 2026-12-04 定案）：
##   1 有未領取的離線收益 → 直接領
##   2 廚房有已完成的料理 → 跳廚房
##   3 戰鬥體力足夠且已解鎖掃蕩 → 跳戰鬥
##   4 廚房有空欄位且材料夠任一配方 → 跳廚房
##   5 礦坑能量 >= 50 → 跳礦坑
##   6 都沒有 → 檢視關卡
##
## 判斷全部集中在 evaluate()，UI 只負責畫。
## ============================================================================

signal action_pressed(kind: String)

## 礦坑「能量充足」的門檻（owner 指定 50）。
const MINE_ENERGY_ENOUGH: float = 50.0

var _title: Label = null
var _detail: Label = null
var _btn: Button = null
var _state: Dictionary = {}


func _ready() -> void:
	add_theme_stylebox_override("panel", UIStyle.panel(UIStyle.BG_PANEL_HI, 20))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 16)
	add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	pad.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var tag := UIStyle.label("下一步推薦", 22, UIStyle.TEXT_MUTED)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(tag)

	_title = UIStyle.title("", 30, UIStyle.GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)

	_detail = UIStyle.label("", 22, UIStyle.TEXT_MUTED)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_detail)

	_btn = UIStyle.button("前往", UIStyle.MINT, UIStyle.TEXT_DARK, 28)
	_btn.custom_minimum_size = Vector2(0, 76)
	_btn.pressed.connect(_on_pressed)
	box.add_child(_btn)


## 依序檢查六條規則，回傳第一個命中的。
func evaluate() -> Dictionary:
	var gm := get_node_or_null("/root/GameManager")

	# 1. 離線收益
	if gm != null and gm.has_method("has_pending_offline_report") \
		and bool(gm.call("has_pending_offline_report")):
		return {
			"kind": "offline",
			"title": "領取離線收益",
			"detail": "掛機期間的產出還沒領，先收下來再繼續。",
			"button": "領取",
			"color": "gold",
		}

	# 2. 廚房有已完成料理
	var cook := get_node_or_null("/root/CookingSystem")
	if cook != null:
		var ready := int(cook.call("count_ready_slots")) if cook.has_method("count_ready_slots") else 0
		if ready > 0:
			return {
				"kind": "cook_collect",
				"title": "廚房可收成",
				"detail": "有 %d 道料理煮好了，收進食物欄再餵史萊姆。" % ready,
				"button": "前往廚房",
				"color": "mint",
			}

	# 3. 戰鬥體力足夠且已解鎖掃蕩
	var battle := get_node_or_null("/root/BattleSystem")
	var stage := get_node_or_null("/root/StageSystem")
	if battle != null and stage != null:
		var has_energy := bool(battle.call("has_battle_energy"))
		if has_energy and _grind_unlocked(stage):
			return {
				"kind": "battle",
				"title": "前往戰鬥掃蕩",
				"detail": "體力 %d / %d，可以掃蕩刷素材與經驗。" % [
					int(battle.call("get_battle_energy")),
					int(battle.call("get_battle_energy_max")),
				],
				"button": "前往冒險",
				"color": "mint",
			}

	# 4. 廚房有空欄位且有材料
	if cook != null and bool(cook.call("has_cookable_free_slot")):
		return {
			"kind": "cook_start",
			"title": "前往烹飪變強",
			"detail": "材料夠了，開一鍋放著，之後餵史萊姆提升屬性。",
			"button": "前往廚房",
			"color": "mint",
		}

	# 5. 礦坑能量充足
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null and float(mining.call("get_energy")) >= MINE_ENERGY_ENOUGH:
		return {
			"kind": "mine",
			"title": "礦坑能量充足",
			"detail": "鎬子體力 %d，挖礦可換鍛造材料與礦石收入。" % int(mining.call("get_energy")),
			"button": "前往礦坑",
			"color": "gold",
		}

	# 6. 都沒有
	return {
		"kind": "stage",
		"title": "檢視關卡挑戰",
		"detail": "目前沒有立即要做的事，去推進度解鎖新內容。",
		"button": "查看關卡",
		"color": "panel",
	}


## 掃蕩解鎖：任一關卡曾首通即可（與 StageSystem.can_grind 同一條規則）。
func _grind_unlocked(stage: Node) -> bool:
	if not stage.has_method("get_stage_count") or not stage.has_method("get_stage_by_index"):
		return false
	var count := int(stage.call("get_stage_count"))
	# 只需要檢查目前已解鎖範圍；用「當前進度」當上界就夠。
	for i in range(count):
		var s: Dictionary = stage.call("get_stage_by_index", i) as Dictionary
		if s.is_empty():
			continue
		var gate: Dictionary = stage.call("can_grind", str(s.get("id", ""))) as Dictionary
		if bool(gate.get("ok", false)):
			return true
		# 還沒解鎖的關卡後面一定也不行，早退避免每次刷新掃全表。
		if not bool(stage.call("is_stage_unlocked", i)):
			return false
	return false


func refresh() -> void:
	_state = evaluate()
	_title.text = str(_state.get("title", ""))
	_detail.text = str(_state.get("detail", ""))
	_btn.text = str(_state.get("button", "前往"))

	var color := UIStyle.MINT
	match str(_state.get("color", "mint")):
		"gold":
			color = UIStyle.GOLD
		"panel":
			color = UIStyle.BG_PANEL
		_:
			color = UIStyle.MINT
	UIStyle.apply_button_style(
		_btn, color,
		UIStyle.TEXT_LIGHT if str(_state.get("color", "")) == "panel" else UIStyle.TEXT_DARK)


func _on_pressed() -> void:
	action_pressed.emit(str(_state.get("kind", "")))
