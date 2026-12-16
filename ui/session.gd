extends Node

signal changed
const SITE := "https://seancheren.com/boardmind/"
var site := SITE
var path := "user://seat.cfg"
var token := ""
var room := ""
var solo := false
var skill := 1
var view := {}
var notice := ""
var pending := ""
var _wait := 0.0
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
		token = cfg.get_value("seat", "token", "")
		room = cfg.get_value("seat", "room", "")
	if token.is_empty():
		token = Crypto.new().generate_random_bytes(24).hex_encode()
	set_process(false)

func leave() -> void:
	set_process(false)
	_http.cancel_request()
	pending = ""
	view = {}
	notice = ""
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

func _done(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if result != HTTPRequest.RESULT_SUCCESS or status != 200 or not data is Dictionary:
		_lost()
		return
	pending = ""
	_wait = 0.9
	if data.has("error"):
		notice = data.error
	elif data.has("board"):
		view = data
		room = view.room
		set_process(true)
		if path != "":
			var cfg := ConfigFile.new()
			cfg.set_value("seat","token",token)
			cfg.set_value("seat","room",room)
			cfg.save(path)
	changed.emit()

func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0 and pending == "":
		send("poll")
