#!/bin/bash
# Check the installed, real-SDK Foundation backport API and exported runtime ABI.
# Usage: check-foundation-api.sh TOOLCHAIN SDK NEW_OUTPUT
# iOS 6 noninterference is covered by test/ClangImporter/legacy_ios5_foundation.swift;
# do not confuse a mismatched SDK's native Swift overlay load failure with gating.
set -euo pipefail
NM=${NM:-/usr/bin/nm}   # any nm that reads Mach-O, e.g. llvm-nm on Linux
TC=${1:?toolchain}; SDK=${2:?SDK}; OUT=${3:?new output directory}
[[ "$TC" = /* && "$SDK" = /* && "$OUT" = /* ]] || { echo 'Use absolute paths.' >&2; exit 64; }
[ ! -e "$OUT" ] || { echo "Refusing to overwrite $OUT" >&2; exit 1; }
RES="$TC/usr/lib/swift_ios5"
RUNTIME="$RES/iphoneos/libswiftFoundation.dylib"
[ -x "$TC/usr/bin/swiftc" ] && [ -d "$SDK" ] && [ -f "$RUNTIME" ] || { echo 'Missing toolchain, SDK, or Foundation runtime.' >&2; exit 1; }
mkdir -p "$OUT"
report_failure() {
  local status=$?
  /usr/bin/python3 - "$OUT" <<'PY'
from pathlib import Path
import sys
for p in sorted(Path(sys.argv[1]).glob('*.log')):
    print(str(p) + ':', file=sys.stderr)
    print('\n'.join(p.read_text(errors='replace').splitlines()[-30:]), file=sys.stderr)
PY
  exit "$status"
}
trap report_failure ERR
COMMON=(-sdk "$SDK" -resource-dir "$RES" -enable-legacy-ios5-runtime
  -target armv7-apple-ios5.0 -parse-as-library
  -Xcc -DOS_OBJECT_USE_OBJC=0 -Xcc -I"$RES/legacy-overlay-shims"
  -module-cache-path "$OUT/module-cache"
  -runtime-compatibility-version none -disable-autolinking-runtime-compatibility-dynamic-replacements
  -Xfrontend -disable-autolink-library -Xfrontend swiftFileProvider)
cat > "$OUT/FoundationClient.swift" <<'SWIFT'
import Foundation
public func foundationClient() {
    var c = URLComponents(string: "https://example.com/a?q=v")!
    c.queryItems = [URLQueryItem(name: "x", value: "y")]
    _ = c.query
    _ = c.percentEncodedQuery
    c.percentEncodedQueryItems = c.percentEncodedQueryItems
    _ = c.rangeOfScheme
    _ = NSURLComponents().rangeOfHost
    _ = c.string
    _ = c.url
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withYear, .withWeekOfYear, .withDay, .withDashSeparatorInDate]
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    _ = iso.string(from: Date())
    _ = iso.date(from: "2020-01-01T00:00:00.000Z")
    let config = URLSessionConfiguration.default
    config.httpShouldSetCookies = false
    let session = URLSession(configuration: config)
    let task = session.dataTask(with: URL(string: "http://example.com")!)
    task.resume()
    task.suspend()
    task.cancel()
    let ephemeral = URLSessionConfiguration.ephemeral
    ephemeral.timeoutIntervalForResource = 5
    let delegated = URLSession(configuration: ephemeral, delegate: SessionDecisions(), delegateQueue: nil)
    _ = delegated.uploadTask(with: URLRequest(url: c.url!), fromFile: URL(fileURLWithPath: "/tmp/body"))
    delegated.getAllTasks { _ in }
    _ = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in }
    _ = Calendar.current.isDateInToday(Date())
    _ = Calendar.current.isDate(Date(), inSameDayAs: Date())
    _ = CharacterSet.urlQueryAllowed
    _ = "hello world".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
    _ = "hello%20world".removingPercentEncoding
    _ = Data([1, 2, 3]).base64EncodedString()
    _ = Data(base64Encoded: "AQID", options: .ignoreUnknownCharacters)
}
/// An optional requirement the importer hid would still compile here but never be called, so the selectors
/// are checked in the IR below.
final class SessionDecisions: NSObject, URLSessionDataDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) { completionHandler(.performDefaultHandling, nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(request) }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) { completionHandler(.allow) }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, willCacheResponse proposedResponse: CachedURLResponse,
                    completionHandler: @escaping (CachedURLResponse?) -> Void) { completionHandler(proposedResponse) }
}
public func foundationClasses() -> [AnyClass] {
    [NSURLComponents.self, NSURLQueryItem.self, ISO8601DateFormatter.self,
     URLSession.self, URLSessionConfiguration.self, URLSessionTask.self,
     URLSessionDataTask.self, URLSessionUploadTask.self, URLSessionDownloadTask.self]
}
SWIFT
"$TC/usr/bin/swiftc" "${COMMON[@]}" -emit-ir "$OUT/FoundationClient.swift" -o "$OUT/client.ll" > "$OUT/positive.log" 2>&1
# Keep each denial independent: one error must not conceal an accidentally
# callable unsupported member, and module-load failure must never count as PASS.
/usr/bin/python3 - "$OUT" <<'PY'
from pathlib import Path
import sys
out = Path(sys.argv[1])
checks = {
    'protocolClasses': ('func f(_ x: URLSessionConfiguration) { _ = x.protocolClasses }', 'not implemented by the legacy iOS 5 Foundation runtime'),
    'background': ('func f() { _ = URLSessionConfiguration.background(withIdentifier: "x") }', 'not implemented by the legacy iOS 5 Foundation runtime'),
    'resumeData': ('func f(_ x: URLSession) { _ = x.downloadTask(withResumeData: Data()) }', 'not implemented by the legacy iOS 5 Foundation runtime'),
    'guardedPriority': ('@available(iOS 13.0, *) func f(_ x: URLSessionTask) { _ = x.priority }', 'not implemented by the legacy iOS 5 Foundation runtime'),
}
for name, (source, diagnostic) in checks.items():
    (out / (name + '.swift')).write_text('import Foundation\n' + source + '\n')
    (out / (name + '.expected')).write_text(diagnostic)
PY
for name in protocolClasses background resumeData guardedPriority; do
  if "$TC/usr/bin/swiftc" "${COMMON[@]}" -typecheck "$OUT/$name.swift" > "$OUT/$name.log" 2>&1; then
    echo "FAIL: unsupported Foundation API $name compiled" >&2
    exit 1
  fi
done
# The runtime is fat; name the armv7 slice so the audit reads the legacy implementation.
"$NM" -arch armv7 -gU "$RUNTIME" > "$OUT/runtime-symbols.txt" 2> "$OUT/nm.log"
/usr/bin/python3 - "$OUT" <<'PY'
from pathlib import Path
import re
import sys
out = Path(sys.argv[1])
ir = (out / 'client.ll').read_text()
symbols = (out / 'runtime-symbols.txt').read_text()
names = ['URLComponents', 'URLQueryItem', 'ISO8601DateFormatter', 'URLSession',
         'URLSessionConfiguration', 'URLSessionTask', 'URLSessionDataTask',
         'URLSessionUploadTask', 'URLSessionDownloadTask']
for name in names:
    assert 'OBJC_CLASS_$_FBP' + name + '"' in ir, ('missing IR backport class', name)
    assert 'OBJC_CLASS_$_NS' + name + '"' not in ir, ('native class reference', name)
    assert re.search(r'\bS _OBJC_CLASS_\$_FBP' + name + r'$', symbols, re.M), ('missing exported runtime class', name)
for selector in ('URLSession:didReceiveChallenge:completionHandler:',
                 'URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:',
                 'URLSession:dataTask:didReceiveResponse:completionHandler:',
                 'URLSession:dataTask:willCacheResponse:completionHandler:'):
    assert selector in ir, ('delegate method not exposed to Objective-C', selector)
for expected in out.glob('*.expected'):
    diagnostic = (out / (expected.stem + '.log')).read_text()
    assert expected.read_text() in diagnostic, (expected.stem, diagnostic)
    assert 'error:' in diagnostic and 'could not build' not in diagnostic and 'failed to build module' not in diagnostic, expected.stem
print('PASS: real Foundation client, all 9 FBP class references/exports, 4 independent API denials')
PY
