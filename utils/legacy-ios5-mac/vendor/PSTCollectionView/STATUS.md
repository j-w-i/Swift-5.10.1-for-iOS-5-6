# Status

These sources are the collection view of the iOS 5 toolchain profile. `build-collection-runtime.sh` compiles
every `*.m` in this directory for armv7, and `link-overlay-stage.sh` force-loads the resulting archive into
`libswiftUIKit.dylib`. An app built with deployment target iOS 5 uses these classes under UIKit's names on every
OS it runs on; a target of iOS 6 or later uses Apple's classes, with the gaps filled by
`../UIKitBackports/Runtime/UICCollectionViewDisplay.m`. See `README.md` for the integration and
`../../COLLECTION-VIEW-LOG.md` for measurements and their history.

`SNAPSHOT.json` describes the files as imported from UIKitCompatKit. No build or check compares the present files
with it.

## What is implemented

* The whole iOS 6 API that the iOS 15 SDK declares for these classes, including the editing menu
  (`collectionView:shouldShowMenuForItemAtIndexPath:` and its companions).
* iOS 7: `setCollectionViewLayout:animated:completion:`, the layout transition hooks,
  `targetContentOffsetForProposedContentOffset:`, attributes' `transform` and `bounds`,
  invalidation contexts (applied when the app invalidates; not requested for bounds changes).
* iOS 8: `estimatedItemSize` and preferred attributes, `willDisplay` callbacks, item-level invalidation contexts.
* iOS 9: pinned section headers and footers, supplementary view accessors.
* iOS 10: prefetching, `UICollectionViewFlowLayoutAutomaticSize`.

Which of these Swift code may use without an availability check is decided by the compiler's importer
(`legacyUIKitDeclarationCeiling` in `lib/ClangImporter/ImportDecl.cpp`), not here.

## What is not

* Interactive reordering (iOS 9), interactive layout transitions and `UICollectionViewTransitionLayout` (iOS 7),
  `useLayoutToLayoutNavigationTransitions`, `remembersLastFocusedIndexPath`, `invalidationContextForBoundsChange:`
  and the `indexPathsToInsert/DeleteFor...` hooks. An app built for iOS 5 that reaches one of these behind
  `#available` on a newer OS gets an unrecognised selector, because it still runs on these classes there.
* Animated bounds changes do not call `prepareForAnimatedBoundsChange:`/`finalizeAnimatedBoundsChange`.
* Drag and drop, focus, self-sizing headers, and everything from iOS 11 on, except the separate
  compositional layout in `../CompositionalLayout`.

## How it is tested

`tests/run-host-tests.sh` runs the update, selection, registration and layout-change logic on any machine with an
Objective-C compiler, against a stand-in for UIKit. The other scripts in `tests/` compare with UIKit in an iOS
simulator or on a device; see `tests/README.md`.
