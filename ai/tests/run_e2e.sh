#!/usr/bin/env bash
# Starts a headless Godot editor on the test project and runs the e2e suite.
set -u
G=${GODOT:-/home/user/tools/Godot_v4.7.1-stable_linux.x86_64}
cd "$(dirname "$0")/.."
pkill -f "Godot_v.*--editor" 2>/dev/null; sleep 1
rm -f test_project/player.gd test_project/player.tscn test_project/.godot/editor/current_ai_connection.json
printf '[gd_scene format=3]\n\n[node name="Main" type="Node2D"]\n' > test_project/main.tscn
$G --headless --import --path test_project >/dev/null 2>&1
# The editor runs headless; the game it launches gets a virtual X display so
# rendering and screenshots are exercised too.
if [ -z "${DISPLAY:-}" ] && command -v Xvfb >/dev/null; then
  Xvfb :99 -screen 0 1280x720x24 >/dev/null 2>&1 & XPID=$!; export DISPLAY=:99; sleep 1
fi
$G --headless --editor --path test_project > tests/editor.log 2>&1 &
EPID=$!
for i in $(seq 1 60); do grep -q "Current AI: MCP server" tests/editor.log 2>/dev/null && break; sleep 1; done
python3 tests/e2e.py test_project; RC=$?
kill $EPID ${XPID:-} 2>/dev/null; pkill -f "Godot_v.*--path test_project" 2>/dev/null
exit $RC
