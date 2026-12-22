#!/bin/bash
# Verify toolchain-native UIKit backports: ordinary UIKit spelling at a legacy iOS 5
# deployment target, real version gating, and native behaviour for iOS 6+ targets.
# Usage: check-backports-api.sh TOOLCHAIN SDK NEW_OUTPUT
set -euo pipefail
NM=${NM:-/usr/bin/nm}   # any nm that reads Mach-O, e.g. llvm-nm on Linux
TC=${1:?toolchain}; SDK=${2:?SDK}; OUT=${3:?new output directory}
[[ "$TC" = /* && "$SDK" = /* && "$OUT" = /* ]] || { echo 'Use absolute paths.' >&2; exit 64; }
[ ! -e "$OUT" ] || { echo "Refusing to overwrite $OUT" >&2; exit 1; }
RES="$TC/usr/lib/swift_ios5"
[ -x "$TC/usr/bin/swiftc" ] && [ -d "$SDK" ] && [ -d "$RES" ] || exit 1
mkdir -p "$OUT"
report_failure() {
  local status=$?
  /usr/bin/python3 - "$OUT" <<'PY'
from pathlib import Path
import sys
for path in sorted(Path(sys.argv[1]).glob('*/build.log')):
    print(str(path) + ':', file=sys.stderr)
    lines = path.read_bytes().replace(b'\0', b'').decode('utf-8', errors='replace').splitlines()
    print('\n'.join(lines[-25:]), file=sys.stderr)
PY
  exit "$status"
}
trap report_failure ERR
COMMON=(-sdk "$SDK" -resource-dir "$RES" -enable-legacy-ios5-runtime
  -Xcc -I"$RES/legacy-overlay-shims" -module-cache-path "$OUT/module-cache"
  -runtime-compatibility-version none -disable-autolinking-runtime-compatibility-dynamic-replacements
  -Xfrontend -disable-autolink-library -Xfrontend swiftFileProvider)

# Valid at a legacy iOS 5 device target: every included family, ordinary spelling.
cat > "$OUT/BackportsClient.swift" <<'SWIFT'
import UIKit

public final class BackportsController: UIViewController {
    public override func viewDidLoad() {
        super.viewDidLoad()
        let child = UIView()
        view.addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.topAnchor.constraint(equalTo: view.topAnchor),
            child.heightAnchor.constraint(equalToConstant: 44)
        ])
        NSLayoutConstraint.deactivate(child.constraints)
        child.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let guide = UILayoutGuide()
        view.addLayoutGuide(guide)
        guide.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        let _: CGRect = guide.layoutFrame
        _ = view.layoutMarginsGuide

        let stack = UIStackView(arrangedSubviews: [child])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .fill
        stack.spacing = 8

        view.addSubview(stack)

        let scroll = UIScrollView()
        scroll.refreshControl = UIRefreshControl()

        let layout = UICollectionViewCompositionalLayout { _, environment in
            _ = environment.traitCollection.horizontalSizeClass
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1), heightDimension: .absolute(44)))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1), heightDimension: .absolute(44)),
                subitem: item, count: 1)
            let section = NSCollectionLayoutSection(group: group)
            section.visibleItemsInvalidationHandler = { items, _, _ in items.forEach { $0.alpha = 1 } }
            return section
        }
        _ = UICollectionViewCompositionalLayoutConfiguration()
        _ = UICollectionView(frame: .zero, collectionViewLayout: layout)
    }
}
SWIFT
mkdir -p "$OUT/ios5.0"
"$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios5.0 -parse-as-library -typecheck \
  "$OUT/BackportsClient.swift" > "$OUT/ios5.0/build.log" 2>&1

