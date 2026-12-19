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
exit $fail
