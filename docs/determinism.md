# Determinism

**The rule:** the same inputs, applied at the same fixed steps, give the same simulation bit for bit, on every
platform The Current supports and whether or not the work is spread across threads.

This is what lets a game record a replay as a list of commands, run lockstep multiplayer, check a save against a
server, or catch a gameplay change in a test by comparing checksums.

## What is covered

| Platform | Compiler | Checked in CI |
|---|---|---|
| Linux x86-64 | GCC | yes |
| Windows x86-64 | MSVC (`/fp:precise`) | yes |
| macOS arm64 | Apple clang | yes |
| Web | Emscripten (WebAssembly, run in Node) | yes |

The check is [`native/tests/determinism.cpp`](../native/tests/determinism.cpp). It plays one scripted battle
that uses every crowd system: terrain, a breakable wall that forces field rebuilds, four agent kinds, soldiers,
civilians, structures, ranged attackers, push zones, area damage, piercing shots, recycling, deaths and respawns.
A second battle mixes in civilian agents that flee, reach shelters and are hunted, with a wall broken mid-run.
It prints a checksum of every agent's position, health and id every 150 steps. Every platform must print exactly
[`determinism_expected.txt`](../native/tests/determinism_expected.txt).

The same battle is also run with the per-agent work split across four threads, and again with the work chunks
run in reverse order. Both must match the serial run.

The maths kit has its own check on the same four platforms, [`native/tests/test_dmath.cpp`](../native/tests/test_dmath.cpp): `sin`, `cos`,
`atan`, `atan2`, `exp`, `log` and `hypot` over 200,000 inputs each must hash to exactly what V8 produces
([`dmath_oracle.js`](../native/tests/dmath_oracle.js)).

Sentinel Rise holds its own mission sim to the same rule. Its golden tests replay recorded games from the
original JavaScript version on all 20 maps and compare a checksum every 20 ticks.

## Golden tests for your own game

The same check is available to any game. In C++, `src/core/golden.h` records checkpoint hashes, saves them as a
golden file and compares later runs (`golden::run_cli` gives a test binary `--record` and `--check`). In GDScript,
`GoldenTrace` does the same:

```gdscript
var trace := GoldenTrace.new()
for step in 600:
    sim.step()
    if step % 60 == 0:
        trace.put(sim.positions).put(sim.health)
        trace.checkpoint(step, "units")
var r := trace.compare_file("res://tests/golden/level1.txt")
if not r.ok:
    push_error(r.message)  # names the first divergence and the last match
```

Both use one text format, so a trace recorded by a native test can be checked from script and the other way round.

## What a module must do

Code in `native/src/core` (and any other code that claims to be deterministic) follows these rules.

1. **Fixed steps.** Simulation advances in fixed steps (`Crowd::FIXED_DT`, 1/60 s; `current::FixedStep` for your
   own modules). Frame time decides how many steps to run, never how big a step is. `CrowdSim.max_steps` caps catch-up after a stall.
2. **No contraction.** Build with `-ffp-contract=off` (GCC and clang). Without it, the compiler may fuse `a*b+c`
   into one FMA instruction on some CPUs and not others, and results drift. This was found the hard way: the
   Sentinel golden tests failed on CI's newer GCC until the flag was added. MSVC uses `/fp:precise`. Never use
   `-ffast-math`.
3. **No libm transcendentals in the sim.** `sin`, `cos`, `atan2`, `exp` and `log` can differ in the last bit
   between C libraries. Use `current::dmath` (`src/core/dmath.h`): fdlibm's algorithms, identical everywhere and
   bit-for-bit equal to V8's `Math` functions. `sqrt` needs no replacement (IEEE requires it to be exact). From
   GDScript, use the `DeterministicMath` class.
4. **Own the randomness.** Use `current::Rng` (PCG32) or a stateless `current::hash01(seed, id, step)` from
   `src/core/drandom.h`; for a port of a JavaScript game, `current::Mulberry32`. Never `rand()`,
   `std::random_device` or a `std::` distribution, whose output is implementation-defined. In GDScript, Godot's
   `RandomNumberGenerator` is deterministic for `randi`, `randf`, `randi_range` and `randf_range`; avoid `randfn`.
5. **Order-independent parallel work.** Per-agent work may run in any order on any thread. It reads only the
   previous state and writes only its own agent. Anything that combines results (sums, event lists) is merged
   afterwards in a fixed order.
6. **Stable iteration.** Never iterate an `unordered_map` or `unordered_set`, or sort with a comparator that
   has ties, where the order affects results.
7. **Stable ids.** Agent ids, event order and recycling follow fixed rules, so the same inputs produce the same
   ids.

## What is not covered

- **Rendering, audio and anything driven by frame time** are presentation only. Their state never feeds back
  into the simulation.
- **GDScript game rules** run on Godot's own floating point, which is IEEE double everywhere it ships. It is
  deterministic in practice, but The Current doesn't test it. Keep rules that must replay exactly in a native
  module.
- **Different builds of the module.** A change to the sim code changes results by design. Version your replays
  and saves.
- **32-bit x86 with x87 floating point.** Not a supported target.

## Changing the sim

A change that alters behaviour on purpose changes the checksums. Re-record the expected file with
`build/determinism --record tests/determinism_expected.txt`. Then check on at least one other platform (CI does this
for you), and say in the commit message that results changed.
