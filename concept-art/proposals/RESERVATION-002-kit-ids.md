# RESERVATION-002: IDs for the AD-009 pilot kit and the weathering shader

Status: **approved** (owner, 2026-12-08). The owner approved the kit and its records under these IDs
(see [DECISIONS-2026-12-08](DECISIONS-2026-12-08.md)). D8 (RESPONSE-001) had reserved only
`TC-TEC-000001` and `TC-MAT-000001..000005`.

| ID | Asset | Record |
|---|---|---|
| `TC-GEO-000001` | wall_2m: limestone wall, 2 × 3 × 0.25 m | `art/calibration/kit/wall_2m/manifest.json` |
| `TC-GEO-000002` | doorway_2m: wall with a 1.0 × 2.1 m opening and oak frame | `art/calibration/kit/doorway_2m/manifest.json` |
| `TC-GEO-000003` | floor_2m: limestone flagstones, 2 × 2 m, 0.1 m thick | `art/calibration/kit/floor_2m/manifest.json` |
| `TC-GEO-000004` | crate_0_6m: oak crate, 0.6 m (prop, not modular) | `art/calibration/kit/crate_0_6m/manifest.json` |
| `TC-GEO-000005` | pipe_2m: brushed-steel pipe with flanges (prop, not modular) | `art/calibration/kit/pipe_2m/manifest.json` |
| `TC-SHD-000001` | weathered_blend: decision B mask-blend shader | `art/calibration/shaders/weathered_blend/manifest.json` |

## Prefixes

- `GEO`: geometry (meshes, with their collision and per-mesh wear masks). Schema category `mesh`.
- `SHD`: shaders. Schema category `shader`.

Both follow the `TC-<prefix>-<6 digits>` form of AD-001. Numbers are never reused, including
for retired assets.

## Decision

- **D9:** `TC-GEO-000001..000005` and `TC-SHD-000001` are reserved as above.
