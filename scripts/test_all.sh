#!/usr/bin/env bash
# test_all.sh: runs every test. The GitHub Actions workflow and the pre-push hook call it.
#
# Quick by default: every build, the baseline and every rung on the 7 mazes, quick game tests.
# --full adds the saved worst-case mazes, random stress mazes and the full game suite.
#
# Needs java 11+ and python 3.9+ on the PATH, and MARS in ./Mars4_5.jar or $MARS_JAR.
set -u
cd "$(dirname "$0")/.."
export MARS_JAR="${MARS_JAR:-$PWD/Mars4_5.jar}"
export PYTHONDONTWRITEBYTECODE=1
FULL=0
[ "${1:-}" = "--full" ] && FULL=1
JOBS="${JOBS:-$(python3 -c 'import os; print(max(2, (os.cpu_count() or 4) - 1))')}"
LOG="$(mktemp -d "${TMPDIR:-/tmp}/gridworld-tests.XXXXXX")" || { echo "can't make a log folder"; exit 2; }
FAIL=0

if [ ! -f "$MARS_JAR" ]; then
    echo "MARS not found at $MARS_JAR (download Mars4_5.jar, see README)"; exit 2
fi

run() {   # run NAME COMMAND...: log the output, print one line
    local name="$1"; shift
    if "$@" > "$LOG/$name.log" 2>&1; then
        echo "  ok    $name"
    else
        echo "  FAIL  $name   (log below)"; sed 's/^/        /' "$LOG/$name.log" | tail -40; FAIL=1
    fi
}

echo "== every build assembles"
for f in src/*.asm src/tests/*.asm; do
    case "$f" in
        src/measure_main.asm) continue ;;   # the shared body the measure/trace files include
        src/demo.asm|src/measure*.asm|src/trace*.asm|src/tests/*.asm) ;;
        *) continue ;;
    esac
    # MARS exits 0 even when assembly fails, so check its output for "error".
    out=$(cd "$(dirname "$f")" && java -Djava.awt.headless=true -jar "$MARS_JAR" a "$(basename "$f")" 2>&1)
    if echo "$out" | grep -qi "error"; then echo "  FAIL  $f"; echo "$out" | head -20; FAIL=1; fi
done
[ $FAIL = 0 ] && echo "  ok    all entry files"

echo "== draw_cell corner test"
run t_corners bash -c 'cd src/tests && java -Djava.awt.headless=true -jar "$MARS_JAR" nc t_corners.asm | grep -c "  OK" | grep -qx 5'

echo "== correctness: baseline and every rung vs the Python reference ($JOBS at a time)"
TRACES="trace trace_pad trace_h4 trace_dial trace_pk trace_mo trace_dprow trace_dialb trace_pkb trace_mob"
MAZEDIRS="src/mazes"
if [ $FULL = 1 ]; then
    python3 harness/stress_mazes.py "$LOG/stress" 12 7 > /dev/null
    MAZEDIRS="src/mazes src/mazes/stumped $LOG/stress"
fi
for d in $MAZEDIRS; do
    for t in $TRACES; do
        [ -f "src/$t.asm" ] && echo "$t|$d"
    done
done | xargs -P "$JOBS" -I{} bash -c '
    t="${1%%|*}"; d="${1##*|}"; name="$t-$(basename "$d")"
    if python3 harness/compare.py --trace "src/$t.asm" --mazedir "$d" > "'"$LOG"'/$name.log" 2>&1; then
        echo "  ok    $name  $(grep "cases match" "'"$LOG"'/$name.log")"
    else
        echo "  FAIL  $name"; grep -E "FAIL|failed|GUARD" "'"$LOG"'/$name.log" | head -10 | sed "s/^/        /"
        touch "'"$LOG"'/failed"
    fi' _ {}
# The xargs jobs run in child shells and can't set FAIL, so a failure leaves a marker file.
[ -f "$LOG/failed" ] && FAIL=1

echo "== the game, played in MARS"
if [ $FULL = 1 ]; then
    run test_game python3 harness/test_game.py
else
    run test_game python3 harness/test_game.py --quick
fi

echo
if [ $FAIL = 0 ]; then echo "ALL TESTS PASSED"; else echo "SOME TESTS FAILED (logs in $LOG)"; fi
exit $FAIL
