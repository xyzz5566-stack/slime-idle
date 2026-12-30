extends RefCounted

## ============================================================================
## UiPrefs.gd — 玩家可調的 UI／消費偏好（獨立小檔，不塞進存檔）
##
## 為什麼獨立：這是「操作習慣」不是遊戲進度，換裝置或重存檔都該保留，
## 也不該讓 GameManager 的存檔格式再多一個欄位。
## 目前只有一項：愛心幣大量支出（≥100）是否要二次確認。
## ============================================================================

const PATH: String = "user://ui_prefs.cfg"
const SECTION: String = "hearts"


## ≥100 愛心幣是否需要「確認才扣款」。預設 true（保護手指）。
static func hearts_confirm_enabled() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return true
	return bool(cfg.get_value(SECTION, "confirm_over_100", true))


static func set_hearts_confirm_enabled(value: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value(SECTION, "confirm_over_100", value)
	cfg.save(PATH)
