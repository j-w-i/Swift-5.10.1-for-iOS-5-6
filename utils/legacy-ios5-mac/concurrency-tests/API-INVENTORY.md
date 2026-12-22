# Concurrency-adjacent Foundation API inventory

This is an implementation inventory, **not** a claim that every SDK API is backported. Concurrency support does not automatically make newer Foundation or UIKit classes available. Keep availability diagnostics enabled in projects.

## Implemented

The declarations follow the Foundation module interface of the iOS 15 SDK, so client source is the same as with Apple's Foundation.

**Not yet run on a device in this form.** The adapters were rewritten after the 57/57 device and simulator runs recorded in `evidence/`, which tested an earlier, buffered version. The sequences pass on Linux (`run-async-sequence-tests.sh`), the transport passes on Linux against GNUstep (`vendor/FoundationBackports/Networking/run-host-tests.sh`), and the Objective-C glue between them has only been compiled. Rerun `FoundationAsync.swift` on devices.

| API | Implementation | Differences from Apple |
| --- | --- | --- |
| `URLSession.data(for:delegate:)`, `data(from:delegate:)`, `upload(for:from:delegate:)`, `upload(for:fromFile:delegate:)`, `download(for:delegate:)`, `download(from:delegate:)` | Checked continuation around a completion-handler task; cancellation throws `URLError.cancelled` | The delegate is asked about redirects, authentication and upload progress before the session's delegate. Metrics and other later callbacks do not exist. |
| `URLSession.bytes(for:delegate:)`, `bytes(from:delegate:)`, `URLSession.AsyncBytes` | Streams from the transport; returns when the response arrives; `task` is available | No back-pressure: a slow reader lets the body accumulate in memory. Releasing the sequence and its iterators cancels the task. |
| `URL.resourceBytes`, `URL.lines` | Synchronous properties. Files are read in 16 KB blocks on a dispatch worker, other URLs through `URLSession.shared` | An HTTP error status is not an error; its body is delivered. |
| `FileHandle.bytes` | Synchronous property, read in blocks as consumed; cancellation interrupts a blocked read | None known. |
| `lines`, `characters`, `unicodeScalars` on any async sequence of bytes | Incremental UTF-8 decoding. Lines end at LF, CR, CRLF, VT, FF, U+0085, U+2028 and U+2029; **empty lines are dropped**, as in Apple's implementation | Grouping of malformed UTF-8 may differ. |
| `NotificationCenter.notifications(named:object:)` | `Notifications` observes from its creation until the reading task is cancelled or the sequence and its iterators are released, for example by `break` | Unbounded buffer; Apple's limit is not documented. |
| URL path-component / extension helpers | Existing NSURL operations | |
| Top-level JSONDecoder fragments | JSONSerialization `.allowFragments` | |

Beyond Apple's iOS 15 interface, `data`, `upload(for:from:)` and `download` also exist without the `delegate` parameter, because clients of the earlier overlay may use `data(for:)` as a protocol requirement.

Source written for the earlier overlay needs two changes, which are the ones Apple's Foundation needs too: loops over `lines` and `bytes` are now `for try await`, and `_LegacyAsyncBytes`, `_LegacyAsyncLines` and `AsyncStream<Notification>` as declared types become `URLSession.AsyncBytes` or `FileHandle.AsyncBytes`, `AsyncLineSequence<URL.AsyncBytes>` and `NotificationCenter.Notifications`. `try await url.lines` still compiles with a warning.

The callback API underneath is the source-built URLSession backport: NSURLConnection when URLSession is absent, the native session otherwise. The overlay reaches its streaming and per-task delegate entry points by selector, so both must come from the same build.

## High-value next work (not implemented)

1. `download(resumeFrom:)`: NSURLConnection has no resume data.
2. Back-pressure for `URLSession.bytes`: the connection cannot be paused on iOS 5; on iOS 7 and later the native task could be suspended.
3. The `delegate` property of `URLSessionTask`, which needs an importer entry.
4. **Sendable audits**: inspect Foundation value types (Data, URL, URLRequest, Date, UUID, IndexPath) and UIKit objects separately. Do not blanket-mark reference types or UIImage as Sendable merely to suppress diagnostics. Protect mutable storage before adding unchecked conformances.
5. **UIKit callback adapters**: `UIApplication.open` async form and image preparation APIs. These need actual runtime fallbacks, main-thread tests, and API-specific semantics; they are not supplied simply by enabling concurrency.
6. **Foundation classes still gated by their actual runtime**: Progress (iOS 7), DateInterval/Measurement and Unit families (iOS 10), and ProcessInfo activity APIs. Existing overlay declarations do not establish iOS 5 implementations. Preserve their availability until those classes/selectors have real implementations and tests.
7. **Modern formatting**: FormatStyle, ParseStrategy, newer Date/Duration formatting, and newer attributed-string APIs require additional libraries/implementations; no parity is claimed here.

## UIKit startup follow-up

The user's unchanged photo-app source calls `UIColor.systemBackground`. On iOS 5 this compiled call
reached a missing `systemBackgroundColor` selector and raised an Objective-C exception before async
networking started. The UIKit runtime now installs six missing semantic background class selectors,
using static light-appearance white / light-gray colors. Existing native methods are not replaced;
old systems do not gain dynamic dark appearance. `UIKitSemanticColors.swift` exercises the selectors
and invokes the fallback without bypassing SDK availability. The native Swift property remains
SDK-gated; the user's project had explicitly disabled availability checking in its saved settings,
which is how this missing runtime API originally compiled. This is independent of Swift Concurrency.

## Existing concurrency substrate

The embedded `_Concurrency` runtime supplies Tasks, actors, continuations, task groups, AsyncSequence algorithms, AsyncStream/AsyncThrowingStream, clocks and cancellation. Existing device suites exercise these independently of the Foundation adapters. Continuous time across system sleep is not supported before iOS 10; legacy task priority mapping and main-run-loop requirements remain as documented in the runtime qualification results.
