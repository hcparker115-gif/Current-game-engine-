# Ashen Court • production art direction

Proposed for Elf’s review against REQUEST-002 on 3d-testing. Claude owns runtime implementation. Use grounded-fantasy 0.1.0 and AD-001 calibration. The figures below are authoring limits and performance targets pending AC-GPU-002 measurements.

## Visual targets

Nine original AI-generated reference panels commissioned for this response. Project-use licence: these references may be copied, adapted and redistributed for The Current and its games. Source is the original generated board, with no external stock assets. Treat them as finish and staging references. Keep the established Warden helmet, eight shield spokes and existing weapon lengths.

| Hero close | Hero at gameplay distance | Enemy |
|---|---|---|
| ![Warden](../direction/request-002/warden.jpg) | ![Courtyard](../direction/request-002/courtyard.jpg) | ![Ghoul](../direction/request-002/ghoul.jpg) |
| ![Hero sword](../direction/request-002/hero-sword.jpg) | ![Shield](../direction/request-002/shield.jpg) | ![Skeleton sword](../direction/request-002/skeleton-sword.jpg) |
| ![Maul](../direction/request-002/maul.jpg) | ![Courtyard plants](../direction/request-002/courtyard-plants.jpg) | ![Woodland](../direction/request-002/woodland.jpg) |

First fix the shapes seen in motion. Give the ghoul a forward-reaching shoulder line and keep the brute’s raised maul clear of its head. Next bind wear, weave and anatomy detail to UVs so they follow a turning forearm. Third, ground the courtyard with sparse plants at joints and wall bases. Keep the central combat floor dry and readable.

## Proposed working budgets

Triangles are visible LOD0 ceilings per asset. Maps are maximum square resolution per atlas. Slots count drawn material surfaces per asset. Include attached equipment separately in scene totals.

| Asset | High • RTX 5070 Ti | Medium • RTX 3060 12 GB reference |
|---|---|---|
| Hero | 20k triangles / 2048 / 4 slots | 14k / 1024 / 3 |
| Enemy | 15k / 2048 / 3 | 8k / 1024 / 2 |
| Handheld item | 3k / 1024 / 2 | 1.5k / 512 / 1 |
| Modular piece | 5k / 2048 shared / 2 | 2.5k / 1024 shared / 2 |
| Foliage instances / 100 m², courtyard / woodland | 320 / 800 | 120 / 320 |
| Total GPU p99 target, native 1080p / 1440p | 12 / 16.7 ms | 16.7 / 22.2 ms |

Compare 32 enemies on High and 16 on Medium. Scale foliage over visible cells and report the visible count alongside the benchmark’s synthetic stress count. Start with LOD1 at half and LOD2 at one fifth of LOD0. Inspect transitions at 12 and 30 m. Forge bodies supply dimensions, collision and animation contracts. Author the hero and prominent enemy heads as sculpted masters, retopologize and bake to UV meshes. Keep source recipes and runtime exports in this repo, pin masters in approved storage after D6. Claude can start UVs and LODs on existing forge meshes now.

Use two short bone chains for the split cape, one per tabard flap, and a fixed hood crown with a single moving hem bone. Weight zero at clasps and shoulders. Preview a stop, turn, shield raise and roll from behind. Reject shoulder separation, knee penetration and fabric covering the weapon telegraph.

## Proposed material records

Albedo endpoints are sRGB swatches under neutral daylight. Ranges below specify roughness R, metallic M and peak relief H in mm. Tile width is metres. For skin and eyes tile only the microdetail over unique anatomy UVs.

| Surface | Tile | Albedo endpoints | R / M / H | Grain and wear | Reject |
|---|---:|---|---|---|---|
| Tanned leather | .20 | #473126–#946c49 | .42–.72 / 0 / .4 | Fine broken pores, polished grip high points | Plastic shine |
| Rawhide | .30 | #887254–#c6aa7f | .62–.86 / 0 / .8 | Long fibres, stressed pale folds | Uniform suede |
| Living skin | .10 | #674437–#d9ad91 | .38–.68 / 0 / .2 | Pores vary over nose and cheek | Wax or red halos |
| Undead skin | .12 | #504b40–#938679 | .64–.9 / 0 / .45 | Dry creases at joints, recessed dirt | Emissive lesions |
| Bone | .18 | #897b65–#d4c6a9 | .52–.82 / 0 / .35 | Longitudinal pores, polished joint ends | Chalk-white plastic |
| Eye | .022 | #392d23–#c8b9a0 | cornea .05–.12, sclera .35–.5 / 0 / .02 | Iris radial, cornea smooth and clean | Painted white sphere |
| Rust | .25 | #59382b–#a56a42 | .76–.96 / 0 / .7 | Pitted clusters in joints, abraded contact face | Orange tint over an entire blade |
| Iron | .40 | #858789–#b5b4b1 | .30–.63 / 1 / .16 | Directional finish, bright contact edges | Chrome or metallic dirt |

## Equipment sheets

Use the named image above as each item’s sheet. Confirm grip contact, mass distribution and outline from both sides at runtime.

