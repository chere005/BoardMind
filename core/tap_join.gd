## Tap to join: two iPhones held together sit down at one table. The iOS half is export/ios/tap-join.swift, which finds
## the other phone and which the app cannot call: the two meet in small files in `folder`. No nodes/ui;
## only App uses it.
class_name TapJoin
extends RefCounted

const OFFER := "tap-offer.txt"  ## the table another iPhone may join, and how many sit there
const SYNCED := "tap-sync.txt"  ## the table code both iPhones agreed on
const RECEIVED := "tap-table.txt"  ## a table code that came by AirDrop instead
const LOBBY := "- 0"  ## offered in the lobby: no table, but this phone can go to the other's

## "" where there is nothing to tap: every platform but iOS, and iPads (tests set a folder of their own).
static var folder: String = "user://" if OS.has_feature("ios") and not OS.get_model_name().begins_with("iPad") else ""

static func available() -> bool:
	return not folder.is_empty()

## Offers a table ("123456 1") or LOBBY to an iPhone held next to this one; "" offers nothing.
static func offer(what: String) -> void:
	if not available():
		return
	var path := folder.path_join(OFFER)
	if what.is_empty():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(what)

## The table code that came by AirDrop since the last call, "" if none or if what came is not one.
static func take() -> String:
	return _read(RECEIVED)

## The table code both iPhones agreed on since the last call, "" if none.
static func agreed() -> String:
	return _read(SYNCED)

static func _read(file: String) -> String:
	if not available() or not FileAccess.file_exists(folder.path_join(file)):
		return ""
	var path := folder.path_join(file)
	var code := FileAccess.get_file_as_string(path)
	DirAccess.remove_absolute(path)
	return code if code.length() == 6 and code.is_valid_int() and code.to_int() >= 100000 else ""