# Multi-target contract (iOS 5..10, armv7): at deployment target N every API is usable
# with ordinary spelling — Apple's own declaration when it is native at N, the backport
# shim when it is newer. Members NEWER than what the backport implements stay unavailable.
# Native introduction versions come from the SDK headers: constraints/preferredMaxLayoutWidth
# 6, layoutMargins + activate/deactivate/isActive 8, anchors/UILayoutGuide/UIStackView 9.
cat > "$OUT/Matrix.swift" <<'SWIFT'
import UIKit
func matrix(_ v: UIView, _ w: UIView) {
    v.addConstraint(NSLayoutConstraint(item: v, attribute: .top, relatedBy: .equal, toItem: w,
                                       attribute: .top, multiplier: 1, constant: 0))
    let label = UILabel(); label.preferredMaxLayoutWidth = 120
    _ = UIRefreshControl()
    let c = v.leadingAnchor.constraint(equalTo: w.leadingAnchor)
    c.isActive = true
    NSLayoutConstraint.activate([c]); NSLayoutConstraint.deactivate([c])
    _ = v.layoutMargins
    UITableViewController().refreshControl = UIRefreshControl()
    let traits = UITraitCollection.current
    _ = traits.hasDifferentColorAppearance(comparedTo: nil)
    traits.performAsCurrent { }
    UIActivityViewController(activityItems: [], applicationActivities: nil).completionHandler = { _, _ in }
    let stack = UIStackView(arrangedSubviews: [v]); stack.axis = .vertical
    let guide = UILayoutGuide(); v.addLayoutGuide(guide)
    _ = guide.leadingAnchor.constraint(equalTo: v.leadingAnchor)
}
SWIFT
for target in 5.0 6.0 7.0 8.0 9.0 10.0; do
  mkdir -p "$OUT/ios$target"
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -typecheck \
    "$OUT/Matrix.swift" > "$OUT/ios$target/build.log" 2>&1 \
    || { echo "FAIL: backport matrix does not compile at iOS $target" >&2; exit 1; }
done
# Native-API names must not be shadowed by an obsolete shim at a target where Apple's exists.
cat > "$OUT/NativeWins.swift" <<'SWIFT'
import UIKit
func nativeWins(_ v: UIView) { let a: NSLayoutXAxisAnchor = v.leadingAnchor; _ = a; let g: UILayoutGuide = UILayoutGuide(); _ = g }
SWIFT
for target in 9.0 10.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -typecheck \
    "$OUT/NativeWins.swift" >> "$OUT/ios$target/build.log" 2>&1 \
    || { echo "FAIL: native NSLayoutXAxisAnchor/UILayoutGuide must be the real types at iOS $target" >&2; exit 1; }
done
# UICollectionView gating: iOS 5 binds to the backport (PST*) classes and constants, every target
# from iOS 6 up binds to Apple's own UICollectionView family. Checked on the emitted object file.
cat > "$OUT/CollectionGate.swift" <<'SWIFT'
import UIKit
final class CVGate: UIViewController, UICollectionViewDataSource {
    func collectionView(_ c: UICollectionView, numberOfItemsInSection s: Int) -> Int { 1 }
    func collectionView(_ c: UICollectionView, cellForItemAt i: IndexPath) -> UICollectionViewCell { c.dequeueReusableCell(withReuseIdentifier: "x", for: i) }
    func make() -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        let c = UICollectionView(frame: .zero, collectionViewLayout: layout)
        c.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "x"); c.dataSource = self
        _ = UICollectionView.elementKindSectionHeader
        return c
    }
}
SWIFT
for target in 5.0 6.0 7.0 8.0 9.0 10.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -emit-object \
    -o "$OUT/CollectionGate-$target.o" "$OUT/CollectionGate.swift" >> "$OUT/ios$target/build.log" 2>&1 \
    || { echo "FAIL: collection client does not compile at iOS $target" >&2; exit 1; }
  REFS=$("$NM" -arch armv7 -u "$OUT/CollectionGate-$target.o" 2>/dev/null | /usr/bin/grep -E 'Collection(View|ElementKind)' || true)
  if [ "$target" = 5.0 ]; then
    echo "$REFS" | /usr/bin/grep -q '_OBJC_CLASS_\$_PSTCollectionView' || { echo 'FAIL: iOS 5 must bind UICollectionView to the PST backport' >&2; exit 1; }
    echo "$REFS" | /usr/bin/grep -q '_OBJC_CLASS_\$_UICollectionView$' && { echo 'FAIL: iOS 5 must not reference Apple UICollectionView' >&2; exit 1; }
  else
    echo "$REFS" | /usr/bin/grep -q '_OBJC_CLASS_\$_UICollectionView$' || { echo "FAIL: iOS $target must bind to Apple's UICollectionView" >&2; exit 1; }
    echo "$REFS" | /usr/bin/grep -q 'PST' && { echo "FAIL: iOS $target must not reference the PST backport" >&2; exit 1; }
  fi
