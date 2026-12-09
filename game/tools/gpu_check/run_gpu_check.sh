#!/bin/sh
# AC-GPU-001: run from this folder. Writes AC-GPU-001-results/ and AC-GPU-001-results.zip here.
cd "$(dirname "$0")" || exit 1
chmod +x ./AshenCourt.x86_64
./AshenCourt.x86_64 --resolution 1920x1080 -- --gpu-check "$(pwd)/AC-GPU-001-results"
echo "Done. Send back AC-GPU-001-results.zip from this folder."
