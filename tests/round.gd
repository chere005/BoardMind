## The rounded-corner check's scenes: every screen drawn with the real renderer at each display scale and window
## size, in dark and light, each saved as a PNG beside a list of its rounded shapes (AgentSuite's
## tools/round-check/godot/round_check.gd), which tools/round-check.sh then measures. It fails when an outline on
## a curve is under 2 pixels of the screen, a curve has hard steps or a bitmap is stretched.
## Scenes: the lobby (and vs AI), the code window (over a game too), each game's table, each game's results, the resign question, the promotion window,
## the move list, a draw offer, HandsOff's waiting room, table, end, colour window and name window, and the info
## screen (with an update found, and the licence notices).
## Run through tools/round-check.sh, which keeps the window off-screen and unfocusable. No website: the views are
## made here, as tests/launch.gd makes them. seat.cfg goes to the cache folder, never to user://.
extends SceneTree

const App := preload("res://ui/app.gd")
const START := "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR"

var _rc: Script
var _seat := OS.get_cache_dir().path_join("boardmind-round-%d-seat.cfg" % OS.get_process_id())
var _shots := 0
var _seen := {}

func _initialize() -> void:
	_rc = load(OS.get_environment("ROUND_CHECK_GD"))
	if _rc == null:
		push_error("ROUND_CHECK_GD is not set: run tools/round-check.sh")
		quit(1)
		return
	App.start_path = ""
	App.place_window = false
	await _rc.hide_window(self)
	App.rounds = []
	App.shots = true
	for run: Dictionary in _rc.matrix():
		App.screen_scale = run["scale"]
		_rc.resize(self, run["px"])
		var app: Control = load("res://main.tscn").instantiate()
		app.net.path = _seat
		app.get_node("Updater").os_name = "round-check"  # no update check: nothing here reads the network
		app.get_node("Updater").automatic = false
		root.add_child(app)
		await process_frame
		for dark: bool in [true, false]:
			app.set_theme_mode(dark)
			var screens := _screens()
			for label: String in screens:
				app.net.view = screens[label]
				app.dialog = {"code": "join", "code-over-game": "join", "lobby-copy": "told", "resign": "resign", "promotion": "promotee7e8", "handsoff-colour": "colour", "handsoff-name": "name"}.get(label, "results" if label.begins_with("results") else "")
				app.told = "A saved file could not be read whole, so a copy is kept: seat-damaged-2026-12-30.cfg in ~/Library/Application Support/BoardMind."
				app.moves_open = label == "chess-moves"
				app.net.solo = label == "lobby-ai"
				TapJoin.folder = OS.get_cache_dir() if label == "chess-waiting" else ""  # as on an iPhone: also says how to tap
				app.queue_redraw()
				await _shot("%s-%s-%s" % [run["label"], "dark" if dark else "light", label])
			app.net.view = {}
			app.dialog = ""
			await _info(app, "%s-%s" % [run["label"], "dark" if dark else "light"])
		app.queue_free()
		await process_frame
	DirAccess.remove_absolute(_seat)
	print("round check: %d shots, %d drawing lines seen" % [_shots, _seen.size()])
	quit()

# The info screen behind the ⓘ as the Mac and Windows apps show it: Check for updates first, a button under the
# pointer, an update found (its bar at the bottom), and the licence notices. Nothing is fetched.
func _info(app: Control, tag: String) -> void:
	var screen: Control = app.get_node("Info")
	var updater: Control = app.get_node("Updater")
	updater.os_name = "macOS"
	updater.table_open = false
	screen.show()
	screen._focus = 0
	await _shot(tag + "-info")
	updater.offer = {"version": "99.0.0"}
	updater.refresh()
	screen._focus = -1
	await _shot(tag + "-info-update")
	updater.offer = {}
	updater.refresh()
	screen._set_reading(true)
	await _shot(tag + "-info-notices")
	screen.hide()
	updater.os_name = "round-check"

func _shot(label: String) -> void:
	for k in 3:
		await process_frame
	var found: Dictionary = await _rc.shoot(self, label, App.rounds, [])
	_seen.merge(found["sites"])
	_shots += 1

