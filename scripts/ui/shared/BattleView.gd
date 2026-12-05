extends Control

## ============================================================================
## BattleView.gd — 戰鬥動畫重播（純演出，不算任何數值）
##
## 為什麼要這一支：
##   戰鬥結果原本是「按下去 → 立刻跳結果摘要」，玩家看不到過程，
##   只覺得數字變了。BattleSystem 已經把每一擊寫成事件流（record_events），
##   這裡照時間重播：誰打誰、爆擊、誰倒下、剩多少血。
##
## 鐵則：
##   - 傷害／掉落／勝負全部由 BattleSystem 算好，這裡只讀 result，不重算。
##   - 不扣體力、不推進度；那些在 fight_stage() 內已完成。
##   - 沒有事件流（record_events=false）也能播：退化成「血條線性下降」。
##
## 用法：
##   var view := BattleViewScript.new()
##   view.setup(stage_name, enemy_list, result)
##   view.finished.connect(...)
##   ui_root.show_battle_view(view)
## ============================================================================

signal finished

## 整場壓縮到這個秒數區間（真打 60 秒也只看 5 秒）。
const PLAY_MIN_SECONDS: float = 2.2
const PLAY_MAX_SECONDS: float = 5.0
## 播完後停在結算橫幅的時間。
const END_HOLD: float = 0.75

const ARENA_BG := Color("#12222f")
const GROUND := Color("#1b3446")
const PLAYER_COLOR := Color("#6ee7b7")
const HP_GREEN := Color("#4ade80")
const HP_RED := Color("#ef4444")

var stage_name: String = ""
var player_max_hp: float = 1.0
var player_hp: float = 1.0
var enemies: Array[Dictionary] = []
var events: Array = []
var victory: bool = false
var duration: float = 1.0

var _sim_t: float = 0.0
var _play_t: float = 0.0
var _sim_rate: float = 1.0
var _speed: float = 1.0
var _event_index: int = 0
var _current_enemy: int = 0
var _playing: bool = false
var _done_wait: float = -1.0
var _finished: bool = false

## 顯示用的平滑血量（避免 0.02 秒一跳看起來在抖）。
var _disp_player_hp: float = 1.0
var _disp_enemy_hp: float = 1.0

var _player_shake: float = 0.0
var _enemy_shake: float = 0.0
var _crit_flash: float = 0.0
var _death_flash: float = 0.0
var _shield_flash: float = 0.0

## 飄字：{pos, vy, age, life, text, color, scale}
var _floaters: Array[Dictionary] = []
## 戰鬥戰報：最近的幾筆事件（越新越亮）。只留 6 筆，畫面只畫 4 筆。
var _log_entries: Array[Dictionary] = []

var _skip_btn: Button = null
var _speed_btn: Button = null
## 任務 6-3：底部虛擬搖桿與自動瞄準指示（只做視覺回饋，不改傷害數值）。
var _joystick_center: Vector2 = Vector2.ZERO
var _joystick_touch: Vector2 = Vector2.ZERO
var _joystick_active: bool = false
var _aim_from: Vector2 = Vector2.ZERO
var _aim_to: Vector2 = Vector2.ZERO
var _aim_visible: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# 不設 z_index：由 UIRoot 的 ModalLayer 保證在最上層。
	_build_buttons()
	set_process(true)


## 任務 6-3：由外部（或測試）餵入「現在手指在哪」。
## 傳入的手指座標是設計解析度下的絕對座標；再大於 JOYSTICK_DEAD_ZONE
## 才視為真的在拖曳，否則放開。
const JOYSTICK_RADIUS: float = 150.0
const JOYSTICK_DEAD_ZONE: float = 12.0


func set_joystick_input(offset: Vector2) -> void:
	_joystick_active = offset.length() > JOYSTICK_DEAD_ZONE
	_joystick_touch = offset.limit_length(JOYSTICK_RADIUS)
	queue_redraw()


func release_joystick_input() -> void:
	_joystick_active = false
	_joystick_touch = Vector2.ZERO
	queue_redraw()


func is_joystick_active() -> bool:
	return _joystick_active


## 任務 6-3：自動瞄準指示線。from/to 為畫面座標（設計解析度）。
func set_aim_indicator(from: Vector2, to: Vector2) -> void:
	_aim_from = from
	_aim_to = to
	_aim_visible = from.distance_to(to) > 1.0
	queue_redraw()


