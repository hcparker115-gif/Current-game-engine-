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

Reinforcements from RESPONSE-001 (section 5):
- **Required tests:** a material lists `bake-checks`, `godot-import`, `board-render-gpu` and `owner-review`;
  a technical record lists `owner-review`. `not_applicable` needs a reason.
- **Required maps per condition:** base colour, normal, and roughness or ORM, for every condition. A missing one
  fails.
- **Profile digests:** the record's style profile (`art/styles/<id>.json`, or a versioned
  `art/styles/<id>/<version>.json`) must exist and declare the record's version; a pinned `style.sha256` must
  match the file; an approval's `profile_sha256` must match the pin.
- **Path escapes:** every URI must stay inside the repository (no absolute paths, drive letters, backslashes or
  `..`).
- **Immutable versions:** `approve.py` writes `history/<version>.json`. The checker fails if a snapshot's files
  have changed, if the record goes back to an older version, or if an approved version is edited in place.
- **Tool hashes:** bakes record the full SHA-256 of each script and the Git commit they ran from (`+dirty` if
  tracked files had local changes).

The tests plant each mistake once and confirm it is caught (27 tests).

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

**Approved versions are frozen.** If the record at the recipe's version is approved, the bake still runs, but:
- identical outputs leave every file and the record exactly as they were ("rebake matches approval");
- different outputs are thrown away, the approved files are restored, and the bake fails.
To change an approved material, raise the recipe's version.

### Recipe format 0.2: the RESPONSE-001 pilots

Limestone, oak, woven canvas and dry soil use `current-material-recipe/0.2`, with the art director's numbers
copied verbatim and unknowns left null. Brushed steel stays on format 0.1 and its own code path, which still
rebakes to the approved bytes.

The work is split by licence:
- Blender (`bake_material_blender.py`, GPL) bakes only seamless noise fields, three to a bake.
- [`material_kinds.py`](material_kinds.py) (MIT, numpy) composes the maps and measures them.

Conventions:
- **Base colour:** a field interpolates between the recipe's two sRGB endpoints in linear light. These are
  art-directed texture values, not measured reflectance.
- **Height:** peak-to-valley in mm. The 16-bit height map spans exactly 0..1 of it, and a check measures it.
- **Normals:** computed from that height at the physical texel size, so normal and height agree.
- **Sub-texel detail is filtered, not drawn:** no field is finer than 4 px per feature, and a check enforces
  it. Oak pores (0.1–0.5 mm, below the 0.49 mm texel) show as streaked roughness and colour.
- **Canvas weave:** snapped to 8 px (0.977 mm, inside the 0.8–1.5 mm brief), 256 repeats per 0.25 m tile. It
  tiles exactly, and each mip level averages whole repeats. The threads are tightly packed, so the
  over-crossings read as a basket texture, not a checkerboard.
- **AO:** the ORM's red channel is a cavity term from the height map, where the recipe asks for one
  (limestone, canvas, soil). Boards turn AO on for those materials.
- **Weathered tiles (decision B):** intrinsic ageing only. Limestone has grime in pores, oak raised and
  dirtier grain, canvas dirt in the hollows of the weave, soil settled dust. Wear that follows a mesh comes
  later, per mesh.

