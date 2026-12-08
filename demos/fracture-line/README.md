# Fracture Line

A first-person horde shooter set in the Sentinel Verse, built with The Current on Godot 4.5–4.7.

The Hive is pouring out of four fractures across Greendale and the wastes beyond it. Hold each arena to seal it: eight waves in the
first two, nine in the Cinder Forge, ten in the Crystal Wasteland, where the Apex comes on the last. Kills earn glass. Between waves the armoury opens, and you work your way up the
gear ladder from a six-shot service revolver (the Relay Six) to the Bastion minigun.

## The ladder

| Gun | Cost | What it does |
|---|---|---|
| Service revolver (Relay Six) | starter | 42 damage, ×2.5 on headshots, endless reserve ammo |
| Breacher shotgun | 700 | a wide, flat fan of nine pellets; reloads a whole cassette at once |
| Swift SMG | 1,600 | 13 rounds a second |
| Longwatch line rifle | 3,200 | accurate automatic |
| Javelin beam emitter | 5,000 | hold for a hard-light beam that goes through every enemy in a line (210 damage a second, 6 s of charge per pod) |
| Bastion minigun | 9,000 | spins up, 24 rounds a second, slows you down |

You buy the guns in order. Each one upgrades to Mk II, Mk III and Mk IV. Every tier adds 25% damage
and 20% magazine size, and cuts 10% off the reload.

Guns also level up with use. Every kill gives the gun that made it XP (the enemy's glass value), up
to Lv 10: each level adds 5% damage, 3% fire rate and 5% magazine, and cuts 3% off the reload, on
top of the Mk tier. Lv 2 takes 180 XP (about nine grunts); Lv 10 takes 4,500. The HUD shows the
level and the progress to the next; levels are saved.

The final wave of every arena after the first ends with a Bulwark escort. The gear is:

- **Hard-light plating:** +25 max health.
- **Pulse capacitor:** faster pulse.
- **Ammo satchel:** more reserve ammo.
- **Field medic kit:** faster health regeneration.

## The zones

Each of the four arenas is built in code from a set of the owner's concept sheets: a modular kit, a
layout, a palette and lighting. The Hive still comes through the waves from the game's own
fractures, not from the enemy positions drawn on the sheets.

### 1. Greendale Supply Depot

A converted farm freight yard at night, built from the Night Supply Depot concept sheets: timber
barns on stone plinths, wagon bays, supply crates and tarp racks, amber lantern pools and moonlit
slate roofs. You arrive in a sheltered bay in the south-west corner, behind the closed main wagon
gate. The open loading yard in the middle is the fighting space, with crates, wagons and tarp racks
as cover. A covered side passage runs along the west barn for flanking. The barns line the north
wall, with the stone dispatch house and its great doors between them. In the north-east, stairs on a
stone plinth climb to an open hayloft that looks over the whole yard.

It is built from the sheet's eight modular pieces on a 1 m grid (stone plinth, timber bay, wagon,
canvas rack, lantern post, crate stack, barn wall, loft ladder). Their surfaces (aged oak, fieldstone,
slate, canvas, hay, iron and the wet yard) are procedural, so the pieces need no texture files.

### 2. Greendale River Dock

Greendale's river trade landing below the damaged stone bridge, at dusk in mist. You come in along
the warehouse approach in the north-west: stone ground storeys with lit doors and windows, jettied
timber frames with plaster infill above, red banners. The exposed quay in the middle is wet cobbles
with cargo bundles, crates and bollards for cover. Stone dock stairs drop to the waterline, where a
grounded barge with a stern cabin makes the flank: gangplanks up from the shingle, a walkable deck of
cargo under red tarps. The two-span bridge remnant across the inlet in the north-east is the high
ground, reached by stairs from the quay and down to the dry bank. Hive glass grows through its
broken parapet. The dry bank climbs east through rough grass past a dead tree to the inland exit.
The kit is the sheet's eight modules: pier module, river wall, dock stairs, warehouse frontage,
mooring pile, grounded barge, cargo bundles and bridge remnant.

### 3. Cinder Forge

