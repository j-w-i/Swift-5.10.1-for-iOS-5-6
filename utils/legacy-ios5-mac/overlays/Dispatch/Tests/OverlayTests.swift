// See run-tests.sh. Every record() line must come out the same whichever system is simulated; expect() checks
// facts that are specific to one, or absolute.
import CDispatch
import Glibc
import LegacyDispatch

func record(_ name: String, _ value: Any) { print("\(name): \(value)") }
func expect(_ condition: Bool, _ message: String, line: UInt = #line) {
	if !condition { print("FAILED line \(line): \(message)"); exit(1) }
}
let soon = DispatchTimeInterval.milliseconds(60)
func sleepFor(_ milliseconds: UInt32) { usleep(milliseconds * 1000) }

final class Log {
	private let lock = DispatchSemaphore(value: 1)
	private var lines: [String] = []
	func add(_ line: String) { lock.wait(); lines.append(line); lock.signal() }
	var text: String { lock.wait(); defer { lock.signal() }; return lines.joined(separator: " ") }
}

// MARK: DispatchWorkItem

func workItemRuns() {
	let log = Log(), queue = DispatchQueue(label: "serial")
	let item = DispatchWorkItem { log.add("body") }
	record("wait before running", item.wait(timeout: .now() + soon))
	item.notify(queue: queue) { log.add("notified") }
	queue.async(execute: item)
	record("wait", item.wait(timeout: .now() + 5))
	queue.sync {}
	queue.sync {}
	record("run", log.text)
	record("cancelled", item.isCancelled)
}

func workItemCancelledBeforeRunning() {
	let log = Log(), queue = DispatchQueue(label: "serial")
	let item = DispatchWorkItem { log.add("body") }
	item.notify(queue: queue) { log.add("notified") }
	item.cancel()
	record("cancel: not finished until the queue reaches it", item.wait(timeout: .now() + soon))
	queue.asyncAfter(deadline: .now() + soon, execute: item)
	record("cancel: finished", item.wait(timeout: .now() + 5))
	queue.sync {}
	record("cancel: ran", log.text)
	record("cancel: isCancelled", item.isCancelled)
}

func workItemCancelledWhileRunning() {
	let started = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), log = Log()
	let item = DispatchWorkItem { started.signal(); go.wait(); log.add("finished") }
	DispatchQueue.global().async(execute: item)
	started.wait()
	item.cancel()
	record("cancel while running", item.isCancelled)
	go.signal()
	record("cancel while running: wait", item.wait(timeout: .now() + 5))
	record("cancel while running: ran", log.text)
	item.cancel()
	record("cancel after running", item.isCancelled)
}

func workItemPerform() {
	var runs = 0
	let item = DispatchWorkItem { runs += 1 }
	item.perform()
	item.perform()
	record("perform runs", runs)
	item.cancel()
	item.perform()
	record("perform after cancel", runs)

	let waited = DispatchWorkItem { runs += 1 }
	waited.perform()
	record("perform finishes the item", waited.wait(timeout: .now()))
}

func workItemDestroyedWithoutRunning() {
	final class Token { let log: Log; init(_ log: Log) { self.log = log }; deinit { log.add("captures released") } }
	let log = Log(), queue = DispatchQueue(label: "serial")
	do {
		let token = Token(log)
		let item = DispatchWorkItem { _ = token }
		item.notify(queue: queue) { log.add("notified") }
	}
	sleepFor(60)
	queue.sync {}
	record("destroyed", log.text.split(separator: " ").sorted())
}

func workItemElsewhere() {
	let log = Log(), queue = DispatchQueue(label: "serial"), group = DispatchGroup()
	queue.async(group: group, execute: DispatchWorkItem { log.add("group") })
	record("group wait", group.wait(timeout: .now() + 5))
	group.notify(queue: queue, work: DispatchWorkItem { log.add("group-notify") })
	sleepFor(60)
	queue.sync(execute: DispatchWorkItem { log.add("sync") })
	queue.async(group: group, qos: .utility, flags: .enforceQoS) { log.add("qos") }
	group.wait()
	record("elsewhere", log.text)
}

// MARK: barrier flag

