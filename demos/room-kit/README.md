# Room Kit

**The Phase II proving scene.** A small room with two planted problems: a crate floating 0.35 m off the floor,
and a doorway too narrow to walk through. [`build.py`](build.py) has Current AI build the room, find both
problems, fix them inside a changeset, make a deliberately bad change, catch it against the saved report and
roll it back. Every step goes through MCP tools. Nothing writes the project's files directly, except that
`build.py` saves the rendered pictures into `screenshots/`.

| Before: the floating crate (camera `Cam`) | After the fix |
|---|---|
| ![Crate2 floats above the floor](screenshots/1-before-camera_Cam.png) | ![Crate2 rests on the floor](screenshots/2-fixed-camera_Cam.png) |
| ![Top view: a 0.5 m doorway](screenshots/1-before-top.png) | ![Top view: a 1.5 m doorway](screenshots/2-fixed-top.png) |

![Clay render of the fixed room from three-quarter view](screenshots/2-fixed-three_quarter.png)

## What it shows

- **`check` finds both planted problems** and makes no false positives on the walls, floor, table or the
  other crate. Each finding gives its evidence class and a fix.
- **The doorway is subtler than it looks.** At 1.0 m the agent's 0.7 m body fits, so a collider-only check
  would pass. But the baked navigation mesh doesn't go through: a bake narrows openings by the agent radius
  rounded up to whole cells. `check` measures the baked mesh too and says so. At 1.5 m an agent walks out of
  the room (5.66 m path).
- **The fix is one changeset.** It snaps the crate, widens the door twice, bakes navigation, and saves the
  passing report as the baseline (`tests/checks/room.json`).
- **A bad change is caught and undone.** Scaling the table non-uniformly and sinking it into the floor
  produces four regressions against the baseline. One `rollback` restores `room.tscn` byte for byte, undoes
  the edit in the open editor, and deletes the script and folder the change created. The next check matches
  the baseline again.

## Run it

Open an editor on this folder; it needs a display for `view`, and Xvfb works. Then run:

```bash
python3 build.py
```

It rebuilds everything from nothing. The run below is from Godot 4.7.1. Godot 4.5.1 gives the same transcript,
apart from render times.

## Transcript

```
== 1. Build the room (one undoable edit)
  38 ops applied, saved

== 2. A profile for this project
  res://current_ai_profile.json written

== 3. Check the room

First check: fail  errors 2, warnings 0, info 1  (10 objects)
  [error, deterministic] Crate2 floats 0.350 m above Floor/Mesh
  [info, deterministic] . 1 mesh(es) have no material and render default grey: Lamp/Mesh
  [error, deterministic] Doorway is too tight for a 0.70 m wide, 1.80 m tall agent: touches WallFront
  before the fix: navigation baked (10 polygons); can an agent walk out of the door? False (the path stops 2.30 m short: the destination is on a part of the mesh not connected to the start)
  rendered camera_Cam (coverage 0.85), top (coverage 0.355) in 237 ms (gl_compatibility)

== 4. Fix it inside a changeset
  snap Crate2: moved -0.35 m
  doorway opening widened to 1.0 m
  at 1.0 m: navigation baked (10 polygons); can an agent walk out of the door? False (the path stops 2.30 m short: the destination is on a part of the mesh not connected to the start)

Doorway check at 1.0 m: fail  errors 1, warnings 0, info 0  (10 objects)
  [error, deterministic] Doorway fits the agent's body, but the baked navigation mesh does not reach it (nearest walkable point 0.70 m away), so agents cannot path through
  doorway opening widened to 1.5 m
  at 1.5 m: navigation baked (14 polygons); can an agent walk out of the door? True, 5.6591 m

Check after the fix (saved as the baseline): pass  errors 0, warnings 0, info 1  (10 objects)
  [info, deterministic] . 1 mesh(es) have no material and render default grey: Lamp/Mesh
  committed 'Fix the floating crate and the narrow doorway': 2 file(s), 10 checkpointed call(s)
  rendered camera_Cam (coverage 0.85), top (coverage 0.355) in 181 ms (gl_compatibility)
  rendered three_quarter (coverage 0.326) in 169 ms (gl_compatibility)

== 5. A bad change, caught and rolled back

Check after the bad change: regressed  errors 2, warnings 2, info 1  (10 objects)
  [error, deterministic] Table is sunk 0.140 m into Floor/Mesh
  [warning, deterministic] Floor cuts through Table, about 0.140 m deep
  [error, deterministic] Table is a StaticBody3D with non-uniform scale [1.8, 0.6, 1.8]; physics will misbehave
  [warning, heuristic] Table is [2.88, 0.48, 1.62]; a table is about [1.6, 0.8, 0.9] (off by 80%)
  [info, deterministic] . 1 mesh(es) have no material and render default grey: Lamp/Mesh
  vs baseline: 4 regression(s), 0 fixed, 1 unchanged
    new: Table is sunk 0.140 m into Floor/Mesh
    new: Floor cuts through Table, about 0.140 m deep
    new: Table is a StaticBody3D with non-uniform scale [1.8, 0.6, 1.8]; physics will misbehave
    new: Table is [2.88, 0.48, 1.62]; a table is about [1.6, 0.8, 0.9] (off by 80%)
  rolled back: undid 1 edit(s), restored ['res://room.tscn'], removed ['res://scripts/table_notes.gd', 'res://scripts/']

Check after the rollback: pass  errors 0, warnings 0, info 1  (10 objects)
  [info, deterministic] . 1 mesh(es) have no material and render default grey: Lamp/Mesh
  vs baseline: 0 regression(s), 0 fixed, 1 unchanged
```

The one remaining note (`Lamp/Mesh` has no material) is info, not a warning: the lamp's bulb is meant to be
plain.
