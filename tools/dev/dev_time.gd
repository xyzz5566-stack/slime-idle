extends SceneTree

## ============================================================================
## dev_time.gd — 開發用時鐘控制（純文字檔操作，需在有專案的資料夾執行）
##
##   godot --headless --path . -s tools/dev/dev_time.gd -- status
##   godot --headless --path . -s tools/dev/dev_time.gd -- on 60
##   godot --headless --path . -s tools/dev/dev_time.gd -- off
##   godot --headless --path . -s tools/dev/dev_time.gd -- warp 8h
##   godot --headless --path . -s tools/dev/dev_time.gd -- reset
##
## 為什麼不直接手改 JSON：改完還要清 user://dev_clock_state.json，
## 否則舊偏移會留著。這裡把「該一起做的兩件事」包成一個指令。
## ============================================================================

const CONFIG_PATH := "res://data/dev_config.json"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var cmd := args[0] if args.size() > 0 else "status"
	var value := args[1] if args.size() > 1 else ""

	match cmd:
		"status": _status()
		"on": _set_enabled(true, value)
		"off": _set_enabled(false, "")
		"warp": _warp(value)
		"reset": _reset()
		"help", "--help", "-h": _help()
		_:
			print("未知指令：", cmd)
			_help()
	quit(0)


func _help() -> void:
	print("""
用法：godot --headless --path . -s tools/dev/dev_time.gd -- <指令>

  status        看目前設定、虛擬時鐘偏移、存檔內的時間戳
  on [倍率]     開啟時間加速，預設 60（1 真實秒 = 60 遊戲秒）
  off           關閉時間加速（偏移保留，下次開啟沿用）
  warp 8h       把虛擬時鐘往前跳 8h（也可以寫 30m、90s、2d）
  reset         清掉虛擬時鐘與存檔，回到全新玩家（關掉加速後用這個收尾）
""")


func _status() -> void:
	var cfg := _read_config()
	print("dev_config.json")
	print("  enabled      = ", cfg.get("enabled", false))
	print("  time_scale   = ", cfg.get("time_scale", 1.0))
	print("  warp_seconds = ", cfg.get("warp_seconds", 0))

	var state := _read_state()
	print("user://dev_clock_state.json")
	print("  虛擬偏移     = %.0f 秒 (%.2f 小時)" % [
		float(state.get("offset", 0.0)), float(state.get("offset", 0.0)) / 3600.0
	])
	if float(state.get("offset", 0.0)) > 0.0:
		print("  遊戲內現在   = ", Time.get_datetime_string_from_unix_time(
			int(Time.get_unix_time_from_system() + float(state.get("offset", 0.0))), true
		))
	print("  真實現在     = ", Time.get_datetime_string_from_unix_time(
		int(Time.get_unix_time_from_system()), true
	))

	print("存檔")
	print("  savegame.dat = ", "存在" if FileAccess.file_exists("user://savegame.dat") else "不存在")
	print("  savegame.bak = ", "存在" if FileAccess.file_exists("user://savegame.bak") else "不存在")


func _set_enabled(on: bool, value: String) -> void:
	var cfg := _read_config()
	cfg["enabled"] = on
	if on:
		var scale := float(value) if not value.is_empty() else float(cfg.get("time_scale", 60.0))
		cfg["time_scale"] = clampf(scale, 1.0, 3600.0)
		if float(cfg["time_scale"]) <= 1.0:
			cfg["time_scale"] = 60.0
	_write_config(cfg)
	print("時間加速：%s，倍率 %.1f" % ["開啟" if on else "關閉", float(cfg.get("time_scale", 1.0))])
	if not on:
		print("提示：偏移仍保留。要完全回到真實時間請跑 reset（會清存檔）。")


func _warp(value: String) -> void:
	if value.is_empty():
		print("缺少時間，例如：warp 8h")
		return
	var seconds := _parse_duration(value)
	if seconds <= 0.0:
		print("看不懂的時間：", value)
		return

	var cfg := _read_config()
	cfg["enabled"] = true
	if float(cfg.get("time_scale", 1.0)) <= 1.0:
		cfg["time_scale"] = 60.0
	var current := maxf(0.0, float(cfg.get("warp_seconds", 0)))
	var total := current + seconds
	cfg["warp_seconds"] = total
	_write_config(cfg)

	print("已排定跳躍 %.0f 秒（累計 %.1f 小時）。下次啟動遊戲時生效。" % [
		seconds, total / 3600.0
	])


func _reset() -> void:
	var cfg := _read_config()
	cfg["enabled"] = false
	cfg["time_scale"] = 1.0
	cfg["warp_seconds"] = 0
	_write_config(cfg)

	var removed: PackedStringArray = []
	for path: String in ["user://dev_clock_state.json", "user://savegame.dat", "user://savegame.bak", "user://savegame.tmp"]:
		if FileAccess.file_exists(path):
			var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			if err == OK:
				removed.append(path)
			else:
				print("刪除失敗 ", path, " err=", err)
	print("已重置：時間加速關閉、虛擬時鐘歸零、存檔清除")
	if not removed.is_empty():
		print("  刪除 ", ", ".join(removed))


# ---------------------------------------------------------------------------

func _read_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {"enabled": false, "time_scale": 1.0, "warp_seconds": 0, "sim": {}}
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


func _write_config(cfg: Dictionary) -> void:
	var file := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if file == null:
		print("無法寫入 ", CONFIG_PATH)
		return
	file.store_string(JSON.stringify(cfg, "  ") + "\n")
	file.close()


func _read_state() -> Dictionary:
	const PATH := "user://dev_clock_state.json"
	if not FileAccess.file_exists(PATH):
		return {}
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


## "8h" / "30m" / "90s" / "2d" / "3600"
func _parse_duration(text: String) -> float:
	var t := text.strip_edges().to_lower()
	if t.is_empty():
		return 0.0
	var unit := t.substr(t.length() - 1)
	var number := t
	var mult := 1.0
	match unit:
		"s": mult = 1.0
		"m": mult = 60.0
		"h": mult = 3600.0
		"d": mult = 86400.0
		_: mult = 1.0
	if mult != 1.0 or unit == "s":
		number = t.substr(0, t.length() - 1)
	if not number.is_valid_float():
		return 0.0
	return maxf(0.0, number.to_float() * mult)
