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
check "data/update-key.pub.pem is an RSA public key" "openssl pkey -pubin -in data/update-key.pub.pem -noout 2>/dev/null"
# The iPhone lane: Xcode's iOS SDK is all it needs; SPACE and DeviceSupport are not.
ios=tools/ios.sh
check "ios.sh parses" "bash -n $ios"
check "ios.sh does not need iOS DeviceSupport" "! grep -v '^ *#' $ios | grep -q 'DeviceSupport'"
check "ios.sh and dtp.sh build in the ClaudeDev image, never SPACE" "grep -q 'Library/Developer/ClaudeDev' $ios && grep -q 'Library/Developer/ClaudeDev' $lane && ! grep -qE 'SpaceDevelopment|/Volumes/SPACE' $ios $lane"
check "ios.sh clears simulator DerivedData out of the export dir" "grep -q \"! -name DerivedData -exec rm -rf\" $ios"
check "ios.sh never launches the app" "! grep -qE 'devicectl device process|simctl launch' $ios"
check "dtp.sh runs the iPhone lane without SPACE" "grep -q 'tools/ios.sh \"\$dest/ios\" ||' $lane && ! grep -q on_space $lane"
check "no device id is committed" "! grep -rEq '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' tools tests/lane.sh"
# App Store validation rejects any alpha channel in the iOS 1024 icon (PNG colour type 2 = RGB).
check "export/icons/ios.png is 1024 px RGB with no alpha" "python3 -I -c 'import struct,sys; h=open(sys.argv[1],\"rb\").read(26); w,ht=struct.unpack(\">II\",h[16:24]); sys.exit(not (h[:8]==b\"\\x89PNG\\r\\n\\x1a\\n\" and w==ht==1024 and h[25]==2))' export/icons/ios.png"
check "the iOS preset uses that icon" "grep -q 'icons/icon_1024x1024=\"res://export/icons/ios.png\"' export_presets.cfg"
exit $fail
