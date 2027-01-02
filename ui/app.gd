## The whole app: draws the lobby, the table and the dialogs from `net.view` (empty = the lobby), and is
## the only thing that changes what is shown. It always opens on the lobby: a table is only ever shown
## after the website has sent a whole view, and a view that stops being whole, or ends, brings it back.
## Writes start_path, the settings Godot reads at the next launch before it makes the window (theme
## colour, desktop window rect), so nothing flashes.
extends Control

const Pieces := preload("res://ui/pieces.gd")
const Boards := preload("res://ui/boards.gd")
const Session := preload("res://ui/session.gd")
const HandsOff := preload("res://ui/handsoff.gd")
const GAMES := ["chess","backgammon","mancala","handsoff"]  # the lobby's games, top to bottom
const NAMES := {"chess": "Chess", "backgammon": "Backgammon", "mancala": "Mancala", "handsoff": "HandsOff"}
const START := "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR"
const SIDES := ["White","Black"]
const SKILLS := ["Easy","Medium","Hard"]  # the AI strengths, in the order the website numbers them (0, 1, 2)
const WAYS_OUT := ["stop","cancel","leave","view_board"]  # the buttons that answer while a request is out
const MOVE_ROW := 30.0  # move list row height, in u
const MOVE_PAD := 6.0  # move list padding above and below the rows, in u

## Boot settings read next launch (project_settings_override); "" disables (tests).
static var start_path := "user://start.cfg"
## Whether to fit the window on a screen at start; false keeps an off-screen window there (screenshot renders).
static var place_window := true

var net := Session.new()
var pieces := {}
var marquetry: Texture2D
const RAIL := 17.0
var colors := {}
var inks := {}  # palette.json's content colours: name -> {"light": Color, "dark": Color} (HandsOff's suits)
var font: Font = preload("res://fonts/body.ttf")
var heading: Font = preload("res://fonts/title.ttf")
var bold: Font = preload("res://fonts/strong.ttf")
var hits := {}
var texts := PackedStringArray()  # every label drawn this frame (tests read it)
var code := ""
var dialog := ""
var told := ""  # the sentence in the "told" window, about a saved file (SaveFile.tell)
var picked := -1
var drag := -1
var pointer := Vector2.ZERO
var dragging := false
var board := Rect2()
var area := Rect2()
var copied := false
var _version := -1
var _room := ""  # the table on screen: a code can lead straight from one to another
var _refused := ""  # why joining another table from this one failed; the next poll empties net.notice
var _offered := ""  # what an iPhone held next to this one is offered (TapJoin.offer)
var _crossed := 0  # a code came while this many sat at the open table on screen; 0 = it did not
var u := 1.0
var wide := false  # the table's board on the left with its controls in a column on the right (tests read it)
var column := Rect2()  # where the table's bar, status, note and buttons go: the board's width, or the right column
var extent := Rect2()  # everything _box and _text drew on the app this frame (tests read it)
var moves_open := false  # the move list dropdown
var moves_scroll := 0.0  # how far the list is scrolled up from the newest move, in pixels
var moves_rect := Rect2()
var _moves_max := 0.0
var _moves_drag := -1.0  # pointer y while dragging the list, -1 = not dragging
var _moves_rows := 0  # rows the open list last drew; a new row keeps an older view in place
var status_end := 0.0  # where the status row's last drawn part ends (tests read it)
var lit: Array = []  # the ids of the filled (chosen or main) buttons drawn this frame (tests read it)
var squeeze := 1.0  # the most _text shrank any label this frame, as drawn size / asked size (tests read it)
## The usable part of the window; empty = the whole window minus the display's safe-area insets on a phone.
## Tests set it to stand in for a phone's notch and home indicator.
var safe_area := Rect2()
var _moves_view := Control.new()  # clips the scrolling list; input stays with the app
var _wakes := 0  # the latest _wake(); an older wake's timer must not end a newer one early
var _boot_bg: Color = ProjectSettings.get_setting("application/boot_splash/bg_color")  # what this launch started with
var choosing := -1  # HandsOff: the wild card waiting for the colour it names, -1 for none
var beat := 1.5  # seconds the final board is seen before the results open by themselves (tests shorten it)
var _seated := false  # whether the last refresh had a table: one opened already over shows its results at once
var _end := ""  # which finished game the results belong to, "" while none is over
var _ends := 0  # counts them, so an older end's timer opens nothing
var _results_due := false  # the results wait to open until no other window is up
var name_edit := LineEdit.new()  # HandsOff: the name field, shown only in the name window

func _ready() -> void:
	mouse_exited.connect(func(): _hover_at(Vector2(-1,-1)))
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_moves_view.clip_contents = true
	_moves_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_moves_view.visible = false
	_moves_view.draw.connect(_draw_moves)
	add_child(_moves_view)
	name_edit.visible = false
	name_edit.max_length = Session.NAME_MAX
	name_edit.placeholder_text = "Your name"
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.text_submitted.connect(func(_t: String) -> void: _action("name_ok"))
	add_child(name_edit)
	$Info.updater = $Updater
	$Info.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$Info.back_pressed.connect($Info.hide)
	_theme()
	add_child(net)
	net.changed.connect(_refresh)
	$Updater.quit_requested.connect(_quit_for_update)
	if OS.has_feature("web"):
		var invite := str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('room') || ''"))
		if invite.length() == 6 and invite.is_valid_int():
			code = invite
			dialog = "join"
	elif place_window and not OS.has_feature("mobile"):
		var w := get_window()  # pixels at the largest display scale
		w.min_size = Vector2i(Vector2(340,500)*DisplayServer.screen_get_max_scale())
		_fit_window(w)
	TapJoin.offer("")  # one left by an app that was killed
	_offer()
	_take_tapped()
	if TapJoin.available():  # iOS says nothing when a link reaches the app in front, so look for one
		var look := Timer.new()
		look.wait_time = 0.5
		look.autostart = true
		look.timeout.connect(_take_tapped)
		add_child(look)
	_tell()
	_wake()

func _notification(what: int) -> void:
	if not is_node_ready():
		return  # macOS sends focus/resize before _ready()
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			_remember()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_theme()
			_wake()

## Draws every frame briefly, then only on change (low_processor_mode).
## Without it launch/resume can sit on black until first touch (iOS keeps the launch screen up).
func _wake() -> void:
	_wakes += 1
	OS.low_processor_usage_mode = false
	get_tree().create_timer(1.5).timeout.connect(_settle.bind(_wakes))  # a method: dropped if the app is freed

func _settle(wake: int) -> void:
	if wake == _wakes:
		OS.low_processor_usage_mode = true

## Writes start_path (boot settings); keeps the old window rect while fullscreen/minimised.
func _remember() -> void:
	if start_path.is_empty() or OS.has_feature("web"):
		return
	var c := ConfigFile.new()
	c.load(start_path)
	_boot_bg = colors.background
	c.set_value("application","boot_splash/bg_color",_boot_bg)
	c.set_value("rendering","environment/defaults/default_clear_color",_boot_bg)
	var w := get_window()
	if not OS.has_feature("mobile") and w.mode == Window.MODE_WINDOWED:
		var tag := "."+OS.get_name().to_lower()  # beats project.godot's tagged first-launch size
		c.set_value("display","window/size/window_width_override"+tag,w.size.x)
		c.set_value("display","window/size/window_height_override"+tag,w.size.y)
		c.set_value("display","window/size/initial_position_type",0)
		c.set_value("display","window/size/initial_position",w.position)
	SaveFile.write(start_path,c.encode_to_text())  # only where the window was and its colour: nothing to keep a copy of

## Moves an off-screen window (its screen is gone) to the primary screen, shrunk to fit.
func _fit_window(w: Window) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var outer := Rect2i(w.position,w.get_size_with_decorations())
	for s in DisplayServer.get_screen_count():
		if DisplayServer.screen_get_usable_rect(s).encloses(outer):
			return
	var room := DisplayServer.screen_get_usable_rect(DisplayServer.get_primary_screen()).size-(outer.size-w.size)
	w.size = Vector2i(mini(w.size.x,room.x),mini(w.size.y,room.y))
	w.move_to_center()

func _theme() -> void:
	var dark := DisplayServer.is_dark_mode()
	if OS.has_feature("web"):
		dark = bool(JavaScriptBridge.eval("matchMedia('(prefers-color-scheme: dark)').matches"))
	set_theme_mode(dark)

func set_theme_mode(dark: bool) -> void:
	var palette: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://palette/palette.json"))
	var roles: Dictionary = palette.roles
	for key in roles:
		colors[key] = Color(roles[key]["dark" if dark else "light"])
	for key in palette.colors:
		inks[key] = {"light": Color(palette.colors[key].light), "dark": Color(palette.colors[key].dark)}
	_style_name_edit()
	if pieces.is_empty():
		pieces = Pieces.make(colors)
		marquetry = _grain()
	if colors.background != _boot_bg:
		_remember()
	$Updater.refresh()
	$Info.queue_redraw()
	queue_redraw()

