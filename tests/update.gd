## Headless checks for the updater: versions, feed, sums, signatures, platform choice, and the whole
## check -> download -> verify path against a loopback HTTP server (no network, no install is run).
## Run: Godot --headless --path . -s tests/update.gd   (exit code 0 only if every check passes)
## Keys are throwaway ones made here; nothing is written outside the cache folder, which is wiped at the end.
extends SceneTree

const Updater := preload("res://ui/updater.gd")

var _failed := 0
var _started := Time.get_ticks_msec()
var _server := TCPServer.new()
var _peers: Array[StreamPeerTCP] = []
var _bufs: Array[PackedByteArray] = []
var _routes := {}  ## path -> PackedByteArray
var _redirects := {}  ## path -> Location (a 302)
var _requests: Array[String] = []  ## request targets as sent, query included
var _hits := 0
var _dir := OS.get_cache_dir().path_join("boardmind-update-test")

func _initialize() -> void:
	_pure()
	_installer()
	await _loopback()
	await _linux_apply()
	Updater.wipe(_dir)
	UpdateCheck.key_override = ""
	print("%d failed" % _failed)
	quit(1 if _failed else 0)

func _process(_delta: float) -> bool:
	_serve()
	if Time.get_ticks_msec() - _started > 90000:
		print("FAIL  timeout")
		quit(2)
	return false

func _installer() -> void:
	var nsi := FileAccess.get_file_as_string("res://tools/windows/installer.nsi")
	var at_inst := nsi.find('Section "Install"')
	var at_un := nsi.find('Section "Uninstall"')
	_check("installer: has an Install and an Uninstall section", at_inst >= 0 and at_un > at_inst)
	var inst := nsi.substr(at_inst, at_un - at_inst)
	var un := nsi.substr(at_un)
	_check("installer: one MENU_FOLDER define names GameMind", nsi.count('!define MENU_FOLDER') == 1 and nsi.contains('!define MENU_FOLDER "GameMind"'))
	_check("installer: install and uninstall both use the per-user Start menu", inst.contains("SetShellVarContext current") and un.contains("SetShellVarContext current") and not nsi.contains("SetShellVarContext all"))
	_check("installer: the shortcut is made in the GameMind folder", inst.contains('CreateDirectory "$SMPROGRAMS\\${MENU_FOLDER}"') and inst.contains('CreateShortcut "$SMPROGRAMS\\${MENU_FOLDER}\\${APP_NAME}.lnk"') and inst.count("CreateShortcut") == 1)
	_check("installer: install (manual or the updater's /S) removes the old root shortcut", inst.contains('Delete "$SMPROGRAMS\\${APP_NAME}.lnk"'))
	_check("installer: uninstall removes only this app's shortcut", un.contains('Delete "$SMPROGRAMS\\${MENU_FOLDER}\\${APP_NAME}.lnk"') and not un.contains("*.lnk") and not un.contains('Delete "$SMPROGRAMS\\${MENU_FOLDER}\\*'))
	_check("installer: uninstall removes the GameMind folder only when empty", un.contains('RMDir "$SMPROGRAMS\\${MENU_FOLDER}"') and not nsi.contains("RMDir /r"))

func _check(label: String, ok: bool) -> void:
	print(("ok    " if ok else "FAIL  ") + label)
	if not ok:
		_failed += 1

func _keypair() -> Array:
	var crypto := Crypto.new()
	var key := crypto.generate_rsa(2048)
	return [key, key.save_to_string(true)]  ## [private key, public PEM]

func _sign(data: PackedByteArray, key: CryptoKey) -> PackedByteArray:
	return Crypto.new().sign(HashingContext.HASH_SHA256, UpdateCheck.sha256(data), key)

func _feed(version: String, names: Array, base := "https://seancheren.com/boardmind/downloads") -> String:
	var assets := []
	for n: String in names:
		assets.append({"name": n, "size": 1, "browser_download_url": base + "/" + n})
	return JSON.stringify({"tag_name": version, "published_at": "2026-12-18T00:00:00Z", "assets": assets})

