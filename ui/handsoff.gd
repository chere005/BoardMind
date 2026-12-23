## Draws a HandsOff table inside the board square from the view the website sent (server/api.php
## handsoffView): the waiting room, the game (the top card and the colour in force, the debt, the way round
## and the stock; every player's card count with the turn marked; this player's own hand, the cards that fit
## lit) and the end. Like ui/boards.gd it only draws and records hits in app.hits; ui/app.gd sends the moves.
## Hit ids: "card<id>" (a card in the hand that may be played), "board_deck" (switch deck), "board_name"
## (rename). Card faces are ivory in both themes, with the suit's ink from palette.json's colors (their light
## variants, which read on ivory); on the felt the brighter dark variants mark the colour in force.
extends RefCounted

const SUIT_INKS := ["red", "amber", "green", "blue"]
const WILD_INK := "purple"
var app
var c: Dictionary

func _init(screen: Control) -> void:
	app = screen
	c = app.colors

## The ink of a suit (-1 = a wild) on a card face, or (felt = true) on the dark felt.
func ink(suit: int, felt := false) -> Color:
	var key: String = WILD_INK if suit < 0 else SUIT_INKS[suit]
	return app.inks[key]["dark" if felt else "light"]

## Draws one line with _text at the largest size up to `px` that fits `width` (so a card's own words
## scale with the card rather than being squeezed); returns the width drawn.
func line(at: Vector2, label: String, px: float, ink_color: Color, width: float, strong := false, align := 0, title := false) -> float:
	var face: Font = app.heading if title else app.bold if strong else app.font
	var w := face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, roundi(px))).x
	if w > width and w > 0:
		px = floorf(px*width/w)
	return app._text(at, label, px, ink_color, width, strong, align, null, title)

func draw(v: Dictionary, board: Rect2) -> void:
	var s := board.size.x
	app._box(board, c.wood, s*0.035, c.wood_edge)
	var felt := board.grow(-s*0.02)
	app._box(felt, c.felt, s*0.025)
	match v.phase:
		"lobby": _waiting(v, felt)
		"over": _over(v, felt)
		_: _play(v, felt)

# The waiting room: who is seated, the deck and this player's name, with buttons to change them.
func _waiting(v: Dictionary, r: Rect2) -> void:
	var s := r.size.x
	var x := r.get_center().x
	app._text(Vector2(x, r.position.y+s*0.08), "HandsOff", s*0.065, c.ivory, s*0.8, true, 0, null, true)
	app._text(Vector2(x, r.position.y+s*0.14), "Empty your hand first  ·  %d to %d players" % [2, int(v.max)], s*0.036, Color(c.ivory, 0.8), s*0.9)
	_names(v, Rect2(r.position+Vector2(s*0.06, s*0.19), Vector2(s*0.88, s*0.48)), 0.105)
	_pills(v, r, r.position.y+s*0.79)

# Every seat's name, and once dealt its card count; the turn marked, "Last one" beside a player on one card.
func _names(v: Dictionary, area: Rect2, row: float) -> void:
	var s: float = area.size.x/0.88
	var players: Array = v.players
	var cols := 1 if players.size() <= 2 else 2
	var rows := ceili(players.size()/float(cols))
	var h := minf(s*row, area.size.y/maxf(rows, 1))
	var w := area.size.x/cols
	for k in players.size():
		var p: Dictionary = players[k]
		var cell := Rect2(area.position+Vector2((k/rows)*w, (k%rows)*h), Vector2(w, h)).grow(-h*0.06)
		var mine: bool = k == int(v.seat)
		var turn: bool = p.turn
		app._box(cell, c.pick if turn else Color(c.ivory, 0.1), cell.size.y*0.5)
		var ink_name: Color = c.dot if turn else c.ivory
		var px := cell.size.y*0.48
		var count := ""
		if v.phase != "lobby":
			count = str(int(p.cards))
		var right := cell.end.x-cell.size.y*0.4
		if count != "":
			right -= line(Vector2(right, cell.get_center().y), count, px, ink_name, cell.size.x*0.3, true, 1)+cell.size.y*0.25
		if p.last:
			var badge := "Last one"
			var bw: float = app._measure(badge, px*0.7, true)+cell.size.y*0.4
			var br := Rect2(Vector2(right-bw, cell.get_center().y-cell.size.y*0.3), Vector2(bw, cell.size.y*0.6))
			app._box(br, ink(0, true), br.size.y*0.5)
			line(br.get_center(), badge, px*0.7, c.dot, bw, true)
			right = br.position.x-cell.size.y*0.2
		var label: String = str(p.name)+("  (you)" if mine else "")
		var left := cell.position.x+cell.size.y*0.45
		line(Vector2(left, cell.get_center().y), label, px, ink_name, right-left, mine, -1)

# The deck and name buttons under the names (only the deck's owner of the table can switch it between games).
# With one deck there is nothing to switch: the name button stands alone in the middle.
func _pills(v: Dictionary, r: Rect2, y: float) -> void:
	var s := r.size.x
	var h := maxf(s*0.12, 46*app.u)
	var w := (s*0.88-s*0.04)/2
	var x0 := r.position.x+s*0.06
	var name_x := r.get_center().x
	if v.decks.size() > 1:
		app._button("board_deck", "Deck: "+str(v.tone).capitalize(), Vector2(x0+w/2, y), w, h)
		name_x = x0+w*1.5+s*0.04
	app._button("board_name", "Name: "+app.net.player_name if app.net.player_name != "" else "Your name", Vector2(name_x, y), w, h)
	app._text(Vector2(r.get_center().x, y+h*0.85), str(v.title), s*0.032, Color(c.ivory, 0.75), s*0.9)

