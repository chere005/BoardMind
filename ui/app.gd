## The whole app: draws the lobby, the table and the dialogs from `net.view` (empty = the lobby), and is
## the only thing that changes what is shown. It always opens on the lobby: a table is only ever shown
## after the website has sent a whole view, and a view that stops being whole, or ends, brings it back.
## Writes start_path, the settings Godot reads at the next launch before it makes the window (theme
## colour, desktop window rect), so nothing flashes.
extends Control

const Pieces := preload("res://ui/pieces.gd")
const Boards := preload("res://ui/boards.gd")
const Session := preload("res://ui/session.gd")
const START := "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR"
const SIDES := ["White","Black"]

## Boot settings read next launch (project_settings_override); "" disables (tests).
static var start_path := "user://start.cfg"

var net := Session.new()
var pieces := {}
var colors := {}
var bold := FontVariation.new()
var hits := {}
var code := ""
var dialog := ""
var picked := -1
var drag := -1
var pointer := Vector2.ZERO
var dragging := false
var board := Rect2()
var area := Rect2()
var copied := false
var _version := -1
var u := 1.0
var _boot_bg: Color = ProjectSettings.get_setting("application/boot_splash/bg_color")  # what this launch started with

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.65
	pieces = Pieces.make()
	_theme()
	add_child(net)
	net.changed.connect(_refresh)
	if OS.has_feature("web"):
		var invite := str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('room') || ''"))
		if invite.length() == 6 and invite.is_valid_int():
			code = invite
			dialog = "join"
	elif not OS.has_feature("mobile"):
		var w := get_window()  # pixels at the largest display scale
		w.min_size = Vector2i(Vector2(340,500)*DisplayServer.screen_get_max_scale())
		_fit_window(w)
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
	OS.low_processor_usage_mode = false
	get_tree().create_timer(1.5).timeout.connect(func() -> void: OS.low_processor_usage_mode = true)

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
	c.save(start_path)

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
	var roles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://palette/palette.json")).roles
	for key in roles:
		colors[key] = Color(roles[key]["dark" if dark else "light"])
	if colors.background != _boot_bg:
		_remember()
	queue_redraw()

func _refresh() -> void:
	var version := int(net.view.get("version",-1))
	if version != _version:
		_version = version
		picked = -1
		drag = -1
		dragging = false
		dialog = ""
		copied = false
	if net.view.is_empty() and dialog != "join":
		dialog = ""  # a question about a table never outlives the table
		picked = -1
	queue_redraw()

func _box(r: Rect2, color: Color, radius: float, edge := Color.TRANSPARENT) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(roundi(radius))
	style.set_border_width_all(1 if edge.a > 0 else 0)
	style.border_color = edge
	draw_style_box(style,r)

func _text(pos: Vector2, label: String, px: float, ink: Color, width: float, strong := false) -> void:
	var font: Font = bold if strong else ThemeDB.fallback_font
	var n := maxi(1,roundi(px))
	var w := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x
	if w > width:
		n = maxi(1,floori(n*width/w))
		w = font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x
	var baseline := (font.get_ascent(n)-font.get_descent(n))*0.5
	draw_string(font,pos+Vector2(-w/2,baseline),label,HORIZONTAL_ALIGNMENT_LEFT,-1,n,ink)

func _button(id: String, label: String, center: Vector2, w: float, h: float, primary := false) -> void:
	var r := Rect2(center-Vector2(w,h)/2,Vector2(w,h))
	hits[id]=r
	_box(r,colors.accent if primary else colors.key, h*0.25,Color.TRANSPARENT if primary else colors.border)
	_text(center,label,h*0.37,colors.button if primary else colors.text,w*0.86,true)

func _piece(p: String, pos: Vector2, side: float) -> void:
	var r := Rect2(pos-Vector2.ONE*side/2,Vector2.ONE*side)
	draw_texture_rect(pieces[p],Rect2(r.position+Vector2(0,side*0.037),r.size),false,Color(0,0,0,0.24))
	draw_texture_rect(pieces[p],r,false)

func _draw() -> void:
	hits.clear()
	area = Rect2(Vector2.ZERO,size)
	if OS.has_feature("mobile") and not OS.has_feature("web"):
		area = area.intersection(Rect2(DisplayServer.get_display_safe_area()))
	draw_rect(Rect2(Vector2.ZERO,size),colors.background)
	u = minf(area.size.x/390,area.size.y/660)
	if net.view.is_empty():
		_lobby()
	else:
		_table(net.view)
	if dialog != "" and (dialog == "join" or not net.view.is_empty()):
		_modal()

