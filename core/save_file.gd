## Reads and writes the files that hold what the player has, so nothing in them is lost without a word. A file that
## cannot be read whole is first copied beside itself (`game-damaged-2026-12-30.json`), and an old file is replaced only
## by a new one that was written in full. No nodes/ui: the models call it, the app's first screen shows tell().
## Same file in GameMind and BoardMind.
class_name SaveFile
extends RefCounted

static var _copies := PackedStringArray()  ## copies the player has not been told about
static var _held := {}  ## files that could be neither read nor copied: nothing is saved over them
static var _failing := {}  ## files whose last save did not work
static var _warn := false  ## one of them has not been told

## The Dictionary saved as JSON in `path`, {} without one. A damaged file is kept.
static func read_json(path: String) -> Dictionary:
	return _read(path, false)

## The ConfigFile saved in `path`, empty without one. A damaged file is kept, and what could be read of it returned.
static func read_cfg(path: String) -> ConfigFile:
	return _read(path, true)

## Whether `d` has no key but `keys`: more are from a newer version, and the next save would drop them.
static func only(d: Dictionary, keys: Array) -> bool:
	return d.keys().all(func(k: Variant) -> bool: return k in keys)

## Copies the file beside itself before it is saved over; one that cannot be opened is moved there instead. A copy that
## is there already is enough. False if neither works: the file stays, and save() leaves it alone until this does.
static func keep(path: String) -> bool:
	if FileAccess.file_exists(path):
		var data: Variant = _bytes(path)
		var folder := path.get_base_dir()
		var stem := path.get_file().get_basename() + "-damaged-"
		if data != null:
			for name in DirAccess.get_files_at(folder):
				if name.begins_with(stem) and _bytes(folder.path_join(name)) == data:
					_held.erase(path)
					return true
		stem += Time.get_date_string_from_system()
		var end := "." + path.get_extension()
		var copy := folder.path_join(stem + end)
		var n := 2
		while FileAccess.file_exists(copy):
			copy = folder.path_join("%s-%d%s" % [stem, n, end])
			n += 1
		if not (DirAccess.rename_absolute(path, copy) == OK if data == null else _put(copy, data)):
			_held[path] = true
			_fail(path)
			return false
		_copies.append(copy)
	_held.erase(path)
	return true

## Saves `text`. False if it could not: the old file is then still there.
static func save(path: String, text: String) -> bool:
	if (_held.has(path) and not keep(path)) or not write(path, text):
		_fail(path)
		return false
	_failing.erase(path)
	return true

## Replaces the file by `text`, written beside it and read back first: a full disk or a kill cannot leave half a file.
static func write(path: String, text: String) -> bool:
	return _put(path + ".tmp", text.to_utf8_buffer()) and DirAccess.rename_absolute(path + ".tmp", path) == OK

## What the player has not been told yet, in one sentence; "" if there is nothing.
static func tell() -> String:
	var copies := _copies
	_copies = PackedStringArray()
	if copies.size() == 1:
		return "A saved file could not be read whole, so a copy is kept: %s in %s." % [copies[0].get_file(), _place(copies[0])]
	if copies.size() > 1:
		return "%d saved files could not be read whole, so copies with “damaged” in their names are kept in %s." % [copies.size(), _place(copies[0])]
	if _warn:
		_warn = false
		return "Nothing can be saved: the disk may be full, or a saved file is locked."
	return ""

static func _fail(path: String) -> void:
	_warn = _warn or not _failing.has(path)
	_failing[path] = true

# The folder of `path` as a player finds it.
static func _place(path: String) -> String:
	if OS.has_feature("web"):
		return "this browser"
	if OS.has_feature("mobile"):
		return "the app’s data"
	var folder := ProjectSettings.globalize_path(path.get_base_dir()).trim_suffix("/")
	var home := OS.get_environment("APPDATA" if OS.has_feature("windows") else "HOME").replace("\\", "/")
	if home != "" and folder.begins_with(home + "/"):
		folder = ("%APPDATA%" if OS.has_feature("windows") else "~") + folder.substr(home.length())
	return folder.replace("/", "\\") if OS.has_feature("windows") else folder

static func _read(path: String, cfg: bool) -> Variant:
	var data: Variant = _bytes(path)
	var found := _parse(data, cfg)
	if found[1] or path.is_empty():
		return found[0]
	# Missing, empty or damaged. A save stopped before its rename left the whole file beside it.
	var spare := _parse(_bytes(path + ".tmp"), cfg)
	if (data is PackedByteArray and data.is_empty()) or keep(path):
		if spare[1]:
			DirAccess.rename_absolute(path + ".tmp", path)
	return spare[0] if spare[1] else found[0]

# [what the bytes of a file hold, whether that is all of it]
static func _parse(data: Variant, cfg: bool) -> Array:
	var text: String = "" if data == null else data.get_string_from_utf8()
	if cfg:
		var c := ConfigFile.new()
		var loud := Engine.print_error_messages
		Engine.print_error_messages = false  # the player is told, not the log
		var read := c.parse(text) == OK
		Engine.print_error_messages = loud
		return [c, read and not c.get_sections().is_empty() and text.ends_with("\n")]  # a cut line and plain junk parse too
	var json := JSON.new()  # parse() reports bad input without logging an error
	var ok := json.parse(text) == OK and json.data is Dictionary
	return [json.data if ok else {}, ok]

# The file's bytes, null if it is missing or cannot be read to its end.
static func _bytes(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var data := file.get_buffer(file.get_length())
	return data if data.size() == file.get_length() else null

# Writes `data` and reads it back; what was not written in full is removed.
static func _put(path: String, data: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(data)
	file.close()
	if _bytes(path) == data:
		return true
	DirAccess.remove_absolute(path)
	return false