func clear_aim_indicator() -> void:
	_aim_visible = false
	queue_redraw()


func is_aim_shown() -> bool:
	return _aim_visible


func _build_buttons() -> void:
	_skip_btn = UIStyle.button("跳過 ▶▶", UIStyle.BG_PANEL_HI, UIStyle.TEXT_LIGHT, 26)
	_skip_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_skip_btn.offset_left = -150
	_skip_btn.offset_right = 150
	_skip_btn.offset_top = -190
	_skip_btn.offset_bottom = -110
	_skip_btn.pressed.connect(skip)
	add_child(_skip_btn)

	_speed_btn = UIStyle.button("加速 ×2", UIStyle.BG_PANEL, UIStyle.TEXT_LIGHT, 22)
	_speed_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_speed_btn.offset_left = -110
	_speed_btn.offset_right = 110
	_speed_btn.offset_top = -284
	_speed_btn.offset_bottom = -214
	_speed_btn.pressed.connect(_toggle_speed)
	add_child(_speed_btn)


## 建立動畫。enemy_list 由呼叫端用 BattleSystem.build_enemies() 準備：
## 每筆 {id, name, color, max_hp, hp}。result 是 fight_stage() 的回傳。
func setup(new_stage_name: String, enemy_list: Array, result: Dictionary) -> void:
	stage_name = new_stage_name

	var battle: Dictionary = result.get("battle", {}) as Dictionary
	victory = bool(battle.get("victory", false))
	duration = maxf(0.2, float(battle.get("duration", 1.0)))
	player_max_hp = maxf(1.0, float(battle.get("player_max_hp", 1.0)))
	player_hp = clampf(float(battle.get("player_hp", player_max_hp)), 0.0, player_max_hp)
	events = battle.get("events", []) as Array

	enemies.clear()
	for raw: Variant in enemy_list:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = raw
		var mx := maxf(1.0, float(e.get("max_hp", 1.0)))
		enemies.append({
			"name": str(e.get("name", "敵人")),
			"color": Color(str(e.get("color", "#ff8a7a"))),
			"max_hp": mx,
			"hp": mx,
		})
	if enemies.is_empty():
		enemies.append({
			"name": "敵人", "color": Color("#ff8a7a"), "max_hp": 1.0, "hp": 1.0,
		})

	# 沒有事件流時補一條假的：血條一路掉到結果值，至少「有在打」。
	if events.is_empty():
		events = _synthetic_events()

	_sim_rate = duration / clampf(duration, PLAY_MIN_SECONDS, PLAY_MAX_SECONDS)
	if _sim_rate <= 0.0:
		_sim_rate = 1.0
	_sim_t = 0.0
	_play_t = 0.0
	_event_index = 0
	_current_enemy = 0
	_disp_player_hp = player_max_hp
	_disp_enemy_hp = enemies[0]["max_hp"]
	_playing = true
	_finished = false
	_done_wait = -1.0
	_log_entries.clear()
	queue_redraw()


## 沒有逐擊事件時，用「總傷害平均分攤」造一條時間軸。
## 只為畫面存在，不代表真實戰鬥數值。
func _synthetic_events() -> Array:
	var out: Array = []
	var battle_hits := 12
	var total_dmg := 0.0
	var final_hp := 0.0
	var total_max := 0.0
	for e: Dictionary in enemies:
		total_max += float(e["max_hp"])
	# 勝利 → 全部打空；失敗 → 最後停在剩餘比例。
	if victory:
		total_dmg = total_max
	else:
		final_hp = total_max * 0.35
		total_dmg = total_max - final_hp
	for i in range(battle_hits):
		var t := duration * float(i + 1) / float(battle_hits + 1)
		var dealt := total_dmg * float(i + 1) / float(battle_hits)
		out.append({
			"t": snappedf(t, 0.01),
			"type": "player_hit",
			"enemy_index": 0,
			"damage": snappedf(total_dmg / float(battle_hits), 0.01),
			"crit": false,
			"enemy_hp": snappedf(maxf(0.0, total_max - dealt), 0.01),
		})
	return out


func is_playing() -> bool:
	return _playing and not _finished


