// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
#import "HostShim.h"
@implementation NSMutableURLRequest (HostShim)
- (BOOL)HTTPShouldUsePipelining { return NO; }
- (void)setHTTPShouldUsePipelining:(BOOL)v {}
@end
// GNUstep's NSOperationQueue occasionally loses a dependency's completion and then never runs the
// dependent operation. One operation at a time in FIFO order gives the ordering dependencies ask for.
@implementation NSOperation (HostShim)
- (void)addDependency:(NSOperation *)op {}
@end
@implementation NSOperationQueue (HostShim)
- (NSInteger)maxConcurrentOperationCount { return 1; }
@end
