# AD-001 — Material calibration environment

Status: visual concept approved by owner, 2026-12-07. Implementation and technical validation pending. Approval does not extend to other finished artwork.

## Agent implementation contract
Use Godot 4.5+ and existing Current modules; do not fork or alter engine architecture without approval. Build a reproducible neutral material test scene with a 1 m grid, 2 m ruler, neutral mannequin, sphere, plane, cube, cylinder, torus, gray and chrome references, and a calibrated color target. Concept labels are illustrative, not measured values. Use linear-light shading, correct sRGB decoding for color textures, linear data maps, documented tone mapping and fixed exposure. Provide neutral daylight, studio, low-light and outdoor presets; disable auto exposure for comparisons. Keep floor matte by default to avoid contaminating material evaluation. Save camera transforms, light settings and renderer version with each capture.

## GPU workflow
Detect GPU, driver, backend, available VRAM and supported features; do not assume CUDA or hardware ray tracing. Support CPU fallback for validation and baking where feasible. Use bounded jobs, memory budgets, cancellation, deterministic seeds where supported, and resumable checkpoints. Separate offline high-resolution baking from runtime rendering. Prefer Blender headless and Godot import tooling where installed; record tool versions and exact commands. Never claim a GPU test passed unless executed on actual hardware.

## Asset contract
Each material has stable ID, version, approval state, provenance/license, physical tile size, texel density, map paths, color spaces, normal convention, checksums, dependencies and target quality tier. Base color must exclude baked lighting; normal, roughness, metallic, AO and height are separate master maps. Optional emission, opacity and subsurface maps. Use lossless masters; generate platform-appropriate runtime variants. 8K only where justified; 4K/2K/1K tiers with measured memory cost. Validate seams, mipmaps, compression, normal orientation and physical scale.

## Acceptance gates
Capture fixed-camera comparisons; record GPU/CPU frame time, VRAM, load time and renderer settings. Check material response, clipping, artifacts, scale and visual continuity. Human approval is mandatory for artistic fidelity. Never silently overwrite approved references. Submit a diff, preview, manifest and test report before publishing any new artwork.

## Next agent action
Inspect repository architecture and installed tools, propose implementation plan and alternatives for owner review, then implement the smallest reversible calibration scene. Do not treat this specification as proof of implementation. The approved raster concept is currently held in the conversation; binary publication is pending.