func skip() -> void:
	if _finished:
		return
	# 一次套用到結尾，避免「跳過後血條還是滿的」。
	while _event_index < events.size():
		_apply_event(events[_event_index])
		_event_index += 1
	_disp_player_hp = player_hp
	_disp_enemy_hp = 0.0 if victory else float(enemies[mini(_current_enemy, enemies.size() - 1)]["hp"])
	# 不要立刻關掉：讓勝敗橫幅閃一下，玩家才知道「打完了」。
	_playing = false
	_done_wait = 0.45
	queue_redraw()


func _toggle_speed() -> void:
	_speed = 1.0 if _speed > 1.0 else 2.0
	if _speed_btn != null:
		_speed_btn.text = "加速 ×2" if _speed <= 1.0 else "速度 ×1"


func _finish() -> void:
	if _finished:
		return
	_finished = true
	_playing = false
	finished.emit()
	queue_free()


# ============================================================================
# 播放
# ============================================================================

func _process(delta: float) -> void:
	if _finished:
		return

	if _done_wait >= 0.0:
		_done_wait -= delta
		if _done_wait <= 0.0:
			_finish()
			return

	if _playing:
		# 任務 6-3：自動瞄準指示跟著當前目標更新（敵人倒下就自動換下一隻）。
		set_aim_indicator(_player_pos(), _enemy_pos())
		_play_t += delta * _speed
		_sim_t = minf(duration, _play_t * _sim_rate)
		while _event_index < events.size():
			var ev: Dictionary = events[_event_index] as Dictionary
			if float(ev.get("t", 0.0)) > _sim_t:
				break
			_apply_event(ev)
			_event_index += 1
		if _sim_t >= duration:
			_playing = false
			_done_wait = END_HOLD

	# 平滑血量
	_disp_player_hp = lerpf(_disp_player_hp, player_hp, clampf(delta * 10.0, 0.0, 1.0))
	var target_enemy_hp := 0.0
	if _current_enemy < enemies.size():
		target_enemy_hp = float(enemies[_current_enemy]["hp"])
	_disp_enemy_hp = lerpf(_disp_enemy_hp, target_enemy_hp, clampf(delta * 10.0, 0.0, 1.0))

	_player_shake = maxf(0.0, _player_shake - delta * 3.0)
	_enemy_shake = maxf(0.0, _enemy_shake - delta * 3.0)
	_crit_flash = maxf(0.0, _crit_flash - delta * 2.4)
	_death_flash = maxf(0.0, _death_flash - delta * 2.0)
	_shield_flash = maxf(0.0, _shield_flash - delta * 1.6)
	# 戰報淡出：用真實時間（不看倍速），否則按加速時字會一閃就沒。
	for entry: Dictionary in _log_entries:
		entry["age"] = float(entry.get("age", 0.0)) + delta

	for f: Dictionary in _floaters:
		f["age"] = float(f["age"]) + delta
		f["pos"] = (f["pos"] as Vector2) + Vector2(0, -float(f["vy"]) * delta)
	# 不用 Array.filter()：它的回傳是一般 Array，直接塞回 Array[Dictionary]
	# 會在嚴格型別檢查下報錯（Godot 4 的 typed array 不做隱式轉換）。
	var alive: Array[Dictionary] = []
	for f: Dictionary in _floaters:
		if float(f["age"]) < float(f["life"]):
			alive.append(f)
	_floaters = alive

	queue_redraw()


