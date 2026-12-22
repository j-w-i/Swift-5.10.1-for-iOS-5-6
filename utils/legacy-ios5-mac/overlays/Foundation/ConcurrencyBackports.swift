//===----------------------------------------------------------------------===//
// Async/await API of Foundation that Apple only ships from iOS 15 on: byte, character and line
// sequences, URLSession's async methods and NotificationCenter.notifications(named:object:).
//
// Declarations follow the Foundation module interface of the iOS 15 SDK. They belong to the embedded
// overlay on every supported OS and use its URLSession facade (legacy or native transport at run time)
// rather than the async methods of the system's Swift Foundation overlay.
//===----------------------------------------------------------------------===//

#if canImport(Darwin)
import Darwin
#else
import Glibc // The sequences are tested on Linux; see concurrency-tests/run-async-sequence-tests.sh.
#endif
import Dispatch

// MARK: - Buffered bytes

/// Where an `_AsyncBytesBuffer` gets its bytes from.
@usableFromInline
internal class _AsyncByteSource: @unchecked Sendable {
    /// Waits for bytes and returns how many were stored; 0 means the end was reached.
    func read(into buffer: UnsafeMutableRawBufferPointer) async throws -> Int { return 0 }
}

/// The iterator state shared by the byte sequences. Stepping through buffered bytes is inlined into the
/// client; only a refill makes a real asynchronous call.
@usableFromInline
@frozen internal struct _AsyncBytesBuffer {
    /// Owns the bytes. Replaced rather than overwritten while a copy of the iterator still refers to it.
    @usableFromInline
    internal final class Storage {
        static let capacity = 16 * 1024
        let bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: capacity, alignment: 1)
        let source: _AsyncByteSource
        var finished = false
        init(source: _AsyncByteSource) { self.source = source }
        deinit { bytes.deallocate() }
    }

    @usableFromInline
    internal var storage: Storage
    @usableFromInline
    internal var nextPointer: UnsafeMutableRawPointer
    @usableFromInline
    internal var endPointer: UnsafeMutableRawPointer

    internal init(source: _AsyncByteSource) {
        storage = Storage(source: source)
        nextPointer = storage.bytes.baseAddress!
        endPointer = nextPointer
    }

    @usableFromInline
    @inline(never) internal mutating func reloadBufferAndNext() async throws -> UInt8? {
        if storage.finished { return nil }
        if !isKnownUniquelyReferenced(&storage) { storage = Storage(source: storage.source) }
        nextPointer = storage.bytes.baseAddress!
        endPointer = nextPointer
        do {
            let count = try await storage.source.read(into: storage.bytes)
            guard count > 0 else { storage.finished = true; return nil }
            endPointer = nextPointer + count
        } catch {
            storage.finished = true
            throw error
        }
        let byte = nextPointer.load(as: UInt8.self)
        nextPointer += 1
        return byte
    }

    @inlinable @inline(__always)
    internal mutating func next() async throws -> UInt8? {
        if _fastPath(nextPointer != endPointer) {
            let byte = nextPointer.load(as: UInt8.self)
            nextPointer += 1
            return byte
        }
        return try await reloadBufferAndNext()
    }
}

// MARK: - Files

/// Reads a file descriptor on a dispatch worker, one buffer at a time.
private final class _FileByteSource: _AsyncByteSource {
    private let open: () throws -> Int32
    private let close: (Int32) -> Void
    private var descriptor: Int32?

    /// `open` runs on the worker before the first read; `close` when the source goes away.
    init(open: @escaping () throws -> Int32, close: @escaping (Int32) -> Void) {
        self.open = open
        self.close = close
    }
    deinit { if let descriptor = descriptor { close(descriptor) } }

    override func read(into buffer: UnsafeMutableRawBufferPointer) async throws -> Int {
        try Task.checkCancellation()
        let interrupt = _Interrupt()
        nonisolated(unsafe) let buffer = buffer // This call does not return before the worker is done with it.
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int, Error>) in
                DispatchQueue.global().async {
                    continuation.resume(with: Result { try self.readBlocking(into: buffer, interrupt: interrupt) })
                }
            }
        } onCancel: { interrupt.fire() }
    }

    private func readBlocking(into buffer: UnsafeMutableRawBufferPointer, interrupt: _Interrupt) throws -> Int {
        if descriptor == nil { descriptor = try open() }
        while true {
            // A pipe or socket may stay silent for ever, so wait where cancellation can reach.
            try interrupt.waitUntilReadable(descriptor!)
            let count = systemRead(descriptor!, buffer.baseAddress!, buffer.count)
            if count >= 0 { return count }
            if errno != EINTR && errno != EAGAIN { throw _fileReadError(errno, path: nil) }
        }
    }
}