func _over(v: Dictionary, r: Rect2) -> void:
	var s := r.size.x
	var x := r.get_center().x
	var winner := ""
	for p: Dictionary in v.players:
		if int(p.cards) == 0:
			winner = p.name
	var mine: bool = int(v.players[int(v.seat)].cards) == 0
	app._text(Vector2(x, r.position.y+s*0.075), "Hand empty", s*0.04, Color(c.ivory, 0.8), s*0.8)
	app._text(Vector2(x, r.position.y+s*0.14), "You win" if mine else winner+" wins", s*0.075, c.pick, s*0.86, true, 0, null, true)
	_names(v, Rect2(r.position+Vector2(s*0.06, s*0.2), Vector2(s*0.88, s*0.48)), 0.1)
	_pills(v, r, r.position.y+s*0.79)

func _play(v: Dictionary, r: Rect2) -> void:
	var s := r.size.x
	var pad := s*0.04
	# the top card and the state beside it
	var ch := s*0.27
	var top := Rect2(r.position+Vector2(pad, pad), Vector2(ch*0.72, ch))
	card(top, v.top, false)
	var colour := int(v.colour)
	var x := top.end.x+pad
	var w := r.end.x-pad-x
	var lines: Array = [[str(v.suits[colour]), ink(colour, true), true]]
	if int(v.owed) > 0:
		lines.append(["Debt  %d cards" % int(v.owed), ink(0, true), true])
	lines.append([("Clockwise" if v.clockwise else "Anticlockwise"), Color(c.ivory, 0.8), false])
	lines.append(["Stock  %d" % int(v.stock), Color(c.ivory, 0.8), false])
	var step := ch/4.0
	for k in lines.size():
		var y := top.position.y+step*(k+0.5)
		var left := x
		if k == 0:
			app.draw_circle(Vector2(x+step*0.22, y), step*0.22, ink(colour, true), true, -1, true)
			left += step*0.55
		line(Vector2(left, y), lines[k][0], step*0.56, lines[k][1], x+w-left, lines[k][2], -1)
	# the players
	_names(v, Rect2(Vector2(r.position.x+pad, top.end.y+pad*0.5), Vector2(s-2*pad, s*0.25)), 0.09)
	# the hand
	var hand: Array = v.hand
	var area := Rect2(Vector2(r.position.x+pad, r.position.y+s*0.6), Vector2(s-2*pad, s*0.4-pad))
	if v.players.size() <= 2:
		area = Rect2(Vector2(r.position.x+pad, r.position.y+s*0.53), Vector2(s-2*pad, s*0.47-pad))
	var yours: bool = int(v.turn) == int(v.seat)
	var cols := 4
	var gap := s*0.015
	while cols < 10 and ceili(hand.size()/float(cols))*(area.size.x/cols*1.05) > area.size.y:
		cols += 1
	var rows := maxi(1, ceili(hand.size()/float(cols)))
	var cw := (area.size.x-(cols-1)*gap)/cols
	var rh := minf(cw*1.05, (area.size.y-(rows-1)*gap)/rows)
	for k in hand.size():
		var cr := Rect2(area.position+Vector2((k%cols)*(cw+gap), (k/cols)*(rh+gap)), Vector2(cw, rh))
		var ok: bool = hand[k].ok and yours
		card(cr, hand[k], yours and not ok)
		if ok:
			app.hits["card%d" % int(hand[k].id)] = cr

## One card in a rectangle: ivory, its suit's ink on the rim and the words; a number large with the suit
## under it, an action card's name, a wild in purple. `dim` greys a card that does not fit now.
func card(r: Rect2, face: Dictionary, dim: bool) -> void:
	var suit := int(face.s)
	var tint := ink(suit)
	var small := minf(r.size.x, r.size.y)
	app._box(r, c.ivory, small*0.12, tint, null, small*0.04)
	if small*0.06 >= 2.0*app.RING:  # the inner rim, where it stands clear of the card's own outline: on a small card the two would join
		app._box(r.grow(-small*0.06), Color.TRANSPARENT, small*0.08, Color(tint, 0.55))
	var words: String = face.n
	var centre := r.get_center()
	if face.k == "number":
		line(centre-Vector2(0, r.size.y*0.08), str(int(face.v)), small*0.5, tint, r.size.x*0.8, true, 0, true)
		line(Vector2(centre.x, r.end.y-r.size.y*0.17), words.get_slice(" ", 0), small*0.17, tint, r.size.x*0.84, true)
	else:
		var name := words
		if suit >= 0:
			name = words.substr(words.find(" ")+1)
			line(Vector2(centre.x, r.end.y-r.size.y*0.17), words.get_slice(" ", 0), small*0.17, tint, r.size.x*0.84, true)
		var parts: Array = app._halves(name) if app._measure(name, small*0.22, true) > r.size.x*0.84 else [name, ""]
		var y := centre.y-r.size.y*(0.06 if suit >= 0 else 0.0)
		if parts[1] == "":
			line(Vector2(centre.x, y), parts[0], small*0.22, tint, r.size.x*0.84, true)
		else:
			line(Vector2(centre.x, y-small*0.12), parts[0], small*0.2, tint, r.size.x*0.84, true)
			line(Vector2(centre.x, y+small*0.12), parts[1], small*0.2, tint, r.size.x*0.84, true)
		if suit < 0:  # a wild: the four colours along its foot
			for i in 4:
				app.draw_circle(Vector2(centre.x+(i-1.5)*small*0.14, r.end.y-r.size.y*0.15), small*0.045, ink(i), true, -1, true)
	if dim:
		app._box(r, Color(c.felt, 0.55), small*0.12)
