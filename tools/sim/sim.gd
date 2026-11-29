extends SceneTree

## ============================================================================
## sim.gd — 免開畫面的掛機進度模擬器（headless）
##
## 用途：不用真的等 8 小時，也不用開瀏覽器，直接在終端機把「玩家離線 → 回來
## 領獎 → 升級 → 再離線」跑幾十輪，看數值曲線合不合理。
##
## 執行（專案根目錄）：
##   godot --headless --path . -s tools/sim/sim.gd
##   godot --headless --path . -s tools/sim/sim.gd -- --days=14 --step=1800
##   godot --headless --path . -s tools/sim/sim.gd -- --fresh=false --upgrade=false
##
## 參數（也可寫在 data/dev_config.json 的 sim 區塊）：
##   --days=7        模擬天數
##   --step=900      每一輪推進幾秒（= 玩家多久回來一次）
##   --fresh=true    開始前先刪存檔（模擬新玩家）
##   --upgrade=true  每輪自動把能升的升一升（模擬勤勞玩家）
##   --dig=false     每輪自動挖一格（模擬手動點擊）
##   --verbose       每一輪都印一行
##
## 產出：終端機表格 + tools/sim/out/sim_report.md
## ============================================================================

var gm: Node
var mining: Node
var fishing: Node
var cooking: Node
var homestead: Node
var territory: Node

var days: float = 7.0
var step: float = 900.0
var fresh: bool = true
var auto_upgrade: bool = true
var auto_dig: bool = false
var auto_fight: bool = true
var verbose: bool = false

var _rows: Array[Dictionary] = []
var _start_offset: float = 0.0
var _frames: int = 0


func _initialize() -> void:
	gm = root.get_node_or_null("GameManager")
	mining = root.get_node_or_null("MiningSystem")
	fishing = root.get_node_or_null("FishingSystem")
	cooking = root.get_node_or_null("CookingSystem")
	homestead = root.get_node_or_null("HomesteadSystem")
	territory = root.get_node_or_null("TerritorySystem")

	if gm == null:
		print("[SIM] 找不到 GameManager，中止。")
		quit(1)
		return

	# 先吃 JSON 預設，再讓命令列覆寫。
	_apply_sim_config()
	_parse_args()
	if fresh:
		gm.call("delete_save")
		print("[SIM] 已刪除存檔，從新玩家開始。")

	print("")
	print("[SIM] days=%.1f step=%ds upgrade=%s dig=%s" % [days, int(step), str(auto_upgrade), str(auto_dig)])
	print("")


## 注意：_initialize 跑在 autoload 的 _ready 之前，那裡設定的東西會被
## GameManager._ready 的 _load_dev_config() 蓋掉。所以虛擬時鐘一律在這裡開。
func _enable_dev_clock() -> void:
	gm.set("dev_time_enabled", true)
	gm.set("dev_time_scale", 1.0)
	gm.set("dev_time_offset", 0.0)
	_start_offset = 0.0
	# 時間基準歸零到「現在」，避免沿用真實存檔的舊時間戳造成第一輪暴衝。
	gm.set("last_logout_timestamp", float(gm.call("now_unix")))
	gm.set("time_high_water", float(gm.call("now_unix")))


func _process(_delta: float) -> bool:
	_frames += 1
	# 等 autoload 都 _ready 完（通常 2~3 幀就夠），避免讀到半初始化的系統。
	if _frames < 3:
		return false
	_run()
	return true


func _run() -> void:
	_enable_dev_clock()
	print("[SIM] 起始資源 ", _inv_text())

	var total_steps := int(round(days * 86400.0 / step))
	var log_every := maxi(1, total_steps / 24)
	_record(0.0, "start")

	for i in range(total_steps):
		# 1) 時間往前推（等於玩家離開這段時間）
		gm.call("dev_advance", step)

		# 2) 回來 → 結算離線收益並自動領取（模擬玩家按「領取」）
		gm.call("_apply_offline_progress")
		var report: Dictionary = gm.call("take_offline_report")
		var gained: Dictionary = report.get("total", {})
		if not gained.is_empty():
			gm.call("claim_offline_bundle", {"total": gained}, 1)

		# 3) 手動行為（可選）
		if auto_fight:
			_auto_fight()
		if auto_dig:
			_auto_dig()
		_auto_plant_harvest()

		# 4) 賣掉溢出產物換金幣（金幣只能來自戰鬥，升級卻要金幣）
		_sell_surplus()

		# 5) 升級
		if auto_upgrade:
			_upgrade_all()

		var elapsed := float(i + 1) * step
		if verbose or (i + 1) % log_every == 0 or i == total_steps - 1:
			_record(elapsed, "t+%s" % _dur(elapsed))

	# 收尾：存檔並輸出報表
	gm.call("save_game")
	_write_report(total_steps)
	quit(0)


