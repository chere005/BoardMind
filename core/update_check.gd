## Update logic without nodes or network: versions, the feed (release.json), the signed SHA256SUMS.txt.
## Same file in every Mind app; the app name comes from config/name, the slug is its lower case (or SLUG).
## The lane signs SHA256SUMS.txt with an RSA key kept outside the repo (openssl dgst -sha256 -sign); the public
## half ships in data/update-key.pub.pem. No key in the build = no updates are offered.
class_name UpdateCheck
extends RefCounted

const SITE := "https://seancheren.com"
const SLUG := ""  ## "" = lower case config/name; set when the site folder differs
const FEED_PATH := "/downloads/release.json"  ## beside the downloads, where the lane writes it
const KEY_PATH := "res://data/update-key.pub.pem"
const SUMS := "SHA256SUMS.txt"
const SIG := "SHA256SUMS.txt.sig"

## Tests put a throwaway public key here ("" = the one in the build).
static var key_override := ""

static func app_name() -> String:
	return str(ProjectSettings.get_setting("application/config/name"))

static func slug() -> String:
	return SLUG if SLUG != "" else app_name().to_lower()

static func running_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version"))

static func feed_url() -> String:
	return "%s/%s%s" % [SITE, slug(), FEED_PATH]

## Only the desktop apps update themselves; the web build is the site and iOS goes through the lane.
static func supported(os_name: String) -> bool:
	return os_name in ["Windows", "macOS", "Linux"]

## Whether the Info screen has "Check for updates": the Mac and Windows desktop apps with the update key built in
## (not Linux, though it updates itself too).
static func button(os_name: String) -> bool:
	return supported(os_name) and os_name in ["Windows", "macOS"] and public_key() != ""

static func valid_version(v: String) -> bool:
	var re := RegEx.create_from_string("^\\d+(\\.\\d+){1,3}$")
	return re.search(v) != null

## -1, 0, 1 by numeric parts (0.9.0 < 0.10.0); an invalid version compares as 0.
static func compare(a: String, b: String) -> int:
	if not valid_version(a) or not valid_version(b):
		return 0
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0

static func newer(candidate: String, running: String) -> bool:
	return compare(candidate, running) > 0

## {"version": String, "assets": {name: url}} or {} if the text is not a usable feed.
static func parse_feed(text: String) -> Dictionary:
	var json := JSON.new()  # parse() is quiet on garbage
	var data: Variant = json.data if json.parse(text) == OK else null
	if not data is Dictionary or not data.get("tag_name") is String or not data.get("assets") is Array:
		return {}
	var version: String = data["tag_name"].trim_prefix("v")
	if not valid_version(version):
		return {}
	var assets := {}
	for a: Variant in data["assets"]:
		if a is Dictionary and a.get("name") is String and a.get("browser_download_url") is String:
			assets[a["name"]] = a["browser_download_url"]
	return {"version": version, "assets": assets}

## The download for this system, named by the lane: <App>-<ver>-windows-x64-setup.exe, <App>-<ver>-macOS-<arch>.zip
## or <App>-<ver>-linux-<arch>.tar.gz.
## "" when this system has none (never guessed from the feed's listing).
static func asset_name(os_name: String, arch: String, version: String) -> String:
	match os_name:
		"Windows":
			return "%s-%s-windows-x64-setup.exe" % [app_name(), version] if arch == "x86_64" else ""
		"macOS":
			return "%s-%s-macOS-%s.zip" % [app_name(), version, arch] if arch in ["arm64", "x86_64"] else ""
		"Linux":
			return "%s-%s-linux-%s.tar.gz" % [app_name(), version, arch] if arch in ["arm64", "x86_64"] else ""
	return ""

## What to offer: {"version", "asset", "url", "sums_url", "sig_url"} or {} (not newer, no asset, no key, unsupported).
static func offer(feed: Dictionary, running: String, os_name: String, arch: String) -> Dictionary:
	if feed.is_empty() or not supported(os_name) or public_key() == "" or not newer(feed["version"], running):
		return {}
	var assets: Dictionary = feed["assets"]
	var asset := asset_name(os_name, arch, feed["version"])
	if asset == "" or not assets.has(asset) or not assets.has(SUMS) or not assets.has(SIG):
		return {}
	return {"version": feed["version"], "asset": asset, "url": assets[asset], "sums_url": assets[SUMS], "sig_url": assets[SIG]}

## name -> lower-case SHA-256 hex from `shasum -a 256` output ("<hex>  <name>"); bad lines are skipped.
static func parse_sums(text: String) -> Dictionary:
	var out := {}
	var re := RegEx.create_from_string("^([0-9a-fA-F]{64}) [ *](.+)$")
	for line in text.split("\n"):
		var m := re.search(line.strip_edges(false, true))
		if m != null:
			out[m.get_string(2)] = m.get_string(1).to_lower()
	return out

static func public_key() -> String:
	if key_override != "":
		return key_override
	return FileAccess.get_file_as_string(KEY_PATH) if FileAccess.file_exists(KEY_PATH) else ""

static func sha256(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

## True only for a valid RSA PKCS#1 v1.5 SHA-256 signature of `data` by the public key.
static func verify_signature(data: PackedByteArray, signature: PackedByteArray, pem := "") -> bool:
	if pem == "":
		pem = public_key()
	if not pem.contains("-----BEGIN") or signature.is_empty():
		return false
	var key := CryptoKey.new()
	if key.load_from_string(pem, true) != OK:
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, sha256(data), signature, key)

## `url` with x=<token> added to its query, so the edge cache passes the request to the site.
static func cache_busted(url: String, token: String) -> String:
	return "%s%sx=%s" % [url, "&" if url.contains("?") else "?", token]

## Arguments for the Windows setup started by the updater. A copy the setup installed (uninstall.exe beside the
## exe) updates silently in place and starts again. Any other copy (the bare-exe zip) gets the setup's own pages,
## so the person sees where it installs (it can be this copy's folder) instead of a second copy appearing silently.
static func setup_args(exe_path: String) -> PackedStringArray:
	if FileAccess.file_exists(exe_path.get_base_dir().path_join("uninstall.exe")):
		return PackedStringArray(["/S", "/UPDATE"])
	return PackedStringArray()

## The file's SHA-256 is the listed one for `name` (a file the sums do not list never matches).
static func file_matches(path: String, name: String, sums: Dictionary) -> bool:
	return sums.has(name) and FileAccess.file_exists(path) and FileAccess.get_sha256(path) == sums[name]

## Linux: what replaces what. `fresh` is the unpacked <App> folder of the archive and `names` its files; the running
## binary must be <App> in its own folder (the archive's layout). {"moves": [[new, old], ...]} with the binary first,
## or {"error": message}. Only plain file names from the archive are touched; other files in the folder stay.
static func linux_plan(exe_path: String, fresh: String, names: PackedStringArray) -> Dictionary:
	var app := app_name()
	if exe_path.get_file() != app:
		return {"error": "Not running from a %s folder. Nothing was installed." % app}
	if not app in names:
		return {"error": "The update has no %s." % app}
	var dir := exe_path.get_base_dir()
	var moves := [[fresh.path_join(app), exe_path]]
	for n in names:
		if n != app and n != "" and not n.begins_with(".") and not n.contains("/") and not n.contains("\\"):
			moves.append([fresh.path_join(n), dir.path_join(n)])
	return {"moves": moves}
