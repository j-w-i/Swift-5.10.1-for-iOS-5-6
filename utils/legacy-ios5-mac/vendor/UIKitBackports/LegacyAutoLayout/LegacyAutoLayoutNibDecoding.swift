//
//  LegacyAutoLayoutNibDecoding.swift
//  LegacyAutoLayout
//
//  NSCoder decoding for the legacy Auto Layout backport: the nib/NSKeyedArchiver keys that
//  RRAutoLayout decoded in `-[RRLayoutConstraint initWithCoder:]`, the modern `…V2` duplicates, the
//  `NSShouldBeArchived` flag, and the `UIViewAutolayoutConstraints` /
//  `UIViewDoesNotTranslateAutoresizingMaskIntoConstraints` / `UIAutoresizingMask` payloads that
//  `-[UIView initWithCoder:]` used to install constraints and autoresizing flags from a nib.
//
//  Key set verified against /tmp/autolayout-semantics.md §5 (measured with NSKeyedArchiver and
//  `ibtool --compile` on iOS 27 / Xcode 27); see also docs/legacy-autolayout.md §6.
//
//  Ported from RRAutoLayout's Module/RRLayoutConstraint.m and
//  View/UIView+RRConstraintBasedLayout.m:
//    Copyright (c) 2012 Rolandas Razma <rolandas@razma.lt>
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy of this
//  software and associated documentation files (the "Software"), to deal in the Software
//  without restriction, including without limitation the rights to use, copy, modify,
//  merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
//  permit persons to whom the Software is furnished to do so, subject to the following
//  conditions:
//
//  The above copyright notice and this permission notice shall be included in all copies
//  or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
//  INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
//  PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
//  HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
//  CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE
//  OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
//

import UIKit
import ObjectiveC

@MainActor
extension UIView {

    /// Installs the constraints of a nib's `UIViewAutolayoutConstraints` payload on this view.
    ///
    /// - Returns: the number of constraints that were installed.
    @discardableResult
    func legacyDecodeAutolayoutConstraints(from decoder: NSCoder) -> Int {
        let objects = LegacyAutoLayoutNibCoding.constraintObjects(from: decoder).filter { legacyModel(for: $0) != nil }
        // Through the public API: `constraints` and a constraint's outlet must name the same object.
        for object in objects { _ = perform(LegacyHookSelector.addConstraint_, with: object) }
        return objects.count
    }

    /// Decodes and applies the view-level nib archive flags: the archived
    /// `translatesAutoresizingMaskIntoConstraints` (stored inverted as
    /// `UIViewDoesNotTranslateAutoresizingMaskIntoConstraints`) and the raw `UIAutoresizingMask`.
    ///
    /// - Returns: `true` when either key was present and applied.
    @discardableResult
    func legacyDecodeAutoresizingArchiveFlags(from decoder: NSCoder) -> Bool {
        let flags = LegacyAutoLayoutNibCoding.viewFlags(from: decoder)
        var decodedAnything = false
        if let translatesAutoresizingMaskIntoConstraints = flags.translatesAutoresizingMaskIntoConstraints {
            legacyTranslatesAutoresizingMaskIntoConstraints = translatesAutoresizingMaskIntoConstraints
            decodedAnything = true
        }
        if let rawAutoresizingMask = flags.autoresizingMask {
            autoresizingMask = UIView.AutoresizingMask(rawValue: rawAutoresizingMask)
            // A different mask means different autoresizing constraints: re-capture the geometry.
            legacyClearAutoresizingReference(self)
            decodedAnything = true
        }
        return decodedAnything
    }

    /// Decodes the complete legacy `UIView` nib payload: view-level autoresizing flags first, then the
    /// owned constraints.
    ///
    /// This is what the swizzled `initWithCoder:` calls on iOS < 6. It is also usable directly so a
    /// caller can decode legacy nibs deterministically on modern OSes for tests/compat shims.
    ///
    /// - Returns: the number of constraints that were installed.
    @discardableResult
    func legacyDecodeAutolayoutArchive(from decoder: NSCoder) -> Int {
        legacyDecodeAutoresizingArchiveFlags(from: decoder)
        return legacyDecodeAutolayoutConstraints(from: decoder)
    }
}
