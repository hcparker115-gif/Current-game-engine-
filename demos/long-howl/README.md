# Long Howl

*One night in a fracturing district of the Sentinel Verse.*

The Hive is coming up through fractures in the street. Hundreds of people are hiding in their homes, too
afraid to move. Mia is a Sentinel. She can raise hard-light gates, howl the hidden out of their houses, and cut
the Hive down with her Beacon lance. Anyone the Hive catches rises as Hive. Fifty-five seconds in, the Apex
tears free of a fracture: a Hive body carrying every strain, which smashes open the fullest houses and hunts
down whoever wounds it. At dawn, everyone who made it through a gate is saved.

![Mia howls a block empty and the people run for her gates while the lance cuts down the Hive](screenshots/howl.png)

| | |
|---|---|
| ![The Apex charges Mia](screenshots/apex.png) | ![The district falls: the night's report](screenshots/night-falls.png) |

**This is a showcase of The Current, and it was built through Current AI.** Claude wrote every script, built
the scene, set the input map, ran the game and playtested it through Current AI's MCP tools inside a live Godot
editor. It never edited the project's files by hand. The game itself runs on all three parts of The Current:

| Part | What it does in Long Howl |
|---|---|
| **Current Native** `CrowdSim` | Every person and every Hive body: flow-field pathing through the streets, people fleeing to the nearest gate, the Hive hunting people and breaking down doors, the howl's shove and slow, lance hits along a segment. |
| **Current Kit** behaviour trees | The Apex's mind: charge Mia if she is close, roar a pack of runners out of the ground, hunt whoever wounded it, otherwise stalk the fullest house. |
| **Current Kit** `SaveFile` | Your best night (most saved, and on which night seed). |
| **Current AI** | How it was made, and how it is tested: two saved playtests replay a night and check it still plays. |

## Play

Build Current Native once (`cd native && ./bootstrap.sh && scons -j4`), then open this folder in Godot 4.5 or
later. The `addons/` folder links to the three add-ons in this repository.

| Input | Action |
|---|---|
| WASD or arrows | move Mia |
| Left click on a street | raise a hard-light gate (three at most; the oldest fades) |
| Space | howl: everyone hiding near Mia comes out and runs for a gate |
| Right click or F | Beacon lance |
| R | a new night |

People only run if there is somewhere to run to, so raise a gate first. With no gate standing, the Hive comes
for Mia herself.

## How the AI built it

Every call the AI made was logged. Over the build it made 63 tool calls through Current AI:

| Tool | Calls | What for |
|---|---|---|
| `script_write`, `script_check`, `script_read` | 21 | the four scripts (742 lines), each compile-checked before it was written |
| `scene_create`, `scene_open`, `edit`, `scene_save` | 8 | the scene tree in one atomic batch, then the HUD's backing strip and the end-of-night shade |
| `project` | 3 | window, renderer, the input map, the main scene |
| `run`, `game`, `logs`, `stop`, `api` | 13 | running the game, reading its state live, reading its output, checking an API |
| `playtest` | 18 | 1,405 scripted steps (whole nights played, screenshots, frame-time budgets), then replays of the two saved scenarios |

Eight calls failed and were corrected, mostly compile errors the AI's own compile check refused before anything
was written.

### What the playtests found

The AI played the game through `playtest`, read the results, and changed the game. Each of these came out of a
playtest, not out of reading the code:

- **Mia died 26 seconds into a night** when she stood still: a pack of eight Hive kills a 100 HP Mia in two
  seconds. She now has 180 HP, regenerates faster, and her hard-light skin turns half of every blow.
- **People came out but couldn't get in.** 389 people answered the howl and only 114 were saved, because the
  Hive broke all three gates and left nowhere to run. Gates are now twice as strong. With that and a Mia who
  fights back, the same route saves 293 by mid-night.
- **The lance couldn't fire at point blank.** When the Apex stood on top of Mia, `lance()` refused to fire
  (it ignored aiming at Mia's own position), so she could not fight back while it mauled her. It now keeps the
  last aim direction.
- **The Apex lost interest.** After a charge it went back to smashing houses, so a Mia who stood her ground and
  fired lost it. The behaviour tree gained a branch: wound it and it hunts you, circling at arm's length between
  charges instead of standing on her.
- **The HUD hid the game.** A fracture opened under the title and the top row of houses sat behind the stats.
  The city now starts below a backing strip, and the night's report has a shade behind it.

### What it found in The Current

Building a real game also turned up three bugs in Current AI itself. Each one is fixed and has an end-to-end
test:

- Rewriting a script that declares a `class_name` failed its compile check with "hides a global script class".
  The check compiles a private copy, and that copy collided with the class the script had already registered.
  The first fix, giving the copy the file's path, was caught by the end-to-end suite corrupting the editor's
  cached copy of the script. The check now blanks that one statement in its copy instead.
- `logs` returned invalid JSON when the game printed coloured output, because ANSI escape codes and other
  control characters went into the reply raw. They are now escaped in the reply and in the tool result inside it.
- Enabling the plugin by editing `project.godot` (as the AI did) never registered the runtime autoload, so `run`
  could start the game but not connect to it. The plugin now registers the autoload when it is missing.

## Tests

`tests/playtests/` holds two saved scenarios:

- **`night.json`** (131 steps) replays night #7. It raises three gates, walks Mia to four stops, howls and fires
  the lance at each, then checks five things: the howl called at least 120 people out, at least 100 reached a
  gate, Mia is still standing, the lance destroyed at least 25 Hive, and frame time stayed in budget.
- **`apex.json`** (94 steps) wakes the Apex and checks it stalks a house, picks *charge* when Mia is close and
  hits her, and can be brought down by the lance while Mia survives.

With the project open in the editor and Current AI running, ask your agent to run them, or from Python:

```python
from current_ai import CurrentAI        # ai/clients/current_ai.py
ai = CurrentAI("demos/long-howl")
print(ai.call("playtest", file="res://tests/playtests/night.json")["summary"])
```

`Night.restart(seed)` starts a repeatable night, and `Night.state()` returns a snapshot of the night (saved, lost,
hiding, Hive count, gates, Mia's health and the crowd checksum) for live inspection.
