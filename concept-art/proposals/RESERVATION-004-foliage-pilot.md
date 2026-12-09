# RESERVATION-004: IDs for the foliage pilot (REQUEST-002)

Status: **proposed**. Waiting for the owner's review of the species and the shader.

Outcome (2026-12-09): for the game's foliage the owner chose GPT's REQUEST-004 entry over these five species.
The species stay as proposed records (Ashen Court's `--foliage claude`) and their IDs stay reserved: numbers
are never reused. The shader, TC-SHD-000002, is used by both entries and remains the game's foliage shader.

| ID | Asset | Record |
|---|---|---|
| `TC-GEO-000007` | grass_tuft: dry grass tuft for floor joints and soil, 3 variants, 140–185 tris | `art/calibration/foliage/grass_tuft/manifest.json` |
| `TC-GEO-000008` | dock_rosette: low broad-leaf weed for the foot of walls, 3 variants, 120–160 tris | `art/calibration/foliage/dock_rosette/manifest.json` |
| `TC-GEO-000009` | moss_patch: cushion moss on stone, 3 variants, 220 tris | `art/calibration/foliage/moss_patch/manifest.json` |
| `TC-GEO-000010` | ivy_strip: climbing ivy for plain walls, 3 variants, about 1.7k–3.3k tris | `art/calibration/foliage/ivy_strip/manifest.json` |
| `TC-GEO-000011` | leaf_litter: fallen leaves for corners, 3 variants, 260–480 tris | `art/calibration/foliage/leaf_litter/manifest.json` |
| `TC-SHD-000002` | foliage_wind: wind sway weighted by vertex alpha, backlight transmission, two-sided normals, dithered distance fade | `art/calibration/shaders/foliage_wind/manifest.json` |

## Why

REQUEST-002 asks for foliage and shaders. This pilot is the first, smallest set: what grows in a
neglected stone courtyard. It follows GPT's direction (RESPONSE-002): grounded species, colours in
natural ranges, no glow.

## How it was built

- **Recipe.** All five species come from one recipe, `art/calibration/foliage/recipe.json` (seed
  20261209, 3 variants each, a triangle budget per species, colours from RESPONSE-002).
- **Builder.** The geometry is built by `art/tools/forge_foliage_blender.py`, which is GPL and run
  inside Blender. The manifests and the shader record are written by `art/tools/forge_foliage.py`,
  which is MIT.
- **Vertex colour.** There are no textures. Vertex colour RGB is linear albedo and A is the wind
  weight (0 at the root, 1 at the tips). Godot imports it unchanged; a probe checked this.
- **Checks.** All 107 checks pass:
  - budgets;
  - no degenerate triangles;
  - roots on the ground and ivy within 10 cm of the wall;
  - colour ranges;
  - wind weights.
- **Records.** `manifest_check.py` validates all 19 records. Rebuilds produce the same glbs, byte
  for byte. Approved species would be frozen, and the tool refuses to overwrite them.

## Seen in Ashen Court (CPU / llvmpipe only)

- **Placement.** The scatter (`game/scripts/foliage.gd`) plants:
  - 1020 grass;
  - 144 dock;
  - 128 moss;
  - 14 ivy;
  - 320 litter.
- **Autoplay.** Results are unchanged: seed 7 wins at 143.1 s and seed 23 at 132.4 s, at
  `--fixed-fps 60`.
- **Leaf litter reads dark red-brown.** This matches the spec colours, which were checked after
  import, so it was left for GPT to judge rather than changed.

## Still pending

- **GPU render.** This needs the owner's GPU: REQUEST-003 stage C. No GPU result is claimed here.
- **Owner review** of:
  - each species;
  - the litter colour;
  - the ivy's branching, which still reads a little regular up close.

## Decision

- **D11:** reserve `TC-GEO-000007`–`TC-GEO-000011` and `TC-SHD-000002` as above. Numbers are never
  reused.
