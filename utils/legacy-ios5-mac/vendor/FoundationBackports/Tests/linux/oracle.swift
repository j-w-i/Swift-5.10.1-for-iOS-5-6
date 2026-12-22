// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
//
// Answers compare.py's questions with swift-corelibs-foundation. driver.m answers the same ones with the backport.
import Foundation

func unescape(_ text: Substring) -> String {
    var bytes = [UInt8](), rest = Array(text.utf8)[...]
    while let byte = rest.popFirst() {
        guard byte == UInt8(ascii: "\\") else { bytes.append(byte); continue }
        bytes.append(UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16)!)
        rest = rest.dropFirst(2)
    }
    return String(decoding: bytes, as: UTF8.self)
}
func escape(_ text: String?) -> String {
    guard let text = text else { return "~" }
    return "'" + text.utf8.map {
        $0 < 32 || $0 > 126 || $0 == UInt8(ascii: "\\") ? "\\" + String(format: "%02x", $0) : String(UnicodeScalar($0))
    }.joined() + "'"
}
func describe(_ items: [URLQueryItem]?) -> String {
    guard let items = items else { return "~" }
    return "[" + items.map { escape($0.name) + "=" + escape($0.value) }.joined(separator: ",") + "]"
}

let encodedKeys: [(String, WritableKeyPath<NSURLComponents, String?>)] = [
    ("percentEncodedUser", \.percentEncodedUser), ("percentEncodedPassword", \.percentEncodedPassword),
    ("percentEncodedHost", \.percentEncodedHost), ("percentEncodedPath", \.percentEncodedPath),
    ("percentEncodedQuery", \.percentEncodedQuery), ("percentEncodedFragment", \.percentEncodedFragment),
]
let stringKeys: [(String, WritableKeyPath<NSURLComponents, String?>)] = [
    ("scheme", \.scheme), ("user", \.user), ("password", \.password), ("host", \.host), ("path", \.path),
    ("query", \.query), ("fragment", \.fragment),
] + encodedKeys

func answerURL(_ fields: [Substring]) -> String {
    guard var components = NSURLComponents(string: unescape(fields[1])) else { return "nil" }
    if fields.count > 2 {
        let value = fields[3] == "~" ? nil : unescape(fields[3])
        switch fields[2] {
        case "port":
            components.port = value.map { NSNumber(value: Int($0)!) }
        case "queryItems", "percentEncodedQueryItems":
            var items = [URLQueryItem]()
            for i in stride(from: 4, to: fields.count, by: 2) {
                items.append(URLQueryItem(name: unescape(fields[i]), value: fields[i + 1] == "~" ? nil : unescape(fields[i + 1])))
            }
            if fields[2] == "queryItems" { components.queryItems = value.map { _ in items } }
            else { components.percentEncodedQueryItems = value.map { _ in items } }
        default:
            components[keyPath: stringKeys.first { $0.0 == fields[2] }!.1] = value
        }
    }
    var output = stringKeys.map { "\($0.0)=\(escape(components[keyPath: $0.1]))" }
    output.append("port=" + (components.port.map { "\($0)" } ?? "~"))
    output.append("queryItems=" + describe(components.queryItems))
    output.append("percentEncodedQueryItems=" + describe(components.percentEncodedQueryItems))
    output.append("string=" + escape(components.string))
    // corelibs crashes when asked for a range and there is no string.
    if components.string != nil {
        for (name, range) in [("scheme", components.rangeOfScheme), ("user", components.rangeOfUser),
                              ("password", components.rangeOfPassword), ("host", components.rangeOfHost),
                              ("port", components.rangeOfPort), ("path", components.rangeOfPath),
                              ("query", components.rangeOfQuery), ("fragment", components.rangeOfFragment)] {
            output.append("range.\(name)=" + (range.location == NSNotFound ? "-" : "\(range.location)+\(range.length)"))
        }
    }
    return output.joined(separator: "\t")
}

let formatter = ISO8601DateFormatter()
func answerISO(_ fields: [Substring]) -> String {
    formatter.formatOptions = .init(rawValue: UInt(fields[1])!)
    formatter.timeZone = Int(fields[2]).map { TimeZone(secondsFromGMT: $0)! } ?? TimeZone(identifier: String(fields[2]))!
    if fields[0] == "format" { return formatter.string(from: Date(timeIntervalSince1970: Double(fields[3])!)) }
    return formatter.date(from: String(fields[3])).map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "nil"
}

while let line = readLine() {
    let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
    print(fields[0] == "url" ? answerURL(fields) : answerISO(fields))
}