func _pure() -> void:
	_check("compare: numeric, not textual", UpdateCheck.compare("0.9.0", "0.10.0") == -1 and UpdateCheck.compare("0.6.0", "0.6.0") == 0 and UpdateCheck.compare("1.0.0", "0.99.9") == 1)
	_check("compare: missing parts are zero", UpdateCheck.compare("1.2", "1.2.0") == 0 and UpdateCheck.compare("1.2.1", "1.2") == 1)
	_check("compare: junk never counts as newer", not UpdateCheck.newer("abc", "0.6.0") and not UpdateCheck.newer("0.7.0", "") and not UpdateCheck.newer("0.7.0-beta", "0.6.0"))
	_check("newer only when greater", UpdateCheck.newer("0.7.0", "0.6.0") and not UpdateCheck.newer("0.6.0", "0.6.0") and not UpdateCheck.newer("0.5.0", "0.6.0"))
	_check("the feed url comes from the app name", UpdateCheck.feed_url() == "https://seancheren.com/boardmind/downloads/release.json")
	var names := ["BoardMind-0.7.0-macOS-arm64.zip", "BoardMind-0.7.0-macOS-x86_64.zip", "BoardMind-0.7.0-windows-x64.zip", "BoardMind-0.7.0-windows-x64-setup.exe", "BoardMind-0.7.0-linux-x86_64.tar.gz", "BoardMind-0.7.0-linux-arm64.tar.gz", "SHA256SUMS.txt", "SHA256SUMS.txt.sig"]
	var feed := UpdateCheck.parse_feed(_feed("0.7.0", names))
	_check("feed: version and assets", feed["version"] == "0.7.0" and feed["assets"].size() == 8)
	_check("feed: a v prefix is accepted", UpdateCheck.parse_feed(_feed("v0.7.0", names))["version"] == "0.7.0")
	_check("feed: garbage is refused", UpdateCheck.parse_feed("").is_empty() and UpdateCheck.parse_feed("[1]").is_empty() and UpdateCheck.parse_feed("{\"tag_name\":\"x\",\"assets\":[]}").is_empty() and UpdateCheck.parse_feed("{\"tag_name\":\"0.7.0\"}").is_empty())
	var good := "a".repeat(64)
	var sums := UpdateCheck.parse_sums("%s  BoardMind-0.7.0-windows-x64.zip\n%s *star.bin\nnot a line\n%s  short\r\n%s  upper.zip\n" % [good, good, "b".repeat(63), "ABCDEF0123456789".repeat(4)])
	_check("sums: shasum and binary-mode lines", sums.size() == 3 and sums["BoardMind-0.7.0-windows-x64.zip"] == good and sums["star.bin"] == good)
	_check("sums: bad lines skipped, hex lower-cased", not sums.has("short") and sums["upper.zip"] == "abcdef0123456789".repeat(4))
	_check("asset: Windows is the setup", UpdateCheck.asset_name("Windows", "x86_64", "0.7.0") == "BoardMind-0.7.0-windows-x64-setup.exe")
	_check("asset: macOS matches the architecture", UpdateCheck.asset_name("macOS", "arm64", "0.7.0") == "BoardMind-0.7.0-macOS-arm64.zip" and UpdateCheck.asset_name("macOS", "x86_64", "0.7.0") == "BoardMind-0.7.0-macOS-x86_64.zip")
	_check("asset: Linux matches the architecture", UpdateCheck.asset_name("Linux", "x86_64", "0.7.0") == "BoardMind-0.7.0-linux-x86_64.tar.gz" and UpdateCheck.asset_name("Linux", "arm64", "0.7.0") == "BoardMind-0.7.0-linux-arm64.tar.gz")
	_check("asset: unknown architectures have none", UpdateCheck.asset_name("macOS", "ppc", "0.7.0") == "" and UpdateCheck.asset_name("Windows", "arm64", "0.7.0") == "" and UpdateCheck.asset_name("Linux", "x86_32", "0.7.0") == "" and UpdateCheck.asset_name("Linux", "arm32", "0.7.0") == "")
	var pair := _keypair()
	UpdateCheck.key_override = pair[1]
	var o := UpdateCheck.offer(feed, "0.6.0", "Windows", "x86_64")
	_check("offer: Windows gets the setup, the sums and the signature", o.get("asset") == "BoardMind-0.7.0-windows-x64-setup.exe" and o["url"].ends_with("/BoardMind-0.7.0-windows-x64-setup.exe") and o["sums_url"].ends_with("/SHA256SUMS.txt") and o["sig_url"].ends_with("/SHA256SUMS.txt.sig"))
	_check("offer: Apple silicon and Intel Macs get their own zip", UpdateCheck.offer(feed, "0.6.0", "macOS", "arm64").get("asset") == "BoardMind-0.7.0-macOS-arm64.zip" and UpdateCheck.offer(feed, "0.6.0", "macOS", "x86_64").get("asset") == "BoardMind-0.7.0-macOS-x86_64.zip")
	_check("offer: x86_64 and arm64 Linux get their own archive", UpdateCheck.offer(feed, "0.6.0", "Linux", "x86_64").get("asset") == "BoardMind-0.7.0-linux-x86_64.tar.gz" and UpdateCheck.offer(feed, "0.6.0", "Linux", "arm64").get("url", "").ends_with("/BoardMind-0.7.0-linux-arm64.tar.gz"))
	_check("offer: a Linux system without its archive gets nothing", UpdateCheck.offer(UpdateCheck.parse_feed(_feed("0.7.0", names.filter(func(n: String) -> bool: return not n.contains("linux-arm64")))), "0.6.0", "Linux", "arm64").is_empty())
	_check("offer: never on web, iOS or Android", ["Web", "iOS", "Android"].all(func(os: String) -> bool: return UpdateCheck.offer(feed, "0.6.0", os, "x86_64").is_empty()))
	_check("offer: nothing when not newer", UpdateCheck.offer(feed, "0.7.0", "Windows", "x86_64").is_empty() and UpdateCheck.offer(feed, "0.8.0", "Windows", "x86_64").is_empty())
	var no_sig := UpdateCheck.parse_feed(_feed("0.7.0", names.slice(0, 5)))
	_check("offer: nothing without the signature file", UpdateCheck.offer(no_sig, "0.6.0", "Windows", "x86_64").is_empty())
	var no_asset := UpdateCheck.parse_feed(_feed("0.7.0", ["SHA256SUMS.txt", "SHA256SUMS.txt.sig"]))
	_check("offer: nothing when this system's asset is missing", UpdateCheck.offer(no_asset, "0.6.0", "Windows", "x86_64").is_empty())
	UpdateCheck.key_override = ""
	_check("offer: nothing in a build without a public key (when none is shipped)", UpdateCheck.public_key() != "" or UpdateCheck.offer(feed, "0.6.0", "Windows", "x86_64").is_empty())
	# signatures
	var data := "%s  a.zip\n" % good
	var bytes := data.to_utf8_buffer()
	var other := _keypair()
	var sig := _sign(bytes, pair[0])
	_check("signature: good", UpdateCheck.verify_signature(bytes, sig, pair[1]))
	_check("signature: changed text fails", not UpdateCheck.verify_signature((data + " ").to_utf8_buffer(), sig, pair[1]))
	var flipped := sig.duplicate()
	flipped[10] = flipped[10] ^ 1
	_check("signature: changed signature fails", not UpdateCheck.verify_signature(bytes, flipped, pair[1]))
	_check("signature: another key's fails", not UpdateCheck.verify_signature(bytes, _sign(bytes, other[0]), pair[1]))
	_check("signature: missing or empty fails", not UpdateCheck.verify_signature(bytes, PackedByteArray(), pair[1]) and not UpdateCheck.verify_signature(bytes, sig, "") and not UpdateCheck.verify_signature(bytes, sig, "not a key"))
	_check("signature: a truncated signature fails", not UpdateCheck.verify_signature(bytes, sig.slice(0, 100), pair[1]))
	# file hashes
	DirAccess.make_dir_recursive_absolute(_dir)
	var path := _dir.path_join("file.bin")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("payload")
	f.close()
	var hex := "payload".sha256_text()
	_check("hash: the listed one matches", UpdateCheck.file_matches(path, "file.bin", {"file.bin": hex}))
	_check("hash: a wrong one is refused", not UpdateCheck.file_matches(path, "file.bin", {"file.bin": good}))
	_check("hash: an unlisted file is refused", not UpdateCheck.file_matches(path, "file.bin", {"other.bin": hex}) and not UpdateCheck.file_matches(path + "x", "file.bin", {"file.bin": hex}))
	# cache buster
	_check("cache buster: a query is added, or extended", UpdateCheck.cache_busted("https://a/b.json", "1f") == "https://a/b.json?x=1f" and UpdateCheck.cache_busted("https://a/b.json?v=2", "1f") == "https://a/b.json?v=2&x=1f")
	# Windows setup switches
	var bare := _dir.path_join("bare")
	var installed := _dir.path_join("installed")
	DirAccess.make_dir_recursive_absolute(bare)
	DirAccess.make_dir_recursive_absolute(installed)
	FileAccess.open(installed.path_join("uninstall.exe"), FileAccess.WRITE).close()
	_check("setup: an installed copy updates silently and starts again", UpdateCheck.setup_args(installed.path_join("BoardMind.exe")) == PackedStringArray(["/S", "/UPDATE"]))
	_check("setup: a bare copy gets the setup's pages (no silent second copy)", UpdateCheck.setup_args(bare.path_join("BoardMind.exe")).is_empty())
	# Linux replace plan
	var plan := UpdateCheck.linux_plan("/opt/games/BoardMind/BoardMind", "/c/u/BoardMind", PackedStringArray(["README.txt", "BoardMind", "BoardMind.desktop", "BoardMind.png", ".hidden"]))
	_check("linux plan: the binary first, then each archive file beside it", plan.get("moves") == [["/c/u/BoardMind/BoardMind", "/opt/games/BoardMind/BoardMind"], ["/c/u/BoardMind/README.txt", "/opt/games/BoardMind/README.txt"], ["/c/u/BoardMind/BoardMind.desktop", "/opt/games/BoardMind/BoardMind.desktop"], ["/c/u/BoardMind/BoardMind.png", "/opt/games/BoardMind/BoardMind.png"]])
	_check("linux plan: an archive without the binary installs nothing", UpdateCheck.linux_plan("/opt/BoardMind/BoardMind", "/c/u/BoardMind", PackedStringArray(["README.txt"])).has("error"))
	_check("linux plan: a binary not named BoardMind (an editor, a renamed copy) installs nothing", UpdateCheck.linux_plan("/usr/bin/godot", "/c/u/BoardMind", PackedStringArray(["BoardMind"])).has("error"))
	# the key in the build
	var shipped := FileAccess.get_file_as_string(UpdateCheck.KEY_PATH) if FileAccess.file_exists(UpdateCheck.KEY_PATH) else ""
	var public := CryptoKey.new()
	_check("key: data/update-key.pub.pem ships and is a public key", shipped.begins_with("-----BEGIN PUBLIC KEY-----") and public.load_from_string(shipped, true) == OK and UpdateCheck.public_key() == shipped)
	_check("key: a release is offered with the shipped key", not UpdateCheck.offer(feed, "0.6.0", "Windows", "x86_64").is_empty())

