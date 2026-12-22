#!/bin/bash
set -euo pipefail
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
V=$(dirname "$HERE")
. "$HERE/host-tools.sh"
W=$(mktemp -d "$HOST_TMP/legacy-fitting.XXXXXX")
host_prepare "$W"
host_clang -O2 -ffp-contract=off -c "$V/CassowaryC/CassowaryC.c" -o "$W/core.o"
host_swiftc -O -emit-module -emit-library -module-name Cassowary "$V"/Cassowary/*.swift "$W/core.o" -o "$W/libCassowary.$HOST_DYLIB" -emit-module-path "$W/Cassowary.swiftmodule"
cp "$HERE/autolayout_fitting.swift" "$W/main.swift"
SOURCES=()
for f in LegacyConstraintOwnership LegacyLayoutEngine LegacyLayoutGeneration LegacyLayoutItem LegacyLayoutSolver LegacyLinearSolver LegacyLayoutStats RRLayoutAttribute RRLayoutConstraint RRLayoutPriority RRLayoutRelation; do
  SOURCES+=("$V/LegacyAutoLayout/$f.swift")
done
host_swiftc -O -I "$W" -L "$W" -lCassowary "$HERE/host_stubs.swift" "${SOURCES[@]}" "$HERE/AutoLayoutTestSupport.swift" "$W/main.swift" -o "$W/test"
host_run "$W" "$W/test"
printf 'Test artifacts: %s\n' "$W"
