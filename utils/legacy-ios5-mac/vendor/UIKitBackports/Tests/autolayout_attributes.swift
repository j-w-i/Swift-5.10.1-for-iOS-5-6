// Margin and baseline attributes, constraint ownership, and nib constraint decoding.
// Built and run by run-autolayout-tests.sh.
import Foundation
import CoreGraphics

/// A child of `root` with the given size, plus the constraints under test (installed on the root).
func solve(_ direction: RRLayoutDirection = .leftToRight, root: FakeItem, child: FakeItem,
           _ constraints: [RRLayoutConstraint]) -> CGRect {
    root.children = [child]
    root.constraints = constraints
    _ = LegacyLayoutEngine(direction: direction).layout(root)
    return child.frame
}
func expect(_ actual: CGRect, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ name: String) {
    let wanted = CGRect(x: x, y: y, width: width, height: height)
    check(abs(actual.minX - x) < 0.001 && abs(actual.minY - y) < 0.001 && abs(actual.width - width) < 0.001
        && abs(actual.height - height) < 0.001, "\(name): \(actual) != \(wanted)")
}

// MARK: Attribute values and pairing

// NSLayoutConstraint.h, iOS 15.6 SDK.
let rawValues: [(RRLayoutAttribute, Int)] = [
    (.leftMargin, 13), (.rightMargin, 14), (.topMargin, 15), (.bottomMargin, 16), (.leadingMargin, 17),
    (.trailingMargin, 18), (.centerXWithinMargins, 19), (.centerYWithinMargins, 20)
]
for (attribute, value) in rawValues { checkEqual(attribute.rawValue, value, "raw value of \(attribute)") }

let legal: [(RRLayoutAttribute, RRLayoutAttribute)] = [
    (.leading, .leadingMargin), (.left, .rightMargin), (.top, .bottomMargin), (.centerX, .centerXWithinMargins),
    (.centerXWithinMargins, .trailing), (.firstBaseline, .top), (.firstBaseline, .topMargin),
    (.firstBaseline, .lastBaseline), (.lastBaseline, .bottom), (.width, .height)
]
let illegal: [(RRLayoutAttribute, RRLayoutAttribute)] = [
    (.leading, .leftMargin), (.left, .leadingMargin), (.top, .leadingMargin), (.width, .leadingMargin),
    (.firstBaseline, .left), (.firstBaseline, .height)
]
for (a, b) in legal { check(RRLayoutConstraint.isLegalPairing(first: a, second: b), "\(a) x \(b) must be legal") }
for (a, b) in illegal { check(!RRLayoutConstraint.isLegalPairing(first: a, second: b), "\(a) x \(b) must be illegal") }

// MARK: Margins

func marginTree() -> (FakeItem, FakeItem) {
    let root = FakeItem("root", frame: CGRect(x: 40, y: 50, width: 300, height: 200))
    root.margins = LegacyLayoutMargins(top: 5, left: 10, bottom: 15, right: 20)
    return (root, FakeItem("child", frame: .zero, parent: root))
}
do {
    let (root, child) = marginTree()
    func edges(_ leading: RRLayoutAttribute, _ trailing: RRLayoutAttribute) -> [RRLayoutConstraint] {
        [makeConstraint(child, leading == .leadingMargin ? .leading : .left, .equal, root, leading, 1),
         makeConstraint(child, trailing == .trailingMargin ? .trailing : .right, .equal, root, trailing, -2),
         makeConstraint(child, .top, .equal, root, .topMargin, 0),
         makeConstraint(child, .bottom, .equal, root, .bottomMargin, 0)]
    }
    expect(solve(root: root, child: child, edges(.leadingMargin, .trailingMargin)), 11, 5, 267, 180, "margins, LTR")
    // The margins are physical; leading/trailing and the constants mirror.
    expect(solve(.rightToLeft, root: root, child: child, edges(.leadingMargin, .trailingMargin)),
           12, 5, 267, 180, "leading/trailing margins, RTL")
    expect(solve(.rightToLeft, root: root, child: child, edges(.leftMargin, .rightMargin)),
           11, 5, 267, 180, "left/right margins, RTL")
    expect(solve(root: root, child: child, [
        makeConstraint(child, .centerX, .equal, root, .centerXWithinMargins, 0),
        makeConstraint(child, .centerY, .equal, root, .centerYWithinMargins, 0),
        makeConstraint(child, .width, .equal, nil, .notAnAttribute, 40),
        makeConstraint(child, .height, .equal, nil, .notAnAttribute, 20)
    ]), 125, 85, 40, 20, "centered within margins")

    // The same engine must notice a margin change: nothing else about the constraints differs.
    root.constraints = edges(.leadingMargin, .trailingMargin)
    let engine = LegacyLayoutEngine()
    _ = engine.layout(root)
    root.margins.left = 30
    _ = engine.layout(root)
    expect(child.frame, 31, 5, 247, 180, "margins changed between passes")
}

