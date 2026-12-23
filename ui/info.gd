## The ⓘ screen, drawn over the lobby with App's fonts and colours (GameMind's licences_screen.gd is its model). Info opens first; in the Mac and Windows apps its first button checks for updates (updater.gd). Attribution reveals the licence notices (Notices.text(): Godot's, its components', the font's), read-only, in a scrolling list.
## Built the first time it is shown (the text is long). Scrolls by touch drag, wheel, Up/Down, PageUp/PageDown, Home/End.
## Emits back_pressed (button or Escape).
extends Control

signal back_pressed

const _BACK := "‹ Lobby"
const _LINKS := ["https://seancheren.com/support/", "https://seancheren.com/privacy/"]
const _ACTIONS := ["Support", "Privacy", "Attribution"]  ## after the update button, when there is one
const _CHUNK := 60  ## lines per Label

const _TYPE := {&"small": 15.0, &"label": 18.0, &"heading": 23.0}  ## text sizes, in App's u

@onready var app: Control = get_parent()  ## its colours, fonts, usable area and scale
var open_link: Callable = OS.shell_open
var updater: Control:  ## App sets it
	set(value):
		updater = value
		if updater != null and not updater.refreshed.is_connected(_updated):
			updater.refreshed.connect(_updated)
var _asked := false  ## the update button was pressed since the screen opened
var _reading := false
var _focus := -1
var _scroll := ScrollContainer.new()
var _column := VBoxContainer.new()
var _labels: Array[Label] = []
var _built := false
var _styled := Color.TRANSPARENT

