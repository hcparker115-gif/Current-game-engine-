# Fracture Line

A first-person horde shooter set in the Sentinel Verse, built with The Current on Godot 4.5–4.7.

The Hive is pouring out of four fractures in the city. Hold each arena for five waves (six in the
last) to seal it. Kills earn glass. Between waves the armoury opens, and you work your way up the
gear ladder from a six-shot service revolver to the Chorus minigun.

## The ladder

| Gun | Cost | What it does |
|---|---|---|
| Service revolver | starter | 42 damage, ×2.5 on headshots, endless reserve ammo |
| Breacher shotgun | 700 | nine pellets; reloads shell by shell, and you can cut a reload short |
| Storm SMG | 1,600 | 13 rounds a second |
| Line rifle | 3,200 | accurate automatic |
| Beacon lance | 5,000 | hard-light beam that goes through every enemy in a line |
| Chorus minigun | 9,000 | spins up, 24 rounds a second, slows you down |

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
| Video | window mode, resolution, v-sync, frame rate limit, render scale (FSR on Forward+), anti-aliasing, shadows, brightness, field of view, FPS counter |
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

Everything is made in code at start-up: the arenas, enemies, guns and every sound and both music
loops. There are no imported assets apart from the Inter font.

## Testing

A bot can play the real game through the same code paths a player uses. It aims, shoots, strafes,
pulses and shops between waves:

```
godot --path demos/fracture-line -- --autoplay=600 [--level=N] [--god] [--glass=N] [--menus] [--shots=DIR]
```

- `--menus` screenshots every menu and settings tab first.
- `--god` makes the bot take no damage.
- `--glass` sets its starting glass.

The bot prints a line per wave and a summary at the end. It never touches the real save.

## Files

| File | Contents |
|---|---|
| `scripts/campaign.gd` | every number: guns, gear, enemies, levels, the wave generator, the save |
| `scripts/settings.gd` | settings, audio buses and key bindings |
| `scripts/game.gd` | the game flow: waves, shooting, drops, spitter bolts, the pulse, autoplay |
| `scripts/player.gd`, `scripts/weapons.gd` | the first-person controller and the guns |
| `scripts/enemy.gd`, `scripts/level.gd` | the Hive and the four arenas |
| `scripts/hud.gd`, `scripts/menus.gd`, `scripts/style.gd` | HUD, menus and theme |
| `scripts/audio.gd` | synthesised sound and music |
