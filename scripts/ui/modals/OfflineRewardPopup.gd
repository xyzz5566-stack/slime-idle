class_name OfflineRewardPopup
extends UIModal

const ConfirmModalScript := preload("res://scripts/ui/modals/ConfirmModal.gd")

## 玩家偏好（preload 不用等 class_name 快取重建）。
const UiPrefsScript := preload("res://scripts/ui/shared/UiPrefs.gd")

## ============================================================================
## OfflineRewardPopup.gd — 離線掛機收益結算彈窗（純 GDScript）
##
## 與舊的 OfflineRewardModal 差異：
##   1. 支援「依系統分組」顯示（基礎 / 採礦 / 家園 / 領地…），
##      玩家看得出來收益是哪裡來的，而不是一坨資源。
##   2. 有「雙倍領取」按鈕位置（目前以愛心幣計價，沒有愛心幣時禁用並說明）。
##   3. 領取才真正入庫（GameManager.claim_offline_bundle），避免「看到就自動收」。
##
## 用法：
##   var popup := OfflineRewardPopup.new()
##   popup.setup(bundle)
##   modal_layer.add_child(popup)
##   popup.claimed.connect(func(granted: Dictionary): ...)
## ============================================================================

signal claimed(granted: Dictionary, multiplier: int)
signal closed_without_claim

## 雙倍領取的代價（愛心幣）。0 = 不開放雙倍。
const DOUBLE_COST_HEART_COINS: int = 2

## 系統 id → 顯示名稱
const SYSTEM_LABELS: Dictionary = {
	"base": "離線基礎產出",
	"mining": "礦場自動開採",
	"homestead": "田莊建築與佃農",
	"fishing": "魚網自動捕魚",
	"cooking": "廚房自動煮菜",
	"territory": "領地榮譽",
	"battle": "各關卡基礎產出（金幣來源）",
}

var _bundle: Dictionary = {}
var _gm: Node = null
var _claim_btn: Button = null
var _double_btn: Button = null
var _closing_by_claim: bool = false


func setup(bundle: Dictionary) -> OfflineRewardPopup:
	_bundle = _normalize_bundle(bundle)
	return self


## 舊呼叫端（與測試）只給 rewards，沒有 total / by_system。
## 這裡補齊，彈窗才不會把「有獎勵」誤判成「沒有掛機產出」。
func _normalize_bundle(bundle: Dictionary) -> Dictionary:
	var out := bundle.duplicate(true)
	var total: Variant = out.get("total", null)
	if typeof(total) != TYPE_DICTIONARY or (total as Dictionary).is_empty():
		var rewards: Variant = out.get("rewards", {})
		if typeof(rewards) == TYPE_DICTIONARY:
			out["total"] = (rewards as Dictionary).duplicate(true)
	if typeof(out.get("by_system", null)) != TYPE_DICTIONARY:
		out["by_system"] = {}
	return out


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	super._ready()


