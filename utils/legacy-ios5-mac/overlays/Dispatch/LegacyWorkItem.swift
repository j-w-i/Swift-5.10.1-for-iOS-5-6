// DispatchWorkItem before iOS 8, where libdispatch has no dispatch_block_create.
//
// Follows libdispatch's own block objects (src/queue.c, dispatch_block_private_data_s): a group entered at
// creation and left when the item first finishes, or when it is destroyed without having run, backs wait()
// and notify(); a cancelled item still finishes but skips its body, so its waiters are released when the
// queue reaches it. QoS has no meaning on these systems. DispatchWorkItem handles the barrier flag.
//
// Uses only public Dispatch API: Tests/run-tests.sh compares it with libdispatch's block objects on Linux.

#if canImport(Darwin)
import Darwin
#else
import Dispatch
import Glibc
#endif

internal final class _LegacyWorkItem {
	internal let group = DispatchGroup()
	private let body: @convention(block) () -> Void
	private let lock: UnsafeMutablePointer<pthread_mutex_t>
	private var cancelled = false
	private var finished = false

	internal init(_ body: @escaping @convention(block) () -> Void) {
		self.body = body
		lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
		pthread_mutex_init(lock, nil)
		group.enter()
	}

	deinit {
		if !finished { group.leave() }
		pthread_mutex_destroy(lock)
		lock.deallocate()
	}

	private func locked<T>(_ access: () -> T) -> T {
		pthread_mutex_lock(lock)
		defer { pthread_mutex_unlock(lock) }
		return access()
	}

	internal var isCancelled: Bool {
		return locked { cancelled }
	}

	internal func cancel() {
		locked { cancelled = true }
	}

	internal func run() {
		if !isCancelled { body() }
		let first: Bool = locked {
			defer { finished = true }
			return !finished
		}
		if first { group.leave() }
	}
}
