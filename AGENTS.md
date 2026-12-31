<!-- AgentSuite:reference:begin -->
Read and follow the shared baseline at `~/GIT/AgentSuite/AGENTS.md` before working here.
If the checkout is elsewhere, locate `AgentSuite/AGENTS.md` beside this repository's main checkout.
The shared `dtp` and `tdtp` definitions, authorization, and installed result apply in every project and worktree; local lane details do not redefine them.
@~/GIT/AgentSuite/AGENTS.md
<!-- AgentSuite:reference:end -->

- BoardMind uses Godot 4.6 on all targets. Keep game rules in server/{chess,backgammon,mancala,handsoff}.php (HandsOff's decks in server/decks.php) and table membership in server/api.php.
- Update docs/GUIDE.md with controls, files and rules; README.md stays short (what it is, features, stack, how to build).
- Run tools/test.sh against disposable loopback rooms only.
- The GitHub repo is PUBLIC: only `main` and `x.y.z` tags go there (old history and other branches: the private `BoardMind-history`). Install the guard once per checkout: `ln -s ../../tools/githooks/pre-push .git/hooks/pre-push` (it runs MindSuite's `tools/publish/public-scan.sh`). Never commit an Apple team id, device id, account name or `/Users/<name>/` path: `tools/dtp.sh` and `tools/ios.sh` read the signing identity and team from the keychain (`CODESIGN_IDENTITY`, `APPLE_TEAM_ID` override).
- Release from clean main with tools/dtp.sh and an untagged config/version.
- iPhone lane (`tools/ios.sh`, run by dtp.sh): build area from `tools/build-area.sh` (`MIND_BUILD_AREA` on an APFS disk, else the ClaudeDev image mounted at `~/Library/Developer/ClaudeDev`), needs only Xcode's iOS SDK (no DeviceSupport), installs on `BOARDMIND_PHONE` from the environment (never commit a device id), never launches; no simulator (Godot 4.6's simulator lib is x86_64-only).
- Same launch rules as GameMind: the app always opens on the lobby and draws a table only from a whole view; nothing stays open that the table no longer backs; `user://start.cfg` (`project_settings_override`) carries the theme `background` colour and window rect, kept as #0f1115 dark / #f6f5f2 light in palette.json, project.godot, the web `head_include` and tools/ios.sh. Tests set `App.start_path = ""`, `Session.path` to the cache folder and never touch real saves.
- Palette: the shared roles in palette/palette.json are GameMind's (copy, no shared data); only the board, piece and `key` roles are BoardMind's own.
- Desktop self-update: `core/update_check.gd` (logic) + `ui/updater.gd` (node in `main.tscn`, signal `quit_requested` to App; App sets `table_open` so the bar never shows over a table and Install waits) + `tools/windows/installer.nsi`; the same files serve every Mind app, never on web/iOS/Android. The feed is `/boardmind/downloads/release.json`. Updates are signed: `tools/dtp.sh` signs `SHA256SUMS.txt` with `~/.mindgames/update-key.pem` (never in a repo, never create or commit it in a task); the public half is `data/update-key.pub.pem` (in `data/`, which the export presets include; `tools/` is excluded). Keep the asset names `BoardMind-<version>-windows-x64-setup.exe` and the macOS zips: the updater picks them by name. Run `tests/update.gd` beside `tests/test.gd`; it never touches the network.
- Linux: presets `Linux x86_64`/`Linux arm64` (pck embedded), packed by `tools/linux-package.py` into `BoardMind-<version>-linux-<arch>.tar.gz` (a `BoardMind/` folder the updater's `linux_plan` relies on); templates from the verified 4.6 .tpz in ~/ThirdParty/godot.
- 1.0.0 was the one-time major (Sean, 2026-12-18: "next boardmind bump a major version"); minor bumps from here.
- Backlog: dev-notes handoffs/boardmind-backlog.md. HandsOff moved in from QuipMind (left QuipMind and JestMind in their 1.4.0).