/// Whether work submitted by `submit` had the concurrent queue to itself.
func isExclusive(_ submit: (DispatchQueue, @escaping @convention(block) () -> Void) -> Void) -> Bool {
	let queue = DispatchQueue(label: "concurrent", attributes: .concurrent), log = Log(), done = DispatchGroup()
	for _ in 0..<2 { queue.async(group: done) { sleepFor(80); log.add("before") } }
	submit(queue) { log.add("barrier"); sleepFor(40); log.add("end") }
	for _ in 0..<2 { queue.async(group: done) { log.add("after") } }
	done.wait()
	queue.sync(flags: .barrier) {}
	return log.text == "before before barrier end after after"
}

func barriers() {
	record("async(execute: barrier item)", isExclusive { $0.async(execute: DispatchWorkItem(flags: .barrier, block: $1)) })
	record("async(flags: .barrier)", isExclusive { $0.async(flags: .barrier, execute: $1) })
	record("async(qos:flags: .barrier)", isExclusive { $0.async(qos: .utility, flags: .barrier, execute: $1) })
	record("sync(execute: barrier item)", isExclusive { $0.sync(execute: DispatchWorkItem(flags: .barrier, block: $1)) })
	record("sync(flags: barrier and more)", isExclusive { queue, block in queue.sync(flags: [.barrier, .enforceQoS]) { block() } })
	record("not a barrier", isExclusive { $0.async(execute: $1) })
	let group = DispatchGroup()
	record("async(group:flags: .barrier)", isExclusive { $0.async(group: group, flags: .barrier, execute: $1) })
	record("async(group:execute: barrier item)", isExclusive { $0.async(group: group, execute: DispatchWorkItem(flags: .barrier, block: $1)) })
	record("barrier group is balanced", group.wait(timeout: .now() + 5))
}

func syncResults() {
	struct Failure: Error {}
	let queue = DispatchQueue(label: "serial")
	record("sync value", queue.sync(flags: .enforceQoS) { 42 })
	do { try queue.sync(flags: [.barrier, .noQoS]) { throw Failure() }; record("sync throws", false) } catch { record("sync throws", error) }
}

// MARK: sources

func sources() {
	func fires(_ prepare: (DispatchSourceUserDataAdd) -> Void) -> Bool {
		let fired = DispatchSemaphore(value: 0), source = DispatchSource.makeUserDataAddSource(queue: .global())
		source.setEventHandler { fired.signal() }
		prepare(source)
		source.add(data: 1)
		let result = fired.wait(timeout: .now() + .milliseconds(150)) == .success
		if !result { source.resume() }  // a suspended source may not be released
		source.cancel()
		return result
	}
	record("source: activate", fires { $0.activate() })
	record("source: resume", fires { $0.resume() })
	record("source: activate twice", fires { $0.activate(); $0.activate() })
	record("source: resume, activate", fires { $0.resume(); $0.activate() })
	record("source: suspend, activate", fires { $0.suspend(); $0.activate() })
	record("source: suspend, activate, resume", fires { $0.suspend(); $0.activate(); $0.resume() })
	record("source: suspend, resume, activate", fires { $0.suspend(); $0.resume(); $0.activate() })
	record("source: activate, suspend, activate", fires { $0.activate(); $0.suspend(); $0.activate() })

	let fired = DispatchSemaphore(value: 0)
	let timer = DispatchSource.makeTimerSource()
	weak var weakTimer: DispatchSourceTimer? = timer
	timer.schedule(deadline: .now())
	timer.setEventHandler(handler: DispatchWorkItem { fired.signal() })
	timer.activate()
	record("timer with a work item handler", fired.wait(timeout: .now() + 5))
	expect(weakTimer === timer, "source protocols are class-bound")
	timer.cancel()
}

// MARK: queues