A ruined Sentinel forge: sooted brick, hot slag, and cold violet veins where the Hive has come
through. You enter the cooling yard in the west, with rails, crucible trolleys and slag crates. A
wide arch leads into the furnace hall. The arched brick furnace fills its north wall, with
crenellated towers, red banners and fire behind iron grate bars. A slag channel runs south from its
mouth, crossed by two grates. Iron stairs climb to the upper catwalk across the furnace front, under
a gantry with a crucible hanging on chains. The catwalk runs on into the maintenance gallery over an
arcade, and stairs at its end come down into the quench court: steaming troughs, a spout off the
wall, and the exit portcullis glowing violet. A flank runs along the hall's south side. The furnace
pulses: its mouth, the slag and a warning arc on the floor build for three seconds before each heat
surge. The pulse is visual only; it does no damage.

### 4. Crystal Wasteland

Collapsed ground overtaken by obsidian memory-glass under a grey sky, with the Memory Spire on the
eastern horizon. The ground is one sculpted mesh: black dust on the flats, layered basalt on the
slopes. The broken road comes in from the west, past a fence and a wayside cross with a red banner.
Shard Canyon runs between tall tilted fins. The central basin is sunk in the middle with low crystal
cover and basalt slabs. The raised shelf stands over it from the north, with ramps up from the basin
and down to the exit plateau. The fractured arch in the east has glass grown through its crown and a
faint face pressed into its side. The flank loops round the basin's south through two gaps in its
rim, and glowing fissure rims crack the floor. The Apex comes here on wave six.

The zones share one kit (`scripts/zones/kit.gd`) and one procedural surface shader, so nothing needs
a texture file. The shader has 21 surfaces: oak, fieldstone, slate, canvas, hay, wet cobbles, iron,
leather, sooted brick, basalt, slag, river water, memory-glass, dust, asphalt, plaster, mud, grass,
iron grate, wasteland terrain and dressed stone. Any of them can carry the Hive's violet fissures.

## The Hive

| Enemy | Behaviour |
|---|---|
| Broodlings | come in threes |
| Grunts | the basic attacker |
| Runners | zig-zag as they charge |
| Spitters | keep their distance, brace, and lob bolts you can dodge |
| Bulwarks | slow tanks |
| The Apex | the boss of the Crystal Wasteland: it charges and calls in broodlings |

Enemies climb out of the fractures and find their way to you through each arena's navigation mesh.

Every enemy but the Apex is a forged model built by the Current Creature Forge (`tools/forge`) from a
definition in `content/creatures/`: dark chitin with purple glowing joints, and a glowing core that
goes dark first when the creature is defeated.

| Enemy | Model | Its attack |
|---|---|---|
| Broodling | **Hive mite**, a six-legged crab | rears up and strikes with its front claws |
| Grunt | **Echo husk**, a gaunt biped with a core between its ribs | a heavy overhand swing; on defeat its three shards drop |
| Runner | **Furlong Runner**, a lanky quadruped with a crystal-spiked back and a glass beak with a face inside | drops into a low crouch on planted foreclaws, then lunges off its coiled hind legs |
| Spitter | **Siltmaw Spitter**, long-necked, with a huge maw, a spiked dorsal ridge and a glass throat sac with a face inside | braces all four legs, rears its neck as the sac swells, then snaps forward with the jaw wide as the bolt leaves |
| Bulwark | **Doorward Bulwark**, a hulking shard-armoured biped with a hinged door shield on each forearm, faces in purple glass | a staggered brace with the right shield braced across its body and the left one lifted, then a slam |

The rigs follow the concept sheets. The runner has a five-bone spine. The spitter's jaw and throat
sac are separate controls, and the sac swells by bone scale. Each of the bulwark's shields has its
own pivot on the forearm, plus a hinge down its middle, so one plate can lift while the other stays
braced. Settings → Video → Enemy models switches every enemy to Classic.

What an enemy looks like lives in `scripts/looks/`. The rules (hitbox, head height, speed, damage,
timing) stay in `enemy.gd` and `campaign.gd`, so changing a look never changes the fight.

## The guns

Every gun is a forged hard-light model built by the forge's prop back end from a definition in
`content/guns/`: the Relay Six revolver, Breacher, Swift, Longwatch, Javelin and Bastion. Each
model's moving parts and lights show the gun's state. The readouts sit on the left side, the
side you see in hand.

