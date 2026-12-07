#!/usr/bin/env bash
# Starts a headless Godot editor on a scratch copy of the test project and runs
# the e2e suite against it. The committed test_project/ is never modified.
#
#   GODOT=/path/to/godot ai/tests/run_e2e.sh                   the e2e suite
#   GODOT=/path/to/godot ai/tests/run_e2e.sh tests/stress.py   the server stress (nightly)
set -u
G=${GODOT:?set GODOT to the Godot editor binary}
PY=${PYTHON:-python3}
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
P="$WORK/project"
cp -R test_project "$P"
rm -rf "$P/addons" "$P/.godot"
cp -R addons "$P/addons"
printf '[gd_scene format=3]\n\n[node name="Main" type="Node2D"]\n' > "$P/main.tscn"
rm -f "$P/player.gd" "$P/player.tscn"
# Leave the runtime autoload out: enabling the plugin must register it on its own.
"$PY" - "$P/project.godot" <<'PYEOF'
import re, sys
p = sys.argv[1]; s = open(p).read()
open(p, "w").write(re.sub(r"\[autoload\]\n\nCurrentAIRuntime=[^\n]*\n\n", "", s))
PYEOF
# A test-only editor plugin for the one changeset check the MCP tools cannot drive.
cp -R tests/unit/changeset_probe "$P/addons/changeset_probe"
"$PY" - "$P/project.godot" <<'PYEOF'
import re, sys
p = sys.argv[1]; s = open(p).read()
s = re.sub(r'(enabled=PackedStringArray\()', r'\1"res://addons/changeset_probe/plugin.cfg", ', s)
open(p, "w").write(s)
PYEOF
"$G" --headless --import --path "$P" >/dev/null 2>&1
# Unit tests: plain SceneTree scripts, no editor.
mkdir -p "$P/unit_tests"
cp tests/unit/*.gd "$P/unit_tests/"
URC=0
for t in "$P"/unit_tests/*_test.gd; do
  "$G" --headless --path "$P" --script "res://unit_tests/$(basename "$t")" > "$WORK/unit.log" 2>&1 \
    || { echo "UNIT TEST FAILED: $(basename "$t")"; URC=1; }
  grep -E "^  (ok|FAIL)|failed$|SCRIPT ERROR" "$WORK/unit.log" || true
done
# The editor runs headless; the game it launches gets a virtual X display (when
# Xvfb is available) so rendering and screenshots are exercised too.
XPID=""
if [ -z "${DISPLAY:-}" ] && command -v Xvfb >/dev/null; then
  Xvfb :99 -screen 0 1280x720x24 >/dev/null 2>&1 & XPID=$!; export DISPLAY=:99; sleep 1
fi
LOG=tests/editor.log
"$G" --headless --editor --path "$P" > "$LOG" 2>&1 &
EPID=$!
for i in $(seq 1 90); do grep -q "Current AI: MCP server" "$LOG" 2>/dev/null && break; sleep 1; done
"$PY" "${1:-tests/e2e.py}" "$P"; RC=$?
[ $URC -ne 0 ] && RC=1
kill $EPID $XPID 2>/dev/null
sleep 1
pkill -f -- "--path $P" 2>/dev/null
rm -rf "$WORK"
exit $RC
