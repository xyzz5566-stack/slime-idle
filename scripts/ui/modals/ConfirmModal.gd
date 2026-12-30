class_name ConfirmModal
extends UIModal

## 玩家偏好（preload 不用等 class_name 快取重建）。
const UiPrefsScript := preload("res://scripts/ui/shared/UiPrefs.gd")

## ============================================================================
## ConfirmModal.gd — 通用「扣愛心幣」二次確認
##
## 為什麼要有這一支：愛心幣是稀有貨幣（只能靠餐廳、每日、任務慢慢累積），
## 但開墾農地、擴充餐廳欄位、換素材都是一按就扣。玩家在手機上滑動時
## 手指掃過就沒了 220 心，這種事不能靠「反正有 toast」補救。
##
## 只要金額 > 0 就走這裡：標題講清楚「買什麼」、內文寫清楚「花多少」。
## 顯示的是繁體中文，不是資源 key，玩家不該看到 heart_coins。
##
## 用法：
##   var modal := ConfirmModal.new()
##   modal.setup("開墾農地", ["第 4 格農地", "開墾後可種植作物"], 25)
##   modal.confirmed.connect(func(): _really_buy())
## ============================================================================

signal confirmed

var _title: String = "確認"
var _lines: Array[String] = []
var _cost: int = 0
var _currency_label: String = "愛心幣"
var _confirm_text: String = "確認花費"
## 是否已排入自動確認（防重入，避免延遲幀重複扣款）。
var _auto_pending: bool = false


func setup(title: String, lines: Array, cost: int, currency_label: String = "愛心幣") -> ConfirmModal:
	_title = title
	_lines.clear()
	for line: Variant in lines:
		_lines.append(str(line))
	_cost = cost
	_currency_label = currency_label
	# 全域低於 100 愛心幣免二次確認（設定可關掉大額確認）：
	# 掛上場景後直接視同按了「確認」。
	_apply_auto_confirm_if_eligible()
	return self


# 判斷是否為低於 100 愛心幣且可免二次確認（排除農田第 10 格開墾）
func _is_auto_confirm_hearts(title: String, lines: Array[String], cost: int, currency_label: String) -> bool:
	if currency_label != "愛心幣" or cost <= 0:
		return false
	# 玩家在設定關掉「大額支出確認」後，不論金額都直接扣。
	if not UiPrefsScript.hearts_confirm_enabled():
		return true
	if cost < 100:
		return true
	var text := title + " " + " ".join(lines)
	if text.find("農田") != -1 and (text.find("10") != -1 or text.find("開墾") != -1):
		return false
	return true


# 符合免確認門檻時延遲一幀發出確認並關閉彈窗
func _apply_auto_confirm_if_eligible() -> bool:
	if _is_auto_confirm_hearts(_title, _lines, _cost, _currency_label):
		_auto_pending = true
		call_deferred("_emit_and_close_auto")
		return true
	return false


func _emit_and_close_auto() -> void:
	# 防重入：延遲幀期間若已被關閉或已發過，就不再重複扣款。
	if not _auto_pending or not is_inside_tree():
		return
	_auto_pending = false
	confirmed.emit()
	close()


func _build_content(box: VBoxContainer) -> void:
	# 彈窗是奶油底（UIStyle.CARD），標題一定要用深字；用 TEXT_LIGHT
	# 會變白底白字（實測：標題整行消失，只剩一行 subtitle）。
	box.add_child(UIStyle.title(_title, 40, UIStyle.TEXT_DARK))

	for line: Variant in _lines:
		var label := UIStyle.label(str(line), 28, UIStyle.CARD_TEXT_MUTED)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(label)

	# 金額單獨一行、大字、金色：這一行就是玩家要看的重點。
	var cost_label := UIStyle.label(
		"確定花費 %d %s？" % [_cost, _currency_label], 36, UIStyle.TEXT_DARK)
	cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(cost_label)

	var hint := UIStyle.label("按下確認後立即扣款，無法復原。", 24, UIStyle.CARD_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)

	var cancel := UIStyle.button("取消", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 34)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.custom_minimum_size = Vector2(0, 100)
	cancel.pressed.connect(close)
	row.add_child(cancel)

	var ok := UIStyle.button(_confirm_text, UIStyle.GOLD, UIStyle.TEXT_DARK, 34)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.custom_minimum_size = Vector2(0, 100)
	ok.pressed.connect(func() -> void:
		# 先發 signal 再關：關掉之後節點就 free 了，signal 會發不出去。
		confirmed.emit()
		close()
	)
	row.add_child(ok)