# ---------------------------------------------------------------------------
# 模擬中的「玩家操作」
# ---------------------------------------------------------------------------

## 模擬「玩家會把多出來的產物拿去市集賣」。
## 保留各資源的作業存量（種子、配方、建築材料），其餘換成金幣。
## 不做這件事，金幣只靠戰鬥掉落根本追不上建築與升級的開銷。
func _sell_surplus() -> void:
	# 保留量要「夠付下一級升級」，否則會出現「金幣很多但資源永遠不夠升級」
	# 的假瓶頸（升級吃的是礦石／魚／農作，賣光就卡住）。
	var reserve := {
		"ore": 400,
		"fish": 250,
		"crops": 500,
		"meat": 120,
		"leather": 80,
		"dish": 10,
	}
	var keep: Dictionary = {}
	var inv: Dictionary = gm.get("inventory")
	for key: Variant in reserve.keys():
		keep[str(key)] = int(reserve[key])
	# 只賣「超過保留量」的部分：先算差額再交給 sell_resources。
	var amounts: Dictionary = {}
	for key: Variant in reserve.keys():
		var id := str(key)
		var extra := int(inv.get(id, 0)) - int(reserve[key])
		if extra > 0:
			amounts[id] = extra
	if amounts.is_empty():
		return
	gm.call("sell_resources", amounts)


func _auto_dig() -> void:
	if mining == null:
		return
	# 從上往下找第一格還能挖的，模擬玩家一直往下挖。
	var depth := int(mining.get("depth"))
	var width := int(mining.get("width"))
	for y in range(depth):
		for x in range(width):
			if bool(mining.call("is_dug", x, y)):
				continue
			if not bool(mining.call("is_reachable", x, y)):
				continue
			var r: Dictionary = mining.call("dig_cell", x, y)
			if bool(r.get("ok", false)):
				return


## 打目前打得贏的最高關卡：驗證戰鬥只掉肉與皮革。
## 打「目前打得贏的最高關卡」。
## 用 BattleSystem.fight_stage() 而不是直接 complete_stage()：
## 後者等於免費通關，金幣會憑空長出來，模擬出來的經濟曲線毫無參考價值。
func _auto_fight() -> void:
	var stage := root.get_node_or_null("StageSystem")
	var battle := root.get_node_or_null("BattleSystem")
	if stage == null or battle == null:
		return
	var ids: Array = stage.get("stage_order")
	if ids.is_empty():
		return

	var best := ""
	for id: Variant in ids:
		var sid := str(id)
		if not bool(stage.call("can_challenge", sid).get("ok", false)):
			break   # 關卡是順序解鎖的，後面的一定也打不了
		var preview: Dictionary = battle.call("preview_battle", sid) as Dictionary
		if bool(preview.get("likely_clearable", false)):
			best = sid
	if best.is_empty():
		return
	# is_grind=true：不佔用每日出戰資格，這是背景行為。
	battle.call("fight_stage", best, {"is_grind": true, "seed": -1})


func _auto_plant_harvest() -> void:
	if homestead == null:
		return
	var plots := int(homestead.call("get_plot_count"))
	for i in range(plots):
		if int(homestead.call("get_plot_state", i)) == 2:
			homestead.call("harvest", i)
	# 空地就種目前解鎖的最高階作物
	var crop: Dictionary = homestead.call("get_auto_crop")
	var crop_id := str(crop.get("id", ""))
	if crop_id.is_empty():
		return
	for i in range(plots):
		if int(homestead.call("get_plot_state", i)) == 0:
			homestead.call("plant", i, crop_id)


