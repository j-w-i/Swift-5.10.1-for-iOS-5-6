#!/bin/bash
# Every check of the backports that needs neither a Mac nor a device.
# Usage: run-linux-checks.sh OUT [NAME_REGEX]
#
#   OUT            new absolute directory; each check leaves OUT/<name>.log
#   NAME_REGEX     run only the matching checks
#   SWIFT_HOME     (environment) usr directory of a Linux Swift 5.10.1 toolchain
#   OBJC_CLANG     a clang wrapper that compiles and links ARC + blocks Objective-C against GNUstep Foundation
#                  (gnustep-2.0 runtime, i.e. libobjc2) and libdispatch
#   IOS_SDK        theos iPhoneOS15.6.sdk
#   CLANG          clang for the armv7/arm64 cross-compiles, with llvm-ar and llvm-nm beside it (default /usr/bin/clang)
#   JOBS           checks run at once (default 2)
#
# The Objective-C runs against GNUstep and small UIKit stand-ins, so these prove this code's own logic and that it
# compiles for the device. They do not show how Apple's frameworks answer it; that takes the simulator and device suites.
set -uo pipefail
OUT=${1:?usage: run-linux-checks.sh OUT [NAME_REGEX]}; ONLY=${2:-.}
[[ "$OUT" = /* ]] && [ ! -e "$OUT" ] || { echo 'OUT must be a new absolute path' >&2; exit 64; }
: "${SWIFT_HOME:?}" "${OBJC_CLANG:?}" "${IOS_SDK:?}"
CLANG=${CLANG:-/usr/bin/clang}; AR=$(dirname "$CLANG")/llvm-ar; SWIFTC="$SWIFT_HOME/bin/swiftc"
export OBJC_CLANG HOST_CLANG="$OBJC_CLANG" PATH="$SWIFT_HOME/bin:$PATH"
cd "$(dirname "$0")" || exit 1
HERE=$PWD; UIKIT="$HERE/vendor/UIKitBackports/Tests"; FOUNDATION="$HERE/vendor/FoundationBackports"
mkdir -p "$OUT"
check() { # NAME COMMAND...
  local name=$1; shift
  [[ "$name" =~ $ONLY ]] || return 0
  while [ "$(jobs -rp | wc -l)" -ge "${JOBS:-2}" ]; do sleep 0.2; done
  { if "$@" > "$OUT/$name.log" 2>&1; then echo "PASS $name"; else echo "FAIL $name (exit $?, log: $OUT/$name.log)"; fi | tee "$OUT/$name.result"; } &
}
for arch in armv7 armv7s arm64; do
  check "build-uikit-$arch" bash build-backports-runtime.sh "$IOS_SDK" "$CLANG" "$AR" "$OUT/uikit-$arch" "$arch"
  check "build-foundation-$arch" bash build-foundation-runtime.sh "$IOS_SDK" "$CLANG" "$AR" "$OUT/foundation-$arch" "$arch"
done
check build-collection bash build-collection-runtime.sh "$IOS_SDK" "$CLANG" "$AR" "$OUT/collection"
check collection-context-linkage env PATH="$(dirname "$CLANG"):$PATH" python3 test-collection-context-linkage.py "$IOS_SDK" "$CLANG"
compositional() {
  bash build-compositional-layout.sh "$IOS_SDK" "$CLANG" "$AR" "$OUT/compositional" &&
    bash vendor/CompositionalLayout/tests/run-behavior-tests.sh "$OBJC_CLANG" "$OUT/compositional/sources" "$OUT/compositional-tests"
}
check compositional compositional
check audits-self-test bash -c 'for s in check-ios5-selectors check-ios5-imports check-runtime-initializers check-objc-method-states check-macho-initializers check-thumb-pointers; do python3 "$s.py" --self-test || exit 1; done
  python3 runtime-deployment-tests/test_runtime_deployment.py && python3 concurrency-tests/check-stage-failure.py'
check scripts-syntax bash -c 'git ls-files -co --exclude-standard "*.sh" | while read -r f; do bash -n "$f" || exit 1; done'
check foundation-values bash "$FOUNDATION/Tests/run-linux-tests.sh" "$OBJC_CLANG" "$OUT/foundation-values" "$SWIFTC"
check networking bash "$FOUNDATION/Networking/run-host-tests.sh" "$OBJC_CLANG"
check async-sequences bash concurrency-tests/run-async-sequence-tests.sh "$SWIFTC"
check collection-host bash vendor/PSTCollectionView/tests/run-host-tests.sh
check uikit-runtime bash "$UIKIT/run-runtime-host-tests.sh" "$OBJC_CLANG" "$OUT/uikit-runtime"
check stack-view bash "$UIKIT/run-stack-constraints-tests.sh"
check visual-format bash "$UIKIT/run-vfl-tests.sh"
check autolayout-engine bash "$UIKIT/run-autolayout-tests.sh" "$OUT/autolayout" 5 50
check autolayout-fitting bash "$UIKIT/run-fitting-tests.sh"
check cassowary bash "$UIKIT/run-cassowary-c-diff.sh" 200 100
check overlay-dispatch bash overlays/Dispatch/Tests/run-tests.sh "$SWIFTC" "$OUT/overlay-dispatch"
check overlay-foundation bash overlays/Foundation/Tests/run-tests.sh "$SWIFTC" "$OUT/overlay-foundation"
wait
echo "$(cat "$OUT"/*.result | grep -c '^PASS') passed, $(cat "$OUT"/*.result | grep -c '^FAIL') failed"
! grep -q '^FAIL' "$OUT"/*.result
