#!/usr/bin/env bash
# Fetch the pinned godot-cpp. 4.5-stable bindings run on Godot 4.5 and newer.
# (godot-cpp master tracks the next engine release and is not used here.)
set -e
cd "$(dirname "$0")"
[ -d godot-cpp ] || git clone --depth 1 --branch godot-4.5-stable https://github.com/godotengine/godot-cpp.git godot-cpp
