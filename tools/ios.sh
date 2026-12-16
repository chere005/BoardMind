#!/bin/bash
# iPhone lane: export iOS preset, theme-follow launch screen, build, install.
# Usage: tools/ios.sh [build dir] [--patch-only]   (stops after export + patch; no mount needed with a dir)
# Default dir is on the mounted SPACE build area.
# Read both launch backgrounds from the same palette as the game.
# Needs Godot 4.6 iOS template, Xcode, a signed-in Apple Development team.
set -euo pipefail
cd "$(dirname "$0")/.."

godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
space=$HOME/Library/Developer/SpaceDevelopment
bundle=com.seancheren.boardmind

patch_only=0 args=()
for a in "$@"; do if [ "$a" = --patch-only ]; then patch_only=1; else args+=("$a"); fi; done
dir=${args[0]:-$space/BoardMind/ios}

if [ -z "${args[0]:-}" ]; then
  mount | grep -q " on $space (" || { echo "SPACE build area is not mounted" >&2; exit 1; }
fi

echo "== export"
rm -rf "$dir/BoardMind" "$dir/BoardMind.xcodeproj" && mkdir -p "$dir"
"$godot" --headless --path . --export-release iOS "$dir/BoardMind.ipa" > "$dir/export.log" 2>&1
test -d "$dir/BoardMind.xcodeproj"

echo "== launch screen follows the theme"
python3 -I - "$dir/BoardMind" <<'PY'
import json, re, sys, pathlib
root = pathlib.Path(sys.argv[1])
def color(h):
    return {"color-space": "srgb", "components": {"alpha": "1.000", "red": "0x" + h[0:2], "green": "0x" + h[2:4], "blue": "0x" + h[4:6]}}
def entry(h, mode=None):
    e = {"color": color(h), "idiom": "universal"}
    if mode:
        e["appearances"] = [{"appearance": "luminosity", "value": mode}]
    return e
background = json.loads(pathlib.Path("palette/palette.json").read_text())["roles"]["background"]
dark, light = background["dark"][1:], background["light"][1:]
colorset = root / "Images.xcassets/LaunchBackground.colorset"
colorset.mkdir(parents=True, exist_ok=True)
(colorset / "Contents.json").write_text(json.dumps({
    "colors": [entry(dark), entry(dark, "dark"), entry(light, "light")],
    "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
board = root / "Launch Screen.storyboard"
xml = board.read_text()
xml, n = re.subn(r'(<view key="view"[^\n]*>.*?)<color key="backgroundColor"[^\n]*/>',
                 r'\1<color key="backgroundColor" name="LaunchBackground"/>', xml, count=1, flags=re.S)
f = lambda h: 'red="%.6f" green="%.6f" blue="%.6f"' % tuple(int(h[i:i+2], 16) / 255 for i in (0, 2, 4))
named = '<namedColor name="LaunchBackground"><color %s alpha="1" colorSpace="custom" customColorSpace="sRGB"/></namedColor>' % f(dark)
xml, m = re.subn(r'(<resources>\n)', r'\1        ' + named + '\n', xml, count=1)
if n != 1 or m != 1:
    sys.exit("launch screen storyboard has an unexpected layout")
board.write_text(xml)
PY
if [ "$patch_only" = 1 ]; then echo "patched $dir"; exit 0; fi

echo "== build"
test -d "$HOME/Library/Developer/Xcode/iOS DeviceSupport/" || { echo "iOS DeviceSupport (SPACE) is not mounted" >&2; exit 1; }
xcodebuild -project "$dir/BoardMind.xcodeproj" -scheme BoardMind -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$dir/DerivedData" \
  CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=TEAMID0000 -allowProvisioningUpdates build > "$dir/build.log" 2>&1
app=$dir/DerivedData/Build/Products/Release-iphoneos/BoardMind.app
test -d "$app"

echo "== install"
if [ -n "${BOARDMIND_PHONE:-}" ]; then
  xcrun devicectl device install app --device "$BOARDMIND_PHONE" --timeout 100 "$app" >/dev/null
  xcrun devicectl device info apps --device "$BOARDMIND_PHONE" --timeout 30 --bundle-id "$bundle" | grep -F "$bundle"
fi