private func systemRead(_ descriptor: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
    return read(descriptor, buffer, count)
}

private func _fileReadError(_ code: Int32, path: String?) -> Error {
    var info: [String: Any] = [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: nil)]
    if let path = path { info[NSFilePathErrorKey] = path }
    let cocoa: CocoaError.Code
    switch code {
    case ENOENT: cocoa = .fileReadNoSuchFile
    case EPERM, EACCES: cocoa = .fileReadNoPermission
    default: cocoa = .fileReadUnknown
    }
    return CocoaError(cocoa, userInfo: info)
}

/// Lets task cancellation end a wait for a file descriptor to become readable.
private final class _Interrupt: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    private var pipeEnds: [Int32] = [] // [read end, write end], only while a wait is blocked.

    func fire() {
        lock.lock(); defer { lock.unlock() }
        fired = true
        if pipeEnds.count == 2 { var byte: UInt8 = 0; _ = write(pipeEnds[1], &byte, 1) }
    }

    func waitUntilReadable(_ descriptor: Int32) throws {
        var waiting = [pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)]
        if poll(&waiting, 1, 0) != 0 { return } // Regular files always are. Errors show up in read().

        lock.lock()
        if fired { lock.unlock(); throw CancellationError() }
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { let code = errno; lock.unlock(); throw _fileReadError(code, path: nil) }
        pipeEnds = ends
        lock.unlock()
        defer {
            lock.lock()
            pipeEnds = []
            lock.unlock()
            _ = close(ends[0])
            _ = close(ends[1])
        }
        waiting.append(pollfd(fd: ends[0], events: Int16(POLLIN), revents: 0))
        while poll(&waiting, 2, -1) < 0 && errno == EINTR {}
        if waiting[1].revents != 0 { throw CancellationError() }
    }
}

extension FileHandle {
    /// The remaining bytes of the handle, read as they are consumed. Bytes are read ahead in blocks, so
    /// the handle's offset is unspecified until the sequence ends.
    public struct AsyncBytes: AsyncSequence {
        public typealias Element = UInt8
        public typealias AsyncIterator = FileHandle.AsyncBytes.Iterator
        internal let handle: FileHandle

        @frozen public struct Iterator: AsyncIteratorProtocol {
            public typealias Element = UInt8
            @usableFromInline internal var buffer: _AsyncBytesBuffer

            @inlinable @inline(__always) public mutating func next() async throws -> UInt8? {
                return try await buffer.next()
            }
        }

        public func makeAsyncIterator() -> FileHandle.AsyncBytes.Iterator {
            let handle = self.handle
            // The handle owns its descriptor; capturing it keeps that open while the iterator lives.
            return Iterator(buffer: _AsyncBytesBuffer(source: _FileByteSource(open: { handle.fileDescriptor }, close: { _ in _ = handle })))
        }
    }

    public var bytes: FileHandle.AsyncBytes { return AsyncBytes(handle: self) }
}

extension URL {
    /// The contents of a file or network resource. Loading starts with the iterator's first `next()`.
    public struct AsyncBytes: AsyncSequence {
        public typealias Element = UInt8
        internal let url: URL

        @frozen public struct AsyncIterator: AsyncIteratorProtocol {
            public typealias Element = UInt8
            @usableFromInline internal var buffer: _AsyncBytesBuffer

            @inlinable @inline(__always) public mutating func next() async throws -> UInt8? {
                return try await buffer.next()
            }
        }

        public func makeAsyncIterator() -> URL.AsyncBytes.AsyncIterator {
            let url = self.url
            guard url.isFileURL else { return AsyncIterator(buffer: _AsyncBytesBuffer(source: _URLByteSource(url: url))) }
            let source = _FileByteSource(open: {
                let path = url.path
                let descriptor = open(path, O_RDONLY | O_CLOEXEC)
                if descriptor < 0 { throw _fileReadError(errno, path: path) }
                return descriptor
            }, close: { descriptor in _ = close(descriptor) })
            return AsyncIterator(buffer: _AsyncBytesBuffer(source: source))
        }
    }

