// Which item owns a constraint, and what happens to it when the item tree changes.
//
// UIKit installs an activated constraint on the closest common ancestor of its items, refuses one whose items
// have none, and drops the constraints an ancestor holds on a view when that view leaves it. Also the other questions
// the UIKit bridge asks about a constraint's place in the tree, kept here so the host suites can run them.
//
// Author-owned toolchain integration. See THIRD-PARTY-NOTICES.md.
import Foundation

extension LegacyLayoutItem {

    /// Whether this item is `ancestor` or below it.
    func layoutIsInside(_ ancestor: LegacyLayoutItem) -> Bool {
        var current: LegacyLayoutItem? = self
        while let item = current {
            if item === ancestor { return true }
            current = item.layoutSuperitem
        }
        return false
    }
}

extension RRLayoutConstraint {

    /// The item UIKit would install this constraint on: the closest common ancestor of its items (an item counts as
    /// its own ancestor), or `nil` when there is none.
    var closestCommonAncestor: LegacyLayoutItem? {
        guard let first = firstItem as? LegacyLayoutItem else { return nil }
        guard let second = secondItem as? LegacyLayoutItem else { return secondItem == nil ? first : nil }
        var candidate: LegacyLayoutItem? = first
        while let item = candidate {
            if second.layoutIsInside(item) { return item }
            candidate = item.layoutSuperitem
        }
        return nil
    }

    /// UIKit's reason for the `NSGenericException` raised when a constraint without a common ancestor is activated.
    var noCommonAncestorReason: String {
        func describe(_ item: Any?, _ attribute: RRLayoutAttribute) -> String {
            item.map { "\"\(type(of: $0)).\(attribute)\"" } ?? "(null)"
        }
        return "Unable to activate constraint with anchors \(describe(firstItem, firstAttribute)) and "
            + "\(describe(secondItem, secondAttribute)) because they have no common ancestor.  "
            + "Does the constraint or its anchors reference items in different view hierarchies?  That's illegal."
    }

    /// Whether the constraint equates the bottom edges of two items, inset by margins or not (`V:[content]-|`). In a
    /// scroll view that is what lets the content decide the content size.
    func equatesBottoms(of a: LegacyLayoutItem, and b: LegacyLayoutItem) -> Bool {
        guard relation == .equal, firstAttribute.ignoringMargins == .bottom, secondAttribute.ignoringMargins == .bottom
        else { return false }
        let first = firstItem as AnyObject?, second = secondItem as AnyObject?
        return (first === a && second === b) || (first === b && second === a)
    }

    /// Whether the constraint refers to `item` or anything below it.
    func refers(into item: LegacyLayoutItem) -> Bool {
        (firstItem as? LegacyLayoutItem)?.layoutIsInside(item) == true
            || (secondItem as? LegacyLayoutItem)?.layoutIsInside(item) == true
    }
}

extension Array where Element == RRLayoutConstraint {

    /// Removes and returns the constraints that refer into `item`, which is leaving the view this list belongs to.
    ///
    /// Leaves the list of a view that is deallocating alone (a weak reference to one reads nil): it is about to be freed,
    /// and searching it once per subview would make closing a large screen quadratic.
    mutating func removeAll(referringInto item: LegacyLayoutItem) -> [RRLayoutConstraint] {
        guard first?.installedOn != nil else { return [] }
        let leaving = filter { $0.refers(into: item) }
        guard !leaving.isEmpty else { return [] }
        let identifiers = Set(leaving.map { ObjectIdentifier($0) })
        removeAll { identifiers.contains(ObjectIdentifier($0)) }
        return leaving
    }
}
