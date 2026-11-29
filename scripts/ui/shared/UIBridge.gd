class_name UIBridge
extends RefCounted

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


## 頁面切換（例如戰敗後跳去烹飪）。外殼不在時靜默失敗。
static func goto_page(from: Node, page_id: String) -> bool:
	var shell := _shell(from)
	if shell != null and shell.has_method("goto_page"):
		shell.call("goto_page", page_id)
		return true
	return false
