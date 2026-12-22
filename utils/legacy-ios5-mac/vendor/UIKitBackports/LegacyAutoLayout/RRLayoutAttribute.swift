//
//  RRLayoutAttribute.swift
//  LegacyAutoLayout
//
//  Swift port of `RRLayoutAttribute` from RRAutoLayout.
//
//  RRAutoLayout
//  Copyright (c) 2012 Rolandas Razma <rolandas@razma.lt>
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//
//  Differences from upstream:
//  * Raw values are identical to `NSLayoutConstraint.Attribute` (a.k.a.
//    `NSLayoutAttribute`), not to RRAutoLayout's `RRLayoutAttribute`. Upstream
//    stopped at `RRLayoutAttributeBaseline` (11) and had the constants in a
//    different order; UIKit's enum is:
//
//        notAnAttribute = 0, left = 1, right = 2, top = 3, bottom = 4,
//        leading = 5, trailing = 6, width = 7, height = 8,
//        centerX = 9, centerY = 10, lastBaseline = 11, firstBaseline = 12,
//        leftMargin = 13 ... centerYWithinMargins = 20
//
//    Matching UIKit exactly is required for NIB/NSKeyedArchiver compatibility:
//    archived `NSLayoutConstraint`s store the attribute as an integer
//    (`NSFirstAttribute` / `NSSecondAttribute`), so decoding an iOS 6-era
//    archive only round-trips if the raw values match.
//  * `RRLayoutAttributeBaseline` from upstream corresponds to UIKit's
//    `lastBaseline` (11). `firstBaseline` (12) was added by UIKit later; the
//    engine supports it because the legacy item protocol exposes a first-baseline
//    offset.
//

import Foundation

/// The attribute of a layout item that a constraint refers to.
///
/// Mirrors `NSLayoutConstraint.Attribute` / `NSLayoutAttribute` one-to-one,
/// including raw values. See `RRLayoutConstraint`.
enum RRLayoutAttribute: Int, Hashable, CaseIterable {

    /// The constraint does not refer to an attribute of the second item; used
    /// for constant constraints such as `width == 100`.
    case notAnAttribute = 0

    case left = 1
    case right = 2
    case top = 3
    case bottom = 4
    case leading = 5
    case trailing = 6
    case width = 7
    case height = 8
    case centerX = 9
    case centerY = 10
    case lastBaseline = 11
    case firstBaseline = 12

    // iOS 8 margin attributes: the item's edges inset by its `layoutMargins`.
    case leftMargin = 13
    case rightMargin = 14
    case topMargin = 15
    case bottomMargin = 16
    case leadingMargin = 17
    case trailingMargin = 18
    case centerXWithinMargins = 19
    case centerYWithinMargins = 20

    // MARK: Classification

    /// `true` for the two size attributes (`width`, `height`).
    var isSizeAttribute: Bool {
        return self == .width || self == .height
    }

    /// `true` for the attributes that depend on more than the item's frame: baselines and margins.
    var isContentDependent: Bool {
        return rawValue >= RRLayoutAttribute.lastBaseline.rawValue
    }

    /// `true` for the attributes that swap sides in a right-to-left layout.
    var isDirectional: Bool {
        return ignoringMargins == .leading || ignoringMargins == .trailing
    }

    /// The attribute a margin attribute is measured from (`leadingMargin` -> `leading`), or `self`.
    var ignoringMargins: RRLayoutAttribute {
        switch self {
        case .leftMargin: return .left
        case .rightMargin: return .right
        case .topMargin: return .top
        case .bottomMargin: return .bottom
        case .leadingMargin: return .leading
        case .trailingMargin: return .trailing
        case .centerXWithinMargins: return .centerX
        case .centerYWithinMargins: return .centerY
        default: return self
        }
    }

    /// The axis the attribute lives on, or `nil` for `notAnAttribute`. A margin attribute shares its edge's axis.
    var axis: RRLayoutAxis? {
        switch ignoringMargins {
        case .notAnAttribute:
            return nil
        case .left, .right, .leading, .trailing, .width, .centerX:
            return .horizontal
        default:
            return .vertical
        }
    }
}
