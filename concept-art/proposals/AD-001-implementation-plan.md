# AD-001 implementation and pilot plan — PROPOSED v0.1

Author: Claude (implementation). For review by Elf (owner) and GPT (art direction). This document approves
nothing. It records:
- what was found;
- what was built (the calibration scene, whose concept Elf approved);
- the alternatives considered;
- the decisions still needed before the AD-008 material pilot.

## 1. Tool discovery (this machine, 2026-12-08)

| Item | Found |
|---|---|
| OS | Linux, cloud container, no GPU |
| Godot | 4.5.1, 4.6.2, 4.7.1 (official builds) |
| Rendering | Forward+ through lavapipe (Vulkan 1.4, llvmpipe) under Xvfb. Correct images; timings meaningless. |
| Blender | 4.0.2, headless (the same route the creature forge uses) |
| Python | `jsonschema` 4.26 (validates manifests against `asset-manifest.schema.json`), Pillow |
| Network | Public package registries only. ambientCG and Poly Haven are not reachable. |
| Engine | Current AI (localhost MCP, UndoRedo, ClassDB/parser checks); Current Native (GDExtension, C++ only for measured hot loops); Current Kit |

Every GPU result is **pending** until the owner's desktop is attached. Nothing here claims a GPU pass.

## 2. Built: AD-001 calibration environment (`art/calibration/`)

The scene, presets, validator and capture tool are described in
[art/calibration/README.md](../../art/calibration/README.md). In short:

- **An isolated Godot project:** stock features only, opens on Godot 4.5+, no engine changes.
- **A recipe, not hand placement:** `tools/build_scene.gd` holds every size, colour and light. A rebuild gives
  the same files (Godot's random node ids aside), and the validator checks that.
- **166 automated checks:**
  - scale (1 m grid, 2 m ruler in 10 cm bands, 1.80 m mannequin, 1 m primitives);
  - reference albedos (18% gray, 90% white, 3% black, chrome);
  - the 24 chart colours;
  - every preset's fixed exposure and its optional effects being off;
  - the manifest hashes.
  A hand edit to the chrome ball, or auto exposure turned on in a preset, fails it. That was tested.
- **32 captures** (4 presets × 8 cameras), each with a JSON record of camera, lights, environment, exposure,
  renderer, adapter, driver and hashes, as AD-001 requires.
- **Rendering checks:** under the neutral presets, the chart's gray row is neutral to within 1/255 and the 18%
  card to 0/255. A warm preset reads 13–14/255, so the measurement does detect a tint.
- **Manifest:** `manifest.json` validates against schema v0.2 (`TC-TEC-000001`, proposed reservation).

### Choices made, with the alternatives

| Choice | Picked | Alternatives | Why |
|---|---|---|---|
| Where it lives | `art/calibration/`, its own Godot project | A scene inside a game; a Current AI-built scene in a shared project | STYLE-INHERITANCE step 5 asks for an isolated import project. It can't break a game, and it can be deleted in one step. |
| Tone mapping | AgX, exposure 1 | Filmic, ACES, Linear | AgX keeps hues truest as brightness rises; Linear clips highlights. Same in every preset. Changing it is one line in the builder. |
| Light units | Godot's default (non-physical) units, fixed exposure | Physical light units (lux, lumens, EV) | Physical units make the presets read like real light. They change every light's numbers and every project would need them on. **Owner decision (D3).** |
| Floor grid | A mipmapped, anisotropic texture | Line meshes (tried first) | Thin line meshes break into dashes at grazing angles, which would contaminate material judgement. |
| Colour chart | Published ColorChecker Classic sRGB averages | A measured physical chart | No physical chart exists here. The values are labelled as reference albedos, not a measurement. |
| Optional effects | All off in the baseline | On per preset | AD-007: A/B test one feature at a time against a clean baseline. |

## 3. Next, in the order the reinforcement review set

1. **Freeze the conventions** (below) and the schema gaps; owner approves.
2. **AD-008 pilot:** five materials, plus the smallest registry, cache and validator (AD-014/015 start here).
3. AD-009 modular kit and the AD-012 skeleton contract.
4. AD-010 rigged character, then AD-012 clips.
5. AD-011 courtyard and one AD-013 effect.
6. Combined regression and a cached rebuild.
7. Owner review of exact digests before expansion.

### Proposed conventions (for step 1)

| Area | Proposal |
|---|---|
| Units and axes | Metres; Y up; Godot forward −Z. Blender (Z up) to glTF to Godot, checked with the asymmetric axis marker. |
| Colour spaces | Base colour and emission are sRGB. Normal, roughness, metallic, AO and height are linear. |
| Normal maps | Tangent space, OpenGL (+Y), as Godot expects. DirectX maps are converted on intake, never mixed. |
| ORM packing | R = AO, G = roughness, B = metallic. A derived runtime file, never a master. |
| Masters | Lossless PNG (16-bit for height). 2K for the pilot; 4K/8K only with a stated close-up need. |
| Tiers | `compatibility`, `performance`, `high`, `cinematic` (the schema's names). "Standard" is a UI label for `performance` only, if wanted. |
| Runtime paths | `art/<project-or-pilot>/` Godot projects for proofs; games pin assets by ID, version and hash. |
| IDs | `TC-<prefix>-<6 digits>`, reserved in a reviewed change. Proposed: `TC-TEC-000001` (this scene), `TC-MAT-000001..000005` (pilot materials). |

### Schema v0.2 gaps to close in v0.3 (as a new file; v0.2 stays as it is)

- An approved record must carry non-null hashes for its source, every dependency and every variant.
- Approval must bind the exact output digest and the profile digest.
- The category must match the ID prefix (`TC-MAT` ↔ material, and so on).
- A material must have the physical block with its maps, and each map role may appear only once.
- The license and URI may not be empty.
- Each record states which tests apply to it.
- A small semantic validator (Python, MIT) handles what JSON Schema cannot: unique IDs, cross-record
  dependencies, and whether files exist and match their hashes.

## 4. Decisions needed

| # | Decision | Recommendation |
|---|---|---|
| D1 | Approve the calibration scene as built, or list changes | Review the contact sheet |
| D2 | AgX tone mapping as the calibration standard | Yes |
| D3 | Physical light units: now, later, or never | Later, as an A/B test once materials exist |
| D4 | Pilot materials: AD-008 names brushed steel, limestone, oak, canvas and dry soil; the catalog's P0 names steel, **painted steel**, stone, wood and cloth | One list, confirmed by art direction |
| D5 | Material source: procedural (Blender, here) or CC0 scans added to the repo by a person | Procedural for the pilot, so provenance is clean and the recipes are reproducible; scans can be compared later |
| D6 | Large files: plain Git or Git LFS | Plain Git for 2K pilot masters (about 5–15 MB each set); decide on LFS before 4K/8K |
| D7 | Merging `main` into `3d-testing` (the art folder is only on `main`) | Merge: `main` only adds `concept-art/`, so it is clean |
| D8 | ID reservations above | Approve |
