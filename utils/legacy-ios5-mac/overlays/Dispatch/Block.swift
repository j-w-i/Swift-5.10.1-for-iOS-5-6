//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2016 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import CDispatch

public struct DispatchWorkItemFlags : OptionSet, RawRepresentable {
	public let rawValue: UInt
	public init(rawValue: UInt) { self.rawValue = rawValue }

	public static let barrier = DispatchWorkItemFlags(rawValue: 0x1)

	@available(macOS 10.10, iOS 5.0, *)
	public static let detached = DispatchWorkItemFlags(rawValue: 0x2)

	@available(macOS 10.10, iOS 5.0, *)
	public static let assignCurrentContext = DispatchWorkItemFlags(rawValue: 0x4)

	@available(macOS 10.10, iOS 5.0, *)
	public static let noQoS = DispatchWorkItemFlags(rawValue: 0x8)

	@available(macOS 10.10, iOS 5.0, *)
	public static let inheritQoS = DispatchWorkItemFlags(rawValue: 0x10)

	@available(macOS 10.10, iOS 5.0, *)
	public static let enforceQoS = DispatchWorkItemFlags(rawValue: 0x20)
}

@available(macOS 10.10, iOS 5.0, *)
public class DispatchWorkItem {
	internal var _block: _DispatchBlock

	// Before iOS 8 only: the state behind `_block`, which is then an ordinary block that runs it.
	internal let _legacy: _LegacyWorkItem?

	// Before iOS 8 only: libdispatch cannot see the barrier flag in `_block`, so DispatchQueue has to
	// submit it with the barrier functions.
	internal let _needsBarrierSubmission: Bool

	public init(qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [], block: @escaping @convention(block) () -> ()) {
		if #available(iOS 8.0, *) {
			_block = dispatch_block_create_with_qos_class(numericCast(flags.rawValue),
				qos.qosClass._osClass.rawValue, Int32(qos.relativePriority), block)
			_legacy = nil
			_needsBarrierSubmission = false
		} else {
			let legacy = _LegacyWorkItem(block)
			_block = { legacy.run() }
			_legacy = legacy
			_needsBarrierSubmission = flags.contains(.barrier)
		}
	}

	// For DispatchQueue.sync(flags:execute:): a block without a QoS of its own, not even an unspecified one.
	@available(iOS 8.0, *)
	internal init(_flagsOnly flags: DispatchWorkItemFlags, _ block: @escaping _DispatchBlock) {
		_block = dispatch_block_create(numericCast(flags.rawValue), block)
		_legacy = nil
		_needsBarrierSubmission = false
	}

	public func perform() {
		_block()
	}

	private func _wait(until time: dispatch_time_t) -> Bool {
		if #available(iOS 8.0, *) {
			return dispatch_block_wait(_block, time) == 0
		}
		return dispatch_group_wait(_legacy!.group.__wrapped, time) == 0
	}

	public func wait() {
		_ = _wait(until: DispatchTime.distantFuture.rawValue)
	}

	public func wait(timeout: DispatchTime) -> DispatchTimeoutResult {
		return _wait(until: timeout.rawValue) ? .success : .timedOut
	}

	public func wait(wallTimeout: DispatchWallTime) -> DispatchTimeoutResult {
		return _wait(until: wallTimeout.rawValue) ? .success : .timedOut
	}

	public func notify(
		qos: DispatchQoS = .unspecified,
		flags: DispatchWorkItemFlags = [],
		queue: DispatchQueue,
		execute: @escaping @convention(block) () -> ())
	{
		if qos != .unspecified || !flags.isEmpty {
			notify(queue: queue, execute: DispatchWorkItem(qos: qos, flags: flags, block: execute))
		} else {
			_notify(queue: queue, execute)
		}
	}

	public func notify(queue: DispatchQueue, execute: DispatchWorkItem) {
		_notify(queue: queue, execute._block)
	}

	private func _notify(queue: DispatchQueue, _ block: @escaping _DispatchBlock) {
		if #available(iOS 8.0, *) {
			dispatch_block_notify(_block, queue.__wrapped, block)
		} else {
			CDispatch.dispatch_group_notify(_legacy!.group.__wrapped, queue.__wrapped, block)
		}
	}

	public func cancel() {
		if #available(iOS 8.0, *) {
			dispatch_block_cancel(_block)
		} else {
			_legacy!.cancel()
		}
	}

	public var isCancelled: Bool {
		if #available(iOS 8.0, *) {
			return dispatch_block_testcancel(_block) != 0
		}
		return _legacy!.isCancelled
	}
}

/// The dispatch_block_t typealias is different from usual closures in that it
/// uses @convention(block). This is to avoid unnecessary bridging between
/// C blocks and Swift closures, which interferes with dispatch APIs that depend
/// on the referential identity of a block. Particularly, dispatch_block_create.
internal typealias _DispatchBlock = @convention(block) () -> Void
internal typealias dispatch_block_t = @convention(block) () -> Void