| Forge export | Form and material call |
|---|---|
| hero_sword | Shallow central fuller ends before the point. Model edge bevels for a moving highlight. Oxblood wrap terminates under the guard and pommel. |
| hero_shield | Convex oak face, formed iron rim, eight spokes. Sink rivets through the rim. Show hand clearance behind the boss and a darkened leather grip. |
| skeleton_sword | Preserve a functional blade silhouette. Localize edge loss and grime to the last third and guard. Keep a continuous bevel on surviving edges. |
| brute_maul | Broken carved marker, chipped corners, load-bearing band around the stone. Worn grip and peened rivets carry its construction at gameplay distance. |

## Planting schedule

Each count is a ceiling per visible 10 × 10 m cell on High / Medium. Grass counts tuft instances. Each range gives mature height in metres except where marked spread. Colour is sRGB in neutral daylight. Transmission is a proposed shader weight from zero to one. Courtyard specimens use the courtyard-plants panel, woodland specimens the woodland panel.

| Plant or litter | Size, season, colour | Representation and placement | Transmission / wind | H / M |
|---|---|---|---|---|
| Grass tuft | .07–.28, straw autumn #7c7549–#b9a56b | Crossed blade clusters at open joints | .24 / gentle | 150 / 55 |
| Dock rosette | .05–.18, dusty olive #55613d–#909059 | Low leaf cards at wall foot | .18 / gentle tips | 36 / 12 |
| Moss | .04–.35 spread, olive #52603a–#858451 | Opaque mesh patch along shaded mortar | 0 / still | 32 / 12 |
| Ivy | .4–2 span, autumn #405139–#81794c | Strip on 2 m wall grid, individual leaf clusters | .20 / tips | 14 / 6 |
| Fallen oak leaves | .08–.40 spread, ochre #74513a–#aa7950 | Low clump at lee corners | .08 / still | 80 / 32 |
| Bare shrub | .35–.9, dormant #59493d–#887458 | Mesh branches at dry wall ends | 0 / gentle | 7 / 2 |
| Dead oak | 4–8, grey bark #544e45–#867b68 | Branch mesh beyond walls | 0 / twigs | 1 / 1 |
| Sedge | .12–.50, olive straw #677247–#ab9c67 | Tufts in woodland clearings | .20 / gusts | 590 / 235 |
| Bracken | .35–1.1, russet #71563a–#b28c54 | Frond cards on curved midribs at woodland edge | .25 / gusts | 180 / 72 |
| Hawthorn | .8–2.5, sparse autumn #574e39–#827a51 | Mesh stems, leaf clumps on margins | .16 / tips | 25 / 10 |
| Old oak | 8–16, amber #6a603b–#aa8951 | Mesh trunk, crown clusters on open slope | .18 / crown | 3 / 2 |
| Silver birch | 6–13, gold #8d793d–#c1a459 | Pale trunks, small cards in gaps | .25 / crown | 2 / 1 |

Use opaque geometry for trunks and stone. Use alpha scissor on leaf clusters, start at 0.45 cutoff, preserve mip coverage, batch by species with MultiMesh. Generate two reduced tree meshes and a crossed crown impostor. Check dithered transitions at camera speed against sky.

## Shader records for implementation

| Record | Controls and starting values | Low fallback | Reference and acceptance |
|---|---|---|---|
| Foliage | Vertex colour root-to-tip weight, phase per instance, 0.5 Hz base wind, 2–5 cm tip excursion, species transmission above, scissor .45 | Static distant clusters, still roots | Courtyard plants and woodland. Backlight leaves, pan across sky, check overdraw and anchored roots. |
| Layered character | UV base, ORM, tangent normal, RG masks for wear and dirt. Start wear .20, dust .10, pool in seams | Bake masks and use StandardMaterial3D | Warden and ghoul. Turn wrist under fixed light and inspect sliding. |
| Cloth | Wool roughness .85, sheen weight .12, fibre normal strength .25 | Baked weave, roughness .85 | Warden shoulder. Inspect folded wool at grazing light. |
| Skin | Unique UV tone and roughness, optional stock subsurface weight .08 living / .02 undead | Subsurface off | Ghoul face in skylight. Retain socket contrast. Use neutral head calibration before approving living skin. |
| Decals | Scuff opacity .18, soot .25, damp roughness .35 on a bounded patch. Blood variant opt-in only | Baked scuffs and soot | Courtyard. Check foot contact and depth ordering under moving camera. |
| Atmosphere | Stock volumetric fog density trial .004, anisotropy .25, single sun | Volumetrics off | Courtyard. A/B gate legibility from opposite wall at identical exposure. |

## Environment delivery

Build broken left/right wall ends and low rubble from the approved 2 m wall profile. Add a 2 m stair module with matched landing, column and arch sharing spring height, and a continuous cap with corner piece. Fit paired iron doors to proposed TC-GEO-000006. Sweep both leaves and verify the open 2.4 m passage with the brute and its maul. Place a waist-high stone well with a closed collision rim outside the spawn routes, pinned canvas banners at the gates, and an unlit brazier with a separate optional motivated flame.

Blend approved dry soil outside the walls with gravel near paths and sparse grass away from traffic. Paint transition weights at wall foundations, keep the falloff irregular and verify the horizon from all four gates. Deliver one courtyard cell before expanding to woodland. Render neutral calibration and matching gameplay views, check silhouettes at 4/12/40 m, include version and digest. Final tier limits require measured GPU evidence from REQUEST-003 and owner review.
