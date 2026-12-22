#!/bin/bash
# Compile the overlay's async sequences with a stock Swift 5.10 toolchain on Linux and test them there.
# Usage: run-async-sequence-tests.sh [SWIFTC]
set -euo pipefail
SWIFTC=${1:-swiftc}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
[ "$(uname -s)" = Linux ] || { echo 'Linux only: macOS has its own versions of these declarations.' >&2; exit 64; }
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
# -O and library evolution as in build-overlay-stage.sh.
"$SWIFTC" -swift-version 5 -parse-as-library -enable-library-evolution -O -whole-module-optimization \
  -suppress-warnings -module-name AsyncSequenceHostTests -o "$OUT/tests" \
  "$HERE/../overlays/Foundation/ConcurrencyBackports.swift" "$HERE/AsyncSequenceHostTests.swift"
"$OUT/tests"
