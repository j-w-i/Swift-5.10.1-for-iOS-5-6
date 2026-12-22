//===----------------------------------------------------------------------===//
//
// Swift API of Scanner that Apple's overlay gained in iOS 13. It only needs NSScanner's original methods, so
// it is available from iOS 5 here. Results follow swift-corelibs-foundation's implementation, which
// Tests/run-tests.sh compares this file with.
//
//===----------------------------------------------------------------------===//

@_exported import Foundation // Clang module

extension Scanner {
    public enum NumberRepresentation {
        /// See the %d, %f and %F format conversions.
        case decimal
        /// See the %x, %X, %a and %A format conversions. For integers, a leading 0x or 0X is optional; for
        /// floating-point numbers, it is required.
        case hexadecimal
    }

    /// The position of the scanner, rounded up to a character boundary of `string`.
    public var currentIndex: String.Index {
        get {
            let string = self.string
            var index = String.Index(utf16Offset: scanLocation, in: string)
            while index != string.endIndex && index.samePosition(in: string) == nil {
                index = string.utf16.index(after: index)
            }
            return index
        }
        set { scanLocation = newValue.utf16Offset(in: string) }
    }

    private func _scanHexadecimal<Integer: FixedWidthInteger>() -> Integer? {
        var value: UInt64 = 0
        guard scanHexInt64(&value) else { return nil }
        return Integer(clamping: value)
    }

    public func scanInt(representation: NumberRepresentation = .decimal) -> Int? {
        guard representation == .decimal else { return _scanHexadecimal() }
        var value = 0
        return scanInt(&value) ? value : nil
    }

    public func scanInt32(representation: NumberRepresentation = .decimal) -> Int32? {
        guard representation == .decimal else { return _scanHexadecimal() }
        var value: Int32 = 0
        return scanInt32(&value) ? value : nil
    }

    public func scanInt64(representation: NumberRepresentation = .decimal) -> Int64? {
        guard representation == .decimal else { return _scanHexadecimal() }
        var value: Int64 = 0
        return scanInt64(&value) ? value : nil
    }

    // Before iOS 7 NSScanner has no unsigned scan, so larger values than Int64's are read as digits.
    public func scanUInt64(representation: NumberRepresentation = .decimal) -> UInt64? {
        guard representation == .decimal else { return _scanHexadecimal() }
        if #available(macOS 10.9, iOS 7.0, *) {
            var value: UInt64 = 0
            return scanUnsignedLongLong(&value) ? value : nil
        }
        let start = scanLocation
        var signed: Int64 = 0
        guard scanInt64(&signed) else { return nil }
        guard signed == .max else { return signed < 0 ? 0 : UInt64(signed) }
        scanLocation = start
        _ = scanString("+")
        return scanCharacters(from: CharacterSet(charactersIn: "0123456789")).map { UInt64($0) ?? .max }
    }

    public func scanFloat(representation: NumberRepresentation = .decimal) -> Float? {
        var value: Float = 0
        return (representation == .decimal ? scanFloat(&value) : scanHexFloat(&value)) ? value : nil
    }

    public func scanDouble(representation: NumberRepresentation = .decimal) -> Double? {
        var value: Double = 0
        return (representation == .decimal ? scanDouble(&value) : scanHexDouble(&value)) ? value : nil
    }

    public func scanDecimal() -> Decimal? {
        var value = Decimal()
        return scanDecimal(&value) ? value : nil
    }

    /// The scanned text, which differs from `searchString` in case unless the scanner is case sensitive.
    public func scanString(_ searchString: String) -> String? {
        var result: NSString?
        return scanString(searchString, into: &result) ? result as String? : nil
    }

    public func scanCharacters(from set: CharacterSet) -> String? {
        var result: NSString?
        return scanCharacters(from: set, into: &result) ? result as String? : nil
    }

    public func scanUpToString(_ substring: String) -> String? {
        var result: NSString?
        return scanUpTo(substring, into: &result) ? result as String? : nil
    }

    public func scanUpToCharacters(from set: CharacterSet) -> String? {
        var result: NSString?
        return scanUpToCharacters(from: set, into: &result) ? result as String? : nil
    }

    /// The next character after any `charactersToBeSkipped`.
    public func scanCharacter() -> Character? {
        if let skipped = charactersToBeSkipped {
            // Scanning a set also skips first, so do it without.
            charactersToBeSkipped = nil
            _ = scanCharacters(from: skipped)
            charactersToBeSkipped = skipped
        }
        let string = self.string, index = currentIndex
        guard index != string.endIndex else { return nil }
        currentIndex = string.index(after: index)
        return string[index]
    }
}