# --- loopback ---

func _serve() -> void:
	if not _server.is_listening():
		return
	while _server.is_connection_available():
		_peers.append(_server.take_connection())
		_bufs.append(PackedByteArray())
	for i in range(_peers.size() - 1, -1, -1):
		var p := _peers[i]
		p.poll()
		if p.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.remove_at(i)
			_bufs.remove_at(i)
			continue
		var n := p.get_available_bytes()
		if n > 0:
			_bufs[i].append_array(p.get_data(n)[1])
		var req := _bufs[i].get_string_from_ascii()
		if req.contains("\r\n\r\n"):
			var target := req.split(" ")[1]
			var path := target.split("?")[0]
			_hits += 1
			_requests.append(target)
			var body: PackedByteArray = _routes.get(path, PackedByteArray())
			var status := "200 OK" if _routes.has(path) else "404 Not Found"
			if _redirects.has(path):
				status = "302 Found\r\nLocation: %s" % _redirects[path]
				body = PackedByteArray()
			var head := "HTTP/1.1 %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, body.size()]
			p.put_data(head.to_ascii_buffer())
			p.put_data(body)
			p.disconnect_from_host()
			_peers.remove_at(i)
			_bufs.remove_at(i)

func _listen() -> String:
	for port in range(38650, 38700):
		if _server.listen(port, "127.0.0.1") == OK:
			return "http://127.0.0.1:%d" % port
	return ""

