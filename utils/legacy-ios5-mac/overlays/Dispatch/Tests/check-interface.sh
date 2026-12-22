#!/bin/bash
# Compile the Dispatch overlay for armv7 (iOS 5.0) and arm64 (iOS 7.0), then type check InterfaceClient.swift
# against it. Runs on Linux.
# Usage: check-interface.sh SWIFT_TOOLCHAIN_USR SDK NEW_OUTPUT_DIRECTORY
#
# Any Swift 5.10.1 toolchain and an iOS SDK with Swift interfaces (theos iPhoneOS15.6.sdk) will do: nothing
# here needs this fork's compiler. The objects show that the sources compile; they are not shipped.
set -euo pipefail
[ "$#" = 3 ] || { sed -n '4p' "$0" >&2; exit 64; }
USR=$1; SDK=$2; OUT=$3
[ ! -e "$OUT" ] || { echo "Refusing existing output: $OUT" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P); REPO=$(cd "$HERE/../../../../.." && pwd -P)
mkdir -p "$OUT/resource/iphoneos" "$OUT/shims"
# The SDK supplies the Swift modules and shims; the toolchain only its clang headers.
cp -RL "$(ls -d "$USR"/lib/clang/* | head -1)" "$OUT/resource/clang"
cp "$REPO/stdlib/toolchain/legacy_layouts/iphoneos/"*.yaml "$OUT/resource/iphoneos/"
cp -R "$HERE/../CDispatch/cdispatch" "$HERE/linux-shims/DispatchOverlayShims.h" "$OUT/shims/"
cat "$HERE/../CDispatch/module.modulemap" "$HERE/linux-shims/module.modulemap" > "$OUT/shims/module.modulemap"
for slice in 'armv7 5.0' 'arm64 7.0 -D LEGACY_ARC_DISPATCH_OBJECTS'; do
  read -r arch version defines <<< "$slice"
  COMMON=(-target "$arch-apple-ios$version" -sdk "$SDK" -resource-dir "$OUT/resource" -I "$OUT/shims" -swift-version 5
    -module-cache-path "$OUT/cache-$arch" -enable-objc-interop -disable-implicit-concurrency-module-import
    -disable-implicit-string-processing-module-import -Xcc -DOS_OBJECT_USE_OBJC=0 -parse-as-library)
  mkdir "$OUT/$arch"
  # shellcheck disable=SC2086
  "$USR/bin/swift-frontend" -c -O -whole-module-optimization -module-name Dispatch "${COMMON[@]}" -D LEGACY_IOS5 $defines \
    -enable-library-evolution -emit-module -emit-module-path "$OUT/$arch/Dispatch.swiftmodule" -o "$OUT/$arch/Dispatch.o" "$HERE"/../*.swift
  "$USR/bin/swift-frontend" -typecheck -module-name Client "${COMMON[@]}" -I "$OUT/$arch" "$HERE/InterfaceClient.swift"
  echo "PASS: $arch"
done
