#!/bin/bash
# Builds the vendored sources against the UIKit stand-in in host/ and runs host/*.m tests on this machine.
# Usage: HOST_CLANG=/path/to/clang-for-gnustep run-host-tests.sh [SRC_DIR]
# HOST_CLANG compiles and links ARC Objective-C with blocks and Foundation. The stand-in models geometry, view
# hierarchy and layout flags only: a pass proves this code's logic, not UIKit behaviour or a device.
set -euo pipefail
CLANG=${HOST_CLANG:?set HOST_CLANG to a clang (wrapper) that links Foundation with ARC and blocks}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
SRC=$(CDPATH= cd -- "${1:-$HERE/..}" && pwd -P)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/collection-host.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
FLAGS=(-fobjc-arc -fblocks -g -O1 -DPST_TOOLCHAIN_RUNTIME=1 -Werror=implicit-function-declaration
  -I "$HERE/host/include" -I "$HERE/host" -I "$SRC")
OBJECTS=()
for source in "$SRC"/*.m "$HERE/host/HostUIKit.m" "$HERE/host/HostTest.m"; do
  object="$OUT/$(basename "$source" .m).o"
  "$CLANG" "${FLAGS[@]}" -c "$source" -o "$object"
  OBJECTS+=("$object")
done
status=0
for test in "$HERE"/host/*.m; do
  name=$(basename "$test" .m)
  case "$name" in HostUIKit|HostTest) continue ;; esac
  "$CLANG" "${FLAGS[@]}" "$test" "${OBJECTS[@]}" -o "$OUT/$name"
  echo "== $name"
  "$OUT/$name" || status=1
done
exit "$status"
