# Owner decisions, 2026-12-08

These were recorded after the AD-010 regression run on the owner's RTX 5070 Ti (records in
`art/calibration/gpu-results/2026-12-08-regression-rtx5070ti/`).

| Item | Decision | Where it is applied |
|---|---|---|
| Kit (AD-009) | **Approved.** | All five pieces and the shader are `approved` (see below). |
| Pilot materials | **Approved.** | TC-MAT-000002..000005 (see below). |
| Weathering strength | **Depends on how a piece is used and the environment it is placed in.** It is not fixed in the asset. | The masks stay fixed per mesh. `wear_amount`, `grime_strength` and the weights are set per use. The board's values are only a demonstration (`kit/recipe.json` `strength_policy`; style profile 0.2.0). |
| Proposal A | **Approved:** version the style profile. | `art/styles/neutral-calibration/0.1.0.json` (the original bytes, still pinned by brushed steel) and `0.2.0.json` (technical reference; labelled art-directed colour ranges allowed). The pilots, the kit and the shader use 0.2.0. |
| D6 (large files) | **Plain Git for the current 2K pilot masters**, as RESPONSE-001 set out (left to the implementer: "wherever it makes the most sense"). | See "D6" below. |
| D9 (kit IDs) | **Approved** with the kit. | [RESERVATION-002](RESERVATION-002-kit-ids.md). |

## Kit approval

An approved record may depend only on approved records:
- The pipe (brushed steel) and the shader were approved first.
- The wall, doorway, floor and crate were approved once their materials were (below).

All five pieces and the shader are now `approved`.

## Pilot materials

**Approved** by the owner after the four pilots passed on the RTX 5070 Ti (AD-008 runs 1 and 2, and the AD-010
regression run). They use style profile `neutral-calibration` 0.2.0:

| Material | ID | Output digest |
|---|---|---|
| Limestone | TC-MAT-000002 | `99d43b9fb8c6…` |
| Oak | TC-MAT-000003 | `b04904bbb122…` |
| Woven canvas | TC-MAT-000004 | `a1df4a490c0d…` |
| Dry soil | TC-MAT-000005 | `bc23695cbd40…` |

A kit rebuild reproduces the approved pieces byte for byte.

## Calibration environment (AD-001)

**TC-TEC-000001 approved.** The owner reviewed four RTX 5070 Ti captures from the AD-010 regression run against
the approved AD-001 concept: neutral_daylight Hero, Overview and References, and studio Hero. The simplified
laboratory layout is accepted. The concept's decorative walls, branding and reflective floor are presentation,
not calibration requirements.

All 12 records are now approved: the calibration environment, five materials, five kit pieces and the shader.

## D6

The four pilots' masters total about 170 MB. No single file is over 20 MB, well under GitHub's 100 MB limit.
Brushed steel's masters are already in plain Git. Plain Git keeps every hash-pinned file in one checkout, with
no extra tooling or LFS bandwidth quota. RESPONSE-001's condition stands: before any 4K/8K or library-scale
expansion, set up LFS or approved asset storage, and rewrite no history without review.
