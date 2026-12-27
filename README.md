# BoardMind

Chess, Backgammon, Mancala and the card game HandsOff, against the computer or with friends. No account and no clock.

![BoardMind: a chess game against the computer](docs/screenshots/chess.webp)

## Quick start / Install

Play on the [web](https://seancheren.com/boardmind/). The desktop downloads are at [seancheren.com/installers](https://seancheren.com/installers/); they update themselves.

## Platforms

- Web
- iOS
- macOS, Windows and Linux (x86_64 and arm64)

## Key features

- **Vs AI:** Easy, Medium or Hard.
- **With friends:** create a table and share its six-digit code or link.
- Chess with the full rules, a move list, draw offers and rematches.
- Backgammon, Mancala (Kalah) and HandsOff, a shedding card game for 2 to 8.
- Light and dark themes that fit a phone, a tablet or a desktop window.

Both modes need an internet connection: the server holds every table.

## Tech stack

- **App:** Godot 4.6 and GDScript, one project for every platform.
- **Server:** plain PHP. It keeps the tables, checks every move and plays the computer's side.
- **Tests:** PHP scripts for the rules, and headless Godot clients playing through a local server.

## Building

Needs Godot 4.6 and PHP.

```sh
BOARDMIND_DATA="$(mktemp -d)" php -S 127.0.0.1:8080 -t server   # a local server
BOARDMIND_URL=http://127.0.0.1:8080/ godot --path .            # the app against it
tools/test.sh                                                  # all tests
godot --headless --path . --export-release "Web" out/index.html
```

`export_presets.cfg` has presets for Web, macOS, iOS, Windows and Linux. `tools/test.sh` looks for Godot at `$GODOT`.

## Documentation

- [docs/GUIDE.md](docs/GUIDE.md): the rules of each game, a map of the code, installing and updates.
- [AGENTS.md](AGENTS.md): rules for anyone, human or agent, changing the code.
