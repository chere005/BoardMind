#!/bin/bash
# Build, verify and publish BoardMind: web, Mac (arm64, Intel), Windows (zip + setup.exe), Linux (x86_64, arm64 tar.gz),
# a signed SHA256SUMS.txt, iPhone.
# Needs makensis (brew install makensis) for the Windows setup and the update signing key
# (default ~/.mindgames/update-key.pem or $MIND_UPDATE_KEY; README: Install and updates).
set -euo pipefail
cd "$(dirname "$0")/.."

godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
identity=${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}
[ -n "$identity" ] || { echo "no Developer ID Application identity in the keychain (or set CODESIGN_IDENTITY)" >&2; exit 1; }
profile=${NOTARY_PROFILE:-DisplayMind}  # notarytool keychain profile, shared by the apps
# The App Store Connect key when ASC_KEY_ID and ASC_ISSUER_ID are set: a locked screen hides the keychain profile.
notary=(--keychain-profile "$profile")
if [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ]; then
  notary=(--key "$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
fi
host=ssh.nyc1.nearlyfreespeech.net
url=https://seancheren.com/boardmind
app=build/mac/BoardMind.app
# The deploy lock, if this Mac has one: DEPLOY_LOCK_ON (a file that exists while it is on) and DEPLOY_LOCK_PUSH (its
# upload command) in the environment or the untracked machine settings, as in MindSuite.
machine=${MIND_MACHINE_ENV:-.local/machine.env}
setting() { [ ! -f "$machine" ] || sed -n "s/^$1=//p" "$machine" | tail -1 | sed -e 's/^"\(.*\)"$/\1/' -e "s|^\\\$HOME/|$HOME/|"; }
lock_on=${DEPLOY_LOCK_ON:-$(setting DEPLOY_LOCK_ON)}
lock_push=${DEPLOY_LOCK_PUSH:-$(setting DEPLOY_LOCK_PUSH)}
[ -z "$lock_on" ] || [ ! -e "$lock_on" ] || [ -x "$lock_push" ] || { echo "the deploy lock is on, but DEPLOY_LOCK_PUSH is not a command" >&2; exit 1; }
updatekey=${MIND_UPDATE_KEY:-$HOME/.mindgames/update-key.pem}  # private, outside every repo; signs SHA256SUMS.txt
updatepub=data/update-key.pub.pem  # its public half, committed, built into the app
version=$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)

