## Headless checks that BoardMind always opens on the lobby and never strands anyone: a damaged or stale
## seat.cfg and start.cfg, a website that is down, slow, confused or says the table is gone, and a way
## out of every dialog and table. No server needed: a tiny answer machine on loopback plays the website.
## Run: Godot --headless --path . -s tests/launch.gd   (exit code 0 only if every check passes)
## seat.cfg and start.cfg go to the cache folder, never to user://.
extends SceneTree

const App := preload("res://ui/app.gd")
const Session := preload("res://ui/session.gd")
const START := "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR"

var _failed := 0
var _started := 0
var _seat := OS.get_cache_dir().path_join("boardmind-%d-seat.cfg" % OS.get_process_id())
var _boot := OS.get_cache_dir().path_join("boardmind-%d-start.cfg" % OS.get_process_id())
var _server := TCPServer.new()
var _clients: Array = []
var _answer := Callable()  # func(request: Dictionary) -> [status, body text]; empty = leave the request hanging
var _seen: Array = []  # the requests the website got

func _initialize() -> void:
	_started = Time.get_ticks_msec()
	App.start_path = ""
	var port := 18770
	while _server.listen(port, "127.0.0.1") != OK:
		port += 1
	_answer = func(_r: Dictionary) -> Array: return [200, "{}"]
	await process_frame  # a size set before the first frame is lost (the window starts at 64 x 64)
	await _wakes()
	for size in [Vector2i(393, 852), Vector2i(1280, 800)]:
		root.size = size
		await _seat_file(size)
		await _kept(size)
		await _boot_file(size)
		await _website(size, port)
		await _ways_out(size, port)
		await _move_list(size, port)
		await _difficulty(size, port)
		await _handsoff(size, port)
		await _results(size, port)
		await _tap(size, port)
	for size in [Vector2i(393, 852), Vector2i(852, 393), Vector2i(768, 1024), Vector2i(1280, 800), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(1024, 600), Vector2i(340, 500)]:
		root.size = size
		await _screen_fit(size)
		await _info(size)
	_web_page()
	# phones on their side and upright, with the notch and home bar taken off (headless has no safe area)
	for phone in [[Vector2i(852, 393), Rect2(59, 0, 734, 372)], [Vector2i(844, 390), Rect2(47, 0, 750, 369)], [Vector2i(667, 375), Rect2(0, 0, 667, 375)], [Vector2i(393, 852), Rect2(0, 59, 393, 759)]]:
		root.size = phone[0]
		await _screen_fit(phone[0], phone[1])
	_server.stop()
	print("%d failed" % _failed)
	quit(1 if _failed else 0)

# Watchdog: a script error inside an await would otherwise hang the run. Also plays the website.
func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - _started > 90000:
		print("FAIL  timeout")
		quit(2)
	_play_website()
	return false

func _check(label: String, ok: bool) -> void:
	print(("ok    " if ok else "FAIL  ") + label)
	if not ok:
		_failed += 1

func _play_website() -> void:
	while _server.is_connection_available():
		_clients.append({"peer": _server.take_connection(), "data": PackedByteArray()})
	for c: Dictionary in _clients.duplicate():
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(c)
			continue
		var waiting := peer.get_available_bytes()
		if waiting > 0:
			var got := peer.get_data(waiting)
			var data: PackedByteArray = c["data"]
			data.append_array(got[1])
			c["data"] = data
		var text: String = c["data"].get_string_from_utf8()
		var end := text.find("\r\n\r\n")
		if end < 0 or c.get("done", false):
			continue
		var length := int(text.substr(0, end).to_lower().get_slice("content-length:", 1).get_slice("\r\n", 0).strip_edges())
		var body := text.substr(end + 4)
		if body.to_utf8_buffer().size() < length:
			continue
		c["done"] = true
		var request: Variant = JSON.parse_string(body)
		_seen.append(request)
		if _answer.is_null():
			continue  # a website that never answers
		var reply: Array = _answer.call(request if request is Dictionary else {})
		if reply[0] == 0:
			peer.disconnect_from_host()  # a connection that drops
			_clients.erase(c)
			continue
		var bytes: PackedByteArray = str(reply[1]).to_utf8_buffer()
		var head := "HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [reply[0], bytes.size()]
		peer.put_data(head.to_utf8_buffer() + bytes)
		peer.disconnect_from_host()
		_clients.erase(c)

func _table(game := "chess", room := "123456") -> String:
	# as the website sends it: the chess board is one string and no moves is [] rather than {}
	var data := {"game": game, "room": room, "seat": 0, "turn": 0, "ready": true, "board": START, "check": false, "legal": [], "history": [], "ply": 0, "version": 3, "last": [], "result": "", "offer": -1, "again": -1, "claim": ""}
	if game == "mancala":
		data["board"] = [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0]
		data["note"] = ""
		data["legal"] = {"pit0": [0]}
	elif game == "backgammon":
		data["board"] = range(24).map(func(_i: int) -> int: return 0)
		data.merge({"bar": [0, 0], "off": [0, 0], "dice": [3, 4], "note": ""})
	return JSON.stringify(data)

# A HandsOff view as the website sends it: n players with long names, this seat holding `cards` cards.
func _hands_view(phase := "play", n := 4, cards := 7, solo := false, long := false) -> Dictionary:
	var players := []
	for k in n:
		players.append({"name": ["Wilhelmina Fox", "Bartholomew Q", "AI 1", "Maximiliana Z", "Ann", "Bo", "Cy", "Dee"][k], "cards": cards if phase != "lobby" else 0, "turn": phase == "play" and k == 1, "last": phase == "play" and k == 2, "ai": k == 2})
	if phase == "over":
		players[1]["cards"] = 0
	var hand := []
	if phase != "lobby":
		for k in cards:
			var id: int = [0, 21, 42, 63, 14, 36, 58, 18, 80, 84, 5, 27, 49, 71, 16, 38, 60, 78, 81, 85][k % 20]
			var card := _hand_card(id, long)
			card["ok"] = k % 3 == 0
			hand.append(card)
	var v := {"game": "handsoff", "room": "123456", "seat": 0, "version": 5, "phase": phase, "ready": n >= 2, "players": players, "turn": 1, "tone": "tame", "decks": ["tame", "sick"], "title": "Get rid of your snacks before the picnic ends", "suits": ["Jam", "Custard", "Pickle", "Jelly"], "result": "Bartholomew Q wins" if phase == "over" else "", "canStart": phase != "play" and n >= 2, "hand": hand, "log": [], "last": [], "max": 8, "solo": solo}
	if phase != "lobby":
		v.merge({"top": {"id": 84, "s": -1, "k": "grab4", "v": 0, "n": "Food Fight +4"}, "colour": 2, "owed": 4, "clockwise": false, "stock": 61, "log": ["Maximiliana Z played Food Fight +4 (Pickle), and a long note to see it wrap"]}, true)
	if long:  # the bakery theme: the longest suit and card names a table can show
		v.merge({"theme": 4, "title": "Sell your bakes before the shop shuts", "suits": ["Cherry", "Honey", "Lime", "Blueberry"]}, true)
		if phase != "lobby":
			v.merge({"top": {"id": 84, "s": -1, "k": "grab4", "v": 0, "n": "Sprinkle Storm +4"}, "log": ["Maximiliana Z played Sprinkle Storm +4 (Blueberry), and a long note to see it wrap"]}, true)
	if phase == "play":
		v.merge({"canDraw": false, "drawLabel": "Take 4", "canPass": false, "canCall": false, "catch": {"seat": 2, "name": "AI 1"}, "skipIn": 0.0}, true)
	return v

# A card as the website describes it, in the tame deck's words.
func _hand_card(id: int, long := false) -> Dictionary:
	var suits := ["Cherry", "Honey", "Lime", "Blueberry"] if long else ["Jam", "Custard", "Pickle", "Jelly"]
	if id >= 80:
		return {"id": id, "s": -1, "k": "burn" if id < 84 else "grab4", "v": 0, "n": ("Oven Fire" if long else "Bonfire") if id < 84 else ("Sprinkle Storm +4" if long else "Food Fight +4")}
	var r := id % 20
	var kind: String = "number" if r < 14 else ["block", "flip", "grab"][(r - 14) / 2]
	var names := {"block": "Burnt Crust", "flip": "Pancake Flip", "grab": "Crumbs +2"} if long else {"block": "Nope", "flip": "Boomerang", "grab": "Splat +2"}
	var words: String = str(r / 2 + 1) if kind == "number" else names[kind]
	return {"id": id, "s": id / 20, "k": kind, "v": r / 2 + 1 if kind == "number" else 0, "n": suits[id / 20] + " " + words}

