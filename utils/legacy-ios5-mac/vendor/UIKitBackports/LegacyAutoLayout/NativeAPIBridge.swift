import UIKit
import ObjectiveC

// Kept for source compatibility with older package revisions that linked a
// separate bootstrap object; registration now happens from Swift.
internal func retainNativeAPIBootstrap() {}

// Registered as NSLayoutConstraint only when UIKit does not provide the class.
// The template itself has a distinct ObjC name and is inert on native systems.
@MainActor
private final class LegacyConstraintTemplate: NSObject {
    private var model: RRLayoutConstraint {
        get { objc_getAssociatedObject(self, &nativeConstraintModelKey) as! RRLayoutConstraint }
        set { objc_setAssociatedObject(self, &nativeConstraintModelKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    @objc(initWithItem:attribute:relatedBy:toItem:attribute:multiplier:constant:)
    dynamic func initialize(_ first: AnyObject, attribute: Int, relation: Int,
                            second: AnyObject?, secondAttribute: Int,
                            multiplier: CGFloat, constant: CGFloat) -> AnyObject {
        let start = LegacyBridgeStats.begin()
        defer { if start != 0 { LegacyBridgeStats.record(start, &LegacyBridgeStats.create) } }
        model = RRLayoutConstraint(item: first, attribute: RRLayoutAttribute(rawValue: attribute)!,
            relatedBy: RRLayoutRelation(rawValue: relation)!, toItem: second,
            attribute: RRLayoutAttribute(rawValue: secondAttribute)!, multiplier: multiplier, constant: constant)
        return self
    }
    /// Nib decoding. A constraint UIKit would refuse to decode keeps the nib loadable: its model has no items, so
    /// the engine ignores it.
    @objc(initWithCoder:)
    dynamic func decode(_ coder: NSCoder) -> AnyObject {
        model = LegacyAutoLayoutNibCoding.constraint(from: coder)
            ?? RRLayoutConstraint(uncheckedItem: nil, attribute: .notAnAttribute, relatedBy: .equal, toItem: nil,
                                  attribute: .notAnAttribute, multiplier: 1, constant: 0)
        return self
    }
    @objc dynamic var firstItem: AnyObject? { model.firstItem as AnyObject? }
    @objc dynamic var secondItem: AnyObject? { model.secondItem as AnyObject? }
    @objc dynamic var firstAttribute: Int { model.firstAttribute.rawValue }
    @objc dynamic var secondAttribute: Int { model.secondAttribute.rawValue }
    @objc dynamic var relation: Int { model.relation.rawValue }
    @objc dynamic var multiplier: CGFloat { model.multiplier }
    @objc dynamic var constant: CGFloat {
        get { model.constant }
        set { model.constant = newValue; (model.firstItem as? UIView)?.legacySetNeedsUpdateConstraints() }
    }
    @objc dynamic var priority: Float {
        get { model.priority }
        set { model.priority = newValue; (model.firstItem as? UIView)?.legacySetNeedsUpdateConstraints() }
    }
    @objc dynamic var identifier: String? {
        get { model.identifier }
        set { model.identifier = newValue }
    }
    @objc dynamic var shouldBeArchived: Bool {
        get { model.shouldBeArchived }
        set { model.shouldBeArchived = newValue }
    }
    @objc(setActive:)
    dynamic func setActive(_ value: Bool) { isActive = value }

    /// Installs the constraint through the ordinary UIView API, so `-[UIView constraints]` lists this object.
    @objc dynamic var isActive: Bool {
        get { model.installedOn != nil }
        set {
            guard newValue != (model.installedOn != nil) else { return }
            let start = LegacyBridgeStats.begin()
            LegacyBridgeStats.beginActivation()
            defer {
                LegacyBridgeStats.endActivation()
                if start != 0 { LegacyBridgeStats.record(start, &LegacyBridgeStats.templateActive) }
            }
            guard newValue else {
                _ = (model.installedOn as? UIView)?.perform(LegacyHookSelector.removeConstraint_, with: self)
                return
            }
            LegacyAutoLayout.ensureInstalled()
            guard let owner = model.closestCommonAncestor as? UIView else {
                NSException(name: .genericException, reason: model.noCommonAncestorReason, userInfo: nil).raise()
                return
            }
            _ = owner.perform(LegacyHookSelector.addConstraint_, with: self)
        }
    }
}
private var nativeConstraintModelKey: UInt8 = 0
internal var nativeConstraintOwnersKey: UInt8 = 0

func legacyLayoutModel(for object: AnyObject) -> RRLayoutConstraint? {
    legacyModel(for: object)
}

internal func legacyModel(for object: AnyObject) -> RRLayoutConstraint? {
    // Hot path (public constraint API): the model is the associated object.
    if let model = objc_getAssociatedObject(object, &nativeConstraintModelKey) as? RRLayoutConstraint {
        return model
    }
    return object as? RRLayoutConstraint
}

/// Creates an `NSLayoutConstraint` whose storage is the legacy model, without
/// going through UIKit's `initWithItem:...` selector. iOS 5 has no such class, so
/// the runtime surface is ours; this keeps constraint creation independent of
/// whatever method table the class ends up with.
func legacyConstraint(item: Any?, attribute: RRLayoutAttribute,
                             relatedBy: RRLayoutRelation, toItem: Any?,
                             attribute secondAttribute: RRLayoutAttribute,
                             multiplier: CGFloat, constant: CGFloat) -> RRLayoutConstraint? {
    return RRLayoutConstraint(item: item, attribute: attribute, relatedBy: relatedBy,
                              toItem: toItem, attribute: secondAttribute,
                              multiplier: multiplier, constant: constant)
}

/// Attaches a legacy model to the runtime `NSLayoutConstraint` instance so the
/// bridge's methods (firstItem, constant, isActive, ...) report it.
/// The runtime class registered under the `NSLayoutConstraint` name. Resolved
/// once: `legacyAttach` runs for every constraint creation and `NSClassFromString`
/// is not free.
private let legacyConstraintClass: NSObject.Type? = {
    // The Objective-C runtime takes a C string, so this avoids Foundation's
    // String-to-NSString bridging. These lookups run from the image initializer,
    // where that bridging is not safe on the legacy runtime.
    objc_getClass("NSLayoutConstraint") as? NSObject.Type
}()

/// Whether `legacyConstraintClass` implements `init` (checked once).
private let legacyConstraintClassHasInit: Bool = {
    guard let cls = legacyConstraintClass else { return false }
    return class_getInstanceMethod(cls as AnyClass, NSSelectorFromString("init")) != nil
}()

func legacyAttach(model: RRLayoutConstraint) -> NSLayoutConstraint? {
    guard let cls = legacyConstraintClass, legacyConstraintClassHasInit else { return nil }
    let object = cls.init()
    objc_setAssociatedObject(object, &nativeConstraintModelKey, model, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return object as? NSLayoutConstraint
}

/// Makes `NSLayoutConstraint` usable on iOS 5, then installs the UIView bridge.
///
/// UIKit may already expose a class by that name on an OS without Auto Layout (a
/// stub), so never assume the class is absent: add the constraint surface to
/// whatever class carries the name, and create it only when there is none.
/// Swift resolves the initializer by selector, so a class lacking
/// `initWithItem:attribute:relatedBy:toItem:attribute:multiplier:constant:`
/// raises doesNotRecognizeSelector inside the caller's `init` call.
internal nonisolated func registerNativeAutoLayoutAPI() {
    guard LegacyAutoLayout.isRequired else { return }
    if LegacyBridgeStats.enabled { LegacyBridgeStats.registerNativeRuns &+= 1 }

    let existing: AnyClass? = objc_getClass("NSLayoutConstraint") as? AnyClass
    let cls: AnyClass
    if let existing = existing {
        cls = existing
    } else {
        guard let created = objc_allocateClassPair(NSObject.self, "NSLayoutConstraint", 0) else { return }
        cls = created
    }

    var count: UInt32 = 0
    if let methods = class_copyMethodList(LegacyConstraintTemplate.self, &count) {
        defer { free(methods) }
        for index in 0..<Int(count) {
            let method = methods[index]
            let selector = method_getName(method)
            // Never replace an implementation the OS already provides.
            guard class_getInstanceMethod(cls, selector) == nil else { continue }
            class_addMethod(cls, selector, method_getImplementation(method),
                            method_getTypeEncoding(method))
        }
    }

    if existing == nil { objc_registerClassPair(cls) }
    // Every entry point that registers the iOS 5 class must expose its complete
    // API. UIView's Swift shims can reach this path before UICStackView's
    // bootstrap; leaving the class factories to that separate bootstrap makes
    // OAStackView's first visual-format request raise an Objective-C exception.
    UICInstallConstraintClassMethods()
}
