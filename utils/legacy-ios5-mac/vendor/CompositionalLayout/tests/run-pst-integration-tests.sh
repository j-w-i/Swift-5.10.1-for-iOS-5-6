#!/bin/bash
# Compile the compositional-layout sources together with the vendored PSTCollectionView, on the
# UIKit stand-in of PSTCollectionView's own host tests, and run PSTIntegrationTests.m. The two
# runtimes are the shipped sources; UIKit is not, so this proves nothing about a device.
#
# Usage: run-pst-integration-tests.sh OBJC_CC SOURCES OUT   (arguments as in run-behavior-tests.sh)
set -euo pipefail
[ "$#" = 3 ] || { echo 'Usage: run-pst-integration-tests.sh OBJC_CC SOURCES OUT' >&2; exit 64; }
CC=$1; SOURCES=$2; OUT=$3
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
PST="$HERE/../../PSTCollectionView"
HOST="$PST/tests/host"
[ -x "$CC" ] && [ -d "$SOURCES/include" ] && [ -f "$HOST/HostUIKit.m" ] || { echo 'Missing compiler, staged sources or PST host stand-in' >&2; exit 64; }
mkdir "$OUT"
FLAGS=(-fobjc-arc -fblocks -O1 -DPST_TOOLCHAIN_RUNTIME=1 -I"$HOST/include" -I"$HOST" -I"$PST")
OBJECTS=()
compile() { # SOURCE [flags]
  local object="$OUT/$(basename -- "$1" .m).o"
  "$CC" "${FLAGS[@]}" "${@:2}" -c "$1" -o "$object" >> "$OUT/compile.log" 2>&1 || { tail -40 "$OUT/compile.log" >&2; exit 1; }
  OBJECTS+=("$object")
}
for source in "$PST"/*.m "$HOST/HostUIKit.m" "$HOST/HostTest.m"; do compile "$source"; done
for source in "$SOURCES"/*.m "$HERE"/PSTIntegration/*.m; do
  # Adds UIKit methods the stand-in does not declare; LayoutBehaviorTests.m covers it.
  [ "$(basename -- "$source")" = IBPDirectionalEdgeInsetsCoding.m ] && continue
  compile "$source" -I"$SOURCES" -I"$SOURCES/include" -I"$HERE/PSTIntegration" -include "$HERE/PSTIntegration/PSTAsUIKit.h"
done
"$CC" "${OBJECTS[@]}" -o "$OUT/pst-integration-tests" >> "$OUT/compile.log" 2>&1 || { tail -40 "$OUT/compile.log" >&2; exit 1; }
"$OUT/pst-integration-tests"