func _build_content(box: VBoxContainer) -> void:
	var duration_text := str(_bundle.get("duration_text", ""))

	var title := UIStyle.label("歡迎回來！", 52, UIStyle.TEXT_DARK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	# 只要「離開多久」與拿到的東西。上限是內部參數，不寫在畫面上讓玩家分心。
	var sub_text := "離線 %s" % duration_text
	var sub := UIStyle.label(sub_text, 30, UIStyle.TEXT_MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	box.add_child(UIStyle.hsep(2, Color(0, 0, 0, 0.08)))

	_build_reward_list(box)

	box.add_child(UIStyle.spacer(4))

	_claim_btn = UIStyle.button("領取", UIStyle.MINT, UIStyle.TEXT_DARK, 36)
	_claim_btn.pressed.connect(_on_claim_pressed.bind(1))
	box.add_child(_claim_btn)

	_double_btn = UIStyle.button("", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 30)
	_double_btn.pressed.connect(_on_claim_pressed.bind(2))
	box.add_child(_double_btn)
	_refresh_double_button()


## 依系統分組列出收益；項目多時可捲動，避免溢出卡片。
func _build_reward_list(box: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	var by_system: Variant = _bundle.get("by_system", {})
	var printed_any := false

	if typeof(by_system) == TYPE_DICTIONARY and not (by_system as Dictionary).is_empty():
		for system_id: Variant in (by_system as Dictionary).keys():
			var gains: Variant = (by_system as Dictionary)[system_id]
			if typeof(gains) != TYPE_DICTIONARY:
				continue
			# 舊存檔可能還帶著改動經濟前算好的離線包裹（例如「魚網產金幣」），
			# 那種資料已經違反產地規則。這裡一律用 ResourceDB 過濾，
			# 寧可少顯示一列，也不要讓玩家看到「漁港掉金幣」這種矛盾的畫面。
			var rows := 0
			for key: Variant in (gains as Dictionary).keys():
				if int((gains as Dictionary)[key]) > 0 and _allowed(str(system_id), str(key)):
					rows += 1
			if rows == 0:
				continue

			list.add_child(_section_label(str(system_id)))
			for key: Variant in (gains as Dictionary).keys():
				var amount := int((gains as Dictionary)[key])
				if amount <= 0 or not _allowed(str(system_id), str(key)):
					continue
				list.add_child(_reward_row(str(key), amount))
				printed_any = true
			list.add_child(UIStyle.hsep(1, Color(0, 0, 0, 0.06)))

	if not printed_any:
		# 沒有分組資料時退回扁平 total。
		var total: Variant = _bundle.get("total", {})
		if typeof(total) == TYPE_DICTIONARY:
			for key: Variant in (total as Dictionary).keys():
				var amount := int((total as Dictionary)[key])
				if amount <= 0:
					continue
				list.add_child(_reward_row(str(key), amount))
				printed_any = true

	if not printed_any:
		var empty := UIStyle.label("這次沒有掛機產出（離線時間太短）", 28, UIStyle.TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty)


## 這個系統是否允許產出這個資源。base 不在 producers 表裡，直接放行。
func _allowed(system_id: String, resource_key: String) -> bool:
	# 金幣離線只可能來自戰鬥（礦場的金幣袋是手動炸出來的驚喜，不進離線結算）。
	if resource_key == "gold" and system_id != "battle":
		return false
	# 節點還沒進場景樹時（單元測試直接 new 出來）不能用絕對路徑 get_node，
	# 要改從 main loop 的 root 找 autoload。
	var db: Node = null
	if is_inside_tree():
		db = get_node_or_null("/root/ResourceDB")
	else:
		var loop := Engine.get_main_loop() as SceneTree
		if loop != null:
			db = loop.root.get_node_or_null("ResourceDB")
	if db == null or not db.has_method("can_produce"):
		return true
	# producers 是 ResourceDB 的變數，不是方法——用 get() 讀。
	var producers: Variant = db.get("producers")
	if typeof(producers) != TYPE_DICTIONARY or not (producers as Dictionary).has(system_id):
		return true
	return bool(db.call("can_produce", system_id, resource_key))


func _section_label(system_id: String) -> Control:
	var text := str(SYSTEM_LABELS.get(system_id, system_id))
	return UIStyle.label(text, 24, UIStyle.TEXT_MUTED)


func _reward_row(resource_key: String, amount: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label := UIStyle.label(ResourceNames.full(resource_key), 32, UIStyle.TEXT_DARK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var amount_label := UIStyle.label("+%s" % UIStyle.fmt_num(amount), 32, UIStyle.MINT_DARK)
	amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(amount_label)
	return row


func _refresh_double_button() -> void:
	if _double_btn == null:
		return

	if DOUBLE_COST_HEART_COINS <= 0:
		_double_btn.visible = false
		return

	var hearts := 0
	if _gm != null:
		var inventory: Dictionary = _gm.get("inventory")
		hearts = int(inventory.get("heart_coins", 0))

	var affordable := hearts >= DOUBLE_COST_HEART_COINS
	_double_btn.text = "雙倍領取（%d 愛心幣）" % DOUBLE_COST_HEART_COINS
	_double_btn.disabled = not affordable
	if affordable:
		UIStyle.apply_button_style(_double_btn, UIStyle.GOLD, UIStyle.TEXT_DARK)
	else:
		# 保留底色，只用淡字表示買不起；灰底灰字在深色頁面幾乎讀不到。
		UIStyle.apply_button_style(_double_btn, UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, true)


func _on_claim_pressed(multiplier: int) -> void:
	if _gm == null:
		close()
		return

	if multiplier > 1:
		var cost := DOUBLE_COST_HEART_COINS * (multiplier - 1)
		# 小額或設定已關閉大額確認：直接領取，不疊確認彈窗。
		if cost > 0 and (cost < 100 or not UiPrefsScript.hearts_confirm_enabled()):
			if not bool(_gm.call("has_resources", {"heart_coins": cost})):
				_refresh_double_button()
				return
			_do_claim(multiplier)
			return
		if cost > 0:
			if not bool(_gm.call("has_resources", {"heart_coins": cost})):
				_refresh_double_button()
				return
			# 彈窗疊彈窗：確認後才真的扣，取消就留在原本的領取畫面。
			var confirm: Control = ConfirmModalScript.new()
			confirm.setup("雙倍領取", ["本次離線收益 ×%d" % multiplier], cost)
			confirm.confirmed.connect(_do_claim.bind(multiplier))
			get_tree().get_first_node_in_group(UIBridge.GROUP).call("show_modal", confirm)
			return

	_do_claim(multiplier)


func _do_claim(multiplier: int) -> void:
	if _gm == null:
		close()
		return

	if multiplier > 1:
		var cost := DOUBLE_COST_HEART_COINS * (multiplier - 1)
		if cost > 0 and not bool(_gm.call("spend_resource", "heart_coins", cost)):
			push_warning("OfflineRewardPopup: 愛心幣不足，無法雙倍領取。")
			_refresh_double_button()
			return

	var result: Dictionary = _gm.call("claim_offline_bundle", _bundle, multiplier) as Dictionary
	if not bool(result.get("ok", false)):
		# 沒有東西可領（例如總量為 0）：直接關閉，不留一個空彈窗。
		close()
		return

	_closing_by_claim = true
	claimed.emit(result.get("granted", {}), multiplier)
	close()


func close() -> void:
	if not _closing_by_claim:
		closed_without_claim.emit()
	super.close()
