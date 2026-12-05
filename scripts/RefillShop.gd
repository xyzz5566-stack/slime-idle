class_name RefillShop
extends RefCounted

## ============================================================================
## RefillShop.gd — 「每日金幣限購 + 愛心幣接續」的共用定價
##
## 挖礦（鎬子能量）與漁場（魚叉）共用同一套階梯，避免兩邊各自寫一份
## 之後價格不同步。純函式，不碰存檔、不碰節點。
##
## 規則（owner 2026-12-05 定案）：
##   每天前 5 次用金幣：500 / 800 / 1200 / 1800 / 2500
##   第 6 次起改用愛心幣，階梯遞增：
##     20 / 40 / 70 / 110 / 160，之後每次 +60（220 / 280 / ...）
##   每日午夜重置。每次固定補充 refill_amount（預設 10）
## ============================================================================

const GOLD_PRICES: Array[int] = [500, 800, 1200, 1800, 2500]
## 愛心幣前 5 階（第 6～10 次購買）與之後每階的固定增量。
const HEART_STEPS: Array[int] = [20, 40, 70, 110, 160]
const HEART_STEP_INC: int = 60


## bought_today：今天已經買過幾次（0 起算）。
## 回 {currency, amount}；currency 為 "gold" 或 "heart_coins"。
static func price_for(bought_today: int) -> Dictionary:
	var n := maxi(0, bought_today)
	if n < GOLD_PRICES.size():
		return {"currency": "gold", "amount": GOLD_PRICES[n]}
	var h := n - GOLD_PRICES.size()
	if h < HEART_STEPS.size():
		return {"currency": "heart_coins", "amount": HEART_STEPS[h]}
	return {
		"currency": "heart_coins",
		"amount": HEART_STEPS[HEART_STEPS.size() - 1] + HEART_STEP_INC * (h - HEART_STEPS.size() + 1),
	}


## 今天還能用金幣買幾次（0～5）。
static func gold_left(bought_today: int) -> int:
	return maxi(0, GOLD_PRICES.size() - maxi(0, bought_today))


## 給 UI 用的短說明：「金幣 800（第 2 次）」之類。
static func currency_name(currency: String) -> String:
	return "金幣" if currency == "gold" else "愛心幣"
