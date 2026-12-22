# UIScene lifecycle backport (iOS 5 – 12)

Compile time: the iOS 13 scene declarations (and the iOS 14/15 members the runtime implements) are
lowered to the deployment target only below iOS 13 (`lib/ClangImporter/ImportDecl.cpp`,
`ClangIncludePaths.cpp`). The classes are runtime-only foreign classes resolved by name; notification
and role constants bind to `SwiftLegacy…` copies. `NSUserActivity` (iOS 8) is supplied the same way.

Run time: `vendor/UIKitBackports/Runtime/UICSceneLifecycle.m` registers each class **only when UIKit lacks
it** and drives launch / foreground / background / URL / user-activity delivery from the
`UIApplicationSceneManifest` in Info.plist. On iOS 13+ nothing is registered or driven.

## Verified (oracle = iOS 27 simulator UIKit)
* Final-build gate: iPod (iOS 5.1.1) launch → activate → resign → background → foreground → activate yields an event sequence
  (delegate callbacks + scene/application notifications) IDENTICAL to the simulator's, 20 of 20 events. Evidence: `evidence/native-final.txt`, `evidence/ipod-final.txt`.
* Lifecycle + notification order: launch, activate, resign, background, foreground — event names match.
* Descriptions/equality/copy/secure coding of UISceneConfiguration and UISceneActivationConditions.
* Public method surface of the scene classes (private Apple-only methods are not replicated).
* iPod touch 3 (iOS 5.1.1, armv7): full launch + background/foreground + URL delivery.
* iPhone 6 (iOS 10.3.3, arm64): launch, resign, background, foreground, activate, and URL delivery on return.
* Scene-request errors (`UISceneErrorDomain` code 0, "does not support multiple scenes"), `supportsMultipleScenes`, defaults of
  `activationConditions`/`userInfo`/`stateRestorationActivity` match the simulator (iPod).
* Layout gates (native-parity, direct stack, first-use) and the TestingAPIs device run pass with this build.

## Host tests
`vendor/UIKitBackports/Tests/run-runtime-host-tests.sh` runs the scene and trait runtime against a small UIKit stand-in. It covers,
without a device or Apple's UIKit: scenes configured only by `application:configurationForConnectingSceneSession:options:` (no
`UISceneConfigurations` in the manifest), `UISceneConfiguration.storyboard`, weak `NSUserActivity.delegate`, `UISceneSession` coding with
`userInfo`, and an application delegate replaced by an instance of a subclass.

## Known differences / not verified
* `windowScene(_:didUpdateCoordinateSpace:interfaceOrientation:traitCollection:)` is delivered on orientation change
  (verified: iPod 5.1.1 via a runtime-added method; iPhone 6 at an iOS 10 deployment, with real `UITraitCollection`).
  Below an iOS 8 deployment the method cannot be declared in Swift (needs `UITraitCollection`); an Objective-C or
  runtime-added implementation works. Native fires it repeatedly during launch; the backport fires only on a real
  orientation change, so launch-time call counts differ.
* armv7s: built, not run.
* The simulator's URL-while-backgrounded run did not reach the probe, so URL ordering around activation is unverified against it.
* Verified (iPhone 6): shortcut items reach `windowScene(_:performActionForShortcutItem:completionHandler:)` and the completion handler runs;
  user-activity (`willContinue`) routes to the scene delegate (iPod + iPhone 6). Shortcut items do not exist on iOS 5 (class absent).
* State restoration: `stateRestorationActivityForScene:` is requested twice before `sceneDidEnterBackground:` and
  `restoreInteractionState…` is delivered on every foreground entry, in the native order (iPod).
* Not exercised: sceneDidDisconnect (the simulator did not send it either when the app was killed), storyboard scene windows (NOT verified: the Kit's Xcode 13.4.1/27 `ibtool` only emits the modern compiled-storyboard layout, which iOS 5's
  `UIStoryboard` rejects — "no valid compiled storyboard" — so a storyboard scene app cannot be built for iOS 5 here; the runtime loads the
  storyboard if present and survives a failed load with an empty window),
  requestSceneSession* calls, multiple scenes (always reports unsupported, as an iPhone does natively).