[ "$(git branch --show-current)" = main ] || { echo "release from main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "commit or remove local changes first" >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/$version" >/dev/null; then
  echo "$version is already tagged: bump config/version" >&2; exit 1
fi

command -v makensis >/dev/null || { echo "makensis is missing: brew install makensis" >&2; exit 1; }
if [ ! -f "$updatekey" ]; then
  cat >&2 <<EOF
No update signing key at $updatekey. Create it once (keep it off every repo and cloud folder, back it up):
  mkdir -p "$(dirname "$updatekey")" && chmod 700 "$(dirname "$updatekey")"
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out "$updatekey" && chmod 600 "$updatekey"
  openssl pkey -in "$updatekey" -pubout -out $updatepub
Commit $updatepub on main (and ship it in every app that updates itself), then run this again.
EOF
  exit 1
fi
[ -f "$updatepub" ] && [ "$(openssl pkey -in "$updatekey" -pubout 2>/dev/null)" = "$(cat "$updatepub")" ] || {
  echo "$updatepub is missing or is not the public half of $updatekey: openssl pkey -in \"$updatekey\" -pubout -out $updatepub, commit it, run again" >&2; exit 1
}
echo "== test"
for f in server/*.php; do php -l "$f"; done
"$godot" --headless --path . --import >/dev/null
export GODOT="$godot"
tools/test.sh
"$godot" --headless --path . -s tests/update.gd

echo "== export $version"
# .gdignore stops Godot importing its own output.
# Build area: MIND_BUILD_AREA, else the ClaudeDev image (~/Library/Developer/ClaudeDev).
area=$(tools/build-area.sh)
dest="$area/BoardMind/$version"
mkdir -p "$dest"
if [ ! -e build ] && [ ! -L build ]; then ln -s "$dest" build; fi
[ "$(readlink build)" = "$dest" ] || { echo "Unexpected build path"; exit 1; }
trap 'unlink build' EXIT
mkdir -p build/web/downloads build/mac build/windows build/linux-x86_64 build/linux-arm64
touch build/.gdignore
"$godot" --headless --path . --export-release Web build/web/index.html > build/export-web.log 2>&1
"$godot" --headless --path . --export-release macOS "$app" > build/export-mac.log 2>&1
"$godot" --headless --path . --export-release Windows build/windows/BoardMind.exe > build/export-windows.log 2>&1
python3 -I tools/windows/exe-icon.py build/windows/BoardMind.exe icon.ico  # Godot leaves out the 20, 24 and 40 px pictures
for arch in x86_64 arm64; do
  "$godot" --headless --path . --export-release "Linux $arch" "build/linux-$arch/BoardMind" > "build/export-linux-$arch.log" 2>&1
done
test -s build/web/index.wasm && test -s build/web/index.pck && test -x "$app/Contents/MacOS/BoardMind" && test -s build/windows/BoardMind.exe
# Linux: the right ELF arch, and the game embedded (the pck ends the file with GDPC and lists the project's files).
file -b build/linux-x86_64/BoardMind | grep -q '^ELF 64-bit LSB .*x86-64'
file -b build/linux-arm64/BoardMind | grep -q '^ELF 64-bit LSB .*ARM aarch64'
for arch in x86_64 arm64; do
  [ "$(tail -c 4 "build/linux-$arch/BoardMind")" = GDPC ] && LC_ALL=C grep -aq 'palette/palette.json' "build/linux-$arch/BoardMind" \
    && LC_ALL=C grep -aq 'data/update-key.pub.pem' "build/linux-$arch/BoardMind" || { echo "linux-$arch has no game pck" >&2; exit 1; }
done
# Licence requires notices in every build.
"$godot" --headless --path . -s tools/notices.gd -- "$PWD/build/web/COPYRIGHT.txt"
grep -Fq "SIL OPEN FONT LICENSE" build/web/COPYRIGHT.txt
cp build/web/COPYRIGHT.txt "$app/Contents/Resources/"
cp server/*.php build/web/
# Universal template; check both archs.
for arch in arm64 x86_64; do lipo "$app/Contents/MacOS/BoardMind" -verify_arch "$arch"; done  # some lipo versions refuse two at once
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --deep --strict "$app"

echo "== downloads"
dl=build/web/downloads
# One signed app per arch, cut from the universal build.
for arch in arm64 x86_64; do
  thin=build/mac-$arch/BoardMind.app
  mkdir -p "build/mac-$arch" && ditto "$app" "$thin"
  lipo "$app/Contents/MacOS/BoardMind" -thin "$arch" -output "$thin/Contents/MacOS/BoardMind"
  codesign --force --options runtime --timestamp --sign "$identity" "$thin"
  codesign --verify --deep --strict "$thin"
  ditto -c -k --keepParent "$thin" "build/notarize-$arch.zip"
  xcrun notarytool submit "build/notarize-$arch.zip" "${notary[@]}" --wait > "build/notarize-$arch.log" 2>&1 \
    && grep -q "status: Accepted" "build/notarize-$arch.log" || { cat "build/notarize-$arch.log" >&2; echo "$arch was not notarized" >&2; exit 1; }
  xcrun stapler staple "$thin" > /dev/null
  xcrun stapler validate "$thin" > /dev/null
  codesign --verify --deep --strict "$thin"
  spctl --assess --type execute "$thin"
  ditto -c -k --keepParent "$thin" "$dl/BoardMind-$version-macOS-$arch.zip"
done
cp build/web/COPYRIGHT.txt build/windows/
(cd build/windows && zip -q "$dest/web/downloads/BoardMind-$version-windows-x64.zip" BoardMind.exe COPYRIGHT.txt)
# Windows: per-user setup (the in-app updater runs it with /S /UPDATE); the bare-exe zip stays for compatibility.
# makensis aborts with bad_alloc in the C locale (the tool shell's), so give it a UTF-8 one.
LC_ALL=en_US.UTF-8 makensis -V2 -DAPP_NAME=BoardMind -DAPP_VERSION="$version" -DSRC_DIR="$PWD/build/windows" \
  -DOUT_FILE="$PWD/$dl/BoardMind-$version-windows-x64-setup.exe" tools/windows/installer.nsi
test -s "$dl/BoardMind-$version-windows-x64-setup.exe"
# Linux: a BoardMind/ folder with the binary, .desktop, PNG icon, README and notices (the updater unpacks this layout).
for arch in x86_64 arm64; do
  python3 -I tools/linux-package.py BoardMind "$version" "$arch" "build/linux-$arch/BoardMind" export/icons/linux-256.png \
    build/web/COPYRIGHT.txt "$dl" > /dev/null
  [ "$(tar -tzf "$dl/BoardMind-$version-linux-$arch.tar.gz" | sort | tr '\n' ' ')" = "BoardMind/ BoardMind/BoardMind BoardMind/BoardMind.desktop BoardMind/BoardMind.png BoardMind/COPYRIGHT.txt BoardMind/README.txt " ] \
    || { echo "linux-$arch archive layout is wrong" >&2; exit 1; }
done
# The apps verify this signature with the key built into them before they trust any download.
(cd "$dl" && shasum -a 256 *.zip *-setup.exe *.tar.gz > SHA256SUMS.txt \
  && openssl dgst -sha256 -sign "$updatekey" -out SHA256SUMS.txt.sig SHA256SUMS.txt)
openssl dgst -sha256 -verify "$updatepub" -signature "$dl/SHA256SUMS.txt.sig" "$dl/SHA256SUMS.txt" > /dev/null
# release.json mimics a GitHub release (what the installers page reads).
python3 -I - "$dl" "$version" "$url/downloads" <<'PY'
import json, pathlib, sys, time
dl, version, base = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
assets = [{"name": f.name, "size": f.stat().st_size, "browser_download_url": f"{base}/{f.name}"}
          for f in sorted(dl.glob("*")) if f.name != "release.json"]
release = {"tag_name": version, "published_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "assets": assets}
(dl / "release.json").write_text(json.dumps(release, indent=1) + "\n")
PY

echo "== publish $url/"
# Where a deploy lock is on, only its gate can reach the website: it checks the signed downloads and uploads them, the
# site, then the feed. Earlier downloads stay.
if [ -n "$lock_on" ] && [ -e "$lock_on" ]; then
  "$lock_push" boardmind site=build/web
else
# Upload beside live, verify and swap. Retain the previous version and its links.
stage=$(ssh -o BatchMode=yes "$host" 'mktemp -d /home/protected/boardmind-stage.XXXXXXXX')
case "$stage" in
  /home/protected/boardmind-stage.????????) ;;
  *) echo "unexpected stage path: $stage" >&2; exit 1 ;;
esac
trap 'ssh -o BatchMode=yes "$host" rm -rf "$stage"; unlink build' EXIT
rsync -rptz -e 'ssh -o BatchMode=yes' build/web/ "$host:$stage/"
ssh -o BatchMode=yes "$host" sh -s -- "$stage" <<'REMOTE'
set -eu
stage=$1
live=/home/public/boardmind
previous=/home/protected/boardmind-previous-${stage##*.}
test -s "$stage/index.html" && test -s "$stage/index.wasm" && test -s "$stage/index.pck" && test -s "$stage/downloads/release.json"
php -l "$stage/api.php"
php -l "$stage/chess.php"
php -l "$stage/computer.php"
php -l "$stage/backgammon.php"
php -l "$stage/mancala.php"
mkdir -p /home/protected/boardmind-data
chgrp web /home/protected/boardmind-data
chmod 770 /home/protected/boardmind-data
chmod 755 "$stage"
test ! -e "$previous"
if [ -e "$live" ]; then
  test -d "$live" && test ! -L "$live"
  for archive in "$live"/downloads/*.zip "$live"/downloads/*-setup.exe "$live"/downloads/*.tar.gz; do
    test -f "$archive" || continue
    test ! -e "$stage/downloads/${archive##*/}"
    cp -p "$archive" "$stage/downloads/"
  done
  mv "$live" "$previous"