func _apply_event(ev: Dictionary) -> void:
	var kind := str(ev.get("type", ""))
	match kind:
		"player_hit":
			var idx := int(ev.get("enemy_index", 0))
			if idx >= 0 and idx < enemies.size():
				if idx != _current_enemy:
					_current_enemy = idx
				var e: Dictionary = enemies[idx]
				e["hp"] = clampf(float(ev.get("enemy_hp", 0.0)), 0.0, float(e["max_hp"]))
				var crit := bool(ev.get("crit", false))
				_enemy_shake = 1.0 if not crit else 1.5
				if crit:
					_crit_flash = 1.0
				var dmg := float(ev.get("damage", 0.0))
				_spawn_float("-%s" % _fmt(dmg), _enemy_pos() + Vector2(randf_range(-40, 40), -90),
					UIStyle.GOLD if crit else Color("#ffe9a8"), 1.35 if crit else 1.0, crit)
				_push_log("暴擊！造成 %s 傷害" % _fmt(dmg) if crit else "造成 %s 傷害" % _fmt(dmg),
					UIStyle.GOLD if crit else Color("#dbe7f0"))
		"enemy_hit":
			player_hp = clampf(float(ev.get("player_hp", 0.0)), 0.0, player_max_hp)
			_player_shake = 1.0
			var dmg2 := float(ev.get("damage", 0.0))
			if dmg2 > 0.0:
				_spawn_float("-%s" % _fmt(dmg2), _player_pos() + Vector2(randf_range(-40, 40), -90),
					UIStyle.CORAL, 1.0, false)
				_push_log("受到 %s 傷害" % _fmt(dmg2), UIStyle.CORAL)
			else:
				# 傷害全被護盾吃掉：畫面上不能顯示「受到 0 傷害」。
				_push_log("護盾完全抵擋", Color("#9fd4ff"))
		"shield_gain":
			# 騎士【史萊姆硬化】觸發。只影響演出：護盾不是額外血量，
			# 不改變 player_hp，也不畫進血條（那會跟結算數字矛盾）。
			_shield_flash = 1.0
			_spawn_float("護盾", _player_pos() + Vector2(0, -140), Color("#9fd4ff"), 1.2, false)
			_push_log("獲得護盾 %s" % _fmt(float(ev.get("shield", 0.0))), Color("#9fd4ff"))
		"enemy_died":
			var idx2 := int(ev.get("enemy_index", 0))
			if idx2 >= 0 and idx2 < enemies.size():
				enemies[idx2]["hp"] = 0.0
			_death_flash = 1.0
			_push_log("擊倒 %s！" % str(
				(enemies[mini(idx2, enemies.size() - 1)] as Dictionary).get("name", "敵人")),
				UIStyle.MINT)
			if idx2 + 1 < enemies.size():
				_current_enemy = idx2 + 1
				_disp_enemy_hp = float(enemies[_current_enemy]["max_hp"])
				# 不用 "NEXT" 這種英文飄字：會跟傷害數字疊在一起變成三行。
				# 改成在戰報列寫出下一個目標，血條本來就會換名字。
				_push_log("下一個目標：%s" % str(
					(enemies[_current_enemy] as Dictionary).get("name", "敵人")),
					Color("#9fd4ff"))


## 加一行戰報。同一種訊息連續重複時不重複塞（連打十下「造成 10 傷害」
## 會把整個區塊洗掉，玩家反而看不到「擊倒」這種關鍵事件）。
func _push_log(text: String, color: Color) -> void:
	if not _log_entries.is_empty():
		var last: Dictionary = _log_entries[_log_entries.size() - 1]
		if str(last.get("text", "")) == text and float(last.get("age", 0.0)) < 0.8:
			last["age"] = 0.0
			return
	_log_entries.append({"text": text, "color": color, "age": 0.0})
	while _log_entries.size() > 6:
		_log_entries.pop_front()


func _spawn_float(text: String, pos: Vector2, color: Color, scale: float, crit: bool) -> void:
	_floaters.append({
		"text": text, "pos": pos, "color": color, "scale": scale,
		"crit": crit, "vy": 150.0 if crit else 115.0,
		"age": 0.0, "life": 0.85 if crit else 0.7,
	})


func _fmt(value: float) -> String:
	if absf(value) >= 1000.0:
		return UIStyle.fmt_num(int(round(value)))
	return "%d" % int(round(value))


# ============================================================================
# 繪製
# ============================================================================

## 場地矩形：上方留給血條與戰報，下方留給按鈕。
func _arena_rect() -> Rect2:
	# 場地只佔下半：上半留給血條＋戰報。之前場地拉到 306 起，
	# 中間會空一大片，看起來像畫面沒畫完。
	var top := 700.0
	var bottom := size.y - 340.0
	return Rect2(36.0, top, size.x - 72.0, maxf(360.0, bottom - top))


## 地面線（角色腳底）。貼近場地下緣，角色才像站在地上。
func _ground_y() -> float:
	var a := _arena_rect()
	# 地面＝場地底部約 140px 的厚帶；角色站在這條帶子的上緣。
	return a.end.y - 168.0


