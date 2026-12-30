class_name FishingPanel
extends AutoPanel

const FishingUpgradeCardsScript = preload("res://scripts/ui/modules/fish/FishingUpgradeCards.gd")

## ============================================================================
## FishingPanel.gd — 漁港掛機面板（純 GDScript，1080×1920）
##
## 版面：資源列 → 魚簍自動捕魚卡 → 魚簍升級卡 → 總漁獲 → 導覽列
## 數值全來自 res://data/fishing.json 的 auto / fish 區塊。
## 手動射魚仍走原本的 fish/page.gd；這張面板是「掛機」那條線。
## ============================================================================

var _fishing: Node = null

var _auto_card: Dictionary = {}
var _net_card: Dictionary = {}
var _species_label: Label = null
var _king_label: Label = null
var _mercy_bar: ProgressBar = null
var _mercy_label: Label = null
var _scale_label: Label = null
var _scale_buttons: Dictionary = {}
## TASK 02-E：魚叉／漁網升級列＋永久道具（與捕魚頁共用同一元件）。
var _upgrade_cards: Control = null


func _panel_title() -> String:
	return "漁港"


func _systems() -> Array[String]:
	return ["/root/FishingSystem"]


func _panel_resource_keys() -> Array[String]:
	return ["fish"]


func _ready() -> void:
	_fishing = get_node_or_null("/root/FishingSystem")
	set_meta("current_page", "fish")
	super._ready()


func _build_cards(container: VBoxContainer) -> void:
	_auto_card = build_auto_card("魚網自動捕魚", "")
	container.add_child(_auto_card["card"])
	(_auto_card["button"] as Button).pressed.connect(_on_collect_auto)

	_net_card = build_upgrade_card("升級魚簍", "升級", UIStyle.MINT)
	container.add_child(_net_card["card"])
	(_net_card["button"] as Button).pressed.connect(_on_upgrade_net)

	# TASK 02-E：手動魚叉／漁網升級與永久道具從捕魚頁搬到這裡，沿用同一份元件。
	_upgrade_cards = FishingUpgradeCardsScript.new()
	container.add_child(_upgrade_cards)
	_upgrade_cards.call("setup", self, _fishing)

	var species_card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var species_box := VBoxContainer.new()
	species_box.add_theme_constant_override("separation", 8)
	species_card.add_child(species_box)
	species_box.add_child(UIStyle.label("歷史累計", 32, UIStyle.TEXT_LIGHT))
	_species_label = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	_species_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	species_box.add_child(_species_label)
	_king_label = UIStyle.label("", 26, UIStyle.TEXT_MUTED)
	_king_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	species_box.add_child(_king_label)
	# 魚王的憐憫改為純背景累積，不再顯示進度條與文字。
	container.add_child(species_card)

	# 魚王鱗片兌換：只收 fish_king_scale，僅限定外觀（一次性）與高階素材。
	var scale_card := UIStyle.card_container(UIStyle.BG_PANEL, 22)
	var scale_box := VBoxContainer.new()
	scale_box.add_theme_constant_override("separation", 8)
	scale_card.add_child(scale_box)
	scale_box.add_child(UIStyle.label("魚王鱗片兌換", 32, UIStyle.TEXT_LIGHT))
	_scale_label = UIStyle.label("", 24, UIStyle.TEXT_MUTED)
	_scale_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scale_box.add_child(_scale_label)
	if _fishing != null and _fishing.has_method("get_king_exchange_list"):
		var entries: Array = _fishing.call("get_king_exchange_list") as Array
		for e: Variant in entries:
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = e as Dictionary
			if str(row.get("key", "")) == "heart_coins":
				continue
			var btn := UIStyle.button(str(row.get("name", "")), UIStyle.MINT, UIStyle.TEXT_DARK, 26)
			btn.pressed.connect(_on_exchange_scale.bind(str(row.get("id", ""))))
			scale_box.add_child(btn)
			_scale_buttons[str(row.get("id", ""))] = btn
	container.add_child(scale_card)


func _refresh_all() -> void:
	if _fishing == null:
		return
	_refresh_auto()
	_refresh_net()
	_refresh_species()
	_refresh_king()
	_refresh_scale()
	if _upgrade_cards != null and is_instance_valid(_upgrade_cards):
		_upgrade_cards.call("refresh")


