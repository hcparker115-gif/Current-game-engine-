# SaveFile tests: fresh saves, migrations, atomic writes with a backup, corrupt
# and newer-version files, both formats. Run (after copying ../addons here):
#   godot --headless --path kit/tests -s test_save.gd
extends SceneTree

const DIR := "user://save_test"
var fails := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("  FAIL " + what)


func write(p: String, text: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func read_json(p: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(p))


func kept(prefix: String) -> Array:
	return Array(DirAccess.get_files_at(DIR)).filter(func(n): return n.begins_with(prefix))


func clean() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + f)


func make() -> SaveFile:
	var s := SaveFile.new(DIR + "/game.json", 3)
	s.defaults = func(): return {"xp": 0, "gold": 0, "items": []}
	s.add_migration(1, func(d):
		d.gold = d.get("coins", 0)
		d.erase("coins")
		return d)
	s.add_migration(2, func(d):
		d.items = d.get("items", []) + ["map"]
		return d)
	return s


func _initialize() -> void:
	clean()
	var s := make()

	# No save yet.
	check(not s.exists(), "no save at first")
	var d := s.load()
	check(s.status == SaveFile.Status.NEW, "status NEW without a file")
	check(d == {"xp": 0, "gold": 0, "items": [], "v": 3}, "defaults returned, with the version: %s" % d)

	# Store, then load again: ints stay ints in plain JSON.
	d.xp = 120
	d.items = [1, 2.5]
	check(s.store(d) == OK, "store returns OK")
	check(s.exists(), "save exists after store")
	d = s.load()
	check(s.status == SaveFile.Status.LOADED, "status LOADED")
	check(typeof(d.xp) == TYPE_INT and d.xp == 120, "whole numbers load as int")
	check(typeof(d.items[1]) == TYPE_FLOAT and d.items[1] == 2.5, "fractions stay float")
	check(not FileAccess.file_exists(s.path + ".tmp"), "no temp file left")

	# Second store keeps the first as the backup.
	d.xp = 200
	s.store(d)
	check(int(read_json(s.path).xp) == 200, "new save written")
	check(int(read_json(s.backup_path()).xp) == 120, "previous save kept as backup")
	check(s.backup_path() == DIR + "/game.bak.json", "backup path beside the save")

	# Migration chain from an unversioned (v1) save.
	write(s.path, JSON.stringify({"xp": 5, "coins": 40}))
	d = s.load()
	check(d.v == 3, "v1 save upgraded to v3")
	check(d.gold == 40 and not d.has("coins"), "v1 -> v2 migration ran")
	check(d.items == ["map"], "v2 -> v3 migration ran")
	check(s.status == SaveFile.Status.LOADED, "upgraded save has status LOADED")

	# A v2 save runs only the second step; missing fields come from defaults.
	write(s.path, JSON.stringify({"v": 2, "gold": 7}))
	d = s.load()
	check(d.gold == 7 and d.items == ["map"] and d.xp == 0, "v2 save: second step only, xp from defaults")

	# migrate() works without a file, and a bad step stops safely.
	check(s.migrate({"v": 1, "coins": 3}).gold == 3, "migrate() on a dictionary")
	var bad := SaveFile.new(DIR + "/bad.json", 2)
	bad.add_migration(1, func(_d): return null)
	var m := bad.migrate({"v": 1, "keep": true})
	check(m.get("keep") == true and m.v == 1, "a migration that returns null leaves the save at its version")

	# Corrupt save: copy kept, backup loaded.
	s.store({"xp": 77})
	s.store({"xp": 78})
	write(s.path, "{ not json")
	d = s.load()
	check(s.status == SaveFile.Status.BACKUP, "status BACKUP for a corrupt save")
	check(d.xp == 77, "corrupt save falls back to the backup")
	check(kept("game.corrupt-").size() == 1, "corrupt save kept aside")
	check(s.messages.size() == 1 and "unreadable" in s.messages[0], "message explains the corrupt save")

	# Both unreadable: defaults, nothing lost.
	write(s.backup_path(), "also bad")
	write(s.path, "bad")
	d = s.load()
	check(s.status == SaveFile.Status.NEW and d.xp == 0, "both unreadable: defaults")
	check(kept("game.corrupt-").size() == 3, "every unreadable file kept, none overwritten")

	# Newer version: copied aside, unknown fields kept, version not lowered.
	write(s.path, JSON.stringify({"v": 9, "xp": 5, "future": "x"}))
	d = s.load()
	check(s.status == SaveFile.Status.NEWER, "status NEWER")
	check(d.v == 9 and d.future == "x", "newer save keeps its version and unknown fields")
	check(kept("game.from-v9-").size() == 1, "newer save copied aside")
	s.store(d)
	check(int(read_json(s.path).v) == 9, "storing it again keeps v9")

	# Typed format keeps Godot types.
	var t := SaveFile.new(DIR + "/typed.json", 1)
	t.format = SaveFile.Format.TYPED
	t.store({"pos": Vector2(1.5, -2), "tint": Color(1, 0, 0.5), "n": 3, "f": 3.0, "ids": PackedInt32Array([4, 5])})
	d = t.load()
	check(d.pos == Vector2(1.5, -2) and d.tint == Color(1, 0, 0.5), "typed: vectors and colours survive")
	check(typeof(d.n) == TYPE_INT and typeof(d.f) == TYPE_FLOAT, "typed: int and float kept apart")
	check(d.ids == PackedInt32Array([4, 5]), "typed: packed arrays survive")

	# A save in a folder that does not exist yet.
	var nested := SaveFile.new(DIR + "/slots/slot1.json")
	check(nested.store({"a": 1}) == OK and nested.load().a == 1, "store creates the folder")

	# erase()
	s.erase()
	check(not s.exists(), "erase removes save and backup")

	print("%d checks, %d failed" % [checks, fails])
	print("SAVE TESTS OK" if fails == 0 else "SAVE TESTS FAILED")
	quit(1 if fails else 0)