    public var resourceBytes: URL.AsyncBytes { return AsyncBytes(url: self) }

    /// The resource's lines of text; see `AsyncLineSequence`.
    public var lines: AsyncLineSequence<URL.AsyncBytes> { return resourceBytes.lines }
}

/// Starts a request on the shared session when the first byte is wanted.
private final class _URLByteSource: _AsyncByteSource {
    private let url: URL
    private var stream: _AsyncByteStream?
    init(url: URL) { self.url = url }

    override func read(into buffer: UnsafeMutableRawBufferPointer) async throws -> Int {
        if stream == nil { stream = try await URLSession.shared.bytes(from: url).0.stream }
        return try await stream!.read(into: buffer)
    }
}

// MARK: - Text

/// Decodes UTF-8 bytes into lines, without their terminators. LF, CR, CRLF, VT, FF, U+0085, U+2028 and
/// U+2029 end a line. Empty lines are not reported, as in Apple's implementation.
public struct AsyncLineSequence<Base>: AsyncSequence where Base: AsyncSequence, Base.Element == UInt8 {
    public typealias Element = String
    internal let base: Base

    public struct AsyncIterator: AsyncIteratorProtocol {
        public typealias Element = String
        internal var base: Base.AsyncIterator
        internal var line: [UInt8] = []

        internal init(base: Base.AsyncIterator) { self.base = base }

        @_specialize(exported: false, kind: full, where Base == URL.AsyncBytes)
        @_specialize(exported: false, kind: full, where Base == FileHandle.AsyncBytes)
        @_specialize(exported: false, kind: full, where Base == URLSession.AsyncBytes)
        public mutating func next() async rethrows -> String? {
            while let byte = try await base.next() {
                switch byte {
                case 0x0A...0x0D: // LF, VT, FF, CR. The LF of a CRLF ends an empty line, which is dropped.
                    break
                case 0x85 where line.last == 0xC2: // U+0085
                    line.removeLast()
                case 0xA8 where line.suffix(2).elementsEqual([0xE2, 0x80]), // U+2028
                     0xA9 where line.suffix(2).elementsEqual([0xE2, 0x80]): // U+2029
                    line.removeLast(2)
                default:
                    line.append(byte)
                    continue
                }
                if !line.isEmpty { return takeLine() }
            }
            return line.isEmpty ? nil : takeLine()
        }

        private mutating func takeLine() -> String {
            defer { line.removeAll(keepingCapacity: true) }
            return String(decoding: line, as: UTF8.self)
        }
    }

    public func makeAsyncIterator() -> AsyncLineSequence<Base>.AsyncIterator {
        return AsyncIterator(base: base.makeAsyncIterator())
    }
}

/// Decodes UTF-8 bytes into Unicode scalars; malformed input yields U+FFFD.
public struct AsyncUnicodeScalarSequence<Base>: AsyncSequence where Base: AsyncSequence, Base.Element == UInt8 {
    public typealias Element = UnicodeScalar
    internal let base: Base

    @frozen public struct AsyncIterator: AsyncIteratorProtocol {
        public typealias Element = UnicodeScalar
        @usableFromInline internal var _base: Base.AsyncIterator
        /// The byte that ended a truncated sequence; it starts the next scalar.
        @usableFromInline internal var _leftover: UInt8? = nil

        internal init(base: Base.AsyncIterator) { _base = base }

        @inlinable @inline(__always)
        public mutating func next() async rethrows -> UnicodeScalar? {
            let first: UInt8
            if let leftover = _leftover {
                _leftover = nil
                first = leftover
            } else {
                guard let byte = try await _base.next() else { return nil }
                first = byte
            }
            if _fastPath(first < 0x80) { return UnicodeScalar(first) }
            return try await _nextMultibyte(first)
        }

        @usableFromInline
        internal mutating func _nextMultibyte(_ first: UInt8) async rethrows -> UnicodeScalar? {
            let continuations: Int
            switch first {
            case 0xC0..<0xE0: continuations = 1
            case 0xE0..<0xF0: continuations = 2
            case 0xF0..<0xF8: continuations = 3
            default: return "\u{FFFD}"
            }
            var encoded = [first]
            while encoded.count <= continuations, let next = try await _base.next() {
                guard UTF8.isContinuation(next) else { _leftover = next; break }
                encoded.append(next)
            }
            return String(decoding: encoded, as: UTF8.self).unicodeScalars.first
        }
    }

