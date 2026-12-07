extends RefCounted

## ============================================================================
## TutorialReplay.gd — 「重播操作教學」共用入口（說明彈窗底部用）
##
## 按鈕交給 UIRoot.replay_tutorial(page_id) 統一處理；
## 彈窗本身不必知道 UIRoot 的節點結構，也方便 headless 測試。
## ============================================================================

const PageTutorialPointersScript = preload("res://scripts/ui/shared/PageTutorialPointers.gd")


static func make_button(page_id: String) -> Button:
	var btn := UIStyle.button("重播操作教學", UIStyle.MINT, UIStyle.TEXT_DARK, 30)
	btn.set_meta("tutorial_replay_page", page_id)
	btn.pressed.connect(func() -> void:
		start(page_id)
	)
	return btn


## 統一入口：先問 UIRoot（會掛到 ModalLayer 上層），沒有才退回目前場景。
static func start(page_id: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var root := tree.root.get_node_or_null("UIRoot")
		if root != null and root.has_method("replay_tutorial"):
			root.call("replay_tutorial", page_id)
			return
	var scene := tree.current_scene if tree != null else null
	if scene == null:
		return
	var pointers: Control = PageTutorialPointersScript.new()
	pointers.call("setup", page_id)
	scene.add_child(pointers)
