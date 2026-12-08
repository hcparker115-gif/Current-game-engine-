# AD-008–015 production program — proposed v0.1
Planning only. AD-007 approved doctrine governs. New artwork requires owner approval.
## Pass I — foundation
| ID | Deliverables | Acceptance |
|---|---|---|
| AD-008 | Five pilot PBR materials: steel, stone, wood, cloth, soil; then nine families. Lossless masters, physical tile size, linear data maps, sRGB color, OpenGL normals, optional ORM packing, mipmaps, platform compression. | Seam test, neutral and game lighting, measured memory, provenance, no baked directional shadows. |
| AD-009 | Modular kit, meter-scale geometry, consistent pivots, UVs, collision, LODs, glTF export and instancing. | No unintended nonmanifold geometry, inverted normals or degenerate faces; silhouette and collision tests; measured draw calls. |
| AD-010 | Shared humanoid and creature rig contracts, identity sheets, skin/hair/eye/clothing materials, distance variants. | Reference proportions, joint placement, attachment points, deformation and clipping; restrained highlights; no forced realism. |
| AD-011 | Terrain tiles, biome palettes, foliage, water, weather and lighting presets, streaming boundaries. | Seam and transition tests, stable shadows, restrained fog, foliage overdraw and streaming frame-time tests. |
| AD-012 | Reusable animation clips, skeleton mapping, root-motion policy, locomotion blend, contact and animation LOD. | Foot sliding, joint limits, loop continuity, retargeting, transitions and gameplay timing. |
| AD-013 | Impact, fire, smoke, magic, hardlight, weather and UI feedback templates; pooling and bounded emission. | Readability, overdraw, particle counts, accessibility reduced-flash variants, lifetime and cleanup. |
| AD-014 | Deterministic procedural recipes, searchable manifests, content-addressed cache, GPU queue and CPU fallback. | Reproducibility where supported, dependency invalidation, cancellation, memory bounds, provenance and duplicate prevention. |
| AD-015 | Validation schema, test fixtures, fixed-camera captures, regression reports and review packets. | Fail closed on missing approval or critical data; distinguish automated checks from human artistic review; record hardware and versions. |
## Pass II — reinforcement review
1. Resolve shared conventions: meters, explicit axis conversion at export, texture color spaces, normal orientation, stable IDs and versioned profiles. Never infer missing metadata.
2. One stock PBR core; specialized shader variants only when stock materials fail a documented requirement. Share lighting profiles across environment and character tests. Do not stack GI indiscriminately.
3. Geometry LOD and animation LOD are independent but coordinated by screen coverage; preserve silhouette and contact. Validate transitions with VFX active.
4. Terrain, foliage and VFX share transparency/overdraw budget; avoid blanket volumetrics and wet surfaces. Test combined worst-case scene rather than isolated assets alone.
5. Separate masters, derived runtime assets and review previews. Cache key includes source, recipe, tool version, settings and dependencies; no duplicate masters across projects.
6. Agent task packet includes only relevant manifest IDs, profile version, changed fields, acceptance criteria and budget. Deterministic scripts perform routine work. Two repair attempts then escalate.
7. GPU scheduler begins with single job and proposed 20% reserve; measure actual memory before concurrency. Record backend and fallback; no assumed CUDA.
8. Validate at fixed resolution and named hardware: CPU/GPU p50/p95/p99, VRAM, loading, shader stutter, draw calls, overdraw, defects and tokens per accepted asset. No universal timing claims.
9. Human approval binds exact asset version/hash; automated checks cannot approve artistic identity. Preserve licenses and provenance; no silent overwrites.
10. Pilot sequence: AD-001 + five materials + modular prop + rigged character + small outdoor scene + locomotion + one effect + cached rebuild + regression report. Expand only after review.
## Open decisions
Actual GPU, target platforms, runtime asset paths, large-file storage, license policy, performance baselines, rig naming and accessibility thresholds require implementation discovery or owner review. No code, textures or benchmark results delivered by this document.
