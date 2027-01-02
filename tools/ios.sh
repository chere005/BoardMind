#!/bin/bash
# iPhone lane: export iOS preset, theme-follow launch screen, tap to join (export/ios/tap-join.swift), build, install.
# Usage: tools/ios.sh [build dir] [--patch-only]   (stops after export + patch; no mount needed with a dir)
# Default dir is in the build area (tools/build-area.sh: MIND_BUILD_AREA, else ~/Library/Developer/ClaudeDev). Needs no iOS DeviceSupport.
# BOARDMIND_PHONE (environment only, never committed) names the phone to install on; never launches.
# Read both launch backgrounds from the same palette as the game.
# Needs Godot 4.6 iOS template, Xcode, a signed-in Apple Development team.
set -euo pipefail
cd "$(dirname "$0")/.."

godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
bundle=com.seancheren.boardmind

patch_only=0 args=()
for a in "$@"; do if [ "$a" = --patch-only ]; then patch_only=1; else args+=("$a"); fi; done
dir=${args[0]:-}
if [ -z "$dir" ]; then
  area=$(tools/build-area.sh)
  dir=$area/BoardMind/ios
fi

echo "== export"
rm -rf "$dir/BoardMind" "$dir/BoardMind.xcodeproj" && mkdir -p "$dir"
# The team id is not in the repo: the iOS preset gets it for this export only, then is put back.
team=${APPLE_TEAM_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"Developer ID Application: .* (\([A-Z0-9]\{10\}\))".*/\1/p' | head -1)}
[ -n "$team" ] || { echo "no Apple team id: set APPLE_TEAM_ID or install the Developer ID certificate" >&2; exit 1; }
presets=$(mktemp)
cp export_presets.cfg "$presets"
trap 'cp "$presets" export_presets.cfg; rm -f "$presets"' EXIT
sed -i '' "s/^application\/app_store_team_id=\"\"$/application\/app_store_team_id=\"$team\"/" export_presets.cfg
grep -q "^application/app_store_team_id=\"$team\"$" export_presets.cfg
"$godot" --headless --path . --export-release iOS "$dir/BoardMind.ipa" > "$dir/export.log" 2>&1
cp "$presets" export_presets.cfg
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
echo "== tap to join"
# Godot's template compiles an empty dummy.swift and a dummy.cpp: the Swift file takes the first one's place, the second starts it.
plist=$dir/BoardMind/BoardMind-Info.plist
[ "$(grep -vcE '^/\*.*\*/$|^$' "$dir/BoardMind/dummy.swift")" = 1 ] || { echo "dummy.swift is not the empty one this lane replaces" >&2; exit 1; }
cp export/ios/tap-join.swift "$dir/BoardMind/dummy.swift"
cat >> "$dir/BoardMind/dummy.cpp" <<'CPP'

// tools/ios.sh: tap to join, in dummy.swift
extern "C" void tap_join_start(void);
__attribute__((constructor)) static void tap_join_load() { tap_join_start(); }
CPP
if plutil -extract CFBundleURLTypes xml1 -o /dev/null "$plist" 2>/dev/null; then echo "$plist already has URL types" >&2; exit 1; fi
plutil -insert CFBundleURLTypes -json "[{\"CFBundleURLName\":\"$bundle\",\"CFBundleURLSchemes\":[\"boardmind\"]}]" "$plist"
plutil -insert NSLocalNetworkUsageDescription -string "BoardMind looks for the iPhone held next to this one, so both sit down at the same table." "$plist"
plutil -insert NSBonjourServices -json '["_boardmind-tap._tcp"]' "$plist"
if [ "$patch_only" = 1 ]; then echo "patched $dir"; exit 0; fi

echo "== build"
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || { echo "Xcode iOS SDK missing: install Xcode and its iOS platform" >&2; exit 1; }
# Godot's project.pbxproj adds -L/-F for every folder under the export dir, so a simulator DerivedData
# here breaks the device link (undefined Swift concurrency symbols). Keep only the device one.
find "$dir" -mindepth 1 -maxdepth 1 -name 'DerivedData*' ! -name DerivedData -exec rm -rf {} +
xcodebuild -project "$dir/BoardMind.xcodeproj" -scheme BoardMind -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$dir/DerivedData" \
  CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$team" -allowProvisioningUpdates build > "$dir/build.log" 2>&1
app=$dir/DerivedData/Build/Products/Release-iphoneos/BoardMind.app
test -d "$app"

echo "== install"
if [ -n "${BOARDMIND_PHONE:-}" ]; then
  # Installs work on a locked phone; retry once for a phone that is slow to answer.
  xcrun devicectl device install app --device "$BOARDMIND_PHONE" --timeout 100 "$app" >/dev/null \
    || xcrun devicectl device install app --device "$BOARDMIND_PHONE" --timeout 100 "$app" >/dev/null
  xcrun devicectl device info apps --device "$BOARDMIND_PHONE" --timeout 30 --bundle-id "$bundle" | grep -F "$bundle"
fi
