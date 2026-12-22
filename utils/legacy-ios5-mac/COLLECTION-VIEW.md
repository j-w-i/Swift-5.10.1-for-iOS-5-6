# Collection views on iOS 5 to 9

`import UIKit` exposes collection views under their ordinary UIKit names in legacy iOS 5 device builds. No PST
import, package dependency, bridging header, collection-specific include path or project linker setting is required.

There are two routes, chosen at compile time by the deployment target:

* **iOS 5 target**: the vendored PSTCollectionView implementation, built into `libswiftUIKit`. A binary built this
  way uses it on every OS version.
* **iOS 6+ target**: Apple's `UICollectionView`. `UICCollectionViewDisplay.m` adds the iOS 8 to 10 API that older
  systems lack, and only where it is absent.

The measurements, reverted experiments and corrections behind this page are in
[COLLECTION-VIEW-LOG.md](COLLECTION-VIEW-LOG.md). [SELF-SIZING-VALID-RANGE-PLAN.md](SELF-SIZING-VALID-RANGE-PLAN.md)
is the design note for lazy self-sizing layout, which is implemented and tested but not in the live path.

## Later API available on both routes

* `collectionView(_:willDisplay:forItemAt:)` and its supplementary counterpart (iOS 8).
* `visibleSupplementaryViews(ofKind:)`, `indexPathsForVisibleSupplementaryElements(ofKind:)` (iOS 9).
* `UICollectionViewDataSourcePrefetching`, `prefetchDataSource` (iOS 10).
* Self-sizing: `estimatedItemSize`, `preferredLayoutAttributesFitting(_:)`, `systemLayoutSizeFitting` priorities,
  `automaticSize`.
* Invalidation contexts, including the flow layout subclass.

## Verified state (November 2026)

Differential reference: the iOS 27 simulator, 8 layout shapes x 4 steps x 2 (as laid out, and settled).

* Display order matches native: no cell is displayed before it has been fitted.
* Visible cell frames: 0 of 420 differ. Fitted items agree in 64 of 64 steps.
* Content size: 62 of 64 steps agree. In the other two native reports placeholder attributes for a section it has
  not laid out, where PST reports a real layout.
* iPod touch 5 (iOS 6.1.3), both engines in one process, median of 9: PST takes 0.08 to 1.00 of the time of Apple's
  route over 21 scenarios. iPod touch 3 (iOS 5.1.1), 5,000 items, no size delegate: 149.0 ms cold, 16.8 ms scroll,
  148.6 ms reload.
* iPhone 6 (iOS 10.3.3): with the hook runtime loaded, every modern entry point is still Apple's own.

Later source changes need their own device runs before these numbers are quoted for them.

## Reproducing it

Run from `utils/legacy-ios5-mac` on a Mac. `SIM` is a simulator UDID.

| Claim | Command |
| --- | --- |
| Collection gates | `vendor/PSTCollectionView/tests/run-*.sh SIM` (one gate per file) |
| Display order | `vendor/PSTCollectionView/tests/run-selfsizing-display-lifecycle-test.sh SIM --gate` |
| Geometry against iOS 27 | `vendor/PSTCollectionView/tests/run-selfsizing-layouts-test.sh SIM "" --gate --fit-parity` |
| Apple route on iOS 6 | `vendor/UIKitBackports/Tests/run-apple-route-ios6-device.sh 2227` |
| PST route on iOS 5 | build `tests/selfsizing-scaling.m` with `-DTEST_PST=1 -DDEVICE_APP=1` and install it |
| Native route on iOS 10 | `vendor/UIKitBackports/Tests/run-native-route-ios10-device.sh 2226` (`DEVICE_PASSWORD`) |
| PST against native, paired | `vendor/PSTCollectionView/tests/paired-device-bench` |

Devices must be awake: the launcher returns 3 or 6 for a locked device, which looks like a crash but is not.

## Compiler and runtime

The Clang importer constructs an in-memory UIKit header overlay when the actual
Clang target is an iOS 5 device and `-enable-legacy-ios5-runtime` is enabled.
It retains UIKit as the owning module and adapts collection-view runtime names
and iOS 6 availability for the backport. SDK declarations retain their original
source spelling; a generated declaration resource at
`legacy-collection/Headers/UIKitLegacyCollection.h` supports older SDKs without
collection declarations. The selected SDK is never edited. Missing resources
cause an import error, not a silent fallback to unavailable iOS 6 APIs.

The declarations expose the public UIKit spellings while referring directly to
the backport's Objective-C classes, preserving their actual inheritance hierarchy.
The implementation is compiled from the vendored MIT-licensed PSTCollectionView
sources and included inside the rebuilt `libswiftUIKit.dylib`. Only the internal
overlay build uses an archive force-load; applications do not link a separate
collection archive.

Selection is at compile time: an iOS 5 deployment target uses PST, including when
that binary runs on a newer OS. Compiling for an iOS 6 or newer target leaves the
SDK declarations and native class references unchanged. This intentionally avoids
upstream's dynamically reparented PSUI wrappers: their sibling wrapper classes
do not preserve the UIKit inheritance graph for Swift casts. Native UIKit classes
are never replaced.

This supplies the backported collection-view API, not every collection-view API
added by later iOS releases. Modern APIs still require their own availability
checks or backports. Compiler integration cannot turn an unimplemented API into
an implementation or guarantee absence of runtime errors.

## Rebuilding and checking

The `overlays` stage of `build-all.sh` builds the vendored Objective-C sources,
generates the compiler declaration resource and rebuilds the Swift overlays.
The `assemble` stage verifies the resource and collection runtime symbols.
The source snapshot, license and generated declaration header are hash-bound
into qualification alongside the compiler and UIKit runtime.

`check-collection-api.sh TOOLCHAIN SDK NEW_OUTPUT` compiles unchanged UIKit code
and a second consuming module, covering subclassing, protocols, construction,
registration, dequeue, scroll-position options and scroll-direction enums. It
checks that iOS 5 references are defined by the toolchain UIKit runtime and that
iOS 6 references remain native. `qualify-ios5.sh` runs this check automatically.

## ARM/Thumb startup validation

An iOS 5 device run of the first integrated build crashed in
`PSTInstallIndexPathAdditions`: its constructor pointer had no Thumb bit even
though its symbol/code was Thumb. Both PST constructor entries were affected.
A second device run then trapped entering a Foundation protocol witness: the
data table held an even pointer to Thumb code. The root cause is in LLVM's ARM
Mach-O writer, which emits the Thumb bit into `.word`/`MOVW`/`MOVT` addends only
for external symbols; local Thumb functions lose it, and the older linker cannot
recover it. Every trap is therefore an *address-taken* local Thumb function.

The pipeline now compiles all code it builds for legacy iOS 5 in ARM mode:
the collection runtime, the seven Swift overlays, their native Objective-C
sources, and application/package code (the compiler requests ARM mode from the
Clang invocation that supplies IRGen's target features). Native iOS 6+ builds
remain Thumb and unchanged. No binary pointers are patched.

Assembly and qualification audit the linked images: `check-macho-initializers.py`
verifies constructor entries, and `check-thumb-pointers.py` rejects any absolute
data pointer that reaches a Thumb function without the interworking bit. The
audits are targeted detectors for this linker defect, not exhaustive proofs;
ARM mode is the primary guarantee.

Static compilation and linkage are not device-execution proof. Test on a real
iOS 5 device and on iOS 6 before claiming runtime qualification; the profile's
`deviceExecution` remains `pending` until separately observed.
