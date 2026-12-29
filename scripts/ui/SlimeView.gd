class_name SlimeView
extends Control

## ============================================================================
## SlimeView.gd — 程序化繪製的史萊姆
##
## 為什麼用 _draw() 而不是 Sprite2D：這階段沒有美術資源，用程式畫出可辨識的
## 史萊姆輪廓，UI 版面與互動就能先驗證。之後換成 AnimatedSprite2D 時，
## 只要把這支換掉，外部 API（set_cosmetics / play_bounce）不變。
## ============================================================================

var body_color: Color = Color("#6ee7b7")
var headwear_id: String = ""
var expression_id: String = ""

## 體型成長倍率（SlimeLevelSystem.get_body_scale()）：1.0 = 原始大小。
## 只用來放大「身體半徑」，不動物件本身的 Control 尺寸，版面才不會跳動。
var body_scale: float = 1.0
## 版面用的基準半徑（px）。>0 時完全取代「依控制項尺寸推算」的算法，
## 讓 SlimeView 可以鋪滿整個畫面而不會被 min(w,h)*0.3 綁死。
var base_radius_px: float = 0.0
## body 中心在控制項內的相對位置（0..1）。全螢幕模式會往下調。
var center_ratio: Vector2 = Vector2(0.5, 0.58)
## 進階外觀特徵（大突破解鎖）：aura / crown。
var look_ids: Array[String] = []

var _bounce_t: float = 0.0
var _bounce_strength: float = 0.0
var _blink_t: float = 0.0
var _next_blink: float = 3.0

## 體內食物演出（進食回饋）。-1 = 沒東西在消化。
## 規格見 docs/DIGEST_TREATMENT_SPEC.md：只縮小、不淡出，色相全程不動。
var _food_color: Color = Color.WHITE
var _food_t: float = -1.0
var _burst: bool = false
## 食物在嘴裡待幾秒才開始縮（吞下去的那一拍）。
const FOOD_SWALLOW_DELAY: float = 0.18
## 從「進嘴」到「完全消失」的總時長。
const FOOD_DIGEST_TIME: float = 1.35

## 體內食物動畫暫時關閉（owner 2026-12-25：先只做咀嚼與粒子）。
## 程式碼保留、不刪，之後要把食物畫回體內只需改這一個常數。
const SHOW_FOOD_IN_BODY: bool = false

## 咀嚼演出：嘴巴開合 + 嘴邊粒子。-1 = 沒在吃。
var _chew_t: float = -1.0
var _chew_dur: float = 1.0
var _chew_color: Color = Color.WHITE
## 粒子池。每個元素是 Dictionary：p / v / life / max / r / col
var _eat_sparks: Array[Dictionary] = []
const CHEW_SINGLE_DUR: float = 1.0
const CHEW_BURST_DUR: float = 1.5
const CHEW_CYCLES: float = 3.0

## ===== 型變動作（docs/PLAN_deform_v1.md，owner 2026-12-25 定案施工）=====
## 設計原則：底層呼吸永不停；動作只是「加法／獨占層」，用節點 scale /
## rotation / position 表達，結束後一律回到 identity，不留下殘值。
## 不使用序列圖 —— 序列圖無法中途接回呼吸（規格 §5）。
enum Act { NONE, ABSORB, TENTACLE, POUNCE, CRAWL, FLEE }

## 觸手／撲食可及距離（身寬倍數）。
## 身體縮到 0.14 舞台寬之後，1.2W 只剩 181px（看起來手短），
## 依 owner 2026-12-29 指示先試 2.0W。
const ARM_REACH: float = 2.0
## 暴風吸入半徑（身寬倍數，owner 選 A：一次吸光）。
const STORM_REACH: float = 2.5
## 身寬 ÷ 控制項寬。_draw 內 radius = 白舞台寬 * 0.14，故身寬 ≈ 0.28 寬。
const BODY_RATIO: float = 0.62

## ===== 2.5D 景深（PLAN_slime_2_5d）=====
## 只有「繪圖」做透視；物理仍在矩形地面，所以四邊反彈一行都不用改。
## 畫面上看到的梯形，就是矩形被這條縮放壓出來的結果。
const Z_HORIZON_Y: float = 0.42      ## 地平線 = 舞台高 42%
const Z_SCALE_FAR: float = 0.62      ## z=0（最遠）縮放
const Z_SCALE_NEAR: float = 1.10     ## z=1（最近）縮放

var _act: int = Act.NONE
var _act_t: float = 0.0
var _act_dur: float = 1.0
## 相對 Control 原點的累積位移（真實位移，owner 定案）。
var _deform_offset: Vector2 = Vector2.ZERO
var _to_pos: Vector2 = Vector2.ZERO
## 跳躍期間的額外垂直抬升（不計入軟牆）。
var _air_lift: float = 0.0
var _lean_dir: float = 1.0
var _deform_scale: Vector2 = Vector2.ONE
## 撞擊形變（owner 2026-12-29「撞擊要有流暢動畫」）：
## 不再「碰撞當下直接設最大值」（那讀起來是抽格），改成一段有腳本的動畫：
##   0 .. IMPACT_IN ：smoothstep 0 → 1（慢壓進去，頭尾速度都是 0）
##   t > IMPACT_IN  ：e^(-d·v)·(cos(wv) + d/w·sin(wv))，回彈 → 負值過衝 → 收乾。
## 這條回彈式在 v=0 時「值=1、斜率=0」，跟壓進段的尾端完全接得上，
## 不會像 3f6e959 那版在 t=IMPACT_IN 出現速度斷點（肉眼就是一下頓）。
var _impact_t: float = -1.0
## 這一下撞多兇（0..1），決定整段最大壓扁幅度。
var _impact_amp: float = 0.0
## 1 = 水平撞擊（左右牆，壓扁寬度）；0 = 垂直撞擊（地面/後牆，壓扁高度）。
var _impact_flat: float = 0.0
## 撞擊形變的目標平面方向（水平撞擊時用來判斷從哪邊被壓）。
var _impact_axis: Vector2 = Vector2.RIGHT
## 本幀的撞擊形變量（_draw 算一次，眼睛/配件共用同一份，避免各自重算不同步）。
var _impact_now: float = 0.0
## 本幀撞擊換算出來的寬/高比例（1 = 不變形）。觸手與配件都吃這一份。
var _imp_w: float = 1.0
var _imp_h: float = 1.0
## 配件（硬質）專用的延遲形變量：慢慢追上 _impact_now，只吃 ACCESSORY_DEFORM_K。
var _acc_impact: float = 0.0
## 五官的形變比例（1 = 不變形）。由 _draw 依身體胖瘦比算，限制在 IMPACT_EYE_K 內。
var _face_sx: float = 1.0
var _face_sy: float = 1.0
## 身體本幀的垂直縮放（含呼吸/撞擊），配件要據此貼在「現在真正的頭頂」上。
var _body_sy: float = 1.0
var _body_sx: float = 1.0
## 觸手自己的形變（軟組織）：跟著撞擊壓扁，但晚幾幀追上，
## 才不會「身體已經回彈、觸手還硬梆梆」或反過來兩邊打架。
var _tent_sx: float = 1.0
var _tent_sy: float = 1.0
## 戳身體的次數：每兩下伸一次觸手，讓沒有食物的情況下也看得到觸手。
var _poke_n: int = 0
var _field: Rect2 = Rect2()
var _field_ready: bool = false
var _wall_hit: float = 0.0

## ===== 2.5D 物理（claw.js 定案參數，數值不可改）=====
## heightZ = 離地高度（px，往上為正）；ground = 地面平面上的位移（相對 base center）。
const GRAVITY_Z: float = 1800.0
# 上下框斜向反彈；落地及左右牆物理保持原值。
const CEILING_EXTRA_RADIUS: float = 0.32 # 既有邊界已含 1R，額外預留拉伸空間
const SCREEN_EDGE_REST: float = 0.75
const SCREEN_EDGE_ANGLE_MIN: float = 20.0
const SCREEN_EDGE_ANGLE_MAX: float = 35.0
const SCREEN_EDGE_MIN_NORMAL: float = 50.0
const SCREEN_EDGE_MIN_SPEED: float = 220.0
const CEILING_SQUASH: float = 0.16
const CEILING_VISUAL_DUR: float = 0.18
var _ceiling_visual_t: float = 0.0
const WALL_REST: float = 0.87
const FLOOR_REST: float = 0.59
const MAX_STUN: float = 1.3
const EARLY_DIZZY_SPEED: float = 220.0
const LIGHT_THRESH: float = 610.0 # owner 圖五即時調校值
const HEAVY_THRESH: float = 1200.0
const LIGHT_STUN_ADD: float = 0.35
const HEAVY_STUN_ADD: float = 0.60
const MAX_LAUNCH: float = 2400.0
## 落地偏折（owner 2026-12-29）：每次觸地反彈時，把平面速度整體旋轉這個固定角度。
## 刻意用「常數」而非隨機：方向永遠一致、大小永遠一樣 → 彈跳是可預測的單向漂移。
## 設 0.0 即回到完全純慣性（零偏折）。
const FLOOR_DEFLECT_DEG: float = 0.0 # owner 圖五：完全保留慣性方向
## ===== 撞擊形變動畫（owner 2026-12-29）=====
## 【總開關】false = 完全關掉撞擊形變，回到單純呼吸/自主動作，
## 不必 revert：出問題先把這個改 false 再 push，畫面立刻回到安全狀態。
const IMPACT_ANIM_ON: bool = true
## 壓進去花多久（秒）。太短＝抽格，太長＝軟腳；0.075 讀起來剛好。
const IMPACT_IN: float = 0.075
## 回彈衰減率（1/s）：越大收得越快。
const IMPACT_DECAY: float = 9.5
## 回彈角頻率（rad/s）：≈22 → 0.29 秒一個來回（一次回彈 + 一次過衝）。
const IMPACT_FREQ: float = 22.0
## 動畫總長（秒）；超過就歸零，不再計算。
const IMPACT_DUR: float = 0.46
## 最大壓扁幅度（乘在 1.0 上）。落地/撞牆都吃這個上限。
const IMPACT_SQUASH_MAX: float = 0.28
## 眼睛吃多少撞擊形變（owner：眼睛表情要跟著一起變形）。
const IMPACT_EYE_K: float = 0.85
## 硬質配件（帽子/眼鏡）只吃 20~30% 形變，且跟隨有延遲 → 讀成「戴在頭上的硬物」。
const ACCESSORY_DEFORM_K: float = 0.26
const ACCESSORY_LAG: float = 16.0
const DRAG_SAMPLE_AGE_MS: int = 110
const SHADOW_H_REF: float = 360.0

## 手感可調：1.0 為亂丟原型基準；滑桿只在 owner 主動調整時改變倍率。
var throw_speed_mult: float = 1.0
var bounce_mult: float = 1.0
## 體型倍率：0.58 ≈ 對照圖紅色圓大小（owner 2026-12-29 指定）。
var body_size_mult: float = 0.55

## 反彈倍率換算：mult=1 用原值；>1 把「損失」等比減半再放大，
## 讓牆壁回彈會更飽、不會直接變成 1.0 的完全彈性。
func _wall_rest() -> float:
	var m := maxf(0.1, bounce_mult)
	var loss := 1.0 - WALL_REST
	return clampf(1.0 - loss * 2.0 / (m + 1.0), 0.0, 1.0)


func _floor_rest() -> float:
	var m := maxf(0.1, bounce_mult)
	var loss := 1.0 - FLOOR_REST
	return clampf(1.0 - loss * 2.0 / (m + 1.0), 0.0, 1.0)

var _height_z: float = 0.0
var _vz: float = 0.0
var _ground: Vector2 = Vector2.ZERO
var _vx: float = 0.0
var _vy: float = 0.0
var _air_mode: bool = false
var _wall_count: int = 0
var _pending_stun: float = 0.0
var _stun_left: float = 0.0
var _recover_t: float = 0.0
var _hit_flash: float = 0.0
## 反胃（暗黑料理）：剩餘秒數 / 總時長。這是硬直，期間不進食也不被打斷。
var _sick_left: float = 0.0
var _sick_total: float = 0.0
## 這一口是暗黑料理：嚼完才演噁心，不要在吞的瞬間切掉咀嚼。
var _dark_bite_pending: bool = false
var _sick_bub_t: float = 0.0
## 撞牆撞擊環（claw.js spawnImpactRing 對應）。
var _impact_rings: Array[Dictionary] = []
var _drag_samples: Array = []
var _dragging: bool = false
var _drag_press_pos: Vector2 = Vector2.ZERO
var _drag_ground_start: Vector2 = Vector2.ZERO
var _drag_height_start: float = 0.0

## 拋飛 HTML 視覺層：原型每幀一次，固定 60 Hz；與亂丟的 px/s 物理獨立。
const THROW_FX_STEP: float = 1.0 / 60.0
const THROW_MAX_STRETCH: float = 0.45
const THROW_LAND_SQUASH: float = 0.42
# 亂丟原型 speed > 90 才視作有力甩出；慢放使用現有高度自然落下。
const THROW_RELEASE_MIN_SPEED: float = 90.0
const THROW_SPRING_K: float = 0.18
const THROW_SPRING_DAMP: float = 0.78
var _throw_scale_y: float = 1.0
var _throw_scale_vel: float = 0.0
var _throw_target_y: float = 1.0
var _throw_land_hold: int = 0
var _throw_fx_accum: float = 0.0
var _throw_trail: Array[Dictionary] = []
var _throw_drops: Array[Dictionary] = []
var _throw_fx_rng: RandomNumberGenerator = RandomNumberGenerator.new()

# 抓取專用視覺：獨立於已驗收的 2.5D 物理／放手速度。
const GRIP_HANG_STRETCH: float = 0.12
const GRIP_BEND_MAX: float = 0.72 # 下端位移，相對身體 R
const GRIP_SPEED_REF: float = 1200.0 # px/s，視覺飽和速度
const GRIP_MESH_ROWS: int = 18
var _grip_offset: Vector2 = Vector2.ZERO
var _grip_mix: float = 0.0
var _grip_bend: float = 0.0
var _grip_bend_vel: float = 0.0
var _grip_render_mix: float = 0.0
var _grip_render_origin: Vector2 = Vector2.ZERO
var _grip_render_radius: float = 0.0
var _grip_render_top: float = 0.0
var _grip_render_bottom: float = 1.0
var _grip_mesh: ArrayMesh
## 只有「龍捲風吸食」才會進入消化鎖（含冷卻）。
var _digest_lock: float = 0.0
const STORM_DIGEST_TIME: float = 1.8
var _tentacle_k: float = 0.0
var _tentacle_aim: Vector2 = Vector2.RIGHT
var _tentacle_side: float = 1.0
var _crawl_phase: float = 0.0
var _crawl_dir: Vector2 = Vector2.RIGHT
var _crawl_speed: float = 460.0
var _crawl_phase_rate: float = 1.15
var _crawl_from: Vector2 = Vector2.ZERO
var _flee_segs: Array[Dictionary] = []
var _flee_i: int = 0
var _flee_seg_t: float = 0.0
var _pending_target: Vector2 = Vector2.ZERO
var _has_pending: bool = false
var _pending_color: Color = Color.WHITE
## 場上的食物（任意丟，owner 定案）：local 座標的落地點 + 顏色。
## 用 SlimeView 自己畫，不另外開節點——食物與史萊姆必須共用同一套座標，
## 否則觸手/嘴的判定點會和看到的圖差一格。
var _drops: Array[Dictionary] = []
var _drop_cd: float = 0.0
var _storm_hold: float = 0.0
var _storm_last_count: int = 0
## 吸入風暴定案（《史萊姆測試完成1》）：4 顆食物在場上撐 2 秒即觸發，
## 觸發後進冷卻，冷卻中不再累積，也不會卡住一般捕食。
const STORM_TRIGGER_COUNT: int = 4
const STORM_HOLD_TIME: float = 2.0
const STORM_COOLDOWN: float = 4.0
var _storm_cd: float = 0.0
## 吸入風暴演出：吸完的氣泡往上飄，消化鎖結束時再補一圈「打嗝」泡泡。
## 純視覺，不參與物理，也不碰 triangulation。
var _storm_fx: Array[Dictionary] = []
var _storm_digest_active: bool = false
## 風暴吸到暗黑料理時，等消化鎖結束才演噁心（owner：吃光才作噁心）。
var _storm_dark_pending: bool = false
const STORM_BUBBLE_LIFE: float = 1.1
## 消化收尾的「滿足表情」短脈衝：只覆寫嘴巴開口量，不動 expression_id。
var _storm_face_t: float = -1.0
var _steam_t: float = 0.0
const STORM_FACE_TIME: float = 0.6
## 最近一次 _draw 算出的身體半徑。粒子在 _start_chew 時就要用，
## 但那個時機拿不到 radius（它是 _draw 的區域變數），所以暫存。
var _draw_radius: float = 0.0
## 11 色身體貼圖（assets/body/body_<key>.png，由 art/out 512 化）。
## 造型以貼圖為準，程式只在沒有貼圖時退回多邊形，避免「有圖卻畫成色塊」。
## 11 色身體色票（2026-12-29 由 assets/body/body_*.png 實採）。
## main = 主體色、band = 內圈亮帶（同時是觸手色來源）、rim = 外描邊。
## 由 tools/slime_body_pipeline.py 產生貼圖時同步量測；換色時兩個檔案一起改。
const BODY_PALETTE: Dictionary = {
	"blue": {"main": "#77DDFF", "band": "#C9F7FF", "rim": "#00649B", "tent": "#47CFF7", "core": "#00AAD9"},
	"cyan": {"main": "#65E3EF", "band": "#C5FAFD", "rim": "#006C8F", "tent": "#0FD6E5", "core": "#00B2C4"},
	"teal": {"main": "#76E5C8", "band": "#CBFAE9", "rim": "#00736B", "tent": "#43D8B7", "core": "#00B591"},
	"green": {"main": "#8CE78B", "band": "#D4FBCD", "rim": "#007830", "tent": "#69DA6B", "core": "#19B72C"},
	"lime": {"main": "#BFE04D", "band": "#E9F7B8", "rim": "#187900", "tent": "#ACD100", "core": "#86AC00"},
	"yellow": {"main": "#F6CF5C", "band": "#FFEEBE", "rim": "#7F7100", "tent": "#ECBC00", "core": "#CA9300"},
	"orange": {"main": "#FFB27E", "band": "#FFE2CB", "rim": "#983F00", "tent": "#F89D5D", "core": "#DA7317"},
	"red": {"main": "#FFA6B1", "band": "#FFDDE3", "rim": "#A6241D", "tent": "#F8909E", "core": "#DA6478"},
	"pink": {"main": "#F7B7E3", "band": "#FFE4FA", "rim": "#8E4266", "tent": "#EDA2D6", "core": "#CC77B4"},
	"magenta": {"main": "#F8A9FF", "band": "#FFDFFF", "rim": "#991798", "tent": "#EF91F8", "core": "#CF62DA"},
	"purple": {"main": "#CAC8FF", "band": "#EAECFF", "rim": "#6C5494", "tent": "#B9B6F7", "core": "#948FD8"},
}
## 觸手是三層管（owner 2026-12-29 手繪剖面實測）：
##   深框 rim → 亮帶 tent → 深芯 core → 亮帶 tent → 深框 rim
## blue 實測 #005590 / #5DCBF7 / #08ACEB。
## tent = main 在 OKLCH 乘 L0.94/C1.20；core = 乘 L0.80/C1.40。
## 11 色共用同一組位移，不逐色手調（見 art/slime_body/palette.json）。
const TENTACLE_BAND_MIX: float = 0.0
## 內芯寬度（膠囊半寬的倍數）：0.42 讓兩側亮帶各留約 29%。
## 內芯半寬比例：owner 手繪剖面 亮帶24／芯17／亮帶24（%全寬）→ 芯半寬 0.35。
const TENTACLE_CORE_K: float = 0.35
## 觸手外側描邊寬度（相對半徑）：貼圖描邊 10px / 759W = 0.0132W = 0.0264R。
const TENTACLE_RIM_K: float = 0.026
## 描邊不再漸細：owner 2026-12-29 要求「把邊框延伸出去」。
## 整條膠囊畫等寬 rim，埋進身體的那段由貼圖覆蓋，露出的部分
## 會與貼圖自帶的外框接在同一點上，讀成同一個框延伸出來。
const TENTACLE_RIM_TAPER: float = 0.0
## 可見寬 ÷ 可見高（新母圖 bbox 759 x 579）。
const BODY_VIS_HW: float = 579.0 / 759.0
## 可見下緣在 1024 畫布的位置（1008 / 1024）。
const BODY_BOTTOM_FRAC: float = 1008.0 / 1024.0

const BODY_KEYS: Array[String] = ["blue", "cyan", "teal", "green", "lime",
	"yellow", "orange", "red", "pink", "magenta", "purple"]
var _body_key: String = "blue"
var _body_tex: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(420, 420)
	set_process(true)


## ===== 互動層：拖曳拋投 + 點擊空處餵食 =====
## 底部快捷列已移除（改回既有黃色圓點食物儲藏庫），SlimeView 只負責輸入。
## _input 在 GUI 控制項之前收到事件，HUD／面板不會把拖曳吞掉；
## 速度採樣沿用 _drag_samples 的 110ms 視窗，撞牆暈眩走既有兩段式累計。
const CLICK_DEADZONE: float = 6.0
const TAP_MS: int = 400
var _press_local: Vector2 = Vector2.ZERO
var _press_ms: int = 0
var _drag_moved: bool = false
var _press_body: bool = false


func _body_local_center() -> Vector2:
	return Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset - Vector2(0.0, _height_z)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var rect := get_global_rect()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if not rect.has_point(mb.position):
				return
			_press_local = mb.position - rect.position
			_press_ms = Time.get_ticks_msec()
			_drag_moved = false
			_press_body = _press_local.distance_to(_body_local_center()) < _body_radius() * 1.45
			if _press_body:
				drag_begin(_press_local)
			return
		# 放開
		if _dragging:
			# 收入放手點及時間；停住手指後放開不可沿用先前甩動的速度。
			drag_move(mb.position - rect.position)
			drag_end()
			get_viewport().set_input_as_handled()
			return
		if _press_body and not _drag_moved and Time.get_ticks_msec() - _press_ms <= TAP_MS:
			play_bounce(0.6)
			# 戳身體看不到觸手（沒有食物就不會捕食）：每 3 下伸一次觸手打招呼。
			# 平常 owner 說觸手看不到沒關係，但總得有條路能驗證觸手形變，
			# 這條路是「玩家自己戳出來的」，不會在待機時亂伸。
			_poke_n += 1
			if _poke_n % 3 == 0 and _act == Act.NONE and not is_busy_2d():
				var r0 := _body_radius() * 2.0
				var side := 1.0 if randf() < 0.5 else -1.0
				_start_tentacle(global_position + _body_local_center() + Vector2(r0 * side, r0 * 0.15),
					Color(_body_pal(_body_key)["main"]))
			return
		# owner 2026-12-29：點空白處不要有反應（只有點在身體附近才算逗弄）。
		# 丟食物一律走金色食物球 → 庫存頁，避免同一畫面上兩套投餵方式。
		if not _press_body and Time.get_ticks_msec() - _press_ms <= TAP_MS:
			if not _stage_light:
				_drop_at(_press_local)
		return
	if event is InputEventMouseMotion:
		if not _dragging:
			return
		var mm := event as InputEventMouseMotion
		var local := mm.position - rect.position
		if local.distance_to(_press_local) > CLICK_DEADZONE:
			_drag_moved = true
		drag_move(local)


