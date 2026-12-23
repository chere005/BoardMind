## Write the bundled licence notices directly so the engine banner stays out of the file.
## Godot --headless --path . -s tools/notices.gd -- <output file>
extends SceneTree

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected an output file for the notices.")
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if file == null:
		push_error("Could not open the notices file.")
		quit(1)
		return
	file.store_line(Notices.text(true))
	file.flush()
	var error := file.get_error()
	file.close()
	quit(0 if error == OK else 1)
