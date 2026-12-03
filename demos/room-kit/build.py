#!/usr/bin/env python3
"""Builds, checks, fixes and stress-tests the Room Kit scene through Current AI only.

Start the editor on this folder (it needs a display for `view`; Xvfb is fine), then:
    python3 build.py
Every change goes through an MCP tool; nothing here writes the project's files.
It prints a transcript and saves renders to screenshots/.
"""
import json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "ai", "clients"))
from current_ai import CurrentAI

ai = CurrentAI(HERE)


def call(tool, **args):
    r = ai.try_call(tool, **args)
    if "error" in r:
        print(f"  ! {tool}: {r['error']}")
    return r


def say(*a):
    print(*a, flush=True)


def report(r, label):
    say(f"\n{label}: {r['result']}  errors {r['counts']['error']}, warnings {r['counts']['warning']}, info {r['counts']['info']}"
        f"  ({r['objects']} objects)")
    for f in r["findings"]:
        say(f"  [{f['severity']}, {f['evidence']}] {f['message']}")
    if "baseline" in r:
        b = r["baseline"]
        say(f"  vs baseline: {len(b['regressions'])} regression(s), {len(b['fixed'])} fixed, {b['unchanged']} unchanged")
        for m in b["regressions"]:
            say(f"    new: {m}")


def shots(name, **args):
    # The renders are this script's output, not part of the project: Godot skips the folder.
    os.makedirs(os.path.join(HERE, "screenshots"), exist_ok=True)
    open(os.path.join(HERE, "screenshots", ".gdignore"), "w").close()
    r = call("view", **args)
    for i, img in enumerate(ai.last_images):
        v = r["views"][i]["name"]
        open(os.path.join(HERE, "screenshots", f"{name}-{v}.png"), "wb").write(img)
    say(f"  rendered {', '.join(v['name'] + ' (coverage ' + str(v.get('coverage', '-')) + ')' for v in r['views'])}"
        f" in {r['render_ms']:.0f} ms ({r['renderer']})")


def aim(eye, target):
    """rotation_degrees for a Camera3D at `eye` looking at `target` (cameras look along -Z)."""
    dx, dy, dz = (t - e for t, e in zip(target, eye))
    return [round(math.degrees(math.atan2(dy, math.hypot(dx, dz))), 2), round(math.degrees(math.atan2(-dx, -dz)), 2), 0]


def box(name, size, pos, parent=".", body=True, colour=None):
    p = name if parent == "." else f"{parent}/{name}"
    ops = [{"op": "add", "type": "StaticBody3D" if body else "Node3D", "name": name, "parent": parent, "properties": {"position": pos}},
           {"op": "add", "type": "MeshInstance3D", "parent": p, "name": "Mesh",
            "properties": {"mesh": "new:BoxMesh", "mesh:size": size} | ({"material_override": "new:StandardMaterial3D",
                           "material_override:albedo_color": colour} if colour else {})}]
    if body:
        ops.append({"op": "add", "type": "CollisionShape3D", "parent": p, "name": "Shape",
                    "properties": {"shape": "new:BoxShape3D", "shape:size": size}})
    return ops


say("== 1. Build the room (one undoable edit)")
call("scene_create", path="res://room.tscn", root_type="Node3D", root_name="Room", overwrite=True)
wood, stone, crate = "#8a6a4a", "#6f7378", "#a07a3c"
ops = (box("Floor", [8.4, 0.2, 6.4], [0, -0.1, 0], colour=stone)
       + box("Step", [2, 0.2, 2], [1.5, -0.1, 4.2], colour=stone)
       + box("WallBack", [8, 3, 0.2], [0, 1.5, -3.1], colour=stone)
       + box("WallLeft", [0.2, 3, 6], [-4.1, 1.5, 0], colour=stone)
       + box("WallRight", [0.2, 3, 6], [4.1, 1.5, 0], colour=stone)
       # The front wall is CSG: a slab with a doorway cut out of it. Planted problem: the cut is 0.5 m wide.
       + [{"op": "add", "type": "CSGCombiner3D", "name": "WallFront", "properties": {"position": [0, 0, 3.1], "use_collision": True}},
          {"op": "add", "type": "CSGBox3D", "parent": "WallFront", "name": "Slab",
           "properties": {"size": [8.4, 3, 0.2], "position": [0, 1.5, 0], "material": "new:StandardMaterial3D", "material:albedo_color": stone}},
          {"op": "add", "type": "CSGBox3D", "parent": "WallFront", "name": "Opening",
           "properties": {"operation": "subtraction", "size": [0.5, 2.1, 0.4], "position": [1.5, 1.05, 0]}},
          {"op": "add", "type": "Marker3D", "name": "Doorway", "properties": {"position": [1.5, 0, 3.1]}},
          {"op": "group", "node": "Doorway", "group": "doorway"},
          {"op": "group", "node": "Floor", "group": "ground"},
          {"op": "group", "node": "Step", "group": "ground"}]
       + box("Table", [1.6, 0.8, 0.9], [-1.5, 0.4, -1.5], colour=wood)
       + box("Crate", [0.8, 0.8, 0.8], [2, 0.4, -2], colour=crate)
       # Planted problem: this crate floats 0.35 m above the floor.
       + box("Crate2", [0.8, 0.8, 0.8], [2.9, 0.75, -2], colour=crate)
       + [{"op": "add", "type": "Node3D", "name": "Lamp", "properties": {"position": [0, 2.6, 0]}},
          {"op": "add", "type": "MeshInstance3D", "parent": "Lamp", "name": "Mesh",
           "properties": {"mesh": "new:SphereMesh", "mesh:radius": 0.2, "mesh:height": 0.4}},
          {"op": "add", "type": "OmniLight3D", "parent": "Lamp", "name": "Light", "properties": {"omni_range": 7, "light_energy": 1.4}},
          {"op": "group", "node": "Lamp", "group": "no_ground_check"},
          {"op": "add", "type": "DirectionalLight3D", "name": "Sun", "properties": {"rotation_degrees": [-55, 35, 0], "light_energy": 0.6}},
          # Inside the room, by the door, looking at the crates.
          {"op": "add", "type": "Camera3D", "name": "Cam",
           "properties": {"position": [-3.2, 2.2, 2.4], "rotation_degrees": aim([-3.2, 2.2, 2.4], [2.2, 0.4, -2]), "fov": 60}},
          {"op": "add", "type": "NavigationRegion3D", "name": "Nav"}])
