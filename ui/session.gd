## One seat at the website's tables: sends actions, keeps asking for the table's view and says what went
## wrong. It never trusts what it reads: a damaged seat.cfg, an answer that is not a whole view and
## an error that ends the table all end in the lobby with a message, never in a half-drawn table. A seat.cfg that
## cannot be read whole is kept as a copy (SaveFile), since the seat's secret is in it.
extends Node

signal changed
const SITE := "https://seancheren.com/boardmind/"
const GAMES := ["chess", "backgammon", "mancala", "handsoff"]
const CLIENT := 2  ## what the website may send: 2 = HandsOff tables too (an older client is asked to update)
const NAME_MAX := 14  ## a HandsOff seat name, in characters
## QuipMind and JestMind kept HandsOff's name and deck in their start.cfg; read once if this seat has none.
const EARLIER := ["SickMind", "JestMind"]
const ROOM_GONE := "Room not found or expired."
const LEFT := "You left this table."  ## the answer to leaving a HandsOff waiting room
## Errors after which this table cannot be played from here; a poll that gets one returns to the lobby.
const ENDED := [ROOM_GONE, LEFT, "This room is already full.", "Invalid session.", "Enter a six-digit code."]
var site := SITE
var path := "user://seat.cfg"
var token := ""
var room := ""
var solo := false
var skill := 1  # the AI's strength: 0 Easy, 1 Medium, 2 Hard; kept in seat.cfg
var player_name := ""  # this player's name at HandsOff tables; kept in seat.cfg
var deck := "tame"  # the HandsOff deck a new table deals from; kept in seat.cfg
## Where QuipMind and JestMind keep their data (the user data folder's parent); "" = the real one on desktop.
var earlier_dir := ""
var view_at := 0  # when the shown view arrived (ms), so a skip countdown can run between answers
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
	var cfg := SaveFile.read_cfg(path)
	var saved: Variant = cfg.get_value("seat", "token", "")
	var table: Variant = cfg.get_value("seat", "room", "")
	token = saved if saved is String and valid_token(saved) else ""
	room = table if table is String and valid_room(table) else ""
	var strength: Variant = cfg.get_value("lobby", "skill", 1)
	skill = int(strength) if strength is int and strength in [0, 1, 2] else 1
	_handsoff(cfg)
	if var_to_str([saved, table, strength]) != var_to_str([token, room, skill]) or (cfg.has_section("handsoff") and var_to_str([cfg.get_value("handsoff", "name", ""), cfg.get_value("handsoff", "deck", "tame")]) != var_to_str([player_name, deck])):
		SaveFile.keep(path)
	if token.is_empty():
		token = _new_token()
	set_process(false)

static func valid_token(text: String) -> bool:
	return text.length() == 48 and text.is_valid_hex_number(false) and text == text.to_lower()

static func valid_room(text: String) -> bool:
	return text.length() == 6 and text.is_valid_int() and text.to_int() >= 100000

# HandsOff's name and deck: this seat's own, or the first time, the ones QuipMind or JestMind kept.
func _handsoff(cfg: ConfigFile) -> void:
	if cfg.has_section("handsoff"):
		player_name = clean_name(cfg.get_value("handsoff", "name", ""))
		var saved: Variant = cfg.get_value("handsoff", "deck", "tame")
		deck = saved if saved is String and saved in ["tame", "sick"] else "tame"
		return
	player_name = _earlier("name")
	var tone := _earlier("tone")
	deck = tone if tone in ["tame", "sick"] else "tame"

## A name as the website keeps it: one printable line of at most NAME_MAX characters.
static func clean_name(text: Variant) -> String:
	if not text is String:
		return ""
	var out := ""
	for ch: String in text:
		out += " " if ch.unicode_at(0) < 32 or ch.unicode_at(0) == 127 else ch
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges().left(NAME_MAX).strip_edges()

## HandsOff's saved name or deck from QuipMind or JestMind (desktop only; the newer file wins), "" if none.
func _earlier(key: String) -> String:
	var base := earlier_dir
	if base == "" and path == "user://seat.cfg" and not OS.has_feature("web") and not OS.has_feature("mobile"):
		base = OS.get_user_data_dir().get_base_dir()
	if base == "":
		return ""
	var found := ""
	var newest := -1
	for app in EARLIER:
		var file := base.path_join(app).path_join("start.cfg")
		var cfg := ConfigFile.new()
		if not FileAccess.file_exists(file) or cfg.load(file) != OK:
			continue
		var value: Variant = cfg.get_value("handsoff", key, "")
		var when := FileAccess.get_modified_time(file)
		if value is String and value != "" and when > newest:
			found = value
			newest = when
	return clean_name(found) if key == "name" else found

## This player's HandsOff name, kept for the next table; at a table it renames the seat.
func set_player_name(text: String) -> void:
	player_name = clean_name(text)
	_save()
	if not view.is_empty() and view.get("game") == "handsoff":
		send("name", player_name)

## The deck for the next HandsOff table; at a table between games it switches that table's deck.
func set_deck(tone: String) -> void:
	deck = tone if tone in ["tame", "sick"] else "tame"
	_save()
	if not view.is_empty() and view.get("game") == "handsoff" and view.get("phase") != "play":
		send("deck", deck)