done
# Newer-than-implemented members stay unavailable below their native version.
# (safeAreaLayoutGuide, iOS 11, IS implemented by the backport at every target.)
cat > "$OUT/SafeArea.swift" <<'SWIFT'
import UIKit
func safeArea(_ v: UIView, _ w: UIView) { v.topAnchor.constraint(equalTo: w.safeAreaLayoutGuide.topAnchor).isActive = true }
SWIFT
for target in 5.0 6.0 7.0 8.0 9.0 10.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -typecheck \
    "$OUT/SafeArea.swift" >> "$OUT/ios$target/build.log" 2>&1 \
    || { echo "FAIL: view.safeAreaLayoutGuide anchors must typecheck at iOS $target" >&2; exit 1; }
done
# The iOS 9 array form of +appearanceWhenContainedIn: is implemented below iOS 9 (the variadic
# Objective-C method is not importable); its trait-collection form is not, and stays gated.
cat > "$OUT/AppearanceContainment.swift" <<'SWIFT'
import UIKit
func styleBarButtons() { UIButton.appearance(whenContainedInInstancesOf: [UINavigationBar.self]).tintColor = .red }
SWIFT
cat > "$OUT/AppearanceTraitContainment.swift" <<'SWIFT'
import UIKit
func styleCompact(_ traits: UITraitCollection) { _ = UIButton.appearance(for: traits, whenContainedInInstancesOf: [UINavigationBar.self]) }
SWIFT
for target in 5.0 6.0 7.0 8.0 9.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -typecheck \
    "$OUT/AppearanceContainment.swift" >> "$OUT/ios$target/build.log" 2>&1 \
    || { echo "FAIL: appearance(whenContainedInInstancesOf:) must typecheck at iOS $target" >&2; exit 1; }
done
if "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios5.0 -parse-as-library -typecheck \
     "$OUT/AppearanceTraitContainment.swift" >> "$OUT/ios5.0/build.log" 2>&1; then
  echo 'FAIL: appearance(for:whenContainedInInstancesOf:) (iOS 9) must stay unavailable at iOS 5' >&2
  exit 1
fi
# APIs deprecated in iOS 7 or earlier are the current API on legacy targets: stock Swift makes
# them unavailable; here they are available on every slice, with no deprecation warning below
# their deprecating version and the usual warning from it on.
cat > "$OUT/LegacyDeprecated.swift" <<'SWIFT'
import UIKit
import AudioToolbox
func legacyText(_ s: NSString, _ font: UIFont) -> CGSize {
    s.draw(in: .zero, with: font)
    return s.size(with: font, constrainedTo: CGSize(width: 100, height: 100), lineBreakMode: .byWordWrapping)
}
func legacyPopover(_ c: UIViewController) { c.contentSizeForViewInPopover = .zero }
func legacyStatusBar() { UIApplication.shared.setStatusBarHidden(true, animated: false) }
func legacyAudioSession() -> OSStatus {
    var category = UInt32(kAudioSessionCategory_AmbientSound)
    return AudioSessionSetProperty(AudioSessionPropertyID(kAudioSessionProperty_AudioCategory),
                                   UInt32(MemoryLayout<UInt32>.size), &category)
}
SWIFT
for slice in armv7-apple-ios5.0 armv7-apple-ios6.0 armv7s-apple-ios7.0 arm64-apple-ios7.0; do
  mkdir -p "$OUT/deprecated-$slice"
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -parse-as-library -typecheck \
    "$OUT/LegacyDeprecated.swift" > "$OUT/deprecated-$slice/build.log" 2>&1 \
    || { echo "FAIL: APIs deprecated in iOS 7 or earlier must be available for $slice" >&2; exit 1; }
done
# (Logs can contain NUL bytes from clang's scratch-space notes: grep -a.)
grep -aq "was deprecated in iOS [67]" "$OUT/deprecated-armv7-apple-ios5.0/build.log" \
  && { echo 'FAIL: no iOS 6/7 deprecation warning expected below the deprecating version (iOS 5)' >&2; exit 1; }
[ "$(grep -ac "was deprecated in iOS 7.0" "$OUT/deprecated-arm64-apple-ios7.0/build.log")" -ge 4 ] \
  || { echo 'FAIL: iOS 7.0 deprecation warnings expected at an iOS 7 deployment target' >&2; exit 1; }

