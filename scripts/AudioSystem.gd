extends Node

## ============================================================================
## AudioSystem.gd — 程式合成音效（不載入任何音檔）
## 建議 Autoload 名稱：AudioSystem（放在 GameManager 之後）
##
## 為什麼不用音檔：專案規則禁止額外載入資源檔，而且 8KB 的 WAV × 8 個音效
## 在 APK/Web 裡就是白白多幾百 KB。這裡用 AudioStreamWAV 在啟動時合成一次，
## 之後播放只是重播同一份緩衝區。
##
## 音色參數全在 data/audio.json：wave（square/triangle/noise）、
## freq_start→freq_end 掃頻、duration、volume、decay（指數衰減）。
##
## 播放策略：
##   - 一人一個播放器池（max_concurrent），滿了就丟棄新音效。
##     掛機遊戲常常一瞬間爆出一堆產出，全部播會變噪音牆。
##   - 音效是「回饋」不是「內容」，所以全部 fire-and-forget，不對外發訊號。
## ============================================================================

const CONFIG_PATH: String = "res://data/audio.json"
const SETTINGS_PATH: String = "user://audio_settings.cfg"

var enabled: bool = true
var volume_scale: float = 1.0

var _streams: Dictionary = {}   ## sfx_id -> AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _mix_rate: int = 22050
var _max_concurrent: int = 6
var _loaded: bool = false


func _ready() -> void:
	_load_settings()
	_load_config()
	_build_pool()
	_connect_sources()
	_loaded = true


## 音效一律由「系統訊號」觸發，不在每個 UI 按鈕裡各寫一次 play()。
## 這樣同一件事不論是手動點、掛機結算還是離線補發，都聽得到回饋，
## 而且新增 UI 不會漏掉音效。
func _connect_sources() -> void:
	var mining := get_node_or_null("/root/MiningSystem")
	if mining != null and mining.has_signal("cell_dug"):
		mining.connect("cell_dug", func(_cells: Array) -> void: dig())

	var fishing := get_node_or_null("/root/FishingSystem")
	if fishing != null and fishing.has_signal("combo_changed"):
		# 捕魚音效綁 combo_changed 而不是 fish_shot：
		# 1) fish_shot 是「每條魚」各發一次，一網八條會疊成噪音牆；
		#    combo_changed 一次有效操作只發一次，天生就是「多魚不重複疊播」。
		# 2) combo_changed 在結算之後才發，帶的是本次連擊數，
		#    音調不會落後一級（若用 fish_shot，當下 combo 還是上一發的值）。
		# pos 非零＝這一發真的捕到魚（失敗／歸零／閒置逾時一律帶 Vector2.ZERO），
		# 因此「失敗不播放成功音效」也一併由這裡把關。
		fishing.connect("combo_changed",
			func(combo: int, _failures: int, pos: Vector2) -> void:
				if pos != Vector2.ZERO:
					catch_fish(combo))
	if fishing != null and fishing.has_signal("species_discovered"):
		fishing.connect("species_discovered", func(_a: String, _b: String, _c: String) -> void: win())

	var cooking := get_node_or_null("/root/CookingSystem")
	if cooking != null and cooking.has_signal("slot_collected"):
		cooking.connect("slot_collected", func(_i: int, _r: Dictionary) -> void: cook())

	var battle := get_node_or_null("/root/BattleSystem")
	if battle != null and battle.has_signal("battle_finished"):
		battle.connect("battle_finished", _on_battle_finished)

	var daily := get_node_or_null("/root/DailySystem")
	if daily != null and daily.has_signal("quest_completed"):
		daily.connect("quest_completed", func(_id: String, _t: String) -> void: coin())
	if daily != null and daily.has_signal("quest_claimed"):
		daily.connect("quest_claimed", func(_id: String, _r: Dictionary) -> void: claim())


func _on_battle_finished(_stage_id: String, result: Dictionary) -> void:
	if bool(result.get("cleared", false)):
		win()
	elif bool(result.get("ok", false)):
		lose()


# ============================================================================
# 設定
# ============================================================================

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	enabled = bool(cfg.get_value("audio", "enabled", true))
	volume_scale = clampf(float(cfg.get_value("audio", "volume", 1.0)), 0.0, 1.0)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "enabled", enabled)
	cfg.set_value("audio", "volume", volume_scale)
	cfg.save(SETTINGS_PATH)


func set_enabled(value: bool) -> void:
	enabled = value
	_save_settings()


func toggle() -> bool:
	set_enabled(not enabled)
	return enabled


func set_volume(value: float) -> void:
	volume_scale = clampf(value, 0.0, 1.0)
	_save_settings()


# ============================================================================
# 載入與合成
# ============================================================================

