#!/bin/bash
# Typechecks the Swift engine and UIKit bridge as a UIKit overlay with an unpatched Swift 5.10 toolchain on any host,
# then a client against that overlay. Catches source errors and ambiguous spellings without the patched frontend.
# It does not cover that frontend's lowered SDK availability: the target is iOS 8, the last one the anchor shims serve
# whose UIKit declarations a stock importer accepts.
#
#   Tests/run-bridge-typecheck.sh TOOLCHAIN SDK MODULE_CACHE
#
# TOOLCHAIN is a directory with usr/bin/swift-frontend; SDK an iPhoneOS SDK that contains Swift interfaces.
# MODULE_CACHE is reusable: the first run compiles the SDK's modules into it, which takes a minute or two.
set -euo pipefail
TOOLCHAIN=${1:?toolchain directory}; SDK=${2:?iPhoneOS SDK}; CACHE=${3:?module cache directory}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P); VENDOR=$(dirname "$HERE")
REPO=$(CDPATH= cd -- "$VENDOR/../../../.." && pwd -P)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/bridge-typecheck.XXXXXX"); trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT/src" "$OUT/module" "$OUT/resources/iphoneos"
# A Linux toolchain's own Dispatch and CoreFoundation headers would shadow the SDK's; take only what is portable.
for item in shims clang; do ln -s "$TOOLCHAIN/usr/lib/swift/$item" "$OUT/resources/$item"; done
ln -s "$REPO/apinotes" "$OUT/resources/apinotes"
cp "$REPO"/stdlib/toolchain/legacy_layouts/iphoneos/*.yaml "$OUT/resources/iphoneos/"
"${PYTHON:-python3}" - "$VENDOR" "$OUT/src" <<'PY'
# The same rewriting as build-backports-runtime.sh: everything is compiled into one module.
import re, sys
from pathlib import Path
vendor, out = map(Path, sys.argv[1:])
for component in ('Cassowary', 'LegacyAutoLayout', 'Runtime'):
    for path in sorted((vendor / component).glob('*.swift')):
        if path.name == 'SolverReference.swift': continue
        text = re.sub(r'^import (UIKit|Cassowary|LegacyAutoLayout)\s*$', '', path.read_text(), flags=re.M)
        text = re.sub(r'^private typealias \w+ = Cassowary\.\w+\s*$', '', text, flags=re.M).replace('Cassowary.', '')
        text = re.sub(r'^import CUIKitBackports\s*$', '@_silgen_name("UICInstallConstraintClassMethods")\n'
                      'func UICInstallConstraintClassMethods()', text, flags=re.M)
        (out / (component + '-' + path.name)).write_text(text)
(out / 'Exports.swift').write_text('@_exported import UIKit\n')
PY
FLAGS=(-target armv7-apple-ios8.0 -sdk "$SDK" -resource-dir "$OUT/resources" -swift-version 5 -enable-objc-interop
  -module-cache-path "$CACHE" -parse-as-library)
FRONTEND="$TOOLCHAIN/usr/bin/swift-frontend"
"$FRONTEND" -emit-module -o "$OUT/module/UIKit.swiftmodule" -module-name UIKit "${FLAGS[@]}" "$OUT"/src/*.swift > "$OUT/log" 2>&1 \
  || { grep -E 'error' "$OUT/log" | sort -u >&2; echo 'FAIL: the bridge does not typecheck' >&2; exit 1; }
cat > "$OUT/client.swift" <<'SWIFT'
import UIKit
func layout(_ view: UIView, _ other: UIView) {
    let label = UILabel(), guide = UILayoutGuide()
    view.addLayoutGuide(guide)
    NSLayoutConstraint.activate([
        label.firstBaselineAnchor.constraint(equalTo: view.topAnchor, constant: 20),
        label.lastBaselineAnchor.constraint(equalTo: other.lastBaselineAnchor),
        label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
        guide.widthAnchor.constraint(equalTo: other.widthAnchor, multiplier: 0.5)
    ])
    if #available(iOS 9.0, *) { label.firstBaselineAnchor.constraint(equalTo: view.topAnchor).isActive = true }
    view.removeLayoutGuide(guide)
}
SWIFT
"$FRONTEND" -typecheck -module-name Client -I "$OUT/module" "${FLAGS[@]}" "$OUT/client.swift" > "$OUT/log" 2>&1 \
  || { grep -E 'error' "$OUT/log" >&2; echo 'FAIL: a client of the bridge does not typecheck' >&2; exit 1; }
echo 'PASS: Auto Layout engine, UIKit bridge and a client typecheck for armv7-apple-ios8.0 (stock frontend)'