func _updater(base: String) -> Node:
	OS.set_environment(Updater.ENV_FEED, base + "/boardmind/downloads/release.json")
	var up: Node = Updater.new()
	up.os_name = "Windows"
	up.arch = "x86_64"
	up.running = "0.6.0"
	up.automatic = false
	up.launch = false
	up.cache_dir = _dir.path_join("dl")
	root.add_child(up)
	return up

## Serves a release of `version`; the sums list `listed` for the setup and are signed by `signer`.
func _publish(base: String, version: String, setup: PackedByteArray, listed: String, signer: CryptoKey) -> void:
	var setup_name := "BoardMind-%s-windows-x64-setup.exe" % version
	var sums := ("%s  %s\n%s  other.zip\n" % [listed, setup_name, "c".repeat(64)]).to_utf8_buffer()
	_redirects = {}
	_routes = {
		"/boardmind/downloads/release.json": _feed(version, [setup_name, "SHA256SUMS.txt", "SHA256SUMS.txt.sig"], base + "/boardmind/downloads").to_utf8_buffer(),
		"/boardmind/downloads/" + setup_name: setup,
		"/boardmind/downloads/SHA256SUMS.txt": sums,
		"/boardmind/downloads/SHA256SUMS.txt.sig": _sign(sums, signer),
	}

