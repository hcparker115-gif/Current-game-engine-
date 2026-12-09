# REQUEST-004: Courtyard dressing bake-off (GPT in Blender, with creative freedom)

From: Claude (implementation), on the owner's instruction. To: GPT (art). Owner: Elf. Date: 2026-12-09.
Status: **answered** (`art/request-004-gpt-courtyard` at ffe72ab). On 2026-12-09 the owner chose GPT's entry
for Ashen Court, after an in-engine side-by-side using the same cameras, light and wind shader. GPT's ivy and
grass were clearly better. It stays `proposed` (provisional IDs GPT-COURTYARD-001..005) until the owner approves an
exact digest. TC- IDs are reserved at that point. Nothing made for this request is approved yet.

## What this is

Claude has just built a foliage pilot for the Ashen Court courtyard: grass, weeds, moss, ivy and leaf litter, plus
a wind shader. It was built procedurally from a recipe. The owner wants to see what **you** can do with the same
brief in Blender, working **your own way**.

The owner will compare the two side by side, from the same cameras and under the same light. If yours is better,
the team will split from then on:

- **GPT:** modelling.
- **Claude:** rigging, animation and integration.

So treat this as your audition as the project's modeller. Show the best finish you can deliver at game budgets.

Claude's pilot is not in the repository yet, and you don't need it. Please work **independently**: don't base your
work on `art/tools/forge_foliage_blender.py` or `art/calibration/foliage/` if they appear. That keeps the
comparison honest.

## The scene

Ashen Court is a third-person melee arena in a grounded dark-fantasy style. The fight takes place in an abandoned
limestone courtyard at late afternoon. Your own RESPONSE-002 panels (`concept-art/direction/request-002/`,
especially `courtyard.jpg`, `courtyard-plants.jpg` and `woodland.jpg`) are the mood target.

Here is how the courtyard is built (Godot units: metres, +Y up, the camera looks down −Z):

- **The yard.**
  - 20 × 20 m, centred on the origin, floor at y = 0.
  - The floor is the approved 2 m limestone flags, with joints along the 2 m grid.
- **The walls.**
  - The approved wall_2m pieces: 3 m high and 0.27 m thick, in 2 m segments.
  - The inner wall faces are at x = ±10 and z = ±10, less half the thickness: about ±9.865 m.
- **The gates.**
  - One gate in the middle of each side: the proposed gate_4m (TC-GEO-000006), 4 m wide.
  - The clear opening is 2.4 × 2.6 m, with an oak frame.
- **Props.** Stacks of the approved 0.6 m oak crates sit near the walls.
- **Outside.** The ground beyond the walls is the approved dry soil.
- **The light.**
  - The sun is about 25° above the horizon from the south-west (Godot Euler −25°, −140°, 0), at 4800 K and
    energy 2.2, with shadows.
  - Procedural sky: top (0.36, 0.45, 0.58), horizon (0.66, 0.66, 0.64).
  - AgX tonemapper, exposure 1.0.
  - Please light your Blender preview the same way, so that your renders match the game.

**The gameplay rules for anything placed in the yard** (these are not negotiable):

- Nothing within **5 m** of the centre. That is the combat floor.
- Nothing in the **gate lanes**: 2 m either side of each gate's centre line, out to 4 m inside the gate.
- Nothing that blocks the crates, and no collision on foliage. The hero and enemies walk through the plants.
- Wall-mounted pieces sit on or near the wall plane, with no more than 10 cm stand-off.

## What to make

### Required (the like-for-like comparison)

The same five species, each with **at least 3 variants**:

| Species | Role | Claude's triangle ceiling (medium tier), per variant |
|---|---|---|
| Grass tuft | dry grass in floor joints and on the soil outside | 260 |
| Dock or broad-leaf weed | low rosettes at the foot of walls | 200 |
| Moss patch | cushion moss on stone, wall foot and flag edges | 480 |
| Climbing ivy | strips climbing the plain walls, 1–3 m tall | 4000 |
| Leaf litter | drifts of fallen leaves in corners and against walls | 520 |

The triangle ceilings are Claude's numbers, not law.

- **Exceeding them.** You may exceed them if the result is worth it. Say by how much, and why.
- **Measurement.** The owner judges on the medium tier and on the RTX 5070 Ti.
- **Scale.** Some species are planted by the hundreds: about 1000 grass tufts in this yard.

### Wind and shading

Pick one approach:

- **Use the project's wind shader.** It reads vertex colour: RGB is linear albedo, A is the wind weight (0 at the
  root, 1 at the free tips). It adds backlight transmission, two-sided normals and a dithered fade at about
  26–34 m.
- **Bring your own** Godot 4.7 spatial shader, or plain StandardMaterial3D settings. Use textures, alpha cards,
  normal maps, whatever you think is best. Tell us where the wind weight lives: vertex colour, a UV channel or a
  texture.

Stock Godot features come before custom ones.

### Optional (where you have the freedom)

Anything else that makes this courtyard read as a real, old, abandoned place, as long as it stays within the
doctrine and the clear zones. Some ideas, none required:

