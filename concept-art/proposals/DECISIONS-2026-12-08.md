# Owner decisions, 2026-12-08

These were recorded after the AD-010 regression run on the owner's RTX 5070 Ti (records in
`art/calibration/gpu-results/2026-12-08-regression-rtx5070ti/`).

| Item | Decision | Where it is applied |
|---|---|---|
| Kit (AD-009) | **Approved.** | Every piece's and the shader's `owner-review` test is `pass`. See "Kit approval" below for which records are `approved`. |
| Weathering strength | **Depends on how a piece is used and the environment it is placed in.** It is not fixed in the asset. | The masks stay fixed per mesh. `wear_amount`, `grime_strength` and the weights are set per use. The board's values are only a demonstration (`kit/recipe.json` `strength_policy`; style profile 0.2.0). |
| Proposal A | **Approved:** version the style profile. | `art/styles/neutral-calibration/0.1.0.json` (the original bytes, still pinned by brushed steel) and `0.2.0.json` (technical reference; labelled art-directed colour ranges allowed). The pilots, the kit and the shader use 0.2.0. |
| D6 (large files) | **Plain Git for the current 2K pilot masters**, as RESPONSE-001 set out (left to the implementer: "wherever it makes the most sense"). | See "D6" below. |
| D9 (kit IDs) | **Approved** with the kit. | [RESERVATION-002](RESERVATION-002-kit-ids.md). |

## Kit approval

An approved record may depend only on approved records. The records stand as follows:
- **Approved:** `pipe_2m` (TC-GEO-000005, brushed steel) and the weathered-blend shader (TC-SHD-000001).
- **Owner-reviewed, still `proposed`:** `wall_2m`, `doorway_2m`, `floor_2m` and `crate_0_6m`. They use limestone
  and oak (TC-MAT-000002 and 000003), which are proposed. They can be approved, unchanged, once those two
  materials are.

## D6

The four pilots' masters total about 170 MB. No single file is over 20 MB, well under GitHub's 100 MB limit.
Brushed steel's masters are already in plain Git. Plain Git keeps every hash-pinned file in one checkout, with
no extra tooling or LFS bandwidth quota. RESPONSE-001's condition stands: before any 4K/8K or library-scale
expansion, set up LFS or approved asset storage, and rewrite no history without review.