func _ready() -> void:
	add_child(_scroll)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var margin := MarginContainer.new()
	margin.name = "Margin"
	_scroll.add_child(margin)
	margin.add_child(_column)
	_column.add_theme_constant_override("separation", 0)
	resized.connect(_layout)
	_layout()
	if visible:
		_set_reading(false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready() and visible:
		_focus = -1
		_asked = false
		_set_reading(false)

func _updated() -> void:
	_layout()
	queue_redraw()

## The buttons, top to bottom: "update" (the update button), then _ACTIONS.
func actions() -> Array:
	return (["update"] if updater != null and updater.has_button() else []) + _ACTIONS

func _set_reading(active: bool) -> void:
	_reading = active
	_scroll.visible = active
	if active:
		_build()
		_scroll.scroll_vertical = 0
	queue_redraw()

func _back() -> void:
	if _reading:
		_set_reading(false)
	else:
		back_pressed.emit()

func _choose(index: int) -> void:
	var id: String = actions()[index] if index >= 0 else ""
	if id == "update":
		_asked = true
		updater.press_button()
		queue_redraw()
	elif id == "Attribution":
		_set_reading(true)
	elif id != "":
		open_link.call(_LINKS[_ACTIONS.find(id)])

func action_rect(index: int) -> Rect2:
	var px := _px(&"label")
	var body := body_rect()
	var w := minf(19.0 * px, body.size.x * 0.88)
	var h := clampf(body.size.y * 0.134, 2.25 * px, 3.1 * px)
	var pitch := h * 1.19
	var center := body.get_center() + Vector2.DOWN * ((index - (actions().size() - 1) / 2.0) * pitch + 0.35 * h)
	return Rect2(center - Vector2(w, h) * 0.5, Vector2(w, h))

func _index(at: Vector2) -> int:
	for i in actions().size():
		if action_rect(i).has_point(at):
			return i
	return -1

func _menu() -> void:
	var first := action_rect(0)
	var h := first.size.y
	var ink: Color = app.colors.link
	var title := Vector2(first.get_center().x, first.position.y - h * 0.95)
	_say(title, "BoardMind", 0.58 * h, app.colors["heading-1"], first.size.x, app.heading)
	_say(title + Vector2.DOWN * h * 0.51, "Version " + UpdateCheck.running_version(), 0.29 * h, app.colors["text-muted"], first.size.x, app.font)
	var list := actions()
	for i in list.size():
		var id: String = list[i]
		var r := action_rect(i)
		app._box(r, app.colors.key_down if i == _focus else app.colors.key, h / 2, ink if i == _focus else Color.TRANSPARENT, self, h * 0.09)
		var y := r.get_center().y
		var label: String = updater.button_label(_asked) if id == "update" else id
		_say(Vector2(r.position.x + h * 0.5, y), label, _px(&"label"), app.colors.text, r.size.x - h * 1.5, app.bold, -1)
		var c := Vector2(r.end.x - h * 0.57, y)
		var d := h * 0.11
		var stroke := maxf(1.5, h * 0.04)
		if id == "update":  # a down arrow
			draw_line(c - Vector2(0, 1.4 * d), c + Vector2(0, 1.2 * d), ink, stroke, true)
			draw_polyline(PackedVector2Array([c + Vector2(-d, 0.2 * d), c + Vector2(0, 1.2 * d), c + Vector2(d, 0.2 * d)]), ink, stroke, true)
		elif id != "Attribution":
			draw_line(c + Vector2(-d, d), c + Vector2(d, -d), ink, stroke, true)
			draw_polyline(PackedVector2Array([c - Vector2(d, d), c + Vector2(d, -d), c + Vector2(d, d)]), ink, stroke, true)
		else:
			draw_polyline(PackedVector2Array([c + Vector2(-0.5 * d, -d), c + Vector2(0.5 * d, 0), c + Vector2(-0.5 * d, d)]), ink, stroke, true)

func _build() -> void:
	if _built:
		return
	_built = true
	var lines := reflow(Notices.text()).split("\n")
	for start in range(0, lines.size(), _CHUNK):
		var label := Label.new()
		label.text = "\n".join(lines.slice(start, start + _CHUNK))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_column.add_child(label)
		_labels.append(label)
	_styled = Color.TRANSPARENT
	_layout()
	queue_redraw()

## The notices with their hard-wrapped sentences joined, so the label wraps them to the window: a line joins the one
## before when it continues a sentence (starts in lower case, or follows a comma or a dangling OR/AND/OF/...).
static func reflow(text: String) -> String:
	var out := PackedStringArray()
	for line in text.split("\n"):
		var t := line.strip_edges()
		if not out.is_empty() and t != "" and out[-1] != "" and _continues(out[-1], t):
			out[-1] += " " + t
		else:
			out.append(t)
	return "\n".join(out)

static func _continues(prev: String, line: String) -> bool:
	if line.begins_with("==") or line.begins_with("Copyright") or line.begins_with("License:"):
		return false
	var first := line.unicode_at(0)
	if first >= 97 and first <= 122:
		return true
	if prev.ends_with(","):
		return true
	for w in [" OR", " AND", " OF", " THE", " IN", " FOR", " NO", " TO", " ANY", " A", " BY", " ON"]:
		if prev.ends_with(w):
			return true
	return false

## The usable part of the window: App's, clear of a phone's notch and home bar.
func area() -> Rect2:
	return app.usable()

## Pixel size of `role`.
func _px(role: StringName) -> float:
	var a := area().size
	var fit := minf(a.x / 330, a.y / 330)
	return _TYPE[role] * minf(fit, maxf(minf(a.x / 390, a.y / 660), app._points()))

## One line centred on `at` (align -1: starting there), shrunk to fit `width`.
func _say(at: Vector2, label: String, px: float, ink: Color, width: float, face: Font, align := 0) -> void:
	var n := maxi(1, roundi(px))
	var w := face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	if w > width:
		n = maxi(1, floori(n * width / w))
		w = face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	draw_string(face, Vector2(at.x - w * (align + 1) * 0.5, at.y + (face.get_ascent(n) - face.get_descent(n)) * 0.5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, n, ink)

func back_rect() -> Rect2:
	var px := _px(&"label")
	var h := 2.5 * px
	return Rect2(area().position.x, area().position.y, app.font.get_string_size(_back_label(), HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(px)).x + 1.2 * px, h)

func _back_label() -> String:
	return "‹ Info" if _reading else _BACK

## The area under the bar (and above the update bar, while that shows): the buttons, or the list that scrolls.
func body_rect() -> Rect2:
	var a := area()
	var top := back_rect().end.y
	var end := minf(a.end.y, size.y - (updater.bar_room() if updater != null else 0.0))
	return Rect2(a.position.x, top, a.size.x, maxf(0.0, end - top))

func _layout() -> void:
	var body := body_rect()
	_scroll.position = body.position
	_scroll.size = body.size
	var pad := _px(&"small")
	var margin: MarginContainer = _scroll.get_node("Margin")
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, roundi(pad))
	var width := maxf(1.0, body.size.x - 2 * pad - 12)  # 12: room for the scroll bar
	var font := roundi(_px(&"small"))
	for label in _labels:
		label.custom_minimum_size.x = width
		label.add_theme_font_size_override("font_size", font)
		label.add_theme_font_override("font", app.font)

## How far the list is scrolled, in pixels.
func scrolled() -> int:
	return _scroll.scroll_vertical

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), app.colors.background)
	if app.rounds is Array:  # the check: the lobby under this screen is not on show
		app.rounds.append({"item": self, "rect": Rect2(Vector2.ZERO, size), "r": 0.0, "stroke": 0.0, "stroke_color": Color.TRANSPARENT, "shadow": 0.0, "stack": get_stack()})
	var bar := back_rect().end.y
	var px := _px(&"label")
	_say(back_rect().get_center(), _back_label(), px, app.colors.link, INF, app.font)
	if not _reading:
		_menu()
		return
	var room := size.x - 2 * back_rect().end.x
	_say(Vector2(area().get_center().x, back_rect().get_center().y), "Attribution", _px(&"heading"), app.colors["heading-1"], maxf(room, 0.3 * size.x), app.heading)
	draw_line(Vector2(0, bar), Vector2(size.x, bar), app.colors.border)
	var ink: Color = app.colors.text.lerp(app.colors.background, 0.15)
	if _styled != ink:
		_styled = ink
		for label in _labels:
			label.add_theme_color_override("font_color", ink)

func _gui_input(event: InputEvent) -> void:
	if not _reading and event is InputEventMouseMotion:
		_focus = _index(event.position)
		queue_redraw()
	var b := event as InputEventMouseButton
	if b != null and b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
		if back_rect().has_point(b.position):
			_back()
		elif not _reading:
			_choose(_index(b.position))

func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not is_visible_in_tree() or not k.pressed or k.alt_pressed or k.is_command_or_control_pressed():
		return
	if k.keycode == KEY_ESCAPE:
		if not k.echo:
			_back()
		return
	if not _reading:
		match k.keycode:
			KEY_UP: _focus = actions().size() - 1 if _focus <= 0 else _focus - 1
			KEY_DOWN: _focus = (_focus + 1) % actions().size()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not k.echo:
					_choose(_focus)
		queue_redraw()
		return
	var line := roundi(1.25 * _px(&"small"))
	var page := roundi(0.9 * _scroll.size.y)
	match k.keycode:
		KEY_DOWN: _scroll.scroll_vertical += line
		KEY_UP: _scroll.scroll_vertical -= line
		KEY_PAGEDOWN: _scroll.scroll_vertical += page
		KEY_PAGEUP: _scroll.scroll_vertical -= page
		KEY_HOME: _scroll.scroll_vertical = 0
		KEY_END: _scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
