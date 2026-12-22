#!/bin/bash
# Builds and runs Runtime/VFLBehaviorTests.m against the runtime's visual format parser on this machine.
# Off macOS set HOST_CLANG to a clang (wrapper) that links Foundation with ARC and blocks.
set -euo pipefail
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
RUNTIME=$(dirname "$HERE")/Runtime
OUT=$(mktemp -d "${TMPDIR:-/tmp}/vfl-tests.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
if [ "$(uname -s)" = Darwin ]; then
  FLAGS=(-framework Foundation -framework CoreGraphics)
else
  mkdir "$OUT/CoreGraphics"      # only CGFloat is needed, which Foundation declares there
  echo '#import <Foundation/Foundation.h>' > "$OUT/CoreGraphics/CoreGraphics.h"
  FLAGS=(-I "$OUT")
fi
"${HOST_CLANG:-clang}" -fobjc-arc -fblocks -I "$RUNTIME" "$RUNTIME/VFLBehaviorTests.m" "$RUNTIME/UICVisualFormat.m" "${FLAGS[@]}" -o "$OUT/test"
"$OUT/test"