func _upgrade_all() -> void:
	# 優先序：先把「會增加掛機產出」的升滿，再升其他。
	for slot in [
		["fishing", "upgrade_net"],
		["homestead", "upgrade_farmer"],
		["mining", "upgrade_miner"],
		["cooking", "upgrade_kitchen"],
		["mining", "upgrade_forge"],
	]:
		var node: Node = _node_of(str(slot[0]))
		if node == null:
			continue
		# 一輪內可以連升多級，直到錢不夠。
		for _i in range(50):
			if not node.has_method(str(slot[1])):
				break
			var r: Dictionary = node.call(str(slot[1]))
			if not bool(r.get("ok", false)):
				break

	# 家園建築：照 JSON 順序能升就升
	if homestead != null:
		var buildings: Array = homestead.get("buildings")
		for b: Dictionary in buildings:
			for _i in range(50):
				var r: Dictionary = homestead.call("upgrade_building", str(b.get("id", "")))
				if not bool(r.get("ok", false)):
					break

	# 領地：買得起就往外佔
	if territory != null:
		var total := int(territory.call("get_total_cells"))
		for _i in range(200):
			var claimed := _claim_one()
			if not claimed:
				break


## 佔一格：先搶空地，沒空地可搶就進攻最近的敵方格。
func _claim_one() -> bool:
	if territory == null:
		return false
	var w := int(territory.get("width"))
	var h := int(territory.get("height"))
	for y in range(h):
		for x in range(w):
			if bool(territory.call("is_claimable", x, y)):
				var check: Dictionary = territory.call("can_claim", x, y) as Dictionary
				if not bool(check.get("ok", false)):
					continue
				var r: Dictionary = territory.call("claim", x, y) as Dictionary
				return bool(r.get("ok", false))

	for y in range(h):
		for x in range(w):
			if not bool(territory.call("is_attackable", x, y)):
				continue
			var atk: Dictionary = territory.call("attack", x, y) as Dictionary
			return bool(atk.get("ok", false))
	return false


# ---------------------------------------------------------------------------
# 輸出
# ---------------------------------------------------------------------------

func _inv_text() -> String:
	var inv: Dictionary = gm.get("inventory")
	var parts: PackedStringArray = []
	for key: String in ["gold", "ore", "fish", "crops", "meat", "leather", "honor", "dish", "heart_coins"]:
		parts.append("%s=%s" % [key, _fmt(int(inv.get(key, 0)))])
	return " ".join(parts)


func _record(elapsed: float, label: String) -> void:
	var inv: Dictionary = gm.get("inventory")
	var row := {
		"t": label,
		"hours": elapsed / 3600.0,
		"gold": int(inv.get("gold", 0)),
		"ore": int(inv.get("ore", 0)),
		"fish": int(inv.get("fish", 0)),
		"crops": int(inv.get("crops", 0)),
		"meat": int(inv.get("meat", 0)),
		"leather": int(inv.get("leather", 0)),
		"honor": int(inv.get("honor", 0)),
		"dish": int(inv.get("dish", 0)),
		"mail": _rates(),
		"dig": int(mining.call("get_dug_count")) if mining != null else 0,
		"cells": int(territory.call("get_owned_count")) if territory != null else 0,
		"net": int(fishing.get("net_level")) if fishing != null else 0,
		"farmer": int(homestead.get("farmer_level")) if homestead != null else 0,
		"miner": int(mining.get("miner_level")) if mining != null else 0,
		"kitchen": int(cooking.get("kitchen_level")) if cooking != null else 0,
	}
	_rows.append(row)
	print("%-16s gold=%-8s ore=%-7s fish=%-6s crops=%-6s 肉=%-5s 革=%-5s 譽=%-5s 料=%-5s 網Lv%d 農Lv%d 鎬Lv%d 廚Lv%d 地%d" % [
		label, _fmt(row["gold"]), _fmt(row["ore"]), _fmt(row["fish"]), _fmt(row["crops"]),
		_fmt(row["meat"]), _fmt(row["leather"]), _fmt(row["honor"]), _fmt(row["dish"]),
		row["net"], row["farmer"], row["miner"], row["kitchen"], row["cells"],
	])


func _rates() -> Dictionary:
	var out: Dictionary = {}
	var pairs := [
		["mine", mining], ["fish", fishing], ["cook", cooking], ["home", homestead], ["terr", territory],
	]
	for pair: Array in pairs:
		var node: Node = pair[1]
		if node == null or not node.has_method("get_auto_rate_per_hour"):
			continue
		var r: Dictionary = node.call("get_auto_rate_per_hour")
		if not r.is_empty():
			out[str(pair[0])] = r
	return out


