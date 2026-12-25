extends SceneTree

func _initialize() -> void:
	var svg := FileAccess.get_file_as_string("res://icon.svg")
	var square := svg.replace('rx="20"', 'rx="0"')
	# The tray is the first rect; the magnets follow it. The Android foreground is the magnets alone.
	var tray_end := svg.find("/>", svg.find('<rect width="96"')) + 2
	var square_end := square.find("/>", square.find('<rect width="96"')) + 2
	var open_end := svg.find(">", svg.find("<svg")) + 1
	var magnets := svg.substr(tray_end, svg.find("</svg>") - tray_end)
	_write(svg, "desktop", 1024)
	_save_ico(svg)
	_write(svg, "linux-256", 256)  # the Linux archive's icon, beside its .desktop file
	_write(square, "ios", 1024)
	_write(square.substr(0, square_end) + "</svg>", "android-background", 432)
	# Scale around (48, 48) in the 96-unit mark's viewBox.
	var art := svg.substr(0, open_end) + '<g transform="translate(18.24 18.24) scale(0.62)">' + magnets + "</g></svg>"
	_write(art, "android-foreground", 432)
	for side in [16, 32, 48, 180, 192, 512]:
		_write(svg, "web-%d" % side, side)
	quit()

func _write(svg: String, name: String, side: int) -> void:
	var image := Image.new()
	var result := image.load_svg_from_string(svg, side / 1024.0)
	assert(result == OK)
	if name == "ios":
		image.convert(Image.FORMAT_RGB8)  # App Store rejects an alpha channel in the 1024 icon
	result = image.save_png("res://export/icons/%s.png" % name)
	assert(result == OK)

# The Windows icon: a picture for every size Windows asks for at 100 to 250 % display scale, each drawn from the mark, so
# none is a larger one shrunk. The window takes it from project.godot, the exe from tools/windows/exe-icon.py.
func _save_ico(svg: String) -> void:
	var pictures: Array[PackedByteArray] = []
	var sizes := [16, 20, 24, 32, 40, 48, 64, 128, 256]
	for side: int in sizes:
		var image := Image.new()
		image.load_svg_from_string(svg, side / 1024.0)
		image.convert(Image.FORMAT_RGBA8)
		pictures.append(image.save_png_to_buffer())
	var file := FileAccess.open("res://icon.ico", FileAccess.WRITE)
	for value: int in [0, 1, sizes.size()]:
		file.store_16(value)
	var at := 6 + 16 * sizes.size()
	for k in sizes.size():
		for value: int in [sizes[k] % 256, sizes[k] % 256, 0, 0]:  # 0 stands for 256
			file.store_8(value)
		file.store_16(1)
		file.store_16(32)
		file.store_32(pictures[k].size())
		file.store_32(at)
		at += pictures[k].size()
	for picture in pictures:
		file.store_buffer(picture)
