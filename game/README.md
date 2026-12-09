# Ashen Court

A third-person fantasy hack-and-slash, built with The Current on Godot 4.7. It is the first test bed
for the art department's rule set: every surface in the courtyard comes from an **approved** asset
record, and the look follows the proposed *grounded-fantasy* style overlay
(`engine/art/styles/grounded-fantasy/0.1.0.json`, child of neutral-calibration 0.2.0).

The dead rise at dusk. Hold an abandoned stone courtyard through six waves of skeleton warriors,
ghouls and grave brutes that come in through its four gates.

## Playing

| Action | Mouse and keyboard | Gamepad |
|---|---|---|
| Move | WASD | left stick |
| Camera | mouse | right stick |
| Light attack (three-hit combo) | left click | X |
| Heavy attack | right click | Y |
| Block (raise it just before a blow lands to **parry**) | Q | LB |
| Dodge roll (brief invulnerability) | Space | B |
| Sprint | Shift | L3 |
| Lock on / off | middle click or Tab | R3 |
| Drink a flask | R | D-pad up |
| Pause | Esc | Start |

- Attacks, rolls, sprinting and blocking spend **stamina**; it refills after a short pause.
- Every enemy blow has a visible wind-up. Roll through it, block it, or parry it. A parry staggers
  the attacker and opens a **riposte** (your next attack, 70 damage).
- Enemies have **poise**: enough damage in a short window staggers them. The heavy attack and the
  third light hit break poise fastest.
- At most two enemies strike at once; the rest circle and wait their turn.
- You carry three healing flasks. Clearing a wave restores one.

All of the timings and numbers are in one table, `scripts/moves.gd`.

![The courtyard](screenshots/courtyard.png)
![Wave 2](screenshots/fight.png)

**Gates and brutes.**

- **The approved doorway.** Its clear opening is 0.84 m: 1.0 m between the jambs, less the oak frame.
  Skeletons and ghouls fit through it. The navmesh is baked on 0.1 m cells with a 0.3 m agent radius,
  so that its paths fit through it too.
- **Brutes with the stand-in models.** Grave brutes are 1.2 m wide and can't fit through the doorway,
  so they claw up out of the ground inside the courtyard instead.
- **With the proposed models (the default).** The courtyard is 20 m across, with the proposed 4 m gate
  (TC-GEO-000006, `content/proposed/kit/gate_4m`; 2.4 m clear) in the middle of each side, and the
  brutes walk in through the gates like the rest. The gate is a kit extension built in the engine
  (`art/calibration/kit_gate`). It is proposed, not approved: `content/proposed/PROPOSED.json` pins
  its digest. With the stand-ins, the courtyard keeps the approved 18 m layout.
- **Choosing the models for one run.** `--looks proposed|stand-in` sets them without saving.
- **Foliage (proposed).** With the proposed looks the yard is planted with **GPT's foliage** (REQUEST-004
  bake-off, provisional GPT-COURTYARD-001..005, `content/proposed/foliage_gpt`), chosen by the owner over
  Claude's pilot. GPT's own scatter (`placement.json`) places it, less 21 plants that would stand inside
  the furnishings. `--foliage claude` brings back Claude's pilot for a run. Claude's pilot scatters five
  proposed species (TC-GEO-000007..11: grass tufts, dock, moss, ivy, leaf litter). It plants grass in the floor
  joints, dock and moss at the foot of the walls, litter in the corners, ivy on the plain walls, and grass
  outside the walls. All five use the proposed foliage-wind shader (TC-SHD-000002,
  `content/proposed/shaders/foliage_wind`). The scatter is seeded (20261209) and keeps 5 m clear around
  the centre, the gate lanes and the crates, so autoplay results don't change. On the Performance tier
  it plants fewer. `tools/sync_proposed.py` copies the records from the engine and pins them in
  `PROPOSED.json` (`--check` verifies them). `tests/foliage_board.tscn` renders the species and three
  courtyard views.