func _player_pos() -> Vector2:
	var w := size.x
	var offset := Vector2.ZERO
	if _player_shake > 0.0:
		offset = Vector2(sin(_player_shake * 60.0) * 12.0 * _player_shake, 0)
	return Vector2(w * 0.30, _ground_y() - 210.0) + offset


func _enemy_pos() -> Vector2:
	var w := size.x
	var offset := Vector2.ZERO
	if _enemy_shake > 0.0:
		offset = Vector2(sin(_enemy_shake * 70.0) * 14.0 * _enemy_shake, 0)
	return Vector2(w * 0.70, _ground_y() - 200.0) + offset


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return

	# 全屏遮罩：戰鬥中不看後面的頁面，避免兩層資訊互相干擾。
	# 一定要完全不透明：0.96 會讓後面那一頁的標題透出來，
	# 看起來像「畫面重疊」而不是「戰鬥中」。
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0b1620"))

	var font := UIStyle.get_bold_font()
	var arena := _arena_rect()
	draw_rect(arena, ARENA_BG)
	# 地面
	var ground_y := _ground_y()
	draw_rect(Rect2(arena.position.x, ground_y, arena.size.x, arena.end.y - ground_y), GROUND)
	draw_line(Vector2(arena.position.x, ground_y), Vector2(arena.end.x, ground_y),
		Color(1, 1, 1, 0.10), 3.0)

	# 標題
	draw_string(font, Vector2(60, 92), "%s　·　戰鬥中" % stage_name,
		HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.fs(30), Color("#cfe1ee"))

	_draw_bars(w, font)
	_draw_log(w, arena)
	_draw_combatants(w)
	_draw_enemy_dots(w)

	# 勝敗橫幅
	if _done_wait >= 0.0 or _finished:
		_draw_banner(w, h, font)

	# 任務 6-3：自動瞄準指示線（在角色之上、UI 之下）
	_draw_aim_indicator()
	# 任務 6-3：底部虛擬搖桿（固定位置，摸到才亮）
	_draw_joystick()

	# 飄字
	for f: Dictionary in _floaters:
		var age := float(f["age"])
		var life := float(f["life"])
		var alpha := clampf(1.0 - age / life, 0.0, 1.0)
		var col: Color = f["color"]
		col.a = alpha
		var txt := str(f["text"])
		var fs := int(round(UIStyle.fs(40) * float(f["scale"])))
		var p: Vector2 = f["pos"]
		draw_string(UIStyle.get_bold_font(), p - Vector2(90, 0), txt,
			HORIZONTAL_ALIGNMENT_CENTER, 180, fs, col)


## 自動瞄準指示：玩家 → 目前目標的細線＋末端小圈。
## 只畫「有目標且正在自動射擊」時，避免整場畫面都是線。
func _draw_aim_indicator() -> void:
	if not _aim_visible:
		return
	draw_line(_aim_from, _aim_to, Color(1.0, 0.82, 0.4, 0.45), 3.0)
	draw_circle(_aim_to, 14.0, Color(1.0, 0.82, 0.4, 0.65))


## 底部虛擬搖桿：底座常駐（半透明），摸到才畫推桿。
## 座標固定在畫面左下角，與單指操作區一致。
func _joystick_base_pos() -> Vector2:
	var h := size.y
	return Vector2(210.0, h - 300.0)


func _draw_joystick() -> void:
	var base := _joystick_base_pos()
	draw_circle(base, JOYSTICK_RADIUS, Color(1, 1, 1, 0.06))
	draw_arc(base, JOYSTICK_RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.16), 3.0)
	if not _joystick_active:
		return
	var knob := base + _joystick_touch
	draw_line(base, knob, Color(0.43, 0.91, 0.72, 0.5), 6.0)
	draw_circle(knob, 54.0, Color(0.43, 0.91, 0.72, 0.55))