## 點擊空處：丟一顆食物；落在面板／身體上則往外推開，確保一定吃得到。
func _drop_at(local: Vector2) -> void:
	var r := _body_radius()
	var lo := Vector2(r * 0.5, r * 0.5)
	var hi := Vector2(size.x - r * 0.5, size.y - r * 0.5)
	var p := Vector2(clampf(local.x, lo.x, hi.x), clampf(local.y, lo.y, hi.y))
	var body := _body_local_center()
	if p.distance_to(body) < r * 1.5:
		var dir := (p - body)
		if dir.length() < 1.0:
			dir = Vector2(1.0, 0.0)
		p = body + dir.normalized() * r * 2.0
		p = Vector2(clampf(p.x, lo.x, hi.x), clampf(p.y, lo.y, hi.y))
	# 還沒有真實料理資料時，先輪流用三種替代品（草莓／杯子蛋糕／柳橙）。
	var kinds := ["berry", "cupcake", "orange"]
	var cols := [Color("#e8506b"), Color("#e8b978"), Color("#f59a3c")]
	var idx := randi() % kinds.size()
	drop_food(p, cols[idx], 1, "", kinds[idx])


func _process(delta: float) -> void:
	# 待機呼吸感：讓畫面不至於完全靜止。
	_bounce_t += delta
	_bounce_strength = lerpf(_bounce_strength, 0.0, delta * 6.0)

	# 撞擊形變：只推進「動畫時鐘」，形變量由 _impact_amt() 依時間算出來，
	# 物理負責碰撞、這裡只負責「看起來軟」，兩邊不互相拉扯。
	if _impact_t >= 0.0:
		_impact_t += delta
		if _impact_t >= IMPACT_DUR:
			_impact_t = -1.0
			_impact_amp = 0.0
	# 配件延遲：硬物不會跟膠體同一瞬間被壓，用一階低通晚幾幀追上。
	var acc_target := _impact_now * ACCESSORY_DEFORM_K
	_acc_impact = lerpf(_acc_impact, acc_target, clampf(delta * ACCESSORY_LAG, 0.0, 1.0))
	# 觸手：一樣吃撞擊形變，但跟隨常數再慢一點（軟組織有自己的慣性）。
	_tent_sx = lerpf(_tent_sx, 1.0 + (_imp_w - 1.0) * 0.75, clampf(delta * 11.0, 0.0, 1.0))
	_tent_sy = lerpf(_tent_sy, 1.0 + (_imp_h - 1.0) * 0.75, clampf(delta * 11.0, 0.0, 1.0))

	_next_blink -= delta
	if _next_blink <= 0.0:
		_blink_t = 0.12
		_next_blink = randf_range(2.5, 5.5)

	if _blink_t > 0.0:
		_blink_t -= delta

	if _food_t >= 0.0:
		_food_t += delta
		if _food_t >= FOOD_SWALLOW_DELAY + FOOD_DIGEST_TIME:
			_food_t = -1.0
			_burst = false

	if _chew_t >= 0.0:
		_chew_t += delta
		if _chew_t >= _chew_dur:
			_chew_t = -1.0
			# 吃到暗黑料理：嚼完才噁心（一般進食路徑）。
			if _dark_bite_pending:
				_dark_bite_pending = false
				start_nausea(2.2)

	if _storm_face_t >= 0.0:
		_storm_face_t += delta
		if _storm_face_t >= STORM_FACE_TIME:
			_storm_face_t = -1.0

	_advance_eat_sparks(delta)
	_advance_storm_fx(delta)
	_tick_physics(delta)
	_tick_throw_fx(delta)
	_tick_act(delta)
	_tick_drops(delta)

	queue_redraw()


## 場上食物推進 + 自動捕食（規格 §3）。
## 暴風吸入沿用 2026-12-22 定案：≥12 個且 5 秒內數量沒下降 → 一次吸光。
func _tick_drops(delta: float) -> void:
	if _drop_cd > 0.0:
		_drop_cd -= delta
	if _storm_cd > 0.0:
		_storm_cd = maxf(0.0, _storm_cd - delta)
	for d in _drops:
		d["t"] = float(d["t"]) + delta

	if _drops.is_empty():
		_storm_hold = 0.0
		_storm_last_count = 0
		return

	# 暴風吸入計時（亂跑/演出中不推進，避免「吸到一半被嚇」）。
	if _act == Act.NONE:
		if _drops.size() != _storm_last_count:
			_storm_last_count = _drops.size()
			_storm_hold = 0.0
		if _drops.size() >= STORM_TRIGGER_COUNT and _storm_cd <= 0.0:
			_storm_hold += delta
			# 醞釀期間把食物往中心牽引（視覺上「被吸住」），越接近觸發拉得越快。
			_pull_drops_to_center(delta, clampf(_storm_hold / STORM_HOLD_TIME, 0.0, 1.0))
			if _storm_hold >= STORM_HOLD_TIME:
				_storm_hold = 0.0
				_storm_cd = STORM_COOLDOWN
				_do_storm()
				return
		else:
			_storm_hold = 0.0

	# 蓄力期間暫停一般捕食，否則食物會被一顆顆吃掉、永遠湊不到 4 顆。
	if _drops.size() >= STORM_TRIGGER_COUNT and _storm_cd <= 0.0:
		return

	# 一般捕食：演出結束後才吃下一顆（不重疊，否則動作會打架）。
	# 玩家拖曳／拋投飛行／暈眩期間一律暫停進食 AI（優先權最高）。
	if _act != Act.NONE or _drop_cd > 0.0:
		return
	# 消化鎖（吸入風暴）期間不吃下一顆：吃完才恢復觸手／嘴吸的捕食 AI。
	if _digest_lock > 0.0:
		return
	if is_busy_2d():
		return
	# 亂跑期間不吃（owner：驚嚇不可打斷）。
	# 反胃硬直期間不吃下一顆（暗黑料理，owner 2026-12-29）。
	if _sick_left > 0.0:
		return
	var idx := _pick_drop()
	if idx < 0:
		return
	var d3: Dictionary = _drops[idx]
	var col: Color = d3["col"]
	if str(d3.get("kind", "")) == "dark":
		_dark_bite_pending = true
	_drops.remove_at(idx)
	var world := global_position + (d3["p"] as Vector2)
	_drop_cd = 0.12
	_eat_world(world, col)


## 醞釀中的吸入牽引：食物沿螺旋往身體中心靠，不直接吃掉（吃掉歸 _do_storm）。
func _pull_drops_to_center(delta: float, k: float) -> void:
	var body_c := Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset
	var speed := 26.0 + 120.0 * k
	for d in _drops:
		var p: Vector2 = d["p"]
		var to := body_c - p
		var dist := to.length()
		if dist < 1.0:
			continue
		var step := minf(dist, speed * delta)
		# 加一點切向偏移，路徑才讀成漩渦而不是直線內縮。
		var tangent := Vector2(-to.y, to.x).normalized() * step * 0.45
		d["p"] = p + to.normalized() * step + tangent


## 暴風吸入：吸光 2.5W 內全部食物（owner 選 A：一次吸完，不留尾巴）。
func _do_storm() -> void:
	var body_c := Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset
	var limit := _body_radius() * 2.0 * STORM_REACH
	var keep: Array[Dictionary] = []
	var any := false
	var any_dark := false
	var col := Color.WHITE
	for d in _drops:
		if (d["p"] as Vector2).distance_to(body_c) <= limit:
			any = true
			col = d["col"]
			if str(d.get("kind", "")) == "dark":
				any_dark = true
		else:
			keep.append(d)
	_drops = keep
	if any:
		_drop_cd = 0.2
		_storm_digest_active = true
		# 暴風是「吃光之後」才作噁心（owner 2026-12-29）：先記著，等消化鎖結束。
		_storm_dark_pending = any_dark
		_spawn_storm_bubbles(col, 16, 1.0)
		eat_storm(col)


## eat_at 吃的是 global 座標；場上食物記的是 local，這裡換算後交給它。
func _eat_world(world: Vector2, food_color: Color) -> void:
	eat_at(world, food_color)


## 型變動作推進（規格 §4）。每一態結束都呼叫 _reset_act()，不留殘值。
func _tick_act(delta: float) -> void:
	_wall_hit = move_toward(_wall_hit, 0.0, delta * 6.0)
	# 反胃硬直（暗黑料理）：期間一律不進食，等消退才恢復捕食。
	if _sick_left > 0.0:
		_sick_left = maxf(0.0, _sick_left - delta)
		# 綠色小氣泡往上飄（在 _process 生，不要在 _draw 生，避免每帧重生）
		_sick_bub_t += delta
		if _sick_bub_t >= 0.22:
			_sick_bub_t = 0.0
			_spawn_storm_bubbles(Color(0.55, 0.85, 0.55), 1, 0.5)
		return
	# 拋投／暈眩期間暫停進食 AI，停穩後才恢復（owner 優先權規則）。
	if is_busy_2d() and _act != Act.FLEE:
		if _act != Act.NONE:
			_tentacle_k = 0.0
			_reset_act()
		return
	# 防呆：任何動作都不可能超過預期時長 3 倍還不結束。
	# 沒有這道守門，狀態機一旦漏掉一次 _reset_act 就會永久卡在
	# 「一直張嘴閉嘴」而再也吃不到下一顆（本次回報的主症狀）。
	if _act != Act.NONE and _act_dur > 0.0 and _act_t > _act_dur * 3.0 + 0.5:
		_tentacle_k = 0.0
		_deform_scale = Vector2.ONE
		_air_lift = 0.0
		_reset_act()
		return
	match _act:
		Act.NONE:
			return
		Act.ABSORB:
			_act_t += delta
			var k := clampf(_act_t / _act_dur, 0.0, 1.0)
			# 前傾（吸）→ 回正（§4①）。
			var lean := sin(k * PI) * 0.07
			_deform_scale = Vector2(1.0 + lean * 0.6, 1.0 - lean * 0.5)
			if k >= 1.0:
				_reset_act()
		Act.TENTACLE:
			_act_t += delta
			var k2 := clampf(_act_t / _act_dur, 0.0, 1.0)
			# 伸出 40% → 抓握 15% → 回縮 45%（§4②）。
			if k2 < 0.40:
				_tentacle_k = _ease_out(k2 / 0.40)
			elif k2 < 0.55:
				_tentacle_k = 1.0
			else:
				var back := (k2 - 0.55) / 0.45
				# 回縮帶 overshoot：身體被拉長再彈回。
				# overshoot 會讓值短暫 < 0，夾在 0 才不會「先消失再出現」。
				_tentacle_k = clampf(1.0 - _ease_in_back(clampf(back, 0.0, 1.0), 1.4), 0.0, 1.6)
			var pull := sin(k2 * PI) * 0.08
			_deform_scale = Vector2(1.0 - pull * 0.4, 1.0 + pull)
			if k2 >= 1.0:
				_tentacle_k = 0.0
				_reset_act()
		Act.POUNCE:
			_act_t += delta
			var k3 := clampf(_act_t / _act_dur, 0.0, 1.0)
			# 預壓 → 起跳 → 空中拉長 → 落地回彈（§4③）。
			if k3 < 0.16:
				var c := k3 / 0.16
				_deform_scale = Vector2(lerpf(1.0, 1.28, c), lerpf(1.0, 0.60, c))
				_air_lift = 0.0
			elif k3 < 0.40:
				var c2 := (k3 - 0.16) / 0.24
				_deform_scale = Vector2(lerpf(1.28, 0.90, c2), lerpf(0.60, 1.15, c2))
				_deform_offset = _deform_offset.lerp(_to_pos, c2 * 0.75)
				_air_lift = -sin(c2 * PI * 0.5) * _body_radius() * 0.55
			elif k3 < 0.78:
				var c3 := (k3 - 0.40) / 0.38
				_deform_scale = Vector2(lerpf(0.90, 1.02, c3), lerpf(1.15, 1.0, c3))
				_deform_offset = _deform_offset.lerp(_to_pos, 0.25)
				_air_lift = -absf(cos(c3 * PI * 0.5)) * _body_radius() * 0.55
			else:
				var c4 := (k3 - 0.78) / 0.22
				_deform_offset = _to_pos
				_air_lift = 0.0
				if c4 < 0.45:
					var d := c4 / 0.45
					_deform_scale = Vector2(lerpf(1.02, 1.16, d), lerpf(1.0, 0.55, d))
				else:
					var d2 := (c4 - 0.45) / 0.55
					_deform_scale = Vector2(lerpf(1.16, 1.0, d2), lerpf(0.55, 1.06, d2))
			_clamp_offset()
			if k3 >= 1.0:
				_deform_scale = Vector2.ONE
				_air_lift = 0.0
				_reset_act()
		Act.CRAWL:
			_act_t += delta
			var k4 := clampf(_act_t / _act_dur, 0.0, 1.0)
			_deform_offset = _crawl_from.lerp(_to_pos, _ease_in_out(k4))
			# 位移與波紋相位綁死（§4④ 鐵則，防滑步）。
			_crawl_phase += delta * _crawl_phase_rate * TAU
			var bob := sin(_crawl_phase) * 0.055
			_deform_scale = Vector2(1.02 + bob * 0.5, 1.0 - bob)
			_air_lift = -absf(sin(_crawl_phase * 2.0)) * _body_radius() * 0.05
			_clamp_offset()
			if k4 >= 1.0:
				var tgt := _pending_target
				var had := _has_pending
				var col := _pending_color
				_deform_scale = Vector2.ONE
				_air_lift = 0.0
				_reset_act()
				if had:
					# 到位後立刻隨機二選一收尾（owner 定案：不固定用觸手）。
					_pick_close_move(tgt, col)
		Act.FLEE:
			_act_t += delta
			if _flee_i >= _flee_segs.size():
				_air_lift = 0.0
				_deform_scale = Vector2.ONE
				_reset_act()
				return
			_flee_seg_t += delta
			var seg: Dictionary = _flee_segs[_flee_i]
			var dirv: Vector2 = seg["dir"]
			# 1.6 倍衝刺速度（§4⑤）。
			_deform_offset += dirv * _crawl_speed * 1.35 * delta
			var wob := sin(_act_t * 26.0) * 0.06
			_deform_scale = Vector2(1.0 + wob, 1.0 - wob * 0.8)
			_lean_dir = -1.0 if dirv.x < 0.0 else 1.0
			_clamp_offset()
			if _flee_seg_t >= float(seg["dur"]):
				_flee_seg_t = 0.0
				_flee_i += 1
				if _flee_i >= _flee_segs.size():
					_air_lift = 0.0
					_deform_scale = Vector2.ONE
					_reset_act()


## ===== 2.5D 拋物線 + 反彈 + 暈眩（claw.js 定案數值）=====
func _tick_physics(delta: float) -> void:
	_digest_lock = maxf(0.0, _digest_lock - delta)
	# 消化中：每 0.14 秒從頭頂冒一顆淡青氣泡（「還在水裡消化」的持續感）。
	if _digest_lock > 0.0:
		_steam_t += delta
		if _steam_t >= 0.14:
			_steam_t = 0.0
			_spawn_storm_bubbles(Color("#9be8f0"), 2, 0.55)
	# 消化鎖收尾：補一圈上浮泡泡當「吞完了」的回饋，然後解鎖。
	if _storm_digest_active and _digest_lock <= 0.0:
		_storm_digest_active = false
		_spawn_storm_bubbles(_chew_color, 10, 0.75)
		# 收尾回常態：咀嚼殘值清掉、表情交回 expression_id 的正常路徑，
		# 並解掉捕食間隔，讓觸手抓食立刻接得上。
		_chew_t = -1.0
		_tentacle_k = 0.0
		_storm_face_t = 0.0
		_drop_cd = 0.0
		# 吸到暗黑料理：吞完才演噁心（owner 2026-12-29 定案）。
		if _storm_dark_pending:
			_storm_dark_pending = false
			start_nausea(2.2)
	_hit_flash = move_toward(_hit_flash, 0.0, delta * 3.0)
	_recover_t = maxf(0.0, _recover_t - delta)
	_tick_impact_rings(delta)
	_ceiling_visual_t = maxf(0.0, _ceiling_visual_t - delta)

	if _dragging:
		return

	if not _air_mode:
		return

	var rect := _phys_bounds()
	# 垂直拋物線：取消提前減速，真正抵達邊界才交換動能。
	if _height_z > 0.0 or _vz > 0.0 or _vz < -1.0:
		_vz -= GRAVITY_Z * delta
		_height_z += _vz * delta

	# 平面位移 + 空氣阻力
	_ground += Vector2(_vx, _vy) * delta
	var air := pow(0.88, delta)
	_vx *= air
	_vy *= air

	var minx := rect.position.x
	var maxx := rect.position.x + rect.size.x
	var miny := rect.position.y
	var maxy := rect.position.y + rect.size.y

	# 左右牆反彈（累計暈眩）
	if _ground.x <= minx:
		var imp := absf(_vx)
		_ground.x = minx
		_vx = absf(_vx) * _wall_rest()
		_vy *= 0.96
		_vz *= 0.96
		if _stun_left <= 0.0:
			_on_wall_hit(imp, Vector2(minx, _ground.y - _height_z))
	elif _ground.x >= maxx:
		var imp2 := absf(_vx)
		_ground.x = maxx
		_vx = -absf(_vx) * _wall_rest()
		_vy *= 0.96
		_vz *= 0.96
		if _stun_left <= 0.0:
			_on_wall_hit(imp2, Vector2(maxx, _ground.y - _height_z))

	# 後牆（舞台遠端）＝真牆面，鏡像反射。
	if _ground.y <= miny:
		_ground.y = miny
		if _vy < 0.0:
			var rear_screen_vy: float = _vy - _vz
			if _stun_left <= 0.0 and _screen_edge_fast(rear_screen_vy, true):
				# 地面遠端與螢幕上框重合時，留住斜向慣性，不將身體壓進地面。
				_redirect_screen_edge(true, rect, rear_screen_vy, 0.0)
			else:
				_vy = absf(_vy) * _wall_rest()
			_deform_scale = Vector2(1.2, 0.82)
		# 舞台撞擊不畫圓環；貼牆靜止不反覆重置形變。
	# 前緣先限制地面座標；身體還懸空時不要誤判撞到螢幕下框。
	elif _ground.y >= maxy:
		_ground.y = maxy

	# 先依水平移動後的位置限制高度：大時間步也不能穿越上緣。
	_apply_ceiling(rect)

	# 落地：純彈性反彈（只反轉垂直分量，平面慣性不動）
	if _height_z <= 0.0:
		_height_z = 0.0
		if _vz < -120.0:
			var fall_speed: float = absf(_vz)
			_vz = -_vz * _floor_rest()
			# 亂丟OK：零偏折仍保留 0.92 的平面速度衰減。
			_vx *= 0.92
			_vy *= 0.92
			# 落地偏折：只旋轉固定角度（FLOOR_DEFLECT_DEG），不看隨機、不看速度大小，
			# 所以每次彈起的轉向都一樣，路線可預測；速度長度不變（只轉向）。
			if FLOOR_DEFLECT_DEG != 0.0:
				var planar_v := Vector2(_vx, _vy)
				if planar_v.length_squared() > 1.0:
					planar_v = planar_v.rotated(deg_to_rad(FLOOR_DEFLECT_DEG))
					_vx = planar_v.x
					_vy = planar_v.y
			# 落地使用拋飛原型的單一垂直彈簧；取消舊撞擊縮放，避免疊乘。
			_throw_land(fall_speed)
			# 已累計暈眩且剩餘彈跳高度很低時，提前貼地滑行。
			if _pending_stun > 0.0 and Vector2(_vx, _vy).length() < EARLY_DIZZY_SPEED and _vz < EARLY_DIZZY_SPEED:
				_vz = 0.0
		else:
			_vz = 0.0
			# 地面摩擦只在「貼地且無再彈」時生效（claw.js 相同分支）。
			var f0 := pow(SLIDE_FRICTION, delta)
			_vx *= f0
			_vy *= f0

	# 真正落地仍使用原彈性；其後才檢查螢幕下框，避免同時重複計入落地。
	if _ground.y >= maxy and _vy > 0.0:
		if _height_z <= 1.0:
			var front_screen_vy: float = _vy - _vz
			if _stun_left <= 0.0 and _screen_edge_fast(front_screen_vy, false):
				_redirect_screen_edge(false, rect, front_screen_vy, 0.5)
			else:
				_vy = 0.0 # 低速滑行維持原先貼邊停止。

	# 停止判定（摩擦已在落地分支處理，與 claw.js 一致）
	var planar := Vector2(_vx, _vy).length()
	var on_ground := _height_z <= 2.0 and absf(_vz) < 85.0

	# bouncing：落地滑行低於門檻就「提前暈眩」（claw.js earlyDizzySpeed）。
	if _stun_left <= 0.0 and on_ground and _pending_stun > 0.0 and planar < EARLY_DIZZY_SPEED:
		_stun_left = minf(MAX_STUN, _pending_stun)
		_pending_stun = 0.0
		_air_mode = true
	elif _stun_left <= 0.0 and on_ground and planar < 30.0:
		_end_air()

	if _stun_left > 0.0:
		# stunned：貼地滑行收尾（claw.js：planar < 12 直接歸零），
		# 不再走上面的 _end_air，暈眩中不重置物理狀態。
		if on_ground and planar < 12.0:
			_vx = 0.0
			_vy = 0.0
			_height_z = 0.0
			_vz = 0.0
		_stun_left = maxf(0.0, _stun_left - delta)
		if _stun_left <= 0.0:
			_recover_t = 0.42
			_deform_scale = Vector2(0.86, 1.18)

	# 後牆、暈眩恢復縮放都要持續回正，不依賴短暫 hit_flash。
	if _act == Act.NONE and _deform_scale != Vector2.ONE:
		_deform_scale = _deform_scale.lerp(Vector2.ONE, clampf(delta * 4.0, 0.0, 1.0))

	_clamp_ground()


## 牆面撞擊：輕/重累計暈眩秒數（上限 1.3s）。
## 撞牆：累計暈眩秒數 + 撞擊環（claw.js handleWallHit 對應）。
## 環半徑 min(96, 42 + impact*0.04)，顏色依輕/重門檻分級。
func _on_wall_hit(impact: float, _at: Vector2) -> void:
	_wall_count += 1
	_hit_flash = 1.0
	# 撞牆形變：以「水平被壓」發動動畫，強度吃撞擊速度。
	# 這裡只丟強度，實際胖瘦由 _draw 依 _impact_amt() 疊加，才會有回彈過衝。
	_kick_impact(1.0, Vector2(signf(_vx), 0.0), clampf(impact / 2200.0 + 0.16, 0.0, 1.0))
	# 舊的定格壓扁一併取消，全部交給動畫，否則一次撞擊會被扁兩次。
	_deform_scale = Vector2.ONE
	_wall_hit = 0.0
	if impact >= HEAVY_THRESH:
		_pending_stun = minf(MAX_STUN, _pending_stun + HEAVY_STUN_ADD)
	elif impact >= LIGHT_THRESH:
		_pending_stun = minf(MAX_STUN, _pending_stun + LIGHT_STUN_ADD)
	# 撞擊只保留物理、形變與暈眩，不畫彩色圓環。


## 撞擊環（claw.js spawnImpactRing）：短暫擴散後淡出。
## 發動撞擊形變（owner 2026-12-29 參考圖「先扁一下再彈彈」）。
## flat=1 代表水平被壓（左右牆），flat=0 代表垂直被壓（地面／天花板）。
## strength 0..1 = 這下撞多兇，直接決定最大壓扁幅度。
## push_dir 指向「被推開的方向」，只取水平分量用來把身體推離撞擊面。
## 注意：這裡只「設定動畫起點」，形變量一律由 _impact_amt() 依時間算，
## 不要在碰撞當下把最大形變直接寫進繪圖 —— 那才是 4052f01 那種抽格感。
func _kick_impact(flat: float, push_dir: Vector2, strength: float = -1.0) -> void:
	if not IMPACT_ANIM_ON:
		return
	var s := strength
	if s < 0.0:
		## 未指定就用這次碰撞的速度量：慢碰只扁一點點，快撞整顆扁掉。
		s = clampf(Vector2(_vx, _vy).length() / 1400.0 + 0.18, 0.18, 1.0)
	s = clampf(s, 0.0, 1.0)
	## 還在「壓進去」階段、而且這次沒有更兇 → 不重啟，避免連撞把一段動畫切碎
	## （切碎＝每一下都只看得到前 0.075s，畫面反而更頓）。
	if _impact_t >= 0.0 and _impact_t < IMPACT_IN and s <= _impact_now_amp():
		return
	_impact_amp = s
	_impact_t = 0.0
	_impact_flat = clampf(flat, 0.0, 1.0)
	if absf(push_dir.x) > 0.01:
		_impact_axis = Vector2(signf(push_dir.x), 0.0)