// MARK: Baselines

do {
    let root = FakeItem("root", frame: CGRect(x: 0, y: 0, width: 300, height: 200))
    let label = FakeItem("label", frame: .zero, parent: root)
    label.firstBaselineOffset = 16
    label.lastBaselineOffset = 4
    func rows(_ attribute: RRLayoutAttribute, _ other: RRLayoutAttribute, _ constant: CGFloat) -> [RRLayoutConstraint] {
        [makeConstraint(label, attribute, .equal, root, other, constant),
         makeConstraint(label, .left, .equal, root, .left, 0),
         makeConstraint(label, .width, .equal, nil, .notAnAttribute, 50),
         makeConstraint(label, .height, .equal, nil, .notAnAttribute, 20)]
    }
    expect(solve(root: root, child: label, rows(.firstBaseline, .top, 30)), 0, 14, 50, 20, "first baseline to top")
    expect(solve(root: root, child: label, rows(.firstBaseline, .topMargin, 30)), 0, 22, 50, 20, "first baseline to margin")
    expect(solve(root: root, child: label, rows(.lastBaseline, .bottom, -10)), 0, 174, 50, 20, "last baseline to bottom")
    let engine = LegacyLayoutEngine()
    _ = engine.layout(root)
    label.lastBaselineOffset = 6      // a new font
    _ = engine.layout(root)
    expect(label.frame, 0, 176, 50, 20, "baseline changed between passes")
}

// MARK: Ownership

do {
    let root = FakeItem("root", frame: .zero), left = FakeItem("left", frame: .zero, parent: root)
    let right = FakeItem("right", frame: .zero, parent: root), leaf = FakeItem("leaf", frame: .zero, parent: left)
    let stranger = FakeItem("stranger", frame: .zero)
    func ancestor(_ a: FakeItem, _ b: FakeItem?) -> FakeItem? {
        makeConstraint(a, .width, .equal, b, b == nil ? .notAnAttribute : .width, 0).closestCommonAncestor as? FakeItem
    }
    check(ancestor(leaf, right) === root, "siblings' subtrees meet at the root")
    check(ancestor(leaf, left) === left && ancestor(left, leaf) === left, "an item is its own ancestor")
    check(ancestor(leaf, nil) === leaf, "a constant constraint belongs to its item")
    check(ancestor(leaf, stranger) == nil, "separate trees have no common ancestor")
    let reason = makeConstraint(leaf, .leading, .equal, stranger, .trailing, 0).noCommonAncestorReason
    check(reason.hasPrefix("Unable to activate constraint with anchors") && reason.contains("leading")
        && reason.contains("because they have no common ancestor."), "exception reason: \(reason)")

    let crossing = makeConstraint(leaf, .left, .equal, right, .right, 0)
    check(crossing.refers(into: left) && crossing.refers(into: right), "a constraint refers into both subtrees")
    check(!makeConstraint(right, .left, .equal, root, .left, 0).refers(into: left), "unrelated constraint")

    // The content of a scroll view is recognised with and without margins: `V:|[content]|` and `V:|-[content]-|`.
    check(makeConstraint(left, .bottom, .equal, root, .bottom, 0).equatesBottoms(of: left, and: root), "bottom to bottom")
    check(makeConstraint(root, .bottomMargin, .equal, left, .bottom, 0).equatesBottoms(of: left, and: root), "bottom to margin")
    check(!makeConstraint(root, .bottom, .greaterThanOrEqual, left, .bottom, 0).equatesBottoms(of: left, and: root)
        && !makeConstraint(left, .bottom, .equal, root, .top, 0).equatesBottoms(of: left, and: root)
        && !makeConstraint(left, .bottom, .equal, right, .bottom, 0).equatesBottoms(of: left, and: root), "not a content bottom")

    // What removing `left` takes from the root's list.
    let kept = makeConstraint(right, .left, .equal, root, .left, 0)
    let installed = [makeConstraint(left, .top, .equal, root, .top, 0), kept, crossing]
    for constraint in installed { constraint.installedOn = root }
    var list = installed
    let removed = list.removeAll(referringInto: left)
    check(removed.count == 2 && removed[0] === installed[0] && removed[1] === crossing, "constraints into the subtree go")
    check(list.count == 1 && list[0] === kept, "the others stay")

    // A view gives up its subviews while it deallocates; its own list must not be searched for each of them.
    final class Owner {
        var list: [RRLayoutConstraint]
        let subview: FakeItem
        static var searched: Int?
        init(_ list: [RRLayoutConstraint], _ subview: FakeItem) { self.list = list; self.subview = subview }
        deinit { Self.searched = list.removeAll(referringInto: subview).count }
    }
    do {
        let owner = Owner(installed, left)
        for constraint in installed { constraint.installedOn = owner }
    }
    checkEqual(Owner.searched, 0, "constraints searched for a deallocating owner")
}

