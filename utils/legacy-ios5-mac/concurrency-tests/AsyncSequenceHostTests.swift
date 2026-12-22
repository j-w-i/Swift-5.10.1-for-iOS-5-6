//===----------------------------------------------------------------------===//
// Linux tests of the sequences in overlays/Foundation/ConcurrencyBackports.swift; run them with
// run-async-sequence-tests.sh. The overlay file is compiled into this module, so internals are visible.
//
// The Objective-C transport is not available here. `URLSession.bytes(from:)` below feeds the overlay's
// _AsyncByteStream from swift-corelibs-foundation instead, which tests the stream but not the glue that
// is conditional on _runtime(_ObjC).
//===----------------------------------------------------------------------===//

@_exported import Foundation
@_exported import FoundationNetworking
import Dispatch
import Glibc

// MARK: Harness

nonisolated(unsafe) private var failures = 0
private func checkEqual<T: Equatable>(_ name: String, _ got: T, _ want: T) {
    if got == want { print("PASS \(name)") } else { failures += 1; print("FAIL \(name)  (got \(got), want \(want))") }
}

/// Runs `body`, giving up (and failing) after `seconds`.
private func limited<T: Sendable>(_ name: String, _ seconds: Double = 5, _ body: @escaping @Sendable () async throws -> T) async -> T? {
    let once = AsyncStream<T?> { continuation in
        let work = Task { () -> Void in
            do { continuation.yield(try await body()) } catch { print("     \(name) threw \(error)"); continuation.yield(nil) }
        }
        Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); continuation.yield(nil); work.cancel() }
    }
    for await value in once {
        if value == nil { failures += 1; print("FAIL \(name) threw or timed out") }
        return value
    }
    return nil
}

private struct Bytes: AsyncSequence {
    typealias Element = UInt8
    var bytes: [UInt8]
    var error: Error?
    struct AsyncIterator: AsyncIteratorProtocol {
        var rest: ArraySlice<UInt8>
        let error: Error?
        mutating func next() async throws -> UInt8? {
            if let byte = rest.popFirst() { return byte }
            if let error = error { throw error }
            return nil
        }
    }
    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(rest: bytes[...], error: error) }
}

extension AsyncSequence {
    fileprivate func collect() async throws -> [Element] {
        var all: [Element] = []
        for try await element in self { all.append(element) }
        return all
    }
}

private func withFile<T>(_ bytes: [UInt8], _ body: (URL) async throws -> T) async rethrows -> T {
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
    try! Data(bytes).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    return try await body(url)
}

// MARK: Transport stand-in

private final class StreamFeeder: NSObject, URLSessionDataDelegate {
    weak var stream: _AsyncByteStream?
    static let finished = DispatchSemaphore(value: 0)
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        stream?.receive(response); completionHandler(.allow)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { stream?.receive(data) }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { stream?.finish(error); StreamFeeder.finished.signal() }
}

extension URLSession {
    func bytes(from url: URL) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let stream = _AsyncByteStream(), feeder = StreamFeeder()
        feeder.stream = stream
        let task = URLSession(configuration: .default, delegate: feeder, delegateQueue: nil).dataTask(with: url)
        stream.start(task)
        return (AsyncBytes(task: task, stream: stream), try await stream.waitForResponse())
    }
}

/// Serves one endless response per connection: a line at once and another every 50 ms.
private func startTickServer() -> UInt16 {
    signal(SIGPIPE, SIG_IGN)
    let listener = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        precondition(bind(listener, $0, length) == 0 && listen(listener, 8) == 0 && getsockname(listener, $0, &length) == 0)
    } }
    Thread.detachNewThread {
        while true {
            let client = accept(listener, nil, nil)
            Thread.detachNewThread {
                var request = [UInt8](repeating: 0, count: 4096)
                _ = read(client, &request, request.count)
                var text = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n"
                var tick = 0
                while true {
                    text += "tick \(tick)\n"
                    if write(client, text, text.utf8.count) < 0 { break }
                    text = ""; tick += 1
                    usleep(50_000)
                }
                close(client)
            }
        }
    }
    return UInt16(bigEndian: address.sin_port)
}

// MARK: Tests

