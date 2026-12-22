// Compiled into the overlay by ../run-tests.sh: the simulated system version, and what the overlay uses from
// Darwin that Glibc lacks.
import Glibc
import _SwiftDispatchOverlayShims

private let simulatedVersion = Int(String(cString: getenv("SIMULATED_IOS")!))!
public func simulatedOS(_ major: Int) -> Bool { return simulatedVersion >= major }

public struct qos_class_t {
	public let rawValue: UInt32
	public init(rawValue: UInt32) { self.rawValue = rawValue }
}

func pthread_main_np() -> Int32 { return is_main_thread() }
