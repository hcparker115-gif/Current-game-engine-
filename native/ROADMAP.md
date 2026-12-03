# Current Native roadmap: the full Sentinel Rise remake

The vertical slice proved the approach: one mission, 900 Hive, one GDScript crowd swapped for native C++. The next
real test is the **whole** game, rebuilt on Godot + Current Native + Current AI.

## What "the whole game" means

Measured by running the original web build headless in Node:

| | Original |
|---|---|
| Campaign | 20 maps, 3–12 district stages each, 10 layout generators (rail county, harbour terraces, ring city, delta, canyon, isles, …) |
| Map size | 420×1500 up to **2600×2600 tiles** (6.8 M), up to 110,000 buildings |
| Crowd | **20,000–265,000 civilians per stage**, plus the Hive |
| Units | 3 heroes, 11 squad types (incl. APC), 10 squad tiers, 5 upgrade tracks × 70 levels |
| Structures | 35: walls, gates, traps, 17 defences, spires, evac, 7 base buildings |
| Hive | 7 body types (incl. carrier, brood, living fracture), 7 traits, 20 mutations, 17 trait combos, genome evolution, apex bosses |
| Loadouts | 58 weapons/ammo/mods/gear, 37 legendary synergies, a squad forge |
| Systems | Safe zones (walls + gates), fires and razed buildings, gunship and bomber support, windowed flow fields, trails |
| Meta | Hub, world map, briefing, deploy, armoury, forge, research, codex, endless and chaos modes, saves |

## Method: the original is the oracle

The original's simulation (≈ 8,000 lines) has no browser dependencies. Data tables and map generators run headless,
so the port is checked against the original rather than against memory:

- **Data:** exported straight from the original. No hand-copied numbers.
- **Map generators:** ported to C++ and tested *tile-for-tile* against the original's output for the same seed.
- **Simulation:** checked against the original's behaviour statistically, with the same seed and AI player
  comparing evacuated, lost, kills and time per stage.
- **Every phase:** ends with Current AI AI playtests and a `game perf` benchmark.

## Phases

### 1. Engine for scale (Current Native)

1. **Threaded CrowdSim.** Split the per-agent loop across cores with Godot's WorkerThreadPool. The core stays
   engine-free behind a job interface. Target: 10,000 Hive at 60 FPS.
2. **Agent roles.** Civilians become a second native crowd that flees, follows the evac field and panics. Target:
   100,000+ civilians plus 10,000 Hive.
3. **Big worlds.** A C++ tile world: generators, windowed and incremental flow fields, chunked GPU rendering (map
   as a texture plus shader, not millions of nodes), and simulation LOD outside the active district.
4. **Behavior trees.** A small C++ BT runtime for the Hive: flanking, siege, brood and carrier tactics, and apex
   bosses. Trees are authored as data so traits and mutations can rewrite them, which is the hook for genome
   evolution.

### 2. Content

All tables exported from the original into the project, with a converter script and a checksum test.

### 3. World generation

The 10 layout generators in C++, matched tile-for-tile to the original on all 20 campaign maps.

### 4. The mission

- Plan phase: safe zones, walls and gates, placement.
- Stages and districts, economy.
- All 35 structures, 14 squads and heroes with gear.
- Support powers, fires and razing.
- Hive traits, mutations, evolution and apex bosses.
- Win and lose conditions.

### 5. The game around it

Hub, world map, briefing, deploy, armoury, forge, research, codex, endless and chaos modes, save and load,
settings.

### 6. Proof

- AI playtests on every map.
- A perf table per map (peak civilians and Hive, frame time).
- Side-by-side statistics against the original.

## Character Creator 4

The current game is top-down 2D, so a CC4 character pipeline has nothing to drive in it yet. It belongs to the
first 3D project. Then the order is:

1. A glTF/FBX import preset.
2. Retargeting to a shared skeleton.
3. LOD and impostor generation, so a 3D crowd can use the same CrowdSim.

Until then, the high-value CC4 use here would be rendered hero portraits and codex art.

## Ground rules

- Clean-room: no code from Unreal, Unity or Reallusion. Original-game code is ours to port.
- No feature ships without a test and a benchmark.
- Nothing silent: a dropped frame budget, dropped sim time or a failed placement must always be visible.
