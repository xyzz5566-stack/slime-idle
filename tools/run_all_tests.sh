#!/usr/bin/env bash
# Slime Idle 回歸測試：每個測試檔獨立目錄，避免 class_name 快取與 autoload 互相干擾。
set -uo pipefail

PROJ="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
FAILED=0

# 規則 17-1：只有在「整份 TODO.md 全部勾選完畢」時才允許跑全套。
# 中途跑全套＝浪費額度。用 SLIME_FULL_SUITE=1 明確覆寫。
if [ "${SLIME_FULL_SUITE:-0}" != "1" ]; then
	if grep -q '^- \[ \]' "$PROJ/TODO.md" 2>/dev/null; then
		echo "SKIP：TODO.md 仍有未勾選項目；只跑單一測試檔。要強制全套請設 SLIME_FULL_SUITE=1" >&2
		exit 0
	fi
fi

prepare() {
	local dir=$1 projfile=$2
	rm -rf "$dir"
	mkdir -p "$dir"
	cp -r "$PROJ/scripts" "$PROJ/data" "$PROJ/scenes" "$PROJ/assets" "$PROJ/tests" "$dir/"
	cp "$dir/tests/$projfile" "$dir/project.godot"
	# 清掉上一輪的 user:// 存檔。測試專案共用 config/name，不刪就會讀到舊進度，
	# 出現「progress score fresh 21」「stage1 locked」這類看起來像程式的假紅燈。
	local appname
	appname=$(sed -n 's/^config\/name="\(.*\)"$/\1/p' "$dir/project.godot" | head -1)
	if [ -n "$appname" ]; then
		rm -rf "$HOME/.local/share/godot/app_userdata/$appname"
	fi
}

run_scene() {
	local name=$1 dir=$2
	"$GODOT" --headless --path "$dir" --import >/dev/null 2>&1
	local out
	out=$("$GODOT" --headless --path "$dir" 2>&1)
	local code=$?
	local summary
	summary=$(printf '%s\n' "$out" | grep -E "^=== (FAILURES|RESULT|.*PASS)|^FAIL |ALL PASS" | tail -12)
	printf '\n### %s (exit=%s)\n%s\n' "$name" "$code" "$summary"
	if [ "$code" -ne 0 ] || printf '%s' "$out" | grep -q "^FAIL "; then
		FAILED=$((FAILED + 1))
	fi
}

run_s() {
	local name=$1 dir=$2 script=$3
	"$GODOT" --headless --path "$dir" --import >/dev/null 2>&1
	local out
	out=$("$GODOT" --headless --path "$dir" -s "$script" 2>&1)
	local code=$?
	local summary
	summary=$(printf '%s\n' "$out" | grep -E "^=== |^FAIL |^OK|ALL PASS|pass /" | tail -12)
	printf '\n### %s (exit=%s)\n%s\n' "$name" "$code" "$summary"
	if [ "$code" -ne 0 ] || printf '%s' "$out" | grep -q "^FAIL "; then
		FAILED=$((FAILED + 1))
	fi
}

prepare /tmp/t1 project.godot
run_scene "t1 TestMain" /tmp/t1

prepare /tmp/t2 project_stage2.godot
run_scene "t2 TestStage2" /tmp/t2

prepare /tmp/t3 project_stage3.godot
run_scene "t3 TestStage3" /tmp/t3

prepare /tmp/t4 project_stage4.godot
run_scene "t4 TestStage4" /tmp/t4

prepare /tmp/t5 project_mining.godot
run_scene "t5 TestMining" /tmp/t5

prepare /tmp/t6 project_newmods.godot
run_scene "t6 TestNewModules" /tmp/t6

prepare /tmp/t7 project_devclock.godot
run_scene "t7 TestDevClock" /tmp/t7

prepare /tmp/t8 project_economy.godot
run_s "t8 TestEconomy" /tmp/t8 "res://tests/TestEconomyRunner.gd"

prepare /tmp/t10 project_tutorial.godot
run_scene "t10 TestTutorial" /tmp/t10

prepare /tmp/t11 project_codexui.godot
run_scene "t11 TestCodexUI" /tmp/t11

prepare /tmp/t12 project_codexsets.godot
run_scene "t12 TestCodexSets" /tmp/t12

prepare /tmp/t13 project_codexsetsui.godot
run_scene "t13 TestCodexSetsUI" /tmp/t13

prepare /tmp/t15 project_season.godot
run_scene "t15 TestSeason" /tmp/t15

prepare /tmp/t16 project_seasonrank.godot
run_scene "t16 TestSeasonRank" /tmp/t16

prepare /tmp/t17 project_seasonrankui.godot
run_scene "t17 TestSeasonRankUI" /tmp/t17

prepare /tmp/t18 project_battlefield.godot
run_scene "t18 TestBattleField" /tmp/t18

prepare /tmp/t19 project_runskills.godot
run_scene "t19 TestRunSkills" /tmp/t19

prepare /tmp/t21 project_guideui.godot
run_scene "t21 TestGuideUI" /tmp/t21

prepare /tmp/t20 project_battleui.godot
run_scene "t20 TestBattleUI" /tmp/t20

prepare /tmp/t9 project_datalayer.godot
run_s "t9 TestDataLayer" /tmp/t9 "res://tests/TestDataLayerRunner.gd"

printf '\n=== SWEEP RESULT: %d failing suite(s) ===\n' "$FAILED"
exit $((FAILED > 0))