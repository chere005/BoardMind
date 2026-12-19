## One seat at the website's tables: sends actions, keeps asking for the table's view and says what went
## wrong. It never trusts what it reads: a damaged seat.cfg, an answer that is not a whole view and
## an error that ends the table all end in the lobby with a message, never in a half-drawn table.
extends Node

signal changed
const SITE := "https://seancheren.com/boardmind/"
const GAMES := ["chess", "backgammon", "mancala"]
const ROOM_GONE := "Room not found or expired."
## Errors after which this table cannot be played from here; a poll that gets one returns to the lobby.
const ENDED := [ROOM_GONE, "This room is already full.", "Invalid session.", "Enter a six-digit code."]
var site := SITE
var path := "user://seat.cfg"
var token := ""
var room := ""
var solo := false
var skill := 1  # the AI's strength: 0 Easy, 1 Medium, 2 Hard; kept in seat.cfg
var view := {}
var notice := ""
var pending := ""
var _wait := 0.0
var _asked := ""  # the table code of the request in flight
var _http := HTTPRequest.new()

func _ready() -> void:
	if OS.has_feature("web"):
		site = str(JavaScriptBridge.eval("new URL('./', location.href).href"))
	elif OS.get_environment("BOARDMIND_URL").begins_with("http://127.0.0.1:"):
		site = OS.get_environment("BOARDMIND_URL")
	add_child(_http)
	if OS.has_feature("web"):
		_http.accept_gzip = false
	_http.timeout = 8
	_http.request_completed.connect(_done)
	var cfg := ConfigFile.new()
	if path != "" and cfg.load(path) == OK:
		var saved: Variant = cfg.get_value("seat", "token", "")
		var table: Variant = cfg.get_value("seat", "room", "")
		token = saved if saved is String and valid_token(saved) else ""
		room = table if table is String and valid_room(table) else ""
		var strength: Variant = cfg.get_value("lobby", "skill", 1)
		skill = int(strength) if strength is int and strength in [0, 1, 2] else 1
	if token.is_empty():
		token = _new_token()
	set_process(false)

static func valid_token(text: String) -> bool:
	return text.length() == 48 and text.is_valid_hex_number(false) and text == text.to_lower()

static func valid_room(text: String) -> bool:
	return text.length() == 6 and text.is_valid_int() and text.to_int() >= 100000

static func _new_token() -> String:
	return Crypto.new().generate_random_bytes(24).hex_encode()

## Back to the lobby; the table stays on the server and Resume can return to it.
func leave() -> void:
	set_process(false)
	_http.cancel_request()
	pending = ""
	view = {}
	notice = ""
	changed.emit()

## Gives up the request in flight; a table already on screen stays.
func cancel() -> void:
	_http.cancel_request()
	pending = ""
	notice = ""
	if view.is_empty():
		set_process(false)
	changed.emit()

func send(action: String, argument := "") -> void:
	if pending == "poll":
		_http.cancel_request()
	elif pending != "":
		return
	var data := {"action":action, "game":argument if action=="create" and argument!="" else "chess", "token":token, "room":room, "version":int(view.get("version",0))}
	if action == "create":
		data.solo = solo
		data.skill = skill
	if action == "join":
		data.room = argument
	if action == "move":
		data.move = argument
	pending = action
	notice = ""
	_asked = str(data.room)
	var error := _http.request(site + "api.php", ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(data))
	if error != OK:
		_lost()
	if action != "poll":
		changed.emit()

func _lost() -> void:
	pending = ""
	_wait = 2
	notice = "Connection lost. Retrying…" if is_processing() else "Could not connect. Try again."
	changed.emit()

## True if `data` is a table this client can draw: every key the screens read is there, of the right kind.
static func complete(data: Dictionary) -> bool:
	var game: Variant = data.get("game")
	if not game is String or not game in GAMES or not data.get("room") is String or not valid_room(data["room"]):
		return false
	for key in ["seat", "turn", "offer", "again", "version"]:
		if not data.get(key) is float:
			return false
	if data["seat"] not in [0.0, 1.0] or data["turn"] not in [0.0, 1.0] or not data.get("ready") is bool or not data.get("result") is String or not data.get("claim") is String:
		return false
	if not (data.get("legal") is Dictionary or data.get("legal") is Array) or not data.get("last") is Array:
		return false  # PHP sends an empty list of moves as [], a list of them as an object
	match game:
		"chess":
			return data.get("board") is String and data["board"].length() == 64 and data.get("check") is bool and data.get("history") is Array and data.get("ply") is float
		"mancala":
			return data.get("board") is Array and data["board"].size() == 14 and data.get("note") is String
		_:
			return data.get("board") is Array and data["board"].size() == 24 and data.get("note") is String and data.get("dice") is Array and data.get("off") is Array and data["off"].size() == 2 and data.get("bar") is Array and data["bar"].size() == 2
	return false

func _done(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var json := JSON.new()  # parse() reports bad input without logging an error
	var data: Variant = json.data if result == HTTPRequest.RESULT_SUCCESS and json.parse(body.get_string_from_utf8()) == OK else null
	if status != 200 or not data is Dictionary:
		_lost()
		return
	var action := pending
	pending = ""
	_wait = 0.9
	if data.has("error"):
		_failed(action, str(data.error))
	elif data.has("board") and complete(data):
		view = data
		view.last = view.last.map(func(i: Variant) -> int: return int(i) if i is float else -1)  # JSON numbers are floats; `in` needs ints
		room = view.room
		set_process(true)
		_save()
	elif data.has("board"):
		_lost()  # not a whole table: keep what is shown and ask again
		return
	changed.emit()

# The server said no. A table that has ended for this seat sends the player to the lobby with the reason.
func _failed(action: String, message: String) -> void:
	notice = message
	if message == "Invalid session.":
		token = _new_token()  # this seat's secret was refused: start a new one
	if message in ENDED and (action == "poll" or not view.is_empty()):
		set_process(false)
		view = {}
	if message in [ROOM_GONE, "This room is already full."] and _asked == room:
		_forget()  # Resume would only say the same again

func _forget() -> void:
	room = ""
	_save()

## The AI's strength for the next game, remembered across launches.
func set_skill(level: int) -> void:
	skill = clampi(level, 0, 2)
	_save()

func _save() -> void:
	if path != "":
		var cfg := ConfigFile.new()
		cfg.set_value("seat","token",token)
		cfg.set_value("seat","room",room)
		cfg.set_value("lobby","skill",skill)
		cfg.save(path)

func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0 and pending == "":
		send("poll")