## Tap to join: an open table is offered to an iPhone held next to this one, and only while it can be joined; a code
## that arrives opens the code window, over a game too, and joins only when the player says so.
func _tap(size: Vector2i, port: int) -> void:
	var where := "tap at %dx%d: " % [size.x, size.y]
	DirAccess.remove_absolute(_seat)
	_check(where + "off anywhere but on an iPhone", not TapJoin.available() and TapJoin.take() == "")
	var folder := OS.get_cache_dir().path_join("boardmind-%d-tap" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var offer := folder.path_join(TapJoin.OFFER)
	var received := folder.path_join(TapJoin.RECEIVED)
	var offered := func() -> String: return FileAccess.get_file_as_string(offer) if FileAccess.file_exists(offer) else ""
	var arrive := func(text: String) -> void: _write(received, text.to_utf8_buffer())
	TapJoin.folder = folder
	TapJoin.offer("999999")  # left behind by a killed app
	arrive.call("654321")
	var app := await _open(port)
	var net = app.net
	_check(where + "a code that opened the app waits in the code window", app.dialog == "join" and app.code == "654321" and app.texts.has("654321") and net.pending == "" and net.view.is_empty() and not FileAccess.file_exists(received))
	_check(where + "the lobby offers no table, an old one neither, only to come along", offered.call() == TapJoin.LOBBY)
	var waiting: Dictionary = JSON.parse_string(_table())
	waiting["ready"] = false
	var tables := {"123456": waiting, "654321": JSON.parse_string(_table("chess", "654321"))}
	_answer = func(r: Dictionary) -> Array:
		var asked := "123456" if r.get("action") == "create" else str(r.get("room"))
		return [200, JSON.stringify(tables[asked] if tables.has(asked) else {"error": Session.ROOM_GONE})]
	_seen.clear()
	_action(app, "go")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_check(where + "Join takes the seat and closes the window", _seen[0].get("action") == "join" and _seen[0].get("room") == "654321" and net.room == "654321" and app.dialog == "")
	_check(where + "a full table is not offered", offered.call() == "")
	_action(app, "leave")
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_check(where + "a table waiting for a player is offered, and says how", offered.call() == "123456 1" and " ".join(app.texts).contains("two iPhones"))
	waiting["ready"] = true
	waiting["version"] = 4
	await _until(func() -> bool: return net.view.ready)
	_check(where + "until someone sits down", offered.call() == "")
	app.picked = 12
	app.moves_open = true
	arrive.call("654321")
	await _until(func() -> bool: return app.dialog == "join", 3000)  # nothing tells the app: it looks
	await _frames()
	_check(where + "a code that comes during a game asks over it, and says what joining does", app.dialog == "join" and app.code == "654321" and net.room == "123456" and app.picked == -1 and not app.moves_open and app.texts.has("Joining leaves the game you are in."))
	waiting["version"] = 5
	await _until(func() -> bool: return net.view.version == 5.0)
	_check(where + "the other player's move leaves the question open", app.dialog == "join" and app.code == "654321")
	_click(app, app.hits["cancel"].get_center())
	await _frames()
	_check(where + "Cancel goes on with the game", app.dialog == "" and net.room == "123456" and not net.view.is_empty())
	arrive.call("222222")
	app._take_tapped()
	_action(app, "go")
	await _until(func() -> bool: return app._refused != "")
	waiting["version"] = 6
	await _until(func() -> bool: return net.view.get("version") == 6.0)
	await _frames()
	_check(where + "a table that is gone says so and keeps the game", app.dialog == "join" and app.texts.has(Session.ROOM_GONE) and net.room == "123456" and not net.view.is_empty())
	tables["654321"]["version"] = 6  # the same number as the table on screen
	arrive.call("654321")
	app._take_tapped()
	_action(app, "go")
	await _until(func() -> bool: return net.room == "654321")
	await _frames()
	_check(where + "Join goes straight to the other table", app.dialog == "" and net.view.room == "654321")
	arrive.call("654321")
	app._take_tapped()
	_check(where + "the table it is already at opens nothing", app.dialog == "" and not FileAccess.file_exists(received))
	_action(app, "leave")
	app.dialog = "told"
	arrive.call("654321")
	app._take_tapped()
	_check(where + "a code waits for a message on screen to be read", app.dialog == "told" and FileAccess.file_exists(received))
	_action(app, "cancel")
	app._take_tapped()
	_check(where + "and then comes up", app.dialog == "join" and app.code == "654321")
	_action(app, "cancel")
	for bad: String in ["", "12345", "1234567", "012345", "+12345", "abcdef"]:
		arrive.call(bad)
		app._take_tapped()
		await _frames()
		_check(where + "'%s' is no code: dropped, nothing opens" % bad, _lobby(app) and not FileAccess.file_exists(received))
	# HandsOff seats more than two: open until the deal or the last seat, and again after the game
	for state: Array in [["lobby", 3, false, "123456"], ["lobby", 8, false, ""], ["play", 4, false, ""], ["over", 4, false, "123456"], ["over", 4, true, ""]]:
		net.view = _hands_view(state[0], state[1], 7, state[2])
		_check(where + "HandsOff, %s with %d%s: %s" % [state[0], state[1], " vs AI" if state[2] else "", "offered" if state[3] else "not offered"], app.open_table() == state[3])
	net.leave()
	await _sync(app, where, folder, offered, arrive)
	await _close(app)
	TapJoin.offer("")
	TapJoin.folder = ""
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(_seat)

# The same phones once they agree by themselves: whoever has to move goes without a question, unless others would be left.
func _sync(app: Node, where: String, folder: String, offered: Callable, arrive: Callable) -> void:
	var net = app.net
	var agree := func(text: String) -> void:
		_write(folder.path_join(TapJoin.SYNCED), text.to_utf8_buffer())
		app._take_tapped()
	var mine: Dictionary = JSON.parse_string(_table())
	mine["ready"] = false
	var theirs: Dictionary = JSON.parse_string(_table("chess", "654321"))
	var hands := _hands_view("lobby", 3, 7, false)
	var tables := {"123456": mine, "654321": theirs, "777777": hands}
	hands["room"] = "777777"
	_answer = func(r: Dictionary) -> Array:
		var asked := "123456" if r.get("action") == "create" else str(r.get("room"))
		return [200, JSON.stringify(tables[asked] if tables.has(asked) else {"error": Session.ROOM_GONE})]
	_seen.clear()
	arrive.call("222222")  # someone pressed Share too
	agree.call("654321")
	_check(where + "from the lobby the agreed table is joined at once, whatever link came with it", net.pending == "join" and app.code == "654321" and not FileAccess.file_exists(folder.path_join(TapJoin.RECEIVED)))
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_check(where + "and the window closes", net.room == "654321" and app.dialog == "" and not _seen[0].has("from"))
	_action(app, "leave")
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	agree.call("123456")
	_check(where + "the phone already at that table stays", app.dialog == "" and net.pending in ["", "poll"] and net.room == "123456")
	_seen.clear()
	agree.call("654321")
	await _until(func() -> bool: return net.room == "654321")
	await _frames()
	var join: Array = _seen.filter(func(r: Dictionary) -> bool: return r.get("action") == "join")
	_check(where + "one waiting alone goes to the other table, and says where from", app.dialog == "" and join.size() == 1 and join[0].get("from") == "123456")
	agree.call("123456")
	await _frames()
	_check(where + "a game under way asks first", app.dialog == "join" and app.code == "123456" and net.room == "654321" and net.pending in ["", "poll"])
	_action(app, "cancel")
	_action(app, "leave")
	agree.call("222222")
	await _until(func() -> bool: return net.pending == "")
	await _frames()
	_check(where + "a table that is gone says so", app.dialog == "join" and app.texts.has(Session.ROOM_GONE) and net.view.is_empty())
	_action(app, "cancel")
	agree.call("777777")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_check(where + "HandsOff offers its table with how many sit there", offered.call() == "777777 3")
	agree.call("654321")
	_check(where + "leaving other people asks first", app.dialog == "join" and net.room == "777777" and net.pending in ["", "poll"])
	_action(app, "cancel")
	net.leave()
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	arrive.call("654321")
	app._take_tapped()
	_check(where + "both sent a link: it asks", app.dialog == "join")
	mine["ready"] = true
	mine["version"] = 9
	await _until(func() -> bool: return net.view.get("ready") == true)
	await _frames()
	_check(where + "until the other player sits down here", app.dialog == "" and net.room == "123456")
	net.leave()

## HandsOff in the lobby and at its tables: the game is offered, a damaged view never opens a table, the
## buttons say what each state allows and send the moves the website takes, a wild asks for its colour,
## the name window saves the name, and QuipMind's or JestMind's saved name and deck carry over once.
func _handsoff(size: Vector2i, port: int) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	DirAccess.remove_absolute(_seat)
	var app := await _open(port)
	var net = app.net
	_check(where + "the lobby offers HandsOff with the other games", app.hits.has("handsoff") and app.texts.has("HandsOff"))
	var answer := {}  # what the website sends; changed in place, since the answer machine holds this one
	_answer = func(_r: Dictionary) -> Array: return [200, JSON.stringify(answer)]
	for bad: Array in [["players", []], ["seat", 9], ["hand", [{"id": 3}]], ["top", null], ["suits", ["a"]], ["phase", "dancing"]]:
		_become(answer, _hands_view())
		answer[bad[0]] = bad[1]
		_action(app, "handsoff")
		await _until(func() -> bool: return net.pending == "")
		_check(where + "a HandsOff view with a bad %s never opens a table" % bad[0], _lobby(app) and net.notice != "")
	_become(answer, _hands_view("lobby", 3))
	_seen.clear()
	_action(app, "handsoff")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	var asked: Array = _seen.filter(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "create")
	_check(where + "a new HandsOff table asks for the deck and sends the name, as a client that draws it", asked.size() == 1 and asked[0].get("game") == "handsoff" and asked[0].get("deck") == "tame" and asked[0].has("name") and asked[0].get("client") == 2)
	_check(where + "the waiting room lists the seats with a way to share, start, switch deck and rename", app.texts.has("Wilhelmina Fox  (you)") and app.hits.has("share") and app.hits.has("start") and app.hits.has("board_deck") and app.hits.has("board_name"))
	var one: Dictionary = net.view
	var middle: float = (app.hits["board_deck"].get_center().x + app.hits["board_name"].get_center().x) / 2
	net.view = one.merged({"decks": ["tame"]}, true)
	app.queue_redraw()
	await _frames()
	_check(where + "with one deck there is no deck to switch, and Name stands in the middle", not app.hits.has("board_deck") and absf(app.hits["board_name"].get_center().x - middle) < 1.0)
	net.view = one
	app.queue_redraw()
	await _frames()
	_seen.clear()
	_click(app, app.hits["board_deck"].get_center())
	await _until(func() -> bool: return net.pending == "")
	_check(where + "Deck switches the table's deck and remembers it", net.deck == "sick" and _seen.any(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "deck" and r.get("deck") == "sick"))
	net.set_deck("tame")
	await _until(func() -> bool: return net.pending == "")
	_click(app, app.hits["board_name"].get_center())
	await _frames()
	_check(where + "Name opens the name window with its field", app.dialog == "name" and app.name_edit.visible and app.area.encloses(Rect2(app.name_edit.position, app.name_edit.size)))
	app.name_edit.text = "Zed\tthe  Great and Powerful"  # the field stops at 14 characters
	_seen.clear()
	_click(app, app.hits["name_ok"].get_center())
	await _until(func() -> bool: return net.pending == "")
	await _frames()
	_check(where + "Save keeps one clean line of at most 14 characters and renames the seat", app.dialog == "" and not app.name_edit.visible and net.player_name == "Zed the Great" and _seen.any(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "name" and r.get("name") == "Zed the Great"))
	# the game: a lit card plays, a wild asks for its colour first
	_become(answer, _hands_view("play", 4, 7))
	answer["turn"] = 0
	answer["players"][0]["turn"] = true
	answer["players"][1]["turn"] = false
	answer.merge({"owed": 0, "canDraw": true, "drawLabel": "Draw", "catch": null, "skipIn": -1.0}, true)
	answer["hand"][1]["ok"] = true
	answer["hand"][3]["ok"] = false
	answer["hand"][0]["ok"] = true
	answer["hand"][6]["ok"] = false
	answer["version"] = 6
	answer["hand"][2]["ok"] = false
	answer["hand"][4]["ok"] = false
	answer["hand"][5]["ok"] = false
	net.send("poll")
	await _until(func() -> bool: return net.view.get("phase") == "play")
	await _frames()
	_check(where + "on your turn the cards that fit are lit and Draw is offered", app.hits.has("card0") and app.hits.has("card21") and not app.hits.has("card42") and app.hits.has("hdraw") and app.texts.has("Your turn"))
	var wild := {"id": 84, "s": -1, "k": "grab4", "v": 0, "n": "Food Fight +4", "ok": true}
	answer["hand"].append(wild)
	answer["version"] = 7
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 7)
	await _frames()
	_seen.clear()
	_click(app, app.hits["card84"].get_center())
	await _frames()
	_check(where + "a lit wild opens the colour window and sends nothing yet", app.dialog == "colour" and app.choosing == 84 and _seen.filter(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "move").is_empty())
	var inside := true
	for id: String in app.hits:
		inside = inside and app.area.grow(0.5).encloses(app.hits[id])
	_check(where + "the colour window fits with a button per suit and a Cancel", inside and app.hits.has("colour0") and app.hits.has("colour3") and app.hits.has("cancel"))
	_click(app, app.hits["colour2"].get_center())
	await _until(func() -> bool: return net.pending == "")
	_check(where + "a colour plays the wild naming it", app.dialog == "" and _seen.any(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "move" and r.get("move") == "play:84:2"))
	_seen.clear()
	answer["version"] = 8
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 8)
	await _frames()
	_click(app, app.hits["card0"].get_center())
	await _until(func() -> bool: return net.pending == "")
	_check(where + "a lit card plays at once", _seen.any(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "move" and r.get("move") == "play:0"))
	# another player's turn: Catch, then Skip once the wait is over
	_become(answer, _hands_view("play", 4, 7))
	answer["version"] = 9
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 9)
	await _frames()
	_check(where + "on another's turn no card is lit, and a player on one card can be caught", not app.hits.keys().any(func(id: String) -> bool: return id.begins_with("card")) and app.hits.has("hcatch") and app.texts.has("Catch AI 1"))
	answer.merge({"catch": null, "skipIn": 0.6, "version": 10}, true)
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 10)
	await _frames()
	_check(where + "Skip waits while the player may still be thinking", not app.hits.has("hskip"))
	await _until(func() -> bool: return app.hits.has("hskip"), 3000)
	_check(where + "and then shows by itself", app.hits.has("hskip") and app.texts.has("Skip Bartholomew Q"))
	_seen.clear()
	_click(app, app.hits["hskip"].get_center())
	await _until(func() -> bool: return net.pending == "")
	_check(where + "Skip asks the website to pass them over", _seen.any(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "skip"))
	answer.merge({"canCall": true, "version": 11}, true)
	answer["players"][0]["last"] = true
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 11)
	await _frames()
	_check(where + "on one card you are offered Last one!", app.hits.has("hcall") and app.texts.has("Last one!"))
	_become(answer, _hands_view("over", 4))
	answer["version"] = 12
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 12)
	await _frames()
	_check(where + "the end names the winner and offers a new game", app.texts.has("Bartholomew Q wins") and app.hits.has("again") and app.texts.has("Bartholomew Q won"))
	# leaving: from the waiting room the seat is given up; during a game it is kept
	_become(answer, _hands_view("lobby", 3))
	answer["version"] = 13
	net.send("poll")
	await _until(func() -> bool: return int(net.view.version) == 13)
	_answer = func(_r: Dictionary) -> Array: return [200, "{\"error\":\"You left this table.\"}"]
	_click(app, app.hits["leave"].get_center())
	await _until(func() -> bool: return net.view.is_empty() and net.pending == "")
	await _frames()
	_check(where + "Tables in the waiting room gives up the seat and returns quietly to the lobby", _lobby(app) and net.notice == "" and net.room == "")
	await _close(app)
	# a name and deck saved by QuipMind or JestMind, read once
	var earlier := OS.get_cache_dir().path_join("boardmind-%d-earlier" % OS.get_process_id())
	for app_dir in ["SickMind", "JestMind"]:
		DirAccess.make_dir_recursive_absolute(earlier.path_join(app_dir))
	_write(earlier.path_join("SickMind/start.cfg"), "[handsoff]\ntone=\"sick\"\nname=\"Old Name\"\n".to_utf8_buffer())
	OS.delay_msec(1100)
	_write(earlier.path_join("JestMind/start.cfg"), "[handsoff]\nname=\"Jest\\u0007Name that is long\"\n".to_utf8_buffer())
	DirAccess.remove_absolute(_seat)
	var fresh = Session.new()
	fresh.path = _seat
	fresh.earlier_dir = earlier
	root.add_child(fresh)
	_check(where + "a first launch takes HandsOff's name from the newer of QuipMind and JestMind, and the deck from QuipMind", fresh.player_name == "Jest Name that" and fresh.deck == "sick")
	fresh._save()
	fresh.queue_free()
	_write(earlier.path_join("JestMind/start.cfg"), "[handsoff]\nname=\"Another\"\n".to_utf8_buffer())
	fresh = Session.new()
	fresh.path = _seat
	fresh.earlier_dir = earlier
	root.add_child(fresh)
	_check(where + "after that BoardMind keeps its own", fresh.player_name == "Jest Name that" and fresh.deck == "sick")
	fresh.queue_free()
	for f in ["SickMind/start.cfg", "JestMind/start.cfg", "SickMind", "JestMind", ""]:
		DirAccess.remove_absolute(earlier.path_join(f))
	DirAccess.remove_absolute(_seat)
	await _frames()

