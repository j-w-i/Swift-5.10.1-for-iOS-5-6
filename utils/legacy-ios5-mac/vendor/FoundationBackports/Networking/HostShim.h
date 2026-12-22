// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
// Declarations that GNUstep Foundation lacks. Force-included by run-host-tests.sh, never shipped.
#import <Foundation/Foundation.h>
@interface NSMutableURLRequest (HostShim)
@property BOOL HTTPShouldUsePipelining;
@end
@protocol HostShimSDK
- (void)connection:(NSURLConnection *)connection willSendRequestForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge;
- (void)performDefaultHandlingForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge;
- (void)rejectProtectionSpaceAndContinueWithChallenge:(NSURLAuthenticationChallenge *)challenge;
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task willCacheResponse:(NSCachedURLResponse *)proposed completionHandler:(void (^)(NSCachedURLResponse *))completion;
@end
typedef double CFAbsoluteTime;
static inline CFAbsoluteTime CFAbsoluteTimeGetCurrent(void) { return [NSDate timeIntervalSinceReferenceDate]; }