func _refresh() -> void:
	$Updater.table_open = not net.view.is_empty()  # the update bar waits for the lobby
	$Updater.refresh()
	var version := int(net.view.get("version",-1))
	var at := str(net.view.get("room",""))
	if version != _version or at != _room:
		if at != _room:
			_close_moves()
		_version = version
		_room = at
		picked = -1
		drag = -1
		dragging = false
		if dialog not in ["name","results"] and not (dialog == "join" and code != at):
			dialog = ""  # a question about the last view; the name being typed and the code of another table stay, the results follow the view
		choosing = -1
		copied = false
	if net.view.is_empty() and dialog not in ["join","told"]:
		dialog = ""  # a question about a table never outlives the table
		picked = -1
	if net.view.is_empty():
		_close_moves()
	else:
		$Info.hide()  # a table is never drawn under it
	if dialog == "join" and net.notice != "":
		_refused = net.notice
	_follow_end()
	if _crossed > 0 and _people() > _crossed:
		_crossed = 0
		if dialog == "join":
			dialog = ""  # both sent their table and the other player came here first
	_offer()
	_tell()
	queue_redraw()

## The code of the table on screen while someone can still join it, else "".
func open_table() -> String:
	var v: Dictionary = net.view
	if v.is_empty() or v.get("solo",false):
		return ""
	if v.game == "handsoff":
		return v.room if v.phase != "play" and v.players.size() < int(v.max) else ""
	return "" if v.ready else v.room

## How many sit at the table on screen.
func _people() -> int:
	var v: Dictionary = net.view
	if v.is_empty():
		return 0
	return v.players.size() if v.game == "handsoff" else 2 if v.ready else 1

## Keeps what another iPhone is offered true: the open table on screen, or from the lobby this phone's willingness to join.
func _offer() -> void:
	var what := TapJoin.LOBBY if net.view.is_empty() else ""
	if open_table() != "":
		what = "%s %d" % [open_table(),_people()]
	if what != _offered:
		_offered = what
		TapJoin.offer(what)

## Two iPhones held together agree on a table: whoever is not there yet goes, without a question unless it would leave
## other people. A code that came by AirDrop instead opens the code window with it, over a game too, and the player decides.
func _take_tapped() -> void:
	if net.pending not in ["","poll"] or dialog == "told":
		return  # it waits for the request in flight, or the message, to go away
	var agreed := TapJoin.agreed()
	var tapped := TapJoin.take()
	if agreed != "":
		tapped = agreed  # a link from the same meeting has nothing to add
	if tapped == "":
		return
	if not net.view.is_empty() and tapped == net.room:
		if agreed != "" and dialog == "join":
			dialog = ""
			queue_redraw()
		return
	$Info.hide()
	_close_moves()
	picked = -1
	drag = -1
	dragging = false
	choosing = -1
	net.notice = ""
	_refused = ""
	code = tapped
	dialog = "join"
	_crossed = _people() if open_table() != "" else 0
	if agreed != "" and (net.view.is_empty() or (open_table() != "" and _people() < 2)):
		net.send("join",code)  # the window says Connecting…, or why it failed
	queue_redraw()

## True once the table's game has ended.
func is_over(v: Dictionary) -> bool:
	return v.get("phase") == "over" if v.get("game") == "handsoff" else v.get("result","") != ""

## Opens the results once for each game that ends: after a beat when it ends here, at once when the table was
## already over when it opened. Later views of the same end (a rematch asked for, a new name) open nothing.
func _follow_end() -> void:
	var v: Dictionary = net.view
	var fresh := not _seated
	_seated = not v.is_empty()
	var end := ""
	if is_over(v):
		# what stays the same until the next game; names and the deck may still change
		end = var_to_str([v.room,v.hand.map(func(card: Dictionary) -> int: return int(card.id)),v.top.id,v.stock] if v.game == "handsoff" else [v.room,v.seat,v.result,v.board,v.get("ply",0)])
	if end == _end:
		return
	_end = end
	_ends += 1
	_results_due = false
	if end == "":
		if dialog == "results":
			dialog = ""
	elif dialog == "results":
		pass  # a whole game went by unseen: the open results already show the new end
	elif fresh:
		_beat_over(_ends)
	else:
		get_tree().create_timer(beat).timeout.connect(_beat_over.bind(_ends))  # a method: dropped if the app is freed

func _beat_over(end: int) -> void:
	if end == _ends:
		_results_due = true
		_open_due_results()

## The results wait for a window that is already open (the name being typed) and follow it.
func _open_due_results() -> void:
	if _results_due and dialog == "":
		_open_results()

func _open_results() -> void:
	_results_due = false
	_ends += 1  # opened by hand during the beat: the timer has nothing left to do
	_close_moves()
	dialog = "results"
	queue_redraw()

## In a quiet lobby, opens the window that says what became of a saved file, once.
func _tell() -> void:
	if net.view.is_empty() and net.pending == "" and dialog == "":
		told = SaveFile.tell()
		if told != "":
			dialog = "told"

## The least width of an outline on a curve, in pixels of the screen: a thinner anti-aliased line breaks into
## steps on a rounded corner. A window pixel is a screen pixel here (stretch off, hidpi on).
const RING := 2.0
## The rounded-corner check (tests/round.gd): a list that takes every rounded shape as it is drawn, and no shadows,
## which the meter would read as a soft edge. Never set by the app.
static var rounds: Variant = null
static var shots := false
static var screen_scale := 0.0  ## tests: the display scale to lay out for (0: the screen's)

## A drawn line's width: w, but never under RING.
static func stroke(w: float) -> float:
	return maxf(RING,w)

## A filled circle, anti-aliased.
func _disc(at: Vector2, radius: float, ink: Color) -> void:
	draw_circle(at,radius,ink,true,-1,true)
	_note_circle(at,radius,0.0,ink)

## A circle's outline, its line centred on `radius`: anti-aliased, RING wide or more.
func _ring(at: Vector2, radius: float, ink: Color, width: float) -> void:
	var w := stroke(width)
	draw_circle(at,radius,ink,false,w,true)
	_note_circle(at,radius+w/2,w,ink)

func _note_circle(at: Vector2, outer: float, w: float, ink: Color) -> void:
	if rounds is Array:
		rounds.append({"item": self, "rect": Rect2(at-Vector2.ONE*outer,Vector2.ONE*2*outer), "r": outer, "stroke": w, "stroke_color": ink, "shadow": 0.0, "stack": get_stack().slice(2)})

func _box(r: Rect2, color: Color, radius: float, edge := Color.TRANSPARENT, canvas: CanvasItem = null, lift := 0.0) -> void:
	var item: CanvasItem = canvas if canvas else self
	var t := item.get_global_transform_with_canvas()
	if item is Control and get_viewport().gui_snap_controls_to_pixels:
		t.origin = t.origin.round()  # Godot draws a Control from a whole pixel, wherever its layout put it
	if is_equal_approx(t.x.x,1.0) and is_equal_approx(t.y.y,1.0) and is_zero_approx(t.x.y) and is_zero_approx(t.y.x):
		# on whole pixels of the screen, so an outline is not spread thin over the two beside each edge
		var a := (r.position+t.origin).round()-t.origin
		r = Rect2(a,(r.end+t.origin).round()-t.origin-a)
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(roundi(minf(radius,0.5*minf(r.size.x,r.size.y))))
	style.corner_detail = clampi(ceili(radius/2),8,20)
	style.set_border_width_all((ceili(RING) if radius > 0 else 1) if edge.a > 0 else 0)
	style.border_color = edge
	if lift > 0 and not shots:
		style.shadow_color = Color(colors.frame, 0.13)
		style.shadow_size = ceili(lift)
		style.shadow_offset = Vector2.DOWN * lift * 0.45
	item.draw_style_box(style,r)
	if rounds is Array:
		rounds.append({"item": item, "rect": r, "r": float(style.corner_radius_top_left), "stroke": float(style.border_width_left), "stroke_color": edge, "shadow": 0.0 if shots else lift, "stack": get_stack().slice(1)})
	if not canvas:
		_reach(r)

## Grows extent by r (what tests check stays inside the area).
func _reach(r: Rect2) -> void:
	extent = r if extent.size == Vector2.ZERO else extent.merge(r)

## One line of text centred on pos.y, shrunk to fit width; align -1 starts at pos.x, 0 centres, 1 ends there.
## Returns the width drawn.
func _text(pos: Vector2, label: String, px: float, ink: Color, width: float, strong := false, align := 0, canvas: CanvasItem = null, title := false) -> float:
	var face: Font = heading if title else bold if strong else font
	var n := maxi(1,roundi(px))
	var w := face.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x
	if w > width:
		n = maxi(1,floori(n*width/w))
		w = face.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x
		if not canvas:
			squeeze = minf(squeeze,n/px)
	var baseline := (face.get_ascent(n)-face.get_descent(n))*0.5
	(canvas if canvas else self).draw_string(face,Vector2(pos.x-w*(align+1)*0.5,pos.y+baseline),label,HORIZONTAL_ALIGNMENT_LEFT,-1,n,ink)
	texts.append(label)
	if not canvas and w > 0:
		_reach(Rect2(pos.x-w*(align+1)*0.5,pos.y-n*0.5,w,n))
	return w