# Finished games as the website sends them: [what, view, headline, how it ended, texts the numbers must show].
func _ends() -> Array:
	var chess: Dictionary = JSON.parse_string(_table())
	chess.merge({"result": "White wins by checkmate", "ply": 41, "history": range(41).map(func(_i: int) -> String: return "e4")}, true)
	var drawn: Dictionary = chess.merged({"result": "Draw by insufficient material", "again": 1}, true)
	var mancala: Dictionary = JSON.parse_string(_table("mancala"))
	mancala.merge({"result": "Black wins  ·  19–29", "board": [0, 0, 0, 0, 0, 0, 19, 0, 0, 0, 0, 0, 0, 29], "legal": [], "solo": true}, true)
	var backgammon: Dictionary = JSON.parse_string(_table("backgammon"))
	backgammon.merge({"seat": 1, "result": "White wins by backgammon", "off": [15, 3], "dice": []}, true)
	var eight := _hands_view("over", 8)
	for k in 8:
		eight["players"][k]["cards"] = [3, 0, 12, 1, 5, 0, 2, 7][k]  # Bo (seat 5) sat down after the deal
	var widest := _hands_view("over", 2, 20)
	widest["players"][1]["name"] = "WWWWWWWWWWWWWW"
	widest["result"] = "WWWWWWWWWWWWWW wins"
	return [
		["chess", chess, "You won", "by checkmate", ["21", "Moves"]],
		["chess, asked for a rematch", drawn, "Draw", "by insufficient material", ["21", "Moves", "They want a rematch"]],
		["mancala vs AI", mancala, "AI won", "", ["Stones in store", "19", "You", "29", "AI"]],
		["backgammon", backgammon, "They won", "by backgammon", ["Checkers off", "3", "You", "15", "Opponent"]],
		["HandsOff with four", _hands_view("over", 4), "Bartholomew Q won", "", ["Cards left", "Bartholomew Q", "0", "You", "AI 1", "Maximiliana Z"]],
		["HandsOff with eight", eight, "Bartholomew Q won", "", ["Cards left", "Maximiliana Z", "joined"]],
		["HandsOff with the widest name", widest, "WWWWWWWWWWWWWW won", "", ["Cards left", "20"]],
	]