## 戰鬥戰報：最近 4 筆，越上面越舊（淡出）。
## 為什麼要有：直屏中間那一大片如果只放兩隻小史萊姆會很空，
## 而玩家其實想知道「剛剛發生了什麼」——這比裝飾線有用得多。
func _draw_log(w: float, arena: Rect2) -> void:
	if _log_entries.is_empty():
		return
	# 戰報佔用場地上方那塊空白：血條下方一路往下，行距放大才不會擠成一團。
	var base_y := 336.0
	var line_h := 62.0
	var count := mini(4, _log_entries.size())
	for i in range(count):
		var entry: Dictionary = _log_entries[_log_entries.size() - 1 - i]
		var age := float(entry.get("age", 0.0))
		var alpha := clampf(1.0 - age / 3.2, 0.0, 1.0)
		if i == 0:
			alpha = 1.0
		var col: Color = entry.get("color", UIStyle.TEXT_LIGHT)
		col.a = alpha * (1.0 if i == 0 else 0.72)
		var size_fs := UIStyle.fs(30 if i == 0 else 26)
		# 由上往下疊：最新一筆在最上面。
		draw_string(UIStyle.get_font(), Vector2(64, base_y + float(i) * line_h),
			str(entry.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, w - 128.0, size_fs, col)


func _draw_bars(w: float, font: Font) -> void:
	# 兩條血條各佔一半再扣掉中間 28px 間距：原本用 0.40 寬＋右對齊，
	# 敵方名稱會被畫面右緣切掉（實測「綠史…」）。
	var gap := 28.0
	var left := 52.0
	var bar_w := (w - left * 2.0 - gap) * 0.5
	var right := left + bar_w + gap
	var y := 214.0

	# 我方
	draw_string(font, Vector2(left, y - 14), "我方　Lv.%d" % _player_level(),
		HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.fs(22), Color("#cfe1ee"))
	_draw_hp_bar(Rect2(left, y, bar_w, 34), _disp_player_hp, player_max_hp, HP_GREEN)
	draw_string(UIStyle.get_font(), Vector2(left, y + 64),
		"%s / %s" % [_fmt(_disp_player_hp), _fmt(player_max_hp)],
		HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.fs(20), Color("#9fb6c8"))

	# 敵方（只畫當前目標）
	var enemy: Dictionary = enemies[mini(_current_enemy, enemies.size() - 1)]
	var max_hp := float(enemy["max_hp"])
	var name := str(enemy.get("name", "敵人"))
	var remain := 0
	for e: Dictionary in enemies:
		if float(e.get("hp", 0.0)) > 0.0:
			remain += 1
	var title := name if remain <= 1 else "%s（剩 %d）" % [name, remain]
	# 右對齊一定要給「寬度」與「左邊界」：給右邊界當 x 會整段畫到畫面外。
	draw_string(font, Vector2(right, y - 14), title,
		HORIZONTAL_ALIGNMENT_RIGHT, bar_w, UIStyle.fs(22), Color("#ffd9d2"))
	_draw_hp_bar(Rect2(right, y, bar_w, 34), _disp_enemy_hp, max_hp, HP_RED)
	draw_string(UIStyle.get_font(), Vector2(right, y + 64),
		"%s / %s" % [_fmt(_disp_enemy_hp), _fmt(max_hp)],
		HORIZONTAL_ALIGNMENT_RIGHT, bar_w, UIStyle.fs(20), Color("#9fb6c8"))


func _draw_hp_bar(rect: Rect2, value: float, maximum: float, fill: Color) -> void:
	draw_rect(rect, Color(1, 1, 1, 0.10))
	var ratio := clampf(value / maxf(1.0, maximum), 0.0, 1.0)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * ratio, rect.size.y)), fill)
	draw_rect(rect, Color(1, 1, 1, 0.18), false, 2.0)


func _player_level() -> int:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime == null:
		return 1
	return int(slime.get("level"))


