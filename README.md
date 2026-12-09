# Ashen Court

A third-person fantasy hack-and-slash built with The Current on Godot 4.7. Hold an abandoned stone
courtyard through six waves of the risen dead.

The game is in [`game/`](game/README.md): how to play, the combat rules, and how it is tested.

## The engine is a submodule

`engine/` is The Current's repository, pinned to a commit as a git submodule. The game takes its
approved art from it: the AD-009 kit, the pilot materials, the weathered-blend shader and the
grounded-fantasy style overlay. Nothing is duplicated here. `game/content/approved/LOCK.json` pins
every file the game uses by its SHA-256 hash.

```bash
git clone --recurse-submodules <this repository>
cd ashen-court
python3 game/tools/sync_approved.py           # copy the approved art from engine/ into game/
python3 game/tools/sync_approved.py --check   # verify it against the lock and the engine's records
godot --path game                             # play (the first open imports the textures)
```

If you cloned without `--recurse-submodules`, run `git submodule update --init` first.

### Taking a newer engine

```bash
git -C engine fetch origin 3d-testing && git -C engine checkout FETCH_HEAD
python3 game/tools/sync_approved.py
git add engine game/content/approved/LOCK.json
```

The sync refuses any record that is not approved. If the art changed, the lock shows exactly which
files changed, so the update can be reviewed like any other change.

## Layout

| Path | What it is |
|---|---|
| `engine/` | The Current (submodule): engine, kit, art records and the style rule set |
| `game/` | the Godot project |
| `game/content/approved/` | approved art copied from `engine/` (ignored by Git except `LOCK.json`) |
