// Decodes the Auto Layout payload of a nib: archived constraints and the view flags stored next to them.
//
// Portable (NSCoder only); LegacyAutoLayoutNibDecoding.swift applies the result to views. The key names are the ones
// RRAutoLayout (Copyright (c) 2012 Rolandas Razma, MIT; see LegacyAutoLayoutNibDecoding.swift) decoded, plus the
// "V2" duplicates newer versions of ibtool write.
import Foundation
import CoreGraphics

// MARK: - Archive keys

/// The NSCoder keys Apple's `NSLayoutConstraint`/`NSIBLayoutConstraint` archives use, as consumed by
/// RRAutoLayout and re-exported for callers that decode old nib payloads themselves.
///
/// Modern archives write the `…V2` duplicate keys in addition to the historical ones (same values);
/// the decoder prefers `V2` when both are present, since that is the representation current
/// NSKeyedArchiver output treats as authoritative.
enum LegacyAutoLayoutNibKey {
    static let firstItem = "NSFirstItem"
    static let firstItemV2 = "NSFirstItemV2"
    static let firstAttribute = "NSFirstAttribute"
    static let firstAttributeV2 = "NSFirstAttributeV2"
    static let secondItem = "NSSecondItem"
    static let secondItemV2 = "NSSecondItemV2"
    static let secondAttribute = "NSSecondAttribute"
    static let secondAttributeV2 = "NSSecondAttributeV2"
    static let priority = "NSPriority"
    static let priorityV2 = "NSPriorityV2"
    static let constant = "NSConstant"
    static let constantV2 = "NSConstantV2"
    static let relation = "NSRelation"
    static let relationV2 = "NSRelationV2"
    static let multiplier = "NSMultiplier"
    static let multiplierV2 = "NSMultiplierV2"

    /// The constraint identifier key. Apple uses `NSLayoutIdentifier` (iOS 7+); RRAutoLayout's
    /// `NSIdentifier` was never a real archive key.
    static let identifier = "NSLayoutIdentifier"
    static let identifierV2 = "NSLayoutIdentifierV2"

    /// `-[NSLayoutConstraint shouldBeArchived]` (iOS 6): whether the owning view should archive this
    /// constraint when the view itself is archived.
    static let shouldBeArchived = "NSShouldBeArchived"

    /// The `UIView` archive key carrying the constraint array decoded by `initWithCoder:`.
    static let viewAutolayoutConstraints = "UIViewAutolayoutConstraints"

    /// The `UIView` archive key carrying the *negation* of `translatesAutoresizingMaskIntoConstraints`.
    static let viewDoesNotTranslateAutoresizingMaskIntoConstraints =
        "UIViewDoesNotTranslateAutoresizingMaskIntoConstraints"

    /// The `UIView` archive key carrying the raw `autoresizingMask` value.
    static let viewAutoresizingMask = "UIAutoresizingMask"

    /// Historical RRAutoLayout key: never emitted by UIKit, but accepted as a fallback so payloads
    /// produced by early versions of this port still decode.
    internal static let legacyIdentifier = "NSIdentifier"
}

// MARK: - View-level archive flags

/// The view-level autoresizing flags stored in a `UIView` nib archive, when present.
///
/// Both fields are archived conditionally, so they are optional: `nil` means "the archive did not
/// carry this key", which the caller must not confuse with `false`.
struct LegacyViewArchiveFlags {
    /// Decoded value of `translatesAutoresizingMaskIntoConstraints`, or `nil` when absent.
    let translatesAutoresizingMaskIntoConstraints: Bool?
    /// Decoded raw `autoresizingMask`, or `nil` when absent.
    let autoresizingMask: UInt?

    init(translatesAutoresizingMaskIntoConstraints: Bool?, autoresizingMask: UInt?) {
        self.translatesAutoresizingMaskIntoConstraints = translatesAutoresizingMaskIntoConstraints
        self.autoresizingMask = autoresizingMask
    }
}

// MARK: - Decoding entry points

/// Decoding entry points for nib/xib constraint archives.
///
/// The decoder is deliberately permissive: a missing key means "Apple default" (priority 1000,
/// multiplier 1, relation `equal`, constant 0, attributes `notAnAttribute`) instead of a crash — old
/// nibs are the whole point of the backport and must never take the app down. Unknown or unsupported
/// keys/values are ignored.
enum LegacyAutoLayoutNibCoding {

