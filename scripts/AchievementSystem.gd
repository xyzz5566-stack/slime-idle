extends Node

## ============================================================================
## AchievementSystem.gd — 成就與徽章
##
## 三類成就（肝度／技術／彩蛋），完成後解鎖徽章；徽章可裝備 1～3 枚，
## 提供微幅針對性加成（例如釣魚速度 +5%）。
##
## 為什麼要獨立一支：成就是「橫跨所有系統」的橫向功能，掛在任何一個
## 玩法系統裡都會讓那支系統變成上帝物件。這裡只做兩件事：
##   1. 接收各系統回報的計數（bump）
##   2. 提供 get_stat_bonus() 給各系統查加成
## 數值與清單全部在 data/achievements.json。
## ============================================================================

signal achievement_unlocked(id: String, badge: Dictionary)
signal badges_changed(equipped: Array)

const CONFIG_PATH: String = "res://data/achievements.json"
const SAVE_SECTION_ID: String = "achievements"

## id -> 定義
var achievements: Dictionary = {}
var order: Array[String] = []
## id -> true（已解鎖）
var unlocked: Dictionary = {}
## 已裝備的徽章 id（最多 max_equipped）
var equipped: Array[String] = []
var max_equipped: int = 3

## 計數器：metric -> 累計值
var metrics: Dictionary = {}
## 已領取的成就獎勵（一次性）。
var claimed_rewards: Dictionary = {}

var _gm: Node = null


func _ready() -> void:
	_gm = get_node_or_null("/root/GameManager")
	_load_config()
	_restore_from_save()
	if _gm != null:
		if _gm.has_signal("game_saving"):
			_gm.connect("game_saving", _on_game_saving)
		if _gm.has_signal("game_loaded"):
			_gm.connect("game_loaded", _restore_from_save)