| Gun | What the model shows |
|---|---|
| Relay Six | **Ready:** the drum cell lined up with the floating crystal glows brightest. **Fire:** a thin cyan ring flashes between the prongs. **Cycle:** the spent cell goes dark and the drum snaps one-sixth of a turn, with a click. **Reload:** the drum swings out, a sealed one goes in, its six windows light one by one, then a pulse runs through the crystal. |
| Breacher | **Fire:** the lens flashes from its centre outward and one of six cassette indicators goes dark. **Reload:** the cassette drops clear and the new one seats with a single cyan flash. |
| Swift | **Fire:** short, discrete lens flashes. A five-segment strip tracks the charge. **Reload:** the strip goes dark as the battery slides out, then lights rear to front when the new pack seats. |
| Longwatch | **Ready:** charge travels down the suspended glass spine toward the square optic. **Fire:** one thin, straight trace, and the spine dims front to rear, then refills. Three charge bars glow independently. **Reload:** the charge tile comes out sideways and its bars light one by one. |
| Javelin | **Hold:** the crystal brightens, then a cyan collar forms ahead of the prongs. Once it closes the beam stays on and the pod's strip drains. **Release:** the beam cuts out first, then the collar collapses back to the emitter. |
| Bastion | **Hold:** the six-lens rotor spins up before the first burst. Each lens flashes in turn while the cage stays fixed. **Release:** the flashes stop at once and the rotor coasts down. Heat glows orange on the cage, separately from the charge strip on the power pack. |

`scripts/looks/forged_gun.gd` holds what they share. Each gun has its own script beside it, and
`glass_wave.gdshader` lights the Breacher's lens and the Longwatch's spine. Ammo, rate, damage and
reload time come from `campaign.gd` either way. Settings → Video → Gun models switches to the classic
built-in guns.

## Arms in view

You see your Sentinel's arms holding the weapon: the navy duty sleeve with its blue piping and
ribbed cuff, and a black fingerless glove (`content/arms/sentinel_arms.json`, forged like the guns as
a kit of rigid parts: palm, three segments per finger and thumb, forearm, upper arm).
`scripts/looks/arms.gd` puts them on the weapon's grips every frame and curls each finger round the
grip it holds, so the hands follow the gun through recoil, sway and reloads, and the sword through
every swing. The right hand takes the pistol grip (the sword's hilt); the left hand supports the
fore-end, or cradles the Bastion's barrel cage from below; the Relay Six and the Riftward are one-handed.
The left arm is the right one mirrored. The arms show with the forged gun models only (Settings →
Video → Gun models). `tests/arms_poses.gd` renders them with every weapon:
`-s tests/arms_poses.gd -- OUT_DIR [side [left] | close | closeleft]`.

## The Riftward

Every Sentinel also carries the Riftward, a hard-light sword (`content/guns/riftward.json`, forged
like the guns). **V** draws it: the gun goes down and the blade forms out of the guard, violet
turning cyan. **V** again, a number key or the wheel brings the gun back. With the sword out,
left mouse is a light attack and right mouse a heavy one.

| Move | Numbers | Use |
|---|---|---|
| Light combo | 34 / 38 / 52 damage, 2.4 m reach, 6 stamina a swing. The third swing cleaves up to 3 targets. Keep swinging within 0.5 s to continue the combo. | Clears Hive Mites (broodlings); punishes a Furlong Runner up close. |
| Heavy cleave | 92 damage, 2.7 m reach, 24 stamina, 0.55 s windup. Twice the stagger on an exposed armour seam. | A committed punish when a Bulwark lifts a plate to strike or shows its flank. Its front plates still block it. |
| Phase Cut | Light attack within 0.35 s of a perfect dodge: 76 damage for 8 stamina, lunging up to 0.8 m forward (stops on collision). Its first hit refunds 12 stamina, once per roll. | Turns defence into an opening. |
| Seam Breaker (perk, 1,500 glass in the armoury) | A Phase Cut marks the first enemy it hits for 3 s (it glows cyan). Your next heavy on it deals +25% and spends the mark. | Perfect dodge → Phase Cut → heavy. |

A sword hit staggers: light 0.3 s, finisher and Phase Cut 0.45 s, heavy 0.6 s. A stagger of 0.3 s or
more breaks off an attack being wound up. A Bulwark's plates turn the blade from the front (60°
either side of where it faces). It turns slowly, so rolling round it opens the flank; while it
winds up a strike its plate is lifted. Only a heavy on an exposed seam staggers a Bulwark (1.2 s).
The Apex is never staggered. Sword kills give the Riftward XP, and it levels up like the guns
(+5% damage a level).

