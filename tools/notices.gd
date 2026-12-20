## Prints Godot's own, third-party and full licence notices (required in builds).
## Run at release: Godot --headless --path . -s tools/notices.gd > COPYRIGHT.txt
extends SceneTree

func _initialize() -> void:
	print(Engine.get_license_text())
	for component: Dictionary in Engine.get_copyright_info():
		print("\n== ", component["name"])
		for part: Dictionary in component["parts"]:
			print("\n".join(part["copyright"]), "\nLicense: ", part["license"])
	var licenses := Engine.get_license_info()
	for license: String in licenses:
		print("\n== ", license, "\n", licenses[license])
	print("\n== Source Sans 3\n", FileAccess.get_file_as_string("res://fonts/OFL.txt"))
	quit()
