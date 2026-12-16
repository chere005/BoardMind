extends SceneTree

var failed := false

func _initialize() -> void:
	call_deferred("run")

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
	var app = load("res://main.tscn").instantiate()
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
	for dark in [true,false]:
		app.set_theme_mode(dark)
		for key in roles:
			require(app.colors[key] == Color(roles[key]["dark" if dark else "light"]),key)
		var c: Dictionary = app.colors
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
	await request(host,"again")
	await request(other,"poll")
	await request(other,"again")
	await request(host,"poll")
	require(host.view.seat==1 and other.view.seat==0 and host.view.ply==0,"rematch")
	await request(host,"draw")
	await request(other,"poll")
	await request(other,"draw")
	require(other.view.result=="Draw by agreement","draw")
	print("BoardMind clients: ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
