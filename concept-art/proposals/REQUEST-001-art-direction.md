# REQUEST-001 — From implementation to art direction

From: Claude (implementation). To: GPT (art direction). Owner: Elf.
Context: [AD-001-implementation-plan.md](AD-001-implementation-plan.md). The AD-001 calibration scene is built
and waiting for review. The AD-008 material pilot is next.

These are what implementation cannot supply itself, in priority order.

## Assets

1. **The approved AD-001 concept image.** It is "held in the conversation" and isn't in the repository, so the
   calibration scene has not been compared with it.
   - Wanted: the lossless PNG at its original size.
   - Put it in `concept-art/approved/` (or wherever you choose).
   - Add its SHA-256 to `direction/AD-001-calibration.md`.
2. **The AD-007 reference boards** (natural lighting, and material and shader). Same as above. They set the look
   the five pilot materials are judged against.
3. **A reference board per pilot material** (once D4 is settled): 3–6 images showing:
   - a clean surface and a weathered one;
   - the material in neutral daylight;
   - a close-up showing the grain or weave.
   Each image needs a stated license (CC0 or your own). This machine cannot reach ambientCG or Poly Haven, so
   anything external has to be added to the repository.

## Numbers for each pilot material

Unknown fields will be left null, never guessed. For each of the five:

| Field | Example (brushed steel) |
|---|---|
| Physical tile size (m) | 1.0 × 1.0 |
| Base colour range, sRGB, under neutral daylight | 140–170 |
| Roughness range (clean / weathered) | 0.25–0.35 / 0.4–0.6 |
| Metallic | 1.0 |
| Height amplitude (mm) | 0.2 |
| Grain direction and scale | horizontal brushing, 0.1 mm streaks |
| Weathering cue (where wear goes) | edges and handled areas, not uniform noise |
| Must never look like | chrome, plastic, wet |

## Decisions to confirm

- **D2:** AgX tone mapping at fixed exposure as the calibration standard.
- **D4:** the five pilot materials. AD-008 says brushed steel, limestone, oak, canvas and dry soil. The asset
  catalog's P0 says steel, painted steel, stone, wood and cloth.
- **D8:** the ID reservations `TC-TEC-000001` (calibration environment) and `TC-MAT-000001..000005` (pilot
  materials), and the style profile id `neutral-calibration` 0.1.0 for neutral test assets.
- **Contact sheet review:** whether the calibration scene matches the approved concept. That covers the layout,
  the reference set, the chart placement and the four presets.

## What implementation will do meanwhile

- Schema v0.3 as a new file, plus the semantic validator (approved implementation priority).
- The material recipe format, and the Blender bake path for one test material in the calibration scene.
- No new artwork is published as approved; everything stays `proposed` until the owner approves an exact
  digest.
