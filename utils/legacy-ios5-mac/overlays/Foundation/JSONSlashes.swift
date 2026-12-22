//===----------------------------------------------------------------------===//
//
// JSONEncoder.OutputFormatting.withoutEscapingSlashes for every system: NSJSONSerialization writes `/` as `\/`,
// and only takes the option not to from iOS 13.
//
//===----------------------------------------------------------------------===//

@_exported import Foundation // Clang module

/// JSON text with `\/` replaced by `/`. In JSON a backslash only occurs as the first character of an escape
/// sequence, so skipping over whole sequences is enough to leave `\\/` alone.
internal func _removingSlashEscapes(fromJSON json: Data) -> Data {
    let backslash = UInt8(ascii: "\\"), slash = UInt8(ascii: "/")
    var result = [UInt8]()
    result.reserveCapacity(json.count)
    json.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            guard byte == backslash, index < bytes.count else {
                result.append(byte)
                continue
            }
            let escaped = bytes[index]
            index += 1
            if escaped != slash { result.append(backslash) }
            result.append(escaped)
        }
    }
    return Data(result)
}
