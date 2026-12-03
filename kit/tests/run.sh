#!/usr/bin/env bash
# Runs every Current Kit test script in Godot. Usage: GODOT=/path/to/godot kit/tests/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
: "${GODOT:?set GODOT to a Godot 4.5+ binary}"
rm -rf "$here/addons" && cp -R "$here/../addons" "$here/addons"
"$GODOT" --headless --import --path "$here" > /dev/null 2>&1 || true
status=0
for t in "$here"/test_*.gd; do
  name="$(basename "$t")"
  if "$GODOT" --headless --path "$here" -s "$name" > "$here/.last.log" 2>&1 && grep -q " OK$" "$here/.last.log" \
      && ! grep -qE "leaked at exit|still in use at exit" "$here/.last.log"; then
    echo "ok    $name ($(grep -m1 ' checks, ' "$here/.last.log"))"
  else
    echo "FAIL  $name"; cat "$here/.last.log"; status=1
  fi
done
exit $status
