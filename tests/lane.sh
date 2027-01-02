#!/bin/bash
# Static checks of tools/dtp.sh for traps that otherwise show only late in a real release.
set -euo pipefail
cd "$(dirname "$0")/.."
lane=tools/dtp.sh
fail=0
check() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; fail=1; fi; }
check "dtp.sh parses" "bash -n $lane"
# makensis aborts with bad_alloc in the C locale, after both notarizations.
check "makensis runs in a UTF-8 locale" "! grep -nE '(^|[^-_A-Za-z])makensis ' $lane | grep -vE 'command -v makensis|brew install makensis|^[0-9]+:#' | grep -v 'LC_ALL=en_US.UTF-8 makensis' | grep -q ."
# A joined line (updatekey=...\nupdatepub=...) leaves updatepub and version unset.
check "key and version settings are separate lines" "grep -qE '^updatekey=' $lane && grep -qE '^updatepub=data/update-key.pub.pem ' $lane && grep -qE '^version=' $lane && ! grep -E '^(updatekey|updatepub)=' $lane | grep -qF '\\n'"
# The edge cache serves old copies for minutes; the publish check must reach the site itself.
for f in downloads/release.json downloads/SHA256SUMS.txt downloads/SHA256SUMS.txt.sig; do
  check "the publish check compares $f, cache-busted" "grep -E '^for f in .*$f' $lane | grep -q . && grep -q 'fresh \"\$url/\$f\"' $lane"
done
# Linux: both presets exported, checked and packed, the archives signed with the rest and kept across releases.
for arch in x86_64 arm64; do
  check "the Linux $arch preset exists, pck embedded" "grep -A24 '^name=\"Linux $arch\"' export_presets.cfg | grep -q 'binary_format/architecture=\"$arch\"' && grep -A24 '^name=\"Linux $arch\"' export_presets.cfg | grep -q 'binary_format/embed_pck=true'"