func _lobby() -> void:
	var mid := area.get_center()
	_text(mid-Vector2(0,275*u),"BoardMind",43*u,colors["heading-1"],330*u,true)
	_button("solo","Vs AI",mid+Vector2(-84,-211)*u,158*u,44*u,net.solo)
	_button("friend","Two players",mid+Vector2(84,-211)*u,158*u,44*u,not net.solo)
	var art := Boards.new(self)
	for i in 3:
		var game: String = ["chess","backgammon","mancala"][i]
		var pos := mid+Vector2(0,(i-1)*91-46)*u
		var rect := Rect2(pos-Vector2(166,40)*u,Vector2(332,80)*u)
		hits[game]=rect
		_box(rect,colors.key,15*u,colors.border)
		var pt := pos-Vector2(119*u,0)
		match i:
			0: _piece("N",pt,67*u)
			1:
				art._token(pt-Vector2(9,6)*u,21*u,false)
				art._die(pt+Vector2(10,8)*u,34*u,5)
			2: art._seeds(pt,27*u,6,true)
		_text(pos+Vector2(14*u,0),game.capitalize(),23*u,colors.text,176*u,true)
		_text(pos+Vector2(141*u,0),"›",33*u,colors.accent,22*u)
	if net.solo:
		_button("skill","AI · "+["Easy","Medium","Hard"][net.skill]+" ›",mid+Vector2(0,143)*u,332*u,55*u,true)
	else:
		_button("join","Join with code",mid+Vector2(0,143*u),332*u,55*u,true)
	if net.room != "":
		_button("resume","Resume  ·  "+net.room,mid+Vector2(0,209*u),332*u,49*u)
	if dialog != "join":
		if net.pending in ["","poll"]:
			_text(mid+Vector2(0,260*u),net.notice,16*u,colors.danger,360*u)
		else:
			_button("stop","Connecting…  Cancel",mid+Vector2(0,264*u),200*u,36*u)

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
	var mid := area.get_center()
	var s := minf(area.size.x-28*u,area.size.y-238*u)
	board = Rect2(mid-Vector2(s/2,s/2+4*u),Vector2.ONE*s)
	var top := board.position.y
	var bottom := board.end.y
	var x := mid.x
	_button("leave","Tables",Vector2(board.position.x+40*u,top-86*u),80*u,36*u)
	_text(Vector2(x,top-86*u),game.capitalize(),21*u,colors.text,s-205*u,true)
	var solo: bool = v.get("solo",false)
	var badge := Vector2(board.end.x-49*u,top-86*u)
	if solo:
		_text(badge,"Vs AI",18*u,colors.accent,98*u,true)
	else:
		_button("copy","Copied" if copied else v.room,badge,98*u,36*u)
	var status: String = "Your move" if v.seat == v.turn else SIDES[int(v.turn)]+" to move"
	if solo and v.turn != v.seat:
		status = "AI thinking…"
	if v.get("check",false):
		status += "  ·  Check"
	if not v.ready:
		status = "Share code " + v.room
	elif v.result != "":
		status = v.result
	elif v.offer == 1-v.seat:
		status = "Draw offered"
	if net.notice != "":
		status = net.notice
	_text(Vector2(x,top-37*u),status,22*u,colors.accent,s,true)
	match game:
		"chess": _board(v)
		"mancala": Boards.new(self).mancala(v,board)
		"backgammon": Boards.new(self).backgammon(v,board,picked)
	var info: String = "You play "+SIDES[int(v.seat)]
	if not v.ready:
		info = "Tap the code to copy the invite link"
	elif game == "backgammon":
		info = "Off  %d – %d" % [v.off[int(v.seat)],v.off[1-int(v.seat)]]
		if v.note != "":
			info += "   ·   "+v.note
		elif not v.dice.is_empty() and v.turn == v.seat:
			info += "   ·   " + ("Choose destination" if picked>=0 else "Select a marked point")
	elif game == "mancala":
		if v.note != "":
			info = v.note
		elif v.turn == v.seat and v.result == "":
			info = "Tap a lit pit in your bottom row"
	elif v.ply > 0:
		var moves := PackedStringArray()
		for i in range(maxi(0,v.history.size()-4),v.history.size()):
			var ply: int = int(v.ply)-v.history.size()+i
			moves.append(("%d. " % (ply/2+1) if ply%2 == 0 else "")+v.history[i])
		info += "    /    "+"  ".join(moves)
	_text(Vector2(x,bottom+29*u),info,15*u,colors.text,s)
	var y := bottom+80*u
	if not v.ready:
		_button("share","Copy invite link",Vector2(x,y),s,48*u,true)
	elif solo and v.result != "":
		_button("again","Rematch  ·  Switch sides",Vector2(x,y),s,48*u,true)
	elif solo and (v.claim == "" or v.turn != v.seat):
		_button("resign","Resign",Vector2(x,y),s*0.55,46*u)
	elif v.result != "":
		var label: String = ["Rematch","Switch sides and play","Rematch requested"][0 if v.again == -1 else (2 if v.again == v.seat else 1)]
		_button("again",label,Vector2(x,y),s,48*u,true)
	else:
		var draw_label := "Offer draw"
		if v.offer != -1:
			draw_label = "Withdraw" if v.offer == v.seat else "Accept draw"
		elif v.claim != "" and v.turn == v.seat:
			draw_label = "Claim draw"
		_button("draw",draw_label,Vector2(x-s*0.26,y),s*0.48,46*u,v.offer == 1-v.seat)
		_button("resign","Resign",Vector2(x+s*0.26,y),s*0.48,46*u)

