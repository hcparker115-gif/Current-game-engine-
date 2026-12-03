#!/usr/bin/env bash
# Registers every .gdextension in a Godot project before its first import.
#
# Godot 4.5–4.7 crash on exit (signal 11) when a GDExtension that registers a
# class is discovered during a project's first scan, e.g. the first
# `godot --headless --import` in CI. Listing the extensions in
# .godot/extension_list.cfg makes Godot load them at startup instead, and the
# import exits cleanly. Safe to run on an already-imported project.
#
#   native/tools/prepare_project.sh path/to/project
set -eu
P=${1:?usage: prepare_project.sh <project dir>}
mkdir -p "$P/.godot"
list="$P/.godot/extension_list.cfg"
touch "$list"
( cd "$P" && find -L . -name '*.gdextension' -not -path './.godot/*' | sed 's#^\./#res://#' ) | while read -r ext; do
  grep -qxF "$ext" "$list" || echo "$ext" >> "$list"
done
cat "$list"
