extends SceneTree

func _initialize() -> void:
	var svg := FileAccess.get_file_as_string("res://icon.svg")
	var square := svg.replace('rx="20"', 'rx="0"')
	_write(svg, "desktop", 1024)
	_write(square, "ios", 1024)
	_write(square.split("<g>")[0] + "</svg>", "android-background", 432)
	var art := '<g transform="translate(18.24 18.24) scale(0.62)">' + svg.split("<g>")[1]
	_write(svg.split("<rect")[0] + art, "android-foreground", 432)
	for side in [16, 32, 48, 180, 192, 512]:
		_write(svg, "web-%d" % side, side)
	quit()

func _write(svg: String, name: String, side: int) -> void:
	var image := Image.new()
	var result := image.load_svg_from_string(svg, side / 1024.0)
	assert(result == OK)
	result = image.save_png("res://export/icons/%s.png" % name)
	assert(result == OK)