# iOS 6 renamed UITextAlignment, UILineBreakMode and UITextWritingDirection (same raw values); the
# SDK types the pre-iOS 6 UIKit API with the new names, so they are usable at iOS 5. The two
# alignments iOS 6 added stay iOS 6.
cat > "$OUT/TextEnums.swift" <<'SWIFT'
import UIKit
func textStyle(_ a: NSTextAlignment, _ b: NSLineBreakMode, _ c: NSWritingDirection) -> NSTextAlignment {
    return a == .left ? .center : .right
}
func styleLabel(_ l: UILabel) { l.textAlignment = textStyle(.left, .byTruncatingTail, .natural); l.lineBreakMode = .byTruncatingTail }
SWIFT
cat > "$OUT/TextEnumsIOS6.swift" <<'SWIFT'
import UIKit
func justify(_ l: UILabel) { l.textAlignment = .justified; l.textAlignment = .natural }
SWIFT
for target in 5.0 6.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -typecheck \
    "$OUT/TextEnums.swift" >> "$OUT/ios$target/build.log" 2>&1 \
    || { echo "FAIL: NSTextAlignment/NSLineBreakMode/NSWritingDirection must typecheck at iOS $target" >&2; exit 1; }
done
"$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios6.0 -parse-as-library -typecheck \
  "$OUT/TextEnumsIOS6.swift" >> "$OUT/ios6.0/build.log" 2>&1 \
  || { echo 'FAIL: NSTextAlignment.justified/.natural must typecheck at iOS 6' >&2; exit 1; }
mkdir -p "$OUT/ios5.0-justified"
if "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios5.0 -parse-as-library -typecheck \
     "$OUT/TextEnumsIOS6.swift" > "$OUT/ios5.0-justified/build.log" 2>&1; then
  echo 'FAIL: NSTextAlignment.justified/.natural (iOS 6) must stay unavailable at iOS 5' >&2
  exit 1
fi
[ "$(grep -c "only available in iOS 6.0 or newer" "$OUT/ios5.0-justified/build.log")" -ge 2 ] \
  || { echo 'FAIL: both iOS 6 alignments must be gated at iOS 5' >&2; exit 1; }

# A @_cdecl function and an imported C declaration of the same symbol with a different Swift
# type (BOOL is Bool on arm64, ObjCBool in the Swift definition) crashed SILGen or IRGen in 5.10.
# Both declaration orders, single file and whole module, every slice, with the SIL verifier.
mkdir -p "$OUT/cdecl"
cat > "$OUT/cdecl/Header.h" <<'H'
#import <Foundation/Foundation.h>
BOOL LegacyFlagEnabled(void);
void LegacySetFlagEnabled(BOOL enabled);
H
cat > "$OUT/cdecl/Definitions.swift" <<'SWIFT'
import Foundation
@_cdecl("LegacyFlagEnabled") func legacyFlagExport() -> ObjCBool { ObjCBool(true) }
@_cdecl("LegacySetFlagEnabled") func legacySetFlagExport(_ enabled: ObjCBool) { _ = enabled.boolValue }
SWIFT
cat > "$OUT/cdecl/Uses.swift" <<'SWIFT'
import Foundation
func legacyFlagUse() -> Bool { LegacySetFlagEnabled(true); return LegacyFlagEnabled() }
let legacyFlagPointer: @convention(c) () -> ObjCBool = legacyFlagExport
SWIFT
cat "$OUT/cdecl/Uses.swift" "$OUT/cdecl/Definitions.swift" > "$OUT/cdecl/UsesFirst.swift"
cat "$OUT/cdecl/Definitions.swift" "$OUT/cdecl/Uses.swift" | grep -v '^import' | sed '1i\
import Foundation
' > "$OUT/cdecl/DefinitionsFirst.swift"
for slice in armv7-apple-ios5.0 armv7s-apple-ios7.0 arm64-apple-ios7.0; do
  for form in UsesFirst DefinitionsFirst; do
    "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -parse-as-library -c -Xfrontend -sil-verify-all \
      -import-objc-header "$OUT/cdecl/Header.h" "$OUT/cdecl/$form.swift" -o "$OUT/cdecl/$form-$slice.o" \
      >> "$OUT/cdecl/build.log" 2>&1 \
      || { echo "FAIL: @_cdecl and imported declaration of one C symbol ($form, $slice)" >&2; exit 1; }
  done
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -parse-as-library -c -wmo -Xfrontend -sil-verify-all \
    -module-name LegacyCDecl -import-objc-header "$OUT/cdecl/Header.h" \
    "$OUT/cdecl/Uses.swift" "$OUT/cdecl/Definitions.swift" -o "$OUT/cdecl/wmo-$slice.o" \
    >> "$OUT/cdecl/build.log" 2>&1 \
    || { echo "FAIL: @_cdecl and imported declaration of one C symbol (whole module, $slice)" >&2; exit 1; }
  # Exactly one definition of each symbol.
  [ "$("$NM" "$OUT/cdecl/wmo-$slice.o" | grep -c ' T _LegacyFlagEnabled$')" = 1 ] \
    || { echo "FAIL: LegacyFlagEnabled must be defined once ($slice)" >&2; exit 1; }