## 魚王鱗片：顯示持有量與各兌換項目可用狀態。
func _refresh_scale() -> void:
	if _scale_label == null or _fishing == null:
		return
	var owned := int(_fishing.call("get_king_scale_count"))
	_scale_label.text = "持有魚王鱗片 %d　·　僅可兌換限定外觀與高階素材" % owned
	var entries: Array = _fishing.call("get_king_exchange_list") as Array
	for e: Variant in entries:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = e as Dictionary
		var btn: Button = _scale_buttons.get(str(row.get("id", "")), null) as Button
		if btn == null:
			continue
		var cost := int(row.get("cost", 1))
		if bool(row.get("owned", false)):
			btn.text = "%s（已兌換）" % str(row.get("name", ""))
			btn.disabled = true
		else:
			btn.text = "%s　·　%d 鱗片" % [str(row.get("name", "")), cost]
			btn.disabled = not bool(row.get("affordable", false))


func _on_exchange_scale(id: String) -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("exchange_king", id) as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "兌換成功：" + str(result.get("gained", "")))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法兌換")))
	refresh()


## 魚王：潮汐狀態、今日剩餘額度、徽章。
func _refresh_king() -> void:
	if _king_label == null:
		return
	var st: Dictionary = _fishing.call("get_king_status") as Dictionary
	var tide := "魚王潮進行中（剩 %d 分）" % int(ceil(float(st.get("tide_left", 0)) / 60.0)) \
		if bool(st.get("tide", false)) else "下次魚王潮 %d 分後（每日 07-09 / 11-13 / 17-19）" % int(ceil(float(st.get("tide_left", 0)) / 60.0))
	var cd := int(st.get("cooldown_left", 0))
	if cd > 0:
		tide += "　·　冷卻 %d 分" % int(ceil(float(cd) / 60.0))
	_king_label.text = "%s\n魚王額度 %d / %d%s" % [
		tide,
		int(st.get("daily_left", 0)), int(st.get("daily_cap", 0)),
		"　·　徽章已入手" if bool(st.get("badge", false)) else "",
	]
	_refresh_mercy(st)


## 魚王的憐憫：純背景累積，UI 不顯示任何進度（保留函式供呼叫端沿用）。
func _refresh_mercy(_st: Dictionary) -> void:
	pass


func _refresh_auto() -> void:
	var rate: Dictionary = _fishing.call("get_auto_rate_per_hour") as Dictionary
	var pending: Dictionary = _fishing.call("get_auto_pending") as Dictionary
	var cap_hours := float(_fishing.get("auto_cap_hours"))
	var level := int(_fishing.get("auto_net_level"))
	refresh_auto_card(
		_auto_card, rate, pending, cap_hours,
		"每小時約 %d 魚（魚簍 Lv.%d）" % [int(rate.get("fish", 0)), level]
	)
	var note := _auto_card.get("note") as Label
	if note != null:
		note.text = "Lv.%d" % level


func _refresh_net() -> void:
	var level := int(_fishing.get("auto_net_level"))
	var max_level := int(_fishing.get("auto_net_max_level"))
	var interval := float(_fishing.call("get_auto_net_interval"))
	var bonus := float(_fishing.get("auto_net_yield_bonus_per_level")) * float(maxi(0, level - 1))
	var check: Dictionary = _fishing.call("can_upgrade_auto_net") as Dictionary
	refresh_upgrade_card(
		_net_card, level, max_level,
		[
			"每 %.0f 秒補一網　·　產量 +%.0f%%" % [interval, bonus * 100.0],
		],
		check, "升級", UIStyle.MINT, "已達最高等級"
	)


func _refresh_species() -> void:
	if _species_label == null:
		return
	var progress: Dictionary = _fishing.call("get_species_progress") as Dictionary
	_species_label.text = "魚獲 %d 條　·　累計分數 %d\n圖鑑 %d / %d 種" % [
		int(_fishing.call("get_total_fish_caught")),
		int(_fishing.call("get_total_score")),
		int(progress.get("discovered", 0)), int(progress.get("total", 0))
	]


## species_discovered 等子系統訊號帶 3 個參數，這裡全部吞掉，只做刷新。
func _on_system_event(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	refresh()


func _on_collect_auto() -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("collect_auto") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "領取 " + gains_text(result.get("gained", {})))
	else:
		UIBridge.toast(self, str(result.get("reason", "沒有可領取的收穫")))
	refresh()


func _on_upgrade_net() -> void:
	if _fishing == null:
		return
	var result: Dictionary = _fishing.call("upgrade_auto_net") as Dictionary
	if bool(result.get("ok", false)):
		UIBridge.toast(self, "魚簍升級到 Lv.%d" % int(result.get("level", 0)))
	else:
		UIBridge.toast(self, str(result.get("reason", "無法升級")))
	refresh()
