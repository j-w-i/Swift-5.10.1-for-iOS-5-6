// See run-tests.sh.
import Foundation

let values: [Any] = [["a/b"], ["\\/"], ["\\\\/x\\"], ["k/1": "v/\"/\n/\u{1F600}/é"], ["\\"], ["/"], [["//", "\\\\", "\\/\\/"]]]
for value in values {
  let expected = try! JSONSerialization.data(withJSONObject: value, options: [.withoutEscapingSlashes])
  let escaped = try! JSONSerialization.data(withJSONObject: value)
  let actual = _removingSlashEscapes(fromJSON: escaped)
  guard actual == expected else {
    print("FAILED:", String(decoding: actual, as: UTF8.self), "expected", String(decoding: expected, as: UTF8.self))
    exit(1)
  }
}
print("PASS: \(values.count) JSON values")