func _load_config() -> void:
	var gm := get_node_or_null("/root/GameManager")
	var config: Dictionary = {}
	if gm != null and gm.has_method("read_json_file"):
		config = gm.call("read_json_file", CONFIG_PATH) as Dictionary

	_mix_rate = clampi(int(config.get("mix_rate", 22050)), 8000, 48000)
	_max_concurrent = clampi(int(config.get("max_concurrent", 6)), 1, 16)

	var list: Variant = config.get("sfx", [])
	if typeof(list) != TYPE_ARRAY:
		return

	for item: Variant in (list as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var sfx: Dictionary = item as Dictionary
		var id := str(sfx.get("id", ""))
		if id.is_empty():
			continue
		_streams[id] = _synthesize(sfx)


## 依參數合成一段 AudioStreamWAV。
## 方波適合「點擊」、三角波適合「收成」、雜訊適合「挖掘」。
func _synthesize(sfx: Dictionary) -> AudioStreamWAV:
	var duration := clampf(_num(sfx, "duration", 0.1), 0.01, 1.0)
	var volume := clampf(_num(sfx, "volume", 0.15), 0.0, 1.0)
	var decay := maxf(0.1, _num(sfx, "decay", 2.0))
	var freq_start := maxf(20.0, _num(sfx, "freq_start", 440.0))
	var freq_end := maxf(20.0, _num(sfx, "freq_end", freq_start))
	var wave := str(sfx.get("wave", "square"))

	var frames := maxi(1, int(duration * float(_mix_rate)))
	var data := PackedByteArray()
	data.resize(frames * 2)   # 16-bit 單聲道

	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(sfx.get("id", "")))   # 固定種子 → 每次啟動音色一致

	for i in range(frames):
		var t := float(i) / float(frames)
		# 線性掃頻：頻率從 start 走到 end，聽起來像「咻」而不是單音。
		var freq := lerpf(freq_start, freq_end, t)
		phase += freq / float(_mix_rate)
		phase -= floor(phase)

		var sample := 0.0
		match wave:
			"noise":
				# 低通雜訊：把白雜訊和相位波形混一點，聽起來像砂石。
				sample = (rng.randf_range(-1.0, 1.0) * 0.7 + (phase * 2.0 - 1.0) * 0.3)
			"triangle":
				sample = 4.0 * absf(phase - 0.5) - 1.0
			_:
				sample = 1.0 if phase < 0.5 else -1.0

		# 指數衰減：起音清楚、尾音自然收掉，不會有「喀」聲。
		var env := exp(-decay * 4.0 * t) * (1.0 - t)
		var value := int(clampf(sample * env * volume, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, value)

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = _mix_rate
	stream.stereo = false
	stream.data = data
	return stream


func _build_pool() -> void:
	for i in range(_max_concurrent):
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_players.append(player)


# ============================================================================
# 播放
# ============================================================================

## 播放指定音效。找不到、靜音、或播放器全忙時安靜跳過。
func play(sfx_id: String, pitch: float = 1.0) -> void:
	if not enabled or volume_scale <= 0.0:
		return
	if not _streams.has(sfx_id):
		return

	var player := _free_player()
	if player == null:
		return

	player.stream = _streams[sfx_id]
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.volume_db = linear_to_db(maxf(0.0001, volume_scale))
	player.play()


## 找一個沒在播的播放器；全部在忙就輪替最舊的（避免完全沒聲音）。
func _free_player() -> AudioStreamPlayer:
	for player: AudioStreamPlayer in _players:
		if not player.playing:
			return player
	if _players.is_empty():
		return null
	var fallback: AudioStreamPlayer = _players[_next_player % _players.size()]
	_next_player += 1
	return fallback


func has_sfx(sfx_id: String) -> bool:
	return _streams.has(sfx_id)


func sfx_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in _streams.keys():
		out.append(str(key))
	out.sort()
	return out


# ============================================================================
# 便利方法：UI 直接呼叫這些，不必記 id 字串
# ============================================================================

func tap() -> void:
	play("tap")


func dig() -> void:
	play("dig")


## 捕魚成功：連擊越高音調越高（上限 1.6，再高會刺耳也不像同一件事）。
## combo<=0＝失敗或歸零，不播成功音效。
func catch_fish(combo: int = 0) -> void:
	if combo <= 0:
		return
	var pitch := 1.0 + minf(0.6, float(maxi(0, combo - 1)) * 0.05)
	play("catch", pitch)


func cook() -> void:
	play("cook")


func coin() -> void:
	play("coin")


func win() -> void:
	play("win")


func lose() -> void:
	play("lose")


func claim() -> void:
	play("claim")


func _num(source: Dictionary, key: String, fallback: float) -> float:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	return fallback
