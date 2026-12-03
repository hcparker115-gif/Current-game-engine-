# Shardworks

*A Sentinel Verse clicker.*

A fracture has opened under a Sentinel foundry. The Hive pours up through fractures, and so does its glass:
black, violet, and still warm. The foundry cuts that glass and refines it into hard-light, which becomes the
city's gates and its Beacon lances. Click the shard to cut. Build machines that cut for you. Smash the
broodlings that climb out to crack your machines. When the foundry is big enough, seal the fracture and start
again with commendations that make everything work better.

![The foundry in the late game: every machine running, a surge on, a clean cut](screenshots/late.png)

| | |
|---|---|
| ![Early on: a hand cutter, drones, and the shard over the fracture](screenshots/early.png) | ![Coming back after an hour away](screenshots/welcome-back.png) |

## Play

Open this folder in Godot 4.5 or later and press Play. The `addons/` folder links to Current Kit in this
repository. A Windows or Linux build is a single program; see [Building a download](#building-a-download).

| Do | To |
|---|---|
| Click the shard (or press Space) | cut glass; click quickly to build a combo, up to x2 |
| Click a glowing pad, or a row in the foundry list | buy a machine (x1, x10 or max at the top of the list) |
| Click a broodling | smash it; it drops glass |
| Click a cracked machine | repair it, a few clicks each |
| Click a gold flare | a lucky cut, or a Beacon frenzy: everything x7 for 20 seconds |
| Right-drag, mouse wheel | look around, zoom |
| Esc | menu: stats, sound, start over |

## The loop

- **Cut.** Every click cuts glass. One click in ten can be a clean cut (x6) once you buy *Clean cut*.
- **Build.** Seven machines, from a hand cutter to an Aegis spire. Each costs 15% more than the last one you
  bought. At 10, 25, 50 and 100 of a kind, that kind works faster.
- **Defend.** Once you have three machines, the fracture stirs every minute or two. A surge of broodlings walks
  out to the machines. Each machine one reaches is cracked and stops until you repair it. Beacon turrets shoot
  the ones that come near them.
- **Contracts.** Sentinel companies offer jobs: a rush of clicks, a stockpile in 60 seconds, or holding a surge
  without a single crack. Doing one pays 60 seconds of glass and a commission rush (x2 for 30 seconds).
- **Seal.** Once you have cut 50 million glass in a run, you can seal the fracture. You lose the machines and
  the glass, and you keep *commendations*: the square root of all the glass you have ever cut, in units of
  5 million. Each one makes everything 10% better, for good.
- **Away.** The game saves every 15 seconds and when you quit. While you are away, the foundry keeps cutting at
  half speed, for up to 8 hours.

## Pacing

`tests/sim.gd` plays the rules headless with a simple bot and checks the pacing:

```bash
godot --headless --path demos/shardworks --script res://tests/sim.gd -- --minutes=60 --cps=5
```

With the bot clicking 5 times a second and buying the best value each time:

| | 5 clicks/s | 2 clicks/s |
|---|---:|---:|
| First cutter drone | 21 s | 1 min 09 s |
| First resonance kiln | 1 min 10 s | 4 min 32 s |
| First glasswater press | 4 min 24 s | 9 min 58 s |
| First hard-light loom | 9 min 50 s | 18 min 21 s |
| First Beacon forge | 19 min 51 s | 31 min 07 s |
| First Aegis spire | 42 min 00 s | 57 min 03 s |
| Can seal the fracture | 33 min 23 s | 46 min 18 s |

The test fails if the first drone takes more than 3 minutes, the first kiln more than 15, or if a 60-minute
active run can't seal. It also checks that a save round-trips.

The game itself has an autoplay mode for testing through the real input path. A bot clicks screen positions,
buys through the HUD's own signals, takes screenshots and prints a summary. It uses its own save, so it never
touches yours.

```bash
godot --path demos/shardworks -- --autoplay=120 --speed=3 --shots=/tmp/shots
```

## How it's built

| Script | What it does |
|---|---|
| `scripts/economy.gd` | Every rule and number: machines, costs, clicks, combos, surges, broodlings, turrets, flares, contracts, sealing, saving. No nodes and no rendering, so `tests/sim.gd` can play it at thousands of times real speed. |
| `scripts/world.gd` | The foundry in 3D, built from primitives: the shard, the fracture, seven animated machines, broodlings, turrets, flares, sparks and floating numbers. It reads the economy each frame and answers what is under the mouse. |
| `scripts/hud.gd` | Counters, the foundry list, contracts, toasts, the menu and dialogs. |
| `scripts/sfx.gd` | Every sound, synthesised at start-up. There are no audio files. |
| `scripts/main.gd` | Wires them together: input, events to sound and effects, the save, autoplay. |

The save uses Current Kit's `SaveFile`. Writes are atomic, a corrupt save falls back to its backup, and the
version field is there for future migrations.

The art is Godot primitives and the Inter font (SIL Open Font License, `fonts/LICENSE-Inter.txt`). The Sentinel
Verse names come from the Sentinel content tables: the Hive and its broodlings and grunts, fractures, hard-light,
Beacon lances, Blue Guard, the Night company and the Glasswater archipelago.

Claude wrote this demo directly as files. Long Howl was built through Current AI's tools instead. Claude tested
it here with the simulation and autoplay runs on Godot 4.5.1, 4.6.2 and 4.7.1, with both the Forward+ and
Compatibility renderers, on software rendering.

## Building a download

Install the Godot export templates for your version, then:

```bash
godot --headless --path demos/shardworks --export-release Windows /path/to/Shardworks.exe
godot --headless --path demos/shardworks --export-release Linux /path/to/Shardworks.x86_64
```

Each is one file with the game inside it.
