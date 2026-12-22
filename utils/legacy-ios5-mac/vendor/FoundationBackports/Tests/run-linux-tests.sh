#!/bin/bash
# Run the Foundation backport tests that need no Apple Foundation.
#
# Usage: run-linux-tests.sh OBJC_COMPILER OUT [SWIFTC]
#   OBJC_COMPILER  compiles and links Objective-C with ARC and blocks against some Foundation, e.g. a wrapper that
#                  runs clang with GNUstep's flags. It is given sources, -I/-O/-D/-f flags and -o.
#   OUT            absolute path of a directory to create
#   SWIFTC         Linux Swift with corelibs Foundation; without it the comparison with corelibs is skipped
# COUNT and SEED in the environment change the size and seed of that comparison.
#
# Passing here says nothing about an iOS device: the platform Foundation and the CPU differ.
set -euo pipefail
[ "$#" = 2 ] || [ "$#" = 3 ] || { sed -n '4,12s/^# \{0,1\}//p' "$0" >&2; exit 64; }
OBJCC=$1; OUT=$2; SWIFTC=${3:-}
[[ "$OUT" = /* ]] && [ ! -e "$OUT" ] || { echo "OUT must be an absolute path that does not exist: $OUT" >&2; exit 64; }
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
CORE="$HERE/../Core"
HASHTABLE="$HERE/../../../native-foundation-runtime/HashTable"
mkdir -p "$OUT"

"$OBJCC" -fobjc-arc -O1 -DFBP_FORCE_TEST_RUNTIME=1 "$CORE/FBPURLComponents.m" "$CORE/FBPISO8601DateFormatter.m" \
  "$HERE/CoreBehavior.m" -o "$OUT/core-behavior"
"$OUT/core-behavior"

"$OBJCC" -fno-objc-arc -O1 "$HASHTABLE/FBPHashTable.m" "$HASHTABLE/tests/model.m" -o "$OUT/hash-table"
"$OUT/hash-table"

if [ -z "$SWIFTC" ]; then
  echo 'SKIPPED: comparison with corelibs Foundation (no SWIFTC given)'
  exit 0
fi
"$OBJCC" -fobjc-arc -O1 -DFBP_FORCE_TEST_RUNTIME=1 "$CORE/FBPURLComponents.m" "$CORE/FBPISO8601DateFormatter.m" \
  "$HERE/linux/driver.m" -o "$OUT/driver"
"$SWIFTC" -O "$HERE/linux/oracle.swift" -o "$OUT/oracle"
python3 "$HERE/linux/compare.py" "$OUT/oracle" "$OUT/driver" "${COUNT:-20000}" "${SEED:-1}"
