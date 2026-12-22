#!/bin/bash
# Compare the overlay's portable additions with swift-corelibs-foundation on Linux.
# Usage: run-tests.sh SWIFTC NEW_OUTPUT_DIRECTORY      (a Swift 5.10.1 toolchain for Linux)
#
# ScannerAPI.swift: corelibs' Scanner has methods of the same names, so this file's are renamed (legacyScan...)
# and the same program runs once with each. Before iOS 7 scanUInt64 takes another path, which runs too.
# JSONSlashes.swift: compared with JSONSerialization's own .withoutEscapingSlashes.
set -euo pipefail
[ "$#" = 2 ] || { sed -n '3p' "$0" >&2; exit 64; }
SWIFTC=$1; OUT=$2
[ ! -e "$OUT" ] || { echo "Refusing existing output: $OUT" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P)
mkdir -p "$OUT/scanner" "$OUT/reference" "$OUT/json"

METHODS='(Int|Int32|Int64|UInt64|Float|Double|Decimal|Character|String|Characters|UpToString|UpToCharacters)'
sed -E -e "s/func scan$METHODS\(/func legacyScan\1(/" -e 's/_ = scan(String|Characters)\(/_ = legacyScan\1(/' \
  -e 's/return scanCharacters\(from: CharacterSet/return legacyScanCharacters(from: CharacterSet/' \
  -e 's/currentIndex/legacyIndex/g' -e 's/NumberRepresentation/LegacyRepresentation/g' \
  -e 's/NSString\?/String?/' -e 's/result as String\?/result/' -e 's/#available\([^)]*\)/isIOS7/' \
  "$HERE/../ScannerAPI.swift" > "$OUT/scanner/ScannerAPI.swift"
echo 'let isIOS7 = CommandLine.arguments.count > 1' > "$OUT/scanner/version.swift"
sed -E -e "s/\.scan$METHODS\(/.legacyScan\1(/g" -e 's/currentIndex/legacyIndex/g' "$HERE/ScannerTests.swift" > "$OUT/scanner/main.swift"
cp "$HERE/ScannerTests.swift" "$OUT/reference/main.swift"
"$SWIFTC" "$OUT"/scanner/*.swift -o "$OUT/scanner/test"
"$SWIFTC" "$OUT/reference/main.swift" -o "$OUT/reference/test"
"$OUT/reference/test" > "$OUT/reference.txt"
"$OUT/scanner/test" ios7 | diff - "$OUT/reference.txt"
"$OUT/scanner/test" | diff - "$OUT/reference.txt"
echo "PASS: $(grep -c . "$OUT/reference.txt") scans"

cp "$HERE/../JSONSlashes.swift" "$OUT/json/"; cp "$HERE/JSONSlashesTests.swift" "$OUT/json/main.swift"
"$SWIFTC" "$OUT"/json/*.swift -o "$OUT/json/test"
"$OUT/json/test"