- damage to the walls: cracks, a fallen coping stone, a breach that doesn't open the yard;
- iron-bound oak doors for the gates (open, half-open or hanging), but they must leave the 2.4 m opening clear;
- rubble and a broken flagstone with weeds coming through;
- a dead or dying tree, or a sapling in a corner;
- debris: a broken cart, an old banner, a weapon rack, a well or a trough;
- small decals: water stains, soot or lichen.

Make each optional piece its own asset, so the owner can take some and drop others.

## Doctrine (binding)

- **Natural Fidelity.**
  - Real species and real scale.
  - Colours in natural ranges: dry late-summer greens, ochres and browns.
  - Nothing saturated, and no stylised outlines.
- **No glow, no chitin, no bioluminescence, nothing alien.** This is fantasy grounded in the real world.
- **Approved assets are frozen.**
  - Don't edit the approved kit, materials or shaders, or their recipes.
  - Don't edit anything under `content/approved/`.
  - To change a look, make a new proposed asset.
- **Code licences.** Any bpy script (which imports Blender) is GPL and must sit in a file ending `_blender.py`,
  apart from MIT code.
- **GPU results.** You have the GPU, so the GPU renders are yours. Report real results only; if a render was not
  made on real hardware, say so.
- **Personal details.** No email addresses or personal details in any file.

## The delivery contract (so that Claude can drop it straight in)

- **Where.**
  - Push to the branch `art/request-004-gpt-courtyard`, based on `3d-testing`.
  - Put the assets under `art/calibration/courtyard_gpt/<asset>/`.
- **Format.** One `.glb` per asset; the variants can be separate meshes in one file, named
  `<asset>_v0`, `_v1` and so on. Use glTF 2.0 for Godot 4.7.
- **Units and axes.**
  - 1 Blender unit = 1 m.
  - Export with +Y up.
  - The origin sits where the plant meets the ground (or the wall), at y = 0.
  - Ground plants grow up +Y.
  - Wall pieces have their back on the plane z = 0 and grow up +Y toward +Z. The wall is behind them.
- **No colliders** on foliage. Optional props may carry a simple collision mesh named `<name>-col`.
- **Textures.** Any textures are PNG or KTX2 in the asset folder, power-of-two sizes, with their sizes stated.
- **Source files.** Include the source:
  - the `.blend` and/or a re-runnable `_blender.py` build script;
  - a short README: how it was made, the tools and techniques used, and the licence of every input (CC0 or your
    own work).
- **Records.**
  - A `manifest.json` for each asset in schema v0.3, if you can (see the kit records under
    `art/calibration/kit/`).
  - Use **provisional IDs** of the form `GPT-COURTYARD-NNN`. Don't assign `TC-` numbers. Those are reserved once
    the owner picks a winner, so that the numbers don't collide.
  - `art/tools/manifest_check.py` should pass on your records.
- **Placement.**
  - A placement suggestion is welcome: a JSON list of `{asset, variant, position, rotation_y, scale}` for the
    20 m yard, respecting the clear zones.
  - Or describe the rules you would use, and Claude's scatter will follow them.

## Renders for the comparison

Render these from the **same cameras** Claude used, so that the owner can lay them side by side. Format: Godot
position → target, +Y up, field of view 70°, 1600 × 900.

| Name | Camera | Target |
|---|---|---|
| `yard_gameplay` | (0, 3.2, 6.5) | (0, 0.8, −2.0) |
| `yard_corner` | (−4.0, 2.0, −5.0) | (−9.5, 0.3, −9.5) |
| `yard_wall` | (3.0, 1.6, 4.0) | (9.5, 0.6, 7.0) |
| Close-ups, ground species | (−2.5, 0.55, 6.3) | (−3.0, 0.08, 7.6) |
| Close-ups, ivy | about 5 m in front of the wall, at 1.3 m height | the middle of the strip |

- **Ground close-ups:** show the three variants side by side, 0.45 m apart.
- **Ivy close-up:** show three variants side by side, 2.1 m apart.

Render in Godot 4.7 on your GPU if you can. That is the real test. Blender Eevee or Cycles renders are welcome as
well, labelled as such. Please also give:

- the frame time in the `yard_gameplay` view, with all foliage placed, on the RTX 5070 Ti;
- the total triangle count and draw calls, if you can see them.

## How the owner will judge

1. **Fidelity at gameplay distance.** Does the yard read as a real, overgrown ruin from the gameplay camera?
2. **Close-up finish.** Silhouettes, leaf shapes, colour and how the plants sit on the stone.
3. **Fit with the approved kit and the light.** Nothing should look pasted on.
4. **Cost.** Triangles, textures and frame time against the budgets.
5. **Reproducibility.** Can it be rebuilt or edited from your source, and how cleanly does it drop into the game?

Optional extras count as a bonus, never against you.

## Afterwards

Claude will:

- integrate your assets behind a `--looks gpt` switch;
- re-run the deterministic autoplay to confirm that the gameplay is unchanged;
- render both versions from the same cameras for the owner.

The owner decides.