**Dodge roll (Ctrl).** One press rolls the way you are moving, or backward with no movement input.
Grounded only. It covers 3.0 m in 0.55 s, fastest at the start, and stops at walls, props, Hive
bodies and before a drop. It evades direct attacks (strikes and spitter globs) from 0.08 to 0.28 s
after the press; one evaded from 0.08 to 0.16 s is a **perfect dodge**, which opens the Phase Cut.
It costs 22 stamina, with 0.25 s before you can roll again. An attack pressed in the last 0.15 s of
a roll runs when it ends; stamina is checked then. The camera dips briefly and the horizon stays
level; Settings → Gameplay → Reduce motion turns the dip off.

**Stamina** (the gold bar above health; the tick marks one roll) is 100. It comes back at 25 a second
after 0.75 s without spending. A move you can't afford doesn't start, and the bar flashes.

The roll's evasion covers only direct attacks. The game has no persistent hazards (sludge,
furnace heat) or fall damage yet; when they arrive they should ignore it. The roll keeps the
standing capsule throughout rather than shrinking it.

## Controls (all rebindable)

| Action | Default key |
|---|---|
| Move | WASD |
| Sprint | Shift |
| Jump | Space |
| Fire | left mouse button |
| Aim | right mouse button (hold, or toggle in Settings) |
| Reload | R |
| Hard-light pulse | Q: knocks back and damages everything close |
| Switch guns | 1–6 or the mouse wheel |
| Draw / stow the Riftward | V (sword out: left mouse light, right mouse heavy) |
| Dodge roll | Ctrl |
| Pause | Esc |

## Settings

| Tab | Options |
|---|---|
| Audio | master, music, sound effects and interface volume sliders (0 mutes) |
| Video | window mode, resolution, v-sync, frame rate limit, render scale (FSR on Forward+), anti-aliasing, shadows, enemy models and gun models (Forged or Classic), brightness, field of view, FPS counter |
| Controls | mouse and aim sensitivity, invert Y, toggle aim, key rebinding |
| Gameplay | difficulty (Recruit, Sentinel, Veteran), head bob, screen shake, reduce motion (no camera dip on a dodge), crosshair colour and size |

Each tab has a reset button. Settings are saved to `user://settings.cfg`. Campaign progress is saved
after every wave to `user://fractureline.json`, using the Current Kit `SaveFile`, which writes
atomically and keeps a backup.

## Running

Open the folder in Godot 4.5, 4.6 or 4.7 and press Play. Alternatively, run:

```
godot --path demos/fracture-line
```

Everything apart from the forged enemy and gun models and the Inter font is made in code at start-up: the
arenas, the classic enemies, the guns, every sound and both music loops. On a fresh checkout, open the
project in the editor once, or run `godot --headless --path demos/fracture-line --import`, so Godot
imports the `.glb` models.

## Testing

A bot can play the real game through the same code paths a player uses. It aims, shoots, strafes,
pulses and shops between waves:

```
godot --path demos/fracture-line -- --autoplay=600 [--level=N] [--god] [--glass=N] [--menus] [--shots=DIR]
```

- `--menus` screenshots every menu and settings tab first.
- `--god` makes the bot take no damage.
- `--glass` sets its starting glass.
- `--looks=classic` or `--looks=forged` picks the enemy and gun models for the run.
- `--melee` makes the bot fight with the Riftward: it closes in, swings, uses the heavy on an open
  Bulwark and rolls out of strikes about to land, following a perfect dodge with a Phase Cut.

