# Asset allocation catalog — PROPOSED v0.2
No artwork is approved by this document. IDs are reserved namespaces, not existing assets.

| Prefix | Category | Initial coverage |
|---|---|---|
| TC-MAT | material | metals, stone, wood, textile, terrain, glass, organic, exotic, construction |
| TC-GEO | mesh | primitives, modular walls, floors, roofs, doors, stairs, props, foliage, terrain chunks |
| TC-CHR | character | humanoid bases, creature bases, heads, hair, garments, equipment |
| TC-RIG | rig | humanoid, quadruped, flying, mechanical |
| TC-ANI | animation | locomotion, idle, interaction, combat, facial, additive |
| TC-VFX | effect | particles, decals, trails, weather, magic, impacts |
| TC-UI | interface | icons, controls, typography, HUD, editor panels |
| TC-LGT | lighting | calibration, indoor, outdoor, night, cinematic |
| TC-SHD | shader | surface, skin, foliage, water, glass, stylized, emissive |
| TC-ENV | environment | biome kits, modular buildings, landmarks, sky, terrain |
| TC-SPR | sprite | tiles, directional sprites, atlases, 2D effects |
| TC-TEC | technical | collision, navigation, LOD, debug overlays, reference meshes |

## Allocation policy
Shared neutral masters: geometry primitives, physical materials, generic rigs, motion clips, modular components. Profile variants: palette, shader, silhouette and texture treatments. Project-specific: named characters, faction marks, narrative landmarks. Scene-local: unique set dressing only. Never share a style-specific identity by default. IDs TC-<prefix>-<six digit sequence> allocated by registry maintainer; reserve IDs in a reviewed change, never derive from mutable names. Immutable versions and content hashes; project lockfile pins exact versions and transitive dependencies. Search approved compatible assets first; reject license, scale, rig, platform or style conflicts before scoring. Rank reuse, then parameterized adaptation, then composition, then new creation. Record reason for rejection and new asset cost. Do not auto-promote variants.

## Production priorities
P0 calibration and neutral material pilot (steel, painted steel, stone, wood, cloth); P1 modular architecture, primitives, UI tokens, collision and humanoid reference rig; P2 terrain, vegetation, animation, VFX and shader variants; P3 project-specific hero assets. Each pilot must pass review before bulk expansion. For each material specify physical tile dimensions, map roles, color space, height range, normal convention, surface response, seam tests and runtime tier. For geometry specify meters, pivot, axes, UV density, LOD, collision, rig compatibility. For UI specify vector master, semantic token, accessibility and state variants. For sprites specify pivot, frame timing, atlas padding and direction order.

## Storage
Git: manifests, recipes, schemas, small approved previews and lockfiles. Large binaries: owner-approved LFS or content-addressed store, with license and SHA-256; do not assume either is configured. Runtime imports stay in project res:// paths, not this planning folder. Project lockfile records source URI, exact digest, variant and import settings. Never use absolute workstation paths in portable manifests. No credentials in Git.
