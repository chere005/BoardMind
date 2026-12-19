# BoardMind

Chess, Backgammon and Mancala for one or two players for iOS, macOS, Windows and [web](https://seancheren.com/boardmind/). No account or clock. Choose **Vs AI** to play alone or **Two players** to share a table. Both modes require an internet connection. Select a game to create a table as White. Share the six-digit code or tap it for a link. The second player joins as Black. Rematches swap colors.

**Chess** — Tap a piece and a destination or drag. Tap the king then its destination to castle. Pick a piece when promoting. The board marks check, the last move and legal destinations. The line above the board says whose move it is, with a pawn in the colour to move, and shows the last move: tap it to open the whole game in numbered pairs, newest at the bottom; scroll it with the wheel, a drag, the arrow keys, Page Up/Down or Home/End, and tap it again, tap outside or press Escape to close it. Offer or accept a draw, resign with confirmation, or leave via Tables without resigning. Resume opens the most recent table. Reuse an earlier code from the original app or browser profile to return. A table expires after 48 hours without a change.

**Backgammon** — The higher opening die starts using both dice. Tap a marked source, then a gold destination or Off. Your home is at the bottom right. Enter from the bar before moving other checkers. A single opposing checker can be hit. Doubles allow four moves. Use both dice if possible, otherwise the higher legal die. Bear off once all checkers are home. Single games include gammon and backgammon results, without a doubling cube.

**Mancala** — Kalah with six pits per side and four stones per pit. Choose a bottom pit to sow counterclockwise, skipping the other store. A final stone in your store earns another turn. Land in your own empty pit opposite a nonempty one to take both. Once a row empties, the other player collects their remaining stones. Most stones wins.

## Map

- Godot 4.6 loads main.tscn. ui/app.gd draws the table, menus, dialogs and the chess move list. Text uses the platform's interface font (Segoe UI, Helvetica Neue or Roboto) in regular and semibold; the web build uses Godot's built-in face. ui/pieces.gd renders the original vector set. palette/palette.json defines the purple light and dark themes for the board, dialogs and launch screen; its shared roles are GameMind's, so all four games match.
- The app always opens on the lobby. A table is drawn only after the website has sent a whole view; an answer that is not one, a table the website no longer has and a failed request all end in the lobby with a message. Every screen has a way out: Tables, Cancel while a request is out, and Escape (closes the move list or a dialog, then leaves the table).
- No launch flash: the app writes user://start.cfg (`project_settings_override`: theme background colour and the desktop window rect) on focus-out and close, so the next start opens in the theme colour at its last place and size. The colour stays #0f1115 dark and #f6f5f2 light in palette.json, project.godot, the web `head_include` and tools/ios.sh (which reads it from the palette). Tests set `App.start_path = ""`.
- ui/session.gd stores a seat secret in user://seat.cfg, ignoring a damaged file or one with the wrong kinds of value. Web uses the current directory. Native builds use the website. BOARDMIND_URL overrides it for loopback tests.
- server/api.php serializes table changes under a lock. Only the two seated tokens can read a table. The server stores hashes and the current game outside the web root.
- ui/boards.gd draws both new tables. server/backgammon.php and server/mancala.php validate moves. tests/tables.php checks rules and piece counts.
- server/computer.php picks legal moves on the server. Chess looks ahead one reply, Kalah searches five moves, and Backgammon weighs hits, safety and bearing off. tests/ai.php checks mate and complete games.
- server/chess.php generates legal moves and notation. Draws can be claimed on the current position after three repetitions or 50 moves. Five repetitions and 75 moves are automatic.
- tests/chess.php checks move counts and special cases. tests/test.gd plays two native clients through a local game and rematch. tests/launch.gd checks damaged seat and start files, failing loopback responses and the chess status line and move list. tools/test.sh runs them with isolated storage.
- Run `godot --headless --path . -s tools/icons.gd` to generate platform icons from the two word magnets in `icon.svg`. tools/notices.gd supplies Godot notices.
- tools/dtp.sh runs preflight, exports into the mounted SPACE build area (or the ClaudeDev image when SPACE is absent, skipping the iPhone build), signs and notarizes separate Mac downloads, publishes the website and release.json while retaining previous download links, installs the universal Mac app, tags and pushes. tools/ios.sh builds the signed iOS app and uses BOARDMIND_PHONE for an explicit installation target.
- core/update_check.gd + ui/updater.gd + tools/windows/installer.nsi are the Windows setup and signed in-app updater (README: Install and updates); tests/update.gd checks them.

Vs AI offers Easy, Medium and Hard in the lobby. The host's selection applies to the next game.

## Install and updates

**Windows.** Run `BoardMind-<version>-windows-x64-setup.exe` from seancheren.com/installers/ (`/boardmind/downloads/`). It installs for the current user only (no admin) to `%LOCALAPPDATA%\Programs\BoardMind`, adds a Start menu shortcut and an entry in Settings > Apps, and upgrades in place over an older bare `BoardMind.exe` in that folder. Uninstalling removes the program and the shortcut, never settings or the seat file (they live in the user data folder). `/S` installs silently, `/D=<folder>` picks the folder, `/UPDATE` starts the app again afterwards. A running copy is asked to close first. The setup is not code-signed, so SmartScreen may ask once. The bare-exe zip stays for compatibility.

**Mac.** The zip holds the notarized app; drag it to `/Applications`.

**Updates (Windows and Mac only; never the web build, iOS or Android).** At launch and every 6 hours the app reads `https://seancheren.com/boardmind/downloads/release.json`. A newer version shows a small bar at the bottom of the lobby, "Update to X.Y.Z", with Install and Later (Later hides it until the next launch). The bar is never drawn over a table, and Install does nothing while one is open, so an online game is never dropped (a seated table is also saved in `seat.cfg` and returns through Resume). Install downloads `SHA256SUMS.txt` and `SHA256SUMS.txt.sig`, checks the signature with the public key built into the app, downloads the setup (Windows) or the zip for this Mac's architecture, and checks its SHA-256 against the signed list. Any failure shows a short message and runs nothing. Windows then runs the setup with `/S /UPDATE` and quits; on the Mac the app unzips, checks `codesign --verify --deep --strict` and that the Team ID equals the running app's, and a detached script swaps the `.app` after the app exits (old aside, new in, old deleted; old back if anything fails) and reopens it. Downloads sit in the user cache folder and are deleted for good afterwards. `MIND_UPDATE_FEED` points the check at another feed (tests; plain http only on 127.0.0.1). Without `data/update-key.pub.pem` in the build no update is ever offered.

**The key.** One RSA-3072 key signs every Mind game, kept outside every repo: `~/.mindgames/update-key.pem` or `$MIND_UPDATE_KEY`. If it exists already (GameMind created it), copy its public half here and commit it: `openssl pkey -in ~/.mindgames/update-key.pem -pubout -out data/update-key.pub.pem`. `tools/dtp.sh` stops with the steps when the key is missing or does not match the committed public key, and it needs `makensis` (`brew install makensis`). Signing is `openssl dgst -sha256 -sign key SHA256SUMS.txt`; the app verifies PKCS#1 v1.5 SHA-256.

Files: `core/update_check.gd` (versions, feed, sums, signature and hash checks; no nodes, no network), `ui/updater.gd` (the bar, download, verify, install; a node in `main.tscn`), `tools/windows/installer.nsi` (NSIS script), `tests/update.gd` (loopback server, throwaway keys):

```
godot --headless --path . -s tests/update.gd   # exit code 0 if all pass
```