* Probe apps were installed as system apps (/Applications) on jailbroken devices, not as sandboxed user apps.

## UITraitCollection (iOS 8) — `Runtime/UICTraitCollection.m`
Registered only when UIKit lacks the class (iOS < 8). Oracle: iOS 27 simulator.
* Verified on the iPod (iOS 5.1.1): unspecified defaults, per-trait factories, later-wins merge, `containsTraitsInCollection:`,
  equality/hash/copy, descriptions, secure coding round trip, enum values, screen/window/view-controller/subview/child-override
  resolution (iPhone/iPod: compact width, regular height portrait, compact height landscape), override readback, and
  `traitCollectionDidChange:` on rotation (controller + view).
* `currentTraitCollection` (per thread), `performAsCurrentTraitCollection:` and `hasDifferentColorAppearanceComparedToTraitCollection:`
  (the five traits UIKit's header lists) are implemented from the header's description and are also added to Apple's class on
  iOS 8–12. Run on the host only. The importer still keeps them unavailable in Swift; Objective-C can call them.
* Not replicated: dynamic colours, image configuration, `traitCollectionWithTraits:`/`ByModifyingTraits:` (iOS 17, absent from the
  SDKs used here), and Apple's private traits (image dynamic range, HDR headroom, scene capture).
* On rotation `traitCollectionDidChange:` also reaches presented view controllers. Run on the host only.
* iOS 8 and 9 also lack `forceTouchCapability` (iOS 9), `layoutDirection`, `displayGamut` and `preferredContentSizeCategory` (iOS 10);
  the runtime adds those the same way as the accessors below. Run on the host only.
* iPhone 6 (iOS 10.3.3): Apple's real class is used. It lacks the newer accessors (`userInterfaceStyle`, `accessibilityContrast`,
  `userInterfaceLevel`, `legibilityWeight`, `activeAppearance`), which the runtime adds as "unspecified"; without that, reading them
  from a binary built against the newer SDK raised unrecognized selector and aborted the app at launch (fixed, verified). Merge,
  containment, equality, coding and override behaviour match; description text is iOS 10's own format, and a detached view controller
  reports empty traits there where iOS 27 reports screen traits.
* iPhone 6 (arm64) final build: launch/resign/background/foreground/activate event sequence IDENTICAL to the simulator (20/20).
* armv7s: the scene/trait runtime is compiled and linked into the armv7s `libswiftUIKit`, but an armv7s *Swift* app does not run
  at all on the iPhone 6 — even a hello-world with no scene code SIGSEGVs in `libswiftCore`/`libswiftFoundation` during startup (pre-existing,
  independent of this work; not investigated). So armv7s scene behaviour is unverified.
* Not run on armv7s (see above). Screen values come from the device (scale 1, sRGB on the iPod), so they differ from the simulator's.

## Compile-time drop-out (verified from emitted IR)
Scene / trait class references are runtime lookups (`objc_lookUpClass`) only while the deployment target predates the OS
that ships the class (scene classes < 13, `UITraitCollection` < 8). At or above that deployment the compiler links the SDK's own
class directly (`OBJC_CLASS_$_UIWindowScene` at 13.0, `OBJC_CLASS_$_UITraitCollection` at 8.0 and 10.0). Before this check the
trait/scene classes were runtime-only at every deployment — a bug, now fixed.

## Deferred: armv7s
Decision (user): armv7s work is deferred. armv7s devices run the armv7 slice, so scene/trait support reaches them through armv7.
Known, not fixed: an armv7s *Swift* app SIGSEGVs at startup on an iPhone 6 (any app, no scene code), in
`cacheCanonicalSpecializedMetadata` reached from `swift_getCanonicalPrespecializedGenericMetadata` on the first `Dictionary` bridge.
armv7 and arm64 are unaffected. Lead to try later: build the armv7s stdlib with `SWIFT_STDLIB_ENABLE_PRESPECIALIZATION=OFF`
(`build-ios-stdlib510.sh`, per-arch setting; the cache is currently ON for all three). Untested.