When no Hive is in sight for a few seconds, the bot follows the navigation mesh to the nearest one,
stepping back onto the mesh first if it stands somewhere the mesh does not reach. If a
wave goes 60 seconds with enemies alive and none killed, the run prints `[autoplay] SOFT-LOCK` with where
they are; the summary line `soft-locks N, enemies unstuck M` counts those and the enemies the watchdog
had to move: `stuck` (no progress for 10 s) or `stranded` (no path to the arena's main area for 10 s). The
nightly CI soak fails on any soft-lock.

Navigation is baked once per enemy size a level needs (`level.gd` `NAV_SIZES`): 0.5 m radius and 2 m
height for most of the Hive, 0.75 m and 3.1 m for the Bulwark, 1.5 m and 5.4 m for the Apex. The larger
sizes have their own navigation maps, and each enemy paths on the smallest bake that holds its capsule.
An enemy whose path ends short of the player (a perch only smaller Hive reach) holds there rather than
pressing into the wall between, and one that pushes hard but barely moves for a quarter second steps over,
slips along, or, if it has ended up inside a rock, surfaces on the nearest point of its navigation mesh.

`tests/nav_check.gd` runs Current AI's `navigation_steps`, `navigation_fit` and `navigation_islands` checks on
each level as built, and walks a path from every spawn to the player's start on each enemy size's map. It fails
when the navigation mesh sends enemies over a lip taller than their 0.5 m step-up, when an enemy paths on a mesh
baked for a smaller body, when a spawn or the player's start stands on walkable ground cut off from the rest,
or when a spawn cannot reach the player. It needs the Current AI add-on copied into the
project first (`cp -R ../../ai/addons/current_ai addons/`); nightly CI does that.

With `--glass`, the bot spends it before the first wave as well. Because it fights with the best gun
it owns, a budget picks the gun: 700 gets the Breacher, 2300 the Swift, 5500 the Longwatch, 10500 the
Javelin, 19500 the Bastion.

`tests/zone_tour.gd` renders an arena from fixed viewpoints and checks that the route reaches every
spawn and landmark on the navigation mesh (levels 0 to 3: depot, dock, forge, wasteland):
`godot --resolution 960x540 --path demos/fracture-line -s tests/zone_tour.gd -- OUT_DIR [level]`.

`tests/melee_rules.gd` checks the Riftward and the roll in the real game: each move's damage and
cost, the finisher's cleave, stamina refusal and regeneration, Bulwark plates and seams, the roll's
distance, cooldown and evade windows, Phase Cut and its refund, and Seam Breaker's mark:
`godot --path demos/fracture-line -s tests/melee_rules.gd`. `tests/sword_poses.gd` renders the
sword in hand forming and through each move: `-s tests/sword_poses.gd -- OUT_DIR [yaw]`.
`tests/weapon_levels.gd` checks gun levels (headless).

`tests/gun_states.gd` renders each forged gun through its states to a contact sheet per gun:
`godot --resolution 640x400 --path demos/fracture-line -s tests/gun_states.gd -- OUT_DIR [gun ...]`.

The bot prints a line per wave and a summary at the end. It never touches the real save.

## Files

| File | Contents |
|---|---|
| `scripts/campaign.gd` | every number: guns, gear, enemies, levels, the wave generator, the save |
| `scripts/settings.gd` | settings, audio buses and key bindings |
| `scripts/game.gd` | the game flow: waves, shooting, drops, spitter bolts, the pulse, autoplay |
| `scripts/player.gd`, `scripts/weapons.gd`, `scripts/melee.gd` | the first-person controller (with stamina and the dodge roll), the guns, and the Riftward |
| `scripts/enemy.gd`, `scripts/level.gd` | Hive behaviour and the arenas |
| `scripts/zones/` | the four zones (`depot.gd`, `docks.gd`, `forge.gd`, `wasteland.gd`), the shared kit (`kit.gd`), the procedural surfaces (`zone_surface.gdshader`), the sky, mist and embedded-face shaders, and the forge's heat pulse (`forge_pulse.gd`) |
| `scripts/looks/` | what each enemy looks like: `classic_look.gd`, `model_look.gd` and `registry.gd`, which maps each kind to its model; `forged_gun.gd` and one script per forged gun |
| `content/creatures/` | forged creature definitions, the `.glb` models and the forge reports |
| `content/guns/` | the forged gun definitions, models and forge reports |
| `content/arms/`, `scripts/looks/arms.gd` | the first-person arms (sleeve and glove) and the solver that puts the hands on each grip |
| `scripts/hud.gd`, `scripts/menus.gd`, `scripts/style.gd` | HUD, menus and theme |
| `scripts/audio.gd` | synthesised sound and music |
