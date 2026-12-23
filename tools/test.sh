#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tests/lane.sh
php tests/chess.php
php tests/tables.php
php tests/ai.php
php tests/handsoff.php
"${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}" --headless --path . -s tests/launch.gd
tmp=$(mktemp -d)
port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
BOARDMIND_DATA="$tmp" BOARDMIND_SKIP=2 BOARDMIND_GRACE=0.2 BOARDMIND_THEME=0 php -S "127.0.0.1:$port" -t server >"$tmp/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
export BOARDMIND_URL="http://127.0.0.1:$port/"
curl -fsS --retry 5 --retry-connrefused --retry-delay 1 "${BOARDMIND_URL}api.php" >/dev/null
php tests/handsoff-api.php "$BOARDMIND_URL"
"${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}" --headless --path . -s tests/test.gd
# Rounded corners: the lint, and on a Mac every screen drawn and measured (no pixelated curve ships).
tools/round-check.sh