The checks (31–35 per material) cover:
- colour inside the sRGB endpoints, and using its range;
- roughness inside each condition's range, and using it;
- unit normals that average straight up and carry relief after 8-bit encoding;
- relief under a per-recipe tilt limit;
- the exact peak-to-valley;
- pattern direction (along U, isotropic, or the weave's spectral peak on both axes);
- seams on every map, with a ramp as negative control;
- sub-texel filtering;
- a dome swatch through the same normal function, proving OpenGL +Y.

The masters are large: about 174 MB for the four pilots. Most of it is the 16-bit height maps, and dry soil's
noise compresses worst (59 MB). That matters for D6 (plain Git or LFS).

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

The boards adapt to the material:
- brushed metal has three columns, with anisotropy and the A/B column;
- the isotropic pilots have clean and weathered columns only;
- materials with a derived AO turn it on.

Their ORM imports use Godot's stock roughness-from-normal limiter: the roughness mips absorb the normal map's
variance, so fine relief seen from far away turns into roughness instead of shimmering. Steel keeps the import
it was approved with.

Godot never writes a manifest; its JSON would turn integers into floats. `validate_board.gd` writes
`godot_report.json`, then a Python step records the result:

```bash
python3 art/tools/record_board_tests.py
```

An approved material is checked like the others, but none of its files are written. `build_board.gd` keeps
its board unless given `--force`.

`validate_board.gd` checks:
- the import settings: runtime maps VRAM-compressed with mipmaps, the normal map as a normal map, unread masters
  kept;
- that each column uses its condition's maps at the physical scale;
- the anisotropy settings;
- the presets.

It also records each texture's resident size, not its PNG size.

`capture.gd --check` measures the brightest highlight on each sphere under studio light. For the isotropic
pilots it checks that the highlight is round (software renderer: v/h 0.80–0.85). Brushed metal stretches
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
writes `validation.json` beside the record, sets the style profile's hash and binds `approval.output_sha256`.
From then on, `manifest_check.py` fails the record if any output changes.

**Style profiles are versioned, never edited** (Proposal A, approved 2026-12-08). Each version lives at
`art/styles/<id>/<version>.json`:
- [`neutral-calibration/0.1.0.json`](../styles/neutral-calibration/0.1.0.json) is the original file, moved with
  its bytes unchanged, so steel's pinned hash still holds. Steel's `validation.json` still names the old path,
  `art/styles/neutral-calibration.json`. It is part of an approved record and is left as written.
- [`neutral-calibration/0.2.0.json`](../styles/neutral-calibration/0.2.0.json) is a technical reference, not a
  game style. It allows labelled art-directed colour ranges, and it states that weathering strength is set per
  use and environment. The four pilots, the kit and the shader use it.

The hashed source of a material is its recipe. Together with the bake script, which is pinned in `source.tools`,
it reproduces the maps byte for byte, so a rebake keeps the approval. The `.blend` file is a convenience copy:
Blender writes different bytes on every save, so it is not hashed.

**Approved:** TC-MAT-000001 brushed steel 0.1.0 (owner, 2026-12-08), output `22c062a0…bcbc5d7f`. The weathered
version is approved as is; its smudge repetition is noted.

## Pilots (TC-MAT-000002..000005, approved 2026-12-08)

Baked from the RESPONSE-001 table. The owner approved all four on 2026-12-08, after their GPU runs. All four pass their bake checks and the Godot
checks (97 per board). Their boards have run on the software renderer only. Output digests:

| Material | ID | Tile | Output digest |
|---|---|---|---|
| Limestone | TC-MAT-000002 | 1 × 1 m | `99d43b9fb8c6…` |
| Oak | TC-MAT-000003 | 1 × 1 m | `b04904bbb122…` |
| Woven canvas | TC-MAT-000004 | 0.25 × 0.25 m | `a1df4a490c0d…` |
| Dry soil | TC-MAT-000005 | 1 × 1 m | `bc23695cbd40…` |

**GPU run:** one Windows build covers all four boards. It uses export preset `Material pilots (Windows)`, with
feature tag `pilots`. `calibration/capture/scene` may list several scenes; `capture.gd` captures each in turn
into its own folder (4 presets × 5 cameras, 80 images) and packs everything into `AD-008-pilot-boards.zip`
beside the exe. Its Linux twin ran end to end here: all highlight checks passed, and it took 8 minutes on the
software renderer.

**First GPU run (RTX 5070 Ti, 2026-12-08)**, records in
`art/calibration/gpu-results/2026-12-08-boards-pilots-rtx5070ti/`:
- all four highlight checks pass (v/h 0.75–0.87, round);
- GPU time per frame, median p50: 1.1–1.3 ms; worst p99 9.4 ms (soil, one shot);
- limestone, oak and soil match the software renders within 0.2–0.3 levels on average, so their
  `board-render-gpu` test passes;
- canvas differed by 1.5 levels on average because of the moiré below. Its GPU test stays `pending`.

Found while reviewing the renders:
- **Oak** first read as rippled sand. The rings waved too much and carried the relief. Now the rings drift
  gently and fine fibre streaks carry most of the relief.
- **Canvas** at first drew a gingham grid, because the gaps between threads dominated. The weave now uses
  tightly packed over-crossings.
- **Canvas under grazing light** showed horizontal moiré bands far from the camera.
  - On the RTX 5070 Ti they were about a third as strong as on the software renderer (row banding 2.7 levels
    against 8.6), but still visible.
  - The cause is how Godot builds mips (2 × 2 averaging). With the weave aligned to the texel grid, the first
    mip keeps the weave at full strength and the next drops it to nothing.
  - The weave is now offset 1 px from the grid, so it fades mip by mip (normal strength 0.52, 0.08, 0.04, 0).
    The full-resolution weave is unchanged.
  - Same software render: banding fell from 8.6 to 1.7 levels. **Second GPU run (RTX 5070 Ti):** 0.54
    levels, and the bands are gone (`gpu-results/2026-12-08-boards-pilots-rtx5070ti-run2/`). The canvas's GPU
    test passes. The other three gave pixel-identical images in both runs.
- **Repetition:** each 1 m tile carries its own mineral, tone and compaction variation, which repeats every
  metre on large surfaces. Breaking that up belongs to per-mesh variation (decision B), not to the tile.

## Modular kit (AD-009, TC-GEO-000001..000005, proposed)

The pieces are built from `art/calibration/kit/recipe.json` and are all on the 0.5 m grid:
- `wall_2m` and `doorway_2m` (limestone; the doorway has an oak frame);
- `floor_2m` (limestone flagstones);
- `crate_0_6m` (oak) and `pipe_2m` (brushed steel), which are props, not modular.

```
python3 art/tools/forge_kit.py art/calibration/kit/recipe.json   # Blender: meshes, UVs, wear masks, glTF, records
godot --headless --path art/calibration -s tools/build_kit_board.gd -- --import-settings
godot --headless --path art/calibration --import
godot --headless --path art/calibration -s tools/build_kit_board.gd   # kit/board.tscn
xvfb-run -a godot --path art/calibration -s tools/validate_kit.gd      # kit/godot_report.json
python3 art/tools/record_board_tests.py                               # copies results into the records
```

`forge_kit_blender.py` (GPL, Blender) runs 61 geometry checks and writes them to `kit/geometry_report.json`:
- every value finite, and no degenerate faces;
- outward normals, checked by Blender's recalculation and by the signed volume;
- each piece the recipe's size, with its extents on the grid;
- UV1 physical (1 unit = 1 m), and UV2 unique with no overlap;
- the recipe's materials, checked both in Blender and read back from the exported glTF;
- collision that covers the piece, and a wear mask with all three terms;
- seams: walls and doorways chain with a full joint.

Rebuilds are byte-identical.

`validate_kit.gd` checks what Godot imports (61 checks):
- the hashes of the glTF and the mask;
- bounds and pivot per the recipe;
- the materials;
- UV2 and tangents on every surface;
- generated LODs;
- convex collision fitting the render mesh;
- mask mipmaps;
- the axis marker;
- the shader compiling with all its uniforms (a real renderer, not `--headless`);
- every board surface on the blend shader.

**Weathering (decision B):** the tile materials carry intrinsic ageing only. Each piece has a 512 px mask baked
on UV2:
- R: edge wear;
- G: cavity;
- B: ground grime.

The weathered-blend shader (TC-SHD-000001, proposed) uses the mask in two ways:
- It mixes each material's clean and weathered maps by the mask.
- It tints cavities and the ground band toward grime. The grime takes the dry soil material's mean albedo (in
  linear light) and roughness from its records, so it costs no texture reads.