done
echo 'PASS: legacy deprecated APIs, iOS 6 text enums and @_cdecl/imported C symbols'

# libdispatch handles in C/Objective-C signatures import as the Dispatch overlay classes on every
# slice, with the same Swift names (stock Swift does this through OS_dispatch_queue == DispatchQueue,
# which the legacy overlay is not). Struct fields keep the raw handle. libdispatch's own C API keeps
# its raw types (the overlay wraps it), so its Swift names are unchanged.
HERE_API=$(cd "$(dirname "$0")" && pwd -P)
mkdir -p "$OUT/dispatch-bridging"
cat > "$OUT/dispatch-bridging/Raw.h" <<'H'
#import <Foundation/Foundation.h>
struct LegacyQueueHolder { dispatch_queue_t queue; };
H
cat > "$OUT/dispatch-bridging/RawField.swift" <<'SWIFT'
import Dispatch
func holder(_ q: DispatchQueue) -> LegacyQueueHolder { LegacyQueueHolder(queue: q) }
SWIFT
for slice in armv7-apple-ios5.0 armv7s-apple-ios7.0 arm64-apple-ios7.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -c -Xfrontend -sil-verify-all \
    -import-objc-header "$HERE_API/concurrency-tests/LegacyDispatchBridging.h" \
    "$HERE_API/concurrency-tests/LegacyDispatchBridging.swift" -o "$OUT/dispatch-bridging/$slice.o" \
    >> "$OUT/dispatch-bridging/build.log" 2>&1 \
    || { echo "FAIL: dispatch handles must bridge to the Dispatch overlay classes ($slice)" >&2; exit 1; }
  if "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -typecheck -import-objc-header "$OUT/dispatch-bridging/Raw.h" \
       "$OUT/dispatch-bridging/RawField.swift" >> "$OUT/dispatch-bridging/raw-field.log" 2>&1; then
    echo "FAIL: a struct field of type dispatch_queue_t must keep the raw handle ($slice)" >&2; exit 1
  fi
  # The conversions are the overlay's, not open-coded.
  # (Saved first: under pipefail, grep -q closing the pipe early can fail nm with SIGPIPE.)
  "$NM" "$OUT/dispatch-bridging/$slice.o" > "$OUT/dispatch-bridging/$slice.nm"
  grep -q 'convertRawTo.*Queue' "$OUT/dispatch-bridging/$slice.nm" \
    || { echo "FAIL: bridging must call the overlay's conversion functions ($slice)" >&2; exit 1; }
done
echo 'PASS: libdispatch handles bridge to DispatchQueue/Group/Semaphore/Source/IO on every slice'
# Swift @objc members with dispatch handles: allowed, and declared with the libdispatch typedefs
# in the generated header, which clang accepts as Objective-C for the slice.
cat > "$OUT/dispatch-bridging/ObjCMembers.swift" <<'SWIFT'
import Foundation
import Dispatch
@objc public final class LegacySwiftQueues: NSObject {
    @objc public var queue: DispatchQueue?
    @objc public func run(on queue: DispatchQueue, group: DispatchGroup?) -> DispatchSemaphore? { return nil }
}
SWIFT
cat > "$OUT/dispatch-bridging/UseHeader.m" <<'M'
#import <Foundation/Foundation.h>
#import "LegacyQueues-Swift.h"
void LegacyUseSwiftQueues(LegacySwiftQueues *q) {
  dispatch_queue_t queue = q.queue;
  dispatch_semaphore_t s = [q runOn:queue group:NULL];
  (void)s;
}
M
CLANG_SLICE=$(xcrun -f clang 2>/dev/null || echo clang)
for slice in armv7-apple-ios5.0 armv7s-apple-ios7.0 arm64-apple-ios7.0; do
  mkdir -p "$OUT/dispatch-bridging/header-$slice"
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -parse-as-library -c -Xfrontend -sil-verify-all \
    -module-name LegacyQueues "$OUT/dispatch-bridging/ObjCMembers.swift" \
    -emit-objc-header-path "$OUT/dispatch-bridging/header-$slice/LegacyQueues-Swift.h" \
    -o "$OUT/dispatch-bridging/header-$slice/ObjCMembers.o" >> "$OUT/dispatch-bridging/header.log" 2>&1 \
    || { echo "FAIL: @objc members with dispatch handles must compile ($slice)" >&2; exit 1; }
  H="$OUT/dispatch-bridging/header-$slice/LegacyQueues-Swift.h"
  grep -q 'dispatch_queue_t _Nullable queue' "$H" && grep -q '(dispatch_semaphore_t _Nullable)runOn:(dispatch_queue_t _Nonnull)queue group:(dispatch_group_t _Nullable)group' "$H" \
    || { echo "FAIL: the generated header must declare dispatch handles with their typedefs ($slice)" >&2; exit 1; }
  "$CLANG_SLICE" -target $slice -isysroot "$SDK" -fsyntax-only -fmodules -I "$OUT/dispatch-bridging/header-$slice" \
    "$OUT/dispatch-bridging/UseHeader.m" >> "$OUT/dispatch-bridging/header.log" 2>&1 \
    || { echo "FAIL: the generated header must compile as Objective-C ($slice)" >&2; exit 1; }
