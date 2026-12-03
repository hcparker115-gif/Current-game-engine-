## A versioned save file that survives crashes, corruption and upgrades.
##
## [codeblock]
## var file := SaveFile.new("user://save.json", 3)
## file.defaults = func(): return {"xp": 0, "inventory": []}
## file.add_migration(1, func(d): d.gold = d.get("coins", 0); return d)   # v1 -> v2
## file.add_migration(2, func(d): d.erase("coins"); return d)            # v2 -> v3
##
## var data := file.load()   # the save, upgraded; or defaults() when there is none
## data.xp += 50
## file.store(data)
## [/codeblock]
##
## What it guarantees:
## - [b]Writes are atomic.[/b] The new save is written to a temporary file, the old
##   one becomes the backup, then the temporary file is moved into place. A crash
##   or power cut at any point leaves a loadable save.
## - [b]A corrupt save is never lost or overwritten.[/b] It is copied aside as
##   [code]<name>.corrupt-<time>.json[/code] and the backup is loaded instead.
## - [b]Old saves are upgraded[/b] one version at a time by the migrations you add.
##   Fields missing from an old save are filled from [member defaults].
## - [b]A save from a newer version of the game[/b] (a player went back a version) is
##   copied aside before anything touches it, and loads without losing the fields
##   this version doesn't know. Its version number is kept, so storing it again
##   never marks it as older than it is.
##
## [member status] and [member messages] say what happened on the last load.
class_name SaveFile
extends RefCounted

enum Status {
	NONE,      ## No load yet.
	NEW,       ## No save existed; [method load] returned [member defaults].
	LOADED,    ## The save loaded (and was upgraded if it was older).
	BACKUP,    ## The save was unreadable; the backup loaded instead.
	NEWER,     ## The save is from a newer version; it loaded and a copy was kept.
}

enum Format {
	JSON,   ## Plain JSON that any tool can read. Whole numbers load as int.
	TYPED,  ## Godot's typed JSON ([method JSON.from_native]): keeps Vector2, Color, int vs float and the rest exactly.
}

## Where the save lives. The backup sits beside it as [code]<name>.bak.<ext>[/code].
var path: String
## The current format version. Stored in every save under [member version_key].
var version: int
## The key that holds the version number in the saved dictionary.
var version_key := "v"
## The version to assume for a save that has no version key.
var unversioned := 1
## How the file is written. Change it only together with a migration path for existing files.
var format := Format.JSON
## Returns a fresh save. Loaded saves are laid over it (top-level keys), so
## fields added in a new version appear with their default values.
var defaults: Callable = func() -> Dictionary: return {}

## What the last [method load] did.
var status := Status.NONE
## Warnings from the last [method load] or [method store], for a log or a support report.
var messages: PackedStringArray = []

var _migrations := {}


func _init(save_path: String, format_version: int = 1) -> void:
	path = save_path
	version = format_version


## Adds the step that upgrades a save from [param from_version] to the next
## version. [param step] takes the save's dictionary and returns it upgraded. A
## version with no step needs no changes.
func add_migration(from_version: int, step: Callable) -> SaveFile:
	_migrations[from_version] = step
	return self


func backup_path() -> String:
	return "%s.bak.%s" % [path.get_basename(), path.get_extension() if path.get_extension() != "" else "json"]


## True if there is a save or a backup to load.
func exists() -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(backup_path())


## Loads the save, upgrading it to [member version]. Returns [member defaults]
## when there is no usable save; [member status] tells the cases apart.
func load() -> Dictionary:
	messages = []
	var tried_main := false
	for p in [path, backup_path()]:
		if not FileAccess.file_exists(p):
			continue
		var text := FileAccess.get_file_as_string(p)
		var d = _decode(text)
		if typeof(d) != TYPE_DICTIONARY:
			var kept := _keep_copy(text, "corrupt")
			_warn("Save %s is unreadable; kept a copy as %s and tried the backup." % [p, kept])
			tried_main = true
			continue
		var v := int(d.get(version_key, unversioned))
		status = Status.BACKUP if tried_main or p != path else Status.LOADED
		if v > version:
			var kept := _keep_copy(text, "from-v%d" % v)
			_warn("Save %s is from a newer version (v%d, this is v%d); kept a copy as %s." % [p, v, version, kept])
			status = Status.NEWER
		var out := _fresh()
		out.merge(migrate(d), true)
		out[version_key] = maxi(v, version)
		return out
	status = Status.NEW
	return _fresh()


## Upgrades [param data] one version at a time to [member version], without
## touching the file. Useful for tests and for saves that arrive another way.
func migrate(data: Dictionary) -> Dictionary:
	var v := int(data.get(version_key, unversioned))
	while v < version:
		if _migrations.has(v):
			var next = _migrations[v].call(data)
			if typeof(next) != TYPE_DICTIONARY:
				push_error("SaveFile: the migration from v%d returned %s, not a Dictionary; the save was not upgraded past v%d." % [v, type_string(typeof(next)), v])
				return data
			data = next
		v += 1
		data[version_key] = v
	return data


## Writes [param data] atomically, keeping the previous save as the backup.
func store(data: Dictionary) -> Error:
	var out := data.duplicate()
	out[version_key] = maxi(int(data.get(version_key, version)), version)
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		var e := FileAccess.get_open_error()
		push_error("SaveFile: could not write %s (%s)." % [tmp, error_string(e)])
		return e
	f.store_string(_encode(out))
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, backup_path())
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_error("SaveFile: could not replace %s (%s); the previous save is in %s." % [path, error_string(err), backup_path()])
	return err


## Deletes the save and its backup. Copies kept aside are left alone.
func erase() -> void:
	for p in [path, backup_path(), path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _fresh() -> Dictionary:
	var d = defaults.call()
	if typeof(d) != TYPE_DICTIONARY:
		push_error("SaveFile: defaults() must return a Dictionary.")
		d = {}
	d[version_key] = version
	return d


func _encode(d: Dictionary) -> String:
	if format == Format.TYPED:
		return JSON.stringify(JSON.from_native(d), "\t")
	return JSON.stringify(d)


func _decode(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	if format == Format.TYPED:
		return JSON.to_native(json.data)
	return _whole_numbers_to_int(json.data)


# JSON has one number type and Godot parses it as float; give whole numbers back
# as int, so counts, ids and seeds keep their type across a save.
static func _whole_numbers_to_int(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			if is_finite(v) and v == floorf(v) and absf(v) <= 9007199254740992.0:
				return int(v)
		TYPE_DICTIONARY:
			for k in v:
				v[k] = _whole_numbers_to_int(v[k])
		TYPE_ARRAY:
			for i in v.size():
				v[i] = _whole_numbers_to_int(v[i])
	return v


func _keep_copy(text: String, why: String) -> String:
	var base := "%s.%s-%d" % [path.get_basename(), why, int(Time.get_unix_time_from_system())]
	var p := base + ".json"
	var n := 2
	while FileAccess.file_exists(p):
		p = "%s-%d.json" % [base, n]
		n += 1
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(text)
	return p


func _warn(m: String) -> void:
	messages.append(m)
	push_warning(m)