private func testText() async throws {
    func lines(_ text: String) async throws -> [String] { try await Bytes(bytes: Array(text.utf8)).lines.collect() }
    checkEqual("lines: LF, CR, CRLF", try await lines("a\nb\rc\r\nd"), ["a", "b", "c", "d"])
    checkEqual("lines: VT, FF, NEL, LS, PS", try await lines("a\u{B}b\u{C}c\u{85}d\u{2028}e\u{2029}f"), ["a", "b", "c", "d", "e", "f"])
    checkEqual("lines: empty lines are skipped", try await lines("\n\na\r\n\r\n\u{2028}\u{85}b\n\n"), ["a", "b"])
    checkEqual("lines: nothing but terminators", try await lines("\n\r\n"), [])
    // U+0105 ends in 0x85, U+2068 and U+3028 end in 0xA8: none of them ends a line.
    checkEqual("lines: lookalike scalars", try await lines("\u{105}\u{2068}\u{3028}\u{C2}\u{E9}\u{1F680}"), ["\u{105}\u{2068}\u{3028}\u{C2}\u{E9}\u{1F680}"])
    checkEqual("lines: malformed UTF-8 is repaired", try await Bytes(bytes: [0x61, 0xFF, 0x0A, 0x62]).lines.collect(), ["a\u{FFFD}", "b"])

    var iterator = Bytes(bytes: Array("a\nb".utf8), error: POSIXError(.EIO)).lines.makeAsyncIterator()
    checkEqual("lines: complete lines precede an error", try await iterator.next(), "a")
    do { _ = try await iterator.next(); checkEqual("lines: the error is thrown", false, true) }
    catch { checkEqual("lines: the error is thrown", (error as? POSIXError)?.code, .EIO) }

    let text = "e\u{301}\u{1F1FA}\u{1F1F8}x\u{2028}\u{1F469}\u{200D}\u{1F680}"
    checkEqual("characters", try await Bytes(bytes: Array(text.utf8)).characters.collect(), Array(text))
    checkEqual("unicodeScalars", try await Bytes(bytes: Array(text.utf8)).unicodeScalars.collect(), Array(text.unicodeScalars))
    checkEqual("unicodeScalars: truncated sequence", try await Bytes(bytes: [0xE2, 0x82, 0x41]).unicodeScalars.collect(), ["\u{FFFD}", "A"])
}

private func testFiles() async throws {
    let content = (0..<40_000).map { UInt8(truncatingIfNeeded: $0 &* 7) } // More than two buffers.
    try await withFile(content) { url in
        checkEqual("URL.resourceBytes", try await url.resourceBytes.collect() == content, true)
        checkEqual("URL.resourceBytes: every iterator starts over", try await url.resourceBytes.collect().count, content.count)
        let handle = try FileHandle(forReadingFrom: url)
        _ = handle.readData(ofLength: 100)
        checkEqual("FileHandle.bytes starts at the current offset", try await handle.bytes.collect() == Array(content[100...]), true)
        checkEqual("FileHandle.bytes at the end", try await handle.bytes.collect(), [])

        var first = url.resourceBytes.makeAsyncIterator()
        _ = try await first.next()
        var second = first // Copies step independently through what is already buffered.
        for _ in 0..<20_000 { _ = try await first.next() }
        checkEqual("a copied iterator keeps its buffer", try await second.next(), content[1])
    }
    try await withFile(Array("one\ntwo\n".utf8)) { checkEqual("URL.lines", try await $0.lines.collect(), ["one", "two"]) }

    let missing = URL(fileURLWithPath: "/nonexistent/file").lines // Must not throw before it is iterated.
    do { _ = try await missing.collect(); checkEqual("URL.lines: missing file", false, true) }
    catch { checkEqual("URL.lines: missing file", (error as? CocoaError)?.code, .fileReadNoSuchFile) }
}

private func testPipe() async throws {
    let pipe = Pipe()
    let reader = pipe.fileHandleForReading, writer = pipe.fileHandleForWriting
    writer.write(Data("first\nsec".utf8))
    let line = await limited("FileHandle.bytes delivers before EOF") { () -> String? in
        for try await line in reader.bytes.lines { return line }
        return nil
    }
    checkEqual("FileHandle.bytes delivers before EOF", line, "first")

    let blocked = Task { try await reader.bytes.collect() }
    try await Task.sleep(nanoseconds: 100_000_000)
    blocked.cancel()
    let cancelled = await limited("cancelling a blocked read") { () -> Bool in
        do { _ = try await blocked.value; return false } catch { return error is CancellationError }
    }
    checkEqual("cancelling a blocked read", cancelled, true)
}

