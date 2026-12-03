#!/usr/bin/env bash
# Starts a headless Godot editor on a scratch copy of the test project and runs
# the e2e suite against it. The committed test_project/ is never modified.
#
#   GODOT=/path/to/godot ai/tests/run_e2e.sh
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
"$G" --headless --import --path "$P" >/dev/null 2>&1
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
"$PY" tests/e2e.py "$P"; RC=$?
kill $EPID $XPID 2>/dev/null
sleep 1
pkill -f -- "--path $P" 2>/dev/null
rm -rf "$WORK"
exit $RC
