#!/bin/bash
# Run the legacy Dispatch overlay on Linux, with its real sources and libdispatch, as an old and as a new iOS.
# Usage: run-tests.sh SWIFTC NEW_OUTPUT_DIRECTORY      (a Swift 5.10.1 toolchain for Linux)
#        CONFIGURATION=-Onone for an unoptimized build (default -O, as shipped)
#
# The overlay is built in its armv7 form (C handles, manual retain/release). Its `#available(iOS N, *)` checks
# are rewritten to ask for a simulated version, so the code for each system can run here; everything else is
# compiled as is, against the toolchain's own CDispatch module. OverlayTests.swift then runs once per version. Its transcript of DispatchWorkItem and friends
# must be the same on iOS 5 (this overlay's implementation) and iOS 15 (libdispatch's own block objects).
# This says nothing about iOS's libdispatch itself.
set -euo pipefail
[ "$#" = 2 ] || { sed -n '3,4p' "$0" >&2; exit 64; }
SWIFTC=$1; OUT=$2
[ ! -e "$OUT" ] || { echo "Refusing existing output: $OUT" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P)
mkdir -p "$OUT/src"
for file in "$HERE"/../*.swift; do
  sed -E -e 's/#available\([^)]*iOS ([0-9]+)\.0[^)]*\)/simulatedOS(\1)/' -e 's/^import Darwin$/import Glibc/' \
    -e 's/^import CDispatch$/&; import Glibc/' -e 's/CDispatch\.(dispatch_async_and_wait)/\1/' \
    "$file" > "$OUT/src/$(basename "$file")"
done
if grep -n '#available' "$OUT"/src/*.swift; then echo 'FAIL: an availability check was not rewritten' >&2; exit 1; fi
COMMON=("${CONFIGURATION:--O}" -swift-version 5 -Xcc -fblocks -I "$HERE/linux-shims" -suppress-warnings)
"$SWIFTC" "${COMMON[@]}" -module-name LegacyDispatch -D LEGACY_IOS5 -parse-as-library -emit-library -static \
  -emit-module -emit-module-path "$OUT/LegacyDispatch.swiftmodule" -o "$OUT/libLegacyDispatch.a" \
  "$OUT"/src/*.swift "$HERE/linux-shims/LinuxSupport.swift"
cp "$HERE/OverlayTests.swift" "$OUT/main.swift"
"$SWIFTC" "${COMMON[@]}" -I "$OUT" "$OUT/main.swift" -L "$OUT" -lLegacyDispatch -ldispatch -lBlocksRuntime -o "$OUT/tests"
for version in 5 9 15; do
  SIMULATED_IOS=$version timeout 30 "$OUT/tests" > "$OUT/ios$version.txt" || { cat "$OUT/ios$version.txt"; echo "FAIL: iOS $version" >&2; exit 1; }
done
diff "$OUT/ios5.txt" "$OUT/ios15.txt" || { echo 'FAIL: iOS 5 and iOS 15 behave differently' >&2; exit 1; }
diff "$OUT/ios9.txt" "$OUT/ios15.txt" || { echo 'FAIL: iOS 9 and iOS 15 behave differently' >&2; exit 1; }
echo "PASS: $(grep -c . "$OUT/ios5.txt") results, the same on iOS 5, 9 and 15"