The cost over `ORMMaterial3D` is four texture reads. Strength is set in the recipe:
- grime strength 0.35;
- cavity weight 0.5, ground weight 0.8.

Under neutral daylight the weathered vignette reads 1.3% darker than the clean one on the software renderer: it
is deliberately restrained. Grazing gives 1.4%. The `studio` preset lights the board's origin with three
spotlights, so its clean and weathered vignettes (at x = -7 and x = +1) are lit differently. Its images are
not a clean/weathered comparison. **The strength is for the owner to judge on the board.**

**The kit board** (`kit/board.tscn`) shows the same vignette twice: wear 0 on the left, wear 1 on the right. It
has these cameras:
- clean and weathered heroes from identical viewpoints;
- a macro on the wear;
- orthographic front, side and back;
- an exploded fit view with the asymmetric axis marker (+X 1.0 m, up 0.6 m, front 0.3 m);
- silhouettes at 4, 12 and 40 m;
- a wireframe view.

Found and fixed while building it:
- Overrides set on nodes inside an instanced glTF were lost when the board was saved. The board now holds the
  imported meshes in its own nodes.
- Blender's `materials.clear()` resets every face's material index. The doorway's oak frame came out as
  limestone until the indices were restored after the slot cleanup and the mask bake. The read-back check
  above now guards against this.

**GPU:** the regression run (RTX 5070 Ti) passes, and the board's weathering reads 1.2% darker, as it did on the
software renderer. The pieces' and the shader's `board-render-gpu` tests pass.

**Owner decision (2026-12-08):** the kit is approved. All five pieces and the shader are `approved`. The
pipe and shader were approved first. The others followed once limestone and oak were approved, because an
approved record may depend only on approved records. `approve.py` enforces this before it writes anything.
- Weathering strength depends on how a piece is used and where it is placed. The masks are fixed; strength is
  set per use. See [DECISIONS-2026-12-08](../../concept-art/proposals/DECISIONS-2026-12-08.md).

The IDs are a proposed reservation: [RESERVATION-002](../../concept-art/proposals/RESERVATION-002-kit-ids.md).