## The results screen: it opens by itself once for each game that ends, a beat after the end or at once at a table
## already over, says who won, how, and the game's numbers, follows a rematch while it is open, and every way out
## of it works. Another window that is open is never replaced.
func _results(size: Vector2i, port: int) -> void:
	var where := "at %dx%d: results: " % [size.x, size.y]
	_clear()
	var app := await _open(port)
	var net = app.net
	_check(where + "the final board is seen for a second and a half", app.beat == 1.5)
	app.beat = 0.3
	var answer := {}
	_answer = func(_r: Dictionary) -> Array: return [200, JSON.stringify(answer)]
	var poll := func(version: int, change := {}) -> void:
		answer.merge(change, true)
		answer["version"] = version
		net.send("poll")
		await _until(func() -> bool: return int(net.view.get("version", -1)) == version and net.pending == "")
		await _frames()
	for end: Array in _ends():
		_become(answer, end[1])
		_action(app, answer["game"])
		await _until(func() -> bool: return not net.view.is_empty())
		await _frames()
		_check(where + "%s: a table already over shows them at once" % end[0], app.dialog == "results")
		_check(where + "%s: who won, how and the numbers %s" % [end[0], app.texts], app.texts.has(end[2]) and (end[3] == "" or app.texts.has(end[3])) and end[4].all(func(t: String) -> bool: return app.texts.has(t)))
		_key(KEY_ESCAPE)
		await _frames()
		_check(where + "%s: Escape shows the final board with both ways on" % end[0], app.dialog == "" and not net.view.is_empty() and app.hits.has("results") and app.hits.has("again"))
		net.leave()
		await _frames()
	var eight: Dictionary = _ends()[5][1]
	_check(where + "HandsOff lists the winner, then the fewest cards, and last who sat down since", app.final_numbers(eight)["rows"].map(func(r: Array) -> String: return r[1]) == ["0", "1", "2", "3", "5", "7", "12", "joined"])
	eight["seat"] = 5
	_check(where + "and who sat down since did not win", app.outcome(eight)["head"] == "Bartholomew Q won")
	# a game that ends at the open table, with a friend
	_become(answer, JSON.parse_string(_table()))
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_check(where + "none while the game goes on", app.dialog == "" and not app.hits.has("results"))
	app.moves_open = true
	await poll.call(4, {"result": "Black wins by resignation", "ply": 9})
	_check(where + "the end shows the board first", app.dialog == "" and app.hits.has("again"))
	await _until(func() -> bool: return app.dialog == "results", 3000)
	await _frames()
	_check(where + "then they open by themselves, over the move list", app.dialog == "results" and not app.moves_open and app.texts.has("They won") and app.texts.has("by resignation") and app.texts.has("5"))
	await poll.call(5, {"again": 1})
	_check(where + "a rematch the other asks for shows while they are open", app.dialog == "results" and app.texts.has("They want a rematch") and app.texts.has("Switch sides and play"))
	_seen.clear()
	answer["again"] = 0
	answer["version"] = 6
	_key(KEY_ENTER)
	await _until(func() -> bool: return int(net.view.version) == 6 and net.pending == "")
	await _frames()
	_check(where + "Enter asks for the rematch and they say so", _seen.any(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "again") and app.dialog == "results" and app.texts.has("Rematch requested") and app.texts.has("Waiting for them to accept"))
	_click(app, app.hits["view_board"].get_center())
	await _frames()
	await poll.call(7, {"again": 1})
	await create_timer(0.5).timeout
	_check(where + "View board closes them and a later answer does not bring them back", app.dialog == "" and app.texts.has("Switch sides and play"))
	_click(app, app.hits["results"].get_center())
	await _frames()
	_check(where + "Results opens them again", app.dialog == "results")
	_answer = Callable()
	_click(app, app.hits["again"].get_center())
	await _frames()
	_click(app, app.hits["view_board"].get_center())
	await _frames()
	_check(where + "View board answers while a request is out, and does not give it up", app.dialog == "" and net.pending == "again")
	net.cancel()
	_answer = func(_r: Dictionary) -> Array: return [200, JSON.stringify(answer)]
	app._action("results")
	await poll.call(8, {"result": "", "again": -1, "seat": 1, "ply": 0})
	_check(where + "a new game closes them", app.dialog == "" and not app.hits.has("results"))
	await poll.call(9, {"result": "White wins by resignation"})
	app._action("results")
	await _frames()
	_key(KEY_ESCAPE)
	await create_timer(0.5).timeout
	_check(where + "opened by hand before the beat is over, they do not open a second time", app.dialog == "")
	await poll.call(10, {"result": ""})
	await poll.call(11, {"result": "Draw by agreement"})
	await poll.call(12, {"result": ""})
	await create_timer(0.5).timeout
	_check(where + "a rematch inside the beat leaves them closed", app.dialog == "")
	await poll.call(13, {"result": "Draw by agreement"})
	await _until(func() -> bool: return app.dialog == "results", 3000)
	await _frames()
	_click(app, app.hits["leave"].get_center())
	await _frames()
	_check(where + "Tables leaves for the lobby", _lobby(app))
	# HandsOff: the name window is open when the beat ends
	_become(answer, _hands_view("play", 4))
	_action(app, "handsoff")
	await _until(func() -> bool: return not net.view.is_empty())
	_become(answer, _hands_view("over", 4))
	await poll.call(20)
	_click(app, app.hits["board_name"].get_center())
	await _frames()
	app.name_edit.text = "Zed"
	await create_timer(0.5).timeout
	_check(where + "a name being typed is not interrupted", app.dialog == "name" and app.name_edit.text == "Zed")
	_click(app, app.hits["name_ok"].get_center())
	await _until(func() -> bool: return net.pending == "")
	await _frames()
	_check(where + "and they follow once it is saved", app.dialog == "results" and net.player_name == "Zed" and app.texts.has("New game"))
	_answer = func(_r: Dictionary) -> Array: return [200, "{\"error\":\"Room not found or expired.\"}"]
	net.send("poll")
	await _until(func() -> bool: return net.view.is_empty())
	await _frames()
	_check(where + "a table the website drops takes them with it", _lobby(app) and net.notice == "Room not found or expired.")
	await _close(app)
	_clear()

# Makes `d` the same as `to`, in place (a lambda keeps the dictionary it saw, not the variable).
func _become(d: Dictionary, to: Dictionary) -> void:
	d.clear()
	d.merge(to)