    /// Decodes one `RRLayoutConstraint` from an Apple-style constraint archive.
    ///
    /// Modern archives carry both historical and `…V2` copies of several fields; `V2` wins when both
    /// are present. `NSShouldBeArchived` is decoded into `shouldBeArchived`; the identifier is
    /// read from `NSLayoutIdentifier` (with the historical `NSIdentifier` accepted as a fallback).
    ///
    /// - Returns: the decoded constraint, or `nil` when the archived attribute pairing is illegal
    ///   (UIKit's initialiser raises for those; the decoder skips them instead of crashing).
    /// - Note: which of the two `Any?` items ends up as `firstItem`/`secondItem` is exactly what the
    ///   archive says; the engine normalises it per `RRLayoutConstraint` semantics.
    static func constraint(from decoder: NSCoder) -> RRLayoutConstraint? {
        let fields = decodedFields(from: decoder)

        // UIKit raises NSInvalidArgumentException from `-[NSLayoutConstraint initWithCoder:]` for an
        // archived constraint whose attributes form an illegal pairing. The backport must never crash
        // on legacy nib input, so the invalid entry is skipped.
        guard RRLayoutConstraint.validationError(item: fields.firstItem, attribute: fields.firstAttribute,
                                                 toItem: fields.secondItem, attribute: fields.secondAttribute) == nil
        else { return nil }

        let constraint = RRLayoutConstraint(
            item: fields.firstItem,
            attribute: fields.firstAttribute,
            relatedBy: fields.relation,
            toItem: fields.secondItem,
            attribute: fields.secondAttribute,
            multiplier: fields.multiplier,
            constant: fields.constant
        )
        constraint.priority = fields.priority
        constraint.identifier = fields.identifier
        constraint.shouldBeArchived = fields.shouldBeArchived
        return constraint
    }

    /// The objects in a `UIViewAutolayoutConstraints` payload (the archive's own instances, which outlets also refer
    /// to). Normally an array; a single constraint is tolerated. Empty when the archive does not contain the key.
    static func constraintObjects(from decoder: NSCoder) -> [AnyObject] {
        guard decoder.containsValue(forKey: LegacyAutoLayoutNibKey.viewAutolayoutConstraints),
              let payload = decoder.decodeObject(forKey: LegacyAutoLayoutNibKey.viewAutolayoutConstraints) else { return [] }
        return payload as? [AnyObject] ?? [payload as AnyObject]
    }

    // MARK: Decoded field bundle

    /// All fields decoded from one archived constraint, with Apple's defaults applied.
    private struct LegacyDecodedConstraintFields {
        let firstItem: Any?
        let secondItem: Any?
        let firstAttribute: RRLayoutAttribute
        let secondAttribute: RRLayoutAttribute
        let relation: RRLayoutRelation
        let priority: RRLayoutPriority
        let constant: CGFloat
        let multiplier: CGFloat
        let identifier: String?
        let shouldBeArchived: Bool
    }

    private static func decodedFields(from decoder: NSCoder) -> LegacyDecodedConstraintFields {
        LegacyDecodedConstraintFields(
            firstItem: decodeItem(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.firstItemV2,
                fallbackKey: LegacyAutoLayoutNibKey.firstItem
            ),
            secondItem: decodeItem(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.secondItemV2,
                fallbackKey: LegacyAutoLayoutNibKey.secondItem
            ),
            firstAttribute: decodeAttribute(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.firstAttributeV2,
                fallbackKey: LegacyAutoLayoutNibKey.firstAttribute
            ),
            secondAttribute: decodeAttribute(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.secondAttributeV2,
                fallbackKey: LegacyAutoLayoutNibKey.secondAttribute
            ),
            relation: decodeRelation(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.relationV2,
                fallbackKey: LegacyAutoLayoutNibKey.relation
            ),
            priority: decodePriority(from: decoder),
            constant: decodeCGFloat(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.constantV2,
                fallbackKey: LegacyAutoLayoutNibKey.constant,
                default: 0
            ),
            multiplier: decodeCGFloat(
                decoder,
                preferredKey: LegacyAutoLayoutNibKey.multiplierV2,
                fallbackKey: LegacyAutoLayoutNibKey.multiplier,
                default: 1
            ),
            identifier: decodeIdentifier(from: decoder),
            shouldBeArchived: decodeShouldBeArchived(from: decoder)
        )
    }