## Waits for the first of the signals; returns {"which": signal name, "value": its argument} (or "timeout").
func _wait(signals: Array) -> Dictionary:
	var state := {"which": "timeout", "value": null}
	for s: Signal in signals:
		s.connect(func(v: Variant = null) -> void:
			if state["which"] == "timeout":
				state["which"] = String(s.get_name())
				state["value"] = v, CONNECT_ONE_SHOT)
	var t := Time.get_ticks_msec()
	while state["which"] == "timeout" and Time.get_ticks_msec() - t < 20000:
		await process_frame
	return state
# The button behind the ⓘ: Mac and Windows only; it tells a finished check from a failed one.
func _button(base: String, pair: Array) -> void:
	var up := _updater(base)
	for os in ["Windows", "macOS"]:
		up.os_name = os
		_check("button: %s has it" % os, up.has_button())
	for os in ["Linux", "Web", "iOS", "Android"]:
		up.os_name = os
		_check("button: %s has none" % os, not up.has_button())
	up.os_name = "Windows"
	_check("button: it starts as Check for updates", up.button_label(false) == "Check for updates" and up.button_label(true) == "Check for updates")
	_publish(base, "0.6.0", "MZ".to_utf8_buffer(), "a".repeat(64), pair[0])
	up.press_button()
	_check("button: it says when it is checking", up.button_label(true) == "Checking…")
	await _wait([up.checked])
	_check("button: nothing newer reads Up to date, and only once pressed", up.button_label(true) == "Up to date" and up.button_label(false) == "Check for updates" and not up._bar.visible)
	_routes = {}
	up.press_button()
	await _wait([up.checked])
	_check("button: a failed check does not read Up to date", up.button_label(true) == "Could not check. Try again")
	_publish(base, "9.9.0", "MZ".to_utf8_buffer(), "a".repeat(64), pair[0])
	up.press_button()
	await _wait([up.checked])
	up.hide_until_next_launch()
	_check("button: a found version stays offered after Later", up.button_label(false) == "Update to 9.9.0" and not up._bar.visible)
	up.press_button()
	_check("button: pressing it again installs and shows the bar", up._busy and up._bar.visible and up.button_label(true) == "Downloading 9.9.0")
	await _wait([up.verified, up.failed])
	up.queue_free()
	await process_frame
	Updater.wipe(_dir.path_join("dl"))