## 目前這段動畫「設定」的振幅（不含時間曲線），只給上面的疊碰判斷用。
func _impact_now_amp() -> float:
	return _impact_amp if _impact_t >= 0.0 else 0.0


## 撞擊動畫的形變量：0 → 1（壓進）→ 負值（回彈拉長過衝）→ 0。
## 前段 smoothstep、後段「值=1 且斜率=0」的阻尼振盪，兩段在交界處連續，
## 所以整段看起來是一口氣壓進去再彈回來，而不是兩段硬接。
func _impact_amt() -> float:
	if not IMPACT_ANIM_ON or _impact_t < 0.0 or _impact_amp <= 0.0:
		return 0.0
	var amt: float
	if _impact_t < IMPACT_IN:
		var u := clampf(_impact_t / IMPACT_IN, 0.0, 1.0)
		amt = u * u * (3.0 - 2.0 * u)
	else:
		var v := _impact_t - IMPACT_IN
		var e := exp(-IMPACT_DECAY * v)
		# d/w 的 sin 項讓回彈段起點斜率 = 0，跟 smoothstep 的尾巴對齊。
		var k := IMPACT_DECAY / IMPACT_FREQ
		amt = e * (cos(IMPACT_FREQ * v) + k * sin(IMPACT_FREQ * v))
	return amt * _impact_amp


func _spawn_impact_ring(at: Vector2, col: Color, ring_r: float) -> void:
	_impact_rings.append({"at": at, "col": col, "r": ring_r, "t": 0.0, "life": 0.34})


func _tick_impact_rings(delta: float) -> void:
	if _impact_rings.is_empty():
		return
	for i in range(_impact_rings.size() - 1, -1, -1):
		var ring: Dictionary = _impact_rings[i]
		ring["t"] = float(ring["t"]) + delta
		if float(ring["t"]) >= float(ring["life"]):
			_impact_rings.remove_at(i)
		else:
			_impact_rings[i] = ring


## ===== 吸入風暴的消化／氣泡回饋 =====
## 進食、消化、吸完的泡泡都走同一套：只往上飄、只淡出，不改任何物理狀態。
func _spawn_storm_bubbles(food_color: Color, count: int, power: float) -> void:
	var r := _body_radius()
	if r <= 0.0:
		r = size.x * BODY_STAGE_RATIO * body_scale * body_size_mult
	var base := Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset
	for i in range(count):
		var a := TAU * float(i) / float(maxi(1, count)) + randf_range(-0.3, 0.3)
		var dist := r * randf_range(0.30, 0.85)
		_storm_fx.append({
			"p": base + Vector2(cos(a), sin(a) * 0.72) * dist,
			"v": Vector2(randf_range(-26.0, 26.0), randf_range(-92.0, -48.0)) * power,
			"r": r * randf_range(0.055, 0.115) * power,
			"col": food_color.lerp(Color.WHITE, 0.45),
			"t": 0.0,
			"life": STORM_BUBBLE_LIFE * randf_range(0.75, 1.15),
		})


## 泡泡推進：升、微飄、淡出。life 到期即移除，不會累積。
func _advance_storm_fx(delta: float) -> void:
	if _storm_fx.is_empty():
		return
	for i in range(_storm_fx.size() - 1, -1, -1):
		var b: Dictionary = _storm_fx[i]
		b["t"] = float(b["t"]) + delta
		if float(b["t"]) >= float(b["life"]):
			_storm_fx.remove_at(i)
			continue
		var v: Vector2 = b["v"]
		v.x *= pow(0.9, delta)
		v.y -= 34.0 * delta
		b["v"] = v
		b["p"] = (b["p"] as Vector2) + v * delta


## 泡泡繪製：半透明實心 + 一點亮邊，故意壓在身體上層當「吞嚥感」。
func _draw_storm_fx() -> void:
	for b in _storm_fx:
		var k := clampf(float(b["t"]) / maxf(0.01, float(b["life"])), 0.0, 1.0)
		var col: Color = b["col"]
		var r: float = b["r"] * (1.0 + 0.35 * k)
		var a := (1.0 - k) * 0.55
		var p: Vector2 = b["p"]
		draw_circle(p, r, Color(col.r, col.g, col.b, a))
		draw_arc(p, r, 0.0, TAU, 16, Color(1, 1, 1, a * 0.7), maxf(1.0, r * 0.16), true)


## ===== 風暴醞釀：同心螺旋吸入氣流 =====
## 只在「已湊滿 4 顆且還沒觸發」時畫，_storm_cd 期間不畫（冷卻中不該有吸力）。
func _draw_storm_swirl() -> void:
	if _storm_cd > 0.0:
		return
	var k := 0.0
	if _storm_hold > 0.0:
		k = clampf(_storm_hold / STORM_HOLD_TIME, 0.0, 1.0)
	elif _act == Act.ABSORB and _digest_lock > 0.0:
		k = 1.0
	if k <= 0.01:
		return
	var r := _body_radius()
	var c := Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset
	# 中心渦流：一圈很淡的青色光暈，表示「這裡有負壓」。
	draw_circle(c, r * (1.15 + 0.10 * k), Color(0.55, 0.90, 0.98, 0.055 * k))
	# 向內流動的氣流條：每條沿徑向往中心滑，越靠內越濃、越短。
	# 不是同心圓弧（那讀成「圈圈」），是「被吸進去的空氣絲」。
	var arms := 9
	var spin := _bounce_t * 1.6
	for i in range(arms):
		var base_a := TAU * float(i) / float(arms) + spin
		var phase := fmod(_bounce_t * (0.85 + 0.5 * k) + float(i) * 0.17, 1.0)
		var r_out := r * (2.35 - 1.05 * phase)
		var r_in := r_out - r * (0.34 + 0.20 * (1.0 - phase))
		if r_in < r * 0.55:
			continue
		var a_in := base_a + 0.30 * (1.0 - phase)
		var a_out := base_a - 0.18 * (1.0 - phase)
		var p_out := c + Vector2(cos(a_out), sin(a_out)) * r_out
		var p_in := c + Vector2(cos(a_in), sin(a_in)) * r_in
		var alpha := (0.10 + 0.26 * k) * (0.35 + 0.65 * phase)
		var col := Color(0.52, 0.89, 0.98, alpha)
		# 用兩段折線做出弧形氣流（貝茲中點往外偏一點）。
		var mid := p_out.lerp(p_in, 0.5) + Vector2(-sin(base_a), cos(base_a)) * r * 0.12
		draw_polyline(PackedVector2Array([p_out, mid, p_in]), col,
			maxf(1.2, r * (0.018 + 0.022 * phase)), true)
	# 本體輕微「被抽氣」的內縮感（不改物理，只改當帧視覺）。
	if k > 0.05:
		draw_arc(c, r * (1.02 + 0.03 * k), 0.0, TAU, 40,
			Color(0.60, 0.92, 1.0, 0.10 * k), maxf(1.0, r * 0.02), true)


## ===== 舞台背景（淺暖色 2.5D 舞台）=====
## 顏色取自《史萊姆測試完成1》：底色 #F2EFE6 系暖白、點陣 #E2DCCB、
## 上下導引線 #DCD5C4。刻意不用綠系色票（舊版 #eef6f2）。
const STAGE_BG: Color = Color("#F4F1E8")
const STAGE_DOT: Color = Color("#E0D9C7")
const STAGE_RULE: Color = Color("#D9D2C0")
const STAGE_DOT_STEP: float = 44.0
var stage_enabled: bool = true


## 只在「活動區」尺寸下鋪滿舞台；卡片模式（420x420 小方塊）不畫，
## 否則會在版面中央出現一個突兀的暖色方框，還會蓋住卡片底。
## 參考圖的精巧體積：全螢幕舞台上本體只佔短邊約 12%（0.30 × 0.40），
## 留出大量呼吸空間。陰影、接觸暗部、觸手都讀同一個半徑，會一起等比縮。
const STAGE_BODY_ZOOM: float = 0.40


## 舞台中心與底部安全邊距：本體上移，底邊離六格面板留白。
const STAGE_CENTER_Y: float = 0.42
const STAGE_BOTTOM_PAD: float = 92.0
## 舞台模式下身體半徑 ÷ 舞台寬。owner 2026-12-29 定案 0.14：
## 實機約 19.6mm，剛好比大拇指寬一點；也讓三段景深都放得下。
const BODY_STAGE_RATIO: float = 0.14
## 小體型下的形變放大倍率（見 _draw 內用法）。
const DEFORM_GAIN: float = 1.7


## ===== 2.5D 投影（只影響繪圖，不影響物理）=====
## 深度以「休息位置」為 1.0 錨點：
##   y 往畫面下方走 → z 變大 → 畫得更大（最近）
##   y 往地平線走     → z 變小 → 畫得更小（最遠）
## 這樣站著不動時大小就是設定的 0.14，不會因為錨點選錯而整隻縮掉。
func _rest_y() -> float:
	# 用 _center_y()：卡片模式（420x420）與舞台模式的休息線不同，
	# 兩條公式混用會讓 z 錨點偏移、整隻在卡片裡縮小。
	return _center_y()


func _depth_px() -> float:
	return maxf(1.0, maxf(size.y - STAGE_BOTTOM_PAD, _rest_y() * 1.6) - _rest_y() * 0.55)


## 由地面 y 反推深度（0 = 最遠，1 = 最近）。
func z_from_screen_y(y: float) -> float:
	return clampf(0.55 + (y - _rest_y()) / _depth_px(), 0.0, 1.0)


## 深度 → 繪圖縮放。z=0.55 時剛好 1.0。
func z_scale(z: float) -> float:
	var zz := clampf(z, 0.0, 1.0)
	var r := 0.55
	if zz <= r:
		return lerpf(Z_SCALE_FAR, 1.0, zz / r)
	return lerpf(1.0, Z_SCALE_NEAR, (zz - r) / (1.0 - r))


## 史萊姆目前的深度：只由「離休息線多遠」決定，站著就是 1.0。
func _slime_z() -> float:
	return z_from_screen_y(_center_y() + _deform_offset.y)


func _center_y() -> float:
	if _stage_zoom() != 1.0:
		return size.y * STAGE_CENTER_Y
	return size.y * 0.58


func _stage_zoom() -> float:
	if size.x >= STAGE_MIN_W and size.y >= STAGE_MIN_H:
		return STAGE_BODY_ZOOM
	return 1.0


const STAGE_MIN_W: float = 480.0
const STAGE_MIN_H: float = 300.0


## 目前這一帧是否鋪了暖色舞台底（淺底需要更重的接地陰影才讀得出立體感）。
var _stage_light: bool = false


func _draw_stage_bg(sz: Vector2) -> void:
	_stage_light = false
	if not stage_enabled or sz.x < STAGE_MIN_W or sz.y < STAGE_MIN_H:
		return
	_stage_light = true
	draw_rect(Rect2(Vector2.ZERO, sz), STAGE_BG, true)
	# 細點陣：固定 44px 間距，螢幕小就自動減量，不做逐點分支外的額外配置。
	var step := STAGE_DOT_STEP
	var cols := int(sz.x / step)
	var rows := int(sz.y / step)
	if cols > 0 and rows > 0:
		var d := Vector2.ZERO
		for cx in range(cols):
			for cy in range(rows):
				d.x = step * (float(cx) + 0.5)
				d.y = step * (float(cy) + 0.5)
				draw_rect(Rect2(d, Vector2(1.6, 1.6)), STAGE_DOT, true)
	# 上下導引線：標出「天花板」與「地面」，讓 2.5D 拋投有參照。
	draw_rect(Rect2(0.0, 2.0, sz.x, 1.5), STAGE_RULE, true)
	draw_rect(Rect2(0.0, sz.y - 3.5, sz.x, 1.5), STAGE_RULE, true)
	# ===== 2.5D 透視格線（只畫視覺；物理仍是矩形，所以反彈不必改）=====
	# 橫線越靠近地平線越密，縱線全部收斂到地平線中心 → 讀成一片有縱深的草地。
	var hy := sz.y * Z_HORIZON_Y
	var bottom := maxf(sz.y - STAGE_BOTTOM_PAD, hy + 40.0)
	var gcol := Color(STAGE_RULE.r, STAGE_RULE.g, STAGE_RULE.b, 0.35)
	for i in range(7):
		var u := float(i) / 6.0
		var y := lerpf(hy, bottom, u * u)
		draw_line(Vector2(0.0, y), Vector2(sz.x, y), gcol, 1.5)
	var cx := sz.x * 0.5
	for i in range(-5, 6):
		var xb := cx + float(i) * (sz.x * 0.16)
		draw_line(Vector2(cx, hy), Vector2(xb, bottom + 40.0), gcol, 1.5)


func _draw_impact_rings() -> void:
	# 撞擊環位置記在物理座標系（原點 = _phys_base()），
	# 換回 _draw 控制項座標：local = 物理點 + base - global_position。
	# 非滿版時 _field 只蓋一部分畫面，用同一個 base 才不會整體偏移。
	var base := _phys_base() - global_position
	for ring in _impact_rings:
		var u := clampf(float(ring["t"]) / float(ring["life"]), 0.0, 1.0)
		var col: Color = ring["col"]
		var rr := float(ring["r"]) * (0.55 + 0.45 * u)
		var at: Vector2 = base + (ring["at"] as Vector2)
		draw_arc(at, rr, 0.0, TAU, 32,
			Color(col.r, col.g, col.b, 0.75 * (1.0 - u)), maxf(1.5, 3.0 * (1.0 - u)))


## 物理座標原點（全域）。_phys_bounds 與撞擊環換算共用同一基準。
func _phys_base() -> Vector2:
	return global_position + Vector2(size.x * center_ratio.x, _center_y())


func _phys_bounds() -> Rect2:
	var rect := _field if _field_ready else get_viewport_rect()
	var base := _phys_base()
	var r := _body_radius()
	# 舞台模式下底邊再多留 STAGE_BOTTOM_PAD，活動範圍不會壓到下方六格面板。
	var pad_bottom := STAGE_BOTTOM_PAD if _stage_zoom() != 1.0 else 0.0
	return Rect2(rect.position + Vector2(r, r) - base,
		rect.size - Vector2(r * 2.0, r * 2.0 + pad_bottom))


## 相對地面座標的可用離地高度；依舞台上緣及目前半徑自適應。
func _ceiling_height(ground_y: float, bounds: Rect2) -> float:
	return maxf(0.0, ground_y - bounds.position.y - _body_radius() * CEILING_EXTRA_RADIUS)


## 畫面速度 = (vx, vy - vz)，高速且確實朝上下邊界才轉角。
func _screen_edge_fast(screen_vy: float, top: bool) -> bool:
	var incoming: float = -screen_vy if top else screen_vy
	return incoming >= SCREEN_EDGE_MIN_NORMAL and Vector2(_vx, screen_vy).length() >= SCREEN_EDGE_MIN_SPEED


## 斜向反彈：同時約束畫面速度與三軸速度，不憑空增加動能。
## vertical_share 決定畫面 Y 在地面深度與垂直高度之間的分配。
func _redirect_screen_edge(top: bool, bounds: Rect2, screen_vy: float, vertical_share: float) -> void:
	var screen_speed: float = Vector2(_vx, screen_vy).length()
	var world_speed: float = Vector3(_vx, _vy, _vz).length()
	var angle: float = clampf(atan2(absf(screen_vy), absf(_vx)), deg_to_rad(SCREEN_EDGE_ANGLE_MIN), deg_to_rad(SCREEN_EDGE_ANGLE_MAX))
	var slope: float = tan(angle)
	var split: float = clampf(vertical_share, 0.0, 1.0)
	var depth_share: float = 1.0 - split
	var screen_x: float = screen_speed * SCREEN_EDGE_REST / sqrt(1.0 + slope * slope)
	var world_x: float = world_speed * SCREEN_EDGE_REST / sqrt(1.0 + slope * slope * (depth_share * depth_share + split * split))
	var speed_x: float = minf(screen_x, world_x)
	var mid_x: float = bounds.position.x + bounds.size.x * 0.5
	var side: float = signf(_vx)
	# 接近垂直的投擲才引導向較遠側牆；角落往內反彈。
	if absf(_vx) < screen_speed * 0.12 or absf(_ground.x - bounds.position.x) < 1.0 or absf(_ground.x - (bounds.position.x + bounds.size.x)) < 1.0:
		side = 1.0 if _ground.x <= mid_x else -1.0
	var outgoing_y: float = speed_x * slope * (1.0 if top else -1.0)
	_vx = speed_x * side
	_vy = outgoing_y * depth_share
	_vz = -outgoing_y * split


func _apply_ceiling(bounds: Rect2) -> void:
	var limit: float = _ceiling_height(_ground.y, bounds)
	# 前緣若已卡住地面深度，畫面 Y 不可假裝仍有前移速度。
	var at_front: bool = _ground.y >= bounds.position.y + bounds.size.y and _vy > 0.0
	var screen_vy: float = (0.0 if at_front else _vy) - _vz
	var fast: bool = _stun_left <= 0.0 and _screen_edge_fast(screen_vy, true)
	if limit <= 1.0:
		# 極短距離時只橫向轉換，避免上下邊界互相反彈。
		if fast and (_height_z > 0.0 or _vz > 0.0):
			_redirect_screen_edge(true, bounds, screen_vy, 0.0)
		_height_z = 0.0
		_vz = 0.0
		return
	if _height_z < limit or (_height_z <= limit and screen_vy >= 0.0):
		return
	_height_z = limit
	if screen_vy < 0.0:
		var impact: float = clampf(-screen_vy / 980.0, 0.0, 1.0)
		if fast:
			_redirect_screen_edge(true, bounds, screen_vy, 1.0 if at_front else 0.5)
		else:
			# 低速只鏡射垂直畫面分量，不強制轉向、不增加暈眩。
			var reflected_y: float = -screen_vy * SCREEN_EDGE_REST
			_vy = 0.0 if at_front else reflected_y * 0.5
			_vz = -reflected_y if at_front else -reflected_y * 0.5
		_throw_scale_y = 1.0 - CEILING_SQUASH * impact
		_throw_scale_vel = 0.0
		_throw_target_y = 1.0
		_throw_land_hold = 1
		_ceiling_visual_t = CEILING_VISUAL_DUR


func _clamp_ground() -> void:
	var b := _phys_bounds()
	_ground.x = clampf(_ground.x, b.position.x, b.position.x + b.size.x)
	_ground.y = clampf(_ground.y, b.position.y, b.position.y + b.size.y)
	_deform_offset = _ground


func _end_air() -> void:
	_air_mode = false
	_ceiling_visual_t = 0.0
	_height_z = 0.0
	_vz = 0.0
	_vx = 0.0
	_vy = 0.0
	_pending_stun = 0.0
	# 停穩在碰撞後的位置，不瞬移回舞台中心（亂丟原型）。
	_deform_offset = _ground
	_deform_scale = Vector2.ONE
	_impact_t = -1.0
	_impact_amp = 0.0
	_impact_now = 0.0
	_acc_impact = 0.0


## ===== 甩出投擲 API（page 呼叫）=====
## 反胃硬直（暗黑料理）：混在食物裡吃到就演噁心，期間停止進食。
func start_nausea(duration: float = 2.2) -> void:
	_sick_total = maxf(0.2, duration)
	_sick_left = _sick_total
	_act = Act.NONE
	_act_t = 0.0
	_deform_scale = Vector2.ONE
	_air_lift = 0.0
	_tentacle_k = 0.0
	queue_redraw()


func is_nauseous() -> bool:
	return _sick_left > 0.0


func drag_begin(local_pos: Vector2) -> void:
	if _stun_left > 0.0:
		return
	_dragging = true
	_ceiling_visual_t = 0.0
	_air_mode = false
	_ground = _deform_offset
	_drag_ground_start = _ground
	_drag_height_start = maxf(0.0, _height_z)
	_grip_offset = (local_pos - _body_local_center()).limit_length(_body_radius())
	_grip_mix = 0.0
	_grip_bend = 0.0
	_grip_bend_vel = 0.0
	_vx = 0.0
	_vy = 0.0
	_vz = 0.0
	_wall_count = 0
	_pending_stun = 0.0
	_impact_t = -1.0
	_impact_amp = 0.0
	_deform_scale = Vector2.ONE
	_throw_trail.clear()
	_throw_target_y = 1.0
	_drag_press_pos = local_pos
	_drag_samples.clear()
	_drag_samples.append({"t": Time.get_ticks_msec(), "x": local_pos.x, "y": local_pos.y})


func drag_move(local_pos: Vector2) -> void:
	if not _dragging:
		return
	_drag_samples.append({"t": Time.get_ticks_msec(), "x": local_pos.x, "y": local_pos.y})
	if _drag_samples.size() > 24:
		_drag_samples.pop_front()
	# 拋飛原型的預抬與橡皮筋拉長：向上拖時影子留在地面，
	# 下拉或水平拖仍沿現有遊戲平面移動；拋投速度採樣保留亂丟的 110ms。
	var displacement: Vector2 = local_pos - _drag_press_pos
	# 手指的連續位移 1:1 轉換為身體抬升；天花板只限制最高位置。
	# 向下時先降低離地高度，碰地之後才移動地面位置。
	var requested_height: float = _drag_height_start - displacement.y
	var bounds: Rect2 = _phys_bounds()
	var max_height: float = _ceiling_height(_drag_ground_start.y, bounds)
	_height_z = clampf(requested_height, 0.0, max_height)
	# 高度不再寫入形變；由 _tick_grip_fx 的速度與彈簧控制。
	_ground.x = _drag_ground_start.x + displacement.x
	_ground.y = _drag_ground_start.y + maxf(0.0, -requested_height)
	_clamp_ground()


func drag_end() -> void:
	if not _dragging:
		return
	_dragging = false
	_launch_from_drag()
	queue_redraw()


func _launch_from_drag() -> void:
	var now := Time.get_ticks_msec()
	while _drag_samples.size() > 1 and now - int(_drag_samples[0]["t"]) > DRAG_SAMPLE_AGE_MS:
		_drag_samples.pop_front()
	if _drag_samples.size() >= 2:
		var first: Dictionary = _drag_samples[0]
		var last: Dictionary = _drag_samples[_drag_samples.size() - 1]
		var dt := maxf(0.016, float(int(last["t"]) - int(first["t"])) / 1000.0)
		var rvx := (float(last["x"]) - float(first["x"])) / dt
		var rvy := (float(last["y"]) - float(first["y"])) / dt
		var spd := maxf(0.1, throw_speed_mult)
		var cap := MAX_LAUNCH * maxf(1.0, spd)
		# 先依原公式算出「原本會飛多快」，再整體乘倍率：
		# 這樣 2.0 就是真的兩倍，不會被 clamp 吃掉。
		var ovx := clampf(rvx * 1.15, -MAX_LAUNCH, MAX_LAUNCH)
		var ovy := clampf(rvy * 1.05, -MAX_LAUNCH, MAX_LAUNCH)
		var osp := Vector2(ovx, ovy).length()
		_vx = clampf(ovx * spd, -cap, cap)
		_vy = clampf(ovy * spd, -cap, cap)
		if osp >= THROW_RELEASE_MIN_SPEED:
			_vz = minf(980.0 * spd, (260.0 + osp * 0.36) * spd)
			_air_mode = true
			# 放手速度公式原封不動。懸空抓取時保留當前形變，由飛行彈簧平順接管。
			if _grip_mix < 0.01:
				_throw_scale_y = 1.0 + minf(THROW_MAX_STRETCH, absf(_vz) / 60.0 * 0.018)
				_throw_scale_vel = 0.0
		else:
			_vx = 0.0
			_vy = 0.0
			_vz = 0.0
			_air_mode = _height_z > 0.0
	else:
		_vz = 0.0
		_air_mode = _height_z > 0.0
	_drag_samples.clear()
	# 甩出去就取消進食演出，交給物理。
	if _act != Act.NONE and _act != Act.FLEE:
		_tentacle_k = 0.0
		_reset_act()