func _measure(label: String, px: float, strong := false) -> float:
	return (bold if strong else font).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,maxi(1,roundi(px))).x

## `label` in lines of at most `width` at size px, broken between words.
func _wrap(label: String, px: float, width: float) -> PackedStringArray:
	var out := PackedStringArray()
	for word in label.split(" ",false):
		if out.is_empty() or _measure(out[-1]+" "+word,px) > width:
			out.append(word)
		else:
			out[-1] += " "+word
	return out

var _hover_id := ""

func _hover_at(pos: Vector2) -> void:
	var next := ""
	for id in hits:
		if hits[id].has_point(pos):
			next = str(id)
			break
	if next != _hover_id:
		_hover_id = next
		queue_redraw()

func _control(id: String, r: Rect2, radius: float, primary := false) -> void:
	var over := id == _hover_id and (net.pending in ["","poll"] or id in WAYS_OUT)
	var fill: Color = colors.accent if primary else colors.key_down if over else colors.key
	if primary and over:
		fill = fill.lerp(colors.text,0.14)
	_box(r,fill,radius,Color.TRANSPARENT,null,r.size.y*(0.13 if over else 0.09))

func _button(id: String, label: String, center: Vector2, w: float, h: float, primary := false) -> void:
	var r := Rect2(center-Vector2(w,h)/2,Vector2(w,h))
	hits[id]=r
	if primary:
		lit.append(id)
	_control(id,r,h*0.5,primary)
	_text(center,label,h*0.35,colors.button if primary else colors.text,w*0.86,true)

## A small chevron: -1 points left, 1 down, 2 up.
func _chevron(at: Vector2, size: float, way: int, ink: Color) -> void:
	var a := Vector2(-0.5,-0.25)*size
	var b := Vector2(0.5,-0.25)*size
	var tip := Vector2(0,0.25)*size
	var points := PackedVector2Array([at+a,at+tip,at+b])
	if way == 2:
		points = PackedVector2Array([at-a,at-tip,at-b])
	elif way == -1:
		points = PackedVector2Array([at+Vector2(0.25,-0.5)*size,at+Vector2(-0.25,0)*size,at+Vector2(0.25,0.5)*size])
	draw_polyline(points,ink,stroke(size*0.17),true)

## A rounded pill on the table's top rows: anchored at its left (align -1) or right (align 1) edge.
## parts: [[text, strong, ink], ...]; chevron -1 goes before the text, 1 or 2 after it.
func _pill(id: String, parts: Array, anchor: Vector2, align: int, chevron := 0, active := false, filled := true) -> Rect2:
	var h := 32*u
	var px := 14.5*u
	var gap := 5*u
	var w := 26*u
	for part in parts:
		w += _measure(part[0],px,part[1])
	w += gap*(parts.size()-1)
	if chevron != 0:
		w += 12*u if chevron == -1 else 16*u
	var r := Rect2(Vector2(anchor.x-(w if align == 1 else 0.0),anchor.y-h/2),Vector2(w,h))
	if id != "":
		hits[id] = r.grow_individual(4*u,7*u,4*u,7*u)
	var fill: Color = colors["highlight-background"] if active else colors.key
	_box(r,fill if filled else Color.TRANSPARENT,h/2,colors.accent if active else Color.TRANSPARENT)
	var x := r.position.x+13*u
	if chevron == -1:
		_chevron(Vector2(x+3*u,anchor.y),9*u,-1,colors.text)
		x += 9*u+gap-2*u
	for part in parts:
		x += _text(Vector2(x,anchor.y),part[0],px,part[2],r.size.x,part[1],-1)+gap
	if chevron > 0:
		_chevron(Vector2(x-gap+11.5*u,anchor.y+(1 if chevron == 1 else -1)*0.5*u),9*u,chevron,colors["text-muted"])
	return r

func _piece(p: String, pos: Vector2, side: float) -> void:
	var r := Rect2(pos-Vector2.ONE*side/2,Vector2.ONE*side)
	# A contact shadow at the foot and a short cast shadow to the right.
	var foot := pos + Vector2(0.018,0.426)*side
	draw_set_transform(foot,0,Vector2(1,0.22))
	for i in 4:
		draw_circle(Vector2.ZERO,side*(0.27+0.039*i),Color(colors.dot,0.115),true,-1,true)
	draw_set_transform(Vector2.ZERO)
	draw_texture_rect(pieces[p],Rect2(r.position+Vector2(0.018,0.029)*side,r.size),false,Color(colors.dot,0.28))
	draw_texture_rect(pieces[p],r,false)

## The window, less a phone's notch and home bar.
func usable() -> Rect2:
	var r := Rect2(Vector2.ZERO,size)
	if safe_area.has_area():
		return r.intersection(safe_area)
	if OS.has_feature("mobile") and not OS.has_feature("web"):
		return r.intersection(Rect2(DisplayServer.get_display_safe_area()))
	return r

func _draw() -> void:
	hits.clear()
	texts.clear()
	extent = Rect2()
	squeeze = 1.0
	lit.clear()
	wide = false
	area = usable()
	draw_rect(Rect2(Vector2.ZERO,size),colors.background)
	u = minf(area.size.x/390,area.size.y/660)  # the tall layouts: a 390 x 660 column
	if net.view.is_empty():
		_lobby()
	else:
		_table(net.view)
	_moves_view.visible = _moves_shown()
	if _moves_view.visible:
		_moves_panel(net.view)
	if dialog != "" and (dialog in ["join","name","told"] or not net.view.is_empty()):
		_modal()
	if name_edit.visible != (dialog == "name"):
		name_edit.visible = dialog == "name"
		if name_edit.visible:
			name_edit.text = net.player_name
			name_edit.grab_focus.call_deferred()
			name_edit.select_all.call_deferred()

## Pixels per point of the screen (2 on a Retina Mac, 3 on most iPhones); 1 where Godot does not know it.
func _points() -> float:
	if screen_scale > 0:
		return screen_scale
	if DisplayServer.get_name() == "headless":
		return 1.0
	return maxf(1.0,DisplayServer.screen_get_scale())

## The scale for a layout that needs w x h units: as big as the tall layouts' scale, and in a short
## wide window at least one pixel per point so buttons keep their touch size, never more than still fits.
func _scale_for(w: float, h: float) -> float:
	var fit := minf(area.size.x/w,area.size.y/h)
	return minf(fit,maxf(minf(area.size.x/390,area.size.y/660),_points()))

## The wide lobby's scale: as big as two 332-wide columns fit (728 x 380), or where that would drop below
## one pixel per point (a phone on its side, notch and home bar taken off), as big as two 300-wide columns
## fit in a tighter frame (664 x 340), up to one pixel per point.
func _wide_lobby_scale() -> float:
	var full := minf(area.size.x/728,area.size.y/380)
	if full >= _points():
		return full
	return maxf(full,minf(_points(),minf(area.size.x/664,area.size.y/340)))

func _lobby() -> void:
	var wide_u := _wide_lobby_scale()
	if wide_u > u*1.05:  # a wide window: the choices on the left, the games on the right
		u = wide_u
		wide = true
	var cw := clampf((area.size.x/u-64)/2,300,332) if wide else 332.0  # a column's width
	var mid := area.get_center()
	var games := mid+Vector2(cw/2+16,0)*u if wide else mid+Vector2(0,-45*u)  # the middle of the game cards
	var choices := mid-Vector2(cw/2+16,0)*u if wide else mid  # the left column's centre, or the screen's
	var y: Array = [-130,-66,6,70,122] if wide else [-285,-222,143,209,260]  # title, mode, AI or join, resume, notice
	_text(choices+Vector2(0,y[0]*u),"BoardMind",43*u,colors["heading-1"],(cw-2)*u,true,0,null,true)
	_button("solo","Vs AI",choices+Vector2(-(cw/4+4),y[1])*u,(cw/2-8)*u,44*u,net.solo)
	_button("friend","With friends",choices+Vector2(cw/4+4,y[1])*u,(cw/2-8)*u,44*u,not net.solo)
	var art := Boards.new(self)
	for i in GAMES.size():
		var game: String = GAMES[i]
		var pos := games+Vector2(0,(i-1.5)*76)*u
		var rect := Rect2(pos-Vector2(cw/2,33)*u,Vector2(cw,66)*u)
		hits[game]=rect
		_control(game,rect,23*u)
		var pt := pos-Vector2((cw/2-45)*u,0)
		match i:
			0: _piece("N",pt,58*u)
			1:
				art._token(pt-Vector2(8,5)*u,18*u,false)
				art._die(pt+Vector2(9,7)*u,29*u,5)
			2: art._seeds(pt,24*u,6,true)
			3:
				var cards := HandsOff.new(self)
				cards.card(Rect2(pt+Vector2(-21,-23)*u,Vector2(26,36)*u),{"s":3,"k":"number","v":7,"n":"7"},false)
				cards.card(Rect2(pt+Vector2(-5,-15)*u,Vector2(26,36)*u),{"s":0,"k":"number","v":2,"n":"2"},false)
		_text(pos+Vector2((88-cw/2)*u,0),NAMES[game],22*u,colors.text,(cw-136)*u,true,-1)
		_text(pos+Vector2((cw/2-25)*u,0),"›",31*u,colors.accent,22*u)
	if net.solo:
		for i in 3:  # the AI's strength: three buttons side by side, the chosen one filled
			var third := (cw-16)/3
			_button(SKILLS[i].to_lower(),SKILLS[i],choices+Vector2((i-1)*(third+8),y[2])*u,third*u,49*u,net.skill == i)
	else:
		_button("join","Join with code",choices+Vector2(0,y[2]*u),cw*u,55*u,true)
	if net.room != "":
		_button("resume","Resume  ·  "+net.room,choices+Vector2(0,y[3]*u),cw*u,49*u)
	if dialog != "join":
		if net.pending in ["","poll"]:
			_text(choices+Vector2(0,y[4]*u),net.notice,16*u,colors.danger,(cw if wide else 360)*u)
		else:
			_button("stop","Connecting…  Cancel",choices+Vector2(0,(y[4]+4)*u),200*u,44*u)
	_info_button()

