class_name RefillShop
extends RefCounted

## ============================================================================
## RefillShop.gd — 「每日金幣限購 + 愛心幣接續」的共用定價
##
## 挖礦（鎬子能量）與漁場（魚叉）共用同一套階梯，避免兩邊各自寫一份
## 之後價格不同步。純函式，不碰存檔、不碰節點。
##
## 規則（owner 2026-12-04 定案）：
##   每天前 5 次用金幣：500 / 800 / 1200 / 1800 / 2500
##   第 6～10 次：20 愛心幣
##   第 11 次起：30 愛心幣
##   每次固定補充 refill_amount（預設 10）
## ============================================================================

const GOLD_PRICES: Array[int] = [500, 800, 1200, 1800, 2500]
const HEART_LOW: int = 20
const HEART_HIGH: int = 30
const HEART_LOW_UNTIL: int = 10


## bought_today：今天已經買過幾次（0 起算）。
## 回 {currency, amount}；currency 為 "gold" 或 "heart_coins"。
static func price_for(bought_today: int) -> Dictionary:
	var n := maxi(0, bought_today)
	if n < GOLD_PRICES.size():
		return {"currency": "gold", "amount": GOLD_PRICES[n]}
	if n < HEART_LOW_UNTIL:
		return {"currency": "heart_coins", "amount": HEART_LOW}
	return {"currency": "heart_coins", "amount": HEART_HIGH}


## 今天還能用金幣買幾次（0～5）。
static func gold_left(bought_today: int) -> int:
	return maxi(0, GOLD_PRICES.size() - maxi(0, bought_today))


## 給 UI 用的短說明：「金幣 800（第 2 次）」之類。
static func currency_name(currency: String) -> String:
	return "金幣" if currency == "gold" else "愛心幣"
