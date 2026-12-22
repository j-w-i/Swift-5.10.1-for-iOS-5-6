#!/bin/bash
# Compile the legacy runtime's Swift modules and all seven overlays without a Mac.
# Usage: check-overlays-linux.sh FRONTEND CLANG SDK SWIFT51_SOURCE OUT [ARCH]
#
#   FRONTEND       this fork's swift-frontend, built for the Linux host
#   CLANG          the matching clang; llvm-ar must sit beside it
#   SDK            theos iPhoneOS15.6.sdk (the nearest public SDK to Xcode 13.4.1's 15.5)
#   SWIFT51_SOURCE a swift-5.1.5-RELEASE checkout (the overlay shims and the ObjectiveC/CoreFoundation overlays)
#   OUT            new absolute directory
#   ARCH           armv7 (default, iOS 5.0), armv7s or arm64 (iOS 7.0)
#   STDLIB_FROM    (environment) an earlier OUT for the same compiler and ARCH: reuse its standard library
#                  modules, for quick checks of overlay changes
#
# This compiles real objects for the device target with the pipeline's own scripts, so it catches source,
# importer, SILGen and IRGen errors. It links nothing and runs nothing: qualification still needs a Mac.
set -euo pipefail
[ "$#" = 5 ] || [ "$#" = 6 ] || { sed -n '2,15p' "$0" >&2; exit 64; }
FE=$1; CLANG=$2; SDK=$3; SWIFT51=$4; OUT=$5; ARCH=${6:-armv7}
for path in "$FE" "$CLANG" "$SDK" "$SWIFT51" "$OUT"; do [[ "$path" = /* ]] || { echo "Use absolute paths: $path" >&2; exit 64; }; done
[ ! -e "$OUT" ] || { echo "Refusing existing output: $OUT" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P); REPO=$(cd "$HERE/../.." && pwd -P); AR=$(dirname "$CLANG")/llvm-ar
PY=${PYTHON:-python3}
case "$ARCH" in
  armv7) MIN=5.0; PTR=4; LEGACY=(-enable-legacy-ios5-runtime -enable-legacy-ios5-class-marking -D LEGACY_IOS5) ;;
  armv7s) MIN=7.0; PTR=4; LEGACY=() ;;
  arm64) MIN=7.0; PTR=8; LEGACY=() ;;
  *) echo "Unsupported architecture: $ARCH" >&2; exit 64 ;;
esac
RES="$OUT/resource"; GEN="$OUT/generated"
mkdir -p "$RES/iphoneos" "$GEN" "$OUT/logs"
# The 5.1.5 fork that build-all.sh uses lets the Dispatch overlay take its C declarations from CDispatch, and
# treats dispatch data as a C handle where dispatch objects are (iOS 5). Make the same change to a copy of upstream.
mkdir -p "$OUT/swift515/stdlib/public"
cp -R "$SWIFT51/utils" "$OUT/swift515/"; cp -R "$SWIFT51/stdlib/public/SwiftShims" "$SWIFT51/stdlib/public/Darwin" "$OUT/swift515/stdlib/public/"
SWIFT51="$OUT/swift515"
"$PY" - "$SWIFT51/stdlib/public/SwiftShims/DispatchOverlayShims.h" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text()
include = '#include <dispatch/dispatch.h>\n'
typedef = '#ifdef __OBJC__\ntypedef id __swift_shims_dispatch_data_t;'
if 'SWIFT_LEGACY_IOS5_CDISPATCH' not in text:
    assert text.count(include) == 1 and text.count(typedef) == 1
    text = text.replace(include, '#if SWIFT_LEGACY_IOS5_CDISPATCH\n#include <cdispatch/dispatch.h>\n#else\n' + include + '#endif\n')
    text = text.replace(typedef, typedef.replace('#ifdef __OBJC__', '#if defined(__OBJC__) && OS_OBJECT_USE_OBJC'))
    path.write_text(text)
PY
cp -R "$REPO/stdlib/public/SwiftShims/swift/shims" "$RES/shims"
mkdir -p "$RES/apinotes"; cp "$REPO/apinotes/"*.apinotes "$RES/apinotes/"
cp -RL "$("$CLANG" -print-resource-dir)" "$RES/clang"
cp "$REPO/stdlib/toolchain/legacy_layouts/iphoneos/layouts-$ARCH.yaml" "$RES/iphoneos/"

gyb() { "$PY" "$REPO/utils/gyb.py" --line-directive= -DCMAKE_SIZEOF_VOID_P="$PTR" -DunicodeGraphemeBreakPropertyFile= "$@"; }
# The source list of a stdlib CMake target, so that this check cannot drift from the real build.
sources() { # DIR FIRST_LINE_REGEX LAST_LINE_REGEX
  sed -n "/$2/,/$3/p" "$REPO/stdlib/public/$1/CMakeLists.txt" | sed 's/#.*//' | grep -oE '[A-Za-z0-9_+/]+\.swift(\.gyb)?' | awk '!seen[$0]++' \
    | while read -r file; do
        if [[ "$file" = *.gyb ]]; then
          mkdir -p "$GEN/$1"; gyb "$REPO/stdlib/public/$1/$file" -o "$GEN/$1/$(basename "$file" .gyb)"; echo "$GEN/$1/$(basename "$file" .gyb)"
        else echo "$REPO/stdlib/public/$1/$file"; fi
      done
}
AVAILABILITY=()
while IFS= read -r line; do AVAILABILITY+=(-define-availability "$line"); done < <(grep -E '^Swift' "$REPO/utils/availability-macros.def")
DEFINES=(-D SWIFT_ENABLE_EXPERIMENTAL_CONCURRENCY -D SWIFT_RUNTIME_OS_VERSIONING -D SWIFT_STDLIB_ENABLE_UNICODE_DATA
  -D SWIFT_STDLIB_ENABLE_VECTOR_TYPES -D SWIFT_STDLIB_HAS_COMMANDLINE -D SWIFT_STDLIB_HAS_STDIN -D SWIFT_STDLIB_HAS_ENVIRON
  -D SWIFT_THREADING_DARWIN -D SWIFT_ENABLE_REFLECTION -Xcc -DSWIFT_STDLIB_HAS_ENVIRON=1)
module() { # NAME SOURCE_LIST extra flags...
  local name=$1 list=$2; shift 2
  [ -s "$list" ] || { echo "No sources for $name" >&2; exit 1; }
  mkdir -p "$RES/iphoneos/$name.swiftmodule"
  if [ -n "${STDLIB_FROM:-}" ] && [ -s "$STDLIB_FROM/resource/iphoneos/$name.swiftmodule/$ARCH.swiftmodule" ]; then
    cp "$STDLIB_FROM/resource/iphoneos/$name.swiftmodule/"* "$RES/iphoneos/$name.swiftmodule/"; echo "REUSED: module $name ($ARCH)"; return
  fi
  "$FE" -frontend -emit-module -module-name "$name" -o "$RES/iphoneos/$name.swiftmodule/$ARCH.swiftmodule" \
    -target "$ARCH-apple-ios$MIN" -sdk "$SDK" -resource-dir "$RES" -module-cache-path "$OUT/module-cache" \
    -swift-version 5 -O -parse-as-library -enable-library-evolution -library-level api -require-explicit-availability=ignore \
    -module-link-name "swift$name" -suppress-warnings -enable-lexical-lifetimes=false -target-min-inlining-version min \
    -enable-experimental-feature Macros -enable-experimental-feature FreestandingMacros -enable-experimental-concise-pound-file \
    -disable-implicit-string-processing-module-import -disable-implicit-backtracing-module-import \
    ${LEGACY[@]+"${LEGACY[@]}"} "${AVAILABILITY[@]}" "${DEFINES[@]}" "$@" $(cat "$list") \
    > "$OUT/logs/$name.log" 2>&1 || { grep -E 'error|crash|Stack dump' -A3 "$OUT/logs/$name.log" | head -40 >&2; echo "FAIL: $name" >&2; exit 1; }
  echo "PASS: module $name ($ARCH)"
}

sources core '^set(SWIFTLIB_ESSENTIAL$' '^set(GROUP_INFO' > "$OUT/Swift.txt"
module Swift "$OUT/Swift.txt" -nostdimport -parse-stdlib -disable-implicit-concurrency-module-import -disable-objc-attr-requires-foundation-module
printf '%s\n' "$REPO/stdlib/public/SwiftOnoneSupport/SwiftOnoneSupport.swift" > "$OUT/SwiftOnoneSupport.txt"
module SwiftOnoneSupport "$OUT/SwiftOnoneSupport.txt" -parse-stdlib -disable-access-control -disable-implicit-concurrency-module-import
sources Concurrency 'set(swift_concurrency_extra_sources$' '-diagnostic-style swift' > "$OUT/Concurrency.txt"
module _Concurrency "$OUT/Concurrency.txt" -parse-stdlib -enable-experimental-concurrency -disable-implicit-concurrency-module-import
P="$REPO/stdlib/public/Platform"
mkdir -p "$GEN/Platform"
for f in tgmath Darwin; do gyb "$P/$f.swift.gyb" -o "$GEN/Platform/$f.swift"; done
printf '%s\n' "$P/Platform.swift" "$P/TiocConstants.swift" "$P/POSIXError.swift" "$P/MachError.swift" "$GEN/Platform/tgmath.swift" "$GEN/Platform/Darwin.swift" > "$OUT/Darwin.txt"
module Darwin "$OUT/Darwin.txt" -disable-objc-attr-requires-foundation-module
# The overlays the pipeline takes from Swift 5.1.5. Its build uses their .swiftinterface; compiling the
# sources gives the same declarations.
mkdir "$OUT/shims515"; cp "$SWIFT51/stdlib/public/SwiftShims/"*.h "$OUT/shims515/"
# Only the overlay shims: SwiftShims itself must stay the 5.10 one.
sed -n '/^module _Swift.*OverlayShims/,/^}/p' "$SWIFT51/stdlib/public/SwiftShims/module.modulemap" > "$OUT/shims515/module.modulemap"
for f in ObjectiveC CoreFoundation; do
  printf '%s\n' "$SWIFT51/stdlib/public/Darwin/$f/$f.swift" > "$OUT/$f.txt"
  module "$f" "$OUT/$f.txt" -disable-objc-attr-requires-foundation-module -I "$OUT/shims515"
done

echo "== prepare and build the overlays with the pipeline's scripts"
STAGE="$OUT/stage"
bash "$HERE/prepare-legacy-resources.sh" --swift510-resource "$RES" --swift51-source "$SWIFT51" --output "$STAGE" > "$OUT/logs/prepare.log"
MODE=""
if [ "$ARCH" = armv7 ]; then
  MODE=--legacy-marking
  bash "$HERE/build-collection-runtime.sh" "$SDK" "$CLANG" "$AR" "$STAGE/probes/collection-runtime" > "$OUT/logs/collection.log" 2>&1 || { tail -20 "$OUT/logs/collection.log" >&2; exit 1; }
  cp -R "$STAGE/probes/collection-runtime/legacy-collection" "$STAGE/probes/modules510/legacy-collection"
fi
bash "$HERE/build-backports-runtime.sh" "$SDK" "$CLANG" "$AR" "$STAGE/probes/backports-runtime" "$ARCH" > "$OUT/logs/backports.log" 2>&1 || { tail -20 "$OUT/logs/backports.log" >&2; exit 1; }
bash "$HERE/build-overlay-stage.sh" "$STAGE" "$FE" "$SDK" "$MODE" "$ARCH"
SUFFIX=""; [ "$ARCH" = armv7 ] || SUFFIX="-$ARCH"
for name in Dispatch CoreGraphics Foundation Metal QuartzCore CoreImage UIKit; do
  [ -s "$STAGE/probes/${name}510$SUFFIX.o" ] || { echo "FAIL: no object for $name" >&2; exit 1; }
  echo "PASS: overlay $name ($ARCH)"
done
