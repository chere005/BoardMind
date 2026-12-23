extends RefCounted

const BAR := 24
const OFF := 25
var app
var c: Dictionary

func _init(screen: Control) -> void:
	app = screen
	c = app.colors

func _token(at: Vector2, radius: float, white: bool, label := "") -> void:
	var face: Color = c.ivory if white else c.ebony
	var edge: Color = c.ebony if white else c.ivory
	app.draw_circle(at+Vector2.DOWN*radius*0.14,radius,c.well,true,-1,true)
	var rim: float = app.stroke(radius*0.07)
	app.draw_circle(at,radius-rim/2,face,true,-1,true)
	app._ring(at,radius-rim/2,edge,rim)  # at the very edge: a sliver of the face outside it would be a line too thin to be smooth
	app.draw_circle(at,radius*0.76,face.darkened(0.15),true,-1,true)
	var gleam: float = app.stroke(radius*0.08)
	if radius*0.21-rim-gleam/2 >= 1.5:  # where it stands clear of the rim: on a small checker the two would run together
		app.draw_arc(at,radius*0.79,PI,TAU,clampi(ceili(radius),18,48),Color(c.ivory,0.55),gleam,true)
	if label != "":
		app._text(at,label,radius*1.22,edge,radius*1.5,true)

func _seeds(at: Vector2, radius: float, count: int, active: bool) -> void:
	app.draw_circle(at,radius,c.well,true,-1,true)
	app._ring(at,radius*0.98,c.pick if active else c.wood_edge,radius*0.08)
	for i in mini(count,10):
		var p := at + Vector2.from_angle(i*TAU/mini(count,10))*radius*0.65
		var ink: Color = [c.jade,c.ivory,c.amber,c.rose][i%4]
		app.draw_circle(p,radius*0.18,ink,true,-1,true)
		app.draw_circle(p-Vector2.ONE*radius*0.05,radius*0.06,Color(c.ivory,0.8),true,-1,true)
	app._text(at,str(count),radius*0.63,c.ivory,radius*0.85,true)

func mancala(v: Dictionary, board: Rect2) -> void:
	var side := board.size.x
	var mid := board.get_center()
	var w := side/6.4
	app._box(board,c.wood,side*0.08,c.wood_edge)
	for row in 2:
		var mine := row==1
		var player := int(v.seat) if mine else 1-int(v.seat)
		var y := mid.y+side*(0.36 if mine else -0.36)
		var store := player*7+6
		var rect := Rect2(mid.x-side*0.39,y-side*0.082,side*0.78,side*0.164)
		app._box(rect,c.well,side*0.082,c.pick if store in v.last else c.wood_edge)
		_token(Vector2(rect.position.x+side*0.09,y),side*0.047,player==0)
		app._text(Vector2(mid.x,y),"Your store" if mine else "Opponent",0.052*side,c.ivory,side*0.44,true)
		app._text(Vector2(rect.end.x-side*0.09,y),str(int(v.board[store])),side*0.066,c.brass,side*0.13,true)
		for col in 6:
			var pit := player*7+(col if mine else 5-col)
			var pt := mid+Vector2((col-2.5)*w,side*(0.125 if mine else -0.125))
			var id := "pit%d" % pit
			_seeds(pt,w*0.47,int(v.board[pit]),v.legal.has(id))
			if pit in v.last:
				app.draw_circle(pt+Vector2.DOWN*w*0.55,w*0.054,c.pick,true,-1,true)
			if v.legal.has(id):
				app.hits[id] = Rect2(pt-Vector2.ONE*w/2,Vector2.ONE*w)
	app._text(mid,"S O W    C O U N T E R C L O C K W I S E",side*0.029,c.ivory,side*0.87,true)

func _die(at: Vector2, w: float, n: int) -> void:
	app._box(Rect2(at-Vector2.ONE*w/2,Vector2.ONE*w),c.ivory,w*0.17)
	for i in [[ ],[4],[0,8],[0,4,8],[0,2,6,8],[0,2,4,6,8],[0,2,3,5,6,8]][n]:
		app.draw_circle(at+Vector2(i%3-1,i/3-1)*w*0.28,w*0.081,c.ebony,true,-1,true)

func backgammon(v: Dictionary, board: Rect2, selected: int) -> void:
	var side := board.size.x
	var w := side/13.5
	var mid := board.get_center()
	var moves := {}
	for key in v.legal:
		var move: Array = v.legal[key]
		var src := int(move[0])
		moves[src] = "point%d" % src
	for key in v.legal:
		if v.legal[key][0]==selected:
			moves[int(v.legal[key][1])] = key
	app._box(board,c.wood,side*0.035,c.wood_edge)
	app._box(board.grow(-w*0.25),c.felt,0)  # square: the outer points stand in its corners, and would cover a curve
	app.draw_rect(Rect2(mid.x-w/2,board.position.y+w*0.13,w,side-w*0.26),c.wood)  # from wood to wood: clear of the board's outline
	for i in 24:
		var index := i if v.seat==0 else 23-i
		var top := index>=12
		var column := index-12 if top else 11-index
		var x := mid.x+(column-5.5+(-0.5 if column<6 else 0.5))*w
		var y := board.position.y+w*0.25 if top else board.end.y-w*0.25
		var step := w if top else -w
		var tip := Vector2(x,y+step*5)
		var paint: Color = c.brass if i%2==0 else c.terracotta
		var point := PackedVector2Array([Vector2(x-w*0.47,y),Vector2(x+w*0.47,y),tip])
		app.draw_colored_polygon(point,paint)
		app.draw_polyline(point,paint,1.0,true)  # round-ok: straight edges of a filled triangle, smoothed in its own colour
		if i in v.last or i==selected:
			app.draw_polyline(point+PackedVector2Array([point[0]]),c.pick,2,true)
		var count := absi(int(v.board[i]))
		for j in mini(count,5):
			_token(Vector2(x,y+step*(j+0.53)),w*0.46,v.board[i]>0,str(count) if count>5 and j==4 else "")
		if moves.has(i):
			app.hits[moves[i]]=Rect2(x-w/2,minf(y,tip.y),w,5*w)
			app.draw_circle(tip+Vector2(0,step*0.30),w*0.16,c.jade if str(moves[i]).begins_with("point") else c.pick,true,-1,true)
	for k in 2:
		var mine: bool = k==v.seat
		var count := int(v.bar[k])
		if count>0:
			var pos := mid+Vector2(0,(2 if mine else -2)*w)
			_token(pos,w*0.48,k==0,str(count))
			if mine and moves.has(BAR):
				app.hits[moves[BAR]]=Rect2(pos-Vector2.ONE*w,Vector2.ONE*2*w)
				app._ring(pos,w*0.57,c.pick,2)
	if not v.ready:
		return
	var yours: bool = v.seat==v.turn and v.result==""
	if v.dice.is_empty() and yours:
		app._button("roll","Roll dice",mid,5*w,1.39*w,true)
	else:
		for i in v.dice.size():
			_die(mid+Vector2((i-(v.dice.size()-1)*0.5)*1.42*w,0),1.16*w,int(v.dice[i]))
		if moves.has(OFF):
			app._button(moves[OFF],"Off",mid+Vector2(4.8*w,0),2.6*w,1.35*w,true)