## The ⓘ, a thin circle with an i, in the lobby's top right corner (the top left where the games reach that corner).
func _info_button() -> void:
	var side := 44*maxf(u,minf(_points(),area.size.x/390))
	var r := Rect2(area.end.x-side,area.position.y,side,side)
	if GAMES.any(func(game: String) -> bool: return r.intersects(hits[game])):
		r.position.x = area.position.x
	hits["info"] = r
	var c := r.get_center()
	var px := 0.36*side
	var ink: Color = colors.accent if _hover_id == "info" else colors["text-muted"]
	var drawn := extent  # the lobby's own size, without its corner button
	draw_arc(c,0.62*px,0,TAU,48,ink,stroke(0.09*px),true)
	_text(c,"i",0.9*px,ink,side,true)
	extent = drawn

func _square(i: int) -> Rect2:
	var k := i if net.view.seat == 0 else 63-i
	var s := board.size.x/8
	return Rect2(board.position+Vector2(k%8,k/8)*s,Vector2.ONE*s)

func _index(point: Vector2) -> int:
	if net.view.is_empty() or not board.has_point(point):  # board is left over from the last table
		return -1
	var cell := Vector2i((point-board.position)*8/board.size.x)
	var i := cell.x+8*cell.y
	return i if net.view.seat == 0 else 63-i

func _table(v: Dictionary) -> void:
	var game: String = v.get("game","chess")
	var chess := game == "chess"
	var solo: bool = v.get("solo",false)
	var info := _info(v,game)
	var frame := RAIL if chess else 0.0  # the chess frame sits outside the squares, in u
	# tall: the bar and status above the board, the note and buttons below, all as wide as the board
	var above := 99+frame
	var below := (91 if info != "" else 67)+frame
	var s := minf(area.size.x-maxf(40,20+2*frame)*u,area.size.y-(above+below+64)*u)
	# wide: the board as tall as the window, the rest in a column beside it, when that makes it clearly bigger
	var side_u := _scale_for(640,360)  # a 280-wide board beside the 300-wide column, or 360 tall
	# Keep the full chess rail and a 300-point controls column on short landscape phones.
	var compact := chess and area.size.x < area.size.y + 320 * side_u
	var margins := (16 if compact else 24) * side_u
	var gap := (14 if compact else 20) * side_u
	var side := minf(area.size.y-(24+2*frame)*side_u,area.size.x-margins-gap-(300+2*frame)*side_u)
	wide = side > s*1.1
	var mid := area.get_center()
	var bar: float  # the rows' centres
	var row: float
	var note: float
	var y: float
	if wide:
		u = side_u
		s = side
		var w := clampf(area.size.x-s-margins-2*frame*u-gap,300*u,360*u)
		var x0 := mid.x-(s+2*frame*u+gap+w)/2
		board = Rect2(Vector2(x0+frame*u,mid.y-s/2),Vector2.ONE*s)
		column = Rect2(Vector2(board.end.x+frame*u+gap,board.position.y-frame*u),Vector2(w,s+2*frame*u))
		bar = column.position.y+16*u
		row = bar+54*u
		y = column.end.y-23*u
		note = y-44*u
	else:
		board = Rect2(Vector2(mid.x-s/2,mid.y-(s+(above+below)*u)/2+above*u),Vector2.ONE*s)
		column = board.grow(frame*u)
		bar = column.position.y-82*u
		row = column.position.y-28*u
		note = column.end.y+24*u
		y = column.end.y+(68 if info != "" else 44)*u
	var left := column.position.x
	var right := column.end.x
	var x := column.get_center().x
	# top bar: the way out, the game, the code or the opponent
	var out := _pill("leave",[["Tables",true,colors.text]],Vector2(left,bar),-1,-1)
	var them: Rect2
	if solo:
		them = _pill("",[["Vs AI",true,colors["text-muted"]]],Vector2(right,bar),1,0,false,false)
	else:
		them = _pill("copy",[["Copied" if copied else str(v.room),true,colors.text]],Vector2(right,bar),1)
	_text(Vector2(x,bar),NAMES.get(game,game),19*u,colors["heading-1"],2*minf(x-out.end.x,them.position.x-x)-16*u,true)
	# status row: whose move (or the result), and the moves dropdown for chess
	var end := right
	if chess and v.ready:
		end = _moves_pill(v,Vector2(right,row)).position.x-12*u
	_status(v,Vector2(left,row),end-left)
	match game:
		"chess": _board(v)
		"mancala": Boards.new(self).mancala(v,board)
		"backgammon": Boards.new(self).backgammon(v,board,picked)
		"handsoff": HandsOff.new(self).draw(v,board)
	if info != "":
		_note(Vector2(x,note),info,column.size.x)
	var full := right-left  # the buttons line up with the board's outer edge, or fill the column
	var half := (full-10*u)/2
	if game == "handsoff":
		var acts := handsoff_buttons(v)
		if acts.size() == 1:
			_button(acts[0][0],acts[0][1],Vector2(x,y),full,46*u,acts[0][2])
		for k in (acts.size() if acts.size() == 2 else 0):
			_button(acts[k][0],acts[k][1],Vector2(left+half/2 if k == 0 else right-half/2,y),half,46*u,acts[k][2])
	elif not v.ready:
		_button("share","Copy invite link",Vector2(x,y),full,46*u,true)
	elif v.result != "":
		var third := (full-10*u)*0.3  # the results again, beside the longer main button
		_button("results","Results",Vector2(left+third/2,y),third,46*u)
		_button("again",again_label(v),Vector2(right-(full-10*u-third)/2,y),full-10*u-third,46*u,true)
	elif solo and (v.claim == "" or v.turn != v.seat):
		_button("resign","Resign",Vector2(x,y),half,44*u)
	else:
		var draw_label := "Offer draw"
		if v.offer != -1:
			draw_label = "Withdraw" if v.offer == v.seat else "Accept draw"
		elif v.claim != "" and v.turn == v.seat:
			draw_label = "Claim draw"
		_button("draw",draw_label,Vector2(left+half/2,y),half,44*u,v.offer == 1-v.seat)
		_button("resign","Resign",Vector2(right-half/2,y),half,44*u)

## What the main button of a finished game says, under the board and in the results.
func again_label(v: Dictionary) -> String:
	if v.game == "handsoff":
		return "New game"
	if v.get("solo",false):
		return "Rematch  ·  Switch sides"
	return ["Rematch","Switch sides and play","Rematch requested"][0 if v.again == -1 else (2 if v.again == v.seat else 1)]

## The quiet line under the board for Backgammon, Mancala and a table still waiting for a player.
func _info(v: Dictionary, game: String) -> String:
	if game == "handsoff":
		if v.phase == "lobby":
			return _invite() if not v.get("solo",false) else ""
		return str(v.log.back()) if not v.log.is_empty() else ""
	if not v.ready:
		return _invite()
	if game == "backgammon":
		var info := "Off  %d – %d" % [v.off[int(v.seat)],v.off[1-int(v.seat)]]
		if v.note != "":
			info += "   ·   "+v.note
		elif not v.dice.is_empty() and v.turn == v.seat:
			info += "   ·   " + ("Choose destination" if picked>=0 else "Select a marked point")
		return info
	if game == "mancala":
		if v.note != "":
			return v.note
		if v.turn == v.seat and v.result == "":
			return "Tap a lit pit in your bottom row"
	return ""

func _invite() -> String:
	return "Tap the code to copy the link, or hold two iPhones together" if TapJoin.available() else "Tap the code to copy the invite link"