## Seconds until this seat may skip the player to move, -1 when it may not at all.
func skip_in() -> float:
	var wait := float(view.get("skipIn", -1.0))
	if wait < 0 or view.get("phase") != "play":
		return -1.0
	return maxf(0.0, wait - (Time.get_ticks_msec() - view_at) / 1000.0)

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
	var data := {"action":action, "game":argument if action=="create" and argument!="" else "chess", "token":token, "room":room, "version":int(view.get("version",0)), "client":CLIENT, "name":player_name}
	if action == "create":
		data.solo = solo
		data.skill = skill
		data.deck = deck
	if action == "deck":
		data.deck = argument
	if action == "join":
		data.room = argument
		if not view.is_empty() and argument != room:
			data.from = room  # two players who send each other their tables end up at one (server/api.php)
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
## A whole HandsOff view: the seats and, once dealt, this seat's hand and the pile, all of the right kinds.
static func complete_handsoff(data: Dictionary) -> bool:
	for key in ["seat", "turn", "version", "max"]:
		if not data.get(key) is float:
			return false
	var players: Variant = data.get("players")
	if not players is Array or players.is_empty() or players.size() > 8 or data["seat"] < 0 or data["seat"] >= players.size() or data["turn"] < 0:
		return false
	for p: Variant in players:
		if not p is Dictionary or not p.get("name") is String or not p.get("cards") is float or not p.get("turn") is bool or not p.get("last") is bool or not p.get("ai") is bool:
			return false
	if not data.get("phase") in ["lobby", "play", "over"] or not data.get("ready") is bool or not data.get("result") is String or not data.get("canStart") is bool:
		return false
	if not data.get("tone") is String or not data.get("decks") is Array or not data.get("suits") is Array or data["suits"].size() != 4 or not data.get("title") is String:
		return false
	if not data.get("hand") is Array or not data.get("log") is Array or not data.get("last") is Array:
		return false
	for card: Variant in data["hand"]:
		if not _card(card) or not card.get("ok") is bool:
			return false
	if data["phase"] == "lobby":
		return true
	if not _card(data.get("top")) or not data.get("colour") is float or data["colour"] < 0 or data["colour"] > 3 or not data.get("owed") is float or not data.get("clockwise") is bool or not data.get("stock") is float:
		return false
	if data["phase"] == "over":
		return true
	for key in ["canDraw", "canPass", "canCall"]:
		if not data.get(key) is bool:
			return false
	return data.get("drawLabel") is String and data.get("skipIn") is float and (data.get("catch") == null or (data["catch"] is Dictionary and data["catch"].get("seat") is float and data["catch"].get("name") is String))

static func _card(card: Variant) -> bool:
	return card is Dictionary and card.get("id") is float and card.get("s") is float and card.get("k") is String and card.get("v") is float and card.get("n") is String

static func complete(data: Dictionary) -> bool:
	var game: Variant = data.get("game")
	if not game is String or not game in GAMES or not data.get("room") is String or not valid_room(data["room"]):
		return false
	if game == "handsoff":
		return complete_handsoff(data)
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
	elif (data.has("board") or data.get("game") == "handsoff") and complete(data):
		view = data
		view_at = Time.get_ticks_msec()
		view.last = view.last.map(func(i: Variant) -> int: return int(i) if i is float else -1)  # JSON numbers are floats; `in` needs ints
		room = view.room
		set_process(true)
		_save()
	elif data.has("board") or data.has("game"):
		_lost()  # not a whole table: keep what is shown and ask again
		return
	changed.emit()

# The server said no. A table that has ended for this seat sends the player to the lobby with the reason.
func _failed(action: String, message: String) -> void:
	notice = message
	if message == "Invalid session.":
		token = _new_token()  # this seat's secret was refused: start a new one
	if message in ENDED and (action == "poll" or not view.is_empty()) and (_asked == room or message == "Invalid session."):  # a code for another table leaves this one open
		set_process(false)
		view = {}
	if message in [ROOM_GONE, LEFT, "This room is already full."] and _asked == room:
		_forget()  # Resume would only say the same again
	if message == LEFT:
		notice = ""

func _forget() -> void:
	room = ""
	_save()

## The AI's strength for the next game, remembered across launches.
func set_skill(level: int) -> void:
	skill = clampi(level, 0, 2)
	_save()

func _save() -> void:
	if path != "":
		var cfg := SaveFile.read_cfg(path)  # what a newer version added stays
		cfg.set_value("seat","token",token)
		cfg.set_value("seat","room",room)
		cfg.set_value("lobby","skill",skill)
		cfg.set_value("handsoff","name",player_name)
		cfg.set_value("handsoff","deck",deck)
		SaveFile.save(path,cfg.encode_to_text())

var _skip_ready := false

func _process(delta: float) -> void:
	if _skip_ready != (skip_in() == 0.0):
		_skip_ready = not _skip_ready
		changed.emit()  # the Skip button appears without a new view
	_wait -= delta
	if _wait <= 0 and pending == "":
		send("poll")
