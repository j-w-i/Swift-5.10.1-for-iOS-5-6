# Legacy iOS 5 compositional-layout runtime

Source-built implementation of the iOS 13 compositional-layout API
(`UICollectionViewCompositionalLayout` and the `NSCollectionLayout*` family) for
the legacy iOS 5 toolchain. It is the runtime half of the importer mapping: the
Clang importer exposes the public UIKit declarations and renames them to the
`IBP*` Objective-C identities built here, exactly as it already does for
`PSTCollectionView`.

## Build

```
bash utils/legacy-ios5-mac/build-compositional-layout.sh SDK CLANG AR OUT
```

- armv7-apple-ios5.0, `-marm` (mandatory: the pinned older linker loses ARM/Thumb
  interworking bits on local relocations), ARC + blocks, `-O2 -g0`, deterministic
  archive (`ZERO_AR_DATE=1`, `-ffile-prefix-map`), no network.
- `OUT` must not exist; the directory itself is the atomic claim. Logs, objects,
  the staged sources, the private SDK declaration overlay, the mapping contract
  and a hash manifest are retained under `OUT`.
- Outputs: `libswiftLegacyCompositionalLayout.a` (link it with the PST archive
  and force-load both for a 5.x deployment target) and
  `legacy-compositional-layout/` (mapping contract, licence, snapshot, notices,
  this file).

`test-compositional-layout.sh` rebuilds twice, compares the archives and the
mapping contract, audits every symbol and class hierarchy, rejects a public-named
runtime class, and (when given the CRT archive and the PST archive) performs the
integrated link and initializer/Thumb-pointer audits.

## Pipeline integration

`build-all.sh` builds this package next to the collection runtime, and
`link-overlay-stage.sh` force-loads the archive into the UIKit overlay for a 5.x
deployment target.

The compiler side consumes
`compositional-layout-runtime/legacy-compositional-layout/compositional-layout-mapping.json`
(or the same table duplicated in the importer) to map the public SDK
declarations; no declaration resource header is shipped, because the SDK of
record (Xcode 13.4.1 / iPhoneOS15.5) already declares the whole iOS 13 family and
the importer overrides that header in place exactly like the collection mapping.
For an SDK older than iOS 13 there is no fallback declaration resource: that path
is out of scope and must stay unavailable rather than silently absent.

## Behaviour

The rules come from the comments in the SDK's `UICollectionViewCompositionalLayout.h`.
`tests/LayoutBehaviorTests.m` pins them with exact frames;
`tests/PSTIntegration/PSTIntegrationTests.m` runs the layout on the vendored
PSTCollectionView through scrolling, updates and size changes.

- Groups: subitems repeat until the group is full, `count:` groups make equal slots,
  both inside the group's `contentInsets`. The first item is always placed, even if it
  is larger than the group. `interItemSpacing` applies between items and nested groups
  alike; flexible spacing is a minimum plus an equal share of what is left. Edge spacing
  works along and across the group and around the section's group itself.
- Along the scroll axis a section is: header, leading inset, groups, trailing inset,
  footer. `interSectionSpacing` is only between sections. The configuration's
  `boundarySupplementaryItems` surround all sections.
- Pinned items are positioned while attributes are queried, so scrolling does not
  prepare the layout again. They stay inside their section and below `contentInset`.
- `visibleItemsInvalidationHandler` runs once per layout pass, for an orthogonal section
  in the coordinates of its own scroll view.
- Items and boundary items with an estimated dimension are measured when they first
  become visible: by their own `preferredLayoutAttributesFittingAttributes:`, else, without
  constraints, by their own `sizeThatFits:`, else by Auto Layout with any dimension that is
  not estimated kept fixed. The rest of the group, the section and later sections move.
- An orthogonal section is an embedded collection view. It keeps its scroll position when
  the layout is prepared again. The app's delegate gets its cell callbacks (with the
  embedded view as the collection view) but no scroll callbacks.

## Recorded limitations

- No device execution has been observed. The archive and link are static evidence, and
  the behaviour and integration tests run on a host with a stand-in for UIKit.
- `NSCollectionLayoutGroup.visualDescription` is an empty stub: the native format is not
  documented.
- `supplementaryItems` of a group are stored but not laid out; the index paths UIKit
  gives them are not known here.
- Measured sizes last until the layout is prepared again. After an update or an
  invalidation, elements above the visible ones are back at their estimates, so a scrolled
  list whose estimates are off shows other items at the same offset.
- An item's measured width does not change how many items fit in its group; the group
  was filled with the estimates.
- Cells of an orthogonal section belong to the embedded view: `cellForItemAtIndexPath:`,
  `indexPathsForVisibleItems` and scrolling to an item on the outer view do not reach them,
  and `visibleItemsInvalidationHandler` does not list that section's boundary items.
- Leading is always left; right-to-left layouts are not mirrored.
- Not settled by the header, so chosen here: the configuration's items use index path
  {0, 0}; a section without items still has its insets and boundary items, unless the
  provider returned nil; a partly filled group that stacks along the scroll axis ends at
  its last item; an estimated group is as large as its contents; `itemAnchor` offsets
  are ignored.
- The internal per-item `NSUUID` identifier is nil below iOS 6; it only affects
  debug descriptions.

## Deviations from upstream

`patches/0001-legacy-ios5-runtime.patch`

1. **No native delegation.** Upstream's factories return the *native* iOS 13
   objects when `@available(iOS 13, *)`. A binary compiled for iOS 5 uses the
   PST graph at runtime even on newer OS versions, so mixing native layouts and
   attributes into PSTCollectionView crashes. The patch always constructs the
   backport's own objects. Native classes are never allocated, replaced,
   mutated or subclassed by name.
2. **Decoration item inheritance.** iOS 13's `NSCollectionLayoutDecorationItem`
   is declared as a subclass of `NSCollectionLayoutItem`. Upstream's pre-13
   fallback class is `NSObject`-rooted because it was only ever used through
   `@compatibility_alias`. The class is reparented so the public declaration's
   inheritance graph and casts are real.

`patches/0002-native-layout-semantics.patch`

3. **Solver and layout rewritten** to the behaviour above. Upstream ignored the
   configuration's boundary items and boundary offsets, lost pinned headers once their
   own position scrolled away, never called the visible-items handler, never told the
   scroll view about measured sizes, drifted when group paging with spacing, and crashed
   or looped forever on items larger than their group or of zero size. It also replaced
   the collection view's delegate with the layout, which UIKit never does.
4. **Copies.** Items, supplementary items, boundary items and anchors copy all their
   properties and keep their class.

## Implemented / not implemented

Implemented: all 14 public classes and the three protocols at their iOS 13.0 member set,
the struct/inline/enum helpers, `NSDirectionalEdgeInsetsZero`, the string functions and
the `NSValue`/`NSCoder` forms of `NSDirectionalEdgeInsets` (added only where UIKit lacks
them), except for the limitations above.

Not implemented (the importer must keep these unavailable for a legacy iOS 5 target):
`NSCollectionLayoutGroup.visualDescription` and every declaration introduced after iOS
13.0. See `legacy-compositional-layout/compositional-layout-mapping.json` for the
machine-readable list.

## Verification status

Compilation, deterministic archive, symbol/class-hierarchy verification and an
integrated link probe (with the PST archive and the toolchain's compiler-rt
archive) are covered by `test-compositional-layout.sh`; so are the behaviour tests when
`HOST_OBJC_CC` names a host compiler. No iOS 5 device execution has been
observed, so runtime qualification remains pending. The project must be built
with the same SDK used for qualification; the build script fails closed if the
SDK lacks the collection declarations it must map.