func queues() {
	expect(DispatchQueue.main === DispatchQueue.main, "main identity")
	expect(DispatchQueue.global() === DispatchQueue.global(qos: .default), "global identity")
	expect(DispatchQueue.global(qos: .unspecified) === DispatchQueue.global(), "unspecified is the default queue")
	let interactive = DispatchQueue.global(qos: .userInteractive), high = DispatchQueue.global(priority: .high)
	if simulatedOS(8) {
		expect(interactive !== high && interactive.qos.qosClass == .userInteractive, "QoS queue on iOS 8")
		for qos: DispatchQoS.QoSClass in [.userInteractive, .userInitiated, .default, .utility, .background] {
			let native = CDispatch.dispatch_get_global_queue(Int(qos.rawValue.rawValue), 0)
			expect(DispatchQueue.global(qos: qos).label == String(cString: CDispatch.dispatch_queue_get_label(native)), "QoS \(qos)")
		}
	} else {
		expect(interactive === high, "nearest priority before iOS 8")
	}

	let count = DispatchSemaphore(value: 0)
	DispatchQueue.concurrentPerform(iterations: 100) { _ in count.signal() }
	for _ in 0..<100 { expect(count.wait(timeout: .now()) == .success, "concurrentPerform iterations") }

	let target = DispatchQueue(label: "target"), queue = DispatchQueue(label: "queue", target: target), key = DispatchSpecificKey<Int>()
	target.setSpecific(key: key, value: 7)
	record("specific through the target", queue.sync { DispatchQueue.getSpecific(key: key) ?? 0 })
	let inactive = DispatchQueue(label: "inactive", attributes: .initiallyInactive)
	inactive.setTarget(queue: nil)
	inactive.activate()
	inactive.sync {}

	record("QoS raw value", DispatchQoS.QoSClass.utility.rawValue.rawValue)
	record("QoS from raw value", DispatchQoS.QoSClass(rawValue: qos_class_t(rawValue: 0x19)) as Any)
	record("QoS from an unknown raw value", DispatchQoS.QoSClass(rawValue: qos_class_t(rawValue: 1)) as Any)
}

func preconditions() {
	dispatchPrecondition(condition: .onQueue(.main))
	let queue = DispatchQueue(label: "queue")
	queue.sync { dispatchPrecondition(condition: .onQueue(queue)) }
	let done = DispatchSemaphore(value: 0)
	queue.async {
		dispatchPrecondition(condition: .onQueue(queue))
		dispatchPrecondition(condition: .notOnQueue(.main))
		// libdispatch's own checks trap, so only the overlay's can be asked for a failure.
		if !simulatedOS(10) { expect(!_dispatchPreconditionTest(.onQueue(.main)), "off the main queue") }
		done.signal()
	}
	done.wait()
	if !simulatedOS(10) { expect(!_dispatchPreconditionTest(.notOnQueue(.main)), "on the main queue") }
	record("preconditions", "hold")
}

func channels() {
	let queue = DispatchQueue(label: "io")
	record("relative path", DispatchIO(type: .stream, path: "relative", oflag: O_RDONLY, mode: 0, queue: queue) { _ in } == nil)
	let closed = DispatchSemaphore(value: 0)
	do {
		let channel = DispatchIO(type: .stream, path: "/dev/null", oflag: O_RDONLY, mode: 0, queue: queue) { _ in closed.signal() }
		record("absolute path", channel != nil)
		channel?.close()
	}
	record("channel closes", closed.wait(timeout: .now() + 5))
}

// MARK: time

func times() {
	record("interval ==", [DispatchTimeInterval.seconds(1) == .milliseconds(1000), .never == .never, .never == .seconds(Int.max),
	                       DispatchTimeInterval.seconds(Int.max) == .milliseconds(Int.max)])
	expect([DispatchTimeInterval.seconds(1)].contains(.nanoseconds(1_000_000_000)), "Equatable")
	let start = DispatchTime(uptimeNanoseconds: 5_000_000_000), end = start + .milliseconds(1500)
	expect(start.distance(to: end) == .milliseconds(1500), "distance")
	expect(end.distance(to: start) == .milliseconds(-1500), "negative distance")
	expect(start.distance(to: start) == .nanoseconds(0), "zero distance")
	expect(start.distance(to: .distantFuture) == .never, "distance to distantFuture")
	expect(start.advanced(by: start.distance(to: end)) == end, "advanced")
	expect(start.advanced(by: .never) == .distantFuture, "advanced by never")
	expect(start + .seconds(Int.max) == .distantFuture, "overflowing sum")
	expect(DispatchTime.now() + Double.infinity == .distantFuture, "infinite seconds")
	let wall = DispatchWallTime(timespec: timespec(tv_sec: 100, tv_nsec: 0))
	expect(wall < wall + 1 && wall < .distantFuture && !(DispatchWallTime.distantFuture < wall), "wall order")
}

setvbuf(stdout, nil, _IOLBF, 0)
workItemRuns(); workItemCancelledBeforeRunning(); workItemCancelledWhileRunning(); workItemPerform()
workItemDestroyedWithoutRunning(); workItemElsewhere()
barriers(); syncResults(); sources(); queues(); preconditions(); channels(); times()