r = call("edit", description="Build the room kit", save=True, ops=ops)
say(f"  {len(r['applied'])} ops applied, saved")

say("\n== 2. A profile for this project")
profile = {"version": 1, "agent": {"height": 1.8, "radius": 0.35},
           "kinds": {"crate": {"match": "Crate*", "size": [0.8, 0.8, 0.8], "tolerance": 0.2},
                     "table": {"match": "Table*", "size": [1.6, 0.8, 0.9], "tolerance": 0.25}}}
r = call("script_write", path="res://current_ai_profile.json", content=json.dumps(profile, indent=2) + "\n",
         **({"sha": call("script_read", path="res://current_ai_profile.json")["sha"]} if os.path.exists(os.path.join(HERE, "current_ai_profile.json")) else {}))
say("  res://current_ai_profile.json written")

say("\n== 3. Check the room")
report(call("check", action="run"), "First check")
OUTSIDE = {"from": [-2, 0, 1], "to": [1.5, 0, 4.6]}
def walk(label):
    r = call("edit", description="Bake navigation", save=True,
             ops=[{"op": "bake_navigation", "node": "Nav", "source": "scene", "agent": {"height": 1.8, "radius": 0.35}}])
    w = call("spatial", action="reach", **OUTSIDE)
    say(f"  {label}: navigation baked ({r['applied'][0]['polygons']} polygons); can an agent walk out of the door? "
        f"{w.get('reachable')}" + (f", {w['path_length']} m" if w.get("reachable") else f" ({w.get('reason', '')})"))
walk("before the fix")
shots("1-before", views=["camera:Cam", "top"], mode="lit", size=[640, 400])

say("\n== 4. Fix it inside a changeset")
call("changeset", action="begin", label="Fix the floating crate and the narrow doorway")
r = call("edit", description="Snap Crate2 to the floor", ops=[{"op": "snap", "node": "Crate2"}])
say(f"  snap Crate2: moved {r['applied'][0]['moved_y']} m")
r = call("edit", description="Widen the doorway", save=True,
         ops=[{"op": "set", "node": "WallFront/Opening", "properties": {"size": [1.0, 2.1, 0.4]}}])
say("  doorway opening widened to 1.0 m")
walk("at 1.0 m")
report(call("check", action="run", checks=["navigation"]), "Doorway check at 1.0 m")
r = call("edit", description="Widen the doorway again", save=True,
         ops=[{"op": "set", "node": "WallFront/Opening", "properties": {"size": [1.5, 2.1, 0.4]}}])
say("  doorway opening widened to 1.5 m")
walk("at 1.5 m")
r = call("check", action="run", save_as="res://tests/checks/room.json")
report(r, "Check after the fix (saved as the baseline)")
c = call("changeset", action="commit")["committed"]
say(f"  committed '{c['label']}': {len(c['files'])} file(s), {c['calls']} checkpointed call(s)")
shots("2-fixed", views=["camera:Cam", "top"], mode="lit", size=[640, 400])
shots("2-fixed", views=["three_quarter"], mode="clay", size=[640, 400])

say("\n== 5. A bad change, caught and rolled back")
call("changeset", action="begin", label="Make the table bigger")
call("edit", description="Scale the table", save=True,
     ops=[{"op": "set", "node": "Table", "properties": {"scale": [1.8, 0.6, 1.8], "position": [-1.5, 0.1, -1.5]}}])
call("script_write", path="res://scripts/table_notes.gd", content="extends Node\n# notes about the big table\n")
report(call("check", action="run", baseline="res://tests/checks/room.json"), "Check after the bad change")
r = call("changeset", action="rollback")
say(f"  rolled back: undid {len(r['undone'])} edit(s), restored {r['restored']}, removed {r['removed']}")
report(call("check", action="run", baseline="res://tests/checks/room.json"), "Check after the rollback")