- **Furnishings (GPT's proposal, REQUEST-002).** With the proposed looks the yard also has GPT's
  Blender-built well, two cold braziers flanking the north gate, and a wool standard
  (`content/proposed/furnishings`). They have no TC- ID yet. `tools/sync_proposed.py` copies them from the
  engine's `art/proposals/courtyard-furnishings` and checks each file against GPT's own hashes. Like
  GPT's foliage (`art/calibration/courtyard_gpt`), they are merged into the engine's 3d-testing. Each has a cylinder collider, so the navmesh bakes around it like the crates. The braziers and
  the standard stand hard against the wall: an earlier spot 0.57 m out let the autoplay bot wedge itself
  behind a brazier. Autoplay over 10 seeds: 9 victories and 1 death, no time-outs. Without the props it
  was 8 of the same 10.

**Models (proposed, awaiting the owner).**

- **The hero** is GPT's textured Courtyard Warden (`content/combatants/hero.glb`, built by
  `tools/build_warden.py`, from the `art/ashen-court-combatants` branch). Its parts are rigid, posed by
  the game: the sword and shield on pivots, and a leg stride.
- **The enemies** are the forged, skinned rigs (`forge/characters/`).
- **Switching the hero.** `Settings.hero_model` switches it, and `--hero-model forged` brings back
  the forged hero for a run.

## Art: approved assets only

The courtyard is built in code (`scripts/courtyard.gd`) from the approved AD-009 kit (wall, doorway,
floor, crate). Every kit surface uses the approved weathered-blend shader (TC-SHD-000001), which blends
the approved materials (limestone, oak, brushed steel) by each piece's baked wear mask. Wear is set
per use, as the overlay asks: walls 0.8, floor 1.0, crates 0.9, and dry-soil grime 0.45. The ground
outside the walls is the approved dry soil.

The approved files are **not** duplicated in Git. `tools/sync_approved.py` copies each approved
record's runtime files and import settings from the engine's `art/` (the `engine/` submodule at the
repository root) into `content/approved/`, and writes `content/approved/LOCK.json`, which pins every
file by its SHA-256 hash. Only the lock is committed.

```bash
python3 tools/sync_approved.py           # copy approved files from ../engine, write LOCK.json
python3 tools/sync_approved.py --check   # verify the copied files against the lock and the records
```

The tool refuses any record that is not approved.

**Stand-ins.** The hero, the three enemy types and the weapons are still primitive stand-ins, built
only from approved materials (canvas for cloth, limestone for bone, oak, brushed steel). Their timings
are the real ones. Forged characters will be proposed as asset records for the owner's approval before
they replace the stand-ins.

## Tests

```bash
cd game
godot --headless --import --path .
godot --headless --fixed-fps 60 --path . -- --autoplay --seed 7 --out result.json
```

`--autoplay` hands the hero to a bot (`scripts/bot.gd`) that drives the same controller interface as
the player. The bot locks on, reads wind-ups, blocks, parries, rolls, attacks and heals. The run ends
on victory, death or `--time-limit` (seconds of game time). The result JSON records:

- the outcome and waves reached;
- kills and score;
- what the bot did;
- frame times.

Other flags:

- `--shots DIR` saves screenshots (it needs a renderer, so run it under xvfb rather than headless);
- `--verbose` prints every enemy's state every 5 s.

Results on 2026-12-09 (headless, fixed 60 fps, 900 s limit). The bot is a fair player, not a good
one, so a human who rolls and parries well should do better:

| Seed | Result | Wave reached | Kills | Game time |
|---|---|---|---|---|
| 7 | victory | 6 | 32 | 125 s |
| 11 | death | 4 | 17 | 72 s |
| 23 | victory | 6 | 32 | 127 s |
| 31 | death | 1 | 1 | 19 s (it blocked with too little stamina and its guard broke) |
| 47 | victory | 6 | 32 | 138 s |

Seed 23 gives the same result in the exported Linux build. Runs are deterministic per seed.

`tests/courtyard_shot.gd` renders the empty courtyard from four fixed cameras for art review.

## Layout

| Path | What it is |
|---|---|
| `scripts/moves.gd` | the rules as data: hero moveset, enemy types, waves |
| `scripts/hero.gd` | hero states: free, attack, dodge, hurt, heal, dead; block, parry, stamina |
| `scripts/camera_rig.gd` | over-the-shoulder spring-arm camera, lock-on, player controller |
| `scripts/enemy.gd` | one script for all enemy types: pathing, attack tokens, wind-ups, poise |
| `scripts/director.gd` | waves, gates, attack tokens, score |
| `scripts/hud.gd` | bars, flasks, lock-on marker, banners (overlay UI palette, no screen flashes) |
| `scripts/game.gd` | title, pause and end screens, hit pause and shake, autoplay |
| `scripts/art.gd` | loads approved assets from the lock and builds their materials |
| `scripts/courtyard.gd` | the courtyard, lighting, navmesh |
