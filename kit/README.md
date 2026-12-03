# Current Kit

Pure-GDScript add-ons for the parts every game needs and every game gets slightly wrong. No native code, so they
work on every platform Godot exports to, including the web and mobile.

Copy `addons/current_kit` into your project. The classes register themselves by `class_name`; there's no plugin
to enable.

| Class | What it does |
|---|---|
| [`SaveFile`](addons/current_kit/save/save_file.gd) | A versioned save that survives crashes, corruption and upgrades |

## SaveFile

```gdscript
var file := SaveFile.new("user://save.json", 3)          # path, current format version
file.defaults = func(): return {"xp": 0, "gold": 0, "items": []}
file.add_migration(1, func(d): d.gold = d.get("coins", 0); d.erase("coins"); return d)   # v1 -> v2
file.add_migration(2, func(d): d.items.append("map"); return d)                          # v2 -> v3

var data := file.load()       # upgraded to v3; defaults() if there is no save
data.xp += 50
file.store(data)
```

What it guarantees:

- **Atomic writes.** The new save goes to a temporary file, the previous save becomes `save.bak.json`, then the
  temporary file is moved into place. A crash at any point leaves a loadable save.
- **Corrupt saves are never lost.** An unreadable file is copied aside as `save.corrupt-<time>.json` and the
  backup is loaded instead.
- **Old saves upgrade** one version at a time through your migrations. Fields an old save lacks come from
  `defaults`.
- **Newer saves are protected.** If a player goes back to an older build, the save is copied aside first, loads
  without losing fields this build doesn't know, and keeps its version number when stored again.
- **Numbers keep their type.** JSON has one number type and Godot reads it as float. In the default `Format.JSON`,
  whole numbers come back as `int`. `Format.TYPED` stores Godot's own types (vectors, colours, packed arrays, exact
  int and float) using `JSON.from_native`.

After `load()`, `status` is `NEW`, `LOADED`, `BACKUP` or `NEWER`, and `messages` holds any warnings, ready for a
log or a "your save was restored from a backup" notice.

Rules for migrations: never edit one that has shipped; add a new version instead. A version with nothing to
change needs no step. Test each step on a real save from that version (see `tests/test_save.gd`).

## Tests

```bash
GODOT=/path/to/godot kit/tests/run.sh
```

CI runs them on Godot 4.5, 4.6 and 4.7.