func _draw_combatants(_w: float) -> void:
	var ppos := _player_pos()
	_draw_slime(ppos, 205.0 * _body_scale(), PLAYER_COLOR, true)
	if _player_shake > 0.0:
		draw_circle(ppos, 238.0, Color(1, 0.3, 0.25, 0.18 * _player_shake))
	# 護盾環：只在剛獲得護盾時閃一下，代表盾有在運作，但不會被誤讀成血量。
	if _shield_flash > 0.0:
		draw_arc(ppos, 232.0 + 42.0 * (1.0 - _shield_flash), 0.0, TAU, 64,
			Color(0.62, 0.83, 1.0, 0.8 * _shield_flash), 8.0)

	var epos := _enemy_pos()
	var enemy: Dictionary = enemies[mini(_current_enemy, enemies.size() - 1)]
	var ecolor: Color = enemy["color"]
	var dead := float(enemy.get("hp", 1.0)) <= 0.0
	ecolor.a = 0.25 if dead else 1.0
	_draw_slime(epos, 195.0, ecolor, false)
	if _enemy_shake > 0.0:
		draw_circle(epos, 238.0, Color(1, 0.9, 0.5, 0.20 * _enemy_shake))
	if _crit_flash > 0.0:
		draw_arc(epos, 220.0 + 36.0 * (1.0 - _crit_flash), 0.0, TAU, 48,
			Color(1, 0.82, 0.4, 0.75 * _crit_flash), 7.0)
	if _death_flash > 0.0:
		draw_circle(epos, 260.0 * (1.2 - _death_flash), Color(1, 1, 1, 0.25 * _death_flash))

	draw_ellipse_shadow(ppos + Vector2(0, 204), 192.0)
	draw_ellipse_shadow(epos + Vector2(0, 194), 184.0)

	# VS
	var gy := _ground_y()
	# VS 放「兩顆頭中間的縫」：跟身體同高會被史萊姆蓋掉看不見。
	draw_string(UIStyle.get_bold_font(), Vector2(size.x * 0.5 - 34.0, gy - 320.0), "VS",
		HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.fs(40), Color(1, 1, 1, 0.18))


## 敵人小點：畫在場地底部、角色腳下，表示「這關還有幾隻」。
func _draw_enemy_dots(w: float) -> void:
	if enemies.size() <= 1:
		return
	var spacing := 34.0
	var total_w := float(enemies.size() - 1) * spacing
	var start := Vector2(w * 0.5 - total_w * 0.5, _arena_rect().end.y - 26.0)
	for i in range(enemies.size()):
		var e: Dictionary = enemies[i]
		var c: Color = e["color"]
		if float(e.get("hp", 0.0)) <= 0.0:
			c = Color(c, 0.20)
		elif i == _current_enemy:
			c = Color("#ffffff")
		draw_circle(start + Vector2(float(i) * spacing, 0), 9.0, c)


## 橢圓陰影：用扁圓的圓形近似（draw_circle 沒有橢圓，畫多層即可）。
func draw_ellipse_shadow(center: Vector2, radius: float) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, 0.22))
	draw_circle(Vector2.ZERO, radius, Color(0, 0, 0, 0.30))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _body_scale() -> float:
	var slime := get_node_or_null("/root/SlimeLevelSystem")
	if slime != null and slime.has_method("get_body_scale"):
		return clampf(float(slime.call("get_body_scale")), 1.0, 1.25)
	return 1.0


## 跟 BattleCarousel 同一套畫法（單一封閉曲線，避免自相交被填成怪形狀）。
func _draw_slime(center: Vector2, radius: float, color: Color, facing_right: bool) -> void:
	var points := PackedVector2Array()
	var segments := 36
	for i in range(segments):
		var a := float(i) / float(segments) * TAU
		var dx := cos(a)
		var dy := sin(a)
		var taper := 1.0
		if dy < 0.0:
			taper = 1.0 - 0.34 * pow(absf(dx), 0.85)
		points.append(center + Vector2(dx * radius * taper, dy * radius))
	draw_colored_polygon(points, color)

	var eye_dx := radius * 0.26
	var eye_y := center.y - radius * 0.06
	var eye_r := maxf(2.0, radius * 0.075)
	var dir := 1.0 if facing_right else -1.0
	draw_circle(Vector2(center.x - eye_dx + dir * 4.0, eye_y), eye_r, Color("#1f2d3a"))
	draw_circle(Vector2(center.x + eye_dx + dir * 4.0, eye_y), eye_r, Color("#1f2d3a"))
	draw_circle(center + Vector2(-radius * 0.32, -radius * 0.40),
		maxf(3.0, radius * 0.13), Color(1, 1, 1, 0.22))


func _draw_banner(w: float, h: float, font: Font) -> void:
	var text := "勝利！" if victory else "挑戰失敗"
	var col := UIStyle.MINT if victory else UIStyle.CORAL
	draw_rect(Rect2(0, h * 0.36, w, 190), Color(0, 0, 0, 0.55))
	draw_string(font, Vector2(0, h * 0.36 + 130), text,
		HORIZONTAL_ALIGNMENT_CENTER, w, UIStyle.fs(72), col)
