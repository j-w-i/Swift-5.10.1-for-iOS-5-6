# Device and Mac checks still open (December 2026 parity work)

These changes were written and tested on Linux: host tests with GNUstep and UIKit stand-ins, the compiler tests, and a
compile of all seven overlays for armv7, armv7s and arm64. Nothing here has been linked with `ld64`, or run on a
device or in Apple's simulator. Remove an item once it has passed.

## On the Mac

1. Rebuild: clear the `swift-510`, `overlays`, `multiarch`, `assemble`, `sanitize` and `qualify-ios5` stamps and run
   `build-all.sh`. Rebuild the Foundation overlay and runtime together; the overlay calls new runtime selectors.
2. `vendor/UIKitBackports/Tests`: `run-native-parity.sh`, `run-direct-stack-tests.sh`, `run-direct-update-test.sh`,
   `run-simulator-hook-test.sh`, `run-simulator-chat-test.sh`, `run-cell-scroll-bench.sh` (same frame checksum, similar
   time per frame).
3. `vendor/PSTCollectionView/tests/run-*.sh`, starting with batch insertion, animated deletion and the layouts gate.
4. `test-compositional-layout.sh` with `CRT_ARCHIVE` and `PST_ARCHIVE` set (the archive has a new `+load` method).
5. `vendor/FoundationBackports/Tests` (`CoreParity.m`, `CoreForwarding.m`) and the hash table's `differential.m`.

## On iOS 5.1.1, most important first

1. **Speed**: scroll a long chat and the Friends list, then push and pop a constraint-heavy screen. Compare with the
   previous build (about 13 fps on that list) and watch for a hitch when the screen is freed.
2. **View order**: call `addSubview` again on a view already in that superview. Its constraints must survive; the removal
   of constraints assumes iOS 5 does not send `willRemoveSubview:` there.
3. **Collection updates**: in one `performBatchUpdates`, change the data and `itemSize`, insert, delete and move items and a
   section. Then hold a cell for a second and drag: it must still scroll when the delegate allows no menu.
4. **Stack views**: nested centre-aligned rows that are hidden and shown, and a self-sizing cell with several stacks.
5. **Refresh control**: pull, release, end; then pop the screen while it is refreshing.
6. **Networking**: `concurrency-tests/FoundationAsync.swift` (also on iOS 7 or later), and over HTTPS accept a redirect,
   refuse one, and answer a server-trust challenge.
7. **Dispatch**: a `DispatchWorkItem` debounce, `wait` and `notify`, and `concurrentPerform`.

Elsewhere: the scene lifecycle order comparison on iOS 5.1.1 and 10.3.3, `UIActivityViewController` on iOS 6 or 7, a
paging carousel reloaded with fewer items, and `UIAction`/`UIMenu` on iOS 13 or later.

## Behaviour that changes for existing apps

* Loops over `URL.lines` and `.bytes` need `for try await`; `.lines` skips empty lines, as Apple's does.
* `NotificationCenter.notifications(named:)` returns `NotificationCenter.Notifications`, not an `AsyncStream`.
* `removeArrangedSubview` always leaves the view in `subviews`; call `removeFromSuperview` to remove it.
* Removing a view drops the constraints its former ancestors held on it.
* A collection view section whose item count changed without a matching update raises.
* On iOS 5 to 7, `URLComponents` escapes a `:` in `host`: set `port` instead of `host = "name:port"`.
