# Art pipeline tools (PROPOSED)

Implementation of the "meanwhile" items in
[REQUEST-001](../../concept-art/proposals/REQUEST-001-art-direction.md): the asset record format, its checker, the
material recipe format and the Blender bake path. Everything here is `proposed`; nothing is approved until the
owner approves an exact output digest.

## Asset records: schema v0.3 and the checker

[`art/schema/asset-manifest.v0.3.schema.json`](../schema/asset-manifest.v0.3.schema.json) is a new file. v0.2
(`concept-art/technical/asset-manifest.schema.json`) is unchanged. v0.3 closes the gaps listed in the AD-001
plan:
- An approved record must carry non-null hashes for its source, every dependency, every variant and every map.
- Approval binds the exact output digest and the profile digest.
- The category must match the ID prefix (`TC-MAT` ↔ material, and so on).
- A material needs its physical block: tile size, texel density, height amplitude, normal convention and maps.
- Licences and URIs may not be empty.
- Each record lists its tests (`pending`, `pass`, `fail`, or `not_applicable` with a reason).
- A map may name its `condition` (AD-008's clean and weathered variants).

`manifest_check.py` (MIT) covers what JSON Schema cannot express:

```bash
python3 art/tools/manifest_check.py
```

```bash
python3 -m unittest art/tools/test_manifest_check.py
```

It checks:
- unique IDs;
- dependencies resolve, at the right version and output digest, with no cycles;
- every file exists and matches its hash;
- one map per role per condition, each in the colour space its role requires (base colour and emissive sRGB,
  the rest linear);
- ORM is marked derived;
- PNG sizes and bit depths match the record;
- texels per metre agree with the map size;
- normal maps are OpenGL;
- the tests and the validation state agree;
- an approved record's outputs still match the digest that was approved.

The tests plant each mistake once and confirm it is caught (21 tests).

## Materials: recipe → bake → board

A material is a recipe (`art/calibration/materials/<slug>/recipe.json`): tile size, resolution, reflectance,
grain, height amplitude, and per-condition roughness, brightness and weathering.

```bash
python3 art/tools/bake_material.py art/calibration/materials/brushed_steel/recipe.json
```

The driver (MIT) runs Blender headless on `bake_material_blender.py`. That file is GPL-3.0-or-later because it
imports `bpy`; it is kept separate, and its outputs are not covered by the GPL. The bake:
- builds the recipe as a Cycles node graph;
- evaluates every noise on a 4D torus over the UV square, so the maps tile by construction;
- bakes per condition to float images and encodes them with fixed formulas (linear to sRGB for base colour,
  raw values for data), so no colour-management default can change them.

It writes:
- `maps/<condition>/{base_color,normal,roughness,metallic,height,orm}.png` (2K; height 16-bit);
- `source/<slug>.blend`, for a person to open in Blender;
- `bake_report.json`;
- `manifest.json`.

The bake checks:
- roughness and base colour stay inside the recipe's ranges;
- normals are unit length, average straight up, and carry the grain after 8-bit encoding;
- the grain runs along U;
- every map's wrap-around step is an ordinary step for that map. A ramp is the negative control.
- a dome swatch proves the OpenGL (+Y) convention.

Two bakes give byte-identical maps.

Then, in the calibration project:

```bash
godot --headless --path art/calibration -s tools/build_board.gd -- --import-settings
```

```bash
godot --headless --path art/calibration --import
```

```bash
godot --headless --path art/calibration -s tools/build_board.gd
```

```bash
godot --headless --path art/calibration -s tools/validate_board.gd
```

```bash
xvfb-run -a godot --path art/calibration -s tools/capture.gd -- --scene=res://materials/brushed_steel/board.tscn --check
```

The board follows AD-008's review board: the same sphere and a flat 2 × 2 m panel (the 1 m tile repeated 2 × 2)
for clean, clean with anisotropy off (an A/B column) and weathered. It renders under the calibration presets plus
`grazing` (the neutral sun lowered to 8°), from five cameras. Texture scales are physical.

`validate_board.gd` checks:
- the import settings: runtime maps VRAM-compressed with mipmaps, the normal map as a normal map, unread masters
  kept;
- that each column uses its condition's maps at the physical scale;
- the anisotropy settings;
- the presets.

It also records each texture's resident size, not its PNG size.

`capture.gd --check` measures the brightest highlight on each sphere under studio light. Brushed metal stretches
highlights across the grain; Godot's positive anisotropy stretches them along the tangent, which here is the
grain. So the materials use −0.6, and the check fails with the wrong sign: +0.6 reads 0.60, −0.6 reads 1.44,
off reads 0.47.

## Brushed steel (TC-MAT-000001, implementation test)

Its numbers are placeholders until art direction supplies the pilot table:
- reflectance: iron F0 from Real-Time Rendering;
- roughness: the REQUEST-001 example row.

Weathering on a tile is surface ageing only. Wear that follows contact and exposure needs a mesh and belongs to
AD-009.

**Found on the board:** on the weathered panel, the smudge pattern (four features per tile) visibly repeats
across 2 × 2 tiles under studio and outdoor light. It needs lower-frequency or non-repeating smudges, or a
per-mesh mask, for art direction to decide.

Resident memory at 2K with mipmaps (Godot chose DXT1/BC1 for colour and ORM, BC5 for normals):
- base colour and ORM: 2.8 MB each;
- normal: 5.6 MB.
That is 11.2 MB per condition, against 1.5 MB of PNG.

**On the owner's GPU (RTX 5070 Ti, 2026-12-08):** the board passed. Records are in
`art/calibration/gpu-results/2026-12-08-board-brushed-steel-rtx5070ti/`.
- The highlight check reads the same as on the software renderer: v/h 1.40 with anisotropy, 0.48 without.
- The images match the software renders within 0.5 levels on average.
- GPU time per frame: median 1.2 ms, worst p99 4.3 ms, at the 30 fps cap.

## Approval

```bash
python3 art/tools/approve.py MANIFEST --owner NAME --reference TEXT
```

The tool refuses unless the record passes the checker and every test is `pass` or `not_applicable`. It then
writes `validation.json` beside the record, sets the style profile's hash
([`art/styles/neutral-calibration.json`](../styles/neutral-calibration.json)), and binds `approval.output_sha256`.
From then on, `manifest_check.py` fails the record if any output changes.

The hashed source of a material is its recipe. Together with the bake script, which is pinned in `source.tools`,
it reproduces the maps byte for byte, so a rebake keeps the approval. The `.blend` file is a convenience copy:
Blender writes different bytes on every save, so it is not hashed.

**Approved:** TC-MAT-000001 brushed steel 0.1.0 (owner, 2026-12-08), output `22c062a0…bcbc5d7f`. The weathered
version is approved as is; its smudge repetition is noted.
