class_name UIBridge
extends RefCounted

## 玩家偏好（preload 不用等 class_name 快取重建）。
const UiPrefsScript := preload("res://scripts/ui/shared/UiPrefs.gd")

## ============================================================================
## UIBridge.gd — 頁面 ↔ 外殼（UIRoot）的唯一通道
##
## 為什麼需要：頁面原本直接 get_tree().current_scene 然後檢查 has_method，
## 等於「頁面偷偷依賴自己被放在哪個父節點下」。改個容器或做單頁測試就會壞。
##
## 這裡改成用 group 找外殼：任何節點只要加入 "ui_root" group 並實作對應方法，
## 頁面就能用。頁面因此可以在任何容器裡獨立執行、獨立測試。
##
## 找不到外殼時全部安全退化（toast 直接印到 console），不丟錯。
## ============================================================================

const GROUP := "ui_root"

## 用 preload 而不是靠 class_name：新加的 class_name 要等編輯器重建
## global_script_class_cache 才認得，用 preload 連 --check-only / 無編輯器
## 環境都能直接載入。
const ConfirmModalScript := preload("res://scripts/ui/modals/ConfirmModal.gd")


static func _shell(from: Node) -> Node:
	if from == null or not from.is_inside_tree():
		return null
	var tree := from.get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(GROUP)


## 短訊息提示。頁面不知道 toast 畫在哪。
static func toast(from: Node, text: String, duration: float = 2.2) -> void:
	var shell := _shell(from)
	if shell != null and shell.has_method("show_toast"):
		shell.call("show_toast", text, duration)
		return
	print("[toast] ", text)


## 獎勵提示：固定在畫面上方的半透明膠囊（取代飄字）。
## 短時間內連續呼叫會合併累加，不會像飄字那樣互相蓋住。
static func reward(from: Node, text: String, color: Color = UIStyle.MINT) -> void:
	var shell := _shell(from)
	if shell != null and shell.has_method("show_reward"):
		shell.call("show_reward", text, color)
		return
	print("[reward] ", text)


## 戰鬥結果彈窗；沒有外殼時退回 toast。
static func battle_result(
	from: Node,
	title: String,
	lines: Array,
	tone: String = "win",
	action_label: String = "",
	action: Callable = Callable()
) -> void:
	var shell := _shell(from)
	if shell != null and shell.has_method("show_battle_result"):
		shell.call("show_battle_result", title, lines, tone, action_label, action)
		return
	toast(from, title, 2.6)


## 通用「扣愛心幣」二次確認。沒有外殼時直接放行（單頁測試不該卡在彈窗）。
## 回傳 true 代表已交給彈窗處理；false 代表沒有外殼、呼叫端該自己決定。
static func confirm_hearts(
	from: Node, title: String, lines: Array, cost: int, on_confirm: Callable
) -> bool:
	# 小額（< 100 愛心幣）免彈窗直接執行，避免每次買小東西都卡一層。
	# 設定關掉「大額支出確認」後，任何金額都直接扣。
	# 例外：「金幣改以愛心幣」的首次開墾仍要確認，玩家得知道貨幣換了。
	var guard_off := cost > 0 and (cost < 100 or not UiPrefsScript.hearts_confirm_enabled())
	if guard_off and not _is_currency_switch_notice(title, lines):
		if on_confirm.is_valid():
			on_confirm.call()
		return true
	var shell := _shell(from)
	if shell == null or not shell.has_method("show_modal"):
		return false
	var modal: Control = ConfirmModalScript.new()
	modal.setup(title, lines, cost)
	modal.confirmed.connect(on_confirm)
	shell.call("show_modal", modal)
	return true


## 是否為「此格起改以愛心幣」的貨幣切換提示（小額免確認的例外）。
static func _is_currency_switch_notice(title: String, lines: Array) -> bool:
	if title.contains("改以愛心幣"):
		return true
	for line: Variant in lines:
		if str(line).contains("改以愛心幣"):
			return true
	return false


## 頁面切換（例如戰敗後跳去餐廳）。外殼不在時靜默失敗。
static func goto_page(from: Node, page_id: String) -> bool:
	var shell := _shell(from)
	if shell != null and shell.has_method("goto_page"):
		shell.call("goto_page", page_id)
		return true
	return false


## 掛上一個自製彈窗（成就清單等）。沒有外殼時回傳 false，呼叫端自行退回 toast。
static func open_modal(from: Node, modal: Control) -> bool:
	var shell := _shell(from)
	if shell == null or not shell.has_method("show_modal"):
		return false
	shell.call("show_modal", modal)
	return true