## 拋飛視覺：以 60 Hz 模擬原型彈簧、殘影與水滴，不回寫物理速度。
func _throw_land(fall_speed: float) -> void:
	_ceiling_visual_t = 0.0
	var impact: float = clampf(fall_speed / (22.0 * 60.0), 0.0, 1.0)
	_impact_t = -1.0
	_impact_amp = 0.0
	# 落地變形完全按衝擊強度遞減；不再保留 45% 的最低壓扁幅度。
	_throw_scale_y = 1.0 - THROW_LAND_SQUASH * impact
	_throw_scale_vel = 0.0
	_throw_target_y = 1.0
	_throw_land_hold = 1
	var at: Vector2 = _ground + Vector2(0.0, _body_radius() * 0.92 - 6.0)
	for i in range(int(floor(6.0 + impact * 10.0))):
		if _throw_drops.size() >= 64:
			_throw_drops.pop_front()
		var angle: float = -PI * (0.15 + _throw_fx_rng.randf() * 0.7)
		var speed: float = 2.5 + _throw_fx_rng.randf() * 5.5
		_throw_drops.append({
			"at": at, "v": Vector2(cos(angle) * speed, sin(angle) * speed - 1.5),
			"r": 3.0 + _throw_fx_rng.randf() * 4.5, "alpha": 1.0
		})


func _tick_throw_fx(delta: float) -> void:
	if not _dragging:
		if _air_mode and _height_z > 0.0:
			var frame_v: float = _vz / 60.0
			if absf(frame_v) < 3.2:
				_throw_target_y = 1.0 + sin(_bounce_t * 40.0) * 0.08
			elif frame_v < 0.0:
				_throw_target_y = 1.0 + minf(0.28, absf(frame_v) * 0.012)
			else:
				_throw_target_y = 1.0 + minf(THROW_MAX_STRETCH, frame_v * 0.016)
		else:
			_throw_target_y = 1.0
	# 限制補幀，避免切回背景頁時瞬間新增大量特效。
	_throw_fx_accum = minf(_throw_fx_accum + delta, THROW_FX_STEP * 4.0)
	while _throw_fx_accum >= THROW_FX_STEP:
		_throw_fx_accum -= THROW_FX_STEP
		_tick_grip_fx()
		if _throw_land_hold > 0:
			_throw_land_hold -= 1
		else:
			var force: float = (_throw_target_y - _throw_scale_y) * THROW_SPRING_K
			_throw_scale_vel = (_throw_scale_vel + force) * THROW_SPRING_DAMP
			_throw_scale_y = clampf(_throw_scale_y + _throw_scale_vel, 0.58, 1.55)
			if absf(_throw_scale_y - 1.0) < 0.001 and absf(_throw_scale_vel) < 0.001 and _throw_target_y == 1.0:
				_throw_scale_y = 1.0
				_throw_scale_vel = 0.0
		if _air_mode and not _dragging and _height_z > 0.0 and maxf(absf(_vz), Vector2(_vx, _vy - _vz).length()) > 6.0 * 60.0:
			if _throw_trail.size() >= 12:
				_throw_trail.pop_front()
			_throw_trail.append({
				"at": _ground - Vector2(0.0, _height_z), "r": _body_radius() * 0.88,
				"sy": _throw_scale_y, "alpha": 0.45
			})
		for i in range(_throw_trail.size() - 1, -1, -1):
			var t: Dictionary = _throw_trail[i]
			t["alpha"] = float(t["alpha"]) - 0.045
			if float(t["alpha"]) <= 0.0:
				_throw_trail.remove_at(i)
		for i in range(_throw_drops.size() - 1, -1, -1):
			var d: Dictionary = _throw_drops[i]
			var velocity: Vector2 = d["v"]
			velocity.y += 0.35
			d["v"] = velocity
			d["at"] = (d["at"] as Vector2) + velocity
			d["alpha"] = float(d["alpha"]) - 0.03
			if float(d["alpha"]) <= 0.0:
				_throw_drops.remove_at(i)


## 60 Hz 抓取動畫：停住時自然下垂，速度只影響暫時性擺盪。
func _tick_grip_fx() -> void:
	var target_mix: float = clampf(_height_z / maxf(1.0, _body_radius() * 0.65), 0.0, 1.0) if _dragging else 0.0
	_grip_mix = lerpf(_grip_mix, target_mix, 0.24)
	var motion: Vector2 = Vector2.ZERO
	if _dragging and _drag_samples.size() >= 2:
		var last: Dictionary = _drag_samples[-1]
		var now: int = Time.get_ticks_msec()
		var age: int = now - int(last["t"])
		if age < DRAG_SAMPLE_AGE_MS:
			var first: Dictionary = _drag_samples[-2]
			for i in range(_drag_samples.size() - 2, -1, -1):
				var sample: Dictionary = _drag_samples[i]
				if int(last["t"]) - int(sample["t"]) >= 65:
					break
				first = sample
			var dt: float = maxf(0.016, float(int(last["t"]) - int(first["t"])) / 1000.0)
			motion = Vector2(float(last["x"]) - float(first["x"]), float(last["y"]) - float(first["y"])) / dt
			motion *= 1.0 - clampf(float(age) / float(DRAG_SAMPLE_AGE_MS), 0.0, 1.0)
	var normalized: Vector2 = (motion / GRIP_SPEED_REF).limit_length(1.0)
	var target_bend: float = -normalized.x * GRIP_BEND_MAX if _dragging else 0.0
	_grip_bend_vel = (_grip_bend_vel + (target_bend - _grip_bend) * 0.13) * 0.80
	_grip_bend = clampf(_grip_bend + _grip_bend_vel, -GRIP_BEND_MAX, GRIP_BEND_MAX)
	if _dragging:
		_throw_target_y = 1.0 + _grip_mix * (GRIP_HANG_STRETCH - normalized.y * 0.15)
	if not _dragging and _grip_mix < 0.001:
		_grip_mix = 0.0
		_grip_bend = 0.0
		_grip_bend_vel = 0.0


func _draw_throw_trail() -> void:
	var base: Vector2 = _phys_base() - global_position
	for t in _throw_trail:
		var sy: float = float(t["sy"])
		draw_set_transform(base + (t["at"] as Vector2), 0.0, Vector2(1.0 / maxf(0.65, sy), sy))
		draw_circle(Vector2.ZERO, float(t["r"]), Color(1.0, 1.0, 1.0, float(t["alpha"])))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_throw_drops() -> void:
	var base: Vector2 = _phys_base() - global_position
	for d in _throw_drops:
		draw_circle(base + (d["at"] as Vector2), float(d["r"]), Color(0.498, 0.878, 1.0, float(d["alpha"])))


## ===== 緩動輔助（_tick_act 使用；依 git 歷史原樣還原）=====
func _ease_out(t: float) -> float:
	return 1.0 - pow(1.0 - t, 2.0)


