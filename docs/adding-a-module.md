# Adding a native module

A worked outline for adding a module to Current Native, using a made-up `Heatmap` (a grid of values that spread
and decay each step) as the example. CrowdSim is the full reference: `src/core/crowd.*`,
`src/godot/crowd_sim.*`.

Before you start, check it earns its place: measure the GDScript version first. A module is worth it when the
work is a tight loop over many items every frame. Rules, UI and one-off logic stay in script.

## 1. The core (`src/core/heatmap.h`, `.cpp`)

Plain C++17, namespace `current`, no Godot headers. This is where the algorithm lives.

```cpp
#pragma once
#include <cstdint>
#include <vector>

namespace current {

class Heatmap {
public:
	static constexpr float FIXED_DT = 1.0f / 60.0f;
	void resize(int w, int h);
	void add(int x, int y, float v);
	void step(float dt);  // spread to neighbours, then decay
	float at(int x, int y) const;
	uint64_t checksum() const;  // for the determinism test
private:
	int w_ = 0, h_ = 0;
	std::vector<float> v_, next_;
};

} // namespace current
```

Rules for core code:

- **Follow the [determinism rules](determinism.md).** Use fixed steps, no libm transcendentals, your own
  seeded randomness, and parallel work that doesn't depend on order.
- **Trust your inputs.** Validation belongs in the binding, so the core stays fast and simple to test.
- **No allocation in the per-step path** where you can avoid it. Keep scratch buffers as members.

`SConstruct` picks up every file in `src/core/` and `src/godot/` automatically.

## 2. Unit tests

Add `tests/test_heatmap.cpp` (copy the small `CHECK` harness from `tests/test_crowd.cpp`), then register it in
`SConstruct` beside `test_crowd`:

```python
heat_bin = test_env.Program("build/test_heatmap", ["tests/test_heatmap.cpp"] + core_objs)
run_heat = test_env.Command("build/.heatmap_passed", heat_bin, "$SOURCE && touch $TARGET")
Alias("tests", [run_tests, run_det, run_heat, bench_bin])
```

Test the edges: an empty grid, one cell, values at the borders, a long run staying finite. `scons tests` runs
everything; CI runs it on every push.

If the module simulates over time, give it a golden test with `src/core/golden.h`. Hash the state that matters
every so often and let `golden::run_cli` handle recording and checking:

```cpp
#include "../src/core/golden.h"
using namespace current;

golden::Trace run() {
	golden::Trace t;
	Heatmap m;
	m.resize(64, 64);
	for (int step = 0; step < 600; step++) {
		if (step % 50 == 0) m.add(step % 64, 32, 10.0f);
		m.step(Heatmap::FIXED_DT);
		if (step % 60 == 0) t.checkpoint(step, "heat", m.checksum());
	}
	return t;
}
int main(int argc, char **argv) { return golden::run_cli(argc, argv, run); }
```

Record once with `build/test_heatmap_golden --record tests/heatmap_expected.txt`, then check with `--check`. A
failure names the first checkpoint that differs and the last one that matched. Add the check to the determinism
job in `.github/workflows/ci.yml` so CI runs it on every platform, as `tests/determinism.cpp` does for crowds.
Scripts get the same harness through the `GoldenTrace` class.

## 3. The binding (`src/godot/heatmap_node.h`, `.cpp`)

A thin class that converts Godot types and **validates every argument**. A mistake in script must give an error
with a backtrace, never a crash.

```cpp
void HeatmapNode::add(const Vector2i &cell, float v) {
	ERR_FAIL_COND_MSG(!std::isfinite(v), "Heatmap.add: value must be finite");
	ERR_FAIL_COND_MSG(cell.x < 0 || cell.y < 0 || cell.x >= w_ || cell.y >= h_,
			vformat("Heatmap.add: cell %s is outside the %dx%d grid", cell, w_, h_));
	core_.add(cell.x, cell.y, v);
}
```

Checklist for each bound method:

- **Sizes and counts** are capped. A huge `resize` must fail with a message, not allocate gigabytes.
  CrowdSim's `MAX_*` constants are a model.
- **Floats** are finite. **Indices** are in range. **Array lengths** match each other.
- **Return values on failure** are documented (`-1`, empty array) and safe to use.
- **Use `PackedArray`s** for bulk data. One call with 10,000 values beats 10,000 calls.

Register the class in `src/godot/register_types.cpp`:

```cpp
GDREGISTER_CLASS(current::HeatmapNode);
```

## 4. Fuzz it

Add the class name to `CLASSES` in `tests/godot/fuzz.gd`. The fuzzer enumerates the class's methods through
ClassDB and calls them with hostile values: NaN, infinity, huge sizes, negative indices and mismatched arrays.
CI runs it on Godot 4.5, 4.6 and 4.7. Then run it locally:

```bash
native/tools/prepare_project.sh native/tests/godot
```

```bash
godot --headless --path native/tests/godot -s fuzz.gd -- --rounds=4000 --seed=1
```

## 5. Document it

Create `doc_classes/HeatmapNode.xml` in Godot's class reference format (copy `CrowdSim.xml`). Describe every
method and property, including units, ranges and what happens on bad input. Then:

```bash
native/tools/api_docs.py
```

That writes `docs/api/HeatmapNode.md`. CI runs `api_docs.py --check`, which fails if any bound method or
property has no description. The same XML is compiled into debug builds, so the class shows in the editor's help.

## 6. Benchmark it

Write the benchmark on `src/core/perf.h`. Setup is not timed; each call to `measure` is:

```cpp
#include "perf.h"
using namespace current;

int main(int argc, char **argv) {
	perf::Suite s("heatmap");
	for (int n : {64, 256}) {
		s.add("step/" + std::to_string(n), [n](perf::Run &r) {
			Heatmap m;
			m.resize(n, n);
			r.items(n * n);  // also report ns per cell
			r.warmup(10, [&] { m.step(Heatmap::FIXED_DT); });
			r.measure(200, [&] { m.step(Heatmap::FIXED_DT); });
		});
	}
	return perf::run_cli(argc, argv, s);
}
```

Running it prints a table; `--json` prints what `tools/perf_gate.py` reads. Add it to the perf job in
`.github/workflows/ci.yml` (or to `bench_crowd.cpp`), and CI will fail any commit that makes it more than 10%
slower than the one before. Also measure it against the GDScript it replaces and put both numbers in
`native/README.md`, with the hardware. A module that isn't measurably faster should not exist.

## 7. Add it to the architecture page

Add a row to the Modules table in [architecture.md](architecture.md).