// MARK: Nib decoding

/// Archives the keys a compiled nib stores for one constraint.
final class ArchivedConstraint: NSObject, NSCoding {
    static var integers: [String: Int] = [:], doubles: [String: Double] = [:]
    static var decoded: RRLayoutConstraint?
    override init() {}
    func encode(with coder: NSCoder) {
        for (key, value) in Self.integers { coder.encode(value, forKey: key) }
        for (key, value) in Self.doubles { coder.encode(value, forKey: key) }
        coder.encode(ArchivedItem(), forKey: "NSFirstItem")
        coder.encode(ArchivedItem(), forKey: "NSSecondItem")
        coder.encode("edge" as NSString, forKey: "NSLayoutIdentifier")
        coder.encode(true, forKey: "NSShouldBeArchived")
    }
    init?(coder: NSCoder) {
        Self.decoded = LegacyAutoLayoutNibCoding.constraint(from: coder)
    }
}
final class ArchivedItem: NSObject, NSCoding {
    static var alive: [ArchivedItem] = []      // a constraint does not retain its items
    override init() {}
    func encode(with coder: NSCoder) {}
    init?(coder: NSCoder) { super.init(); Self.alive.append(self) }
}
func decode(_ integers: [String: Int], _ doubles: [String: Double] = [:]) throws -> RRLayoutConstraint? {
    ArchivedConstraint.integers = integers
    ArchivedConstraint.doubles = doubles
    ArchivedConstraint.decoded = nil
    let data = try NSKeyedArchiver.archivedData(withRootObject: ArchivedConstraint(), requiringSecureCoding: false)
    let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
    unarchiver.requiresSecureCoding = false
    _ = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
    return ArchivedConstraint.decoded
}
let plain = try decode(["NSFirstAttribute": 5, "NSSecondAttribute": 6, "NSRelation": 1, "NSPriority": 750],
                       ["NSConstant": 12.5, "NSMultiplier": 0.5])
checkEqual(plain?.firstAttribute, .leading, "first attribute")
checkEqual(plain?.secondAttribute, .trailing, "second attribute")
checkEqual(plain?.relation, .greaterThanOrEqual, "relation")
checkEqual(plain?.priority, 750, "priority")
checkEqual(plain?.constant, 12.5, "constant")
checkEqual(plain?.multiplier, 0.5, "multiplier")
checkEqual(plain?.identifier, "edge", "identifier")
checkEqual(plain?.shouldBeArchived, true, "shouldBeArchived")
let margin = try decode(["NSFirstAttribute": 5, "NSSecondAttribute": 5, "NSSecondAttributeV2": 17], ["NSConstant": 8, "NSConstantV2": 0])
checkEqual(margin?.secondAttribute, .leadingMargin, "the V2 margin attribute wins")
checkEqual(margin?.constant, 0, "the V2 constant wins")
checkEqual(margin?.priority, 1000, "priority defaults to required")
check(try decode(["NSFirstAttribute": 5, "NSSecondAttribute": 3]) == nil, "an illegal pairing is skipped")

if harnessFailures == 0 { print("PASS: margins, baselines, constraint ownership and nib constraint decoding"); exit(0) }
print("FAIL: \(harnessFailures) attribute/ownership/nib failures")
exit(1)