    public func makeAsyncIterator() -> AsyncUnicodeScalarSequence<Base>.AsyncIterator {
        return AsyncIterator(base: base.makeAsyncIterator())
    }
}

/// Decodes UTF-8 bytes into characters.
public struct AsyncCharacterSequence<Base>: AsyncSequence where Base: AsyncSequence, Base.Element == UInt8 {
    public typealias Element = Character
    internal let base: Base

    @frozen public struct AsyncIterator: AsyncIteratorProtocol {
        public typealias Element = Character
        @usableFromInline internal var remaining: AsyncUnicodeScalarSequence<Base>.AsyncIterator
        @usableFromInline internal var accumulator: String = ""

        internal init(base: Base.AsyncIterator) { remaining = .init(base: base) }

        @inlinable @inline(__always)
        public mutating func next() async rethrows -> Character? {
            // A character is complete only once the scalar after it starts another one.
            while let scalar = try await remaining.next() {
                accumulator.unicodeScalars.append(scalar)
                if accumulator.count > 1 { return accumulator.removeFirst() }
            }
            return accumulator.isEmpty ? nil : accumulator.removeFirst()
        }
    }

    public func makeAsyncIterator() -> AsyncCharacterSequence<Base>.AsyncIterator {
        return AsyncIterator(base: base.makeAsyncIterator())
    }
}

extension AsyncSequence where Self.Element == UInt8 {
    public var lines: AsyncLineSequence<Self> { return AsyncLineSequence(base: self) }
    public var unicodeScalars: AsyncUnicodeScalarSequence<Self> { return AsyncUnicodeScalarSequence(base: self) }
    public var characters: AsyncCharacterSequence<Self> { return AsyncCharacterSequence(base: self) }
}

// MARK: - URLSession

/// Holds a started task so `withTaskCancellationHandler` can cancel it from any thread, even if the
/// cancellation arrives before the task exists.
private final class _TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var cancelled = false

    func set(_ t: URLSessionTask) {
        lock.lock(); task = t; let c = cancelled; lock.unlock()
        if c { t.cancel() }
    }
    func cancel() {
        lock.lock(); cancelled = true; let t = task; lock.unlock()
        t?.cancel()
    }
}

/// Passes a response body from the transport to an async reader. The transport cannot be slowed down, so
/// bytes the reader has not asked for yet accumulate here.
internal final class _AsyncByteStream: _AsyncByteSource {
    private let lock = NSLock()
    private var response: URLResponse?
    private var chunks: [Data] = []
    private var consumed = 0 // Bytes already read from chunks[0].
    private var result: Result<Void, Error>?
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var updates = 0
    private let box = _TaskBox()

    /// The transfer is only useful while somebody can still read it.
    deinit { box.cancel() }

    func start(_ task: URLSessionTask) {
        box.set(task)
        task.resume()
    }

    // Transport side.
    func receive(_ value: URLResponse) { update { response = value } }
    func receive(_ data: Data) { if !data.isEmpty { update { chunks.append(data) } } }
    func finish(_ error: Error?) { update { if result == nil { result = error.map { .failure($0) } ?? .success(()) } } }

    private func update(_ change: () -> Void) {
        lock.lock()
        change()
        updates += 1
        let waiting = waiters
        waiters = []
        lock.unlock()
        for waiter in waiting { waiter.resume() }
    }

    // Reader side.
    func waitForResponse() async throws -> URLResponse {
        return try await wait { self.response } atEnd: { throw URLError(.badServerResponse) }
    }

    override func read(into buffer: UnsafeMutableRawBufferPointer) async throws -> Int {
        return try await wait {
            guard let chunk = self.chunks.first else { return nil }
            let count = min(buffer.count, chunk.count - self.consumed)
            let start = chunk.startIndex + self.consumed
            chunk.copyBytes(to: buffer.bindMemory(to: UInt8.self), from: start ..< start + count)
            self.consumed += count
            if self.consumed == chunk.count { self.chunks.removeFirst(); self.consumed = 0 }
            return count
        } atEnd: { 0 }
    }

