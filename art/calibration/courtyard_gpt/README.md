# Courtyard dressing • REQUEST-004

Independent proposed Blender entry. Five texture-free mesh GLBs, three alternatives per file. Select one named mesh per instance. The three nodes in each source GLB coincide at the planting origin. All exports are in metres, +Y up. For ivy, local +Z points into the yard. Each asset uses one opaque, double-sided surface. There are no colliders, textures or external asset downloads.

## Construction

Grass blades fold along their midrib and lean progressively toward the straw-coloured tips. Dock grows in a spiral with cupped, undulating margins. Moss uses overlapping lobes with darker skirts and a few fine sporophytes. The ivy branches climb at unequal intervals bearing lobed leaves on a shallow plane. Fallen oak leaves curl along scalloped margins and overlap in small drifts. Geometry, variation and pigments were authored specifically for this submission.

| Species | v0 | v1 | v2 | Medium ceiling | Yard instances |
|---|---:|---:|---:|---:|---:|
| Grass | 204 | 240 | 252 | 260 | 1,000 |
| Dock | 192 | 192 | 192 | 200 | 65 |
| Moss | 276 | 322 | 345 | 480 | 100 |
| Ivy | 1,793 | 2,087 | 2,381 | 4,000 | 36 |
| Leaf litter | 324 | 396 | 468 | 520 | 86 |

## Integration

Bind the project wind shader to the selected mesh. COLOR_0 is a four-component attribute. RGB carries linear pigment and A carries motion weight. The surface stays opaque. Scatter by the asset and integer variant in placement.json. Positions are Godot XYZ in metres, rotation_y is in radians and scale is uniform. Batch by mesh variant using MultiMesh. The submitted scatter has 384,924 foliage triangles before culling. Fifteen distinct mesh variants can form fifteen batches per pass. Shadow cascades, multiple passes and culling affect actual draw calls.

The vertex check uses the 5 m combat radius, 4 m deep gate lanes and a 0.47 m exclusion radius at each crate centre, covering the rotated crates and offset stacked crates. There is no foliage collision. The close-up stations show isolated specimens independently of the yard scatter.

## Reproduce

Run these from this folder inside the repository, using Blender 4.3.2 and Python with NumPy.

```sh
blender -b -P plants_blender.py
blender -b -P preview_blender.py
python verify.py > geometry.json
```

The preview reads the original project floor, wall, crate and gate GLBs and the weathered material maps. Blender approximates the runtime material with albedo, roughness and normal maps. It uses Cycles CPU, AgX at unit exposure, 4800 K sun at energy 2.2, procedural sky and the requested Godot camera transforms. FOV is 70° vertical, 1600 × 900. The ivy station sits at x = −6 to face a plain north-wall section. Crates are hidden for this isolated specimen shot because the five-metre sightline passes through a stack. All three yard views include the crates. Wind is at rest. The eight JPEGs are camera comparisons. GPU frame time and runtime draw calls on RTX 5070 Ti and Medium hardware await measurement.

Headless Godot 4.7.2 imported and instantiated all 15 named meshes. The repository v0.3 checker rejects the five provisional IDs at /id because its schema reserves that field for TC numbers. All other checks pass. Keep these IDs provisional until selection.

## Inputs and licences

Both *_blender.py files are GPL-3.0-or-later. Original generated foliage geometry, pigments and placement are CC0-1.0. The standalone verification script is MIT. The preview uses existing project-authored limestone flags, walls, gate, oak crates and material maps under their repository licences. Those inputs are referenced in place. No third-party plant meshes, photographs or textures were used.
