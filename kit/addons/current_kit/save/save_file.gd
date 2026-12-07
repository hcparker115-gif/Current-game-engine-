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
## - [b]A damaged save is caught, not loaded.[/b] Every save ends with a SHA-256 of its
##   contents ([code]"_sha256"[/code], the last key, so the file stays plain JSON). A save
##   that is not valid JSON, or whose checksum does not match (a flipped bit, a half-synced
##   cloud copy), is treated as corrupt. To edit a save by hand, delete the
##   [code]"_sha256"[/code] key: a save without one loads unchecked.
## - [b]A corrupt save is never lost or overwritten.[/b] It is copied aside as
##   [code]<name>.corrupt-<time>-<hash>.json[/code] and the backup is loaded instead. The
##   same bad file is copied once, however often it is loaded, and only the newest
##   [member max_kept_copies] copies of each kind are kept.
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
## Emitted when a [method store_async] finishes, with its result.
signal stored(err: Error)

## The current format version. Stored in every save under [member version_key].
var version: int
## The key that holds the version number in the saved dictionary.
var version_key := "v"
## The version to assume for a save that has no version key.
var unversioned := 1
## How the file is written. Change it only together with a migration path for existing files.
var format := Format.JSON
## Write a checksum into each save and check it on load. Off: saves are written without
## one, and checksums found in old saves are still checked.
var checksum := true
## How many copies of corrupt (or newer-version) saves to keep beside the save, per kind;
## older copies are deleted. At least 1.
var max_kept_copies := 5
## Returns a fresh save. Loaded saves are laid over it (top-level keys), so
## fields added in a new version appear with their default values.
var defaults: Callable = func() -> Dictionary: return {}

## What the last [method load] did.
var status := Status.NONE
## Warnings from the last [method load] or [method store], for a log or a support report.
var messages: PackedStringArray = []

var _migrations := {}
var _why := ""            # why the last _decode refused a file
var _writing := false     # a store_async is running
var _queued = null        # the newest store_async data waiting behind the running one
var _task := -1           # the running store_async's WorkerThreadPool task
var _alive: SaveFile      # holds this object while a write runs, so it is not freed under the thread

const CHECK_KEY := "_sha256"
const _MARK := ",\"" + CHECK_KEY + "\":\""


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
	_wait_async()
	messages = []
	var tried_main := false
	for p in [path, backup_path()]:
		if not FileAccess.file_exists(p):
			continue
		var text := FileAccess.get_file_as_string(p)
		var d = _decode(text)
		if typeof(d) != TYPE_DICTIONARY:
			var kept := _keep_copy(text, "corrupt")
			_warn("Save %s is unreadable (%s); kept a copy as %s and tried the backup." % [p, _why, kept])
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
	_queued = null  # this store is newer than anything queued
	_wait_async()
	return _write(_encode(_prepared(data)))


## Like [method store], but encodes and writes on a worker thread; the main thread only
## copies [param data] (about a third of the cost of [method store] for large saves).
## Emits [signal stored] when done. Stores issued while one is running are coalesced:
## only the newest is written after it, so the file always ends up with the latest data.
func store_async(data: Dictionary) -> void:
	var copy := _prepared(data).duplicate(true)
	if _writing:
		_queued = copy
		return
	_writing = true
	_alive = self
	_task = WorkerThreadPool.add_task(_store_worker.bind(copy))


## True while a [method store_async] is writing.
func is_storing() -> bool:
	return _writing


func _store_worker(d: Dictionary) -> void:
	var err := _write(_encode(d))
	_finish_async.call_deferred(err)


func _finish_async(err: Error) -> void:
	if _task < 0:
		stored.emit(err)  # a store() or load() already waited for this write and closed it
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _queued != null:
		var next: Dictionary = _queued
		_queued = null
		_task = WorkerThreadPool.add_task(_store_worker.bind(next))
		stored.emit(err)
		return
	_writing = false
	stored.emit(err)
	_alive = null


## Blocks until a running store_async has written its file (store() and load() must not
## race it on the same files). A queued store is written by the caller's own store.
func _wait_async() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_writing = false
	_alive = null