func _square_ink(fill: Color) -> Color:
	# Check and move highlights change the background behind coordinates and targets.
	return colors.dot if fill.srgb_to_linear().get_luminance() > 0.18 else colors.light

func _board(v: Dictionary) -> void:
	var s := board.size.x/8
	_box(board.grow(8*u),colors.frame,11*u)
	_box(board.grow(3*u),colors.frame,3*u,colors.brass)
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
		var ink := _square_ink(fill)
		var k := i if v.seat == 0 else 63-i
		if k%8 == 0:
			_text(r.position+Vector2(0.09,0.12)*s,str(8-i/8),s*0.19,ink,s*0.18,true)
		if k/8 == 7:
			_text(r.end-Vector2(0.09,0.12)*s,"abcdefgh"[i%8],s*0.19,ink,s*0.18,true)
		if p != "." and not (dragging and drag == i):
			_piece(p,r.get_center(),s*0.90)
		if i in targets:
			draw_circle(r.get_center(),s*(0.115 if p == "." else 0.44),ink,p == ".", -1.0 if p == "." else s*0.065,true)
	if dragging and drag >= 0:
		_piece(v.board[drag],pointer,s*1.14)

func _modal() -> void:
	hits.clear()
	draw_rect(area,Color(colors.background,0.85))
	var m := area.get_center()
	var h := 466 if dialog == "join" else 210
	_box(Rect2(m-Vector2(171,h/2)*u,Vector2(342,h)*u),colors.surface,18*u,colors.border)
	if dialog == "join":
		_text(m-Vector2(0,196*u),"Table code",23*u,colors.text,310*u,true)
		_text(m-Vector2(0,142*u),code.rpad(6,"·"),36*u,colors.accent,306*u,true)
		for i in 12:
			var key: String = str(i+1) if i<9 else ["Clear","0","Delete"][i-9]
			_button(key,key,m+Vector2((i%3-1)*103,i/3*57-81)*u,94*u,49*u)
		_button("cancel","Cancel",m+Vector2(-79,153)*u,142*u,49*u)
		_button("go","Join",m+Vector2(79,153)*u,142*u,49*u,code.length()==6)
		var message := net.notice if net.pending in ["","poll"] else "Connecting…"
		_text(m+Vector2(0,202)*u,message,15*u,colors.danger,310*u)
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
		_button("cancel","Cancel",m+Vector2(0,65)*u,152*u,42*u)

func _action(id: String) -> void:
	net.notice = ""
	match id:
		"stop": net.cancel()
		"solo","friend": net.solo = id == "solo"
		"skill": net.skill = (net.skill + 1) % 3
		"chess","mancala","backgammon": net.send("create",id)
		"again","draw","roll": net.send(id)
		"leave": net.leave()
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
			if id.begins_with("point"):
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
				if not waiting or id in ["stop","cancel","leave"]:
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
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:  # one step back each press: the dialog, the table, then nothing
		if dialog != "" or picked >= 0 or net.pending not in ["","poll"]:
			_action("cancel")
		elif not net.view.is_empty():
			_action("leave")
	elif net.pending not in ["","poll"]:
		return
	elif dialog == "join":
		if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			_action("go")
		elif event.keycode == KEY_BACKSPACE:
			_action("Delete")
		elif event.unicode in range(48,58):
			_action(char(event.unicode))
