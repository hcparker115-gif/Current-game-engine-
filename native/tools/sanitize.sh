#!/usr/bin/env bash
# Builds the engine-free tests under the sanitizers and runs them; fails on the first report.
#
#   native/tools/sanitize.sh            AddressSanitizer + UndefinedBehaviorSanitizer, then ThreadSanitizer
#   native/tools/sanitize.sh asan       only ASan + UBSan
#   native/tools/sanitize.sh tsan       only TSan (the threaded crowd and the determinism battles)
#
# ASan + UBSan: out-of-bounds and use-after-free, leaks, and undefined behaviour, including
# float-to-int overflow (not in -fsanitize=undefined by default). A left shift of a negative
# int in DeterministicMath.exp was found this way. TSan: data races in the threaded step.
# Uses g++ (its sanitizer runtimes ship with it); CXX=clang++ works where clang's are installed.
set -euo pipefail
cd "$(dirname "$0")/.."
CXX=${CXX:-g++}
which=${1:-all}
out=build/san
mkdir -p "$out"
base=(-std=c++17 -O1 -g -fno-omit-frame-pointer -ffp-contract=off -pthread -Isrc/core)
core=(src/core/*.cpp)

export ASAN_OPTIONS=detect_leaks=1:strict_string_checks=1:detect_stack_use_after_return=1:abort_on_error=1
export UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1
export TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1

pids=()
build() {  # compile in the background; wait_all fails if any compile failed
	$CXX "${base[@]}" "$@" &
	pids+=($!)
}
wait_all() {
	local p
	for p in "${pids[@]}"; do wait "$p"; done
	pids=()
}

run() {  # name, then the command
	local name=$1
	shift
	echo "== $name"
	"$@"
}

if [[ $which == all || $which == asan ]]; then
	asan=(-fsanitize=address,undefined,float-cast-overflow -fno-sanitize-recover=all)
	build "${asan[@]}" tests/test_crowd.cpp "${core[@]}" -o $out/test_crowd_asan
	build "${asan[@]}" tests/determinism.cpp "${core[@]}" -o $out/determinism_asan
	build "${asan[@]}" tests/test_dmath.cpp -o $out/test_dmath_asan
	build "${asan[@]}" tests/test_golden.cpp -o $out/test_golden_asan
	build "${asan[@]}" tests/test_perf.cpp -o $out/test_perf_asan
	build "${asan[@]}" tests/test_spatial.cpp "${core[@]}" -o $out/test_spatial_asan
	wait_all
	run "crowd (asan+ubsan)" $out/test_crowd_asan
	run "determinism (asan+ubsan)" $out/determinism_asan --check tests/determinism_expected.txt
	run "dmath (asan+ubsan)" $out/test_dmath_asan tests/dmath_expected.txt
	run "golden (asan+ubsan)" $out/test_golden_asan
	run "perf harness (asan+ubsan)" $out/test_perf_asan
	run "spatial index and projectiles (asan+ubsan)" $out/test_spatial_asan
fi

if [[ $which == all || $which == tsan ]]; then
	tsan=(-fsanitize=thread)
	build "${tsan[@]}" tests/test_crowd.cpp "${core[@]}" -o $out/test_crowd_tsan
	build "${tsan[@]}" tests/determinism.cpp "${core[@]}" -o $out/determinism_tsan
	wait_all
	run "crowd (tsan)" $out/test_crowd_tsan
	run "determinism (tsan)" $out/determinism_tsan --check tests/determinism_expected.txt
fi
echo "sanitizers: clean"
