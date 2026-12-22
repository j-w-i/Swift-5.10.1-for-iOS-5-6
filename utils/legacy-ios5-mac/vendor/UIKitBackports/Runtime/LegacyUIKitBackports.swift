// Author-owned toolchain integration. See THIRD-PARTY-NOTICES.md.
import ObjectiveC
import CUIKitBackports

@_cdecl("UICLegacyInitializeAutoLayout")
public func _uicLegacyInitializeAutoLayout() {
    LegacyAutoLayout.ensureInstalled()
    UICInstallConstraintClassMethods()
}

/// The view UIKit would install `constraint` on: the closest common ancestor of
/// the two items (or the first item for a single-item constraint).
///
/// Nonisolated on purpose: the public shims that call it are ordinary
/// synchronous UIKit calls (see LegacyAutoLayoutIOS5.swift).
private func _uicConstraintOwner(_ constraint: NSLayoutConstraint) -> UIView? {
    guard let first = constraint.firstItem as? UIView else { return nil }
    guard let second = constraint.secondItem as? UIView else { return first }
    var ancestor: UIView? = first
    while let candidate = ancestor {
        var other: UIView? = second
        while let next = other { if next === candidate { return candidate }; other = next.superview }
        ancestor = candidate.superview
    }
    return nil
}

/// Built once: activation runs for every constraint of every cell an app creates.
private enum ActivationSelector {
    static let isActive = NSSelectorFromString("isActive")
    static let setActive = NSSelectorFromString("setActive:")
}

// `NSLayoutConstraint` is the public type throughout. On iOS 5 the class is
// registered by the runtime bridge (NativeAPIBridge.swift) and the instances app
// code holds are genuine instances of that class. On iOS 6+ the class is UIKit's
// own. Either way every entry point dispatches by selector.
//
// The members are deliberately not `@MainActor` (see LegacyAutoLayoutIOS5.swift).
public extension NSLayoutConstraint {

    /// Backport of `NSLayoutConstraint.isActive` (iOS 8).
    @available(iOS, introduced: 5.0, obsoleted: 8.0)
    @_disfavoredOverload
    var isActive: Bool {
        get {
            // UIKit from iOS 8 and the runtime class on iOS 5 implement the property.
            let selector = ActivationSelector.isActive
            if let method = class_getInstanceMethod(type(of: self), selector) {
                typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
                return unsafeBitCast(method_getImplementation(method), to: Getter.self)(self, selector)
            }
            // iOS 6/7: active means installed, on the first item or anything above it.
            var candidate = firstItem as? UIView
            while let view = candidate {
                if view.constraints.contains(where: { $0 === self }) { return true }
                candidate = view.superview
            }
            return false
        }
        set {
            let selector = ActivationSelector.setActive
            if let method = class_getInstanceMethod(type(of: self), selector) {
                typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(method_getImplementation(method), to: Setter.self)(self, selector, newValue)
            } else if let owner = _uicConstraintOwner(self) {
                // iOS 6/7: UIKit has constraints but no `isActive` property yet.
                let ownerSelector = NSSelectorFromString(newValue ? "addConstraint:" : "removeConstraint:")
                _ = owner.perform(ownerSelector, with: self)
            } else if newValue {
                NSException(name: .genericException, reason: "Unable to activate constraint \(self) because its items have no common ancestor.  Does the constraint reference items in different view hierarchies?  That's illegal.", userInfo: nil).raise()
            }
        }
    }

    /// Backport of `NSLayoutConstraint.activate(_:)` (iOS 8).
    @available(iOS, introduced: 5.0, obsoleted: 8.0)
    @_disfavoredOverload
    class func activate(_ constraints: [NSLayoutConstraint]) { for constraint in constraints { constraint.isActive = true } }

    /// Backport of `NSLayoutConstraint.deactivate(_:)` (iOS 8).
    @available(iOS, introduced: 5.0, obsoleted: 8.0)
    @_disfavoredOverload
    class func deactivate(_ constraints: [NSLayoutConstraint]) { for constraint in constraints { constraint.isActive = false } }
}
