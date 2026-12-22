#!/bin/bash
# OAStackView's constraints and arranged-subview bookkeeping on a Linux host: the shipped sources against a small UIKit
# stand-in (stack-host/), solved with the vendored CassowaryC.
# Usage: run-stack-constraints-tests.sh [OASTACKVIEW_SOURCE_DIRECTORY]
#   OBJC_CLANG  compiler command that builds and links ARC code against GNUstep Foundation (default: gsclang)
set -euo pipefail
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
V=$(dirname "$HERE")
SOURCES=${1:-"$V/OAStackView"}
OBJC_CLANG=${OBJC_CLANG:-gsclang}
W=$(mktemp -d "${TMPDIR:-/tmp}/stack-constraints.XXXXXX")
trap 'rm -rf "$W"' EXIT
clang -O1 -ffp-contract=off -I "$V/CassowaryC" -c "$V/CassowaryC/CassowaryC.c" -o "$W/CassowaryC.o"
"$OBJC_CLANG" -fobjc-arc -I "$HERE/stack-host" -I "$SOURCES" -I "$V/CassowaryC" \
  "$SOURCES"/*.m "$HERE/stack-host/HostUIKit.m" "$HERE/stack_constraints_test.m" "$W/CassowaryC.o" -o "$W/test"
"$W/test"
