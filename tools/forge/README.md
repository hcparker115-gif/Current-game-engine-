# Current Creature Forge

Turns a creature definition (JSON) into a game-ready `.glb`: a skinned, textured mesh with its
skeleton, animation clips and a report of checks. Blender does the work headless at build time.
The game only ships the `.glb`; Blender is never a runtime dependency.

```bash
python3 tools/forge/forge.py demos/fracture-line/content/creatures/echo_husk.json
```

```bash
godot --path tools/forge/inspect -s inspect.gd -- CREATURE.glb CREATURE.report.json OUT_DIR
```

The first command writes `echo_husk.glb` and `echo_husk.report.json` next to the definition and
exits non-zero if a check fails. The second loads the `.glb` the way the game does, checks what
Godot actually received and renders a 12-view contact sheet (`OUT_DIR/sheet.png`).

Needs Blender 4.0 or later on `PATH` (or `BLENDER=/path/to/blender`) and NumPy for Blender's glTF
exporter. On Debian/Ubuntu: `apt-get install blender python3-numpy`.

## What it builds

| Stage | How |
|---|---|
| Body | a sphere per joint, a tapered cone per bone, ellipsoid muscle masses; fused with a voxel remesh, smoothed, decimated to `body_tris` |
| Skeleton | from the same joints; `digits` generates finger chains (thumb 2 joints, fingers 3) |
| Body weights | Blender's automatic (heat) weights, at most 4 per vertex, normalised |
| Hard parts | curved shells (`shell`), scattered leaf plates (`scatter`), placed plates (`leaves`), flat slabs cut to an outline (`plate`, for shields and fins), crystals (`crystal`) and a core (`core`, a sphere or an ellipsoid); faceted and weighted 100% to one bone; `"mirror": true` makes the `_R` copy. A material with `alpha` below 1 is see-through glass |
| Surface | a procedural dark-chitin shader (plate cells, seams, edge wear, sinew fibres, joint glow) baked by Cycles to albedo, roughness, normal and emission maps |
| Clips | keyed poses or a gait generator, eased, with a ground solver that keeps feet at rest height (or the lowest bone on the floor for a death) |
| Checks | on the deformed mesh: clearance between parts, feet planted, pelvis lowered, core visible from the front, rigid parts |

Pose angles are in degrees in armature space: `pitch` moves a limb's tip forward and up, `yaw`
turns toward the character's left, `roll` turns about the forward axis. `move` shifts a bone, and
`scale` (a number, or `[across, along, across]` in the bone's own axes) swells it and whatever is
weighted to it, such as a throat sac. Definition space is metres,
+Y up, +Z forward; the character's right is −X, so `_L` bones are on +X.

## Props

A definition with `"kind": "prop"` (a gun, tool or pickup) goes to `prop_blender.py` instead: a
hard-surface model with no skeleton. It is built from side-view outlines (`profile`, concave
allowed), bent bars (`strip`), boxes, cylinders along any axis, hollow rings (`tube`), rings of
strips (`ring_boxes`), hexagonal cells (`hex_cells`), diamond crystals (`crystal`) and pointed
prisms, alone or in a ring (`prism`), and ellipsoids (`ball`). Hard edges get a bevel. Materials can be see-through glass
(`alpha`) or dark until the game lights them (`glow_color` with no `glow`). Each entry in `nodes` becomes its own
object with a pivot, so the game can move it (a drum, hammer, trigger); `parent` hangs one node off
another, and `markers` are empty points such as the muzzle. Prop space is metres, +Y up, muzzle
toward −Z. Checks: `size` along an axis and a triangle budget.

```bash
godot --resolution 800x500 --path tools/forge/inspect -s inspect_prop.gd -- PROP.glb PROP.report.json OUT_DIR
```

checks every node and marker arrived and renders a six-view sheet.

## Licences

`forge_blender.py` and `prop_blender.py` import Blender's Python API, so they are **GPL-3.0-or-later**, and they are kept
apart from the rest of The Current (MIT). `forge.py` only starts Blender as a separate program, and
`inspect/` is plain Godot; both are MIT. What the forge outputs (meshes, textures, clips) is your
content, not covered by the GPL.
