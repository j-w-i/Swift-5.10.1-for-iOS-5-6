#!/bin/bash
# Compile the compositional-layout sources for this host against UIKitStandIn and run
# LayoutBehaviorTests.m. This covers the layout's own arithmetic and bookkeeping; UIKit
# and PSTCollectionView are stand-ins, so it proves nothing about a device. Then runs
# run-pst-integration-tests.sh, which uses the vendored PSTCollectionView itself.
#
# Usage: run-behavior-tests.sh OBJC_CC SOURCES OUT
#   OBJC_CC  absolute path of an Objective-C compiler driver that supports ARC and blocks
#            and links GNUstep Foundation (gnustep-2.0 runtime) by itself
#   SOURCES  the sources/ directory of a build-compositional-layout.sh output
#   OUT      directory to create; must not exist
set -euo pipefail
[ "$#" = 3 ] || { echo 'Usage: run-behavior-tests.sh OBJC_CC SOURCES OUT' >&2; exit 64; }
CC=$1; SOURCES=$2; OUT=$3
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
[ -x "$CC" ] && [ -d "$SOURCES/include" ] || { echo 'Missing compiler or staged sources' >&2; exit 64; }
mkdir "$OUT"
"$CC" -fobjc-arc -I"$HERE/UIKitStandIn" -I"$SOURCES/include" -I"$SOURCES" \
  "$SOURCES"/*.m "$HERE/UIKitStandIn/UIKitStandIn.m" "$HERE/LayoutBehaviorTests.m" \
  -o "$OUT/layout-behavior-tests" > "$OUT/compile.log" 2>&1 || { tail -40 "$OUT/compile.log" >&2; exit 1; }
"$OUT/layout-behavior-tests"
bash "$HERE/run-pst-integration-tests.sh" "$CC" "$SOURCES" "$OUT/pst"