func _write_report(total_steps: int) -> void:
	var dir_path := ProjectSettings.globalize_path("res://tools/sim/out")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path := dir_path.path_join("sim_report.md")

	var lines: PackedStringArray = []
	lines.append("# 掛機模擬報表")
	lines.append("")
	lines.append("- 模擬長度：%.1f 天，每輪 %d 秒，共 %d 輪" % [days, int(step), total_steps])
	lines.append("- 每輪皆自動領取離線收益%s" % ("，並自動升級" if auto_upgrade else ""))
	lines.append("")
	lines.append("| 時間 | 金幣 | 礦石 | 魚 | 農作 | 肉 | 皮革 | 榮譽 | 料理 | 魚網 | 佃農 | 鎬子 | 廚房 | 領地 |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for row: Dictionary in _rows:
		lines.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %d | %d | %d | %d | %d |" % [
			row["t"], _fmt(row["gold"]), _fmt(row["ore"]), _fmt(row["fish"]), _fmt(row["crops"]),
			_fmt(row["meat"]), _fmt(row["leather"]), _fmt(row["honor"]), _fmt(row["dish"]),
			row["net"], row["farmer"], row["miner"], row["kitchen"], row["cells"],
		])

	if _rows.size() >= 2:
		var first: Dictionary = _rows[0]
		var last: Dictionary = _rows[_rows.size() - 1]
		var hours := maxf(1.0, float(last["hours"]) - float(first["hours"]))
		lines.append("")
		lines.append("## 平均每小時淨收益")
		lines.append("")
		lines.append("| 資源 | 總量 | 每小時 |")
		lines.append("|---|---|---|")
		for key: String in ["gold", "ore", "fish", "crops", "meat", "leather", "honor", "dish"]:
			var diff := int(last[key]) - int(first[key])
			lines.append("| %s | %s | %s |" % [key, _fmt(diff), _fmt(int(round(float(diff) / hours)))])

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(lines) + "\n")
		file.close()
		print("")
		print("[SIM] 報表已寫入 ", path)

	var final_inv: Dictionary = gm.get("inventory")
	print("[SIM] 結束資源 ", _inv_text(), " 金幣合計=", _fmt(int(final_inv.get("gold", 0))))


func _fmt(n: int) -> String:
	if absi(n) >= 1000000:
		return "%.2fM" % (float(n) / 1000000.0)
	if absi(n) >= 10000:
		return "%.1fK" % (float(n) / 1000.0)
	return str(n)


func _dur(seconds: float) -> String:
	var h := int(seconds) / 3600
	if h >= 24:
		return "%dd%02dh" % [h / 24, h % 24]
	return "%dh" % h


func _node_of(name: String) -> Node:
	match name:
		"mining": return mining
		"fishing": return fishing
		"cooking": return cooking
		"homestead": return homestead
		"territory": return territory
	return null


# ---------------------------------------------------------------------------
# 參數
# ---------------------------------------------------------------------------

func _parse_args() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var body := arg.substr(2)
		var key := body
		var value := ""
		var eq := body.find("=")
		if eq >= 0:
			key = body.substr(0, eq)
			value = body.substr(eq + 1)

		match key:
			"days": days = maxf(0.1, float(value.to_float()))
			"step": step = maxf(60.0, float(value.to_float()))
			"fresh": fresh = _to_bool(value, true)
			"upgrade": auto_upgrade = _to_bool(value, true)
			"dig": auto_dig = _to_bool(value, true)
			"verbose": verbose = true


func _apply_sim_config() -> void:
	var cfg: Dictionary = gm.call("read_json_file", "res://data/dev_config.json")
	var sim: Variant = cfg.get("sim", {})
	if typeof(sim) != TYPE_DICTIONARY:
		return
	var s: Dictionary = sim
	# 命令列優先：只有命令列沒給的才吃 JSON
	days = float(s.get("days", days))
	step = float(s.get("step_seconds", step))
	fresh = bool(s.get("fresh_save", fresh))
	auto_upgrade = bool(s.get("auto_upgrade", auto_upgrade))
	auto_dig = bool(s.get("auto_dig", auto_dig))


func _to_bool(text: String, fallback: bool) -> bool:
	match text.to_lower():
		"1", "true", "yes", "on": return true
		"0", "false", "no", "off": return false
	return fallback