func _prepared(data: Dictionary) -> Dictionary:
	var out := data.duplicate()
	out[version_key] = maxi(int(data.get(version_key, version)), version)
	return out


func _write(text: String) -> Error:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		var e := FileAccess.get_open_error()
		push_error("SaveFile: could not write %s (%s)." % [tmp, error_string(e)])
		return e
	f.store_string(text)
	var werr := f.get_error()
	f.close()
	if werr != OK:
		# A full disk: keep the current save untouched rather than replace it with a stub.
		DirAccess.remove_absolute(tmp)
		push_error("SaveFile: writing %s failed (%s); the save was not changed." % [tmp, error_string(werr)])
		return werr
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
	var body: String
	if format == Format.TYPED:
		body = JSON.stringify(JSON.from_native(d), "\t")
	else:
		body = JSON.stringify(d)
	if not checksum:
		return body
	# The checksum goes in as the last key, so the file is still one JSON object. It covers
	# the text before it: _decode cuts it off and hashes what is left.
	return body.substr(0, body.length() - 1) + _MARK + body.sha256_text() + "\"}"


func _decode(text: String) -> Variant:
	_why = "not valid JSON"
	text = text.strip_edges(false, true)
	var at := text.rfind(_MARK)
	if at >= 0 and text.length() == at + _MARK.length() + 66 and text.ends_with("\"}"):
		var body := text.substr(0, at) + "}"
		if body.sha256_text() != text.substr(at + _MARK.length(), 64):
			_why = "its checksum does not match its contents"
			return null
		text = body
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY:
		_why = "not a JSON object"
		return null
	data.erase(CHECK_KEY)  # a hand-edited save may keep the key in another place
	if format == Format.TYPED:
		return JSON.to_native(data)
	_whole_numbers_to_int(data)
	return data


# JSON has one number type and Godot parses it as float; give whole numbers back
# as int, so counts, ids and seeds keep their type across a save.
static func _whole_numbers_to_int(v: Variant) -> Variant:
	# Leaves are converted in the loops (a call per number was most of the load time).
	match typeof(v):
		TYPE_FLOAT:
			if is_finite(v) and v == floorf(v) and absf(v) <= 9007199254740992.0:
				return int(v)
		TYPE_DICTIONARY:
			for k in v:
				var x = v[k]
				match typeof(x):
					TYPE_FLOAT:
						if x == floorf(x) and absf(x) <= 9007199254740992.0:
							v[k] = int(x)
					TYPE_DICTIONARY, TYPE_ARRAY:
						_whole_numbers_to_int(x)
		TYPE_ARRAY:
			for i in v.size():
				var x = v[i]
				match typeof(x):
					TYPE_FLOAT:
						if x == floorf(x) and absf(x) <= 9007199254740992.0:
							v[i] = int(x)
					TYPE_DICTIONARY, TYPE_ARRAY:
						_whole_numbers_to_int(x)
	return v


func _keep_copy(text: String, why: String) -> String:
	var dir := path.get_base_dir()
	var prefix := "%s.%s-" % [path.get_file().get_basename(), why]
	var tag := "-%s.json" % text.sha256_text().substr(0, 12)
	var mine: Array[String] = []
	for n in DirAccess.get_files_at(dir):
		if n.begins_with(prefix):
			if n.ends_with(tag):
				return dir.path_join(n)  # this very file is already kept
			mine.append(n)
	var p := dir.path_join("%s%d%s" % [prefix, int(Time.get_unix_time_from_system()), tag])
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()
	# keep the newest max_kept_copies (this one included)
	mine.sort_custom(func(a, b): return FileAccess.get_modified_time(dir.path_join(a)) < FileAccess.get_modified_time(dir.path_join(b)) \
		or (FileAccess.get_modified_time(dir.path_join(a)) == FileAccess.get_modified_time(dir.path_join(b)) and a < b))
	for k in maxi(mine.size() + 1 - maxi(max_kept_copies, 1), 0):
		DirAccess.remove_absolute(dir.path_join(mine[k]))
	return p


func _warn(m: String) -> void:
	messages.append(m)
	push_warning(m)
