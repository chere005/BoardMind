#!/bin/bash
# Prints the folder release builds go in, or stops: MIND_BUILD_AREA when it is set (any folder on an APFS disk),
# else the ClaudeDev build image, which must be mounted at ~/Library/Developer/ClaudeDev.
set -euo pipefail
if [ -n "${MIND_BUILD_AREA:-}" ]; then
  area=$MIND_BUILD_AREA
  [[ "$area" = /* && -d "$area" ]] || { echo "MIND_BUILD_AREA is not a folder's full path: $area" >&2; exit 1; }
  disk=$(df -P "$area" | awk 'END { print $1 }')
  mount | grep "^$disk on .*(apfs" > /dev/null || { echo "MIND_BUILD_AREA is not on an APFS disk: $area" >&2; exit 1; }
else
  area=$HOME/Library/Developer/ClaudeDev
  mount | grep " on $area (apfs" > /dev/null || { echo "APFS build image is not mounted at $area" >&2; exit 1; }
fi
printf '%s\n' "$area"