private func testStream(port: UInt16) async throws {
    let url = URL(string: "http://127.0.0.1:\(port)/")!
    let ticks = await limited("URL.lines streams an endless response") { () -> [String] in
        var seen: [String] = []
        for try await line in url.lines { seen.append(line); if seen.count == 3 { break } }
        return seen
    }
    checkEqual("URL.lines streams an endless response", ticks, ["tick 0", "tick 1", "tick 2"])
    checkEqual("leaving the loop cancels the transfer", StreamFeeder.finished.wait(timeout: .now() + 3) == .success, true)

    let status = await limited("bytes(from:) returns with the response") { () -> Int? in
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        bytes.task.cancel()
        return (response as? HTTPURLResponse)?.statusCode
    }
    checkEqual("bytes(from:) returns with the response", status, 200)

    let endless = Task { for try await _ in url.lines {} }
    try await Task.sleep(nanoseconds: 200_000_000)
    endless.cancel()
    let code = await limited("cancelling a stream") { () -> URLError.Code? in
        do { try await endless.value; return nil } catch { return (error as? URLError)?.code }
    }
    checkEqual("cancelling a stream throws URLError.cancelled", code, .cancelled)

    // Data that arrived before a failure is still delivered; two readers must both be woken.
    let stream = _AsyncByteStream()
    let readers = [Task { try await _AsyncBytesBuffer(source: stream).collectAll() }, Task { try await _AsyncBytesBuffer(source: stream).collectAll() }]
    try await Task.sleep(nanoseconds: 50_000_000)
    stream.receive(Data([1, 2])); stream.receive(Data([3])); stream.finish(nil)
    let total = await limited("concurrent readers finish") { () -> Int in
        var sum = 0
        for reader in readers { sum += try await reader.value.count }
        return sum
    }
    checkEqual("concurrent readers finish", total, 3)
}

extension _AsyncBytesBuffer {
    fileprivate func collectAll() async throws -> [UInt8] {
        var copy = self, all: [UInt8] = []
        while let byte = try await copy.next() { all.append(byte) }
        return all
    }
}

private final class CountingCenter: NotificationCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens = Set<ObjectIdentifier>()
    var observers: Int { lock.lock(); defer { lock.unlock() }; return tokens.count }
    override func addObserver(forName name: NSNotification.Name?, object: Any?, queue: OperationQueue?, using block: @escaping (Notification) -> Void) -> NSObjectProtocol {
        let token = super.addObserver(forName: name, object: object, queue: queue, using: block)
        lock.lock(); defer { lock.unlock() }
        tokens.insert(ObjectIdentifier(token)); return token
    }
    override func removeObserver(_ observer: Any) {
        super.removeObserver(observer)
        lock.lock(); defer { lock.unlock() }
        tokens.remove(ObjectIdentifier(observer as AnyObject))
    }
}

private func testNotifications() async throws {
    let center = CountingCenter(), name = Notification.Name("AsyncSequenceHostTests"), sender = NSObject()
    func postAndBreak() async -> [Int] {
        let sequence = center.notifications(named: name, object: sender)
        checkEqual("notifications: observing at once", center.observers, 1)
        center.post(name: name, object: nil, userInfo: ["n": 0]) // Another sender.
        for n in 1...3 { center.post(name: name, object: sender, userInfo: ["n": n]) }
        var seen: [Int] = []
        for await note in sequence { seen.append(note.userInfo!["n"] as! Int); if seen.count == 2 { break } }
        return seen
    }
    checkEqual("notifications: order and object filter", await postAndBreak(), [1, 2])
    checkEqual("notifications: break ends observation", center.observers, 0)

    let waiting = Task { for await _ in center.notifications(named: name) {} }
    try await Task.sleep(nanoseconds: 100_000_000)
    waiting.cancel()
    _ = await limited("notifications: cancellation ends the loop") { await waiting.value; return true }
    checkEqual("notifications: cancellation ends observation", center.observers, 0)
}

@main private enum Main {
    static func main() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        try await testText()
        try await testFiles()
        try await testPipe()
        try await testNotifications()
        try await testStream(port: startTickServer())
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
