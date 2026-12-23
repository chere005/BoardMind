#!/bin/bash
# The rounded-corner check: no pixelated curve reaches a build. It fails when an outline on a rounded shape is
# under 2 pixels of the screen, a curve is drawn with hard steps, or a picture is stretched over its pixels.
#   tools/round-check.sh          the lint, then every scene (tests/round.gd) drawn by the real renderer at
#                                 1280 x 800 on a 100% screen and 393 x 852 on a 150% one, dark and light
#   tools/round-check.sh --full   the same on 100%, 125%, 150% and 200% screens, each at both window sizes
#   tools/round-check.sh --lint   only the lint of the drawing code (no window, any system)
#   tools/round-check.sh -- scales=2 sizes=2560x1600   any other mix (see round_check.gd's matrix())
# The scenes are drawn on a Mac; on another system only the lint runs unless ROUND_CHECK_RENDER=1
# (ROUND_CHECK_RENDER=0 skips them on a Mac too).
# The measuring is AgentSuite's tools/round-check (godot/run.sh: lint.py, round_check.gd, check.mjs, on the shared
# meter), found beside this checkout, in ~/GIT, or where ROUND_CHECK or AGENTSUITE point. It needs Godot, Node and
# Python. The window is never seen: off-screen, unfocusable, no Dock icon; one Godot at a time.
# Failures print the drawing line (ui/file.gd:line), what was measured and an enlarged crop to look at; the
# shots stay in the folder it names. A shape judged wrongly goes in tests/round-ignore.json with its reason.
set -uo pipefail
cd "$(dirname "$0")/.."

what=fast
case "${1:-}" in
  --full) what=full; shift ;;
  --lint) what=lint; shift ;;
  --fast) shift ;;
esac
[ "${1:-}" = "--" ] && shift

tool=""
for d in "${ROUND_CHECK:-}" "${AGENTSUITE:+$AGENTSUITE/tools/round-check/godot}" ../AgentSuite/tools/round-check/godot "$HOME/GIT/AgentSuite/tools/round-check/godot"; do
  if [ -n "$d" ] && [ -f "$d/run.sh" ]; then tool=$d; break; fi
done
[ -n "$tool" ] || { echo "round-check: AgentSuite's tools/round-check/godot was not found: set AGENTSUITE" >&2; exit 1; }

case "$(uname -s)" in
  MINGW*|MSYS*) py=(py -X utf8 -B) ;;
  *) py=(python3 -B) ;;
esac
render=${ROUND_CHECK_RENDER:-}
[ -z "$render" ] && [ "$(uname -s)" = Darwin ] && render=1
if [ $what = lint ] || [ "$render" != 1 ]; then
  "${py[@]}" "$tool/lint.py" . || exit 1
  [ $what = lint ] || echo "round-check: the scenes are not drawn here (a Mac draws them; ROUND_CHECK_RENDER=1 to draw them on this system)"
  exit 0
fi

out=()
[ -n "${ROUND_CHECK_OUT:-}" ] && out=(--out "$ROUND_CHECK_OUT")
if [ $# -gt 0 ]; then
  bash "$tool/run.sh" ${out[@]+"${out[@]}"} . tests/round.gd -- "$@"
elif [ $what = full ]; then
  bash "$tool/run.sh" ${out[@]+"${out[@]}"} . tests/round.gd
else
  bash "$tool/run.sh" ${out[@]+"${out[@]}"} . tests/round.gd -- runs=1280x800@1,393x852@1.5
fi
