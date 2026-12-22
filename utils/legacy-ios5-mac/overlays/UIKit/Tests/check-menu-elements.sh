#!/bin/bash
# Check that every initializer in UIMenuElements.swift reaches UIKit's factory method. The imported initializers are
# unavailable in Swift, so a call written with their names compiles, but as a call of the initializer to itself.
# Runs on Linux. Usage: check-menu-elements.sh SWIFT_TOOLCHAIN_USR SDK NEW_OUTPUT_DIRECTORY
#
# Any Swift 5.10.1 toolchain and an iOS SDK with Swift interfaces (theos iPhoneOS15.6.sdk) will do.
set -euo pipefail
[ "$#" = 3 ] || { sed -n '4p' "$0" >&2; exit 64; }
USR=$1; SDK=$2; OUT=$3
[ ! -e "$OUT" ] || { echo "Refusing existing output: $OUT" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P); REPO=$(cd "$HERE/../../../../.." && pwd -P)
mkdir -p "$OUT/resource/iphoneos"
# The SDK supplies the Swift modules, which are built from their interfaces with this resource directory.
cp -RL "$USR/lib/swift/shims" "$OUT/resource/shims"; cp -R "$REPO/apinotes" "$OUT/resource/apinotes"
cp -RL "$(ls -d "$USR"/lib/clang/* | head -1)" "$OUT/resource/clang"
cp "$REPO/stdlib/toolchain/legacy_layouts/iphoneos/"*.yaml "$OUT/resource/iphoneos/"
"$USR/bin/swift-frontend" -emit-sil -module-name UIKit -target arm64-apple-ios9.0 -sdk "$SDK" \
  -resource-dir "$OUT/resource" -module-cache-path "$OUT/cache" -swift-version 5 -enable-objc-interop \
  -disable-implicit-string-processing-module-import -parse-as-library -enable-library-evolution \
  "$HERE/../UIMenuElements.swift" -o "$OUT/UIMenuElements.sil" > "$OUT/log.txt" 2>&1 || { grep -m 20 -a 'error:' "$OUT/log.txt" >&2; echo "FAIL: see $OUT/log.txt" >&2; exit 1; }
if grep 'infinite recursion' "$OUT/log.txt" >&2; then echo 'FAIL: an initializer calls itself' >&2; exit 1; fi
for factory in makeMenu makeAction makeKeyCommand makeCommand; do
  [ "$(grep -c "objc_method .*#_UIMenuElementFactories.$factory!foreign" "$OUT/UIMenuElements.sil")" = 1 ] \
    || { echo "FAIL: no initializer calls $factory" >&2; exit 1; }
done
echo 'PASS: the menu element initializers call the Objective-C factory methods'
