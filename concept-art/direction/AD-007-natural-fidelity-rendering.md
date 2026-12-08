# AD-007 Natural Fidelity Rendering — proposed v0.1
Owner approved prior art department planning report on 2026-12-07. This does not approve new AD-007 artwork or implementation. Concept boards are illustrative; any printed approval labels or performance numbers are non-authoritative.
## Doctrine
Enhance reality rather than exaggerate. Preserve approved style, material identity, scale, silhouettes and readable gameplay. Default to matte dry ground, restrained bloom, neutral grading, no lens dirt, chromatic aberration or gameplay depth of field. Use motivated light sources and plausible roughness; no universal wet look.
## Shader allocation
Prefer Godot StandardMaterial3D or ORMMaterial3D for opaque PBR; reuse resources and packed AO/roughness/metallic data where compatible. Use small specialized variants for terrain, skin, hair, foliage, glass, water, emission, stylized surfaces, decals, atmosphere and unlit UI/sprites. Avoid monolithic uber-shaders, unbounded loops, unnecessary texture fetches, transparent overdraw and redundant screen passes. Enable expensive features only on relevant assets. Keep variant count bounded; profile compile stutter and warm representative variants where supported.
## Lighting
Use directional sun/moon, sky fill, reflection probes and baked LightmapGI for static scenes. Select VoxelGI or SDFGI only when scene dynamics justify measured cost and renderer supports it. Avoid stacking GI techniques indiscriminately. Limit shadowed local lights by visibility and importance. Use distance fades, appropriate shadow resolution and static baking. Emissive materials do not guarantee illumination of neighbors; use explicit light or supported GI where required.
## Tiers
Compatibility: simple PBR, ambient/sky, supported probes, limited shadows; verify renderer support. Performance: baked lighting where supported, limited local shadows, packed maps. High: Forward+ with selected GI and reflections, optional restrained volumetrics. Cinematic: offline or optional high-end settings, never required for gameplay. Preserve palette, material identity and silhouettes across tiers.
## Validation
Use AD-001 fixed cameras and exposure for comparisons; add outdoor courtyard, indoor workshop, foliage, skin and water tests. Compare direct-only, indirect and final restrained render. Measure GPU/CPU p50/p95/p99 frame times, VRAM, shader compilation stutter, draw calls and overdraw on named hardware at fixed resolution. 60 FPS total frame budget 16.67 ms; 120 FPS 8.33 ms. Do not assign universal per-material timings or claim GPU results before measurement. Record renderer, driver, scene and settings. Remove effects whose cost is not justified by visual benefit. Submit previews and diffs for owner approval.
## Agent handoff
Read AGENT-WORKFLOW and existing architecture. Reuse approved manifests and profile versions. Build a minimal pilot using stock materials first, then A/B test one optional feature at a time. Cache shader recipes by source/settings/tool version; do not regenerate equivalent variants. No runtime changes authorized by this document.
## References
https://docs.godotengine.org/en/4.5/tutorials/3d/standard_material_3d.html
https://docs.godotengine.org/en/4.5/tutorials/3d/lights_and_shadows.html
https://docs.godotengine.org/en/4.5/classes/class_lightmapgi.html
https://docs.godotengine.org/en/4.5/tutorials/3d/global_illumination/using_sdfgi.html
