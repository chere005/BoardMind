extends SceneTree

var failed := false

var _started := Time.get_ticks_msec()

func _initialize() -> void:
	call_deferred("run")

# Watchdog: a script error inside an await would otherwise leave the run hanging.
func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - _started > 240000:
		push_error("timeout")
		quit(2)
	return false

func require(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)

func request(net, action: String, arg := "") -> void:
	net.send(action,arg)
	while net.pending != "":
		await process_frame
	net.set_process(false)
	require(net.notice == "",action+" "+net.notice)

func run() -> void:
	load("res://ui/app.gd").start_path = ""  # never touch the real start.cfg
	var app = load("res://main.tscn").instantiate()
	require(app.net._http.accept_gzip != OS.has_feature("web"),"HTTP gzip decoding")
	var other = load("res://ui/session.gd").new()
	for net in [app.net,other]:
		net.path = ""
		net.site = "http://127.0.0.1:1/"
	root.add_child(app)
	root.add_child(other)
	if not app.net.site.begins_with("http://127.0.0.1:") or app.net.site.ends_with(":1/"):
		quit(1)
		return
	var roles = JSON.parse_string(FileAccess.get_file_as_string("res://palette/palette.json")).roles
	for key in ["wood","wood_edge","well","ivory","ebony","jade","amber","rose","felt","terracotta"]:
		if not roles.has(key):
			push_error("Missing palette role: "+key)
			quit(1)
			return
	for dark in [true,false]:
		app.set_theme_mode(dark)
		for key in roles:
			require(app.colors[key] == Color(roles[key]["dark" if dark else "light"]),key)
		var c: Dictionary = app.colors
		require(_ui_contrast(c.inlay_gleam, c.frame) >= 4.5, "rank and file labels on rail")
		require(_ui_contrast(c.light, c.dark) >= 3, "alternating chess squares")
		require(_ui_contrast(c.border, c.background) >= 3, "border on background contrast")
		require(_ui_contrast(c.border, c.surface) >= 3, "border on surface contrast")
		require(_ui_contrast(c.border, c.key) >= 3, "border on key contrast")
		require(_ui_contrast(c.border, c.key_down) >= 3, "border on key_down contrast")
		require(_ui_contrast(c.text, c.key) >= 4.5, "text on key contrast")
		require(_ui_contrast(c.text, c.key_down) >= 4.5, "text on key_down contrast")
		require(_ui_contrast(c.button, c.accent) >= 4.5, "button on accent contrast")
		for fill: Color in [c.light,c.dark,c.pick,c.alarm,c.light.lerp(c.last,0.62),c.dark.lerp(c.last,0.62)]:
			var bg := fill.srgb_to_linear().get_luminance()
			var fg: float = app._square_ink(fill).srgb_to_linear().get_luminance()
			require((maxf(bg,fg)+0.05)/(minf(bg,fg)+0.05) >= 4.5,"board contrast on "+fill.to_html())
	require(app.pieces.size()==12,"piece set")
	var host=app.net
	await request(host,"create")
	if host.view.is_empty():
		quit(1)
		return
	await request(other,"join",host.room)
	await request(host,"poll")
	require(host.view.legal.size()==20 and other.view.legal.is_empty(),"seats")
	app.board=Rect2(0,0,400,400)
	for i in 64:
		require(app._index(app._square(i).get_center())==i,"orientation")
	for ply in ["f2f3","e7e5","g2g4","d8h4"]:
		var who = host if host.view.turn == 0 else other
		await request(who,"move",ply)
		await request(other if who==host else host,"poll")
	require(host.view.result=="Black wins by checkmate" and other.view.history.back()=="Qh4#","mate")
	app.dialog = ""
	var since := Time.get_ticks_msec()
	while app.dialog != "results" and Time.get_ticks_msec()-since < 4000:
		await process_frame
	await process_frame
	await process_frame
	require(app.dialog=="results" and app.texts.has("They won") and app.texts.has("by checkmate") and app.texts.has("2"),"results open after mate")
	await request(host,"again")
	await process_frame
	await process_frame
	require(app.dialog=="results" and app.texts.has("Rematch requested"),"results follow the rematch")
	await request(other,"poll")
	await request(other,"again")
	await request(host,"poll")
	require(host.view.seat==1 and other.view.seat==0 and host.view.ply==0,"rematch")
	require(app.dialog=="","results close with the new game")
	await request(host,"draw")
	await request(other,"poll")
	await request(other,"draw")
	require(other.view.result=="Draw by agreement","draw")
	await request(host,"create")
	await request(other,"join",host.room)
	await request(host,"poll")
	for k in 12:  # knights out and back three times: more moves than the old ten-move window
		var ply: String = ["g1f3","g8f6","f3g1","f6g8"][k%4]
		var who = host if host.view.turn == host.view.seat else other
		await request(who,"move",ply)
		await request(other if who==host else host,"poll")
	require(host.view.ply==12 and host.view.history.size()==12 and host.view.history[0]=="Nf3","whole move history")
	for kind in ["mancala","backgammon"]:
		await request(host,"create",kind)
		await request(other,"join",host.room)
		await request(host,"poll")
		require(host.view.game == kind and other.view.game == kind,kind+" room")
		var mover = host if host.view.turn==0 else other
		var peer = other if mover==host else host
		var key = mover.view.legal.keys()[0]
		await request(mover,"move",key)
		await request(peer,"poll")
		require(peer.view.board==mover.view.board and peer.view.last.size()==2,kind+" move")
		await request(peer,"resign")
		await request(mover,"poll")
		require(mover.view.result.ends_with("resignation"),kind+" resignation")
		await request(mover,"again")
		await request(peer,"poll")
		await request(peer,"again")
		require(peer.view.game==kind and peer.view.result=="" and peer.view.last.is_empty(),kind+" rematch")
	host.solo = true
	for kind in ["chess","mancala","backgammon"]:
		await request(host,"create",kind)
		require(host.view.ready and host.view.solo,"solo "+kind)
		if host.view.turn==host.view.seat:
			var key = "e2e4" if kind=="chess" else host.view.legal.keys()[0]
			await request(host,"move",key)
		while host.view.turn==host.view.seat and kind=="backgammon":
			await request(host,"move",host.view.legal.keys()[0])
		var version = host.view.version
		await request(host,"poll")
		require(host.view.version>version,kind+" computer played")
		await request(host,"resign")
		await request(host,"again")
		require(host.view.seat==1 and host.view.result=="" and host.view.solo,kind+" solo rematch")
	# HandsOff: three seats through the website, then a game against the AI
	var third = load("res://ui/session.gd").new()
	third.path = ""
	root.add_child(third)
	host.solo = false
	host.player_name = "Ann"
	other.player_name = "Bo"
	third.player_name = "Cy"
	await request(host,"create","handsoff")
	await request(other,"join",host.room)
	await request(third,"join",host.room)
	await request(host,"poll")
	require(host.view.game=="handsoff" and host.view.phase=="lobby" and host.view.players.map(func(p): return p.name)==["Ann","Bo","Cy"],"handsoff seats")
	await request(other,"poll")
	await request(other,"start")
	var seats := [host,other,third]
	for net in seats:
		await request(net,"poll")
	require(seats.all(func(n): return n.view.phase=="play" and n.view.hand.size()==7),"handsoff deal")
	for step in 6:
		var mover = seats.filter(func(n): return int(n.view.turn)==int(n.view.seat))[0]
		var lit: Array = mover.view.hand.filter(func(c): return c.ok)
		var before := int(mover.view.version)
		if lit.is_empty() or mover.view.canPass:
			await request(mover,"move","pass" if mover.view.canPass else "draw")
		else:
			await request(mover,"move","play:%d%s" % [int(lit[0].id),":0" if lit[0].s < 0 else ""])
		require(int(mover.view.version)>before,"handsoff move %d" % step)
		for net in seats:
			await request(net,"poll")
		require(seats.all(func(n): return n.view.players.map(func(p): return p.cards)==host.view.players.map(func(p): return p.cards)),"handsoff counts agree")
	host.solo = true
	await request(host,"create","handsoff")
	require(host.view.phase=="play" and host.view.players.size()==4 and host.view.solo,"handsoff vs AI")
	var guard := 0
	while int(host.view.turn)!=int(host.view.seat) and guard<200:
		guard += 1
		await create_timer(0.05).timeout
		await request(host,"poll")
	require(int(host.view.turn)==int(host.view.seat),"handsoff AI hands the turn back")
	print("BoardMind clients: ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)

func _ui_contrast(a: Color, b: Color) -> float:
	var x := a.srgb_to_linear().get_luminance()
	var y := b.srgb_to_linear().get_luminance()
	return (maxf(x,y) + 0.05) / (minf(x,y) + 0.05)
