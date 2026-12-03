# Phase II · M0 spike: findings

Run on 2026-12-03 against Godot 4.5.1, 4.6.2 and 4.7.1 on Linux, rendering in software (llvmpipe for OpenGL,
lavapipe for Vulkan) under Xvfb, the same set-up CI has. The probes are kept beside this file:
[`m0_probe.gd`](m0_probe.gd) (a plain `SceneTree` script) and [`m0_editor_probe.gd`](m0_editor_probe.gd) (an
editor plugin).

## Answers

| Question | Answer | Evidence |
|---|---|---|
| Can a **headless editor** run spatial queries on the edited scene? | **Yes**, both kinds. | A physics ray from the edited scene's `World3D` hits a `StaticBody3D` floor. A `TriangleMesh` ray (from `Mesh.generate_triangle_mesh()`) hits the floor mesh with no collider at all. Same on 4.5.1 and 4.7.1. |
| Can a **headless editor** render? | **No.** `SubViewport.get_texture().get_image()` returns null. | A windowed editor under Xvfb does render (64×64 test image). |
| Can a launched process render named views offscreen? | **Yes.** | Three views (front, three-quarter, top) of a test wall, as PNGs, in one process. |
| Do renders agree across Godot versions? | **Yes, exactly**, for the same renderer. | Mean luminance 0.312 / 0.308 / 0.303 on all three versions (Compatibility). |
| Do they agree across renderers? | **Within about 3%.** | Forward+ 0.320 / 0.313 / 0.301; Mobile 0.319 / 0.313 / 0.301. |
| Does Forward+ work in software? | **Yes**, with lavapipe (`mesa-vulkan-drivers`). | 4.5.1 and 4.7.1, Forward+ and Mobile. |
| Render cost | Compatibility ~0.17 s per 512×384 view; Mobile ~1–1.4 s; Forward+ ~1.3–1.9 s. | `render_ms_3_views`, software rendering. A real GPU is far faster. |
| CSG to mesh | **Works on all three versions.** `bake_static_mesh()` and `bake_collision_shape()` exist. | A 4×3×0.3 m wall minus a 1×2 m doorway bakes to 28 triangles with the right bounds. A ray through the doorway misses; a ray into the wall hits at the right face. |
| UV unwrap, LODs | `ArrayMesh.lightmap_unwrap` is present. `ImporterMesh.generate_lods` made 0 LODs for a 28-triangle mesh, which is expected for a mesh that small. | Verify on a real mesh in M2. |
| `.blend` import | Not tested: Blender isn't installed here, and the Blender work is optional M6. | |

## Decisions for M1

1. **`spatial` runs inside the editor**, headless or not. It uses mesh triangles (`TriangleMesh`) for
   questions about what you see (resting on the ground, overlaps, visibility), and the physics space for questions
   about collision (can a body pass, is the collider aligned). Every answer says which it used.
2. **`view` renders in a launched process**, like `run`. It saves the edited scene, unsaved changes included,
   to a temporary file under `.godot/current_ai/`, renders the requested views there and returns PNGs plus
   measurements. One code path for headless and windowed editors.
3. **The renderer is the project's own.** Tests and CI pin Compatibility, which is fast and exact across
   versions. Forward+ in CI needs `mesa-vulkan-drivers`; that is one `apt-get` line in a workflow, to add when a
   check needs Forward+ features (SDFGI, volumetric fog).
4. **Visual comparisons use tolerances**, never exact pixels. Renderers differ by a few percent on the same scene.
5. **Geometry uses Godot's own** CSG, `SurfaceTool`, `TriangleMesh`, xatlas and meshoptimizer, as planned.