    /// Repeats `take`, with the lock held, until it has a value or the transfer is over. Cancelling the
    /// waiting Swift task cancels the URL task, whose error (`URLError.cancelled`) then ends the wait.
    private func wait<T>(_ take: () -> T?, atEnd: () throws -> T) async throws -> T {
        while true {
            let (value, ended, seen) = locked { (take(), result, updates) }
            if let value = value { return value }
            if let ended = ended { try ended.get(); return try atEnd() }
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    // An update since `take` ran would not wake a waiter added only now.
                    let missed: Bool = locked {
                        if updates == seen { waiters.append(continuation) }
                        return updates != seen
                    }
                    if missed { continuation.resume() }
                }
            } onCancel: { box.cancel() }
        }
    }

    private func locked<R>(_ body: () -> R) -> R {
        lock.lock(); defer { lock.unlock() }
        return body()
    }
}

#if _runtime(_ObjC)
/// Entry points of the FBPURLSession runtime (vendor/FoundationBackports/Networking/FBPURLSession.h)
/// that the SDK headers do not declare for this deployment target.
@objc private protocol _LegacySession {
    @objc(fbp_streamTaskWithRequest:onResponse:onData:onFinish:)
    func streamTask(_ request: NSURLRequest, onResponse: @escaping (URLResponse) -> Void,
                    onData: @escaping (NSData) -> Void, onFinish: @escaping (NSError?) -> Void) -> URLSessionDataTask
    @objc(uploadTaskWithRequest:fromFile:completionHandler:)
    func uploadTask(_ request: NSURLRequest, fromFile file: NSURL,
                    completionHandler: @escaping (NSData?, URLResponse?, NSError?) -> Void) -> URLSessionUploadTask
}
@objc private protocol _LegacySessionTask {
    @objc(fbp_setTaskDelegate:) func setTaskDelegate(_ delegate: AnyObject?)
}

extension URLSession {
    private var _legacy: _LegacySession { return unsafeBitCast(self, to: _LegacySession.self) }

    /// Runs a completion-handler task as an async call. `begin` creates the task without starting it.
    private func _run<T>(_ delegate: URLSessionTaskDelegate?,
                         _ begin: (@escaping (T?, URLResponse?, Error?) -> Void) -> URLSessionTask) async throws -> (T, URLResponse) {
        let box = _TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(T, URLResponse), Error>) in
                let task = begin { value, response, error in
                    if let error = error { continuation.resume(throwing: error) }
                    else if let value = value, let response = response { continuation.resume(returning: (value, response)) }
                    else { continuation.resume(throwing: URLError(.badServerResponse)) }
                }
                task._setDelegate(delegate)
                box.set(task)
                task.resume()
            }
        } onCancel: { box.cancel() }
    }

    /// The methods below ask `delegate` about this request before the session's own delegate: redirects,
    /// authentication challenges and upload progress. Response and data delivery bypass both.
    public func data(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        return try await _run(delegate) { self.dataTask(with: request, completionHandler: $0) }
    }

    public func data(from url: URL, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        return try await data(for: URLRequest(url: url), delegate: delegate)
    }

    public func upload(for request: URLRequest, from bodyData: Data, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        return try await _run(delegate) { self.uploadTask(with: request, from: bodyData, completionHandler: $0) }
    }

    public func upload(for request: URLRequest, fromFile fileURL: URL, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        return try await _run(delegate) { completion in
            self._legacy.uploadTask(request as NSURLRequest, fromFile: fileURL as NSURL) { data, response, error in
                completion(data as Data?, response, error)
            }
        }
    }

    /// The caller owns the returned temporary file and has to delete it.
    public func download(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (URL, URLResponse) {
        return try await _run(delegate) { completion in
            self.downloadTask(with: request) { location, response, error in
                guard let location = location, error == nil else { completion(nil, response, error); return }
                // The task deletes its file as soon as this handler returns.
                let kept = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("download-" + UUID().uuidString)
                do { try FileManager.default.moveItem(at: location, to: kept); completion(kept, response, nil) }
                catch { completion(nil, response, error) }
            }
        }
    }

    public func download(from url: URL, delegate: URLSessionTaskDelegate? = nil) async throws -> (URL, URLResponse) {
        return try await download(for: URLRequest(url: url), delegate: delegate)
    }

    /// Returns as soon as the response arrives; the body follows through the sequence.
    public func bytes(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let stream = _AsyncByteStream()
        // Weak, so that a stream nobody reads any more goes away and takes its task with it.
        let task = _legacy.streamTask(request as NSURLRequest,
                                      onResponse: { [weak stream] in stream?.receive($0) },
                                      onData: { [weak stream] in stream?.receive($0 as Data) },
                                      onFinish: { [weak stream] in stream?.finish($0) })
        task._setDelegate(delegate)
        stream.start(task)
        return (AsyncBytes(task: task, stream: stream), try await stream.waitForResponse())
    }

    public func bytes(from url: URL, delegate: URLSessionTaskDelegate? = nil) async throws -> (URLSession.AsyncBytes, URLResponse) {
        return try await bytes(for: URLRequest(url: url), delegate: delegate)
    }
}

