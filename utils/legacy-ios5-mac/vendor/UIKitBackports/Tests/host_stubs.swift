// Stand-ins the portable engine sources need when they are compiled without the UIKit bridge.
import Foundation

enum LegacyAutoLayout {
    static func ensureInstalled() {}
    static var isActive: Bool { false }
}
func retainNativeAPIBootstrap() {}

#if !canImport(UIKit)
/// The engine's debug-only diagnostics downcast layout items to `UIView`. Host builds have no UIKit,
/// so provide the minimal stand-in they need; nothing in the measured code path uses it.
public class UIView {
    public var window: UIWindow? { return nil }
}
public class UIWindow {
    public var screen: UIScreen { return UIScreen.main }
}
public class UIScreen {
    public static let main = UIScreen()
    public var scale: Double { return 1 }
}
#endif

#if !canImport(ObjectiveC)
/// corelibs Foundation has no Objective-C exceptions; a raise ends the test program with its reason.
struct NSException {
    let name: NSExceptionName, reason: String?
    init(name: NSExceptionName, reason: String?, userInfo: [AnyHashable: Any]?) {
        self.name = name
        self.reason = reason
    }
    func raise() { fatalError("\(name.rawValue): \(reason ?? "")") }
}
extension NSExceptionName {
    static let invalidArgumentException = NSExceptionName(rawValue: "NSInvalidArgumentException")
}
#endif