func _load_config() -> void:
	achievements.clear()
	order.clear()
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		push_warning("AchievementSystem: 找不到 %s" % CONFIG_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var cfg: Dictionary = parsed as Dictionary
	max_equipped = clampi(int(cfg.get("max_equipped", 3)), 1, 3)
	var list: Variant = cfg.get("achievements", [])
	if typeof(list) != TYPE_ARRAY:
		return
	for raw: Variant in (list as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var a: Dictionary = raw
		var id := str(a.get("id", ""))
		if id.is_empty():
			continue
		achievements[id] = a
		order.append(id)


# ============================================================================
# 存檔
# ============================================================================

func _on_game_saving() -> void:
	if _gm == null:
		return
	var unlocked_ids: Array[String] = []
	for id: String in unlocked.keys():
		if bool(unlocked[id]):
			unlocked_ids.append(id)
	_gm.call("set_save_section", SAVE_SECTION_ID, {
		"unlocked": unlocked_ids,
		"equipped": equipped.duplicate(),
		"metrics": metrics.duplicate(),
		"claimed_rewards": claimed_rewards.duplicate(),
	})


func _restore_from_save() -> void:
	if _gm == null:
		return
	var section: Dictionary = _gm.call("get_save_section", SAVE_SECTION_ID) as Dictionary
	if section.is_empty():
		return
	unlocked.clear()
	for raw: Variant in (section.get("unlocked", []) as Array):
		unlocked[str(raw)] = true
	equipped.clear()
	for raw2: Variant in (section.get("equipped", []) as Array):
		equipped.append(str(raw2))
	metrics = (section.get("metrics", {}) as Dictionary).duplicate()
	claimed_rewards = (section.get("claimed_rewards", {}) as Dictionary).duplicate()
	# 舊存檔／資料改版：清掉不存在的徽章 id。
	equipped = equipped.filter(func(id: String) -> bool: return achievements.has(id))
	equipped = equipped.slice(0, max_equipped)
	# 舊存檔的成就早已解鎖，但當時還沒有 headgear_id 這條獎勵；
	# 補發一次，讓老玩家不會「成就亮著、帽子卻沒有」。
	for id2: String in order:
		if is_unlocked(id2):
			_grant_headgear(id2)


# ============================================================================
# 計數與解鎖
# ============================================================================

## 累計某個指標。delta 可為負（例如「連續空網」歸零）。
## 回傳這是否解鎖了新成就。
func bump(metric: String, n: int = 1, absolute: bool = false) -> bool:
	if metric.is_empty():
		return false
	var next := n if absolute else int(metrics.get(metric, 0)) + n
	next = maxi(0, next)
	metrics[metric] = next
	if _gm != null:
		_gm.call("mark_dirty")
	return _check_unlocks()


func value_of(metric: String) -> int:
	return int(metrics.get(metric, 0))


func _check_unlocks() -> bool:
	var any := false
	for id: String in order:
		if bool(unlocked.get(id, false)):
			continue
		var a: Dictionary = achievements[id] as Dictionary
		var metric := str(a.get("metric", ""))
		if metric.is_empty():
			continue
		var goal := int(a.get("goal", 1))
		if value_of(metric) < goal:
			continue
		# 職業限定成就：必須「現在正轉職成那個職業」才算完成。
		# 進度本身永久保留（metrics 不因切職業消失），只是完成的那一刻
		# 需要玩家仍在該職業上——這是 owner 對「職業里程碑」的定義。
		var req_job := str(a.get("requires_job", ""))
		if not req_job.is_empty() and not _job_matches(req_job):
			continue
		unlocked[id] = true
		any = true
		_grant_headgear(id)
		achievement_unlocked.emit(id, a.get("badge", {}) as Dictionary)
		# 解鎖終極條件時順便檢查隱藏成就。
		if a.get("hidden", false) == false:
			any = _check_hidden() or any
	return any



## 解鎖成就時把附帶的頭飾一併加進外觀清單。
## 沒有這一步，玩家會看到成就「已解鎖」卻在徽章頁找不到那頂帽子。
func _grant_headgear(id: String) -> void:
	var a: Dictionary = achievements.get(id, {}) as Dictionary
	var reward: Dictionary = a.get("reward", {}) as Dictionary
	var hg := str(reward.get("headgear_id", ""))
	if hg.is_empty() or _gm == null:
		return
	_gm.call("unlock_cosmetic", hg)

func _job_matches(job_id: String) -> bool:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return false
	# 圖鑑已解鎖過該職業也算（成就永久，重置後不該失效）。
	var codex := get_node_or_null("/root/CodexSystem")
	if codex != null and codex.has_method("is_unlocked"):
		if bool(codex.call("is_unlocked", "job:" + job_id)):
			return true
	return str(slime.get("job_id")) == job_id


## 隱藏終極成就：【全能史萊姆大師】
## 條件 = 三個職業圖鑑都解鎖 + 三個進階成就（不屈壁壘／災厄詠唱者／戰場工程師）。
func _check_hidden() -> bool:
	var target := "all_job_master"
	if not achievements.has(target) or bool(unlocked.get(target, false)):
		return false
	var codex := get_node_or_null("/root/CodexSystem")
	if codex == null:
		return false
	for job_id: String in ["knight", "mage", "artisan"]:
		if not bool(codex.call("is_unlocked", "job:" + job_id)):
			return false
	for req: String in ["job_knight_100", "job_mage_500", "job_artisan_engineering"]:
		if not is_unlocked(req):
			return false
	unlocked[target] = true
	_grant_headgear(target)
	achievement_unlocked.emit(target, (achievements[target] as Dictionary).get("badge", {}) as Dictionary)
	if _gm != null:
		_gm.call("mark_dirty")
	return true


func is_unlocked(id: String) -> bool:
	return bool(unlocked.get(id, false))


func definition_of(id: String) -> Dictionary:
	return (achievements.get(id, {}) as Dictionary).duplicate(true)


## 進度 0..1（UI 顯示用）。
func progress_of(id: String) -> float:
	var a: Dictionary = achievements.get(id, {}) as Dictionary
	if a.is_empty():
		return 0.0
	if is_unlocked(id):
		return 1.0
	var goal := maxi(1, int(a.get("goal", 1)))
	return clampf(float(value_of(str(a.get("metric", "")))) / float(goal), 0.0, 1.0)


# ============================================================================
# 徽章
# ============================================================================

## 已解鎖的徽章清單（給展示槽 UI）。
func unlocked_badges() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in order:
		if not is_unlocked(id):
			continue
		var badge: Dictionary = (achievements[id] as Dictionary).get("badge", {}) as Dictionary
		if badge.is_empty():
			continue
		out.append({"achievement": id, "badge": badge})
	return out


func is_equipped(achievement_id: String) -> bool:
	return equipped.has(achievement_id)


func toggle_equip(achievement_id: String) -> Dictionary:
	if not is_unlocked(achievement_id):
		return {"ok": false, "reason": "尚未解鎖"}
	if equipped.has(achievement_id):
		equipped.erase(achievement_id)
	else:
		if equipped.size() >= max_equipped:
			return {"ok": false, "reason": "展示槽已滿（最多 %d 枚）" % max_equipped}
		equipped.append(achievement_id)
	if _gm != null:
		_gm.call("mark_dirty")
	badges_changed.emit(equipped.duplicate())
	return {"ok": true, "equipped": equipped.duplicate()}


## 依 stat 名稱查加成百分比總和（例如 "fishing_speed" → 5.0）。
## 各系統在算速度／產量時乘上 (1 + pct/100) 即可。
func get_stat_bonus(stat: String) -> float:
	var total := 0.0
	for achievement_id: String in equipped:
		var a: Dictionary = achievements.get(achievement_id, {}) as Dictionary
		var badge: Dictionary = a.get("badge", {}) as Dictionary
		var badge_stat := str(badge.get("stat", ""))
		# all_stats（三冠王冠）對任何屬性查詢都給同一份加成。
		if badge_stat != stat and badge_stat != "all_stats":
			continue
		total += float(badge.get("percent", 0.0))
	return total


## 永久特權（從已解鎖成就的 reward.perk 推導，不另外存檔）。
## 目前使用：job_reset_half（重置職業半價）、backfield_2（後場 +2%）。
func has_perk(perk_id: String) -> bool:
	if perk_id.is_empty():
		return false
	for id: String in order:
		if not is_unlocked(id):
			continue
		var a: Dictionary = achievements[id] as Dictionary
		var reward: Dictionary = a.get("reward", {}) as Dictionary
		if str(reward.get("perk", "")) == perk_id:
			return true
	return false


## 永久屬性獎勵（reward.permanent）總和。例如見習鐵衛給 max_hp +50。
func get_permanent_bonus() -> Dictionary:
	var out: Dictionary = {}
	for id: String in order:
		if not is_unlocked(id):
			continue
		var a: Dictionary = achievements[id] as Dictionary
		var reward: Dictionary = a.get("reward", {}) as Dictionary
		var perm: Variant = reward.get("permanent", {})
		if typeof(perm) != TYPE_DICTIONARY:
			continue
		for key: Variant in (perm as Dictionary).keys():
			var k := str(key)
			out[k] = float(out.get(k, 0.0)) + float((perm as Dictionary)[key])
	return out


## 已解鎖的頭飾外觀（給外觀頁）。
func unlocked_headgears() -> Array[String]:
	var out: Array[String] = []
	for id: String in order:
		if not is_unlocked(id):
			continue
		var a: Dictionary = achievements[id] as Dictionary
		var reward: Dictionary = a.get("reward", {}) as Dictionary
		# 回傳「外觀 id」而不是中文品名：佩戴要寫進 cosmetics.headwear_id，
		# 兩邊字串不一致就會出現「已解鎖但戴不上」。
		var hg := str(reward.get("headgear_id", ""))
		if not hg.is_empty() and not out.has(hg):
			out.append(hg)
	return out


## 領取成就獎勵（愛心幣／永久屬性／外觀）。徽章本身解鎖即可佩戴。
## 一次性的獎勵要記錄，避免重複發（宣告在檔案上方）。
func can_claim_reward(id: String) -> bool:
	return is_unlocked(id) and not bool(claimed_rewards.get(id, false)) \
		and not (achievements.get(id, {}) as Dictionary).get("reward", {}).is_empty() \
		and not _is_badge_only(id)


func _is_badge_only(id: String) -> bool:
	var a: Dictionary = achievements.get(id, {}) as Dictionary
	var reward: Dictionary = a.get("reward", {}) as Dictionary
	# 只有 badge_gear 的獎勵不需要「領取」（徽章解鎖就可用）。
	return reward.size() <= 1 and reward.has("badge_gear")


func claim_reward(id: String) -> Dictionary:
	if not is_unlocked(id):
		return {"ok": false, "reason": "尚未完成"}
	if bool(claimed_rewards.get(id, false)):
		return {"ok": false, "reason": "已領取"}
	var a: Dictionary = achievements.get(id, {}) as Dictionary
	var reward: Dictionary = a.get("reward", {}) as Dictionary
	if reward.is_empty() or _is_badge_only(id):
		return {"ok": false, "reason": "這項沒有可領取的獎勵"}
	if _gm == null:
		return {"ok": false, "reason": "系統未就緒"}

	var granted: Dictionary = {}
	var coins := int(reward.get("heart_coins", 0))
	if coins > 0:
		_gm.call("add_resource", "heart_coins", coins)
		granted["heart_coins"] = coins
	var perm: Variant = reward.get("permanent", {})
	if typeof(perm) == TYPE_DICTIONARY and not (perm as Dictionary).is_empty():
		_gm.call("add_permanent_stats", (perm as Dictionary).duplicate())
		granted["permanent"] = (perm as Dictionary).duplicate()

	claimed_rewards[id] = true
	_gm.call("mark_dirty")
	achievement_unlocked.emit(id, a.get("badge", {}) as Dictionary)
	return {"ok": true, "granted": granted}


## 職業里程碑計數：只在「當前職業符合」時累加，切職業不會清掉既有進度。
func bump_job(metric: String, job_id: String, n: int = 1) -> bool:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null or str(slime.get("job_id")) != job_id:
		return false
	return bump(metric, n)


## 給各系統用的便利函式：回傳 1.0 + 加成（乘算倍率）。
func stat_multiplier(stat: String) -> float:
	return 1.0 + get_stat_bonus(stat) / 100.0