/// The forms this overlay had before the methods took a delegate. A method with a defaulted parameter does
/// not satisfy a client protocol's `data(for:)` requirement and cannot be referred to by that name.
extension URLSession {
    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        return try await data(for: request, delegate: nil)
    }
    public func data(from url: URL) async throws -> (Data, URLResponse) {
        return try await data(from: url, delegate: nil)
    }
    public func upload(for request: URLRequest, from bodyData: Data) async throws -> (Data, URLResponse) {
        return try await upload(for: request, from: bodyData, delegate: nil)
    }
    public func download(for request: URLRequest) async throws -> (URL, URLResponse) {
        return try await download(for: request, delegate: nil)
    }
    public func download(from url: URL) async throws -> (URL, URLResponse) {
        return try await download(from: url, delegate: nil)
    }
}

extension URLSessionTask {
    fileprivate func _setDelegate(_ delegate: URLSessionTaskDelegate?) {
        if let delegate = delegate { unsafeBitCast(self, to: _LegacySessionTask.self).setTaskDelegate(delegate) }
    }
}
#endif

extension URLSession {
    /// The body of a response while it is being received. There is one body, so all iterators of a value
    /// share it. Releasing the sequence and its iterators before the end cancels the task.
    public struct AsyncBytes: AsyncSequence {
        public typealias Element = UInt8
        public typealias AsyncIterator = URLSession.AsyncBytes.Iterator
        public let task: URLSessionDataTask
        internal let stream: _AsyncByteStream

        internal init(task: URLSessionDataTask, stream: _AsyncByteStream) { self.task = task; self.stream = stream }

        @frozen public struct Iterator: AsyncIteratorProtocol {
            public typealias Element = UInt8
            @usableFromInline internal var buffer: _AsyncBytesBuffer

            @inlinable @inline(__always) public mutating func next() async throws -> UInt8? {
                return try await buffer.next()
            }
        }

        public func makeAsyncIterator() -> URLSession.AsyncBytes.Iterator {
            return Iterator(buffer: _AsyncBytesBuffer(source: stream))
        }
    }
}

// MARK: - NotificationCenter

extension NotificationCenter {
    /// Notifications posted from now on, buffered without limit until they are read. Observation ends
    /// when the task reading them is cancelled, or when the sequence and its iterators are released.
    public func notifications(named name: Notification.Name, object: AnyObject? = nil) -> NotificationCenter.Notifications {
        return Notifications(center: self, name: name, object: object)
    }

    public final class Notifications: AsyncSequence {
        public typealias Element = Notification
        public typealias AsyncIterator = NotificationCenter.Notifications.Iterator

        private let center: NotificationCenter
        private let token: NSObjectProtocol
        fileprivate let stream: AsyncStream<Notification>

        fileprivate init(center: NotificationCenter, name: Notification.Name, object: AnyObject?) {
            var continuation: AsyncStream<Notification>.Continuation!
            stream = AsyncStream { continuation = $0 }
            self.center = center
            // Notification is not Sendable; each value goes to exactly one reader.
            token = center.addObserver(forName: name, object: object, queue: nil) { [continuation] in _ = continuation!.yield($0) }
            nonisolated(unsafe) let (observed, observer) = (center, token)
            continuation.onTermination = { @Sendable _ in observed.removeObserver(observer) }
        }
        deinit { center.removeObserver(token) }

        public func makeAsyncIterator() -> NotificationCenter.Notifications.Iterator { return Iterator(notifications: self) }

        public struct Iterator: AsyncIteratorProtocol {
            public typealias Element = Notification
            fileprivate let notifications: Notifications // Keeps the observer registered.

            public func next() async -> Notification? {
                var iterator = notifications.stream.makeAsyncIterator() // All of a stream's iterators share its buffer.
                return await iterator.next()
            }
        }
    }
}