## What the status row says: {head, detail, ink, side (whose piece to show, -1 none), check}.
func status_of(v: Dictionary) -> Dictionary:
	var seat := int(v.seat)
	var solo: bool = v.get("solo",false)
	var out := {"head": "", "detail": "", "ink": colors.text, "detail_ink": colors["text-muted"], "side": -1, "check": false}
	if net.notice != "":
		out.head = net.notice
		out.ink = colors.danger
	elif v.get("game") == "handsoff":
		_handsoff_status(v,out)
	elif not v.ready:
		out.head = "Waiting for a player"
	elif v.result != "":
		out.merge(outcome(v),true)
	else:
		out.side = int(v.turn)
		out.head = "Your move" if v.turn == seat else ("Thinking…" if solo else "Their move")
		out.check = v.get("check",false)
		if v.offer == 1-seat:
			out.detail = "·  Draw offered"
			out.detail_ink = colors.accent
	return out

## How a finished game ended, from this seat: {head, detail}.
func outcome(v: Dictionary) -> Dictionary:
	var result: String = v.result
	if v.game == "handsoff":
		return {"head": "You won" if handsoff_winner(v) == int(v.seat) else result.trim_suffix(" wins")+" won", "detail": ""}
	var seat := int(v.seat)
	var heads := ["You won","AI won" if v.get("solo",false) else "They won","Draw"]
	var starts := [SIDES[seat]+" wins",SIDES[1-seat]+" wins","Draw"]
	for k in 3:
		if result.begins_with(starts[k]):
			return {"head": heads[k], "detail": result.substr(starts[k].length()).strip_edges()}
	return {"head": result, "detail": ""}

## The seat that won a finished HandsOff game, by the name in the result: a player who sat down since holds no
## cards either.
func handsoff_winner(v: Dictionary) -> int:
	var empty := -1
	for k in v.players.size():
		if int(v.players[k].cards) == 0:
			if v.result == str(v.players[k].name)+" wins":
				return k
			if empty < 0:
				empty = k
	return empty

func _handsoff_status(v: Dictionary, out: Dictionary) -> void:
	var seat := int(v.seat)
	var players: Array = v.players
	match v.phase:
		"lobby":
			out.head = "Waiting for players" if players.size() < 2 else "Ready when you are"
			out.detail = "·  %d of %d seated" % [players.size(),int(v.max)]
		"over":
			out.merge(outcome(v),true)
		_:
			if int(v.turn) == seat:
				out.head = "Your turn"
				if int(v.owed) > 0:
					out.detail = "·  Play a Grab or take %d" % int(v.owed)
					out.detail_ink = colors.danger
				elif v.canPass:
					out.detail = "·  Play the card you drew or keep it"
				else:
					out.detail = "·  Match the top card or draw"
			else:
				var p: Dictionary = players[int(v.turn)]
				out.head = str(p.name)+(" is thinking…" if p.ai else " to play")

## HandsOff's buttons under the table, at most two: [id, label, primary].
func handsoff_buttons(v: Dictionary) -> Array:
	var acts := []
	match v.phase:
		"lobby":
			if not v.get("solo",false):
				acts.append(["share","Copy invite link",not v.canStart])
			if v.canStart:
				acts.append(["start","Start",true])
		"over":
			acts.append(["results","Results",false])
			acts.append(["again",again_label(v),true])
		_:
			if v.canPass:
				acts.append(["hpass","Keep and pass",false])
			elif v.canDraw:
				acts.append(["hdraw",v.drawLabel,not v.hand.any(func(card: Dictionary) -> bool: return card.ok)])
			if v.canCall:
				acts.append(["hcall","Last one!",true])
			elif v.get("catch") is Dictionary:
				acts.append(["hcatch","Catch "+str(v.catch.name),true])
			elif net.skip_in() == 0.0:
				acts.append(["hskip","Skip "+str(v.players[int(v.turn)].name),false])
	return acts

func _status(v: Dictionary, at: Vector2, width: float) -> void:
	var st := status_of(v)
	var px := 17*u
	var x := at.x+2*u
	if st.side >= 0:
		if v.get("game","chess") == "chess":
			_piece("P" if st.side == 0 else "p",Vector2(x+10*u,at.y-1*u),25*u)
		else:
			Boards.new(self)._token(Vector2(x+10*u,at.y-1*u),8.5*u,st.side == 0)
		x += 27*u
	var need := _measure(st.head,px,true)
	if st.detail != "":
		need += 6*u+_measure(st.detail,px)
	if st.check:
		need += 10*u+_measure("Check",12*u,true)+16*u
	var room := at.x+width-x
	var f := minf(1.0,room/need)  # everything on the row shrinks together, the badge too
	if f < 0.75:  # too long for one readable line: two lines, the result or move above its detail
		_status_lines(st,x,at.y,room)
		return
	squeeze = minf(squeeze,f)
	if f < 1.0:
		px = floorf(px*f)  # whole pixel sizes, rounded down so the row never ends up wider than the room
	x += _text(Vector2(x,at.y),st.head,px,st.ink,room,true,-1)
	if st.detail != "":
		x += 6*u*f
		x += _text(Vector2(x,at.y),st.detail,px,st.detail_ink,at.x+width-x,false,-1)
	if st.check:
		var badge := floorf(12*u*f) if f < 1.0 else 12*u
		var w := _measure("Check",badge,true)+16*u*f
		var r := Rect2(Vector2(x+10*u*f,at.y-11*u*f),Vector2(w,22*u*f))
		# mixed, not see-through: a pill's two curves lap where they meet, a bright dot at each end in Godot 4.6
		_box(r,colors.background.lerp(colors.danger,0.13),11*u*f,colors.background.lerp(colors.danger,0.55))
		_text(r.get_center(),"Check",badge,colors.danger,w,true)
		x = r.end.x
	status_end = x

## The status as two lines in the row's height: the head (and Check) above, the detail below; a head
## with no detail (a long notice) splits between words.
func _status_lines(st: Dictionary, x: float, y: float, room: float) -> void:
	var detail: String = st.detail.trim_prefix("·").strip_edges()
	var lines: Array = [st.head,detail] if detail != "" else _halves(st.head)
	var px := 15*u
	var badge := 0.0
	if st.check:
		badge = 8*u+_measure("Check",11*u,true)+14*u
	var need := maxf(_measure(lines[0],px,true)+badge,_measure(lines[1],px,detail == ""))
	var k := minf(1.0,room/need)
	if k < 1.0:
		px = floorf(px*k)
	squeeze = minf(squeeze,px/(17*u))
	var end := x+_text(Vector2(x,y-9*u),lines[0],px,st.ink,room,true,-1)
	var low := x+_text(Vector2(x,y+9*u),lines[1],px,st.ink if detail == "" else st.detail_ink,room,detail == "",-1)
	if st.check:
		var b := floorf(11*u*k) if k < 1.0 else 11*u
		var w := _measure("Check",b,true)+14*u*k
		var r := Rect2(Vector2(end+8*u*k,y-9*u-9*u*k),Vector2(w,18*u*k))
		_box(r,colors.background.lerp(colors.danger,0.13),9*u*k,colors.background.lerp(colors.danger,0.55))
		_text(r.get_center(),"Check",b,colors.danger,w,true)
		end = r.end.x
	status_end = maxf(end,low)

## A text cut in two for two lines, between words where the longer half is shortest; a " · " at the cut
## is dropped.
func _halves(label: String) -> Array:
	var words := label.split(" ",false)
	if words.size() < 2:
		return [label,""]
	var best := [label,""]
	var widest := INF
	for i in range(1,words.size()):
		var a := " ".join(words.slice(0,i)).trim_suffix("·").strip_edges()
		var b := " ".join(words.slice(i)).trim_prefix("·").strip_edges()
		var w := maxf(_measure(a,14*u),_measure(b,14*u))
		if a != "" and b != "" and w < widest:
			widest = w
			best = [a,b]
	return best

## The quiet note under the board: one line, or two when one line would have to shrink to stay inside.
func _note(at: Vector2, label: String, width: float) -> void:
	var px := 14*u
	if _measure(label,px)*0.8 <= width:
		_text(at,label,px,colors["text-muted"],width)
		return
	var lines := _halves(label)
	_text(at-Vector2(0,8.5*u),lines[0],px,colors["text-muted"],width)
	_text(at+Vector2(0,8.5*u),lines[1],px,colors["text-muted"],width)

## Every move of the game as rows: [number, white, black, white ply, black ply]; a move the website did not
## send (an older one) is "…", a move not made yet "".
func move_rows(v: Dictionary) -> Array:
	var history: Array = v.get("history",[])
	var ply := int(v.get("ply",history.size()))
	var first := ply-history.size()
	var rows := []
	for n in range((first/2)*2,ply,2):
		var row := [n/2+1,"","",n,n+1]
		for k in 2:
			if n+k < first:
				row[1+k] = "…"
			elif n+k < ply:
				row[1+k] = str(history[n+k-first])
		rows.append(row)
	return rows