done
echo 'PASS: Swift @objc members with dispatch handles, declared as dispatch_*_t in the generated header'
# libdispatch's C calls are replaced by the overlay's methods, with stock Swift's diagnostics.
printf 'import Dispatch\nfunc legacySync(_ q: DispatchQueue) { dispatch_sync(q) { } }\n' > "$OUT/dispatch-bridging/RawSync.swift"
for slice in armv7-apple-ios5.0 arm64-apple-ios7.0; do
  "$TC/usr/bin/swiftc" "${COMMON[@]}" -target $slice -typecheck "$OUT/dispatch-bridging/RawSync.swift" \
    > "$OUT/dispatch-bridging/raw-sync-$slice.log" 2>&1 && { echo "FAIL: dispatch_sync must be unavailable ($slice)" >&2; exit 1; }
  grep -aq "'dispatch_sync' has been replaced by instance method 'DispatchQueue.sync(execute:)'" \
    "$OUT/dispatch-bridging/raw-sync-$slice.log" \
    || { echo "FAIL: dispatch_sync must point at DispatchQueue.sync(execute:) as in stock Swift ($slice)" >&2; exit 1; }
done

cat > "$OUT/LaterFamily.swift" <<'SWIFT'
import UIKit
func useLaterFamily(_ v: UIView) { _ = v.keyboardLayoutGuide }
SWIFT
for target in 6.0 9.0; do
  if "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios$target -parse-as-library -typecheck \
       "$OUT/LaterFamily.swift" >> "$OUT/ios$target/build.log" 2>&1; then
    echo "FAIL: keyboardLayoutGuide (iOS 15) must stay unavailable at iOS $target" >&2
    exit 1
  fi
done

# A member introduced after the backported family floor stays unavailable at iOS 5.
mkdir -p "$OUT/ios5.0-negative"
cat > "$OUT/LaterMember.swift" <<'SWIFT'
import UIKit
func useLaterMember(_ stack: UIStackView, _ view: UIView) {
    stack.setCustomSpacing(8, after: view)
}
SWIFT
if "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios5.0 -parse-as-library -typecheck \
     "$OUT/LaterMember.swift" > "$OUT/ios5.0-negative/build.log" 2>&1; then
  echo 'FAIL: UIStackView.setCustomSpacing(after:) (iOS 11) must stay unavailable at a backported iOS 5 floor' >&2
  exit 1
fi
# The user excluded visual effects: they must stay natively unavailable.
mkdir -p "$OUT/ios5.0-excluded"
cat > "$OUT/ExcludedFamily.swift" <<'SWIFT'
import UIKit
func useVisualEffect() { _ = UIVisualEffectView(effect: UIBlurEffect(style: .light)) }
SWIFT
if "$TC/usr/bin/swiftc" "${COMMON[@]}" -target armv7-apple-ios5.0 -parse-as-library -typecheck \
     "$OUT/ExcludedFamily.swift" > "$OUT/ios5.0-excluded/build.log" 2>&1; then
  echo 'FAIL: UIVisualEffectView must stay unavailable (excluded from the backport set)' >&2
  exit 1
fi
echo 'PASS: UIKit backports usable at every armv7 target iOS 5..10 (native where available, shimmed below), later members gated'
