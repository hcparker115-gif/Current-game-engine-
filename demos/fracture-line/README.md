# Fracture Line

A first-person horde shooter set in the Sentinel Verse, built with The Current on Godot 4.5–4.7.

The Hive is pouring out of four fractures in the city. Hold each arena for five waves (six in the
last) to seal it. Kills earn glass. Between waves the armoury opens, and you work your way up the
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
and 20% magazine size, and cuts 10% off the reload. The gear is:

- **Hard-light plating:** +25 max health.
- **Pulse capacitor:** faster pulse.
- **Ammo satchel:** more reserve ammo.
- **Field medic kit:** faster health regeneration.

## The Hive

| Enemy | Behaviour |
|---|---|
| Broodlings | come in threes |
| Grunts | the basic attacker |
| Runners | zig-zag as they charge |
| Spitters | keep their distance and lob bolts you can dodge |
| Bulwarks | slow tanks |
| The Apex | the boss of the Fracture Heart: it charges and calls in broodlings |

Enemies climb out of the fractures and find their way to you through each arena's navigation mesh.

Grunts are **echo husks**, forged models built by the Current Creature Forge (`tools/forge`) from
`content/creatures/echo_husk.json`. Each one is a dark chitin frame with purple glowing joints and a
violet core you can see between its ribs. When one is defeated, the core goes dark first, its three
shards drop, and the frame folds through the knees. The other enemies still use the classic
built-in look. Settings → Video → Enemy models switches every enemy to Classic.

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
| Pause | Esc |

## Settings

| Tab | Options |
|---|---|
| Audio | master, music, sound effects and interface volume sliders (0 mutes) |
| Video | window mode, resolution, v-sync, frame rate limit, render scale (FSR on Forward+), anti-aliasing, shadows, enemy models and gun models (Forged or Classic), brightness, field of view, FPS counter |
| Controls | mouse and aim sensitivity, invert Y, toggle aim, key rebinding |
| Gameplay | difficulty (Recruit, Sentinel, Veteran), head bob, screen shake, crosshair colour and size |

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

With `--glass`, the bot spends it before the first wave as well. Because it fights with the best gun
it owns, a budget picks the gun: 700 gets the Breacher, 2300 the Swift, 5500 the Longwatch, 10500 the
Javelin, 19500 the Bastion.

`tests/gun_states.gd` renders each forged gun through its states to a contact sheet per gun:
`godot --resolution 640x400 --path demos/fracture-line -s tests/gun_states.gd -- OUT_DIR [gun ...]`.

The bot prints a line per wave and a summary at the end. It never touches the real save.

## Files

| File | Contents |
|---|---|
| `scripts/campaign.gd` | every number: guns, gear, enemies, levels, the wave generator, the save |
| `scripts/settings.gd` | settings, audio buses and key bindings |
| `scripts/game.gd` | the game flow: waves, shooting, drops, spitter bolts, the pulse, autoplay |
| `scripts/player.gd`, `scripts/weapons.gd` | the first-person controller and the guns |
| `scripts/enemy.gd`, `scripts/level.gd` | Hive behaviour and the four arenas |
| `scripts/looks/` | what each enemy looks like: `classic_look.gd`, `model_look.gd` and `registry.gd`, which maps each kind to its model; `forged_gun.gd` and one script per forged gun |
| `content/creatures/` | forged creature definitions, the `.glb` models and the forge reports |
| `content/guns/` | the forged gun definitions, models and forge reports |
| `scripts/hud.gd`, `scripts/menus.gd`, `scripts/style.gd` | HUD, menus and theme |
| `scripts/audio.gd` | synthesised sound and music |
