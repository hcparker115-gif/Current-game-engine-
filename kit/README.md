# Current Kit

Pure-GDScript add-ons for the parts every game needs and every game gets slightly wrong. No native code, so they
work on every platform Godot exports to, including the web and mobile.

Copy `addons/current_kit` into your project. The classes register themselves by `class_name`; there's no plugin
to enable.

| Class | What it does |
|---|---|
| [`SaveFile`](addons/current_kit/save/save_file.gd) | A versioned save that survives crashes, corruption and upgrades |
| [`BTPlayer`](addons/current_kit/bt/bt_player.gd), [`BT`](addons/current_kit/bt/bt.gd) and the `BT*` nodes | Behaviour trees: shareable, saveable, deterministic, inspectable while running |

## SaveFile

```gdscript
var file := SaveFile.new("user://save.json", 3)          # path, current format version
file.defaults = func(): return {"xp": 0, "gold": 0, "items": []}
file.add_migration(1, func(d): d.gold = d.get("coins", 0); d.erase("coins"); return d)   # v1 -> v2
file.add_migration(2, func(d): d.items.append("map"); return d)                          # v2 -> v3

var data := file.load()       # upgraded to v3; defaults() if there is no save
data.xp += 50
file.store(data)
```

What it guarantees:

- **Atomic writes.** The new save goes to a temporary file, the previous save becomes `save.bak.json`, then the
  temporary file is moved into place. A crash at any point leaves a loadable save.
- **Damage is caught.** Each save ends with a SHA-256 of its contents (the last key, `"_sha256"`, so the file is
  still plain JSON). A file that fails it (a flipped bit, a half-synced cloud copy) is treated as corrupt instead of
  loading wrong values. To edit a save by hand, delete that key; a save without one loads unchecked.
- **Corrupt saves are never lost.** An unreadable file is copied aside as `save.corrupt-<time>-<hash>.json` and
  the backup is loaded instead. The same bad file is copied once however often it is loaded, and only the newest
  `max_kept_copies` (5) copies are kept.
- **Autosave without a hitch.** `store_async(data)` copies the data and encodes and writes it on a worker thread
  (about 5 ms of main-thread time for a 300 KB save instead of 18 ms); `stored` fires when it is on disk.
- **Old saves upgrade** one version at a time through your migrations. Fields an old save lacks come from
  `defaults`.
- **Newer saves are protected.** If a player goes back to an older build, the save is copied aside first, loads
  without losing fields this build doesn't know, and keeps its version number when stored again.
- **Numbers keep their type.** JSON has one number type and Godot reads it as float. In the default `Format.JSON`,
  whole numbers come back as `int`. `Format.TYPED` stores Godot's own types (vectors, colours, packed arrays, exact
  int and float) using `JSON.from_native`.

After `load()`, `status` is `NEW`, `LOADED`, `BACKUP` or `NEWER`, and `messages` holds any warnings, ready for a
log or a "your save was restored from a backup" notice.

Rules for migrations: never edit one that has shipped; add a new version instead. A version with nothing to
change needs no step. Test each step on a real save from that version (see `tests/test_save.gd`).

## Behaviour trees

A tree is a `Resource` made of nodes. Build it in code with `BT`, or in the inspector, and save it as a `.tres`.
A `BTPlayer` child node runs it for its parent:

```gdscript
var tree := BT.selector([
    BT.sequence([BT.condition(&"is_hurt"), BT.action(&"retreat")], true),        # reactive: re-checked every tick
    BT.sequence([BT.condition(&"sees_enemy"), BT.cooldown(BT.action(&"shoot"), 0.4)], true),
    BT.sequence([BT.action(&"pick_waypoint"), BT.action(&"walk_to_waypoint"), BT.wait(1.0, 2.0)]),
], true)

var brain := BTPlayer.new()
brain.tree = tree          # one tree can serve every soldier
brain.seed = soldier_id    # their random choices differ, and replay exactly
soldier.add_child(brain)
```

Actions are methods on the agent that return `BT.SUCCESS`, `BT.FAILURE` or `BT.RUNNING` (or a bool, or nothing
for success). `BT.run(func(ctx): ...)` and `BT.when(func(ctx): ...)` take a lambda instead.

| Nodes | |
|---|---|
| `BTSequence`, `BTSelector` | In order until one fails / succeeds. `reactive` re-checks earlier children every tick and aborts the running one when an earlier child changes its mind. `random_order` shuffles with the agent's seeded RNG |
| `BTParallel` | Every child each tick, until `success_count` succeed or `failure_count` fail |
| `BTInverter`, `BTAlways`, `BTRepeat`, `BTCooldown`, `BTTimeLimit` | Decorators |
| `BTAction`, `BTCondition`, `BTCall` | Call the agent (or a lambda) |
| `BTWait`, `BTCheck`, `BTSet` | Wait with seeded jitter; compare or write the blackboard |

What it guarantees:

- **Shared trees, separate state.** Nodes are read-only while running; each agent's progress, timers and memory
  live in its `BTContext`. A thousand soldiers can share one tree resource.
- **Aborts always clean up.** When a branch is interrupted (a reactive guard, a time limit, `reset()`), every
  running node below it gets `_exit`, and `BTAction.abort_method` is called on the agent.
- **Deterministic.** `BTPlayer` ticks in fixed steps of game time (`ticks_per_second`, default 10), and all
  randomness comes from the agent's seeded RNG. The same game time in different frame sizes gives the same
  decisions on the same ticks. The tests check this.
- **Inspectable.** `describe()` prints the tree with each node's last status and tick, with running nodes marked.
  Current AI can read it from a running game with `game call` on the player's path.
- **Checked.** `validate()` (also run by `BTPlayer` at start) reports empty composites, decorators without a child,
  actions without a method, and cycles.

Cost: about 3 µs per node ticked, in GDScript on a 2.1 GHz Xeon. The soldier tree in `tests/bench_bt.gd` ticks
around ten nodes per agent and costs about 30 µs, so 100 agents at 10 ticks a second use 3% of a core, and 1,000
use 30%. That suits units, bosses and squads. Crowds of thousands belong in Current Native's `CrowdSim`.

## Tests

```bash
GODOT=/path/to/godot kit/tests/run.sh
```

CI runs them on Godot 4.5, 4.6 and 4.7.
