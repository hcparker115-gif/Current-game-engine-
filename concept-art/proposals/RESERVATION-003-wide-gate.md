# RESERVATION-003: ID for the wide gate (AD-009 kit extension)

Status: **proposed**. Waiting for the owner's review of the piece.

| ID | Asset | Record |
|---|---|---|
| `TC-GEO-000006` | gate_4m: a limestone wall with a 2.4 × 2.6 m opening and an oak frame (0.12 m), 4 × 3 × 0.27 m | `art/calibration/kit_gate/gate_4m/manifest.json` |

## Why

The approved doorway_2m (TC-GEO-000002) has a clear opening of only 0.84 m. Ashen Court's grave brute is 0.6 m in
radius and 2.3 m tall, so it could not use the gates; it rose out of the courtyard floor instead. The owner chose
a wider gate (2026-12-09).

## How it was built

- **Recipe.** It has its own recipe, `art/calibration/kit_gate/recipe.json`, so the approved kit recipe (whose
  digest the five approved pieces pin) is untouched. The recipe copies the approved kit's grid, UV, weathering-mask
  and material settings.
- **Builder.** `art/tools/forge_kit_blender.py` gained an `"opening"` builder. It is the same code that builds the
  doorway. The kit's seam checks now run only for a recipe that contains the kit.
- **Seam check.** An extension recipe names `seam_reference`, and its openings are checked against the approved
  wall_2m. That wall is built in memory and deleted before the bakes, so nothing of it is written. The gate's
  edges match the wall's at both ends, so it replaces two chained wall segments.
- **Checks.** All 13 checks pass (geometry, UVs, wear mask, materials, collision, seam).
- **Approved kit.** A rebuild of the approved kit after the change reproduces all five pieces, byte for byte
  against their approval digests.

## Still pending

- Godot import validation and a board render on the owner's GPU.
- Owner review: identity, modular fit, and the silhouette at three distances (AD-009).
- In Ashen Court the gate is used only with the "proposed" looks. With the stand-ins the game keeps the approved
  layout.

## Decision

- **D10:** reserve `TC-GEO-000006` for gate_4m as above. Numbers are never reused.
