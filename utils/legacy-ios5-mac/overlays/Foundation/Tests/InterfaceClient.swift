// Declarations of Apple's own Foundation interface that this overlay once lacked or got wrong. Type check it
// against a built Foundation module (check-overlays-linux.sh leaves one in its resource directory).
import Foundation

func deallocators(_ pointer: UnsafeMutableRawPointer) -> [Data] {
  return [Data(bytesNoCopy: pointer, count: 1, deallocator: .free),
          Data(bytesNoCopy: pointer, count: 1, deallocator: .unmap),
          Data(bytesNoCopy: pointer, count: 1, deallocator: .virtualMemory)]
}
func directories(_ url: inout URL) { url.appendPathComponent("a", isDirectory: true) }
func cloud(_ values: URLResourceValues) -> Bool? { return values.isUbiquitousItem ?? values.ubiquitousItemIsUploaded }
@available(iOS 7.0, *)
func cloudStatus(_ values: URLResourceValues) -> URLUbiquitousItemDownloadingStatus? { return values.ubiquitousItemDownloadingStatus }

func json(_ encoder: JSONEncoder) { encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes] }
func scan(_ scanner: Scanner) -> (UInt64?, String?, Character?, String.Index) {
  return (scanner.scanUInt64(representation: .hexadecimal), scanner.scanUpToString(","), scanner.scanCharacter(), scanner.currentIndex)
}

@available(iOS 13.0, *)
func network(_ request: inout URLRequest, _ error: URLError) -> Bool {
  request.allowsExpensiveNetworkAccess = false
  request.allowsConstrainedNetworkAccess = false
  return error.networkUnavailableReason == .constrained || error.backgroundTaskCancelledReason == .userForceQuitApplication
    || error.downloadTaskResumeData != nil
}
