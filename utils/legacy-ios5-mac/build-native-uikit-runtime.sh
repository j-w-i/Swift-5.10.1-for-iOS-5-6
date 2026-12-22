#!/bin/bash
# SDK implementation globals for actual UIKit APIs; no public helper module.
# Usage: build-native-uikit-runtime.sh SDK CLANG AR NEW_OUT [ARCH]
#
# ARCH defaults to armv7 (legacy iOS 5.0 floor, ARM mode). armv7s and arm64 build the same source at
# an iOS 7.0 floor; arm64 drops the 32-bit ARM-mode flag.
set -euo pipefail
[ "$#" -eq 4 ] || [ "$#" -eq 5 ] || { echo "Usage: $0 SDK CLANG AR NEW_OUT [ARCH]" >&2; exit 64; }
SDK="$1"; CLANG="$2"; AR="$3"; OUT="$4"; ARCH=${5:-armv7}
case "$ARCH" in
  armv7)  TARGET="armv7-apple-ios5.0"; ARCH_FLAGS=(-marm); ISET='arm' ;;
  armv7s) TARGET="armv7s-apple-ios7.0"; ARCH_FLAGS=(-marm); ISET='arm' ;;
  arm64)  TARGET="arm64-apple-ios7.0";  ARCH_FLAGS=();      ISET='arm64' ;;
  *) echo "Unsupported architecture: $ARCH" >&2; exit 64 ;;
esac
HERE="$(cd "$(dirname "$0")" && pwd -P)"
[ -d "$SDK" ] && [ -x "$CLANG" ] && [ -x "$AR" ] || { echo 'Missing build input.' >&2; exit 1; }
[ ! -e "$OUT" ] || { echo "Refusing existing output: $OUT" >&2; exit 1; }
case "$OUT" in /*) ;; *) echo 'Output must be absolute.' >&2; exit 64;; esac
mkdir -p "$OUT"
# llvm-nm beside the compiler reads every slice; the system nm only does on macOS.
NM=${NM:-$(dirname -- "$CLANG")/llvm-nm}; [ -x "$NM" ] || NM=/usr/bin/nm
"$CLANG" -target "$TARGET" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} -isysroot "$SDK" -O2 -g0 \
  -fobjc-arc -fno-modules -Werror=unguarded-availability \
  -ffile-prefix-map="$HERE"=legacy-ios5 \
  -c "$HERE/native-uikit-runtime/UIKitGlobals.m" -o "$OUT/UIKitGlobals.o"
ZERO_AR_DATE=1 "$AR" rcs "$OUT/libswiftLegacyNativeUIKit.a" "$OUT/UIKitGlobals.o"
python3 - "$OUT" "$HERE/native-uikit-runtime/UIKitGlobals.m" "$SDK" "$TARGET" "$ISET" "$NM" <<'PY'
from pathlib import Path
import hashlib,json,subprocess,sys
out,source,sdk=map(Path,sys.argv[1:4]); target,iset,nm=sys.argv[4:7]
archive=out/'libswiftLegacyNativeUIKit.a'
symbols=subprocess.check_output([nm,'-gU',str(archive)],text=True)
assert '_SwiftLegacyUIViewNoIntrinsicMetric' in symbols,symbols
manifest={'schema':1,'target':target,'instructionSet':iset,'sdk':str(sdk),
          'sourceSHA256':hashlib.sha256(source.read_bytes()).hexdigest(),
          'archiveSHA256':hashlib.sha256(archive.read_bytes()).hexdigest(),
          'publicAPIs':['UIView.noIntrinsicMetric'],
          'privateImplementationSymbols':['_SwiftLegacyUIViewNoIntrinsicMetric']}
(out/'build-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print('Built SDK-private storage for UIView.noIntrinsicMetric; no helper API declared.')
PY