done
check "dtp.sh exports both Linux builds" "grep -q 'for arch in x86_64 arm64; do' $lane && grep -q -- '--export-release \"Linux \$arch\"' $lane"
check "dtp.sh checks each Linux ELF arch" "grep -q \"grep -q '^ELF 64-bit LSB .\\*x86-64'\" $lane && grep -q \"grep -q '^ELF 64-bit LSB .\\*ARM aarch64'\" $lane"
check "dtp.sh checks the embedded pck" "grep -q 'tail -c 4' $lane && grep -q GDPC $lane"
check "dtp.sh packs and checks each Linux archive" "grep -q 'tools/linux-package.py BoardMind' $lane && grep -q 'archive layout is wrong' $lane"
check "SHA256SUMS.txt (so the signature) covers the Linux archives" "grep -q 'shasum -a 256 \*.zip \*-setup.exe \*.tar.gz > SHA256SUMS.txt' $lane"
check "publishing keeps earlier Linux archives" "grep -q '\"\$live\"/downloads/\*.tar.gz; do' $lane"
check "the Linux icon is 256 px" "file export/icons/linux-256.png | grep -q '256 x 256'"
pk=$(mktemp -d)
printf '\177ELF fake' > "$pk/bin" && printf 'notices' > "$pk/COPYRIGHT.txt"
check "linux-package.py makes the updater's layout" "python3 -I tools/linux-package.py BoardMind 9.9.0 arm64 $pk/bin export/icons/linux-256.png $pk/COPYRIGHT.txt $pk >/dev/null && [ \"\$(tar -tzf $pk/BoardMind-9.9.0-linux-arm64.tar.gz | sort | tr '\\n' ' ')\" = 'BoardMind/ BoardMind/BoardMind BoardMind/BoardMind.desktop BoardMind/BoardMind.png BoardMind/COPYRIGHT.txt BoardMind/README.txt ' ]"
check "the Linux binary is executable, owned by root, no macOS metadata" "tar -tvzf $pk/BoardMind-9.9.0-linux-arm64.tar.gz | grep -E ' BoardMind/BoardMind\$' | grep -q '^-rwxr-xr-x  *0 root  *root' && ! tar -tzf $pk/BoardMind-9.9.0-linux-arm64.tar.gz | grep -q '\\._'"
check "the .desktop Exec survives a folder with a space; the README makes the applications folder" "tar -xzf $pk/BoardMind-9.9.0-linux-arm64.tar.gz -C $pk && sed 's|@DIR@|/home/a b/BoardMind|g' $pk/BoardMind/BoardMind.desktop | grep -qx 'Exec=\"/home/a b/BoardMind/BoardMind\"' && grep -q 'mkdir -p ~/.local/share/applications && sed' $pk/BoardMind/README.txt"
check "linux-package.py refuses a non-ELF binary" "! python3 -I tools/linux-package.py BoardMind 9.9.0 x86_64 $pk/COPYRIGHT.txt export/icons/linux-256.png $pk/COPYRIGHT.txt $pk 2>/dev/null"
rm -rf "$pk"
check "data/update-key.pub.pem is an RSA public key" "openssl pkey -pubin -in data/update-key.pub.pem -noout 2>/dev/null"
# The iPhone lane: Xcode's iOS SDK is all it needs; SPACE and DeviceSupport are not.
ios=tools/ios.sh
check "ios.sh parses" "bash -n $ios"
check "ios.sh does not need iOS DeviceSupport" "! grep -v '^ *#' $ios | grep -q 'DeviceSupport'"
area=tools/build-area.sh
check "ios.sh and dtp.sh build where build-area.sh says, never SPACE" "grep -qF 'area=\$($area)' $ios && grep -qF 'area=\$($area)' $lane && ! grep -qE 'SpaceDevelopment|/Volumes/SPACE' $ios $lane $area"
check "build-area.sh refuses a folder that is not there" "[ -x $area ] && ! MIND_BUILD_AREA=/no/such/folder $area 2>/dev/null"
check "build-area.sh refuses a path that is not a full one" "[ -x $area ] && ! MIND_BUILD_AREA=tools $area 2>/dev/null"
if [ "$(uname -s)" = Darwin ]; then
  check "build-area.sh takes MIND_BUILD_AREA, a plain folder on an APFS disk" "[ \"\$(MIND_BUILD_AREA=$HOME $area)\" = $HOME ]"
  check "build-area.sh refuses a disk that is not APFS" "! MIND_BUILD_AREA=/dev $area 2>/dev/null"
  check "without MIND_BUILD_AREA, build-area.sh wants the image mounted" "! env -u MIND_BUILD_AREA HOME=/tmp $area 2>/dev/null"
fi
check "ios.sh adds tap to join and its link; both halves name the same three files" "grep -Fq 'cp export/ios/tap-join.swift' $ios && grep -q 'plutil -insert CFBundleURLTypes' $ios && grep -q tap_join_start $ios && grep -q NSLocalNetworkUsageDescription $ios && grep -q _boardmind-tap._tcp $ios && grep -q _boardmind-tap._tcp export/ios/tap-join.swift && [ \"\$(cat core/tap_join.gd export/ios/tap-join.swift | grep -oE '\"tap-(offer|table|sync)\.txt\"' | sort | uniq -c | awk '\$1 == 2' | wc -l | tr -d ' ')\" = 3 ]"
check "ios.sh clears simulator DerivedData out of the export dir" "grep -q \"! -name DerivedData -exec rm -rf\" $ios"
check "ios.sh never launches the app" "! grep -qE 'devicectl device process|simctl launch' $ios"
check "dtp.sh runs the iPhone lane without SPACE" "grep -q 'tools/ios.sh \"\$dest/ios\" ||' $lane && ! grep -q on_space $lane"
check "no device id is committed" "! grep -rEq '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' tools tests/lane.sh"
# App Store validation rejects any alpha channel in the iOS 1024 icon (PNG colour type 2 = RGB).
check "export/icons/ios.png is 1024 px RGB with no alpha" "python3 -I -c 'import struct,sys; h=open(sys.argv[1],\"rb\").read(26); w,ht=struct.unpack(\">II\",h[16:24]); sys.exit(not (h[:8]==b\"\\x89PNG\\r\\n\\x1a\\n\" and w==ht==1024 and h[25]==2))' export/icons/ios.png"
check "the iOS preset uses that icon" "grep -q 'icons/icon_1024x1024=\"res://export/icons/ios.png\"' export_presets.cfg"
exit $fail