# Every screen's view, as the website sends it (tests/launch.gd's samples).
func _screens() -> Dictionary:
	var screens := {"lobby": {}, "lobby-ai": {}, "lobby-copy": {}, "code": {}}
	for game in ["chess", "backgammon", "mancala"]:
		screens[game] = _table(game)
	screens["resign"] = screens["chess"]
	screens["promotion"] = screens["chess"]
	screens["code-over-game"] = screens["chess"]
	screens["chess-waiting"] = screens["chess"].merged({"ready": false}, true)
	var moves: Array = []
	for k in 41:
		moves.append(["e4", "e5", "Nf3", "Nc6"][k % 4])
	var long := _table("chess")
	long.merge({"history": moves, "ply": moves.size(), "turn": 1, "last": ["e2", "e4"]}, true)
	screens["chess-moves"] = long
	var offered: Dictionary = long.duplicate()
	offered.merge({"turn": 0, "offer": 1, "check": true}, true)
	screens["chess-offer"] = offered
	var ended: Dictionary = long.duplicate()
	ended["result"] = "Draw by insufficient material"
	screens["chess-ended"] = ended
	screens["handsoff-lobby"] = _hands("lobby", 8)
	screens["handsoff"] = _hands("play", 4, 7)
	screens["handsoff-eight"] = _hands("play", 8, 20)
	screens["handsoff-end"] = _hands("over", 8)
	screens["results-chess"] = long.merged({"result": "White wins by checkmate", "legal": []}, true)
	screens["results-chess-rematch"] = ended.merged({"again": 1}, true)
	screens["results-mancala"] = _table("mancala").merged({"result": "Black wins  ·  19–29", "board": [0, 0, 0, 0, 0, 0, 19, 0, 0, 0, 0, 0, 0, 29], "legal": {}, "solo": true}, true)
	screens["results-backgammon"] = _table("backgammon").merged({"result": "White wins by gammon", "off": [15, 0], "dice": [], "again": 0}, true)
	screens["results-handsoff"] = _hands("over", 4)
	var many := _hands("over", 8)
	for k in 8:
		many["players"][k]["cards"] = [3, 0, 12, 1, 5, 0, 2, 7][k]
	screens["results-handsoff-eight"] = many
	screens["handsoff-colour"] = _hands("play", 4, 7)
	screens["handsoff-name"] = _hands("lobby", 3)
	return screens

func _table(game: String) -> Dictionary:
	var data := {"game": game, "room": "123456", "seat": 0, "turn": 0, "ready": true, "board": START, "check": false, "legal": [], "history": [], "ply": 0, "version": 3, "last": [], "result": "", "offer": -1, "again": -1, "claim": ""}
	if game == "mancala":
		data["board"] = [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0]
		data["note"] = ""
		data["legal"] = {"pit0": [0]}
	elif game == "backgammon":
		var points: Array = range(24).map(func(_i: int) -> int: return 0)
		for at: Array in [[0, 2], [5, -5], [7, -3], [11, 5], [12, -5], [16, 3], [18, 5], [23, -2]]:
			points[at[0]] = at[1]
		data["board"] = points
		data.merge({"bar": [0, 0], "off": [0, 0], "dice": [3, 4], "note": ""})
	return data

func _hands(phase: String, n: int, cards := 7) -> Dictionary:
	var players := []
	for k in n:
		players.append({"name": ["Wilhelmina Fox", "Bartholomew Q", "AI 1", "Maximiliana Z", "Ann", "Bo", "Cy", "Dee"][k], "cards": cards if phase != "lobby" else 0, "turn": phase == "play" and k == 1, "last": phase == "play" and k == 2, "ai": k == 2})
	if phase == "over":
		players[1]["cards"] = 0
	var hand := []
	if phase != "lobby":
		for k in cards:
			var id: int = [0, 21, 42, 63, 14, 36, 58, 18, 80, 84, 5, 27, 49, 71, 16, 38, 60, 78, 81, 85][k % 20]
			var card := _card(id)
			card["ok"] = k % 3 == 0
			hand.append(card)
	var v := {"game": "handsoff", "room": "123456", "seat": 0, "version": 5, "phase": phase, "ready": n >= 2, "players": players, "turn": 1, "tone": "tame", "decks": ["tame", "sick"], "title": "Get rid of your snacks before the picnic ends", "suits": ["Jam", "Custard", "Pickle", "Jelly"], "result": "Bartholomew Q wins" if phase == "over" else "", "canStart": phase != "play" and n >= 2, "hand": hand, "log": [], "last": [], "max": 8, "solo": false, "theme": 0}
	if phase != "lobby":
		v.merge({"top": {"id": 84, "s": -1, "k": "grab4", "v": 0, "n": "Food Fight +4"}, "colour": 2, "owed": 4, "clockwise": false, "stock": 61, "log": ["Maximiliana Z played Food Fight +4 (Pickle), and a long note to see it wrap"]}, true)
	if phase == "play":
		v.merge({"canDraw": false, "drawLabel": "Take 4", "canPass": false, "canCall": false, "catch": {"seat": 2, "name": "AI 1"}, "skipIn": 0.0}, true)
	return v

func _card(id: int) -> Dictionary:
	if id >= 80:
		return {"id": id, "s": -1, "k": "burn" if id < 84 else "grab4", "v": 0, "n": "Bonfire" if id < 84 else "Food Fight +4"}
	var r := id % 20
	var kind: String = "number" if r < 14 else ["block", "flip", "grab"][(r - 14) / 2]
	var words: String = str(r / 2 + 1) if kind == "number" else {"block": "Nope", "flip": "Boomerang", "grab": "Splat +2"}[kind]
	return {"id": id, "s": id / 20, "k": kind, "v": r / 2 + 1 if kind == "number" else 0, "n": ["Jam", "Custard", "Pickle", "Jelly"][id / 20] + " " + words}