## The control that opens the move list: the last move with a chevron, or "Moves" before the first.
func _moves_pill(v: Dictionary, anchor: Vector2) -> Rect2:
	var rows := move_rows(v)
	var parts := [["Moves",true,colors.text]]
	if not rows.is_empty():
		var last: Array = rows.back()
		var black: bool = last[2] != ""
		parts = [["%d%s" % [last[0],"…" if black else "."],false,colors["text-muted"]],[last[2] if black else last[1],true,colors.text]]
	return _pill("moves",parts,anchor,1,2 if _moves_shown() else 1,_moves_shown())

func _moves_shown() -> bool:
	return moves_open and dialog == "" and net.view.get("game","") == "chess" and net.view.get("ready",false)

func _close_moves() -> void:
	moves_open = false
	_moves_drag = -1.0

## The open move list: a card under the control, over the board's top right, newest move at the bottom.
func _moves_panel(v: Dictionary) -> void:
	var rows := move_rows(v).size()
	var anchor: Rect2 = hits.get("moves",Rect2())
	var w := minf(220*u,column.size.x)
	var right := anchor.end.x
	var row_h := MOVE_ROW*u
	var floor_y := area.end.y
	if wide:  # in the column the list stops above the buttons under it
		for id in ["draw","resign","results","again","share"]:
			if hits.has(id):
				floor_y = minf(floor_y,hits[id].position.y)
	var room := minf(board.size.y*0.82,floor_y-anchor.end.y-12*u)
	var most := maxi(1 if wide else 3,floori((room-2*MOVE_PAD*u)/row_h))
	var view_h := row_h*clampi(rows,1,most)
	moves_rect = Rect2(Vector2(right-w,anchor.end.y),Vector2(w,view_h+2*MOVE_PAD*u))
	_moves_max = maxf(0.0,rows*row_h-view_h)
	if moves_scroll > 0 and _moves_rows > 0 and rows > _moves_rows:
		moves_scroll += (rows-_moves_rows)*row_h  # scrolled back: the rows in view stay put
	_moves_rows = rows
	moves_scroll = clampf(moves_scroll,0.0,_moves_max)
	var card := StyleBoxFlat.new()
	card.bg_color = colors.surface
	card.set_corner_radius_all(roundi(14*u))
	card.set_border_width_all(0)
	card.shadow_color = Color(0,0,0,0.22)
	card.shadow_size = 0 if shots else roundi(14*u)
	card.shadow_offset = Vector2(0,4*u)
	draw_style_box(card,moves_rect)
	if rounds is Array:
		rounds.append({"item": self, "rect": moves_rect, "r": float(card.corner_radius_top_left), "stroke": 0.0, "stroke_color": Color.TRANSPARENT, "shadow": float(card.shadow_size), "stack": get_stack()})
	_moves_view.position = moves_rect.position+Vector2(1,MOVE_PAD*u)
	_moves_view.size = Vector2(w-2,view_h)
	_moves_view.queue_redraw()

func _draw_moves() -> void:
	if net.view.is_empty():
		return
	var v := net.view
	var rows := move_rows(v)
	var c := _moves_view
	var w := c.size.x
	var row_h := MOVE_ROW*u
	var px := 15*u
	if rows.is_empty():
		_text(Vector2(w/2,row_h/2),"No moves yet",px,colors["text-muted"],w-20*u,false,0,c)
		return
	var last := int(v.ply)-1
	var top := c.size.y-rows.size()*row_h+moves_scroll
	var col := (w-52*u)/2
	for i in rows.size():
		var y := top+i*row_h
		if y+row_h < 0 or y > c.size.y:
			continue
		var row: Array = rows[i]
		var mid := y+row_h/2
		_text(Vector2(38*u,mid),"%d." % row[0],px*0.9,colors["text-muted"],34*u,false,1,c)
		for k in 2:
			var x := 50*u+k*col
			if row[1+k] == "":
				continue
			var now: bool = row[3+k] == last
			if now:
				var r := Rect2(Vector2(x-7*u,y+3*u),Vector2(_measure(row[1+k],px,true)+14*u,row_h-6*u))
				_box(r,colors["highlight-background"],8*u,Color.TRANSPARENT,c)
			_text(Vector2(x,mid),row[1+k],px,colors.accent if now else colors.text,col-8*u,now,-1,c)
	if _moves_max > 0:  # a thin bar shows where the view is in a long game
		var track := c.size.y-8*u
		var bar_h := maxf(18*u,track*c.size.y/(c.size.y+_moves_max))
		var bar_y := 4*u+(track-bar_h)*(1.0-moves_scroll/_moves_max)
		_box(Rect2(Vector2(w-7*u,bar_y),Vector2(3*u,bar_h)),Color(colors["text-muted"],0.35),1.5*u,Color.TRANSPARENT,c)

func _scroll_moves(by: float) -> void:
	moves_scroll = clampf(moves_scroll+by,0.0,_moves_max)
	queue_redraw()

## Pointer input while the move list is open: wheel and drag scroll it, the control or any tap outside
## closes it. Returns true when the list used the event.
func _moves_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var step: float = MOVE_ROW*u*(event.factor if event.factor > 0 else 1.0)
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed and moves_rect.has_point(event.position):
					_scroll_moves(step if event.button_index == MOUSE_BUTTON_WHEEL_UP else -step)
				return true
			MOUSE_BUTTON_LEFT:
				if not event.pressed:
					_moves_drag = -1.0
				elif moves_rect.has_point(event.position):
					_moves_drag = event.position.y
				else:
					_close_moves()  # the control too: tapping it again closes the list
				queue_redraw()
				return true
		return true
	if event is InputEventMouseMotion and _moves_drag >= 0:
		_scroll_moves(event.position.y-_moves_drag)
		_moves_drag = event.position.y
		return true
	if event is InputEventPanGesture:
		_scroll_moves(-event.delta.y*MOVE_ROW*u*0.5)
		return true
	return false

## Keys while the move list is open: arrows a move pair, Page Up/Down a screenful, Home the first move,
## End the newest. Returns true when the key scrolled the list.
func _moves_key(key: Key) -> bool:
	var page := maxf(MOVE_ROW*u,_moves_view.size.y-MOVE_ROW*u)
	match key:
		KEY_UP: _scroll_moves(MOVE_ROW*u)
		KEY_DOWN: _scroll_moves(-MOVE_ROW*u)
		KEY_PAGEUP: _scroll_moves(page)
		KEY_PAGEDOWN: _scroll_moves(-page)
		KEY_HOME: _scroll_moves(_moves_max)
		KEY_END: _scroll_moves(-_moves_max)
		_: return false
	return true

