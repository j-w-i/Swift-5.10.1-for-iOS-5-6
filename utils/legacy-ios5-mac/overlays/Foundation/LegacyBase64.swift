//===--- LegacyBase64.swift - NSData base64 for iOS < 7 -----------------------===//
//
// iOS 5/6 NSData has `base64Encoding` / `initWithBase64Encoding:` but NOT the iOS 7
// `base64EncodedStringWithOptions:` family that the Darwin Foundation overlay's `Data`
// forwards to. Sending those selectors raises `unrecognized selector`.
//
// Derived from Apple's swift-corelibs-foundation `NSData.swift`
// (tag swift-5.1.5-RELEASE, `// MARK: - Base64 Methods`), under that project's
// Apache License 2.0 with Runtime Library Exception. The namespace is adapted
// for the legacy overlay. Compatibility fixes omit a final line terminator and
// reject malformed padding longer than two characters; native Swift Data is
// the valid-input oracle, not NSData's conflicting-line-length flag behaviour.
//
// The per-character range searches are replaced by tables; the accepted input and the output are unchanged.
//
// Compiled only when LEGACY_IOS5 is defined; stock builds use the real NSData methods.
//
//===----------------------------------------------------------------------===//

#if LEGACY_IOS5

import Foundation

// These SDK option types are scalar-only and explicitly supported by the legacy
// importer; no iOS 7 NSData selectors are called by this implementation.
@usableFromInline
internal enum _LegacyBase64 {
    @usableFromInline typealias Base64EncodingOptions = NSData.Base64EncodingOptions
    @usableFromInline typealias Base64DecodingOptions = NSData.Base64DecodingOptions

    private static let alphabet =
        Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
    /// Padding character used when the number of bytes to encode is not divisible by 3.
    private static let padding = UInt8(ascii: "=")

    /// The six-bit value of each character, or one of the two markers below.
    private static let decodingTable: [UInt8] = {
        var table = [UInt8](repeating: invalidMarker, count: 256)
        for (value, character) in alphabet.enumerated() { table[Int(character)] = UInt8(value) }
        table[Int(padding)] = paddingMarker
        return table
    }()
    private static let invalidMarker: UInt8 = 0xFF
    private static let paddingMarker: UInt8 = 0xFE

    /**
     This method decodes Base64-encoded data.
     
     If the input contains any bytes that are not valid Base64 characters,
     this will return nil.
     
     - parameter bytes:      The Base64 bytes
     - parameter options:    Options for handling invalid input
     - returns:              The decoded bytes.
     */
    @usableFromInline
    static func base64DecodeBytes(_ bytes: [UInt8], options: Base64DecodingOptions = []) -> [UInt8]? {
        let ignoresUnknown = options.contains(.ignoreUnknownCharacters)
        let invalidMarker = self.invalidMarker, paddingMarker = self.paddingMarker
        var isValid = true
        // Four characters give at most three bytes; the slack covers a trailing partial group.
        let decoded = [UInt8](unsafeUninitializedCapacity: bytes.count / 4 * 3 + 3) { output, count in
            decodingTable.withUnsafeBufferPointer { table in
                var characters = 0, paddingCount = 0
                var bits: UInt32 = 0
                for byte in bytes {
                    let value = table[Int(byte)]
                    if value < 64 {
                        // Padding in the middle of the sequence is invalid.
                        guard paddingCount == 0 else { isValid = false; return }
                        bits = bits << 6 | UInt32(value)
                        if characters & 3 != 0 {
                            output[count] = UInt8(truncatingIfNeeded: bits >> UInt32(6 - 2 * (characters & 3)))
                            count += 1
                        }
                        characters += 1
                    } else if value == paddingMarker {
                        paddingCount += 1
                    } else if !ignoresUnknown {
                        isValid = false
                        return
                    }
                }
                isValid = paddingCount <= 2 && (characters + paddingCount) % 4 == 0
            }
        }
        return isValid ? decoded : nil
    }

    /**
     This method encodes data in Base64.
     
     - parameter bytes:      The bytes you want to encode
     - parameter options:    Options for formatting the result
     - returns:              The Base64-encoding for those bytes.
     */
    @usableFromInline
    static func base64EncodeBytes(_ bytes: [UInt8], options: Base64EncodingOptions = []) -> [UInt8] {
        guard !bytes.isEmpty else { return [] }
        let lineLength = options.contains(.lineLength64Characters) ? 64
            : options.contains(.lineLength76Characters) ? 76 : Int.max
        let carriageReturn = options.contains(.endLineWithCarriageReturn)
        let lineFeed = options.contains(.endLineWithLineFeed)
        // The default line ending is carriage return + line feed.
        var separator = [UInt8]()
        if carriageReturn || !lineFeed { separator.append(13) }
        if lineFeed || !carriageReturn { separator.append(10) }

        let characters = (bytes.count + 2) / 3 * 4
        // Lines are separated, not terminated: a complete final line has no line ending.
        let capacity = characters + (characters - 1) / lineLength * separator.count
        return [UInt8](unsafeUninitializedCapacity: capacity) { output, count in
            alphabet.withUnsafeBufferPointer { alphabet in
                bytes.withUnsafeBufferPointer { bytes in
                    var index = 0, column = 0
                    while index < bytes.count {
                        // Both line lengths are multiples of four, so lines break only between groups.
                        if column == lineLength {
                            for byte in separator { output[count] = byte; count += 1 }
                            column = 0
                        }
                        let remaining = bytes.count - index
                        let second = remaining > 1 ? bytes[index + 1] : 0, third = remaining > 2 ? bytes[index + 2] : 0
                        let group = UInt32(bytes[index]) << 16 | UInt32(second) << 8 | UInt32(third)
                        output[count] = alphabet[Int(group >> 18)]
                        output[count + 1] = alphabet[Int(group >> 12 & 63)]
                        output[count + 2] = remaining > 1 ? alphabet[Int(group >> 6 & 63)] : padding
                        output[count + 3] = remaining > 2 ? alphabet[Int(group & 63)] : padding
                        count += 4
                        column += 4
                        index += 3
                    }
                }
            }
        }
    }
}

#endif // LEGACY_IOS5
