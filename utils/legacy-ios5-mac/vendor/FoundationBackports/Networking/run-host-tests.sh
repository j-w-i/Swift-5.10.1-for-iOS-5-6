#!/bin/bash
# Run the legacy (NSURLConnection) transport's tests on Linux against GNUstep Foundation.
# Usage: run-host-tests.sh COMPILER
# COMPILER is a command that compiles and links Objective-C with blocks against GNUstep and libdispatch.
set -euo pipefail
CC=${1:?compiler}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
export TMPDIR="$OUT"
for suite in NetworkingTests SessionFeatureTests; do
  "$CC" -fobjc-arc -g -DFBP_FORCE_TEST_RUNTIME=1 -I"$HERE" -include "$HERE/HostShim.h" \
    "$HERE/FBPURLSession.m" "$HERE/HostShim.m" "$HERE/$suite.m" -o "$OUT/$suite"
  "$OUT/$suite"
done