# A single softly lit veneer for the whole board. Generate once at startup, never per frame.
func _grain() -> Texture2D:
	var grain := FastNoiseLite.new()
	grain.seed = 816
	grain.frequency = 0.039
	grain.fractal_octaves = 3
	var img := Image.create(384,384,false,Image.FORMAT_RGBA8)
	for y in 384:
		for x in 384:
			var u0 := x / 383.0
			var v0 := y / 383.0
			var ribbon := grain.get_noise_2d(x*0.32, y*3.2+sin(x*0.018+y*0.01)*8.0)
			var glow := 0.075 - 0.14*Vector2(u0,v0).distance_to(Vector2(0.32,0.17))
			var light := glow + ribbon*0.064
			var tone: Color = colors.inlay_gleam if light > 0 else colors.obsidian_line
			img.set_pixel(x,y,Color(tone,absf(light)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _square_ink(fill: Color) -> Color:
	# Check and move highlights change the background behind coordinates and targets.
	return colors.dot if fill.srgb_to_linear().get_luminance() > 0.18 else colors.light

func _board(v: Dictionary) -> void:
	var s := board.size.x/8
	var rail := RAIL*u
	_box(board.grow(rail),colors.frame,12*u,Color(colors.brass,0.50),null,8*u)
	_box(board.grow(1.5*u),colors.brass,2*u)
	for x: float in [board.position.x-rail/2,board.end.x+rail/2]:
		for y: float in [board.position.y-rail/2,board.end.y+rail/2]:
			var c := Vector2(x,y)
			var d := Vector2(3.1,0)*u
			draw_colored_polygon(PackedVector2Array([c-d,c-d.orthogonal(),c+d,c+d.orthogonal()]),colors.brass)
	var inks := []
	var targets := []
	if picked >= 0:
		for key in v.legal:
			var move: Array = v.legal[key]
			if move[0] == picked:
				targets.append(int(move[1]))
	for i in 64:
		var r := _square(i)
		var p: String = v.board[i]
		var light := (i/8+i%8)%2 == 0
		var fill: Color = colors.light if light else colors.dark
		if i in v.last:
			fill = fill.lerp(colors.last,0.62)
		if picked == i:
			fill = colors.pick
		if v.check and p == ("K" if v.turn == 0 else "k"):
			fill = colors.alarm
		draw_rect(r.grow(0.35),fill)
		inks.append(_square_ink(fill))
	draw_texture_rect(marquetry,board,false)
	for i in 64:
		var r := _square(i)
		var p: String = v.board[i]
		var ink: Color = inks[i]
		var k := i if v.seat == 0 else 63-i
		if k%8 == 0:
			_text(Vector2(board.position.x-rail*0.53,r.get_center().y),str(8-i/8),12*u,colors.inlay_gleam,rail,true)
		if k/8 == 7:
			_text(Vector2(r.get_center().x,board.end.y+rail*0.49),"abcdefgh"[i%8],12*u,colors.inlay_gleam,rail,true)
		if p != "." and not (dragging and drag == i):
			_piece(p,r.get_center(),s*0.94)
		if i in targets:
			if p == ".":
				_disc(r.get_center(),s*0.115,ink)
			else:
				_ring(r.get_center(),s*0.44,ink,s*0.065)
	if dragging and drag >= 0:
		_piece(v.board[drag],pointer,s*1.14)

## The dialog on its own scale (u is put back after), so it fits a short window and keeps touch-size keys;
## in a short wide window the code window sets its keypad beside the code.
## The name field in the theme's colours and faces (set again when the theme changes).
func _style_name_edit() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = colors.key
	box.border_color = colors.accent
	box.set_border_width_all(2)
	box.set_corner_radius_all(12)
	box.content_margin_left = 12
	box.content_margin_right = 12
	name_edit.add_theme_stylebox_override("normal",box)
	name_edit.add_theme_stylebox_override("focus",box)
	name_edit.add_theme_font_override("font",bold)
	name_edit.add_theme_color_override("font_color",colors.text)
	name_edit.add_theme_color_override("font_placeholder_color",colors["text-muted"])
	name_edit.add_theme_color_override("caret_color",colors.accent)
	name_edit.add_theme_color_override("selection_color",colors["selection-background"])
	name_edit.add_theme_color_override("font_selected_color",colors.text)

func _modal() -> void:
	hits.clear()
	lit.clear()
	squeeze = 1.0  # from here on only the window is read
	draw_rect(area,Color(colors.background,0.85))
	if rounds is Array:  # the check: what lies under the dimmed table is not on show
		rounds.append({"item": self, "rect": area, "r": 0.0, "stroke": 0.0, "stroke_color": Color.TRANSPARENT, "shadow": 0.0, "stack": get_stack()})
	var table_u := u
	var m := area.get_center()
	if dialog == "results":
		_results(net.view,m)
		u = table_u
		return
	var lines := _wrap(told,17,300) if dialog == "told" else PackedStringArray()
	var h: float = {"join": 466, "colour": 300, "name": 240, "told": 114+23*lines.size()}.get(dialog,210)
	u = _scale_for(390,h+48)
	var flat := minf(area.size.x/688,area.size.y/298)  # the code window with the keypad beside the code
	if dialog == "join" and flat > u*1.1:
		u = flat
		_box(Rect2(m-Vector2(320,125)*u,Vector2(640,250)*u),colors.surface,26*u,Color.TRANSPARENT,null,12*u)
		_join(m+Vector2(-160,0)*u,m+Vector2(165,0)*u,[-88,-36,86,28])
		u = table_u
		return
	_box(Rect2(m-Vector2(171,h/2.0)*u,Vector2(342,h)*u),colors.surface,26*u,Color.TRANSPARENT,null,12*u)
	if dialog == "join":
		_join(m,m+Vector2(0,4.5)*u,[-196,-142,153,202])
	elif dialog == "colour":
		_text(m-Vector2(0,116*u),"Name the colour",23*u,colors.text,302*u,true)
		var hands := HandsOff.new(self)
		for k in 4:
			var at := m+Vector2((k%2-0.5)*150,(k/2)*64-48)*u
			_button("colour%d" % k,str(net.view.suits[k]),at,142*u,56*u)
			_disc(at-Vector2(55,0)*u,8*u,hands.ink(k,colors.background.get_luminance() < 0.5))
		_button("cancel","Cancel",m+Vector2(0,100)*u,152*u,44*u)
	elif dialog == "name":
		_text(m-Vector2(0,82*u),"Your name",23*u,colors.text,302*u,true)
		name_edit.position = m+Vector2(-140,-56)*u
		name_edit.size = Vector2(280,52)*u
		name_edit.add_theme_font_size_override("font_size",roundi(20*u))
		_reach(Rect2(name_edit.position,name_edit.size))
		_button("cancel","Cancel",m+Vector2(-79,60)*u,142*u,49*u)
		_button("name_ok","Save",m+Vector2(79,60)*u,142*u,49*u,true)
	elif dialog == "told":
		for i in lines.size():
			_text(m+Vector2(0,36+23*i-h/2.0)*u,lines[i],17*u,colors.text,306*u)
		_button("cancel","OK",m+Vector2(0,h/2.0-46)*u,152*u,49*u,true)
	elif dialog == "resign":
		_text(m-Vector2(0,41*u),"Resign this game?",24*u,colors.text,302*u,true)
		_button("cancel","Play on",m+Vector2(-79,40)*u,142*u,49*u,true)
		_button("confirm","Resign",m+Vector2(79,40)*u,142*u,49*u)
	else:
		_text(m-Vector2(0,72*u),"Promote pawn",21*u,colors.text,302*u,true)
		for i in 4:
			var p: String = "qrbn"[i]
			var pos := m+Vector2((i-1.5)*76,-7)*u
			_button(p,"",pos,72*u,72*u)
			_piece(p if net.view.seat == 1 else p.to_upper(),pos,70*u)
		_button("cancel","Cancel",m+Vector2(0,65)*u,152*u,44*u)
	u = table_u

## The finished game's own numbers: {caption, tiles: [[number, whose, won], ...]} for two players, {caption,
## rows: [[name, cards left, won], ...]} with the best hand first for HandsOff.
func final_numbers(v: Dictionary) -> Dictionary:
	var seat := int(v.seat)
	if v.game == "handsoff":
		var winner := handsoff_winner(v)
		var order := range(v.players.size())
		# the winner, then the fewest cards; who sat down after the deal holds none and comes last
		var worth := func(k: int) -> int: return -1 if k == winner else int(v.players[k].cards) if int(v.players[k].cards) > 0 else 1000
		order.sort_custom(func(a: int, b: int) -> bool: return a < b if worth.call(a) == worth.call(b) else worth.call(a) < worth.call(b))
		return {"caption": "Cards left", "rows": order.map(func(k: int) -> Array: return ["You" if k == seat else str(v.players[k].name),"joined" if worth.call(k) == 1000 else str(int(v.players[k].cards)),k == winner])}
	if v.game == "chess":
		return {"caption": "", "tiles": [[str(ceili(int(v.get("ply",0))/2.0)),"Moves",false]]}
	var mancala: bool = v.game == "mancala"
	var counts: Array = [v.board[6],v.board[13]] if mancala else v.off
	var head: String = outcome(v).head
	return {"caption": "Stones in store" if mancala else "Checkers off", "tiles": [[str(int(counts[seat])),"You",head == "You won"],[str(int(counts[1-seat])),"AI" if v.get("solo",false) else "Opponent",head in ["AI won","They won"]]]}

## The results over the finished table: who won and how, the final numbers, and the way on. In a short wide
## window that would squeeze its buttons, they stand beside the numbers.
func _results(v: Dictionary, m: Vector2) -> void:
	var said := outcome(v)
	var how: String = "" if said.detail.begins_with("·") else said.detail  # Mancala's count is in the numbers
	var numbers := final_numbers(v)
	var rows: int = numbers.get("rows",[]).size()
	var cols := 1 if rows <= 4 else 2
	var tall := 66.0 if rows == 0 else ceili(rows/float(cols))*34.0-4
	var head := 44.0  # the lines' centres from the top, in u
	var caption := head+30+(26 if how != "" else 0)
	var top: float = caption+14 if numbers.caption != "" else caption-2
	var h := top+tall+162
	u = _scale_for(390,h+48)
	var flat := minf(area.size.x/688,area.size.y/298)
	var beside := u < _points() and flat > u*1.1
	var text := m-Vector2(0,h/2)*u
	var keys := m+Vector2(0,h/2-162)*u  # the buttons' block: a message line, the main button, two more
	if beside:
		u = flat
		text = m+Vector2(-151,-(top+tall+29)/2)*u
		keys = m+Vector2(162,-116)*u
		_box(Rect2(m-Vector2(320,125)*u,Vector2(640,250)*u),colors.surface,26*u,Color.TRANSPARENT,null,12*u)
	else:
		_box(Rect2(m-Vector2(171,h/2)*u,Vector2(342,h)*u),colors.surface,26*u,Color.TRANSPARENT,null,12*u)
	_text(text+Vector2(0,head)*u,said.head,30*u,colors["heading-1"],302*u,true,0,null,true)
	if how != "":
		_text(text+Vector2(0,head+30)*u,how,17*u,colors["text-muted"],302*u)
	if numbers.caption != "":
		_text(text+Vector2(0,caption)*u,numbers.caption,14*u,colors["text-muted"],302*u)
	var at := text+Vector2(0,top)*u
	if rows > 0:
		_result_rows(numbers.rows,cols,at)
	else:
		for k in numbers.tiles.size():
			var tile: Array = numbers.tiles[k]
			var c := at+Vector2((k-(numbers.tiles.size()-1)/2.0)*154,33)*u
			_box(Rect2(c-Vector2(73,33)*u,Vector2(146,66)*u),colors["highlight-background"] if tile[2] else colors.key,16*u)
			_text(c-Vector2(0,10)*u,tile[0],28*u,colors.accent if tile[2] else colors.text,130*u,true)
			_text(c+Vector2(0,18)*u,tile[1],14*u,colors["text-muted"],130*u)
	var message := net.notice
	if message == "" and v.game != "handsoff" and not v.get("solo",false) and v.again != -1:
		message = "Waiting for them to accept" if v.again == v.seat else "They want a rematch"
	_text(keys+Vector2(0,18)*u,message,15*u,colors.danger if net.notice != "" else colors["text-muted"],300*u)
	_button("again",again_label(v),keys+Vector2(0,58)*u,(280 if beside else 302)*u,49*u,true)
	if beside:
		_button("view_board","View board",keys+Vector2(0,116)*u,280*u,49*u)
		_button("leave","Tables",keys+Vector2(0,174)*u,280*u,49*u)
	else:
		_button("view_board","View board",keys+Vector2(-77,116)*u,148*u,49*u)
		_button("leave","Tables",keys+Vector2(77,116)*u,148*u,49*u)

## HandsOff's final hands, down and then across, the winner's row marked.
func _result_rows(rows: Array, cols: int, at: Vector2) -> void:
	var deep := ceili(rows.size()/float(cols))
	var w := (302.0-(cols-1)*6)/cols
	for k in rows.size():
		var row: Array = rows[k]
		var r := Rect2(at+Vector2(-151+(k/deep)*(w+6),(k%deep)*34)*u,Vector2(w,30)*u)
		_box(r,colors["highlight-background"] if row[2] else colors.key,15*u)
		var mid := r.get_center().y
		var ink: Color = colors.accent if row[2] else colors.text
		var used := _text(Vector2(r.end.x-13*u,mid),row[1],15*u,ink,0.4*w*u,true,1)
		_text(Vector2(r.position.x+13*u,mid),row[0],15*u,ink,(w-34)*u-used,row[2] or row[0] == "You",-1)

## The code window's contents: the title, code, buttons and message centred on text.x at text.y plus
## the offsets in y (in u), and the keypad centred on keys.
func _join(text: Vector2, keys: Vector2, y: Array) -> void:
	_text(text+Vector2(0,y[0]*u),"Table code",23*u,colors.text,310*u,true)
	_text(text+Vector2(0,y[1]*u),code.rpad(6,"·"),36*u,colors.accent,306*u,true)
	for i in 12:
		var key: String = str(i+1) if i<9 else ["Clear","0","Delete"][i-9]
		_button(key,key,keys+Vector2((i%3-1)*103,(i/3-1.5)*57)*u,94*u,49*u)
	_button("cancel","Cancel",text+Vector2(-79,y[2])*u,142*u,49*u)
	_button("go","Join",text+Vector2(79,y[2])*u,142*u,49*u,code.length()==6)
	var message := net.notice if net.pending in ["","poll"] else "Connecting…"
	if message == "":
		message = _refused
	if message == "" and not net.view.is_empty() and net.view.ready and not is_over(net.view):
		message = "Joining leaves the game you are in."
	_text(text+Vector2(0,y[3]*u),message,15*u,colors.danger,310*u)

func _action(id: String) -> void:
	net.notice = ""
	_refused = ""
	match id:
		"stop": net.cancel()
		"info": $Info.show()
		"solo","friend": net.solo = id == "solo"
		"easy","medium","hard": net.set_skill(SKILLS.find(id.capitalize()))
		"chess","mancala","backgammon","handsoff": net.send("create",id)
		"start","hskip": net.send("start" if id == "start" else "skip")
		"hdraw": net.send("move","draw")
		"hpass": net.send("move","pass")
		"hcall": net.send("move","call")
		"hcatch": net.send("move","catch:%d" % int(net.view.catch.seat))
		"board_deck":
			var decks: Array = net.view.get("decks",["tame"])
			net.set_deck(decks[(decks.find(net.view.get("tone","tame"))+1)%decks.size()])
		"board_name": dialog = "name"
		"name_ok":
			net.set_player_name(name_edit.text)
			dialog = ""
		"again","draw","roll": net.send(id)
		"leave":
			if net.view.get("phase") == "lobby" and net.view.get("players",[]).size() > 1:
				net.send("leave")  # out of the waiting room for good; the code still lets you back in
			else:
				net.leave()
		"results": _open_results()
		"view_board": dialog = ""
		"moves":
			moves_open = not moves_open
			moves_scroll = 0.0  # opens on the newest move
			_moves_rows = 0
			picked = -1
		"join":
			code = ""
			dialog = "join"
		"resume": net.send("join",net.room)
		"go":
			if code.length() == 6:
				net.send("join",code)
		"cancel":
			dialog = ""
			picked = -1
			choosing = -1
			if net.pending not in ["","poll"]:
				net.cancel()
		"Clear": code = ""
		"Delete": code = code.left(maxi(0,code.length()-1))
		"copy","share":
			DisplayServer.clipboard_set(net.site+"?room="+net.room)
			copied = true
		"resign": dialog = id
		"confirm":
			net.send("resign")
			dialog = ""
		_:
			if id.begins_with("card"):
				var card := int(id.substr(4))
				if card >= 80:  # a wild names a colour first
					choosing = card
					dialog = "colour"
				else:
					net.send("move","play:%d" % card)
			elif id.begins_with("colour") and choosing >= 0:
				net.send("move","play:%d:%d" % [choosing,int(id.substr(6))])
				choosing = -1
				dialog = ""
			elif id.begins_with("point"):
				var n := int(id.substr(5))
				picked = -1 if picked == n else n
			elif id.begins_with("pit") or id.contains("-"):
				net.send("move",id)
			elif dialog == "join" and code.length()<6:
				code += id
			elif dialog.begins_with("promote"):
				net.send("move",dialog.substr(7)+id)
				dialog = ""
				picked = -1
	_open_due_results()  # a window that closed may have kept them waiting
	_tell()
	queue_redraw()

func _move(to: int) -> bool:
	for key in net.view.legal:
		var move: Array = net.view.legal[key]
		if move[0] == picked and move[1] == to:
			if key.length() == 5:
				dialog = "promote"+key.left(4)
			else:
				net.send("move",key)
			picked = -1
			return true
	return false

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and drag < 0:
		_hover_at(event.position)
	if _moves_shown() and _moves_input(event):
		return
	var waiting: bool = net.pending not in ["","poll"]  # a request is out: only the ways out answer
	if waiting and not (event is InputEventMouseButton and event.pressed):
		return
	if event is InputEventMouseMotion and drag >= 0:
		pointer = event.position
		dragging = dragging or pointer.distance_to(_square(drag).get_center()) > board.size.x*0.063
		queue_redraw()
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var i := _index(event.position)
	if event.pressed:
		for id in hits:
			if hits[id].has_point(event.position):
				if not waiting or id in WAYS_OUT:
					_action(id)
				return
		if waiting or dialog != "" or i<0 or net.view.is_empty():
			return
		if net.view.get("game","chess") != "chess":
			return
		if not _move(i):
			var old := picked
			picked = -1
			for key in net.view.legal:
				if net.view.legal[key][0] == i and i != old:
					picked = i
					drag = i
					break
	elif drag >= 0:
		if i != drag:
			_move(i)
		drag = -1
		dragging = false
	queue_redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or $Info.visible:
		return
	if event.keycode == KEY_ESCAPE:  # one step back each press: the move list, the dialog, the table, then nothing
		if _moves_shown():
			_close_moves()
			queue_redraw()
		elif dialog == "results":
			_action("view_board")
		elif dialog != "" or picked >= 0 or net.pending not in ["","poll"]:
			_action("cancel")
		elif not net.view.is_empty():
			_action("leave")
	elif _moves_shown() and _moves_key(event.keycode):
		return
	elif net.pending not in ["","poll"]:
		return
	elif dialog == "told":
		if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			_action("cancel")
	elif dialog == "results":
		if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			_action("again")
	elif dialog == "join":
		if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			_action("go")
		elif event.keycode == KEY_BACKSPACE:
			_action("Delete")
		elif event.unicode in range(48,58):
			_action(char(event.unicode))

## The verified update is about to run its installer: remember the window, then leave (a table stays seated in seat.cfg).
func _quit_for_update() -> void:
	_remember()
	get_tree().quit()