    /// Decodes the view-level autoresizing flags from a `UIView` nib archive, when present.
    ///
    /// `UIViewDoesNotTranslateAutoresizingMaskIntoConstraints` is the *negation* of
    /// `translatesAutoresizingMaskIntoConstraints` (as archived by UIKit), so it is inverted here.
    static func viewFlags(from decoder: NSCoder) -> LegacyViewArchiveFlags {
        var translatesAutoresizingMaskIntoConstraints: Bool?
        if decoder.containsValue(
            forKey: LegacyAutoLayoutNibKey.viewDoesNotTranslateAutoresizingMaskIntoConstraints
        ) {
            translatesAutoresizingMaskIntoConstraints = !decoder.decodeBool(
                forKey: LegacyAutoLayoutNibKey.viewDoesNotTranslateAutoresizingMaskIntoConstraints
            )
        }

        var autoresizingMask: UInt?
        if decoder.containsValue(forKey: LegacyAutoLayoutNibKey.viewAutoresizingMask) {
            let rawValue = decoder.decodeInteger(forKey: LegacyAutoLayoutNibKey.viewAutoresizingMask)
            // OptionSet raw values are non-negative; tolerate a signed archive value by truncation.
            autoresizingMask = UInt(truncatingIfNeeded: rawValue)
        }

        return LegacyViewArchiveFlags(
            translatesAutoresizingMaskIntoConstraints: translatesAutoresizingMaskIntoConstraints,
            autoresizingMask: autoresizingMask
        )
    }

    // MARK: Key-by-key tolerant decoding

    /// Picks the `V2` key when the archive has it, otherwise the historical key.
    private static func chosenKey(in decoder: NSCoder, v2Key: String, plainKey: String) -> String? {
        if decoder.containsValue(forKey: v2Key) {
            return v2Key
        }
        if decoder.containsValue(forKey: plainKey) {
            return plainKey
        }
        return nil
    }

    private static func decodeItem(_ decoder: NSCoder, preferredKey: String, fallbackKey: String) -> Any? {
        guard let key = chosenKey(in: decoder, v2Key: preferredKey, plainKey: fallbackKey) else {
            return nil
        }
        let item = decoder.decodeObject(forKey: key)
        // Old archives sometimes encode "no item" as NSNull instead of omitting the key.
        if item is NSNull { return nil }
        return item
    }

    private static func decodeAttribute(
        _ decoder: NSCoder,
        preferredKey: String,
        fallbackKey: String
    ) -> RRLayoutAttribute {
        guard let key = chosenKey(in: decoder, v2Key: preferredKey, plainKey: fallbackKey) else {
            return .notAnAttribute
        }
        let rawValue = decoder.decodeInteger(forKey: key)
        return RRLayoutAttribute(rawValue: rawValue) ?? .notAnAttribute
    }

    private static func decodeRelation(
        _ decoder: NSCoder,
        preferredKey: String,
        fallbackKey: String
    ) -> RRLayoutRelation {
        guard let key = chosenKey(in: decoder, v2Key: preferredKey, plainKey: fallbackKey) else {
            return .equal
        }
        let rawValue = decoder.decodeInteger(forKey: key)
        return RRLayoutRelation(rawValue: rawValue) ?? .equal
    }

    /// Priorities are archived as an integer (`NSPriority = 250` for a `250.5` constraint: UIKit itself loses the
    /// fractional part).
    private static func decodePriority(from decoder: NSCoder) -> RRLayoutPriority {
        guard let key = chosenKey(
            in: decoder,
            v2Key: LegacyAutoLayoutNibKey.priorityV2,
            plainKey: LegacyAutoLayoutNibKey.priority
        ) else {
            return RRLayoutPriorityValue.required
        }
        return RRLayoutPriority(decoder.decodeInteger(forKey: key))
    }

    /// CGFloat values are archived as scalars. `decodeDouble` reads both the float and double forms.
    private static func decodeCGFloat(
        _ decoder: NSCoder,
        preferredKey: String,
        fallbackKey: String,
        default defaultValue: CGFloat
    ) -> CGFloat {
        guard let key = chosenKey(in: decoder, v2Key: preferredKey, plainKey: fallbackKey) else {
            return defaultValue
        }
        return CGFloat(decoder.decodeDouble(forKey: key))
    }

    /// `NSLayoutIdentifier` (iOS 7+), with the historical `NSIdentifier` accepted as a tolerance.
    private static func decodeIdentifier(from decoder: NSCoder) -> String? {
        let preferred = LegacyAutoLayoutNibKey.identifier
        let fallback = LegacyAutoLayoutNibKey.legacyIdentifier
        if decoder.containsValue(forKey: LegacyAutoLayoutNibKey.identifierV2) {
            return decoder.decodeObject(forKey: LegacyAutoLayoutNibKey.identifierV2) as? String
        }
        if decoder.containsValue(forKey: preferred) {
            return decoder.decodeObject(forKey: preferred) as? String
        }
        if decoder.containsValue(forKey: fallback) {
            return decoder.decodeObject(forKey: fallback) as? String
        }
        return nil
    }

    private static func decodeShouldBeArchived(from decoder: NSCoder) -> Bool {
        guard decoder.containsValue(forKey: LegacyAutoLayoutNibKey.shouldBeArchived) else {
            // UIKit omits the key when the value is its default (false).
            return false
        }
        return decoder.decodeBool(forKey: LegacyAutoLayoutNibKey.shouldBeArchived)
    }
}