func _click(view: Control, at: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = view.global_position + at
		e.global_position = e.position
		root.push_input(e)

func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.pressed = pressed
		root.push_input(e)

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

func _wheel(view: Control, at: Vector2, up: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	e.pressed = true
	e.factor = 1.0
	e.position = view.global_position + at
	e.global_position = e.position
	root.push_input(e)

func _until(done: Callable, ms := 12000) -> void:
	var since := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - since < ms:
		await process_frame

func _write(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()

# A fresh app on this seat file, site and answers; waits for it to draw.
func _open(site_port := 0) -> Control:
	var app: Control = load("res://main.tscn").instantiate()
	app.net.path = _seat
	root.add_child(app)
	if site_port > 0:
		app.net.site = "http://127.0.0.1:%d/" % site_port
	await _frames()
	return app

func _close(app: Control) -> void:
	app.queue_free()
	await _frames()

func _lobby(app: Control) -> bool:
	return app.net.view.is_empty() and app.dialog == "" and app.hits.has("chess") and app.hits.has("backgammon") and app.hits.has("mancala")

# low_processor_mode draws only on change; iOS shows its launch screen over the first frames, so without
# a wake the app sat on the launch screen (or black) until the first touch (BoardMind 0.4.0 on iPhone).
func _wakes() -> void:
	DirAccess.remove_absolute(_seat)
	var app := await _open()
	_check("at launch the app draws every frame", not OS.low_processor_usage_mode)
	await create_timer(1.0).timeout
	app.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await create_timer(0.8).timeout
	_check("a resume during the launch wake keeps drawing every frame past the first wake's end", not OS.low_processor_usage_mode)
	await create_timer(1.0).timeout
	_check("then it draws only on change", OS.low_processor_usage_mode)
	app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_check("focus wakes it again", not OS.low_processor_usage_mode)
	await create_timer(1.7).timeout
	_check("and it settles again", OS.low_processor_usage_mode)
	_check("and the app is on the lobby", _lobby(app))
	await _close(app)

func _seat_file(size: Vector2i) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	var good := "ab".repeat(24)
	var cases := {
		"missing": null,
		"empty": PackedByteArray(),
		"text": "this is not a config file [[".to_utf8_buffer(),
		"binary": PackedByteArray([0, 255, 254, 1, 2, 3, 91, 93, 61]),
		"wrong kinds": "[seat]\ntoken=5\nroom=[1, 2]\n".to_utf8_buffer(),
		"short token": ("[seat]\ntoken=\"abc\"\nroom=\"123456\"\n").to_utf8_buffer(),
		"capital token": ("[seat]\ntoken=\"%s\"\nroom=\"123456\"\n" % good.to_upper()).to_utf8_buffer(),
		"bad room": ("[seat]\ntoken=\"%s\"\nroom=\"12ab\"\n" % good).to_utf8_buffer(),
		"a good one": ("[seat]\ntoken=\"%s\"\nroom=\"123456\"\n" % good).to_utf8_buffer(),
	}
	for label: String in cases:
		if cases[label] == null:
			DirAccess.remove_absolute(_seat)
		else:
			_write(_seat, cases[label])
		var app := await _open()
		if app.dialog == "told":  # _kept() checks when it is there and what it says
			_key(KEY_ESCAPE)
			await _frames()
		var stale: bool = label == "a good one" or label == "short token" or label == "capital token"
		_check(where + "a %s seat file opens on the lobby" % label, _lobby(app))
		_check(where + "and the seat's secret is one the website accepts", Session.valid_token(app.net.token))
		_check(where + "and the saved table is kept only when it is a real code (%s)" % label, (app.net.room == "123456") == (label in ["a good one", "short token", "capital token"]) and (app.net.room == "" or Session.valid_room(app.net.room)))
		_check(where + "and Resume shows only for a saved table", app.hits.has("resume") == (app.net.room != ""))
		if stale:
			_check(where + "and a good token is kept, a bad one replaced", (app.net.token == good) == (label == "a good one"))
		_key(KEY_ESCAPE)
		_check(where + "and Escape in the lobby changes nothing", _lobby(app))
		await _close(app)
	_clear()

# seat.cfg and every file the app may have put beside it.
func _clear() -> void:
	for f in DirAccess.get_files_at(_seat.get_base_dir()):
		if f.begins_with(_seat.get_file().get_basename()):
			DirAccess.remove_absolute(_seat.get_base_dir().path_join(f))

# The copies kept beside seat.cfg: their bytes.
func _copies() -> Array:
	var out := []
	for f in DirAccess.get_files_at(_seat.get_base_dir()):
		if f.begins_with(_seat.get_file().get_basename() + "-damaged-"):
			out.append(FileAccess.get_file_as_bytes(_seat.get_base_dir().path_join(f)))
	return out

func _all(net: Node) -> Array:
	return [net.token, net.room, net.skill, net.player_name, net.deck]

# Everything seat.cfg holds (the seat's secret, its table, the AI's strength, the HandsOff name and deck), saved in every
# way, reopened and compared; and what is in a file that cannot be read whole is never lost.
func _kept(size: Vector2i) -> void:
	var where := "at %dx%d: seat.cfg: " % [size.x, size.y]
	_clear()
	while SaveFile.tell() != "":  # what earlier checks damaged is not for this player
		pass
	var good := "[seat]\n\ntoken=\"%s\"\nroom=\"123456\"\n\n[lobby]\n\nskill=2\n\n[handsoff]\n\nname=\"Ann Lee\"\ndeck=\"sick\"\n\n[later]\n\nkey=5\n" % "ab".repeat(24)
	_write(_seat, good.to_utf8_buffer())
	var app := await _open()
	_check(where + "a whole one opens without a word, all of it", app.dialog == "" and _all(app.net) == ["ab".repeat(24), "123456", 2, "Ann Lee", "sick"])
	var ways := {
		"the AI's strength": func() -> void: app.net.set_skill(0),
		"the name": func() -> void: app.net.set_player_name("Wilhelmina Fox"),
		"the deck": func() -> void: app.net.set_deck("tame"),
		"a table left for good": func() -> void: app.net._forget(),
		"a table joined": func() -> void: app.net._done(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), _table("chess", "654321").to_utf8_buffer()),
	}
	for way: String in ways:
		ways[way].call()
		var again := await _open()
		_check(where + "%s is saved and everything reopens the same" % way, _all(again.net) == _all(app.net) and app.net.token == "ab".repeat(24))
		await _close(again)
	var cfg := ConfigFile.new()
	_check(where + "what a newer version added stays, and nothing was taken for damaged", cfg.load(_seat) == OK and cfg.get_value("later", "key", 0) == 5 and _copies().is_empty())
	await _close(app)
	var cases := {
		"cut in half": good.left(good.length() / 2).to_utf8_buffer(),
		"cut inside its last line": good.left(good.length() - 3).to_utf8_buffer(),
		"text": "this is not a config file [[".to_utf8_buffer(),
		"binary": PackedByteArray([0, 255, 254, 1, 2, 3, 91, 93, 61]),
		"wrong kinds": "[seat]\ntoken=5\nroom=[1, 2]\n".to_utf8_buffer(),
		"a secret that is not one": good.replace("abab", "xyxy").to_utf8_buffer(),
		"a deck this version does not have": good.replace("sick", "later").to_utf8_buffer(),
	}
	for label: String in cases:
		_clear()
		_write(_seat, cases[label])
		app = await _open()
		_check(where + "%s: the lobby says once where the copy is" % label, app.dialog == "told" and app.told.contains("-seat-damaged-" + Time.get_date_string_from_system() + ".cfg") and app.net.view.is_empty() and app.hits.size() == 1)
		_check(where + "%s: the window fits, its text whole (%.0f%% of its size)" % [label, 100 * app.squeeze], app.area.encloses(app.extent) and app.squeeze >= 0.6 and " ".join(app.texts).contains(app.told))
		if label == "text":
			_click(app, app.hits["cancel"].get_center())
		else:
			_key(KEY_ENTER if label == "binary" else KEY_ESCAPE)
		await _frames()
		_check(where + "%s: and closes on the lobby" % label, _lobby(app))
		app.net.set_skill(1)
		_check(where + "%s: all of it is still there after the next save" % label, _copies() == [cases[label]] and FileAccess.get_file_as_bytes(_seat) != cases[label])
		if label in ["cut inside its last line", "a deck this version does not have"]:
			_check(where + "%s: the seat's secret and table go on" % label, app.net.token == "ab".repeat(24) and app.net.room == "123456")
		await _close(app)
		app = await _open()
		_check(where + "%s: the next start says nothing" % label, _lobby(app) and _copies().size() == 1)
		await _close(app)
	for old: String in ["", "junk"]:
		_clear()
		_write(_seat, old.to_utf8_buffer())
		_write(_seat + ".tmp", good.to_utf8_buffer())
		app = await _open()
		_check(where + "the whole new file a stopped save left beside %s one is used" % ("a damaged" if old else "an empty"), app.net.token == "ab".repeat(24) and FileAccess.get_file_as_string(_seat) == good)
		await _close(app)
	_clear()
	while SaveFile.tell() != "":
		pass
	_write(_seat, good.to_utf8_buffer())
	app = await _open()
	DirAccess.make_dir_absolute(_seat + ".tmp")  # in the way of the new file, as a full disk is
	app._action("easy")
	await _frames()
	_check(where + "a save that cannot be written leaves the old one whole, and the lobby says so", FileAccess.get_file_as_string(_seat) == good and app.dialog == "told" and app.told.begins_with("Nothing can be saved"))
	DirAccess.remove_absolute(_seat + ".tmp")
	await _close(app)
	if not OS.has_feature("windows"):  # a Windows test cannot take the right to open a file away
		FileAccess.set_unix_permissions(_seat, 0)
		app = await _open()
		app.net.set_skill(1)
		for f in DirAccess.get_files_at(_seat.get_base_dir()):
			if f.begins_with(_seat.get_file().get_basename()):
				FileAccess.set_unix_permissions(_seat.get_base_dir().path_join(f), 384)  # 0600
		_check(where + "one that cannot be opened is still there after the next save", _copies() == [good.to_utf8_buffer()] and app.net.skill == 1)
		await _close(app)
	_clear()
	while SaveFile.tell() != "":
		pass

func _boot_file(size: Vector2i) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	App.start_path = _boot
	var junk := {
		"binary": PackedByteArray([0, 255, 254, 1, 2, 3, 91, 93, 61]),
		"text": "[[[ = = nothing".to_utf8_buffer(),
		"empty": PackedByteArray(),
	}
	for label: String in junk:
		_write(_boot, junk[label])
		var app := await _open()
		_check(where + "a %s start.cfg opens on the lobby" % label, _lobby(app))
		app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		var saved := ConfigFile.new()
		_check(where + "and losing focus rewrites it with the theme colour for the next boot", saved.load(_boot) == OK and saved.get_value("application", "boot_splash/bg_color") == app.colors.background and saved.get_value("rendering", "environment/defaults/default_clear_color") == app.colors.background)
		await _close(app)
	var odd := ConfigFile.new()
	odd.set_value("display", "window/size/window_width_override.windows", -50)
	odd.set_value("display", "window/size/initial_position", "nowhere")
	odd.set_value("application", "boot_splash/bg_color", "red")
	odd.save(_boot)
	var app := await _open()
	_check(where + "wrong types in start.cfg open on the lobby", _lobby(app))
	await _close(app)
	DirAccess.remove_absolute(_boot)
	App.start_path = ""

func _website(size: Vector2i, port: int) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	DirAccess.remove_absolute(_seat)
	var app := await _open(port)
	var net = app.net
	# every kind of answer that is not a table: the lobby stays, with a message and a free button
	var answers := {
		"a server error": [500, "oops"],
		"not JSON": [200, "<html>hello</html>"],
		"an empty answer": [200, ""],
		"a list": [200, "[1, 2, 3]"],
		"a table with a missing field": [200, "{\"board\": [], \"game\": \"chess\", \"room\": \"123456\"}"],
		"a table of the wrong size": [200, _table().replace("\"seat\":0", "\"seat\":7")],
		"a table of an unknown game": [200, _table().replace("\"chess\"", "\"checkers\"")],
		"a dropped connection": [0, ""],
	}
	for label: String in answers:
		_answer = func(_r: Dictionary) -> Array: return answers[label]
		_action(app, "chess")
		await _until(func() -> bool: return net.pending == "")
		_check(where + "%s leaves the lobby with a message and nothing pending" % label, _lobby(app) and net.pending == "" and net.notice != "" and not net.is_processing())
		await _frames()
		_check(where + "and the table buttons still work after %s" % label, app.hits.has("chess"))
	_answer = func(_r: Dictionary) -> Array: return [200, "{\"error\":\"Table limit reached. Reuse an existing code.\"}"]
	_action(app, "mancala")
	await _until(func() -> bool: return net.pending == "")
	_check(where + "a refusal is said in the lobby", _lobby(app) and net.notice == "Table limit reached. Reuse an existing code.")
	_answer = func(_r: Dictionary) -> Array: return [200, _table("chess")]
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_check(where + "a whole table opens", not net.view.is_empty() and not app.hits.has("chess") and app.hits.has("leave") and net.room == "123456")
	for game in ["mancala", "backgammon"]:
		net.leave()
		_answer = func(_r: Dictionary) -> Array: return [200, _table(game)]
		_action(app, game)
		await _until(func() -> bool: return not net.view.is_empty())
		await _frames()
		_check(where + "a whole %s table opens with its way out" % game, net.view.get("game") == game and app.hits.has("leave"))
	# Resume with a table the website no longer has
	net.leave()
	net.room = "654321"
	_answer = func(_r: Dictionary) -> Array: return [200, "{\"error\":\"Room not found or expired.\"}"]
	await _frames()
	_check(where + "a saved table is offered to resume", app.hits.has("resume"))
	_action(app, "resume")
	await _until(func() -> bool: return net.pending == "")
	await _frames()
	_check(where + "resuming a table that has expired says so, stays in the lobby and forgets it", _lobby(app) and net.notice == "Room not found or expired." and net.room == "" and not app.hits.has("resume"))
	# a table that ends or goes quiet while it is shown
	_answer = func(_r: Dictionary) -> Array: return [200, _table()]
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	app.dialog = "resign"
	_answer = func(_r: Dictionary) -> Array: return [200, "{\"error\":\"Room not found or expired.\"}"]
	await _until(func() -> bool: return net.view.is_empty())
	await _frames()
	_check(where + "a table the website drops while it is open returns to the lobby with the reason", _lobby(app) and net.notice == "Room not found or expired." and not net.is_processing())
	_check(where + "and the question about that table is gone with it", app.dialog == "")
	_answer = func(_r: Dictionary) -> Array: return [200, _table()]
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	_answer = func(_r: Dictionary) -> Array: return [200, "{\"error\":\"Please retry.\"}"]
	await _until(func() -> bool: return net.notice == "Please retry.")
	_check(where + "a passing error keeps the table", not net.view.is_empty() and net.is_processing())
	_answer = func(_r: Dictionary) -> Array: return [500, "down"]
	await _until(func() -> bool: return net.notice.begins_with("Connection lost"))
	_check(where + "a website that goes down keeps the table with a message and its way out", not net.view.is_empty() and net.notice.begins_with("Connection lost") and net.is_processing())
	await _frames()
	_check(where + "the way out is on screen while it is down", app.hits.has("leave"))
	_click(app, app.hits["leave"].get_center())
	await _frames()
	_check(where + "Tables leaves the table while the website is down", _lobby(app) and not net.is_processing())
	await _close(app)

func _action(app: Control, id: String) -> void:
	app._action(id)

func _ways_out(size: Vector2i, port: int) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	DirAccess.remove_absolute(_seat)
	var app := await _open(port)
	var net = app.net
	# a website that never answers: the button, the key and the request timeout all free the app
	_answer = Callable()
	_action(app, "chess")
	await _frames()
	_check(where + "a request in flight shows a Cancel button in the lobby", net.pending == "create" and app.hits.has("stop"))
	_click(app, app.hits["chess"].get_center() if app.hits.has("chess") else Vector2(5, 5))
	_check(where + "and other buttons wait", net.pending == "create")
	_click(app, app.hits["stop"].get_center())
	await _frames()
	_check(where + "Cancel returns the lobby to normal", _lobby(app) and net.pending == "" and net.notice == "")
	_action(app, "chess")
	await _frames()
	_key(KEY_ESCAPE)
	await _frames()
	_check(where + "Escape cancels a request in flight", _lobby(app) and net.pending == "")
	_action(app, "join")
	_check(where + "the code window opens", app.dialog == "join")
	_key(KEY_ESCAPE)
	_check(where + "Escape closes the code window", app.dialog == "" and _lobby(app))
	_action(app, "join")
	for digit in "123456":
		_action(app, digit)
	_action(app, "go")
	await _frames()
	_check(where + "joining shows the code window with a Cancel", net.pending == "join" and app.dialog == "join" and app.hits.has("cancel"))
	_click(app, app.hits["cancel"].get_center())
	await _frames()
	_check(where + "Cancel in the code window frees it", net.pending == "" and app.dialog == "" and _lobby(app))
	net._http.timeout = 1
	_action(app, "chess")
	await _until(func() -> bool: return net.pending == "")
	_check(where + "a website that stays silent times out into a message", _lobby(app) and net.notice == "Could not connect. Try again.")
	net._http.timeout = 8
	# a table: dialogs close one step at a time, then the table
	_answer = func(_r: Dictionary) -> Array: return [200, _table()]
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	_action(app, "resign")
	await _frames()
	_check(where + "the resign question is on screen over the table", app.dialog == "resign" and not net.view.is_empty())
	_key(KEY_ESCAPE)
	_check(where + "Escape answers the question and stays at the table", app.dialog == "" and not net.view.is_empty())
	app.dialog = "promotee7e8"
	_key(KEY_ESCAPE)
	_check(where + "Escape closes the promotion window", app.dialog == "" and not net.view.is_empty())
	app.picked = 12
	_key(KEY_ESCAPE)
	_check(where + "Escape drops a picked piece before anything else", app.picked == -1 and not net.view.is_empty())
	_key(KEY_ESCAPE)
	await _frames()
	_check(where + "Escape then leaves the table for the lobby", _lobby(app) and not net.is_processing())
	_click(app, Vector2(size.x / 2.0, size.y / 2.0))
	_check(where + "the lobby stays where the table was", app.net.view.is_empty() or app.net.pending != "")
	net.leave()
	await _close(app)
	DirAccess.remove_absolute(_seat)

# The chess table's status says whose move it is without naming colours, and its move list opens from the
# status row, lists the whole game numbered with the newest move in view, scrolls, and closes on the
# control, a tap outside or Escape (before Escape leaves the table).
func _move_list(size: Vector2i, port: int) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	DirAccess.remove_absolute(_seat)
	var app := await _open(port)
	var net = app.net
	var moves: Array = []
	for k in 41:
		moves.append(["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "O-O", "exd8=Q+"][k % 8] + str(k))
	var over := {}  # what later checks change on the table
	_answer = func(_r: Dictionary) -> Array:
		var t: Dictionary = JSON.parse_string(_table())
		t.merge({"history": moves, "ply": moves.size(), "turn": 1, "legal": {"a2a3": [48, 40, ""]}}, true)
		t.merge(over, true)
		return [200, JSON.stringify(t)]
	_action(app, "chess")
	await _until(func() -> bool: return not net.view.is_empty())
	await _frames()
	var said := " / ".join(app.texts)
	_check(where + "the chess table never says which colour you play", not said.contains("You play") and not said.contains("White") and not said.contains("Black"))
	_check(where + "the status says whose move it is", app.texts.has("Their move"))
	_check(where + "the move list starts closed with its control in the status row", not app.moves_open and app.hits.has("moves") and not app._moves_view.visible)
	_click(app, app.hits["moves"].get_center())
	await _frames()
	_check(where + "tapping the control opens the move list", app.moves_open and app._moves_view.visible and app.moves_rect.size.y > 0)
	var rows: Array = app.move_rows(net.view)
	var whole := rows.size() == 21
	for k in rows.size():
		whole = whole and rows[k][0] == k + 1 and rows[k][1] == moves[2 * k] and rows[k][2] == (moves[2 * k + 1] if 2 * k + 1 < moves.size() else "")
	_check(where + "the list holds every move, numbered in pairs", whole)
	_check(where + "it opens on the newest move", app.texts.has("21.") and app.texts.has(moves.back()) and app.moves_scroll == 0.0)
	_check(where + "a long game does not fit at once", not app.texts.has("1.") and app._moves_max > 0)
	for k in 30:
		_wheel(app, app.moves_rect.get_center(), true)
	await _frames()
	_check(where + "the wheel scrolls back to the first move", app.moves_scroll == app._moves_max and app.texts.has("1.") and app.texts.has(moves[0]))
	var row_h: float = app.MOVE_ROW * app.u
	_key(KEY_END)
	await _frames()
	_check(where + "End scrolls to the newest move", app.moves_scroll == 0.0 and app.texts.has(moves.back()))
	_key(KEY_HOME)
	await _frames()
	_check(where + "Home scrolls to the first move", app.moves_scroll == app._moves_max and app.texts.has("1."))
	_key(KEY_END)
	_key(KEY_UP)
	await _frames()
	_check(where + "Up scrolls one move pair older", is_equal_approx(app.moves_scroll, row_h))
	_key(KEY_DOWN)
	await _frames()
	_check(where + "Down scrolls one pair newer", app.moves_scroll == 0.0)
	_key(KEY_PAGEUP)
	await _frames()
	_check(where + "Page Up scrolls more than a pair", app.moves_scroll > row_h)
	_key(KEY_PAGEDOWN)
	_key(KEY_PAGEDOWN)
	await _frames()
	_check(where + "Page Down scrolls back to the newest", app.moves_scroll == 0.0)
	_check(where + "keys that scroll the list leave the table alone", app.moves_open and not net.view.is_empty())
	_key(KEY_UP)
	await _frames()
	moves.append_array(["Kd7", "exd8=Q+"])
	net.send("poll")
	await _until(func() -> bool: return int(net.view.ply) == 43)
	await _frames()
	var listed: PackedStringArray = app.texts.slice(app.texts.find("Resign") + 1)  # the list draws last
	_check(where + "scrolled back, a new move row keeps the same rows in view", int(net.view.ply) == 43 and is_equal_approx(app.moves_scroll, 2 * row_h) and listed.has("Kd7") and not listed.has("22."))
	_key(KEY_END)
	moves.append_array(["Ke7", "d4"])
	net.send("poll")
	await _until(func() -> bool: return int(net.view.ply) == 45)
	await _frames()
	_check(where + "at the newest move, a new move scrolls into view", app.moves_scroll == 0.0 and app.texts.has("d4"))
	_click(app, app.moves_rect.get_center())
	await _frames()
	_check(where + "a tap inside the list keeps it open", app.moves_open)
	_key(KEY_ESCAPE)
	await _frames()
	_check(where + "Escape closes the list and stays at the table", not app.moves_open and not app._moves_view.visible and not net.view.is_empty())
	_click(app, app.hits["moves"].get_center())
	await _frames()
	_check(where + "and it opens again on the newest move", app.moves_open and app.moves_scroll == 0.0)
	_click(app, app.hits["moves"].get_center())
	await _frames()
	_check(where + "tapping the control again closes it", not app.moves_open)
	_click(app, app.hits["moves"].get_center())
	await _frames()
	_click(app, app._square(48).get_center())
	await _frames()
	_check(where + "a tap outside closes it and does nothing else", not app.moves_open and app.picked == -1 and not net.view.is_empty())
	_click(app, app._square(48).get_center())
	await _frames()
	_check(where + "and the board answers again once it is closed", app.picked == 48)
	moves.append("exd8=Q+")
	over.merge({"turn": 0, "check": true, "offer": 1})
	net.send("poll")
	await _until(func() -> bool: return net.view.get("check", false))
	await _frames()
	var room: float = app.hits["moves"].position.x - 12 * app.u
	_check(where + "check and a draw offer show together", app.texts.has("Check") and (app.texts.has("·  Draw offered") or app.texts.has("Draw offered")) and app.texts.has("exd8=Q+"))
	_check(where + "a squeezed status row, Check badge too, stays clear of the move control", app.status_end <= room + 0.5)
	over.merge({"ready": false, "check": false, "offer": -1})
	net.send("poll")
	await _until(func() -> bool: return not net.view.ready)
	await _frames()
	_check(where + "a table waiting for a player has no move control", app.texts.has("Waiting for a player") and not app.hits.has("moves") and not app._moves_view.visible)
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	await _frames()
	_check(where + "with the list closed Escape leaves the table", _lobby(app))
	net.leave()
	await _close(app)
	DirAccess.remove_absolute(_seat)

# Every screen uses the window it gets: a table's board fills most of the short side (beside its controls
# in a wide window, above them in a tall one), nothing is drawn or tappable outside the window, the
# controls never cover the board, and buttons keep a touch size wherever the window allows it.
## Vs AI's strength is three buttons, Easy, Medium and Hard, the chosen one filled; a tap chooses, the
## choice is what a new game asks the website for (0, 1, 2 as before) and it outlasts a restart.
func _difficulty(size: Vector2i, port: int) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	var ids := ["easy", "medium", "hard"]
	var chosen := func(app: Control) -> Array: return app.lit.filter(func(id: String) -> bool: return id in ids)
	DirAccess.remove_absolute(_seat)
	var app := await _open(port)
	_click(app, app.hits["solo"].get_center())
	await _frames()
	_check(where + "Vs AI shows three strength buttons and no cycling one", ids.all(func(id: String) -> bool: return app.hits.has(id)) and not app.hits.has("skill"))
	_check(where + "a first launch has Medium chosen", app.net.skill == 1 and chosen.call(app) == ["medium"])
	for id in ids:
		_check(where + "%s is a touch-size target (%.0f px tall)" % [id, app.hits[id].size.y], app.hits[id].size.y >= 44.0 and app.hits[id].size.x >= 44.0)
	_answer = func(_r: Dictionary) -> Array: return [200, _table()]
	for i in [0, 2, 1, 2]:
		_click(app, app.hits[ids[i]].get_center())
		await _frames()
		_check(where + "a tap on %s chooses it and fills only it" % ids[i], app.net.skill == i and chosen.call(app) == [ids[i]])
		_seen.clear()
		_action(app, "chess")
		await _until(func() -> bool: return not app.net.view.is_empty())
		var asked: Array = _seen.filter(func(r: Variant) -> bool: return r is Dictionary and r.get("action") == "create")
		_check(where + "a new game after %s asks the website for strength %d" % [ids[i], i], asked.size() == 1 and asked[0].get("skill") == i and asked[0].get("solo") == true)
		app.net.leave()
		await _frames()
	await _close(app)
	app = await _open(port)
	_check(where + "Hard is still chosen after a restart", app.net.skill == 2)
	_click(app, app.hits["solo"].get_center())
	await _frames()
	_check(where + "and drawn filled", chosen.call(app) == ["hard"])
	_check(where + "and the saved table and secret are kept beside it", app.net.room == "123456" and Session.valid_token(app.net.token))
	await _close(app)
	_write(_seat, "[lobby]\nskill=7\n".to_utf8_buffer())
	app = await _open(port)
	_check(where + "a saved strength out of range falls back to Medium", app.net.skill == 1)
	await _close(app)
	_clear()

# The web page corrects its size when Safari's bar grows with the phone's text (export_presets.cfg, head_include).
func _web_page() -> void:
	var presets := ConfigFile.new()
	var read := presets.load("res://export_presets.cfg") == OK
	var head: String = presets.get_value("preset.0.options", "html/head_include", "")
	_check("the web page watches the phone's text size and nudges its own", read and head.contains("-apple-system-body") and head.contains("new ResizeObserver") and head.contains("scrollTo(0, 1)") and head.count("<script>") == 1 and head.ends_with("</script>"))

# The ⓘ opens Info: its actions fit, only Support and Privacy leave the app, Attribution shows every notice, Escape steps back.
func _info(size: Vector2i) -> void:
	var where := "at %dx%d: " % [size.x, size.y]
	DirAccess.remove_absolute(_seat)
	var app := await _open()
	var home: Control = app
	var screen: Control = app.get_node("Info")
	var window: Rect2 = app.area
	var target: Rect2 = app.hits["info"]
	var opened: Array[String] = []
	screen.open_link = func(url: String) -> void: opened.append(url)
	_check(where + "the ⓘ is touch size, inside the window and off the games", window.encloses(target) and target.size.x >= minf(40, 0.11 * size.x) and app.hits.keys().all(func(id: String) -> bool: return id == "info" or not target.intersects(app.hits[id])))
	_click(home, target.get_center())
	await process_frame
	await process_frame
	_check(where + "the ⓘ opens Info, the notices not built yet", screen.visible and not screen._built)
	_check(where + "Info lists the update button first where this build has one", screen.actions() == (["update"] if screen.updater.has_button() else []) + ["Support", "Privacy", "Attribution"])
	for with_button in [true, false]:
		var up: Node = screen.updater
		if not with_button:
			screen.updater = null
		var rects := range(screen.actions().size()).map(func(i: int) -> Rect2: return screen.action_rect(i))
		_check(where + "Info's buttons fit, clear of the back button and touch size (%s)" % [screen.actions()], rects.all(func(r: Rect2) -> bool: return screen.body_rect().encloses(r) and r.size.y >= 40.0) and rects[0].position.y - 1.24 * rects[0].size.y >= screen.back_rect().get_center().y)
		if not with_button:
			screen.updater = up
	_click(screen, screen.action_rect(screen.actions().find("Support")).get_center())
	_check(where + "Support opens its page", opened == ["https://seancheren.com/support/"])
	_click(screen, screen.action_rect(screen.actions().find("Privacy")).get_center())
	_check(where + "Privacy opens its page", opened == ["https://seancheren.com/support/", "https://seancheren.com/privacy/"])
	_click(screen, screen.action_rect(screen.actions().find("Attribution")).get_center())
	await process_frame
	await process_frame
	var text := "\n".join(screen._labels.map(func(l: Label) -> String: return l.text))
	_check(where + "Attribution shows the app's, Godot's, the font's and the other notices", screen._scroll.visible and text.begins_with("BoardMind" + " © ") and ["Godot Engine", "SIL OPEN FONT LICENSE", "Reserved Font Name", "Mozilla CA certificates", "FreeType"].all(func(s: String) -> bool: return text.contains(s)) and text.length() > 50000)
	_check(where + "every licence file is in the notices", ["res://fonts/OFL.txt", "res://data/LICENSE-web.txt", "res://data/LICENSE-cereal.txt"].all(func(f: String) -> bool: return FileAccess.get_file_as_string(f).length() > 500 and Notices.text(true).contains(FileAccess.get_file_as_string(f))))
	_key(KEY_PAGEDOWN)
	await process_frame
	_check(where + "PageDown scrolls the notices", screen.scrolled() > 0)
	_key(KEY_ESCAPE)
	_check(where + "Escape returns to Info", screen.visible and not screen._scroll.visible)
	_key(KEY_ESCAPE)
	_check(where + "Escape leaves Info", not screen.visible and home.visible)
	_click(app, target.get_center())
	app.net.view = JSON.parse_string(_table())
	app.net.changed.emit()
	_check(where + "a table that opens closes Info", not screen.visible)
	app.net.view = {}
	await _close(app)
	DirAccess.remove_absolute(_seat)

func _screen_fit(size: Vector2i, safe := Rect2()) -> void:
	var where := "at %dx%d%s: " % [size.x, size.y, "" if safe == Rect2() else " (safe %dx%d)" % [safe.size.x, safe.size.y]]
	DirAccess.remove_absolute(_seat)
	var app := await _open()
	app.safe_area = safe
	var room := safe.size if safe.has_area() else Vector2(size)
	var roomy := room.x >= 390 and room.y >= 360  # 340 x 500 is the smallest desktop window: it only has to fit
	var landscape := room.x > room.y * 1.2
	var screens := {"the lobby": {}, "the lobby vs AI": {}, "the code window": {}}
	for game in ["chess", "backgammon", "mancala"]:
		screens["the %s table" % game] = JSON.parse_string(_table(game))
	screens["the HandsOff waiting room"] = _hands_view("lobby", 8)
	screens["the HandsOff waiting room with one deck"] = _hands_view("lobby", 8).merged({"decks": ["tame"]}, true)
	screens["the HandsOff table"] = _hands_view("play", 4, 7)
	screens["the HandsOff table with eight players and a long hand"] = _hands_view("play", 8, 20)
	screens["the HandsOff table in its longest-worded theme"] = _hands_view("play", 8, 20, false, true)
	screens["the HandsOff waiting room in its longest-titled theme"] = _hands_view("lobby", 8, 0, false, true).merged({"title": "Get rid of your snacks before the picnic ends"}, true)
	screens["the HandsOff end"] = _hands_view("over", 8)
	for end: Array in _ends():
		screens["the results of " + end[0]] = end[1]
	screens["the chess table over, its bottom buttons"] = screens["the results of chess, asked for a rematch"]
	screens["the HandsOff colour window"] = _hands_view("play", 4, 7)
	screens["the HandsOff name window"] = _hands_view("lobby", 3)
	screens["the resign question"] = screens["the chess table"]
	screens["the promotion window"] = screens["the chess table"]
	screens["the code window over a game"] = screens["the chess table"]
	screens["the chess table waiting for a player"] = screens["the chess table"].merged({"ready": false}, true)
	var moves: Array = []
	for k in 41:
		moves.append(["e4", "e5", "Nf3", "Nc6"][k % 4])
	var long: Dictionary = JSON.parse_string(_table())
	long.merge({"history": moves, "ply": moves.size(), "turn": 1}, true)
	screens["the chess table with its move list open"] = long
	var ended: Dictionary = long.duplicate()
	ended["result"] = "Draw by insufficient material"
	screens["the chess table with a long result"] = ended
	var offered: Dictionary = long.duplicate()
	offered.merge({"turn": 0, "offer": 1, "check": true}, true)
	screens["the chess table with a draw offer and check"] = offered
	var blocked: Dictionary = JSON.parse_string(_table("backgammon"))
	blocked.merge({"off": [12, 14], "note": "Remaining dice blocked  ·  the longest note a table sends, and more"}, true)
	screens["the backgammon table with a long note"] = blocked
	for label: String in screens:
		app.net.view = screens[label]
		app.dialog = {"the code window": "join", "the code window over a game": "join", "the resign question": "resign", "the promotion window": "promotee7e8", "the HandsOff colour window": "colour", "the HandsOff name window": "name"}.get(label, "results" if label.begins_with("the results") else "")
		app.moves_open = label.contains("move list")
		app.net.solo = label == "the lobby vs AI"
		TapJoin.folder = OS.get_cache_dir() if label.contains("waiting") else ""  # an iPhone also says how to tap
		app.queue_redraw()
		await _frames()
		if label == "the lobby":
			_check(where + "the lobby sets its games beside its choices only in a wide window", app.wide == landscape)
			var used := maxf(app.extent.size.x / app.area.size.x, app.extent.size.y / app.area.size.y)
			if roomy:
				_check(where + "the lobby fills the window's width or height (%.0f%%)" % (100 * used), used >= (0.8 if landscape else 0.7))
		if label == "the lobby vs AI":
			var row: Array = ["easy", "medium", "hard"].map(func(id: String) -> Rect2: return app.hits.get(id, Rect2()))
			_check(where + "Easy, Medium and Hard sit side by side, apart, at least 44 tall where there is room", row[0].has_area() and is_equal_approx(row[0].position.y, row[2].position.y) and row[0].end.x < row[1].position.x and row[1].end.x < row[2].position.x and row[0].size.y >= (44.0 if roomy else 32.0))
		if label == "the code window":
			_check(where + "the code window sets its keypad beside the code only in a wide window", (app.hits["5"].position.x > app.hits["go"].end.x) == landscape)
		if label.contains("move list"):
			var covered := []
			for id in ["draw", "resign", "results", "again", "share"]:
				if app.hits.has(id) and app.moves_rect.intersects(app.hits[id]):
					covered.append(id)
			_check(where + "the open move list covers no button %s" % [covered], app._moves_view.visible and covered.is_empty() and app.area.encloses(app.moves_rect))
		if label.begins_with("the results"):
			var apart := true
			for a: String in app.hits:
				for b: String in app.hits:
					apart = apart and (a == b or not app.hits[a].intersects(app.hits[b]))
			_check(where + "%s has its three buttons, apart, and only the main one filled" % label, app.hits.size() == 3 and app.hits.has_all(["again", "view_board", "leave"]) and apart and app.lit == ["again"])
			_check(where + "%s keeps its text readable (%.0f%% of its size)" % [label, 100 * app.squeeze], app.squeeze >= (0.55 if label.contains("widest") else 0.8))
		if label.contains("long") or label.contains("offer"):
			_check(where + "%s keeps its text readable (%.0f%% of its size)" % [label, 100 * app.squeeze], app.squeeze >= (0.7 if roomy else 0.5))
			if app.hits.has("moves"):
				_check(where + "%s's status stays left of the move control" % label, app.status_end <= app.hits["moves"].position.x + 0.5)
		var inside := true
		var small := INF
		var clear := true
		for id: String in app.hits:
			var r: Rect2 = app.hits[id]
			inside = inside and app.area.grow(0.5).encloses(r)
			if id.begins_with("point") or id.begins_with("pit") or id.contains("-") or id.begins_with("card"):
				continue  # the board's own points and pits scale with the board
			small = minf(small, minf(r.size.x, r.size.y))
			if app.dialog == "" and not app.net.view.is_empty() and r.intersects(app.board.grow(-1)) and not id.begins_with("board_"):
				clear = false
		_check(where + "%s is drawn inside the window" % label, app.area.grow(0.5).encloses(app.extent) and inside)
		_check(where + "%s keeps touch-size buttons (%.0f px)" % [label, small], small >= (44.0 if roomy else 32.0))
		if app.dialog == "" and not app.net.view.is_empty():
			var short := minf(app.area.size.x, app.area.size.y)
			_check(where + "%s's board fills the short side (%.0f%%)" % [label, 100 * app.board.size.x / short], app.board.size.x >= short * (0.65 if not roomy else 0.74 if label.contains("waiting for") else 0.8))  # a rail round the board and a line under it
			_check(where + "%s's controls stay off the board" % label, clear and app.area.encloses(app.board))
			_check(where + "%s sets its controls beside the board only in a wide window" % label, app.wide == landscape)
	TapJoin.folder = ""
	app.net.view = {}
	app.dialog = ""
	app.moves_open = false
	await _close(app)
	DirAccess.remove_absolute(_seat)
