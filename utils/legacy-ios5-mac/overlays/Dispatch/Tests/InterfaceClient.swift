// Type checked by check-interface.sh. Uses declarations of Apple's own Dispatch interface
// (SDK/usr/lib/swift/Dispatch.swiftmodule/*.swiftinterface) as an app would.
import Darwin
import Dispatch

struct Retry: Equatable { var delay: DispatchTimeInterval }
func contains(_ list: [DispatchTimeInterval]) -> Bool { return list.contains(.seconds(1)) }

final class Owner {
  weak var timer: DispatchSourceTimer?
  weak var source: DispatchSourceProtocol?
  private var pending: DispatchWorkItem?

  // The usual debounce, without an availability check: DispatchWorkItem works from iOS 5 here.
  func debounce(_ body: @escaping () -> Void) {
    pending?.cancel()
    let item = DispatchWorkItem(block: body)
    pending = item
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: item)
  }

  func start(on queue: DispatchQueue) {
    dispatchPrecondition(condition: .notOnQueue(queue))
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: 1)
    timer.setEventHandler { [weak timer] in timer?.cancel() }
    timer.activate()
    self.timer = timer
  }
}

func same(_ a: DispatchSourceTimer, _ b: DispatchSourceTimer) -> Bool { return a === b }
func retarget(_ queue: DispatchQueue) { queue.setTarget(queue: nil) }
func flags(_ queue: DispatchQueue) { queue.async(flags: [.barrier, .enforceQoS]) {} }
func exhaustive(_ result: DispatchTimeoutResult) -> Bool {
  switch result {
  case .success: return true
  case .timedOut: return false
  }
}
func sendable<T: Sendable>(_: T.Type) {}
func sendables() {
  sendable(DispatchQueue.self); sendable(DispatchGroup.self); sendable(DispatchSemaphore.self)
  sendable(DispatchTime.self); sendable(DispatchWallTime.self); sendable(DispatchTimeInterval.self)
}

func machSources(_ port: mach_port_t, _ queue: DispatchQueue) {
  let send: DispatchSourceMachSend = DispatchSource.makeMachSendSource(port: port, eventMask: .dead, queue: queue)
  let _: DispatchSource.MachSendEvent = send.data
  let _: mach_port_t = send.handle
  let receive: DispatchSourceMachReceive = DispatchSource.makeMachReceiveSource(port: port)
  let _: mach_port_t = receive.handle
}
func process(_ source: DispatchSourceProcess) -> pid_t { return source.handle }

@available(iOS 8.0, *)
func ios8() -> qos_class_t? {
  let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
  pressure.setEventHandler { [weak pressure] in _ = pressure?.data.contains(.critical) }
  return DispatchQoS.QoSClass(rawValue: qos_class_self())?.rawValue
}
@available(iOS 12.0, *)
func ios12(_ queue: DispatchQueue, _ item: DispatchWorkItem) { queue.asyncAndWait(execute: item) }
@available(iOS 13.0, *)
func ios13(_ a: DispatchTime, _ b: DispatchTime) -> DispatchTime { return a.advanced(by: a.distance(to: b)) }