fi
mv "$stage" "$live" || { if [ -d "$previous" ]; then mv "$previous" "$live"; fi; exit 1; }
REMOTE
fi
trap 'unlink build' EXIT
# Live only when the site serves the built bytes. The edge cache ignores no-cache and serves old copies for
# minutes, so every check asks for ?x=<random> (the updater does the same for the feed, the sums and the signature).
fresh() { echo "$1?x=$(openssl rand -hex 8)"; }
for f in index.html index.js index.wasm index.pck downloads/release.json downloads/SHA256SUMS.txt downloads/SHA256SUMS.txt.sig; do
  served=$(curl -fsS --retry 5 --retry-delay 2 "$(fresh "$url/$f")" | shasum -a 256)
  [ "$served" = "$(shasum -a 256 < "build/web/$f")" ] || { echo "$url/$f is not this build" >&2; exit 1; }
done
for f in "$dl"/*; do
  size=$(curl -fsSI --retry 5 --retry-delay 2 "$(fresh "$url/downloads/$(basename "$f")")" | tr -d '\r' | sed -n 's/^[Cc]ontent-[Ll]ength: //p' | tail -1)
  [ "$size" = "$(stat -f %z "$f")" ] || { echo "$url/downloads/$(basename "$f") is not this build" >&2; exit 1; }
done

curl -fsS "$url/api.php" | grep -q 'Invalid request'
echo "== install /Applications/BoardMind.app"
if [ -d /Applications/BoardMind.app ]; then
  [ "$(plutil -extract CFBundleIdentifier raw /Applications/BoardMind.app/Contents/Info.plist)" = com.seancheren.boardmind ]
  mv /Applications/BoardMind.app "$dest/previous.app"
fi
ditto "$app" /Applications/BoardMind.app
codesign --verify --deep --strict /Applications/BoardMind.app

# Refresh the installer's manifest cache after checking the published files.
[ -n "$lock_on" ] && [ -e "$lock_on" ] || ssh -o BatchMode=yes "$host" 'touch /home/protected/installers-refresh'  # the gate does it itself

echo "== tag and push $version"
git tag "$version"
git push --atomic origin main "$version"
echo "Released $version: $url/"

echo "== iPhone"
# Needs only Xcode's iOS SDK (no DeviceSupport); installs on BOARDMIND_PHONE from the environment.
# The release is already out: a failed iPhone build is reported, not fatal.
if xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  tools/ios.sh "$dest/ios" || echo "iPhone build failed: see export.log and build.log in $dest/ios" >&2
else
  echo "skipped: Xcode iOS SDK missing"
fi