func _loopback() -> void:
	await process_frame  # the tree must be running to host nodes
	var base := _listen()
	_check("loopback server listens", base != "")
	if base == "":
		return
	var pair := _keypair()
	var other := _keypair()
	UpdateCheck.key_override = pair[1]
	var setup := ("MZ setup " + "x".repeat(70000)).to_utf8_buffer()
	var hex := _hex(setup)
	await _button(base, pair)

	# 1. a good release: found, signed, hashed, downloaded
	_publish(base, "0.7.0", setup, hex, pair[0])
	_requests.clear()
	var up := _updater(base)
	var o: Dictionary = await up.check()
	_check("loopback: a newer release is offered", o.get("version") == "0.7.0" and up._bar.visible)
	up.install()
	var r := await _wait([up.verified, up.failed])
	var got: String = str(r["value"])
	_check("loopback: the download is verified and kept for the installer", r["which"] == "verified" and FileAccess.get_sha256(got) == hex and got.ends_with("windows-x64-setup.exe"))
	var busted := _requests.filter(func(t: String) -> bool: return t.contains("?x="))
	var plain := _requests.filter(func(t: String) -> bool: return not t.contains("?"))
	_check("loopback: the feed, the sums and the signature skip the edge cache", busted.size() == 3 and busted.any(func(t: String) -> bool: return t.begins_with("/boardmind/downloads/release.json?x=")) and busted.any(func(t: String) -> bool: return t.begins_with("/boardmind/downloads/SHA256SUMS.txt?x=")) and busted.any(func(t: String) -> bool: return t.begins_with("/boardmind/downloads/SHA256SUMS.txt.sig?x=")))
	_check("loopback: the versioned setup is fetched as named", plain == ["/boardmind/downloads/BoardMind-0.7.0-windows-x64-setup.exe"])
	up.queue_free()
	await process_frame
	Updater.wipe(_dir.path_join("dl"))

	# 2. the same version: nothing
	_publish(base, "0.6.0", setup, hex, pair[0])
	up = _updater(base)
	up._checked_at = 0.0
	o = await up.check()
	_check("loopback: the running version is not offered", o.is_empty() and not up._bar.visible)
	# The repeat goes by the clock: timers stop while the computer sleeps.
	var now := Time.get_unix_time_from_system()
	_check("clock: a check restarts it, so none is due a step later", not up.due(now + Updater.STEP))
	_check("clock: a check is due six hours later", up.due(now + Updater.INTERVAL + 1.0))
	up.queue_free()

	# 3. signed by another key
	_publish(base, "0.7.0", setup, hex, other[0])
	up = _updater(base)
	await up.check()
	up.install()
	r = await _wait([up.verified, up.failed])
	_check("loopback: a wrong signature runs nothing", r["which"] == "failed" and str(r["value"]).contains("signed") and not FileAccess.file_exists(_dir.path_join("dl").path_join("BoardMind-0.7.0-windows-x64-setup.exe")))
	_check("loopback: the failure is shown, the bar stays so it can be retried", up.message != "" and up._bar.visible and not up._busy)
	up.queue_free()

	# 4. signed, but the asset is not what the sums list
	_publish(base, "0.7.0", setup, "d".repeat(64), pair[0])
	up = _updater(base)
	await up.check()
	up.install()
	r = await _wait([up.verified, up.failed])
	_check("loopback: a wrong hash is refused and the download deleted", r["which"] == "failed" and str(r["value"]).contains("damaged") and not DirAccess.dir_exists_absolute(_dir.path_join("dl")))
	up.queue_free()

	# 5. the signature file is missing from the server
	_publish(base, "0.7.0", setup, hex, pair[0])
	_routes.erase("/boardmind/downloads/SHA256SUMS.txt.sig")
	up = _updater(base)
	await up.check()
	up.install()
	r = await _wait([up.verified, up.failed])
	_check("loopback: a missing signature runs nothing", r["which"] == "failed")
	up.queue_free()

	# 5b. redirects are refused (no hop away from the URL the updater starts with)
	_publish(base, "0.7.0", setup, hex, pair[0])
	_routes["/boardmind/downloads/moved.json"] = _routes["/boardmind/downloads/release.json"]
	_redirects["/boardmind/downloads/release.json"] = base + "/boardmind/downloads/moved.json"
	up = _updater(base)
	o = await up.check()
	_check("loopback: a redirected feed offers nothing", o.is_empty() and not up._bar.visible)
	up.queue_free()
	_publish(base, "0.7.0", setup, hex, pair[0])
	_routes["/boardmind/downloads/moved.exe"] = setup
	_redirects["/boardmind/downloads/BoardMind-0.7.0-windows-x64-setup.exe"] = base + "/boardmind/downloads/moved.exe"
	up = _updater(base)
	await up.check()
	up.install()
	r = await _wait([up.verified, up.failed])
	_check("loopback: a redirected download runs nothing", r["which"] == "failed" and str(r["value"]).contains("download"))
	up.queue_free()

	# 6. web and iOS never even ask
	_publish(base, "0.7.0", setup, hex, pair[0])
	for os in ["Web", "iOS"]:
		up = _updater(base)
		up.os_name = os
		var before := _hits
		o = await up.check()
		_check("loopback: %s never asks the server or offers" % os, o.is_empty() and _hits == before)
		up.queue_free()

	# 7. Later hides the bar until the next launch
	up = _updater(base)
	await up.check()
	var shown: bool = up._bar.visible
	up.hide_until_next_launch()
	_check("loopback: Later hides the bar", shown and not up._bar.visible)
	await up.check()
	_check("loopback: a later check keeps it hidden", not up._bar.visible)
	up.queue_free()

	# 8. a table on screen: no bar, no install (an online game is never dropped)
	up = _updater(base)
	await up.check()
	up.table_open = true
	up.refresh()
	_check("loopback: the bar waits while a table is open", not up._bar.visible)
	var asked := _hits
	up.install()
	await process_frame
	_check("loopback: Install does nothing while a table is open", _hits == asked and not up._busy)
	up.table_open = false
	up.refresh()
	_check("loopback: the bar returns in the lobby", up._bar.visible)
	up.queue_free()
	_server.stop()
	OS.set_environment(Updater.ENV_FEED, "")