func _ease_in_out(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


func _ease_in_back(t: float, s: float) -> float:
	var c := s + 1.0
	return 1.0 + c * pow(t - 1.0, 3.0) + s * pow(t - 1.0, 2.0)


func play_bounce(strength: float = 1.0) -> void:
	_bounce_strength = clampf(strength, 0.0, 2.0)


## 餵食演出入口：咀嚼（嘴巴開合）+ 嘴邊粒子。
## 同一時間只演一次——呼叫端負責排隊。
func show_food(food_color: Color) -> void:
	_start_chew(food_color, CHEW_SINGLE_DUR, 1.0)


## 一鍵餵全部：一次大咀嚼，粒子量與擴散半徑都加倍。
func show_food_burst(food_color: Color) -> void:
	_start_chew(food_color, CHEW_BURST_DUR, 2.0)
	_bounce_strength = 1.2


## 只有龍捲風吸食後的消化鎖。一般餵食只是咀嚼演出，不擋下一次餵食。
func is_digesting() -> bool:
	return _digest_lock > 0.0


## 玩家操作／物理演出期間：暫停進食 AI。
func is_busy_2d() -> bool:
	return _dragging or _air_mode or _height_z > 1.0 or absf(_vz) > 1.0 \
		or _stun_left > 0.0 or _recover_t > 0.0


## ===== 型變動作 API（PLAN_deform_v1 §3／§4）=====

func is_acting() -> bool:
	return _act != Act.NONE


## 場地軟牆（global 座標）。page 在版面變動時呼叫；沒設就用視窗可見範圍。
func set_field(rect: Rect2) -> void:
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return
	_field = rect
	_field_ready = true


func _body_center() -> Vector2:
	return global_position + Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset


## page 端要用「畫面上真正看得到的身體中心/半徑」做點擊判定與丟食物，
## 不能自己用 center_ratio 算：舞台模式下中心是 0.42，跟 0.56 差很多。
func body_center_global() -> Vector2:
	return _body_center()


func body_radius_now() -> float:
	return _body_radius()


func _body_radius() -> float:
	# 遠處的半徑要一起縮，否則「看到很小、判定還是很大」，點旁邊空白也會抓到。
	var depth := z_scale(_slime_z())
	if base_radius_px > 0.0:
		return base_radius_px * depth * body_size_mult
	return size.x * BODY_STAGE_RATIO * body_scale * depth * body_size_mult


## 捕食決策（§3）：貼身 → 嘴吸；臂展內 → 觸手／撲食隨機；更遠 → 先爬。
## 回傳 true 表示已接手演出，呼叫端可以從場上移除該食物。
func eat_at(world_pos: Vector2, food_color: Color) -> bool:
	# 亂跑不可打斷（owner 定案）：驚嚇期間一律不進食。
	if _act == Act.FLEE:
		return false
	var r := _body_radius()
	var w := r * 2.0
	var d := _body_center().distance_to(world_pos) - r
	if d <= w * 0.35:
		_start_absorb(food_color, false)
		return true
	if d <= w * ARM_REACH:
		_pick_close_move(world_pos, food_color)
		return true
	_start_crawl(world_pos, food_color)
	return true


## 臂展內：觸手抓與撲食隨機各半（owner 2026-12-25 11:52 定案）。
func _pick_close_move(world_pos: Vector2, food_color: Color) -> void:
	if randf() < 0.5:
		_start_tentacle(world_pos, food_color)
	else:
		_start_pounce(world_pos, food_color)


## 暴風吸入（§3）：半徑 2.5W，一次吸光，可被中斷（與亂跑不同）。
func eat_storm(food_color: Color) -> void:
	_start_absorb(food_color, true)


## 驚嚇亂跑（§4⑤）：不可被點擊打斷，軟牆反彈，結束自動回呼吸。
func flee(away_from: Vector2) -> void:
	if _act == Act.FLEE:
		return
	_act = Act.FLEE
	_act_t = 0.0
	_act_dur = 0.0
	_deform_scale = Vector2.ONE
	_air_lift = 0.0
	_tentacle_k = 0.0
	_flee_segs.clear()
	var dir := (_body_center() - away_from)
	if dir.length() < 1.0:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var segs := randi_range(3, 5)
	for i in range(segs):
		var ang := dir.angle() + randf_range(-1.15, 1.15)
		_flee_segs.append({
			"dir": Vector2(cos(ang), sin(ang)),
			"dur": randf_range(0.25, 0.5),
		})
	queue_redraw()


func _start_absorb(food_color: Color, storm: bool) -> void:
	# 只有龍捲風吸食才進入「消化」狀態（含冷卻）；一般咬一口只演咀嚼，不上鎖。
	if storm:
		_digest_lock = STORM_DIGEST_TIME
	_act = Act.ABSORB
	_act_t = 0.0
	_act_dur = 1.05 if storm else 0.34
	_deform_scale = Vector2.ONE
	_air_lift = 0.0
	_tentacle_k = 0.0
	_start_chew(food_color, CHEW_BURST_DUR if storm else CHEW_SINGLE_DUR,
		2.0 if storm else 1.0)
	queue_redraw()


func _start_tentacle(world_pos: Vector2, food_color: Color) -> void:
	_act = Act.TENTACLE
	_act_t = 0.0
	# 依距離給時長：2.0W 的臂展若固定 0.56s，遠端會變成伸太快的橡皮手。
	_act_dur = clampf(0.40 + _body_center().distance_to(world_pos) / 900.0, 0.40, 0.85)
	_deform_scale = Vector2.ONE
	_air_lift = 0.0
	_tentacle_k = 0.0
	# 存的是 local 座標的目標點（不含位移），_draw 內再與 origin 相減。
	var local := world_pos - global_position
	_tentacle_aim = local
	_tentacle_side = -1.0 if local.x < 0.0 else 1.0
	_lean_dir = _tentacle_side
	_start_chew(food_color, CHEW_SINGLE_DUR * 0.7, 0.7)
	queue_redraw()


func _start_pounce(world_pos: Vector2, food_color: Color) -> void:
	_act = Act.POUNCE
	_act_t = 0.0
	_act_dur = 0.75
	_deform_scale = Vector2.ONE
	_tentacle_k = 0.0
	var center := _body_center()
	var dir := world_pos - center
	if dir.length() < 1.0:
		dir = Vector2.RIGHT * _lean_dir
	_lean_dir = -1.0 if dir.x < 0.0 else 1.0
	# 停在目標前方 0.6R 處，不要整隻壓在食物上。
	var travel := dir.length() - _body_radius() * 0.6
	travel = clampf(travel, 0.0, 900.0)
	_to_pos = _deform_offset + dir.normalized() * travel
	_start_chew(food_color, CHEW_SINGLE_DUR * 0.8, 0.8)
	queue_redraw()


func _start_crawl(world_pos: Vector2, food_color: Color) -> void:
	_act = Act.CRAWL
	_act_t = 0.0
	_deform_scale = Vector2.ONE
	_air_lift = 0.0
	_tentacle_k = 0.0
	_has_pending = true
	_pending_target = world_pos
	_pending_color = food_color
	var center := _body_center()
	var dir := world_pos - center
	if dir.length() < 1.0:
		dir = Vector2.RIGHT * _lean_dir
	_crawl_dir = dir.normalized()
	_lean_dir = -1.0 if _crawl_dir.x < 0.0 else 1.0
	_crawl_from = _deform_offset
	# 爬到「臂展內」就停（不要把整段路走完，留給觸手／撲食收尾）。
	var stop_at := _body_radius() * (1.0 + ARM_REACH * 1.6)
	var travel := maxf(0.0, dir.length() - stop_at)
	_to_pos = _deform_offset + _crawl_dir * travel
	_crawl_speed = 460.0
	# 速度不是獨立參數：波紋頻率由位移量反推，位移與相位才不會脫鉤
	# （規格 §4④ 鐵則，避免滑步）。1px 位移 = 固定弧度。
	_act_dur = maxf(0.16, travel / _crawl_speed)
	var crawl_spd := travel / _act_dur
	# 相位推進速度 = 位移速度 × 常數 → 慢爬紋慢、衝刺紋快。
	_crawl_phase_rate = maxf(1.5, crawl_spd * 0.0062)
	if travel <= 1.0:
		# 已經在臂展內：直接交給觸手／撲食，不停在原地爬。
		_reset_act()
		_pick_close_move(_pending_target, _pending_color)
		return
	_crawl_phase = 0.0
	queue_redraw()


func _clamp_offset() -> void:
	var r := _body_radius() * 0.55
	var rect := _field
	if not _field_ready:
		rect = get_viewport_rect()
	# 位移是相對 Control 原點，先把允許範圍換到同樣的相對座標。
	var base := global_position + Vector2(size.x * center_ratio.x, _center_y())
	var lo := rect.position + Vector2(r, r) - base
	var hi := rect.position + rect.size - Vector2(r, r) - base
	var before := _deform_offset
	_deform_offset.x = clampf(_deform_offset.x, lo.x, maxf(lo.x, hi.x))
	_deform_offset.y = clampf(_deform_offset.y, lo.y, maxf(lo.y, hi.y))
	if not before.is_equal_approx(_deform_offset):
		# 撞軟牆：阻尼壓扁，複用 §4③ 的曲線，不扣血不暈。
		_wall_hit = 1.0
		_kick_impact(0.6, _deform_offset - before)


func _reset_act() -> void:
	_act = Act.NONE
	_act_t = 0.0
	_deform_scale = Vector2.ONE
	_air_lift = 0.0
	_tentacle_k = 0.0
	_has_pending = false


## ===== 除錯（只在 debug build 由 page 呼叫）=====
## 讓 owner 不用等隨機，能指定每個動作單獨看。
## action: absorb / tentacle / pounce / crawl / flee / storm
func debug_force(action: String, world_pos: Vector2, food_color: Color) -> void:
	match action:
		"absorb":
			_start_absorb(food_color, false)
		"tentacle":
			_start_tentacle(world_pos, food_color)
		"pounce":
			_start_pounce(world_pos, food_color)
		"crawl":
			_start_crawl(world_pos, food_color)
		"flee":
			flee(world_pos)
		"storm":
			eat_storm(food_color)


## ===== 場上食物（任意丟）=====

## 丟一顆食物到場上（local 座標）。稀有度只影響「吃得比較大口」與排序權重，
## 不做硬插隊（規格 §3：避免前面普通食物被晾著的怪畫面）。
func drop_food(local_pos: Vector2, food_color: Color, rarity: int = 1,
		food_id: String = "", kind: String = "") -> void:
	_drops.append({
		"p": local_pos,
		"col": food_color,
		"rarity": rarity,
		"t": 0.0,
		# 深度：食物掉在畫面的哪個高度，就屬於那一層（越下方越大）。
		"z": z_from_screen_y(local_pos.y),
		# food_id → assets/food/<id>.png（料理自己帶圖）；kind → 程式替代品。
		"food_id": food_id,
		"kind": kind,
	})
	queue_redraw()


func drop_count() -> int:
	return _drops.size()


## 挑下一個要吃哪顆：距離近的先吃、稀有往前排一點，但不硬插隊。
func _pick_drop() -> int:
	if _drops.is_empty():
		return -1
	var body_c := Vector2(size.x * center_ratio.x, _center_y()) + _deform_offset
	var best := -1
	var best_score := -1e9
	var max_d := 1.0
	for d in _drops:
		max_d = maxf(max_d, (d["p"] as Vector2).distance_to(body_c))
	for i in range(_drops.size()):
		var d2: Dictionary = _drops[i]
		var dist := (d2["p"] as Vector2).distance_to(body_c) / max_d
		var rar := clampf(float(d2["rarity"]) / 6.0, 0.0, 1.0)
		var wait := clampf(float(d2["t"]) / 3.0, 0.0, 1.0)
		var score := 0.62 * (1.0 - dist) + 0.28 * rar + 0.10 * wait
		if score > best_score:
			best_score = score
			best = i
	return best


func _start_chew(food_color: Color, duration: float, power: float) -> void:
	_chew_color = food_color
	_chew_t = 0.0
	_chew_dur = duration
	if SHOW_FOOD_IN_BODY:
		_food_color = food_color
		_food_t = 0.0
		_burst = power >= 2.0
	_spawn_eat_sparks(food_color, power)
	queue_redraw()


## 粒子：從嘴巴外緣往斜上/斜下噴，受一點重力後淡出。
## 用固定順序的偽亂數表（seed 由 _chew_dur 與索引決定）避免每幀跳動。
func _spawn_eat_sparks(food_color: Color, power: float) -> void:
	# radius 在 _draw 才存在；第一次餵食前就先畫過一帧，所以 _draw_radius 一定有值。
	# 保險起見仍給一個以控制項尺寸推算的後備值。
	var radius := _draw_radius
	if radius <= 0.0:
		radius = size.x * BODY_STAGE_RATIO * body_scale * body_size_mult
	var count := int(12.0 * power)
	var table := [0.13, 0.71, 0.35, 0.88, 0.52, 0.24, 0.66, 0.41,
		0.95, 0.08, 0.60, 0.77, 0.31, 0.49, 0.83, 0.19]
	for i in range(count):
		var t: float = table[i % table.size()]
		# 角度鋪滿嘴的上半圈再多一點（-2.9…-0.24 rad），避免全部擠成一條弧帶。
		var ang := lerpf(-2.90, -0.24, t)
		var speed := lerpf(90.0, 230.0, t) * power
		# 起點貼在嘴緣：嘴的半寬 = radius*0.33*0.5、半高 = radius*0.245*0.5。
		# 每顆再往外錯開 0.85…1.25 倍，粒子才不會排成一條整齊的線。
		# 一定要 ≥1.15：嘴巴的洞是實心深色，粒子若從洞內出生會整片壓住嘴巴，
		# 讀成「嘴裡冒泡」而不是「噴出碎屑」。
		var stagger := lerpf(1.18, 1.62, fmod(t * 7.0, 1.0))
		var rim := Vector2(cos(ang) * radius * 0.165, sin(ang) * radius * 0.1225) * stagger
		# 切線速度：純徑向噴射會讓粒子沿嘴緣排成一條弧帶，看起來像「嘴巴發光」
		# 而不是「碎屑炸開」。加一股正負交錯的側向才散得開。
		var dir := Vector2(cos(ang), sin(ang))
		var tan_dir := Vector2(-dir.y, dir.x)
		var tang := lerpf(-130.0, 130.0, fmod(t * 13.0, 1.0)) * power
		_eat_sparks.append({
			"p": rim,
			"v": dir * speed + tan_dir * tang,
			"life": 0.0,
			"max": lerpf(0.46, 0.86, t),
			# 半徑以身體半徑為基準（不是固定像素），才不會在大史萊姆身上變成芝麻。
			"r": 0.0,
			"r_base": lerpf(0.042, 0.085, t) * power,
			"col": food_color.lerp(Color(1, 1, 1, 1), 0.55 if i % 3 == 0 else 0.0),
			"t": t,
		})


func _advance_eat_sparks(delta: float) -> void:
	if _eat_sparks.is_empty():
		return
	var keep: Array[Dictionary] = []
	for sp in _eat_sparks:
		sp["life"] = float(sp["life"]) + delta
		if float(sp["life"]) >= float(sp["max"]):
			continue
		sp["v"] = (sp["v"] as Vector2) + Vector2(0.0, 180.0 * delta)
		sp["p"] = (sp["p"] as Vector2) + (sp["v"] as Vector2) * delta
		keep.append(sp)
	_eat_sparks = keep


## 咀嚼曲線：0→1→0 重複 CHEW_CYCLES 次，最後收成微笑。
func _chew_curve() -> float:
	if _chew_t < 0.0:
		return 0.0
	var k := clampf(_chew_t / _chew_dur, 0.0, 1.0)
	# 尾巴 18% 收口，避免最後一格還大開
	var kk := minf(k / 0.82, 1.0)
	return 0.5 + 0.5 * cos(TAU * CHEW_CYCLES * kk)


func set_cosmetics(new_headwear: String, new_expression: String) -> void:
	headwear_id = new_headwear
	expression_id = new_expression
	queue_redraw()


func set_body_color(color: Color) -> void:
	body_color = color
	var prev_key := _body_key
	_body_key = _nearest_body_key(color)
	# 換色要重描剪影：_body_outline 以 key 快取，但貼圖若被替換
	# （美術換版）同一 key 也會過期，這裡一併清掉。
	if prev_key != _body_key:
		_body_outline.erase(_body_key)
	queue_redraw()


## 11 色貼圖的鍵值：用色相比對（不看明度，避免深色被歸到別色）。
func _nearest_body_key(color: Color) -> String:
	var h := color.h
	if color.s < 0.08:
		return _body_key
	var best := _body_key
	var best_d := 9.0
	for k: String in BODY_KEYS:
		var ref := _body_ref_hue(k)
		var d := absf(wrapf(h - ref, -0.5, 0.5))
		if d < best_d:
			best_d = d
			best = k
	return best


func _body_ref_hue(k: String) -> float:
	## 依 11 色貼圖主色實採的 HSV 色相（tools/slime_body_pipeline.py 同步輸出）。
	match k:
		"blue": return 0.542
		"cyan": return 0.514
		"teal": return 0.456
		"green": return 0.332
		"lime": return 0.204
		"yellow": return 0.124
		"orange": return 0.067
		"red": return 0.979
		"pink": return 0.885
		"magenta": return 0.820
		_: return 0.673   # purple


func _ensure_body_tex() -> void:
	if _body_tex.size() == BODY_KEYS.size():
		return
	for k: String in BODY_KEYS:
		if _body_tex.has(k):
			continue
		var path := "res://assets/body/body_%s.png" % k
		if ResourceLoader.exists(path):
			_body_tex[k] = load(path)


## 設定體型倍率（帶平滑過渡，避免升級瞬間「啪」地變大）。
func set_body_scale(scale: float) -> void:
	var target := clampf(scale, 0.5, 2.5)
	if is_equal_approx(target, body_scale):
		return
	body_scale = target
	queue_redraw()


func set_looks(ids: Array) -> void:
	look_ids.clear()
	for item: Variant in ids:
		var id := str(item)
		if not id.is_empty() and not look_ids.has(id):
			look_ids.append(id)
	queue_redraw()


func _draw() -> void:
	var size := get_size()
	# 每幀重算觸手幾何（一張圖內 mesh 與接合橋接共用同一份）。
	_tent_geom_key = ""
	_grip_render_mix = 0.0

	# ===== 2.5D 淺暖色舞台（對齊《史萊姆測試完成1》）=====
	# 只畫在 SlimeView 自己的矩形內：淡暖底 + 細點陣 + 上下導引線，
	# 不碰 page 的 HUD／分頁／底部面板，也不引入綠系色票。
	_draw_stage_bg(size)
	_draw_storm_swirl()

	var center := Vector2(size.x * center_ratio.x, _center_y())
	# 2.5D 繪製順序：先畫比史萊姆「遠」的食物，身體畫完再畫比它「近」的，
	# 這樣近處食物會蓋住史萊姆，遠處食物被史萊姆蓋住。
	_draw_drops(false)
	# 2.5D：半徑以「舞台寬 × 0.14」為基準，再用深度縮放。
	# base_radius_px 由 page 依舞台寬設定，兩條路都乘同一條 z 曲線。
	var depth_k := z_scale(_slime_z())
	var base_radius := size.x * BODY_STAGE_RATIO * body_scale * depth_k * body_size_mult
	if base_radius_px > 0.0:
		base_radius = base_radius_px * depth_k * body_size_mult

	# 呼吸 + 跳躍位移
	var breathe := sin(_bounce_t * 1.8) * 0.012
	var lift := -absf(sin(_bounce_t * 3.0)) * 0.0
	var squash := 1.0 + breathe + _bounce_strength * 0.06
	var stretch := 1.0 - breathe - _bounce_strength * 0.04
	var radius := base_radius * (1.0 + _bounce_strength * 0.08)
	# 2.5D：站得越遠（z 越小）畫得越小；只影響半徑，物理與判定用
	# 同一顆 radius，因此點擊判定會自動跟著縮小，不必另外乘。
	# （半徑本身已含 z 縮放：見 _body_radius，這裡不重複乘。）
	_draw_radius = radius
	var origin := center + Vector2(0, lift - _bounce_strength * 18.0)
	# 型變動作（PLAN_deform_v1）：位移、抬升、非等比縮放都乘在這兒，
	# 讓陰影/高光/臉/觸手跟著同一組變換，不會各部分各自漂移。
	if _deform_scale != Vector2.ONE:
		# 身體只有 0.14 舞台寬（約 151px 半徑）時，原本 5% 的形變肉眼幾乎看不到。
		# 依比例放大形變幅度（不動位移，只放大胖瘦），自主動作才讀得出來。
		squash *= 1.0 + (_deform_scale.x - 1.0) * DEFORM_GAIN
		stretch *= 1.0 + (_deform_scale.y - 1.0) * DEFORM_GAIN
	# 撞擊形變（動畫）：flat=1 水平被壓 → 變窄變高；flat=0 垂直被壓 → 變扁變寬。
	# 形變量來自 _impact_amt()（壓進 → 回彈 → 過衝 → 收乾），不是單幀定格。
	var impact_vscale := 1.0
	var imp := _impact_amt()
	_impact_now = imp
	var imp_w := 1.0
	var imp_h := 1.0
	if absf(imp) > 0.0005:
		# 允許負值（回彈時反向拉長），但夾住上限避免極端狀況把身體拉爛。
		var k := clampf(imp, -0.35, 1.0) * IMPACT_SQUASH_MAX
		var hk := k * _impact_flat
		var vk := k * (1.0 - _impact_flat)
		# 體積守恆（owner 2026-12-29 參考圖）：壓哪邊、另一邊就等量鼓出來。
		# 用 1/(1-k) 反算而不是「1+k」，被壓那側的視覺面積才是真的不變。
		var w_sq := 1.0 - hk
		var h_sq := 1.0 - vk
		var w_grow := 1.0 / maxf(0.55, w_sq)
		var h_grow := 1.0 / maxf(0.55, h_sq)
		squash *= w_sq * h_grow
		stretch *= h_sq * w_grow
		impact_vscale = h_sq * w_grow
		imp_w = w_sq * h_grow
		imp_h = h_sq * w_grow
	_imp_w = imp_w
	_imp_h = imp_h
	# 被推離撞擊面：整個身體沿法向往內彈一小段（參考圖撞到牆會「插進去再彈出」）。
	var impact_nudge := Vector2.ZERO
	var impact_drop := 0.0
	if absf(imp) > 0.0005:
		if _impact_flat > 0.5:
			impact_nudge = _impact_axis * imp * radius * 0.10
		else:
			# 垂直壓扁時把身體往下補回，底線貼住地面，不會「浮空再落下」。
			impact_drop = radius * (1.0 - impact_vscale) * 0.92

	# 五官跟隨撞擊變形（owner：眼睛要一起被壓扁/拉長，不能只有身體在動）。
	# 刻意只吃「撞擊」那一段（imp_w/imp_h），不含呼吸與自主動作 ——
	# 否則平常待機時臉也會被放大 1.7 倍形變跟著扭，偏離已定案的畫面。
	# 飛行/拖曳形變以原型體積守恆比例直接套用，避免 DEFORM_GAIN 再放大。
	var throw_sy: float = _throw_scale_y if _act == Act.NONE else 1.0
	if _impact_t >= 0.0 and _impact_flat > 0.5:
		throw_sy = 1.0 # 撞牆只使用既有的水平壓縮，不疊兩種彈簧。
	var throw_sx: float = 1.0 / maxf(0.65, throw_sy)
	var contact_stretch: float = stretch
	squash *= throw_sx
	stretch *= throw_sy
	# 地面壓扁固定底部；天花板壓扁改為近似固定頭頂，讓下半身鼓起。
	var squash_anchor: float = 0.92
	if _ceiling_visual_t > 0.0 and throw_sy < 1.0 and _height_z > 0.0:
		var anchor_mix: float = clampf(_ceiling_visual_t / CEILING_VISUAL_DUR, 0.0, 1.0)
		squash_anchor = lerpf(0.92, -0.61, anchor_mix)
	impact_drop += radius * contact_stretch * (1.0 - throw_sy) * squash_anchor
	_face_sx = lerpf(1.0, imp_w, IMPACT_EYE_K) * throw_sx
	_face_sy = lerpf(1.0, imp_h, IMPACT_EYE_K) * throw_sy
	# 帽子等配件要知道「頭頂現在在哪」：用身體真正的 stretch，不是五官的折扣值。
	_body_sy = stretch

	origin += _deform_offset + impact_nudge + Vector2(0.0, impact_drop + _air_lift - _height_z)

	# 地面陰影（貼在身體底部，不隨尖頂浮動）
	# 跳躍時陰影留在地面：不吸 _air_lift，改用半徑縮小表示離地高度。
	# 離地高度統一由 heightZ 決定（2.5D 拋投）；_air_lift 是型變動作的短暫抬升。
	var air_k := clampf(maxf(_height_z, absf(_air_lift)) / maxf(1.0, SHADOW_H_REF), 0.0, 1.0)
	# 影子整個沉到輪廓下方：抬高會被身體壓住看不到，但上緣若切進身體
	# 就會沿著下緣出現一條深色帶（看起來像黑色塗層）。
	# 依高度縮放：越高影子越小越淡（claw.js renderSlime 的 0.56／0.64 係數）。
	var shadow_scale := 1.0 - air_k * 0.56
	# 淺暖底（舞台）上 0.24 會糊掉，乘 1.45 才看得出「貼地」；
	# 深色卡片底維持原值，不动既有手感。
	var shadow_boost := 1.45 if _stage_light else 1.0
	var shadow_alpha := clampf(0.24 * (1.0 - air_k * 0.64) * shadow_boost, 0.0, 0.55)
	var shadow_w := radius * 1.42 * squash * shadow_scale
	# 陰影留在「地面平面」，不可跟著 heightZ / air_lift 飛起來。
	# 原版畫在 0.96R，身體底緣 0.92R → 只看得到影子最下緣一小條，
	# 加上貼圖底部那圈淡白焦散，讀起來就是「身體浮在影子上面」。
	var contact_y := center.y + radius * 0.92 * contact_stretch + _deform_offset.y
	var shadow_y := contact_y + radius * 0.01
	draw_set_transform(Vector2(origin.x, shadow_y), 0.0, Vector2(1.0, 0.26))
	# 深藍陰影（定案色票配套）：不用原本偏綠的 (0.06,0.18,0.13)。
	draw_circle(Vector2.ZERO, shadow_w * 0.5, Color(0.03, 0.13, 0.26, shadow_alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 接觸暗部：貼著底緣一小圈，把「落地」寫死；離地時自動消失。
	if air_k < 0.9:
		var contact_a := clampf(0.30 * (1.0 - air_k) * shadow_boost, 0.0, 0.55)
		draw_set_transform(Vector2(origin.x, contact_y), 0.0, Vector2(1.0, 0.18))
		draw_circle(Vector2.ZERO, radius * 0.80 * squash, Color(0.02, 0.09, 0.19, contact_a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	_draw_throw_trail()
	# 只偏移可見身體；地面影子與物理位置保留原座標。
	origin = _prepare_grip_render(origin, radius, stretch)
	# 最後一層視覺保險：極端拉伸／畫面改尺寸時，任何可見頭頂仍留在舞台。
	# 只移動繪製中心，不回寫物理或改變拖曳速度，陰影也留在原位。
	if _height_z > 0.0 or _dragging or _air_mode:
		var stage_top: float = maxf(0.0, _field.position.y - global_position.y) if _field_ready else 0.0
		var top_clearance: float = radius * stretch * (0.75 if _body_tex.get(_body_key, null) != null else 1.34)
		if not headwear_id.is_empty() or look_ids.has("crown"):
			top_clearance = maxf(top_clearance, radius * (1.12 * stretch + 0.40))
		var visible_top: float = origin.y - top_clearance
		if _grip_render_mix > 0.001:
			visible_top = minf(visible_top, _grip_render_top)
		var correction: float = maxf(0.0, stage_top + 2.0 - visible_top)
		origin.y += correction
		if _grip_render_mix > 0.001:
			_grip_render_origin.y += correction
			_grip_render_top += correction
			_grip_render_bottom += correction
	# 身體：底部圓潤、上方略尖的果凍形
	var pts := PackedVector2Array()
	var segments := 56
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		# Godot 的 +Y 朝下：sin(a) < 0 才是畫面上半部。
		# 尖頂要長在上方，所以對上半部拉長；底部則略壓平（坐在地上）。
		var sx := cos(a) * radius * squash
		var sy := sin(a) * radius * stretch
		if sin(a) < 0.0:
			# 越靠近正上方拉得越長，做出史萊姆的錐形頭
			var t := -sin(a)
			sy *= 1.0 + 0.34 * pow(t, 3.0)
			# 同時往內收一點，讓尖頂不會太寬
			sx *= 1.0 - 0.20 * pow(t, 6.0)
		else:
			# 底部微壓扁
			sy *= 0.92
		pts.append(origin + Vector2(sx, sy))

	# 合併填色（方案 A-1）：本體輪廓 ∪ 觸手膠囊 → fillet 圓角 → 整塊只填一次。
	# 取消外描邊（owner 定案：無框、alpha 1.0 實心輪廓、不用淡出霧邊）。
	var used_tex := _draw_composite(origin, radius, squash, stretch, pts)

	# 高光（左上）：只有退回多邊形時才畫；貼圖本身已烤好高光，
	# 再疊兩顆白圓會變成「貼紙」而不是同一個材質。
	if not used_tex:
		draw_circle(origin + Vector2(-radius * 0.34, -radius * 0.46), radius * 0.16,
			Color(1, 1, 1, 0.45))
		draw_circle(origin + Vector2(-radius * 0.12, -radius * 0.62), radius * 0.065,
			Color(1, 1, 1, 0.32))

	if SHOW_FOOD_IN_BODY:
		_draw_food(_grip_warp_point(origin), radius, squash, stretch)
	_draw_storm_fx()
	# 近處的食物壓在身體上面（遠處的已在身體之前畫過），做出 2.5D 遮擋。
	_draw_drops(true)
	_draw_looks(origin, radius)
	_draw_face(origin, radius)
	_draw_headwear(origin, radius)
	_draw_throw_drops()


## ===== 方案 A-1：幾何聯集 + fillet，先合併填色、不加任何描邊 =====
## owner 2026-12-28 定案：取消 #062B4D 硬外框，靠實心輪廓（alpha 1.0）
## 與貼圖／漸層本身的明暗表現立體感；禁用淡出霧邊。
## 觸手不再自帶 stroke／圓頭／根部 alpha 淡出 —— 那三者就是接縫來源。
## 交界圓角半徑（身半徑倍數）。0.10 只能做出「接上去」的凹角，
## 0.13 才讀成圖一那種「膠體從身體流出去」的寬黏合。
const FILLET_RATIO: float = 0.13
## 調校台匯出的 TENTACLE_ROOT_K = 0.9 只當「外緣上限」，不直接採用：
## 根部一律往身體內側收斂，並依體型壓一條安全上限
## （小體型 0.26R、滿體型 0.58R），避免加粗根部（1.55x）露成一顆小圓球。
const TENTACLE_ROOT_K: float = 0.9
const TENTACLE_ROOT_REF_R: float = 96.0
const TENTACLE_ROOT_MIN_RATIO: float = 0.26
const TENTACLE_ROOT_MAX_RATIO: float = 0.58
## 貼地滑行摩擦：亂丟OK.html 原型 pow(0.08, dt)，不再使用舊調校倍率。
const SLIDE_FRICTION: float = 0.08 # 亂丟OK.html 的定案摩擦

## 取聯集／偏移後面積最大的一塊（觸手可能讓結果變成多個 poly）。
func _largest_poly(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_a := -1.0
	for p: PackedVector2Array in polys:
		if p.size() < 3:
			continue
		var a := _poly_area(p)
		if a > best_a:
			best_a = a
			best = p
	return best


func _poly_area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(p.size()):
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		s += a.x * b.y - b.x * a.y
	return absf(s) * 0.5


## 身體空間的顏色函數：觸手與本體共用同一組色階，交界才不會有第二種色。
## 色值是 body_blue.png 的實測值（中心 #44B7EB、邊緣 #62CAF7）+ 左上高光。
func _body_pal(key: String) -> Dictionary:
	var d: Variant = BODY_PALETTE.get(key, null)
	return d if d is Dictionary else BODY_PALETTE["blue"]


func _body_main_color() -> Color:
	return Color(_body_pal(_body_key)["main"])


func _body_rim_color() -> Color:
	return Color(_body_pal(_body_key)["rim"])


## 觸手色 = 亮帶往主色混 25%。
func _tentacle_color() -> Color:
	var pal := _body_pal(_body_key)
	return (Color(pal["band"])).lerp(Color(pal["main"]), TENTACLE_BAND_MIX)


func _body_space_color(p: Vector2, origin: Vector2, radius: float) -> Color:
	## 2026-12-29 換新母圖後，色階改為「依 11 色實採」：
	## main 為中段基準、band 為內圈亮帶、rim 為外描邊。
	## 觸手與 fillet 交界取 band→main 的混色，與亮帶同一色系，因此沒有第二種色階。
	var pal := _body_pal(_body_key)
	var c_top := Color(pal["band"])
	var c_light := Color(pal["band"]).lerp(Color(pal["main"]), 0.55)
	var c_mid := Color(pal["main"])
	var c_edge := Color(pal["main"]).lerp(Color(pal["rim"]), 0.45)
	var c_deep := Color(pal["rim"])
	var rel := p - origin
	# 夾在 1.0：觸手末端離原點約 2.6R，若不夾會落到 c_deep，末端發黑。
	var d := minf(1.0, rel.length() / maxf(1.0, radius))
	var c := c_top.lerp(c_light, clampf((d - 0.20) / 0.30, 0.0, 1.0))
	c = c.lerp(c_mid, clampf((d - 0.50) / 0.30, 0.0, 1.0))
	c = c.lerp(c_edge, clampf((d - 0.82) / 0.14, 0.0, 1.0))
	c = c.lerp(c_deep, clampf((d - 0.97) / 0.03, 0.0, 1.0))
	# 底部焦散反光：玻璃球下緣被地面反打回來的淡亮帶光。
	var caustic := clampf((rel.y / maxf(1.0, radius) - 0.30) / 0.55, 0.0, 1.0)
	c = c.lerp(Color(pal["band"]), caustic * 0.28)
	# 左上高光（與貼圖烤好的高光同位置）。
	var hl := Vector2(-0.46, -0.56)
	var hl_d := (rel / maxf(1.0, radius) - hl).length()
	c = c.lerp(Color(1, 1, 1), clampf(1.0 - hl_d / 0.42, 0.0, 1.0) * 0.55)
	return c


## 清理多邊形：移除相鄰重複點（<0.01px）與首尾重複的收尾點。
## Geometry2D.triangulate_polygon 遇到重合頂點會直接回空陣列，
## 這裡先擋掉，才不會在 _fill_gradient 裡白跑一圈。（e9e3ba1 漏抄這支，
## 造成 web 版 "Function _sanitize_poly() not found" 的整包編譯失敗。）
func _sanitize_poly(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		if not (is_finite(p.x) and is_finite(p.y)):
			return PackedVector2Array()
		if out.size() == 0 or out[out.size() - 1].distance_squared_to(p) > 0.0001:
			out.append(p)
	# 首尾重合：三角化時會被視為退化邊。
	if out.size() >= 2 and out[0].distance_squared_to(out[out.size() - 1]) <= 0.0001:
		out.remove_at(out.size() - 1)
	return out


## 只在幾何無效時記一次來源；不把退化／自交的輪廓送入渲染器。
var _invalid_poly_sources: Dictionary = {}


func _draw_checked_color_polygon(poly: PackedVector2Array, color: Color, source: String) -> void:
	var points: PackedVector2Array = _sanitize_poly(poly)
	if points.size() >= 3 and Geometry2D.triangulate_polygon(points).size() >= 3:
		draw_colored_polygon(points, color)
		return
	if not _invalid_poly_sources.has(source):
		_invalid_poly_sources[source] = true
		push_warning("SlimeView: invalid polygon in %s (%d points)" % [source, poly.size()])


func _fill_gradient(poly: PackedVector2Array, origin: Vector2, radius: float) -> void:
	var src := _sanitize_poly(poly)
	if src.size() < 3:
		return
	var idx := Geometry2D.triangulate_polygon(src)
	if idx.size() < 3:
		var hull := Geometry2D.convex_hull(src)
		if hull.size() >= 2 and hull[0].is_equal_approx(hull[hull.size() - 1]):
			hull.remove_at(hull.size() - 1)
		src = _sanitize_poly(hull)
		if src.size() < 3:
			return
		idx = Geometry2D.triangulate_polygon(src)
		if idx.size() < 3:
			return
	## 已有合法三角形索引；直接畫三角形，不讓 draw_polygon 再次三角化。
	for t in range(0, idx.size() - 2, 3):
		var a := src[idx[t]]
		var b := src[idx[t + 1]]
		var c := src[idx[t + 2]]
		var area: float = (b - a).cross(c - a)
		if not is_finite(area) or absf(area) < 0.01:
			continue
		draw_primitive(PackedVector2Array([a, b, c]), PackedColorArray([
			_body_space_color(a, origin, radius),
			_body_space_color(b, origin, radius),
			_body_space_color(c, origin, radius)]), PackedVector2Array())


## 觸手膠囊（沿二次貝茲取樣、寬度線性收細），回傳單一封閉多邊形。
## width_k < 1 時沿同一條中線做內縮版本 —— 內芯與外管共用中心線，
## 才不會出現「芯偏心」的歪管。
## ⚠️ 這是舊的「多邊形 → 三角化」路線，僅在 TENT_MESH_RENDER = false 時作為回退。
## 正式路線見 _draw_tentacle_mesh()：固定拓撲 ArrayMesh，不再逐幀三角化輪廓。
func _tentacle_capsule(origin: Vector2, radius: float, width_k: float = 1.0) -> PackedVector2Array:
	var k := clampf(_tentacle_k, 0.0, 1.0)
	var w := radius * 2.0
	var aim := _tentacle_aim - origin
	if aim.length() < 1.0:
		var s := 1.0 if _tentacle_side >= 0.0 else -1.0
		aim = Vector2(s, 0.0) * w
	var max_len := w * ARM_REACH
	var dir := aim.normalized()
	var reach := clampf(aim.length(), 0.0, max_len) * k
	# 觸手錨點：不推到外緣（TENTACLE_ROOT_K=0.9 只作上限），改往身體內側收斂。
	# 依體型壓安全上限：小體型 0.26R、滿體型 0.58R，再加一道絕對夾制，
	# 確保加粗的根部（1.55x）永遠埋在身體裡，正下方不會露圓球或長柄。
	var edge_dir := aim.normalized() if aim.length() > 1.0 else Vector2(_tentacle_side, 0.0)
	var size_k := clampf(radius / TENTACLE_ROOT_REF_R, 0.0, 1.0)
	var safe_k := lerpf(TENTACLE_ROOT_MIN_RATIO, TENTACLE_ROOT_MAX_RATIO, size_k)
	var root_k := minf(minf(safe_k, TENTACLE_ROOT_K), TENTACLE_ROOT_MAX_RATIO)
	# 垂直方向再收一階（0.72 係數），避免正下方拉出長柄。
	var root := origin + Vector2(edge_dir.x * radius * root_k, edge_dir.y * radius * root_k * 0.72)
	var tip := root + dir * reach
	var mid := root.lerp(tip, 0.5) + Vector2(-dir.y, dir.x) * radius * 0.16 * k
	var thick := radius * 0.115
	var segs := 20
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var prev := root
	for i in range(segs + 1):
		var u := float(i) / float(segs)
		var p := _quad_bezier(root, mid, tip, u)
		var nx := Vector2(-(p - prev).y, (p - prev).x)
		if nx.length() < 0.001:
			nx = Vector2(-dir.y, dir.x)
		nx = nx.normalized()
		# 根部加粗（1.55 → 1.0）：離開身體那一段自然鼓成 fillet，不是插上去的管子。
		var base := lerpf(1.95, 1.0, clampf(u / 0.42, 0.0, 1.0))
		# width_k 一律當「相對全寬的半寬比例」：1.0 = 外管、0.35 = 內芯。
		var hw := thick * base * (1.0 - 0.18 * u) * width_k
		left.append(p + nx * hw)
		right.append(p - nx * hw)
		prev = p
	right.reverse()
	var poly := left
	# 末端圓頭：沿 tip 補半圈，聯集後才不會是「被切斷的平口」。
	var cap_dir := (tip - _quad_bezier(root, mid, tip, 0.94))
	if cap_dir.length() < 0.001:
		cap_dir = dir
	var ca := cap_dir.angle()
	var tip_r := thick * 0.60 * width_k
	for i in range(1, 9):
		var aa := ca - PI * 0.5 + PI * float(i) / 9.0
		poly.append(tip + Vector2(cos(aa), sin(aa)) * tip_r)
	poly.append_array(right)
	# 觸手是軟組織：跟身體一起吃撞擊形變，但用「延遲版」的比例（_tent_sx/_tent_sy），
	# 所以身體回彈的瞬間觸手還留著上一格的彎曲，交接處不會硬切。
	if absf(_tent_sx - 1.0) > 0.001 or absf(_tent_sy - 1.0) > 0.001:
		for i in range(poly.size()):
			var rel := poly[i] - origin
			poly[i] = origin + Vector2(rel.x * _tent_sx, rel.y * _tent_sy)
	return poly


## 貼圖可見輪廓的近似多邊形（略縮 2%，確保整塊被貼圖蓋住）。
## 依美術 bbox：可見寬 = 2R、可見高 = 760:590、下緣在 origin.y + 0.92R。
## 貼圖真實輪廓快取（每次換色由 alpha 現描，不寫死比例）。
## key → { pts: PackedVector2Array(正規化 x∈[-1,1]、y∈[0,1] 由上到下),
##         w, h, top, bottom }（w/h/top/bottom 是原始像素座標）
var _body_outline: Dictionary = {}


## 從貼圖 alpha 掃出剪影：每列取最左／最右的不透明像素，
## 由左上往下、再由右下往上圍成一個封閉多邊形。
## 這是「身體底層漸層」用的形狀，必須與貼圖完全一致，
## 否則多出來的那一圈會從半透明邊緣透出去，看起來像背後多一層影子。
func _build_body_outline(key: String) -> void:
	if _body_outline.has(key):
		return
	var tex: Texture2D = _body_tex.get(key, null) as Texture2D
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0:
		return
	var step := maxi(1, int(h / 72.0))
	var lefts: Array[Vector2] = []
	var rights: Array[Vector2] = []
	var minx := w
	var maxx := -1
	var top := -1
	var bottom := -1
	var y := 0
	while y < h:
		var lo := -1
		var hi := -1
		for x in range(w):
			if img.get_pixel(x, y).a > 0.06:
				lo = x
				break
		if lo >= 0:
			for x in range(w - 1, lo - 1, -1):
				if img.get_pixel(x, y).a > 0.06:
					hi = x
					break
		if hi >= 0:
			lefts.append(Vector2(float(lo), float(y)))
			rights.append(Vector2(float(hi + 1), float(y + 1)))
			minx = mini(minx, lo)
			maxx = maxi(maxx, hi + 1)
			if top < 0:
				top = y
			bottom = y + 1
		y += step
	if lefts.size() < 4 or maxx <= minx or bottom <= top:
		return
	var vw := float(maxx - minx)
	var vh := float(bottom - top)
	var pts := PackedVector2Array()
	for p in lefts:
		pts.append(Vector2((p.x - float(minx)) / vw, (p.y - float(top)) / vh))
	for i in range(rights.size() - 1, -1, -1):
		var r := rights[i]
		pts.append(Vector2((r.x - float(minx)) / vw, (r.y - float(top)) / vh))
	_body_outline[key] = {
		"pts": pts, "w": vw, "h": vh,
		"top": float(top), "bottom": float(bottom), "left": float(minx),
		"px_w": float(w), "px_h": float(h),
	}


## 底層漸層要填的形狀＝貼圖剪影（正規化 → 螢幕座標）。
func _tex_cover_poly(origin: Vector2, radius: float, squash: float, stretch: float) -> PackedVector2Array:
	_ensure_body_tex()
	_build_body_outline(_body_key)
	var info: Dictionary = _body_outline.get(_body_key, {})
	var vis_w := radius * 2.0 * squash
	var bottom := origin.y + radius * 0.92 * stretch
	# 高寬比改用貼圖實測值：換 11 色／換母圖不必再回來改常數。
	var hw_ratio := BODY_VIS_HW
	if not info.is_empty() and float(info["w"]) > 0.0:
		hw_ratio = float(info["h"]) / float(info["w"])
	var vis_h := vis_w * hw_ratio * stretch
	if info.is_empty():
		# 沒有貼圖（或讀不到 alpha）才退回橢圓近似。
		var cy := bottom - vis_h * 0.5
		var ry := vis_h * 0.494
		var fallback := PackedVector2Array()
		for i in range(40):
			var a := TAU * float(i) / float(40)
			var sy := sin(a)
			fallback.append(Vector2(origin.x + cos(a) * vis_w * 0.5,
				cy + sy * ry * (1.0 if sy < 0.0 else 0.42)))
		return fallback
	# 用和 draw_texture_rect 完全一致的畫布尺寸與原始 alpha bbox 換算。
	# 不可以把 squash 再乘進高度，否則壓扁時底層剪影會露出頭頂。
	var canvas_w: float = radius * 2.0 * squash * (1024.0 / 759.0)
	var canvas_h: float = radius * 2.0 * stretch * (1024.0 / 759.0)
	var dest_pos: Vector2 = Vector2(origin.x - canvas_w * 0.5, bottom - canvas_h * BODY_BOTTOM_FRAC)
	var src: PackedVector2Array = info["pts"]
	var out := PackedVector2Array()
	for p in src:
		var uv: Vector2 = Vector2((float(info["left"]) + p.x * float(info["w"])) / float(info["px_w"]),
			(float(info["top"]) + p.y * float(info["h"])) / float(info["px_h"]))
		out.append(dest_pos + uv * Vector2(canvas_w, canvas_h))
	return out


## 合併填色（方案 A-1，零 shader、零描邊）。
## 貼圖路線：把「貼圖輪廓 ∪ 觸手膠囊」聯集後 fillet，先填一次身體空間漸層，
## 再讓貼圖蓋在上面 → 只有伸出身體的部分與交界 fillet 可見，
## 兩側取到同一個顏色函數，因此不會有第二種色階或接縫。
## 回傳 true 表示本體用了貼圖（高光已烤在圖裡，不要再疊白圓）。
## 真正貼圖上端是抓點，抬升時逐步移到手指下方；放手後歸回既有物理中心。
func _prepare_grip_render(origin: Vector2, radius: float, stretch: float) -> Vector2:
	if _grip_mix < 0.001 or _act != Act.NONE or _tentacle_k > 0.06:
		return origin
	_ensure_body_tex()
	var tex: Texture2D = _body_tex.get(_body_key, null) as Texture2D
	if tex == null:
		return origin
	_build_body_outline(_body_key)
	var info: Dictionary = _body_outline.get(_body_key, {})
	if info.is_empty():
		return origin
	var canvas_h: float = radius * 2.0 * stretch * (1024.0 / 759.0)
	var top_rel: float = radius * 0.92 * stretch + canvas_h * (float(info["top"]) / float(info["px_h"]) - BODY_BOTTOM_FRAC)
	var bottom_rel: float = radius * 0.92 * stretch + canvas_h * (float(info["bottom"]) / float(info["px_h"]) - BODY_BOTTOM_FRAC)
	# 接地附近收回懸吊偏移，避免放手時把身體畫進地板。
	_grip_render_mix = minf(_grip_mix, clampf(_height_z / maxf(radius * 0.65, 1.0), 0.0, 1.0))
	var anchor: Vector2 = _body_local_center() + _grip_offset
	var shift: Vector2 = (anchor - Vector2(0.0, top_rel) - origin) * _grip_render_mix
	shift.y = minf(shift.y, _height_z * 0.85)
	var adjusted: Vector2 = origin + shift
	adjusted.x = clampf(adjusted.x, radius, maxf(radius, size.x - radius))
	_grip_render_origin = adjusted
	_grip_render_radius = radius
	_grip_render_top = adjusted.y + top_rel
	_grip_render_bottom = adjusted.y + bottom_rel
	return adjusted


## 單調 Y、每列寬度固定為正：固定拓撲不會翻面或自交。
func _grip_warp_point(point: Vector2) -> Vector2:
	if _grip_render_mix < 0.001:
		return point
	var q: float = clampf((point.y - _grip_render_top) / maxf(1.0, _grip_render_bottom - _grip_render_top), 0.0, 1.0)
	var width_scale: float = 1.0 + _grip_render_mix * (-0.23 * (1.0 - q) * (1.0 - q) + 0.08 * q)
	var bend: float = _grip_bend * _grip_render_radius * _grip_render_mix * q * q
	return Vector2(_grip_render_origin.x + (point.x - _grip_render_origin.x) * width_scale + bend, point.y)


func _draw_grip_texture(tex: Texture2D, dest: Rect2) -> void:
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for row in range(GRIP_MESH_ROWS + 1):
		var v: float = float(row) / float(GRIP_MESH_ROWS)
		verts.append(_grip_warp_point(dest.position + Vector2(0.0, dest.size.y * v)))
		verts.append(_grip_warp_point(dest.position + Vector2(dest.size.x, dest.size.y * v)))
		uvs.append(Vector2(0.0, v))
		uvs.append(Vector2(1.0, v))
		if row < GRIP_MESH_ROWS:
			var i: int = row * 2
			indices.append_array(PackedInt32Array([i, i + 1, i + 2, i + 1, i + 3, i + 2]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if _grip_mesh == null:
		_grip_mesh = ArrayMesh.new()
	_grip_mesh.clear_surfaces()
	_grip_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	draw_mesh(_grip_mesh, tex)


func _draw_composite(origin: Vector2, radius: float, squash: float, stretch: float,
		body_pts: PackedVector2Array) -> bool:
	_ensure_body_tex()
	var tex: Texture2D = _body_tex.get(_body_key, null) as Texture2D
	# 動畫頭尾低於 0.06 一律當作沒有觸手，避免底部殘留與誤連。
	# 舊路線裡「厚度固定、長度趨近 0」的退化膠囊會在 merge/offset 後自交，
	# 就是 "Invalid polygon data, triangulation failed" 的來源；
	# 新路線（TENT_MESH_RENDER）完全不碰多邊形布林，該錯誤不可能再出現。
	var has_tent := _tentacle_k > 0.06

	if tex != null:
		if TENT_MESH_RENDER:
			# 新路線（第一／二階段）：本體貼圖照舊，觸手改固定拓撲 ArrayMesh。
			# 完全不呼叫 merge_polygons / offset_polygon / triangulate_polygon，
			# 因此不可能再產生 "Invalid polygon data, triangulation failed"。
			# 身體底層漸層照舊只填「貼圖剪影」：它必須與貼圖同形，
			# 否則會從半透明邊緣透出一圈多出來的影子。
			# 無觸手時只畫原始貼圖，避免多餘底層在透明邊緣露出藍影。
			if has_tent:
				var body_cover := _tex_cover_poly(origin, radius, squash, stretch)
				_fill_gradient(body_cover, origin, radius)
				_draw_tentacle_mesh(origin, radius)
			var mx_w := radius * 2.0 * squash * (1024.0 / 759.0)
			var mx_h := mx_w * (stretch / squash)
			var mx_ground := origin.y + radius * 0.92 * stretch
			var mx_dest := Rect2(Vector2(origin.x - mx_w * 0.5, mx_ground - mx_h * BODY_BOTTOM_FRAC),
				Vector2(mx_w, mx_h))
			if _grip_render_mix > 0.001 and not has_tent:
				_draw_grip_texture(tex, mx_dest)
			else:
				draw_texture_rect(tex, mx_dest, false, Color(1, 1, 1, 1))
			if has_tent:
				_draw_tentacle_root_blend(origin, radius, squash, stretch)
			return true
		var cover := _tex_cover_poly(origin, radius, squash, stretch)
		if has_tent:
			var cap := _tentacle_capsule(origin, radius)
			if cap.size() >= 3:
				var merged := _largest_poly(Geometry2D.merge_polygons(cover, cap))
				# 只取到觸手本體（沒黏上身體）時退回身體輪廓，避免整顆史萊姆消失。
				var shape := merged if _poly_area(merged) >= _poly_area(cover) * 0.60 else cover
				# fillet：先內縮 r 再外擴 r → 凹角變半徑 r 的圓角（凸角不動）。
				var r := radius * FILLET_RATIO
				var shrunk := Geometry2D.offset_polygon(shape, -r, Geometry2D.JOIN_ROUND)
				var grown := Geometry2D.offset_polygon(_largest_poly(shrunk), r, Geometry2D.JOIN_ROUND)
				var filleted := _largest_poly(grown)
				# 內縮外擴會放大退化輸入；只有「面積沒爆掉、還能三角化」才採用。
				if filleted.size() >= 3 and _poly_area(filleted) <= _poly_area(shape) * 1.6:
					shape = filleted
				_fill_gradient(shape, origin, radius)
				# 觸手本體另外填一次固定色：形狀是聯集後 fillet 過的，
				# 用身體漸層填會在離開 1R 之後轉深，末端看起來是黑的。
				_draw_tentacle_fill(cap)
				# 內芯（深色管線）：同一條中線內縮，兩側留亮帶 → 讀成實心膠管，
				# 不是一條平塗的吸管。
				var core_cap := _tentacle_capsule(origin, radius, TENTACLE_CORE_K)
				if core_cap.size() >= 3:
					_draw_core_fill(core_cap)
				# 觸手外側描邊：沿膠囊邊界畫，但**根部漸細到 0**。
				# 硬切斷的描邊在身體邊緣會留一小段「管口」；
				# 讓寬度在根部收到 0，交界處只剩貼圖自帶的框，視覺上就沒有接點。
				_draw_tentacle_rim(cap, radius)
		# 美術 bbox 在 1024 畫布內是 759 x 579（寬 74.1%、高 56.5%）。
		# 要讓「看得見的身體寬度」等於 2R，所以整張畫布得畫成 2R / 0.7412 寬。
		var canvas_w := radius * 2.0 * squash * (1024.0 / 759.0)
		var canvas_h := canvas_w * (stretch / squash)
		# 對齊接地線：可見下緣固定在 origin.y + 0.92R（與多邊形底座一致）。
		var ground_y := origin.y + radius * 0.92 * stretch
		# 可見下緣在畫布的 1008/1024 = 0.9844 處。
		var dest := Rect2(Vector2(origin.x - canvas_w * 0.5, ground_y - canvas_h * BODY_BOTTOM_FRAC),
			Vector2(canvas_w, canvas_h))
		draw_texture_rect(tex, dest, false, Color(1, 1, 1, 1))
		return true

	# 多邊形路線（沒有貼圖時）：整塊 union 做 fillet 後填一次，無描邊。
	# 觸手仍走固定拓撲網格，只是沒有本體貼圖可以蓋住根部。
	if TENT_MESH_RENDER and has_tent:
		_draw_tentacle_mesh(origin, radius)
	var shape2 := body_pts
	if has_tent and not TENT_MESH_RENDER:
		var cap2 := _tentacle_capsule(origin, radius)
		if cap2.size() >= 3:
			var merged2 := _largest_poly(Geometry2D.merge_polygons(body_pts, cap2))
			if _poly_area(merged2) >= _poly_area(body_pts) * 0.60:
				shape2 = merged2
			var r2 := radius * FILLET_RATIO
			var s2 := Geometry2D.offset_polygon(shape2, -r2, Geometry2D.JOIN_ROUND)
			var g2 := Geometry2D.offset_polygon(_largest_poly(s2), r2, Geometry2D.JOIN_ROUND)
			var f2 := _largest_poly(g2)
			if f2.size() >= 3 and _poly_area(f2) <= _poly_area(shape2) * 1.6:
				shape2 = f2
	_fill_gradient(shape2, origin, radius)
	return false


## 觸手本體填色：單一固定色（亮帶往主色混 25%），不隨距離變化。
## 取色：以色票 sampled 為準；缺 tent/core 時用 OKLCH 位移現算（舊色票相容）。
func _tent_color() -> Color:
	return Color(_body_pal(_body_key).get("tent", Color(_body_pal(_body_key)["band"])))


func _core_color() -> Color:
	return Color(_body_pal(_body_key).get("core", Color(_body_pal(_body_key)["main"]).darkened(0.22)))


func _draw_tentacle_fill(cap: PackedVector2Array) -> void:
	if cap.size() < 3:
		return
	var idx := Geometry2D.triangulate_polygon(cap)
	if idx.size() < 3:
		var hull := Geometry2D.convex_hull(cap)
		if hull.size() >= 2 and hull[0].is_equal_approx(hull[hull.size() - 1]):
			hull.remove_at(hull.size() - 1)
		idx = Geometry2D.triangulate_polygon(hull)
		if idx.size() < 3:
			return
		cap = hull
	var col := _tentacle_color()
	for t in range(0, idx.size() - 2, 3):
		var a := cap[idx[t]]
		var b := cap[idx[t + 1]]
		var c := cap[idx[t + 2]]
		var area: float = (b - a).cross(c - a)
		if not is_finite(area) or absf(area) < 0.01:
			continue
		draw_primitive(PackedVector2Array([a, b, c]),
			PackedColorArray([col, col, col]), PackedVector2Array())


func _draw_core_fill(cap: PackedVector2Array) -> void:
	if cap.size() < 3:
		return
	var idx := Geometry2D.triangulate_polygon(cap)
	if idx.size() < 3:
		return
	var col := _core_color()
	for t in range(0, idx.size() - 2, 3):
		var a := cap[idx[t]]
		var b := cap[idx[t + 1]]
		var c := cap[idx[t + 2]]
		var area: float = (b - a).cross(c - a)
		if not is_finite(area) or absf(area) < 0.01:
			continue
		draw_primitive(PackedVector2Array([a, b, c]),
			PackedColorArray([col, col, col]), PackedVector2Array())


## 觸手外框：沿膠囊輪廓逐段描邊，寬度在根部漸細到 0。
## 分段畫（而不是一次 draw_polyline）才能讓寬度沿路徑變化；
## 20 段在 302px 尺寸下的成本可忽略。
func _draw_tentacle_rim(outline: PackedVector2Array, radius: float) -> void:
	var n := outline.size()
	if n < 4:
		return
	var full := maxf(1.0, radius * TENTACLE_RIM_K)
	var col := _body_rim_color()
	for i in range(n):
		var a := outline[i]
		var b := outline[(i + 1) % n]
		# 膠囊點序是 left[0..k] + right[k..0]，兩端都是根部；
		# 取「與最近端點的距離比例」當漸細依據。
		var w := full
		if TENTACLE_RIM_TAPER > 0.0:
			var u := minf(float(i), float(n - 1 - i)) / maxf(1.0, float(n) * 0.5)
			w = full * clampf(u / TENTACLE_RIM_TAPER, 0.0, 1.0)
		if w < 0.35:
			continue
		draw_line(a, b, col, w, true)


## 舊版逐段觸手繪製（stroke + 圓頭 + 根部 alpha 淡出）已由 _draw_composite 取代。
## 保留簽名為空實作，避免外部／除錯流程呼叫時出錯。
func _draw_tentacle(_origin: Vector2, _radius: float) -> void:
	pass


## ============================================================================
## Hybrid Textured Tentacle（第一／二階段）
## 固定拓撲 ArrayMesh + 貼圖條 → 不做任何逐幀輪廓三角化。
## 幾何只有一條「左右兩排頂點」的帶狀網格，索引表在啟動時建一次、之後重用。
## 末端圓潤由寬度剖面（半圓收尾）產生，不另外畫圈狀描邊。
## ============================================================================
## 總開關：false = 完全回到舊的多邊形路線（保留為可回退版本）。
const TENT_MESH_RENDER: bool = true
## 沿 Bézier 的取樣區段數（固定拓撲：每段 2 個三角形）。
const TENT_SEGS: int = 24
## 末端封口佔用的圈數（固定，屬於拓撲的一部分）。
const TENT_CAP_SEGS: int = 6
## 末端最小半寬（px）：不設 0，避免零面積三角形與退化法線。
const TENT_TIP_MIN_HW: float = 0.45

var _tent_mesh: ArrayMesh = null
var _tent_index: PackedInt32Array = PackedInt32Array()
## 上一幀的頂點／UV／材質：接合橋接要在本體貼圖之後重畫同一段。
var _last_verts: PackedVector2Array = PackedVector2Array()
var _last_uvs: PackedVector2Array = PackedVector2Array()
var _last_tint: Color = Color(1, 1, 1, 1)
var _last_tex: Texture2D = null
var _tent_bridge_mesh: ArrayMesh = null
## 同一幀內共用幾何（_draw_tentacle_mesh 與根部融合各要一次，只算一次）。
var _tent_geom_cache: Dictionary = {}
var _tent_geom_key: String = ""
var _tent_strip_tex: Dictionary = {}
## 第二階段驗證用：true 時改用「明確標示的測試材質」（UV 條帶），
## 並把中線與每一圈取樣點畫出來，方便在瀏覽器上肉眼確認 UV 方向、
## 伸縮、彎曲與末端封口。正式素材到位後保持 false。
var tentacle_debug: bool = false
## 同上，但只換測試材質、不畫除錯線：可切換比較「測試材質 / 正式素材」。
var tentacle_test_material: bool = false


## 第二階段驗證入口：在瀏覽器 console 或除錯面板呼叫即可切換
## （測試材質、除錯線），不用改程式重編。
func set_tentacle_debug(strip_marks: bool, test_material: bool = false) -> void:
	tentacle_debug = strip_marks
	tentacle_test_material = test_material or strip_marks
	_tent_strip_tex.clear()
	queue_redraw()


## 觸手目前是否在畫（供除錯／驗收檢查）。
func tentacle_visible_now() -> bool:
	return TENT_MESH_RENDER and _tentacle_k > 0.06


## 幾何：回傳 {ok, root, tip, mid, center:Array[Vector2], tan:Array[Vector2],
## hw:Array[float]}。全部數值都先過 is_finite 檢查，任何一個壞掉就整條不畫。
func _tent_geom(origin: Vector2, radius: float) -> Dictionary:
	var cache_key := "%s|%s|%s|%s|%s|%s|%s|%s" % [origin.x, origin.y, radius,
		_tentacle_k, _tentacle_aim, _tentacle_side, _tent_sx, _tent_sy]
	if cache_key == _tent_geom_key:
		return _tent_geom_cache
	_tent_geom_key = cache_key
	_tent_geom_cache = _tent_geom_uncached(origin, radius)
	return _tent_geom_cache


func _tent_geom_uncached(origin: Vector2, radius: float) -> Dictionary:
	var k := clampf(_tentacle_k, 0.0, 1.0)
	if k <= 0.06 or radius <= 1.0:
		return {}
	var w := radius * 2.0
	var aim := _tentacle_aim - origin
	if aim.length() < 1.0:
		var s := 1.0 if _tentacle_side >= 0.0 else -1.0
		aim = Vector2(s, 0.0) * w
	var dir := aim.normalized()
	var reach := clampf(aim.length(), 0.0, w * ARM_REACH) * k
	if reach < 2.0:
		return {}
	var edge_dir := dir
	var size_k := clampf(radius / TENTACLE_ROOT_REF_R, 0.0, 1.0)
	var safe_k := lerpf(TENTACLE_ROOT_MIN_RATIO, TENTACLE_ROOT_MAX_RATIO, size_k)
	var root_k := minf(minf(safe_k, TENTACLE_ROOT_K), TENTACLE_ROOT_MAX_RATIO)
	var root := origin + Vector2(edge_dir.x * radius * root_k, edge_dir.y * radius * root_k * 0.72)
	var tip := root + dir * reach
	var mid := root.lerp(tip, 0.5) + Vector2(-dir.y, dir.x) * radius * 0.16 * k
	var thick := radius * 0.115

	var center: Array[Vector2] = []
	var tans: Array[Vector2] = []
	var hw: Array[float] = []
	# --- 弧長表（128 段參數取樣，只算一次，不進網格）---
	var probe := 128
	var acc := PackedFloat32Array()
	acc.append(0.0)
	for i in range(1, probe + 1):
		var u1 := float(i) / float(probe)
		var u0 := float(i - 1) / float(probe)
		acc.append(acc[i - 1] + _quad_bezier(root, mid, tip, u1).distance_to(_quad_bezier(root, mid, tip, u0)))
	var arc_total: float = acc[probe]
	if arc_total < 0.5:
		return {}
	# 末端封口保留固定圈數，封口是一個真正的半圓（半徑 = 末端半寬），
	# 不再用「最後一段把寬度壓成 0」的做法 —— 那會變成尖針而不是圓頭。
	var cap_r: float = thick
	if cap_r > arc_total * 0.45:
		cap_r = arc_total * 0.45
	var body_len: float = maxf(arc_total - cap_r, arc_total * 0.35)
	var body_segs: int = TENT_SEGS - TENT_CAP_SEGS
	var body_end_u: float = 1.0
	for i in range(probe + 1):
		if acc[i] >= body_len:
			# 線性內插回參數 u，避免階梯感。
			var a0: float = acc[maxi(0, i - 1)]
			var seg: float = maxf(0.0001, acc[i] - a0)
			body_end_u = (float(i - 1) + (body_len - a0) / seg) / float(probe)
			body_end_u = clampf(body_end_u, 0.0, 1.0)
			break
	var body_end := _quad_bezier(root, mid, tip, body_end_u)
	var body_tan := ((mid - root) * (2.0 * (1.0 - body_end_u)) + (tip - mid) * (2.0 * body_end_u))
	if body_tan.length() < 0.0001:
		body_tan = dir
	body_tan = body_tan.normalized()
	for i in range(body_segs + 1):
		var t := float(i) / float(body_segs)
		var u := body_end_u * t
		var p := _quad_bezier(root, mid, tip, u)
		var d := (mid - root) * (2.0 * (1.0 - u)) + (tip - mid) * (2.0 * u)
		if d.length() < 0.0001:
			d = dir
		d = d.normalized()
		var base := lerpf(1.95, 1.0, clampf(u / 0.42, 0.0, 1.0))
		# 可見段（離開身體後）維持等寬，否則 UV.y 被拉伸 → 描邊與高光比例失真。
		var half := thick * base
		if not (is_finite(p.x) and is_finite(p.y) and is_finite(half)):
			return {}
		center.append(p)
		tans.append(d)
		hw.append(half)
	# 封口：theta 0 → 84°，位置沿切線前進 r·sin，半寬 r·cos（真正的半圓）。
	for i in range(1, TENT_CAP_SEGS + 1):
		var th := (PI * 0.5 * 0.94) * (float(i) / float(TENT_CAP_SEGS))
		var p2 := body_end + body_tan * (cap_r * sin(th))
		var half2: float = maxf(TENT_TIP_MIN_HW, cap_r * cos(th))
		if not (is_finite(p2.x) and is_finite(p2.y) and is_finite(half2)):
			return {}
		center.append(p2)
		tans.append(body_tan)
		hw.append(half2)
	# UV.x 用「弧長比例 0..1」：彎曲時貼圖不會被擠壓，封口段的 UV 也自然收束。
	# 長度改變時貼圖密度會變，但幾何半寬固定（等寬），
	# 所以描邊厚度與亮帶比例不會隨伸縮失真（規格 §09）。
	var total := 0.0
	var dist := PackedFloat32Array()
	dist.append(0.0)
	for i in range(1, center.size()):
		total += center[i].distance_to(center[i - 1])
		dist.append(total)
	if total < 0.5:
		return {}
	var arc := PackedFloat32Array()
	for d2 in dist:
		arc.append(d2 / total)
	return {"ok": true, "root": root, "tip": tip,
		"center": center, "tan": tans, "hw": hw, "arc": arc}


## 固定索引表：只在第一次建立，動畫期間重用（拓撲永不改變）。
func _tent_mesh_index() -> PackedInt32Array:
	if _tent_index.size() > 0:
		return _tent_index
	var idx := PackedInt32Array()
	for i in range(TENT_SEGS):
		var a := i * 2
		# 左(i) 右(i) / 左(i+1) 右(i+1) → 兩個三角形，繞序一致不翻面。
		idx.append(a)
		idx.append(a + 1)
		idx.append(a + 2)
		idx.append(a + 1)
		idx.append(a + 3)
		idx.append(a + 2)
	_tent_index = idx
	return _tent_index


## 根部融合（階段四）。正式融合素材存在時整張覆蓋本體（含根部）；
## 尚未交付前，用「本體貼圖在接合口附近再疊一小片、沿圓弧淡出」的方式
## 蓋掉根部被身體剪影切出來的硬邊與殘留描邊。
## 兩種情況都不會旋轉本體、不會在接合處畫橫向描邊。
func _draw_tentacle_root_blend(origin: Vector2, radius: float,
		squash: float, stretch: float) -> void:
	var key := _body_key
	var root_path := "res://assets/body/body_tentacle_root_%s.png" % key
	if not _tent_strip_tex.has("__root__" + key):
		var t: Texture2D = null
		if ResourceLoader.exists(root_path):
			t = load(root_path) as Texture2D
		_tent_strip_tex["__root__" + key] = t
	var root_tex := _tent_strip_tex["__root__" + key] as Texture2D
	var tex := _body_tex.get(key, null) as Texture2D
	var src: Texture2D = root_tex if root_tex != null else tex
	if src == null:
		return
	var canvas_w := radius * 2.0 * squash * (1024.0 / 759.0)
	var canvas_h := canvas_w * (stretch / squash)
	var ground_y := origin.y + radius * 0.92 * stretch
	var dest := Rect2(Vector2(origin.x - canvas_w * 0.5, ground_y - canvas_h * BODY_BOTTOM_FRAC),
		Vector2(canvas_w, canvas_h))
	if root_tex != null:
		# 正式素材本身就含整顆本體（不含五官），直接覆蓋即可完成融合。
		draw_texture_rect(root_tex, dest, false, Color(1, 1, 1, 1))
		return
	# 佔位做法（無正式融合素材時）：把「穿出身體輪廓那一段」用同一張觸手貼圖
	# 在本體貼圖之後再畫一次。效果＝本體外描邊在觸手寬度內被中斷，
	# 讀成一顆史萊姆長出觸手，而不是一根管子插在描邊外面。
	# 正式融合素材到位後，上一段的 root_tex 分支會直接返回，這段不會執行。
	_draw_tentacle_rim_bridge(origin, radius)


## 接合橋接：找出中線穿出本體輪廓的一圈，把那一圈前後 3 段網格
## （同一張觸手貼圖、同一組頂點）在本體貼圖之後再畫一次。
## 只重畫極短一段，因此不會在身體上留下管狀陰影。
func _draw_tentacle_rim_bridge(origin: Vector2, radius: float) -> void:
	if _last_verts.is_empty() or _last_tex == null:
		return
	var n := int(_last_verts.size() / 2)
	if n < 4:
		return
	var cross := -1
	for i in range(n):
		var mid := (_last_verts[i * 2] + _last_verts[i * 2 + 1]) * 0.5
		if mid.distance_to(origin) > radius * 0.985:
			cross = i
			break
	if cross < 1:
		return
	var from := maxi(0, cross - 1)
	var to := mini(n - 1, cross + 3)
	if to - from < 2:
		return
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in range(from, to + 1):
		verts.append(_last_verts[i * 2])
		verts.append(_last_verts[i * 2 + 1])
		uvs.append(_last_uvs[i * 2])
		uvs.append(_last_uvs[i * 2 + 1])
	for i in range(to - from):
		var a := i * 2
		idx.append(a)
		idx.append(a + 1)
		idx.append(a + 2)
		idx.append(a + 1)
		idx.append(a + 3)
		idx.append(a + 2)
	if idx.size() < 3:
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	if _tent_bridge_mesh == null:
		_tent_bridge_mesh = ArrayMesh.new()
	_tent_bridge_mesh.clear_surfaces()
	_tent_bridge_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	draw_mesh(_tent_bridge_mesh, _last_tex, Transform2D.IDENTITY, _last_tint)


## 觸手材質：正式素材存在就用它（依顏色 key 命名），否則用程序化佔位條帶。
## 回傳 {tex: Texture2D, tint: Color}。tint = 白 → 貼圖本身已是該色。
func _tent_material() -> Dictionary:
	if tentacle_debug or tentacle_test_material:
		return {"tex": _tent_test_texture(), "tint": Color(1, 1, 1, 1)}
	var key := _body_key
	var path := "res://assets/body/tentacle_strip_%s.png" % key
	if not _tent_strip_tex.has(key):
		var t: Texture2D = null
		if ResourceLoader.exists(path):
			t = load(path) as Texture2D
		_tent_strip_tex[key] = t
	var real := _tent_strip_tex[key] as Texture2D
	var pal := _body_pal(_body_key)
	if real != null:
		# 單一 blue 素材 → 其他色用乘算調變（乘法保留高光／陰影／alpha）。
		var base: Dictionary = BODY_PALETTE.get("blue", {})
		var tint := Color(1, 1, 1, 1)
		if not base.is_empty():
			var cur := Color(pal["tent"])
			var ref := Color(base["tent"])
			tint = Color(
				clampf(cur.r / maxf(0.02, ref.r), 0.0, 2.0),
				clampf(cur.g / maxf(0.02, ref.g), 0.0, 2.0),
				clampf(cur.b / maxf(0.02, ref.b), 0.0, 2.0), 1.0)
		return {"tex": real, "tint": tint}
	return {"tex": _tent_palette_strip(), "tint": Color(1, 1, 1, 1)}


## 程序化佔位條帶（正式 PNG 到貨前）：依 V（橫向）做
## 深框 → 亮帶 → 漸層主色 → 深芯 → 對稱回來的剖面，
## 再沿 U 疊一條極淡的高光斜帶（果凍感）。無文字、無背景、無地面陰影。
func _tent_palette_strip() -> Texture2D:
	var key := _body_key
	var cache_key := "__pal__" + key
	if _tent_strip_tex.has(cache_key):
		return _tent_strip_tex[cache_key] as Texture2D
	var pal := _body_pal(key)
	var c_rim := Color(pal["rim"])
	var c_band := Color(pal["band"])
	var c_main := Color(pal["main"])
	var c_core := Color(pal["core"])
	var w := 64
	var h := 48
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v := float(y) / float(h - 1)
		var e := absf(v - 0.5) * 2.0     # 0 = 中線、1 = 左右邊緣
		var col: Color
		if e > 0.94:
			col = c_rim
		elif e > 0.78:
			col = c_band.lerp(c_rim, clampf((e - 0.78) / 0.16, 0.0, 1.0) * 0.55)
		elif e > 0.44:
			col = c_main.lerp(c_band, clampf((0.78 - e) / 0.34, 0.0, 1.0) * 0.55)
		else:
			col = c_core.lerp(c_main, clampf(e / 0.44, 0.0, 1.0))
		for x in range(w):
			var u := float(x) / float(w - 1)
			var c := col
			# 果凍高光：貼著亮帶的那一圈，沿長度微微斜走，末端收掉。
			var hl_v := 0.20 + 0.05 * sin(u * 5.0)
			var dv := absf(v - hl_v)
			if dv < 0.055:
				c = c.lerp(Color(1, 1, 1, 1), (1.0 - dv / 0.055) * 0.45)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_tent_strip_tex[cache_key] = tex
	return tex


## 第二階段測試材質：白底 + 沿 U 的彩色刻度 + 沿 V 的深核心/亮邊，
## 讓「UV.x = 長度、UV.y = 橫向」可以用肉眼驗證。
func _tent_test_texture() -> Texture2D:
	if _tent_strip_tex.has("__test__"):
		return _tent_strip_tex["__test__"] as Texture2D
	var w := 64
	var h := 32
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v := float(y) / float(h - 1)
		for x in range(w):
			var u := float(x) / float(w - 1)
			# 橫向剖面：中央深芯 → 兩側亮帶 → 最外緣深框（測試用純色，不代表正式配色）。
			var edge := absf(v - 0.5) * 2.0
			var col := Color(0.30, 0.85, 1.00)
			if edge > 0.86:
				col = Color(0.05, 0.20, 0.42)
			elif edge < 0.34:
				col = Color(0.05, 0.55, 0.85)
			# 沿 U 的 8 段刻度：顏色交錯 + 每段末端白線，拉伸時肉眼可量測變形。
			var band := int(u * 8.0)
			if band % 2 == 1:
				col = col.lerp(Color(1, 1, 1), 0.25)
			if fmod(u * 8.0, 1.0) < 0.06:
				col = Color(1, 1, 1)
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_tent_strip_tex["__test__"] = tex
	return tex


## 主繪製：更新頂點 → 固定索引 → draw_mesh（在 body 貼圖之前呼叫，
## 所以根部會自然被本體貼圖蓋住，接合處不會出現第二層描邊）。
func _draw_tentacle_mesh(origin: Vector2, radius: float) -> void:
	var g := _tent_geom(origin, radius)
	if g.is_empty():
		# 完全收回：不提交任何幾何，也不留上一幀的接合橋接資料。
		_last_verts = PackedVector2Array()
		_last_uvs = PackedVector2Array()
		return
	var center: Array[Vector2] = g["center"]
	var tans: Array[Vector2] = g["tan"]
	var hw: Array[float] = g["hw"]
	var arc: PackedFloat32Array = g["arc"]
	var n := center.size()
	if n < 2:
		return
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var mat := _tent_material()
	var tint: Color = mat["tint"]
	for i in range(n):
		var u := arc[i]
		var p := center[i]
		var d := tans[i]
		var nx := Vector2(-d.y, d.x)
		var half := hw[i]
		verts.append(p + nx * half)
		verts.append(p - nx * half)
		# UV.x = 長度方向、UV.y = 橫向（0 = 左緣、1 = 右緣）。
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
	_last_verts = verts
	_last_uvs = uvs
	_last_tint = tint
	_last_tex = mat["tex"] as Texture2D
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = _tent_mesh_index()
	if _tent_mesh == null:
		_tent_mesh = ArrayMesh.new()
	_tent_mesh.clear_surfaces()
	_tent_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# 變色走 draw_mesh 的 modulate：乘算只改變色相，貼圖烤好的高光／陰影／alpha 全部保留。
	draw_mesh(_tent_mesh, _last_tex, Transform2D.IDENTITY, tint)
	if tentacle_debug:
		for i in range(n - 1):
			draw_line(center[i], center[i + 1], Color(1.0, 0.2, 0.4, 0.9), 1.0, true)
		for i in range(n):
			var d := tans[i]
			var nx := Vector2(-d.y, d.x)
			draw_line(center[i] - nx * hw[i], center[i] + nx * hw[i],
				Color(1.0, 1.0, 0.2, 0.35), 1.0, true)


## 場上食物：畫在史萊姆之前（z 較低），所以用同一個 local 座標系。
## 食物本體沿用「豆形 + 同色細描邊」語彙，與嘴裡的凹洞同一套材質。
## near_only = false → 只畫「比史萊姆遠」的食物（在身體之前呼叫）
## near_only = true  → 只畫「比史萊姆近」的食物（在身體之後呼叫）
func _draw_drops(near_only: bool) -> void:
	var slime_z := _slime_z()
	var order: Array[Dictionary] = []
	for d in _drops:
		var dz := float(d.get("z", 1.0))
		if near_only:
			if dz >= slime_z:
				order.append(d)
		elif dz < slime_z:
			order.append(d)
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("z", 1.0)) < float(b.get("z", 1.0)))
	for d in order:
		var p: Vector2 = d["p"]
		var col: Color = d["col"]
		var rar := float(d["rarity"])
		# 食物固定螢幕大小，不跟身體縮：身體改成 0.14 之後，
		# 若仍用 radius 比例，食物會跟史萊姆一樣大。
		var zs := z_scale(float(d.get("z", 1.0)))
		var r := FOOD_PX * (1.0 + 0.10 * minf(rar, 6.0)) * zs
		var t := float(d["t"])
		var pop := 1.0
		if t < 0.18:
			pop = 0.55 + 0.45 * (t / 0.18)
		var bob := sin(t * 2.4 + p.x * 0.05) * r * 0.06
		var at := p + Vector2(0.0, bob)
		var rr := r * pop
		# 落地橢圓影：食物是「放」在桌上，不是浮著。
		draw_set_transform(Vector2(at.x, p.y + rr * 0.92), 0.0, Vector2(1.0, 0.32))
		draw_circle(Vector2.ZERO, rr * 1.02, Color(0.14, 0.20, 0.26, 0.13))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# 有對應料理圖就用圖；沒有才用程式畫的替代品。
		if not _draw_food_tex(d, at, rr):
			_draw_food_fallback(d, at, rr, col)
		if rar >= 4.0:
			draw_arc(at, rr * 1.45, 0.0, TAU, 20,
				Color(1.0, 0.95, 0.7, 0.18 + 0.10 * sin(t * 3.0)), maxf(1.0, rr * 0.14), true)


## 食物基準半徑（螢幕像素）。獨立於身體大小，避免縮小史萊姆後食物相對變巨大。
const FOOD_PX: float = 11.0


## 料理圖：drop 若帶 "icon"（或 "food_id"）就找 res://assets/food/<id>.png。
## 以後每道料理各自丟圖進來即可生效，不必改程式。
var _food_tex_cache: Dictionary = {}


func _draw_food_tex(d: Dictionary, at: Vector2, r: float) -> bool:
	var key := str(d.get("food_id", ""))
	if key.is_empty():
		return false
	var tex: Texture2D = _food_tex_cache.get(key, null) as Texture2D
	if tex == null:
		var path := "res://assets/food/%s.png" % key
		if not ResourceLoader.exists(path):
			return false
		tex = load(path) as Texture2D
		if tex == null:
			return false
		_food_tex_cache[key] = tex
	var h := r * 2.0
	var w := h * (float(tex.get_width()) / maxf(1.0, float(tex.get_height())))
	draw_texture_rect(tex, Rect2(at - Vector2(w * 0.5, h * 0.5), Vector2(w, h)), false)
	return true


## 替代品（等料理圖到齊前的佔位）：草莓／杯子蛋糕／柳橙片 三選一，
## 用 drop 的 "kind" 決定，沒指定就依顏色挑最接近的一種。
func _draw_food_fallback(d: Dictionary, at: Vector2, r: float, col: Color) -> void:
	match str(d.get("kind", "")):
		"berry":
			_draw_berry(at, r)
		"cupcake":
			_draw_cupcake(at, r)
		"orange":
			_draw_orange(at, r)
		_:
			if col.r > 0.75 and col.g < 0.6:
				_draw_berry(at, r)
			elif col.b > 0.7:
				_draw_orange(at, r)
			else:
				_draw_cupcake(at, r)


func _draw_berry(at: Vector2, r: float) -> void:
	# 草莓：上寬下尖的紅身 + 綠蒂 + 兩顆籽。
	var body := PackedVector2Array()
	var seg := 18
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		var k := 1.0 - 0.30 * maxf(0.0, sin(a))   # 下方收尖
		body.append(at + Vector2(cos(a) * r * 0.92 * (1.0 - 0.12 * maxf(0.0, sin(a))),
			sin(a) * r * k))
	_draw_checked_color_polygon(body, Color("#e8506b"), "berry_body")
	draw_circle(at + Vector2(-r * 0.28, -r * 0.30), r * 0.20, Color(1, 1, 1, 0.34))
	# 綠蒂：三個小三角
	var leaf := Color("#4fae6a")
	for i in range(3):
		var ang := -PI * 0.75 - float(i) * 0.42
		var tip := at + Vector2(cos(ang), sin(ang)) * r * 0.92
		var b1 := at + Vector2(cos(ang + 0.30), sin(ang + 0.30)) * r * 0.42
		var b2 := at + Vector2(cos(ang - 0.30), sin(ang - 0.30)) * r * 0.42
		_draw_checked_color_polygon(PackedVector2Array([tip, b1, b2]), leaf, "berry_leaf")
	# 籽
	for i in range(3):
		var sx := -r * 0.34 + float(i) * r * 0.34
		draw_circle(at + Vector2(sx, r * 0.10), r * 0.075, Color("#ffe6a8"))


func _draw_cupcake(at: Vector2, r: float) -> void:
	# 杯子蛋糕：下梯形紙杯 + 上三球奶油 + 頂端小紅點。
	var cup := PackedVector2Array([
		at + Vector2(-r * 0.62, r * 0.05),
		at + Vector2(-r * 0.46, r * 0.95),
		at + Vector2(r * 0.46, r * 0.95),
		at + Vector2(r * 0.62, r * 0.05),
	])
	_draw_checked_color_polygon(cup, Color("#e8b978"), "cupcake")
	draw_line(at + Vector2(-r * 0.20, r * 0.12), at + Vector2(-r * 0.14, r * 0.92),
		Color(0, 0, 0, 0.10), maxf(1.0, r * 0.10))
	draw_line(at + Vector2(r * 0.20, r * 0.12), at + Vector2(r * 0.14, r * 0.92),
		Color(0, 0, 0, 0.10), maxf(1.0, r * 0.10))
	var cream := Color("#fff4e2")
	draw_circle(at + Vector2(-r * 0.30, r * 0.02), r * 0.42, cream)
	draw_circle(at + Vector2(r * 0.30, r * 0.02), r * 0.42, cream)
	draw_circle(at + Vector2(0.0, -r * 0.38), r * 0.46, cream)
	draw_circle(at + Vector2(-r * 0.22, -r * 0.42), r * 0.14, Color(1, 1, 1, 0.55))
	draw_circle(at + Vector2(0.0, -r * 0.78), r * 0.13, Color("#e8506b"))


func _draw_orange(at: Vector2, r: float) -> void:
	# 柳橙片：外圈橘皮 + 內圈果肉 + 六道瓣線。
	draw_circle(at, r * 0.96, Color("#f59a3c"))
	draw_circle(at, r * 0.80, Color("#ffc46b"))
	for i in range(6):
		var a := TAU * float(i) / 6.0 + 0.26
		draw_line(at, at + Vector2(cos(a), sin(a)) * r * 0.74,
			Color(1, 1, 1, 0.55), maxf(1.0, r * 0.085))
	draw_circle(at + Vector2(-r * 0.26, -r * 0.34), r * 0.16, Color(1, 1, 1, 0.38))


## 豆形食物本體：同 `_draw_food_blob` 的語彙，但不需要內凹（不是在嘴裡）。
func _circle_blob(at: Vector2, r: float, col: Color) -> void:
	if r <= 0.5:
		return
	var w := r * 2.0
	var h := r * 1.78
	var pts := PackedVector2Array()
	var seg := 20
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		var u := sin(a) * 0.5 + 0.5
		var p := lerpf(3.2, 2.0, u)
		var rx := pow(absf(cos(a)), 2.0 / p)
		var ry := pow(absf(sin(a)), 2.0 / p)
		pts.append(at + Vector2(cos(a) * rx * w * 0.5, sin(a) * ry * h * 0.5))
	_draw_checked_color_polygon(pts, col, "circle_blob")
	# 左上高光 + 同色細描邊（無外描邊，規格 §5 禁外發光）。
	draw_circle(at + Vector2(-r * 0.32, -r * 0.36), r * 0.30, Color(1, 1, 1, 0.42))
	pts.append(pts[0])
	draw_polyline(pts, col.darkened(0.42), maxf(1.0, r * 0.10), true)


func _quad_bezier(a: Vector2, b: Vector2, c: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return a * (u * u) + b * (2.0 * u * t) + c * (t * t)


## 體內的料理：一個沒有高光、柔邊的圓，靠「縮小」消失。
## 為什麼不淡出：兩個對立色相以 RGB 線性混合必經中性灰（見消化規格 §4）。
func _draw_food(origin: Vector2, radius: float, squash: float, stretch: float) -> void:
	if _food_t < 0.0:
		return

	var digest := maxf(0.0, _food_t - FOOD_SWALLOW_DELAY) / FOOD_DIGEST_TIME
	digest = clampf(digest, 0.0, 1.0)
	var grow := 1.0
	# 進嘴階段：0.18 秒內從身體下緣「飛」到嘴邊，順便由 0.55 彈到 1.0。
	# 不跨容器做座標換算 —— 起點與終點都用身體半徑表示，SlimeView 自己算得出來。
	var fly := Vector2(0.0, radius * 0.30)
	if _food_t < FOOD_SWALLOW_DELAY:
		var k := _food_t / FOOD_SWALLOW_DELAY
		grow = lerpf(0.55, 1.0, k)
		var ease_k := 1.0 - pow(1.0 - k, 2.0)
		fly = Vector2(lerpf(-radius * 0.34, 0.0, ease_k),
			lerpf(radius * 1.20, radius * 0.30, ease_k))
	var shrink := 1.0 - digest
	# 一鍵餵食：5 顆從不同方位同時湧入，最後合併成一顆大的吞下。
	if _burst:
		_draw_food_burst_blobs(origin, radius, grow, digest)
		return

	var food_r := radius * 0.34 * grow * shrink * shrink
	if food_r <= 1.0:
		return

	# 色相不動，只把亮度往身體拉。
	var body_l := _luma(body_color)
	var food_l := _luma(_food_color)
	var target_l := body_l - 0.22 if body_l > 0.45 else body_l + 0.22
	var mix_l := lerpf(food_l, target_l, digest * 0.85)
	var blob := _with_luma(_food_color, mix_l)
	# 越消化越沉下去，像被身體吸收而不是浮在表面。
	# 吞進去之後往身體中心沉（往下），才會被讀成「進到肚子裡」；
	# 若往上會被嘴巴蓋住，玩家只看到食物消失、看不到消化。
	var sink := radius * 0.18 * digest
	var pos := origin + fly + Vector2(0.0, sink)
	# 光子碎屑：只在消化後半段出現，環繞食物往外飄。
	# 用固定相位表而不是亂數，才不會每幀跳動（_draw 每幀都跑）。
	if digest > 0.45 and digest < 0.88:
		_draw_food_sparks(origin + fly + Vector2(0.0, sink), food_r, digest, blob)
	_draw_food_blob(pos, food_r, squash, stretch, blob, radius, digest)


## 一次吞入：5 顆從身體外圍往嘴邊收，收斂時才合成一顆。
## 角度用固定表，避免每幀亂跳；半徑用 ease 曲線收，讀成「被吸進去」。
func _draw_food_burst_blobs(origin: Vector2, radius: float, grow: float, digest: float) -> void:
	var converge := clampf(digest / 0.55, 0.0, 1.0)
	var ease_k := 1.0 - pow(1.0 - converge, 3.0)
	var mouth := origin + Vector2(0.0, radius * 0.30)
	var target_r := radius * 0.16 * (1.0 - converge) + radius * 0.40 * converge
	target_r *= (1.0 - maxf(0.0, digest - 0.75) / 0.25)
	if target_r <= 1.0:
		return
	var body_l := _luma(body_color)
	var food_l := _luma(_food_color)
	var target_l := body_l - 0.22 if body_l > 0.45 else body_l + 0.22
	var blob := _with_luma(_food_color, lerpf(food_l, target_l, digest * 0.85))
	# 收斂完成後只剩一顆，避免同時畫 5 顆疊出黑塊。
	if converge >= 1.0:
		_draw_food_sparks(mouth, target_r, digest, blob)
		_draw_food_blob(mouth, target_r, 1.0, 1.0, blob, radius, digest)
		return
	for i in range(5):
		var ang := -PI * 0.5 + (float(i) - 2.0) * 0.62
		var far := Vector2(cos(ang), sin(ang)) * radius * 1.55 * (1.0 - ease_k)
		var p := mouth + far
		var r := target_r * 0.62 * grow
		if r <= 1.0:
			continue
		draw_circle(p, r, blob)
	_draw_food_sparks(mouth, target_r, maxf(digest, 0.5), blob)


## 食物本體：軟萌豆形（上緣偏平微彎、下緣圓潤），不是正圓貼紙。
## 內部「上暗下亮」做內凹；同色系細描邊把邊緣吃進身體；下緣外側補一點果凍濕潤反光。
## 收口階段（digest > 0.88）改畫一條短微笑弧，最後才完全消失。
func _draw_food_blob(
	at: Vector2, r: float, squash: float, stretch: float,
	tint: Color, body_radius: float, digest: float
) -> void:
	if digest >= 0.88:
		var fade := 1.0 - clampf((digest - 0.88) / 0.12, 0.0, 1.0)
		var arc_r := body_radius * 0.13
		var col := Color(tint.r, tint.g, tint.b, fade)
		draw_arc(at + Vector2(0.0, -arc_r * 0.35), arc_r,
			deg_to_rad(28.0), deg_to_rad(152.0), 12,
			col, maxf(1.5, body_radius * 0.020), true)
		return
	if r <= 1.5:
		return

	var w := r * 1.16
	var h := r * maxf(0.30, 0.90 - 0.34 * digest)
	var pts := PackedVector2Array()
	var seg := 26
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		# 豆形：上半用高次方壓平，下半用圓弧撐圓。
		var p := lerpf(3.4, 2.0, (sin(a) * 0.5 + 0.5))
		var rx := pow(absf(cos(a)), 2.0 / p)
		var ry := pow(absf(sin(a)), 2.0 / p)
		pts.append(Vector2(cos(a) * rx * w * 0.5, sin(a) * ry * h * 0.5))
	var t := Transform2D(0.0, Vector2(squash, stretch), 0.0, at)
	for i in range(pts.size()):
		pts[i] = t * pts[i]

	_draw_checked_color_polygon(pts, tint, "food_blob")

	# 內凹漸層：由上（暗）到下（亮）掃水平條。
	var inner := tint.darkened(0.34).lerp(Color("#331f2e"), 0.22)
	var low := tint.lightened(0.16)
	var steps := int(maxf(4.0, h))
	for i in range(steps):
		var u := (float(i) + 0.5) / float(steps)
		var y := at.y - h * 0.5 + u * h
		var half := _bean_half_width(u, w) * 0.94
		if half < 0.5:
			continue
		var c := inner.lerp(low, pow(u, 1.6))
		draw_rect(Rect2(at.x - half, y, half * 2.0, maxf(1.0, h / float(steps)) + 0.6), c)

	# 同色系細描邊：讓洞口「長在」果凍上，而不是貼上去。
	pts.append(pts[0])
	draw_polyline(pts, tint.darkened(0.55), maxf(1.5, r * 0.07), true)

	# 下緣外側的濕潤反光（果凍質感的關鍵那一筆）。
	var wet := Vector2(at.x, at.y + h * 0.46)
	draw_set_transform(wet, 0.0, Vector2(1.0, 0.36))
	draw_circle(Vector2.ZERO, w * 0.30, Color(1, 1, 1, 0.20))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 豆形的水平半寬：u=0 上緣（平）、u=1 下緣（圓）。
func _bean_half_width(u: float, w: float) -> float:
	var v := absf(u * 2.0 - 1.0)
	var p := lerpf(3.2, 2.0, u)
	return w * 0.5 * pow(maxf(0.0, 1.0 - pow(v, p)), 1.0 / p)


## 8 顆固定相位的亮點，隨 digest 往外擴散並淡出。
func _draw_food_sparks(at: Vector2, food_r: float, digest: float, tint: Color) -> void:
	var t := (digest - 0.45) / 0.55
	var spread := food_r * (1.1 + 1.6 * t)
	var alpha := (1.0 - t) * 0.85
	for i in range(8):
		var ang := TAU * float(i) / 8.0 + digest * 2.2
		var rr := spread * (0.75 + 0.25 * float(i % 3))
		var p := at + Vector2(cos(ang) * rr, sin(ang) * rr * 0.7)
		var size := food_r * 0.16 * (1.0 - 0.5 * t)
		if size <= 0.4:
			continue
		draw_circle(p, size, Color(tint.r, tint.g, tint.b, alpha))


func _luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


## 近似保色相調亮度：往灰階靠或往白靠，色相分量比例不變。
func _with_luma(c: Color, target: float) -> Color:
	var cur := _luma(c)
	if cur <= 0.001:
		return Color(target, target, target)
	var k := target / cur
	var r := clampf(c.r * k, 0.0, 1.0)
	var g := clampf(c.g * k, 0.0, 1.0)
	var b := clampf(c.b * k, 0.0, 1.0)
	return Color(r, g, b, 1.0)


## 大突破解鎖的進階外觀：光環畫在身體後面，王冠交給 headwear 那條路。
func _draw_looks(origin: Vector2, radius: float) -> void:
	if look_ids.has("aura"):
		var pulse := 0.5 + 0.5 * sin(_bounce_t * 1.6)
		draw_arc(_grip_warp_point(origin), radius * 1.28, 0.0, TAU, 48,
			Color(1.0, 0.82, 0.4, 0.25 + 0.25 * pulse), radius * 0.055)
	if look_ids.has("crown"):
		# 硬質配件：跟帽子一樣黏在「現在的頭頂」，只吃部分形變。
		var top := _grip_warp_point(Vector2(origin.x, origin.y - radius * 1.12 * _body_sy))
		var w := radius * 0.40 * lerpf(1.0, _face_sx, 0.3)
		var h := radius * 0.24 * lerpf(1.0, _face_sy, 0.3)
		for i in range(3):
			var x := -w + w * float(i)
			draw_line(top + Vector2(x, 0), top + Vector2(x, -h),
				Color(1.0, 0.82, 0.4, 0.9), radius * 0.045)


## 五官錨點（相對半徑 R）。刻意抽成常數表：日後換表情/換臉只要改這張表，
## 不必動 _draw_face 的繪製邏輯；也讓臉與貼圖比例可以分別調整。
const FACE_ANCHOR: Dictionary = {
	"eye_y": -0.08,        # 眼睛中心高度（負 = 中心之上）
	"eye_dx": 0.265,       # 眼距（左右各 R * eye_dx）
	"eye_r": 0.105,        # 眼球半徑
	"eye_glint_r": 0.038,  # 高光點半徑
	"eye_glint_off": -0.026, # 高光點位移
	"blush_x": 0.470,      # 腮紅水平位置
	"blush_y": 0.150,      # 腮紅垂直位置（相對眼高再往下）
	"blush_r": 0.090,      # 腮紅半徑
	"mouth_y": 0.250,      # 嘴中心高度
}

func _draw_face(origin: Vector2, radius: float) -> void:
	if _sick_left > 0.0:
		_draw_sick_face(_grip_warp_point(origin), radius)
		return
	if _stun_left > 0.0:
		_draw_dizzy_face(_grip_warp_point(origin), radius)
		_draw_eat_sparks(origin, radius)
		return
	var eye_y := origin.y + radius * float(FACE_ANCHOR["eye_y"]) * _face_sy
	# 眼睛跟身體一起變形（owner：表情要一起動）：
	# 位置吃各自軸的縮放（不會跑出臉外），眼球本身再用 transform 非等比壓扁。
	var eye_x := radius * float(FACE_ANCHOR["eye_dx"]) * _face_sx
	# 半徑不預乘縮放：下面用 draw_set_transform 把眼球本身也非等比壓扁，
	# 兩邊都乘會變成平方（壓一次、再壓一次）。
	var eye_r := radius * float(FACE_ANCHOR["eye_r"])
	var eye_glint_r := radius * float(FACE_ANCHOR["eye_glint_r"])
	var open := _blink_t <= 0.0
	# 身體縮到 0.14 之後眼睛只有 11px（約 1.4mm），表情會糊掉；
	# 依 owner 2026-12-29「比大拇指大一點」的體型，把五官比例放大到看得見。
	# 腮紅同時給回去，讀成圖一那種軟糖臉。
	var blush_y := eye_y + radius * float(FACE_ANCHOR["blush_y"]) * _face_sy
	var blush_r := radius * float(FACE_ANCHOR["blush_r"])
	for bs in [-1.0, 1.0]:
		draw_circle(_grip_warp_point(Vector2(origin.x + radius * float(FACE_ANCHOR["blush_x"]) * _face_sx * bs, blush_y)),
			blush_r * sqrt(_face_sx * _face_sy), Color(1.0, 0.52, 0.60, 0.26))

	for side in [-1.0, 1.0]:
		var eye_pos := _grip_warp_point(Vector2(origin.x + eye_x * side, eye_y))
		# 眼球本身也跟著非等比壓扁/拉長（只改位置與大小會像貼紙，
		# 變形時眼睛是橢圓才讀得出「整顆在受力」）。
		draw_set_transform(eye_pos, 0.0, Vector2(maxf(0.55, _face_sx), maxf(0.55, _face_sy)))
		if open:
			draw_circle(Vector2.ZERO, eye_r, Color("#1f2d3a"))
			draw_circle(Vector2(1, 1) * radius * float(FACE_ANCHOR["eye_glint_off"]),
				eye_glint_r, Color(1, 1, 1, 0.9))
		else:
			# 眨眼：一條弧線
			draw_line(Vector2(-radius * 0.07, 0), Vector2(radius * 0.07, 0),
				Color("#1f2d3a"), radius * 0.035)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 嘴巴：豆形凹洞，不是貼紙圓。開口量由表情決定。
	var mouth_y := origin.y + radius * float(FACE_ANCHOR["mouth_y"]) * _face_sy
	var open_amt := 0.55
	match expression_id:
		"happy":
			open_amt = 0.85
		"sleepy":
			open_amt = 0.18
		"excited":
			open_amt = 1.0
	# 咀嚼時把開口量往上推，閉合那幾格才讀得出「咬」
	var chew := _chew_curve()
	if chew > 0.0:
		# 咀嚼時不看表情，直接 0.12（近乎閉合）→ 1.0（大開），
		# 否則基礎值 0.55 會讓曲線的最小值看起來「一直半開」。
		open_amt = clampf(0.12 + chew * 0.88, 0.0, 1.0)
	# 消化收尾的滿足微笑：短暫把嘴巴收成小弧，之後自然交回常態表情。
	if _storm_face_t >= 0.0:
		var fk := clampf(_storm_face_t / STORM_FACE_TIME, 0.0, 1.0)
		open_amt = lerpf(open_amt, 0.42, 1.0 - fk)
	# 嘴巴（owner 2026-12-28 定案 A）：平常只有一條細弧線；
	# 只有進食／咀嚼時才往下張開成半圓口腔，嚼完收回弧線。
	_draw_smile(_grip_warp_point(Vector2(origin.x, mouth_y)).x, mouth_y, radius, open_amt)

	_draw_eat_sparks(origin, radius)


## 反胃表情（暗黑料理）：X 眼 + 波浪嘴 + 頭頂綠色小泡泡。
## 與暈眩分開畫，因為暈眩有星星跟倒數條，語意不同（暈眩=撞牆，反胃=吃壞）。
func _draw_sick_face(origin: Vector2, radius: float) -> void:
	var eye_y := origin.y - radius * 0.06
	var eye_dx := radius * 0.26
	var col := Color("#2f4f36")
	for side in [-1.0, 1.0]:
		var c := Vector2(origin.x + eye_dx * side, eye_y)
		var e := radius * 0.09
		draw_line(c - Vector2(e, e) * 0.8, c + Vector2(e, e) * 0.8, col, maxf(1.5, radius * 0.045))
		draw_line(c - Vector2(e, -e) * 0.8, c + Vector2(e, -e) * 0.8, col, maxf(1.5, radius * 0.045))

	# 波浪嘴：沿 x 正弦擺動，讀成「想吐」。
	var mouth_y := origin.y + radius * 0.26
	var pts := PackedVector2Array()
	var steps := 12
	for i in range(steps + 1):
		var u := float(i) / float(steps)
		var x := origin.x + lerpf(-radius * 0.24, radius * 0.24, u)
		pts.append(Vector2(x, mouth_y + sin(u * TAU * 1.5) * radius * 0.05))
	draw_polyline(pts, col, maxf(1.5, radius * 0.04), true)




## 暈眩表情：螺旋眼 + 波浪嘴（物理撞擊後的 😵‍💫）。
func _draw_dizzy_face(origin: Vector2, radius: float) -> void:
	var eye_y := origin.y - radius * 0.06
	var eye_dx := radius * 0.26
	for side in [-1.0, 1.0]:
		var c := Vector2(origin.x + eye_dx * side, eye_y)
		var spin := _stun_left * 9.0
		var prev := c
		for i in range(1, 13):
			var a := spin + TAU * float(i) / 12.0
			var rr := radius * 0.055 * float(i) / 12.0
			var p := c + Vector2(cos(a), sin(a)) * rr * 2.2
			draw_line(prev, p, Color("#1f2d3a"), maxf(1.0, radius * 0.018))
			prev = p
	var mouth_y := origin.y + radius * 0.24
	var w := radius * 0.14
	draw_line(Vector2(origin.x - w, mouth_y), Vector2(origin.x - w * 0.34, mouth_y + radius * 0.03),
		Color("#1f2d3a"), maxf(1.5, radius * 0.026))
	draw_line(Vector2(origin.x - w * 0.34, mouth_y + radius * 0.03), Vector2(origin.x + w * 0.34, mouth_y - radius * 0.03),
		Color("#1f2d3a"), maxf(1.5, radius * 0.026))
	draw_line(Vector2(origin.x + w * 0.34, mouth_y - radius * 0.03), Vector2(origin.x + w, mouth_y),
		Color("#1f2d3a"), maxf(1.5, radius * 0.026))


## 嘴邊粒子：位置以「嘴巴」為原點換算，才不必和 _draw_food 的座標打架。
func _draw_eat_sparks(origin: Vector2, radius: float) -> void:
	if _eat_sparks.is_empty():
		return
	var mouth := origin + Vector2(0.0, radius * 0.24)
	for sp in _eat_sparks:
		var life := float(sp["life"])
		var max_life := float(sp["max"])
		var u := clampf(life / max_life, 0.0, 1.0)
		var a := (1.0 - u) * 0.9
		var col: Color = sp["col"]
		var rad := radius * float(sp.get("r_base", 0.05)) * (1.0 - 0.45 * u)
		if rad <= 0.3:
			continue
		var at := mouth + (sp["p"] as Vector2)
		# 外圈淡光暈 + 內圈亮芯：單層圓在淺色身體上會糊掉。
		draw_circle(at, rad * 1.7, Color(col.r, col.g, col.b, a * 0.34))
		draw_circle(at, rad, Color(col.r, col.g, col.b, a))
		draw_circle(at, rad * 0.34, Color(1, 1, 1, a * 0.85))


## 嘴巴凹洞：上緣偏平微彎、下緣圓潤的豆形。
## 三個關鍵筆畫（依 owner 2026-12-25 規格）：
##   1. 上暗下亮的內凹漸層 —— 讓它像凹陷，不是平塗色塊
##   2. 同色系細描邊（比身體外框細很多）—— 把洞「吃進」果凍裡
##   3. 下緣外側的果凍濕潤微反光
## 口腔基底用 #331f2e，禁用純黑；無舌頭。
## 新嘴巴：平常一條細弧線，進食時張開成小口腔。
## 不用舊的 assets/face/mouth.png（owner：那張太醜）。
func _draw_smile(cx: float, cy: float, radius: float, open_amt: float) -> void:
	var ink := Color("#1f2d3a")
	# 只有咀嚼中才算「進食」；_chew_t < 0 就是靜止表情。
	var eat := clampf(_chew_curve() if _chew_t >= 0.0 else 0.0, 0.0, 1.0)
	# 嘴巴跟著撞擊形變一起被壓扁/拉長（owner：表情要一起動）。
	var w := radius * 0.30 * _face_sx
	# 弧線弧度隨吃東西變化：平常微微上揚（笑），進食時往下凹。
	var dip := radius * (0.06 + 0.14 * eat) * _face_sy
	var y0 := cy - radius * 0.02 * _face_sy
	var lw := maxf(1.6, radius * 0.030)
	if eat <= 0.02:
		# 靜態：一條三段折線的微笑弧（不用 Bezier，省節點也夠圓）。
		var pts := PackedVector2Array([
			Vector2(cx - w, y0 - radius * 0.01 * _face_sy),
			Vector2(cx - w * 0.45, y0 + radius * 0.055 * _face_sy),
			Vector2(cx, y0 + radius * 0.072 * _face_sy),
			Vector2(cx + w * 0.45, y0 + radius * 0.055 * _face_sy),
			Vector2(cx + w, y0 - radius * 0.01 * _face_sy),
		])
		draw_polyline(pts, ink, lw, true)
		return
	# 進食：口腔（深藍內底）+ 淺色口底 + 上緣唇線。
	var mouth := PackedVector2Array()
	var seg := 14
	for i in range(seg + 1):
		var u := float(i) / float(seg)      # 0..1 沿上緣
		var x := lerpf(-w, w, u)
		var y := y0 + sin(u * PI) * radius * 0.012
		mouth.append(Vector2(cx + x, y))
	# 上緣已包含兩個嘴角，下緣只加入內部點，避免重複頂點。
	for i in range(1, seg):
		var u2 := 1.0 - float(i) / float(seg)
		var x2 := lerpf(-w, w, u2)
		var y2 := y0 + sin(u2 * PI) * dip
		mouth.append(Vector2(cx + x2, y2))
	_draw_checked_color_polygon(mouth, Color("#0d2b47"), "smile")
	# 口底亮面（舌）：貼在下緣。
	var tongue_c := Vector2(cx, y0 + dip * 0.62)
	draw_set_transform(tongue_c, 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, w * 0.62, Color("#5b9fd0"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 唇線：上緣再壓一道，邊界才不會糊。
	draw_polyline(PackedVector2Array([
		Vector2(cx - w, y0), Vector2(cx, y0 + radius * 0.012), Vector2(cx + w, y0)
	]), ink, lw, true)


func _draw_headwear(origin: Vector2, radius: float) -> void:
	if headwear_id.is_empty():
		return

	# 接點跟著身體的垂直縮放走：頭被壓扁時帽子一起下來，不會浮在空中。
	var top := _grip_warp_point(Vector2(origin.x, origin.y - radius * 1.12 * _body_sy))
	# 硬質配件（帽子/眼鏡…）只吃 20~30% 形變，而且慢幾幀跟上（_acc_impact）。
	# 做法：把整組配件放到一個以「戴上去的接點」為中心的變換裡，
	# 帽子會被壓扁一點、但不會像膠體那樣整個被拉長 —— 讀起來才是硬物戴在軟糖上。
	var acc_flat := _impact_flat
	var k_acc := clampf(_acc_impact, -0.35, 1.0) * IMPACT_SQUASH_MAX
	var acc_sx := 1.0 - k_acc * acc_flat
	var acc_sy := 1.0 - k_acc * (1.0 - acc_flat)
	draw_set_transform(top, 0.0, Vector2(maxf(0.6, acc_sx), maxf(0.6, acc_sy)))
	match headwear_id:
		"hat_crown":
			var w := radius * 0.52
			var h := radius * 0.30
			var pts := PackedVector2Array([
				Vector2(-w, 0), Vector2(-w, -h),
				Vector2(-w * 0.5, -h * 0.45), Vector2(0, -h * 1.15),
				Vector2(w * 0.5, -h * 0.45), Vector2(w, -h),
				Vector2(w, 0),
			])
			_draw_checked_color_polygon(pts, Color("#ffd166"), "crown")
			draw_circle(Vector2(0, -h * 1.15), radius * 0.05, Color("#ff8a7a"))
		"hat_bow":
			draw_circle(Vector2(-radius * 0.16, 0), radius * 0.13, Color("#ff8a7a"))
			draw_circle(Vector2(radius * 0.16, 0), radius * 0.13, Color("#ff8a7a"))
			draw_circle(Vector2.ZERO, radius * 0.07, Color("#e05a4a"))
		"hat_leaf":
			# 葉子自己還要傾斜，所以把外層的形變乘進這組 transform（不覆蓋掉）。
			draw_set_transform(top, deg_to_rad(-25),
				Vector2(maxf(0.6, acc_sx), 0.55 * maxf(0.6, acc_sy)))
			draw_circle(Vector2.ZERO, radius * 0.20, Color("#2fa87c"))
			draw_set_transform(top, 0.0, Vector2(maxf(0.6, acc_sx), maxf(0.6, acc_sy)))
			draw_line(Vector2.ZERO, Vector2(radius * 0.16, -radius * 0.10),
				Color("#1f6b4d"), radius * 0.018)
		_:
			# 未知名稱：畫個小圓點提示資料有值
			draw_circle(Vector2.ZERO, radius * 0.09, Color("#ffd166"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
