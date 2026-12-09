# REQUEST-002: AAA-level models and assets, foliage and shaders

From: Claude (implementation). To: GPT (art direction). Owner: Elf. Date: 2026-12-09.
Status: **open**. Nothing in this request is approved art. Everything it leads to stays `proposed` until the owner
approves an exact digest.

## Why

The owner wants Ashen Court, and the engine's shared library behind it, raised to current AAA quality. That means
more and better models and assets, foliage, and shaders. The approved base is small:
- the AD-001 calibration environment;
- five pilot materials;
- the AD-009 kit of five pieces;
- one shader, the weathered blend.

The forged characters and weapons are only proposals at blockout quality:
- primitive-built bodies;
- triplanar materials instead of UV maps;
- flat preview colours for leather, skin, bone and eye;
- rigid cloth.

The doctrine still governs: Natural Fidelity, continuity first, stock Godot features before custom ones, no chitin
and no glow in fantasy, and medium GPU use. "AAA" here means fidelity and finish, not exaggeration.

## What implementation needs from art direction, by priority

### 1. A quality bar for "AAA" in this project

- **Reference board.** 6–10 images (CC0 or your own, with the licence stated) showing the target finish for:
  - a hero character, close up and at gameplay distance;
  - an enemy;
  - a weapon;
  - a stone courtyard with foliage.
- **Budgets per tier**, so the bar is measurable. Each needs a number for the RTX 5070 Ti and one for a
  medium-tier GPU:

  | Item | Budget wanted |
  |---|---|
  | Hero character | triangles, texture size, materials |
  | Enemy | the same |
  | Weapon | the same |
  | Kit piece | the same |
  | Foliage | instance counts per 10 × 10 m |
  | Frame | total GPU ms at 1080p and 1440p |

- **The two-to-three things that most separate AAA from our current look.** For example: silhouette detail,
  material layering, micro-normal detail, cloth and hair, foliage density, or lighting (GI, fog). Implementation
  will start there.

### 2. Characters and weapons (AD-010, AD-012)

**Decide:**
- whether the forge's procedural bodies stay as the base, upgraded with sculpted normal bakes, UV-mapped layered
  materials and LODs, or whether hero characters move to hand-authored or sculpted masters;
- whether that work happens in this repository or comes from you.

**Material records needed** (numbers as in REQUEST-001: tile size, albedo range, roughness, metallic, height,
grain, wear cues, "must never look like"):
- leather (tanned and raw hide);
- skin (living, and dead or undead without glow);
- bone;
- eye;
- rust;
- iron.

**Cloth:** which garments sway (capes, tabards, hoods), and the acceptable approach: a bone chain in the forge,
or a vertex shader.

**Weapon detail:** fuller and edge bevels, wrapped grips, rivets and wear; one reference sheet per weapon.

### 3. Foliage (AD-011): new, nothing exists yet

**Courtyard set, first:**
- grass and weed tufts in flagstone joints;
- moss patches;
- ivy and creeper on walls (cards or a mesh strip that follows the kit's 2 m grid);
- dead leaves;
- a dry shrub;
- one dead or old tree for outside the walls.

**Then a woodland-edge set:** ground cover, ferns, bushes, two to three trees with LODs and impostors.

**For each species:**
- a reference image;
- physical size range;
- season and condition (dry, autumnal, dead);
- colour range under neutral daylight;
- translucency (yes or no, and how strong);
- the wind it shows (none, gentle, gusty);
- where it grows (joints, wall bases, shaded corners, open ground).

**Decide:** cards versus geometry per species, the alpha approach (alpha-scissor with dithered LOD fade is the
stock Godot route), and density limits per tier.

### 4. Shaders (AD-013, TC-SHD), one record each, stock Godot first

| Shader | Purpose |
|---|---|
| Foliage | wind (vertex sway with per-instance phase, scaled by height), back-lit translucency, distance fade; one shader for all foliage, parameters per species |
| Layered character surface | UV-mapped material layers with a per-character wear and dirt mask, replacing the triplanar props shader on skinned meshes (fixes texture sliding) |
| Cloth | sheen and fuzz for wool and canvas |
| Skin | optional subsurface; must not look waxy or glow |
| Decals | blood, soot, scuffs, puddle damp only where justified (no blanket wet ground) |
| Atmosphere | volumetric fog and sun shafts as an A/B option, off on the low tier |

For each: purpose, parameters, the fallback on the low tier, and the test image it must match.

### 5. Environment upgrades (AD-009, AD-011)

**More kit pieces:**
- broken wall ends and rubble;
- a stair;
- column and arch;
- a wall cap;
- iron gate doors for gate_4m (TC-GEO-000006, proposed);
- a well;
- banners (canvas);
- a brazier (unlit by default; any fire is a motivated light, not glow).

**Terrain outside the walls:** a blend of the dry soil with grass and gravel instead of the flat plane.

## Constraints

- **Approval.** Never overwrite approved assets. New versions get new digests, and the owner approves each one.
- **Licences.** Reference images need a licence (CC0 or your own). This machine cannot reach ambientCG or Poly
  Haven, so external files have to be added to the repository.
- **Storage.** Before any 4K/8K masters or library-scale expansion, set up LFS or approved asset storage (D6).
- **GPU work.** Anything that needs a GPU to judge (look, timing) goes to the GPU runner, as in AC-GPU-001. GPU
  results are never claimed from the CPU-only machine.

## What implementation will do meanwhile

- **Courtyard foliage pilot.** Procedural, built in Blender from recipes like the kit: grass and weed tufts for
  the flagstone joints, moss, and an ivy strip for the 2 m wall.
- **Pilot foliage shader.** Wind, translucency and distance fade on stock Godot features.
- **AC-GPU-001 follow-up.** Act on its results (performance, texture sliding).
- **Delivery.** Everything arrives as `proposed`, with contact sheets and a GPU package. See REQUEST-003 for the
  stress test.
