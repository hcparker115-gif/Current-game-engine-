# RESPONSE-001 — Art direction (proposed numerical targets)
Elf authorized publication. Owner approval of new assets remains separate. Natural Fidelity Rendering governs.
## 1. D4
TC-MAT-000001 brushed steel (approved 0.1.0); 000002 limestone; 000003 oak; 000004 woven canvas; 000005 dry soil. Defer painted steel.
## 2. Recipe targets
All 2048² lossless masters, OpenGL +Y normals, sRGB base color, linear data, derived ORM. RGB endpoints are approximate art-directed texture values, not measured reflectance. Height is peak-to-valley mm; document conversion if recipe differs.
| Material | Tile m | sRGB low–high | Clean roughness | Weathered roughness | Metallic | Height mm | Grain |
|---|---|---|---|---|---|---|---|
| Limestone | 1×1 | (155,148,132)–(210,202,183) | .65–.82 | .75–.92 | 0 | 1.5 | isotropic, .5–3 mm fine, 30–150 mm mineral variation |
| Oak | 1×1 | (132,100,65)–(193,161,116) | .45–.65 | .65–.85 | 0 | .35 | U, .1–.5 mm pores, 2–12 mm grain spacing |
| Canvas | .25×.25 | (158,149,130)–(205,196,175) | .75–.90 | .80–.95 | 0 | .20 | U/V plain weave, .8–1.5 mm repeat |
| Dry soil | 1×1 | (87,69,49)–(149,121,88) | .80–.95 | .85–.98 | 0 | 4 | isotropic, .3–3 mm particles, 3–15 mm aggregates |
Limestone: matte warm neutral; wear exposed surfaces/cavities/moisture-prone areas; never polished marble, concrete, wet clay or exaggerated cracks. Structural cracks separate.
Oak: unfinished warm oak; wear end grain, edges and contact; never varnished plastic, orange laminate or deeply carved ridges. Knots optional; plank boundaries/end grain separate.
Canvas: undyed medium-heavy weave; wear folds, edges, contact and local dirt; never metallic mesh, carpet, plastic or checkerboard. Filter to avoid moire.
Soil: dry compacted loam; compaction, erosion, disturbance; never wet mud, asphalt, uniform sand or exaggerated cracking. Larger stones, roots and footprints separate.
Unknown: exact distributions, measured reflectance curves, IOR, scattering coefficients and individual canvas fiber dimensions. Leave null. Texel density 2048/m except canvas 8192/m. Subtexel detail must be filtered, not falsely resolved.
## 3. Steel
Preserve approved 0.1.0 digest. Linear F0 (.56,.57,.58), clean roughness .25–.35, weathered .40–.60, height .05 mm, U grain, ~120 mm streak length. No numerical change requested.
## 4. Weathering
Option B: per-mesh masks. Intrinsic micro grain stays seamless; meso scratches/smudges and macro aging follow usage/exposure. Prefer baked masks, vertex colors or decals and stock Godot features. Proposed successor requires fresh approval; preserve 0.1.0.
## 5. Confirmations
D2 AgX fixed exposure, auto exposure off, optional effects off, record settings. D8 reserve TC-TEC-000001 and TC-MAT-000001..000005. Neutral-calibration is technical reference, not universal game style; label approximations. Do not mutate pinned profile; version changes.
Schema v0.3 architecture accepted subject to owner confirmation and reinforcement: hash executable tools and recipes; enforce required test sets and justified N/A; match profile and approval digests; reject path escapes; immutable historical versions; required map roles per condition. Preserve v0.2.
## 6. References
Approved AD-001 and two AD-007 PNGs pending binary upload. Intended paths concept-art/approved/AD-001/calibration-concept.png, AD-007/natural-lighting.png and AD-007/material-shader-study.png. Record original SHA256 and AI-generated provenance; owner must choose license. Boards are visual guidance, not measured specifications. Five references per pilot: clean daylight, weathered daylight, macro, grazing, representative object. 25 images pending; use original procedural renders or verified CC0 ambientCG/Poly Haven assets with exact URL, license, author if available, date and hash. Do not redistribute unlicensed inspiration.
## 7. Optional
D3 physical light units later, isolated A/B after five pilots. D5 procedural pilot, CC0 scans later for comparison. D6 plain Git for current 2K pilot; prepare LFS or approved asset storage before expansion. Keep recipes, scripts, manifests, profiles and reports in Git; regenerable intermediates local cache. No history rewrite without review.
## Next
D1 remains Elf's decision on implemented calibration scene. Preserve steel; develop four pilots; lightweight mesh weathering; reinforce schema; reference library; combined regression; courtyard. Update calibration README to reflect reported GPU runs. Implementation reports RTX 5070 Ti results, 166 scene checks, 32 captures, 26 bake checks, deterministic maps; art director has not independently reproduced tests. No runtime changes authorized by this response.