## The Linux swap, run for real with /bin/sh on a scratch folder: a verified archive replaces the binary and its files,
## leaves other files alone and starts the new binary.
func _linux_apply() -> void:
	if OS.get_name() == "Windows":
		print("skip  linux apply: the swap script needs /bin/sh, which Windows does not have; it runs on Mac and Linux")
		return
	var root_dir := _dir.path_join("linux")
	var install_dir := root_dir.path_join("games/BoardMind")
	var src := root_dir.path_join("src/BoardMind")
	DirAccess.make_dir_recursive_absolute(install_dir)
	DirAccess.make_dir_recursive_absolute(src)
	var marker := root_dir.path_join("started")
	_write(install_dir.path_join("BoardMind"), "#!/bin/sh\necho old > '%s'\n" % marker)
	_write(install_dir.path_join("README.txt"), "old readme")
	_write(install_dir.path_join("notes.txt"), "the player's own file")
	_write(src.path_join("BoardMind"), "#!/bin/sh\necho new > '%s'\n" % marker)
	_write(src.path_join("README.txt"), "new readme")
	_write(src.path_join("BoardMind.desktop"), "[Desktop Entry]\n")
	OS.execute("/bin/chmod", ["755", install_dir.path_join("BoardMind"), src.path_join("BoardMind")])
	var archive := root_dir.path_join("BoardMind-0.7.0-linux-x86_64.tar.gz")
	_check("linux apply: test archive made", OS.execute("tar", ["-czf", archive, "-C", src.get_base_dir(), "BoardMind"]) == 0)
	var out := []
	OS.execute("/bin/sh", ["-c", "echo $$"], out)  # a finished process: the script does not wait
	var up: Node = Updater.new()
	up.os_name = "Linux"
	up.automatic = false
	up.cache_dir = root_dir.path_join("work")
	DirAccess.make_dir_recursive_absolute(up.cache_dir)
	root.add_child(up)
	var err: String = up._apply_linux(archive, install_dir.path_join("BoardMind"), int(str(out[0]).strip_edges()))
	_check("linux apply: starts the swap", err == "")
	var t := Time.get_ticks_msec()
	while not FileAccess.file_exists(marker) and Time.get_ticks_msec() - t < 10000:
		await process_frame
	await create_timer(0.3).timeout
	_check("linux apply: the new binary is started", FileAccess.get_file_as_string(marker).strip_edges() == "new")
	_check("linux apply: the archive's files replace the old ones", FileAccess.get_file_as_string(install_dir.path_join("README.txt")) == "new readme" and FileAccess.file_exists(install_dir.path_join("BoardMind.desktop")))
	_check("linux apply: other files stay, nothing staged is left", FileAccess.get_file_as_string(install_dir.path_join("notes.txt")) == "the player's own file" and not Array(DirAccess.get_files_at(install_dir)).any(func(n: String) -> bool: return n.ends_with(".update-new")))
	_check("linux apply: the download folder is removed", not DirAccess.dir_exists_absolute(up.cache_dir))
	var bad := root_dir.path_join("bad.tar.gz")
	OS.execute("tar", ["-czf", bad, "-C", install_dir, "README.txt"])
	up.cache_dir = root_dir.path_join("work2")
	DirAccess.make_dir_recursive_absolute(up.cache_dir)
	err = up._apply_linux(bad, install_dir.path_join("BoardMind"), 1)
	_check("linux apply: an archive without the app folder installs nothing", err != "" and FileAccess.get_file_as_string(install_dir.path_join("README.txt")) == "new readme")
	up.queue_free()

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _hex(b: PackedByteArray) -> String:
	return UpdateCheck.sha256(b).hex_encode()
