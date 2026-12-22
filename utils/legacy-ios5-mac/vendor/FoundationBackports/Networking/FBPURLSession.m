#import "FBPURLSession.h"
#import <objc/runtime.h>

// SDK protocol names are preserved; no native class symbol imports or isa tricks.
__attribute__((used)) static Protocol *FBPSessionDelegateProtocol(void) { return @protocol(NSURLSessionDelegate); }
__attribute__((used)) static Protocol *FBPTaskDelegateProtocol(void) { return @protocol(NSURLSessionTaskDelegate); }
__attribute__((used)) static Protocol *FBPDataDelegateProtocol(void) { return @protocol(NSURLSessionDataDelegate); }
__attribute__((used)) static Protocol *FBPDownloadDelegateProtocol(void) { return @protocol(NSURLSessionDownloadDelegate); }
// Scalar equivalents of iOS 7 enumerations, as for FBPURLSessionTaskState in the header.
typedef NS_ENUM(NSInteger, FBPAuthDisposition) { FBPAuthUseCredential=0, FBPAuthDefaultHandling=1, FBPAuthCancel=2, FBPAuthRejectProtectionSpace=3 };
typedef NS_ENUM(NSInteger, FBPResponseDisposition) { FBPResponseCancel=0, FBPResponseAllow=1 };
typedef void (^FBPAuthCompletion)(FBPAuthDisposition, NSURLCredential *);
static Class FBPNative(NSString *name) {
#ifndef FBP_FORCE_TEST_RUNTIME
    return NSClassFromString(name);
#else
    return Nil;
#endif
}
// Legacy transport: NSURLConnection is scheduled on ONE dedicated network thread's run loop and
// its delegate callbacks run on that thread. Using -setDelegateQueue: instead makes iOS 5's CFNetwork
// deliver events from the *main* run loop and block the main thread in -waitUntilFinished on the
// delegate queue while it holds the connection's client lock; the queue operation then needs that
// same lock (+cancelConnection) and the process deadlocks. With a private thread, the main thread
// is never part of the connection's locking protocol.
@interface FBPNetworkBlock : NSObject { @public void (^block)(void); }
@end
@implementation FBPNetworkBlock
- (void)run { block(); }
@end
static NSThread *FBPNetworkThread(void) {
    static NSThread *thread; static dispatch_once_t once;
    dispatch_once(&once, ^{
        thread=[[NSThread alloc] initWithTarget:[FBPNetworkBlock class] selector:@selector(threadMain:) object:nil];
        thread.name=@"com.apple.legacy.NSURLSession.network"; [thread start];
    });
    return thread;
}
@interface FBPNetworkBlock (Thread)
+ (void)threadMain:(id)unused;
@end
@implementation FBPNetworkBlock (Thread)
+ (void)threadMain:(id)unused { @autoreleasepool {
    NSRunLoop *loop=[NSRunLoop currentRunLoop];
    [loop addPort:[NSPort port] forMode:NSDefaultRunLoopMode]; // keeps the run loop alive
    for(;;) @autoreleasepool { [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]]; }
} }
@end
static void FBPOnNetworkThread(void (^block)(void)) {
    FBPNetworkBlock *b=[[FBPNetworkBlock alloc] init]; b->block=[block copy];
    [b performSelector:@selector(run) onThread:FBPNetworkThread() withObject:nil waitUntilDone:NO];
}

static NSError *FBPURLError(NSInteger code, NSString *description, NSURL *url) {
    NSMutableDictionary *info=[NSMutableDictionary dictionaryWithObject:description forKey:NSLocalizedDescriptionKey];
    if(url) {
        [info setObject:url forKey:NSURLErrorFailingURLErrorKey];
        [info setObject:url.absoluteString forKey:NSURLErrorFailingURLStringErrorKey];
    }
    return [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:info];
}

// In-memory cookies of an ephemeral configuration. NSURLConnection can only use the process-wide,
// persistent NSHTTPCookieStorage, so ephemeral requests bypass it and carry these explicitly.
@interface FBPCookieJar : NSObject
- (void)storeCookiesFromResponse:(NSURLResponse *)response;
- (NSString *)headerForURL:(NSURL *)url;
@end
@implementation FBPCookieJar { NSMutableArray *_cookies; }
- (id)init { if((self=[super init])) _cookies=[NSMutableArray array]; return self; }
static BOOL FBPCookieMatchesHost(NSHTTPCookie *cookie, NSURL *url) {
    NSString *host=[url.host lowercaseString], *domain=[cookie.domain lowercaseString];
    if(!host || !domain) return NO;
    if(![domain hasPrefix:@"."]) return [host isEqualToString:domain];
    return [host hasSuffix:domain] || [host isEqualToString:[domain substringFromIndex:1]];
}
static BOOL FBPCookieMatchesPath(NSHTTPCookie *cookie, NSURL *url) {
    NSString *path=url.path.length ? url.path : @"/", *prefix=cookie.path.length ? cookie.path : @"/";
    if(![path hasPrefix:prefix]) return NO;
    return path.length==prefix.length || [prefix hasSuffix:@"/"] || [path characterAtIndex:prefix.length]=='/';
}
- (void)storeCookiesFromResponse:(NSURLResponse *)response {
    if(![response isKindOfClass:[NSHTTPURLResponse class]]) return;
    NSArray *received=[NSHTTPCookie cookiesWithResponseHeaderFields:[(NSHTTPURLResponse *)response allHeaderFields] forURL:response.URL];
    @synchronized(self) {
        for(NSHTTPCookie *cookie in received) {
            if(!FBPCookieMatchesHost(cookie, response.URL)) continue;
            NSUInteger existing=[_cookies indexOfObjectPassingTest:^BOOL(NSHTTPCookie *other, NSUInteger i, BOOL *stop) {
                return [other.name isEqual:cookie.name] && [other.domain isEqual:cookie.domain] && [other.path isEqual:cookie.path];
            }];
            if(existing!=NSNotFound) [_cookies removeObjectAtIndex:existing];
            if(!cookie.expiresDate || [cookie.expiresDate timeIntervalSinceNow]>0) [_cookies addObject:cookie];
        }
    }
}
- (NSString *)headerForURL:(NSURL *)url {
    BOOL secure=[[url.scheme lowercaseString] isEqual:@"https"];
    NSMutableArray *matching=[NSMutableArray array];
    @synchronized(self) {
        for(NSHTTPCookie *cookie in _cookies) {
            if(cookie.expiresDate && [cookie.expiresDate timeIntervalSinceNow]<=0) continue;
            if((secure || !cookie.isSecure) && FBPCookieMatchesHost(cookie, url) && FBPCookieMatchesPath(cookie, url)) [matching addObject:cookie];
        }
    }
    if(!matching.count) return nil;
    return [[NSHTTPCookie requestHeaderFieldsWithCookies:matching] objectForKey:@"Cookie"];
}
@end

// NSURLSession's documented default for timeoutIntervalForResource: 7 days.
static const NSTimeInterval FBPDefaultResourceTimeout=7*24*60*60;

@interface FBPURLSessionConfiguration ()
@property(strong) id nativeConfiguration;
@property(strong) FBPCookieJar *cookieJar; // Set only for ephemeral configurations on the legacy transport.
@end
@implementation FBPURLSessionConfiguration
@synthesize timeoutIntervalForRequest=_timeoutIntervalForRequest, timeoutIntervalForResource=_timeoutIntervalForResource, requestCachePolicy=_requestCachePolicy, HTTPAdditionalHeaders=_HTTPAdditionalHeaders, HTTPShouldSetCookies=_HTTPShouldSetCookies, HTTPShouldUsePipelining=_HTTPShouldUsePipelining;
+ (instancetype)defaultSessionConfiguration { return [[self alloc] init]; }
+ (instancetype)ephemeralSessionConfiguration {
    FBPURLSessionConfiguration *c=[[self alloc] init];
    Class native=FBPNative(@"NSURLSessionConfiguration");
    if(native) c.nativeConfiguration=[native ephemeralSessionConfiguration];
    else c.cookieJar=[FBPCookieJar new];
    return c;
}
- (id)init {
    if((self=[super init])) {
        _timeoutIntervalForRequest=60; _timeoutIntervalForResource=FBPDefaultResourceTimeout; _HTTPShouldSetCookies=YES;
        _nativeConfiguration=[FBPNative(@"NSURLSessionConfiguration") defaultSessionConfiguration];
    }
    return self;
}
#define CONFIG_ACCESS(type, name, setter) \
- (type)name { @synchronized(self) { return _nativeConfiguration ? [_nativeConfiguration name] : _##name; } } \
- (void)setter:(type)v { @synchronized(self) { _##name=v; [_nativeConfiguration setter:v]; } }
CONFIG_ACCESS(NSTimeInterval, timeoutIntervalForRequest, setTimeoutIntervalForRequest)
CONFIG_ACCESS(NSTimeInterval, timeoutIntervalForResource, setTimeoutIntervalForResource)
CONFIG_ACCESS(NSURLRequestCachePolicy, requestCachePolicy, setRequestCachePolicy)
CONFIG_ACCESS(BOOL, HTTPShouldSetCookies, setHTTPShouldSetCookies)
CONFIG_ACCESS(BOOL, HTTPShouldUsePipelining, setHTTPShouldUsePipelining)
#undef CONFIG_ACCESS
- (NSDictionary *)HTTPAdditionalHeaders { @synchronized(self) { return _nativeConfiguration ? [_nativeConfiguration HTTPAdditionalHeaders] : _HTTPAdditionalHeaders; } }
- (void)setHTTPAdditionalHeaders:(NSDictionary *)v { @synchronized(self) { _HTTPAdditionalHeaders=[v copy]; [_nativeConfiguration setHTTPAdditionalHeaders:v]; } }
- (id)copyWithZone:(NSZone *)zone {
    @synchronized(self) {
        FBPURLSessionConfiguration *c=[[[self class] allocWithZone:zone] init];
        c.timeoutIntervalForRequest=self.timeoutIntervalForRequest;
        c.timeoutIntervalForResource=self.timeoutIntervalForResource;
        c.requestCachePolicy=self.requestCachePolicy;
        c.HTTPAdditionalHeaders=self.HTTPAdditionalHeaders;
        c.HTTPShouldSetCookies=self.HTTPShouldSetCookies;
        c.HTTPShouldUsePipelining=self.HTTPShouldUsePipelining;
        c.cookieJar=_cookieJar; // Like a native HTTPCookieStorage: copies refer to the same store.
        c.nativeConfiguration=[_nativeConfiguration copy];
        return c;
    }
}
@end

@class FBPNativeSessionDelegate;
@interface FBPURLSession ()
@property(strong) NSMutableSet *tasks;
@property(strong) NSOperation *lastCallback;
@property(strong) NSObject *callbackMonitor;
@property BOOL invalidating;
@property BOOL invalidated;
@property BOOL shared;
@property NSUInteger nextIdentifier;
@property(strong) id nativeSession;
@property(strong) FBPNativeSessionDelegate *nativeBridge;
- (void)enqueue:(void (^)(void))block;
- (void)finished:(FBPURLSessionTask *)task;
- (FBPURLSessionTask *)wrapperForNative:(id)task;
- (void)nativeInvalidated:(NSError *)error;
@end
@interface FBPURLSessionTask ()
@property(readwrite) NSUInteger taskIdentifier;
@property(readwrite,copy) NSURLRequest *originalRequest;
@property(readwrite,copy) NSURLRequest *currentRequest;
@property(readwrite,strong) NSURLResponse *response;
@property(readwrite,strong) NSError *error;
@property(readwrite) FBPURLSessionTaskState state;
@property(readwrite) int64_t countOfBytesReceived;
@property(readwrite) int64_t countOfBytesExpectedToReceive;
@property(readwrite) int64_t countOfBytesSent;
@property(readwrite) int64_t countOfBytesExpectedToSend;
@property(strong) id nativeTask;
@property(strong) FBPURLSession *session;
@property(strong) NSURLConnection *connection;
@property(strong) NSMutableData *data;
@property(copy) id completion;
@property NSUInteger suspendCount;
@property BOOL started;
@property NSUInteger holdCount;                 // Reasons why transport events must wait; see -deliver:.
@property(strong) NSMutableArray *heldEvents;
@property NSUInteger redirectCount;
@property(strong) id taskDelegate;
@property(strong) NSURL *bodyFile;
@property BOOL hasResourceTimer;
@property BOOL ephemeral;                       // Must not touch the persistent cookie, cache and credential stores.
@property(strong) FBPCookieJar *cookieJar;      // Of an ephemeral session that sets cookies.
@property(copy) void (^onResponse)(NSURLResponse *);
@property(copy) void (^onData)(NSData *);
@property(copy) void (^onFinish)(NSError *);
@property BOOL terminal;
@property BOOL download;
@property(strong) NSOutputStream *fileStream;
@property(strong) NSURL *fileURL;
- (void)finish:(NSError *)error;
- (void)nativeFinishedWithData:(NSData *)data location:(NSURL *)location response:(NSURLResponse *)response error:(NSError *)error;
- (void)nativeDownloaded:(NSURL *)location;
- (void)startWithRequest:(NSURLRequest *)request;
- (void)performRedirect:(NSURLRequest *)request response:(NSHTTPURLResponse *)response completion:(void (^)(NSURLRequest *))completion;
- (BOOL)performChallenge:(NSURLAuthenticationChallenge *)challenge completion:(FBPAuthCompletion)completion;
- (BOOL)performResponse:(NSURLResponse *)response completion:(void (^)(BOOL allow))completion;
- (BOOL)performCaching:(NSCachedURLResponse *)proposed completion:(void (^)(NSCachedURLResponse *))completion;
- (void)performData:(NSData *)data;
- (void)performSentBytes:(int64_t)bytes total:(int64_t)total expected:(int64_t)expected;
- (void)performWrittenBytes:(int64_t)bytes total:(int64_t)total expected:(int64_t)expected;
@end
@interface FBPNativeSessionDelegate : NSObject { BOOL _handlesSessionChallenges; }
@property(strong) FBPURLSession *owner;
- (id)initWithOwner:(FBPURLSession *)owner;
@end

@implementation FBPURLSession
@synthesize configuration=_configuration, delegate=_delegate, delegateQueue=_delegateQueue, sessionDescription=_sessionDescription;
+ (instancetype)sharedSession { static FBPURLSession *shared; static dispatch_once_t once; dispatch_once(&once, ^{ shared=[self sessionWithConfiguration:[FBPURLSessionConfiguration defaultSessionConfiguration]]; shared->_shared=YES; }); return shared; }
+ (instancetype)sessionWithConfiguration:(FBPURLSessionConfiguration *)c { return [self sessionWithConfiguration:c delegate:nil delegateQueue:nil]; }
+ (instancetype)sessionWithConfiguration:(FBPURLSessionConfiguration *)c delegate:(id)d delegateQueue:(NSOperationQueue *)q {
    if(!c) [NSException raise:NSInvalidArgumentException format:@"configuration must not be nil"];
    FBPURLSession *s=[[self alloc] init]; s->_configuration=[c copy]; s->_delegate=d; s->_delegateQueue=q ?: [[NSOperationQueue alloc] init]; if(!q) s->_delegateQueue.maxConcurrentOperationCount=1; s.tasks=[NSMutableSet set]; s.nextIdentifier=1; s.callbackMonitor=[NSObject new];
    Class native=FBPNative(@"NSURLSession");
    if(native) { FBPNativeSessionDelegate *bridge=[[FBPNativeSessionDelegate alloc] initWithOwner:s]; s.nativeBridge=bridge; NSOperationQueue *transport=[NSOperationQueue new]; transport.maxConcurrentOperationCount=1; s.nativeSession=[native sessionWithConfiguration:s->_configuration.nativeConfiguration delegate:bridge delegateQueue:transport]; }
    return s;
}
- (FBPURLSessionConfiguration *)configuration { @synchronized(self) { return [_configuration copy]; } }
- (id)delegate { @synchronized(self) { return _delegate; } }
- (NSOperationQueue *)delegateQueue { @synchronized(self) { return _delegateQueue; } }
- (NSString *)sessionDescription { @synchronized(self) { return _nativeSession ? [_nativeSession sessionDescription] : _sessionDescription; } }
- (void)setSessionDescription:(NSString *)value { @synchronized(self) { _sessionDescription=[value copy]; [_nativeSession setSessionDescription:value]; } }
- (void)enqueue:(void (^)(void))block { @synchronized(self) { NSObject *monitor=_callbackMonitor; NSBlockOperation *op=[NSBlockOperation blockOperationWithBlock:^{ @synchronized(monitor) { block(); } }]; if(_lastCallback && ![_lastCallback isFinished]) [op addDependency:_lastCallback]; __unsafe_unretained NSOperation *executingOp=op; op.completionBlock=^{ @synchronized(self) { if(self.lastCallback==executingOp) self.lastCallback=nil; } }; _lastCallback=op; [_delegateQueue addOperation:op]; } }
- (void)nativeInvalidated:(NSError *)error { @synchronized(self) { if(_invalidated) return; _invalidated=YES; id d=_delegate; _delegate=nil; [self enqueue:^{ if([d respondsToSelector:@selector(URLSession:didBecomeInvalidWithError:)]) [d URLSession:(id)self didBecomeInvalidWithError:error]; }]; _nativeBridge.owner=nil; _nativeBridge=nil; } }
- (void)checkInvalidation { @synchronized(self) { if(_nativeSession || !_invalidating || _invalidated || [_tasks count]) return; [self nativeInvalidated:nil]; } }
- (void)finished:(FBPURLSessionTask *)task { @synchronized(self) { [_tasks removeObject:task]; [self checkInvalidation]; } }
- (FBPURLSessionTask *)wrapperForNative:(id)native { @synchronized(self) { for(FBPURLSessionTask *t in _tasks) if(t.nativeTask==native) return t; return nil; } }
- (void)finishTasksAndInvalidate { @synchronized(self) { if(_shared) return; _invalidating=YES; if(_nativeSession) [_nativeSession finishTasksAndInvalidate]; else [self checkInvalidation]; } }
- (void)invalidateAndCancel { NSArray *tasks; @synchronized(self) { if(_shared) return; _invalidating=YES; if(_nativeSession) { [_nativeSession invalidateAndCancel]; return; } tasks=[_tasks allObjects]; } for(FBPURLSessionTask *t in tasks) [t cancel]; [self checkInvalidation]; }
- (void)getTasksWithCompletionHandler:(void (^)(NSArray *,NSArray *,NSArray *))completion { if(!completion) return; NSMutableArray *d=[NSMutableArray array], *u=[NSMutableArray array], *f=[NSMutableArray array]; @synchronized(self) { for(id t in _tasks) { if([t isKindOfClass:[FBPURLSessionUploadTask class]]) [u addObject:t]; else if([t isKindOfClass:[FBPURLSessionDownloadTask class]]) [f addObject:t]; else [d addObject:t]; } } [self enqueue:^{ completion(d,u,f); }]; }
- (void)getAllTasksWithCompletionHandler:(void (^)(NSArray *))completion {
    if(!completion) return;
    NSArray *tasks; @synchronized(self) { tasks=[_tasks allObjects]; }
    [self enqueue:^{ completion(tasks); }];
}
- (id)task:(Class)cls request:(NSURLRequest *)request completion:(id)completion { return [self task:cls request:request body:nil file:nil completion:completion]; }
- (id)task:(Class)cls request:(NSURLRequest *)request body:(NSData *)body file:(NSURL *)file completion:(id)completion {
    if(!request.URL) [NSException raise:NSInvalidArgumentException format:@"request URL must not be nil"];
    @synchronized(self) {
        if(_invalidating) [NSException raise:NSInternalInconsistencyException format:@"Session is invalidated"];
        FBPURLSessionTask *t=[[cls alloc] init]; t.session=self; t.download=[t isKindOfClass:[FBPURLSessionDownloadTask class]]; t.completion=completion;
        if(_nativeSession) {
            // Tasks without a handler report through the delegate bridge, which also retires their wrappers.
            void (^finish)(NSData *,NSURLResponse *,NSError *)=^(NSData *data,NSURLResponse *r,NSError *e) { [t nativeFinishedWithData:data location:nil response:r error:e]; };
            if(t.download) t.nativeTask=completion
                ? [_nativeSession downloadTaskWithRequest:request completionHandler:^(NSURL *url,NSURLResponse *r,NSError *e) { [t nativeFinishedWithData:nil location:url response:r error:e]; }]
                : [_nativeSession downloadTaskWithRequest:request];
            else if(file) t.nativeTask=completion
                ? [_nativeSession uploadTaskWithRequest:request fromFile:file completionHandler:finish]
                : [_nativeSession uploadTaskWithRequest:request fromFile:file];
            else if([t isKindOfClass:[FBPURLSessionUploadTask class]]) t.nativeTask=completion
                ? [_nativeSession uploadTaskWithRequest:request fromData:body completionHandler:finish]
                : [_nativeSession uploadTaskWithRequest:request fromData:body];
            else t.nativeTask=completion
                ? [_nativeSession dataTaskWithRequest:request completionHandler:finish]
                : [_nativeSession dataTaskWithRequest:request];
        } else {
            // Native currentRequest preserves the request's timeout/cache values,
            // even when defaults are applied later by the transport.
            NSMutableURLRequest *r=[request mutableCopy]; if([t isKindOfClass:[FBPURLSessionUploadTask class]]) r.HTTPBody=body;
            for(NSString *key in _configuration.HTTPAdditionalHeaders) if(![r valueForHTTPHeaderField:key]) [r setValue:[[_configuration.HTTPAdditionalHeaders objectForKey:key] description] forHTTPHeaderField:key];
            t.originalRequest=request; t.currentRequest=r; t.taskIdentifier=_nextIdentifier++; t.state=FBPTaskSuspended; t.suspendCount=1; t.countOfBytesExpectedToReceive=-1; t.countOfBytesExpectedToSend=r.HTTPBody ? [r.HTTPBody length] : 0;
            t.ephemeral=_configuration.cookieJar!=nil; if(_configuration.HTTPShouldSetCookies && request.HTTPShouldHandleCookies) t.cookieJar=_configuration.cookieJar;
            if(file) { t.bodyFile=file; t.countOfBytesExpectedToSend=[[[NSFileManager defaultManager] attributesOfItemAtPath:file.path error:NULL] fileSize]; }
        }
        [_tasks addObject:t]; return t;
    }
}
- (FBPURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)r { return [self dataTaskWithRequest:r completionHandler:nil]; }
- (FBPURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)r completionHandler:(void (^)(NSData *,NSURLResponse *,NSError *))c { return [self task:[FBPURLSessionDataTask class] request:r completion:c]; }
- (FBPURLSessionDataTask *)dataTaskWithURL:(NSURL *)u { return [self dataTaskWithRequest:[NSURLRequest requestWithURL:u]]; }
- (FBPURLSessionDataTask *)dataTaskWithURL:(NSURL *)u completionHandler:(void (^)(NSData *,NSURLResponse *,NSError *))c { return [self dataTaskWithRequest:[NSURLRequest requestWithURL:u] completionHandler:c]; }
- (FBPURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromData:(NSData *)d { return [self uploadTaskWithRequest:r fromData:d completionHandler:nil]; }
- (FBPURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromData:(NSData *)d completionHandler:(void (^)(NSData *,NSURLResponse *,NSError *))c { return [self task:[FBPURLSessionUploadTask class] request:r body:d file:nil completion:c]; }
- (FBPURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromFile:(NSURL *)f { return [self uploadTaskWithRequest:r fromFile:f completionHandler:nil]; }
- (FBPURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromFile:(NSURL *)f completionHandler:(void (^)(NSData *,NSURLResponse *,NSError *))c {
    if(![f isFileURL]) [NSException raise:NSInvalidArgumentException format:@"upload source must be a file URL"];
    return [self task:[FBPURLSessionUploadTask class] request:r body:nil file:f completion:c];
}
- (FBPURLSessionDataTask *)fbp_streamTaskWithRequest:(NSURLRequest *)r onResponse:(void (^)(NSURLResponse *))onResponse onData:(void (^)(NSData *))onData onFinish:(void (^)(NSError *))onFinish {
    FBPURLSessionDataTask *t=[self dataTaskWithRequest:r];
    t.onResponse=onResponse; t.onData=onData; t.onFinish=onFinish;
    return t;
}
- (FBPURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)r { return [self downloadTaskWithRequest:r completionHandler:nil]; }
- (FBPURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)r completionHandler:(void (^)(NSURL *,NSURLResponse *,NSError *))c { return [self task:[FBPURLSessionDownloadTask class] request:r completion:c]; }
- (FBPURLSessionDownloadTask *)downloadTaskWithURL:(NSURL *)u { return [self downloadTaskWithRequest:[NSURLRequest requestWithURL:u]]; }
- (FBPURLSessionDownloadTask *)downloadTaskWithURL:(NSURL *)u completionHandler:(void (^)(NSURL *,NSURLResponse *,NSError *))c { return [self downloadTaskWithRequest:[NSURLRequest requestWithURL:u] completionHandler:c]; }
@end

@implementation FBPURLSessionTask
@synthesize taskIdentifier=_taskIdentifier, taskDescription=_taskDescription, originalRequest=_originalRequest, currentRequest=_currentRequest, response=_response, error=_error, state=_state, countOfBytesReceived=_countOfBytesReceived, countOfBytesExpectedToReceive=_countOfBytesExpectedToReceive, countOfBytesSent=_countOfBytesSent, countOfBytesExpectedToSend=_countOfBytesExpectedToSend;
// The SAME monitor protects direct ARC writes, strong returns and ARMv7 int64s.
#define FBP_ACCESS(type, name, setter) \
- (type)name { @synchronized(self) { return _nativeTask ? (type)[_nativeTask name] : _##name; } } \
- (void)setter:(type)value { @synchronized(self) { _##name=value; } }
FBP_ACCESS(NSUInteger, taskIdentifier, setTaskIdentifier)
FBP_ACCESS(NSURLResponse *, response, setResponse)
FBP_ACCESS(FBPURLSessionTaskState, state, setState)
FBP_ACCESS(int64_t, countOfBytesReceived, setCountOfBytesReceived)
FBP_ACCESS(int64_t, countOfBytesExpectedToReceive, setCountOfBytesExpectedToReceive)
FBP_ACCESS(int64_t, countOfBytesSent, setCountOfBytesSent)
FBP_ACCESS(int64_t, countOfBytesExpectedToSend, setCountOfBytesExpectedToSend)
#undef FBP_ACCESS
#define FBP_REQUEST_ACCESS(name, setter) \
- (NSURLRequest *)name { @synchronized(self) { return _nativeTask ? [_nativeTask name] : _##name; } } \
- (void)setter:(NSURLRequest *)value { @synchronized(self) { _##name=[value copy]; } }
FBP_REQUEST_ACCESS(originalRequest, setOriginalRequest)
FBP_REQUEST_ACCESS(currentRequest, setCurrentRequest)
#undef FBP_REQUEST_ACCESS
- (NSError *)error { @synchronized(self) { return _error ?: [_nativeTask error]; } }
- (void)setError:(NSError *)value { @synchronized(self) { _error=value; } }
- (NSString *)taskDescription { @synchronized(self) { return _nativeTask ? [_nativeTask taskDescription] : _taskDescription; } }
- (void)setTaskDescription:(NSString *)value { @synchronized(self) { _taskDescription=[value copy]; [_nativeTask setTaskDescription:value]; } }
- (void)fbp_setTaskDelegate:(id)delegate { @synchronized(self) { if(!_terminal) _taskDelegate=delegate; } }

#pragma mark Lifecycle
- (void)resume { @synchronized(self) {
    if(_nativeTask) { [(FBPURLSessionTask *)_nativeTask resume]; return; }
    if(_terminal || _suspendCount==0) return;
    if(--_suspendCount) return;
    _state=FBPTaskRunning;
    if(_started) { [self releaseHold]; return; }
    _started=YES;
    if(_bodyFile && ![[NSFileManager defaultManager] isReadableFileAtPath:_bodyFile.path]) {
        [self finish:FBPURLError(NSURLErrorFileDoesNotExist, @"The requested URL was not found on this server.", _bodyFile)];
        return;
    }
    if(_download) {
        NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
        _fileURL=[NSURL fileURLWithPath:path];
        _fileStream=[NSOutputStream outputStreamToFileAtPath:path append:NO]; [_fileStream open];
    } else if(_completion) _data=[NSMutableData data];
    NSTimeInterval limit=_session.configuration.timeoutIntervalForResource;
    if(limit>0 && limit<FBPDefaultResourceTimeout) {
        _hasResourceTimer=YES;
        FBPOnNetworkThread(^{ [self performSelector:@selector(resourceTimedOut) withObject:nil afterDelay:limit]; });
    }
    [self startWithRequest:_currentRequest];
} }
// Holding back transport events pauses the task as its delegate sees it. The connection itself keeps
// loading: NSURLConnection cannot be paused or rescheduled once started.
- (void)suspend { @synchronized(self) {
    if(_nativeTask) { [(FBPURLSessionTask *)_nativeTask suspend]; return; }
    if(_terminal || _state==FBPTaskCanceling) return;
    if(_suspendCount++==0 && _started) ++_holdCount;
    _state=FBPTaskSuspended;
} }
- (void)cancel { @synchronized(self) {
    if(_nativeTask) { [_nativeTask cancel]; return; }
    if(_terminal) return;
    _state=FBPTaskCanceling;
    [self abortWithError:FBPURLError(NSURLErrorCancelled, @"cancelled", _currentRequest.URL)];
} }
- (void)resourceTimedOut { @synchronized(self) {
    if(!_terminal) [self abortWithError:FBPURLError(NSURLErrorTimedOut, @"The request timed out.", _currentRequest.URL)];
} }
- (void)abortWithError:(NSError *)error {
    NSURLConnection *connection=_connection;
    if(connection) FBPOnNetworkThread(^{ [connection cancel]; });
    [self finish:error];
}
- (void)finish:(NSError *)error { @synchronized(self) {
    if(_terminal) return;
    _terminal=YES; _error=error;
    if(_state!=FBPTaskCanceling) _state=FBPTaskCompleted; // A cancelled task completes when its callback runs.
    [_fileStream close]; _fileStream=nil; _connection=nil; _heldEvents=nil; _taskDelegate=nil;
    FBPURLSession *session=_session; id completion=_completion, delegate=session.delegate;
    NSData *data=[_data copy]; NSURL *location=_fileURL; void (^onFinish)(NSError *)=_onFinish;
    _completion=nil; _data=nil; _onResponse=nil; _onData=nil; _onFinish=nil;
    if(_hasResourceTimer) FBPOnNetworkThread(^{ [NSObject cancelPreviousPerformRequestsWithTarget:self]; });
    if(onFinish) onFinish(error);
    [session enqueue:^{
        self.state=FBPTaskCompleted;
        if(onFinish) return;
        if(completion) {
            if(self.download) ((void (^)(NSURL *,NSURLResponse *,NSError *))completion)(error?nil:location,self.response,error);
            else ((void (^)(NSData *,NSURLResponse *,NSError *))completion)(error?nil:(data ?: [NSData data]),self.response,error);
        } else {
            if(self.download && !error && [delegate respondsToSelector:@selector(URLSession:downloadTask:didFinishDownloadingToURL:)]) [delegate URLSession:(id)session downloadTask:(id)self didFinishDownloadingToURL:location];
            if([delegate respondsToSelector:@selector(URLSession:task:didCompleteWithError:)]) [delegate URLSession:(id)session task:(id)self didCompleteWithError:error];
        }
        if(location) [[NSFileManager defaultManager] removeItemAtURL:location error:NULL];
    }];
    [session finished:self]; _session=nil;
} }

#pragma mark Native transport results
// Native files are only valid during the native callback. Move to our own file
// before queue hopping; our file in turn exists only during the public callback.
- (void)nativeDownloaded:(NSURL *)location { @synchronized(self) {
    if(!location) return;
    NSURL *owned=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]]];
    NSError *e=nil;
    if([[NSFileManager defaultManager] moveItemAtURL:location toURL:owned error:&e]) _fileURL=owned; else _error=e;
} }
- (void)nativeFinishedWithData:(NSData *)data location:(NSURL *)location response:(NSURLResponse *)response error:(NSError *)error { @synchronized(self) {
    if(_terminal) return;
    if(location) [self nativeDownloaded:location];
    _data=[data mutableCopy]; _response=response;
    [self finish:error ?: _error];
} }

#pragma mark Delegate calls shared by both transports
// The task's own delegate is asked first; the session's delegate handles what it does not implement.
- (id)delegateFor:(SEL)selector { @synchronized(self) {
    if([_taskDelegate respondsToSelector:selector]) return _taskDelegate;
    id d=_session.delegate;
    return [d respondsToSelector:selector] ? d : nil;
} }
// Completion-handler and streaming tasks bypass the delegate for response and data delivery only.
- (BOOL)bypassesDelegate { @synchronized(self) { return _completion || _onFinish; } }
// Wraps a decision callback so that only its first call counts.
static void (^FBPOnce(void (^block)(id value)))(id) {
    __block BOOL called=NO; NSObject *monitor=[NSObject new];
    return ^(id value) { @synchronized(monitor) { if(called) return; called=YES; } block(value); };
}
- (void)performRedirect:(NSURLRequest *)request response:(NSHTTPURLResponse *)response completion:(void (^)(NSURLRequest *))completion {
    id d=[self delegateFor:@selector(URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:)]; FBPURLSession *s=self.session;
    if(!d || !s) { completion(request); return; }
    void (^once)(id)=FBPOnce(completion);
    [s enqueue:^{ [d URLSession:(id)s task:(id)self willPerformHTTPRedirection:response newRequest:request completionHandler:once]; }];
}
static BOOL FBPIsSessionLevelChallenge(NSURLAuthenticationChallenge *challenge) {
    NSString *method=challenge.protectionSpace.authenticationMethod;
    return [method isEqual:NSURLAuthenticationMethodServerTrust] || [method isEqual:NSURLAuthenticationMethodClientCertificate]
        || [method isEqual:NSURLAuthenticationMethodNTLM] || [method isEqual:NSURLAuthenticationMethodNegotiate];
}
// NO when no delegate wants this challenge. Connection-level challenges go to the session method, or to
// the task method if the delegate lacks the former; the others only ever go to the task method.
- (BOOL)performChallenge:(NSURLAuthenticationChallenge *)challenge completion:(FBPAuthCompletion)completion {
    FBPURLSession *s=self.session; id sessionDelegate=s.delegate;
    if(FBPIsSessionLevelChallenge(challenge) && [sessionDelegate respondsToSelector:@selector(URLSession:didReceiveChallenge:completionHandler:)]) {
        [s enqueue:^{ [sessionDelegate URLSession:(id)s didReceiveChallenge:challenge completionHandler:(id)completion]; }];
        return YES;
    }
    id d=[self delegateFor:@selector(URLSession:task:didReceiveChallenge:completionHandler:)];
    if(!d || !s) return NO;
    [s enqueue:^{ [d URLSession:(id)s task:(id)self didReceiveChallenge:challenge completionHandler:(id)completion]; }];
    return YES;
}
// NO when nobody has to decide: the load continues at once.
- (BOOL)performResponse:(NSURLResponse *)response completion:(void (^)(BOOL allow))completion {
    void (^onResponse)(NSURLResponse *)=self.onResponse;
    if(onResponse) { onResponse(response); return NO; }
    if(self.download || [self bypassesDelegate]) return NO;
    id d=[self delegateFor:@selector(URLSession:dataTask:didReceiveResponse:completionHandler:)]; FBPURLSession *s=self.session;
    if(!d || !s) return NO;
    void (^once)(id)=FBPOnce(^(NSNumber *allow) { completion([allow boolValue]); });
    [s enqueue:^{ [d URLSession:(id)s dataTask:(id)self didReceiveResponse:response completionHandler:(id)^(FBPResponseDisposition disposition) {
        if(disposition!=FBPResponseAllow && disposition!=FBPResponseCancel) [NSException raise:NSInvalidArgumentException format:@"Turning a data task into a download or stream task is not supported"];
        once([NSNumber numberWithBool:disposition==FBPResponseAllow]);
    }]; }];
    return YES;
}
// NO when the proposed response should be cached as is.
- (BOOL)performCaching:(NSCachedURLResponse *)proposed completion:(void (^)(NSCachedURLResponse *))completion {
    if(self.download || [self bypassesDelegate]) return NO;
    id d=[self delegateFor:@selector(URLSession:dataTask:willCacheResponse:completionHandler:)]; FBPURLSession *s=self.session;
    if(!d || !s) return NO;
    void (^once)(id)=FBPOnce(completion);
    [s enqueue:^{ [d URLSession:(id)s dataTask:(id)self willCacheResponse:proposed completionHandler:once]; }];
    return YES;
}
- (void)performData:(NSData *)data {
    void (^onData)(NSData *)=self.onData;
    if(onData) { onData(data); return; }
    if([self bypassesDelegate]) return;
    id d=[self delegateFor:@selector(URLSession:dataTask:didReceiveData:)]; FBPURLSession *s=self.session;
    if(d && s) [s enqueue:^{ [d URLSession:(id)s dataTask:(id)self didReceiveData:data]; }];
}
- (void)performSentBytes:(int64_t)bytes total:(int64_t)total expected:(int64_t)expected {
    SEL selector=@selector(URLSession:task:didSendBodyData:totalBytesSent:totalBytesExpectedToSend:);
    FBPURLSession *s=self.session; id own=self.taskDelegate;
    id d=[own respondsToSelector:selector] ? own : ([self bypassesDelegate] ? nil : [self delegateFor:selector]);
    if(d && s) [s enqueue:^{ [d URLSession:(id)s task:(id)self didSendBodyData:bytes totalBytesSent:total totalBytesExpectedToSend:expected]; }];
}
- (void)performWrittenBytes:(int64_t)bytes total:(int64_t)total expected:(int64_t)expected {
    if([self bypassesDelegate]) return;
    id d=[self delegateFor:@selector(URLSession:downloadTask:didWriteData:totalBytesWritten:totalBytesExpectedToWrite:)]; FBPURLSession *s=self.session;
    if(d && s) [s enqueue:^{ [d URLSession:(id)s downloadTask:(id)self didWriteData:bytes totalBytesWritten:total totalBytesExpectedToWrite:expected]; }];
}

#pragma mark Legacy transport
- (void)startWithRequest:(NSURLRequest *)request {
    NSMutableURLRequest *transport=[request mutableCopy]; FBPURLSessionConfiguration *config=_session.configuration;
    if(transport.timeoutInterval==60) transport.timeoutInterval=config.timeoutIntervalForRequest;
    if(transport.cachePolicy==NSURLRequestUseProtocolCachePolicy) transport.cachePolicy=config.requestCachePolicy;
    transport.HTTPShouldHandleCookies=transport.HTTPShouldHandleCookies && config.HTTPShouldSetCookies;
    transport.HTTPShouldUsePipelining=transport.HTTPShouldUsePipelining || config.HTTPShouldUsePipelining;
    if(_ephemeral) {
        [self addEphemeralCookies:transport];
        // The shared cache is persistent, so an ephemeral session never reads it.
        if(transport.cachePolicy==NSURLRequestReturnCacheDataDontLoad) { [self finish:FBPURLError(NSURLErrorResourceUnavailable, @"resource unavailable", transport.URL)]; return; }
        transport.cachePolicy=NSURLRequestReloadIgnoringLocalCacheData;
    }
    if(_bodyFile && ![transport.HTTPMethod isEqual:@"GET"] && ![transport.HTTPMethod isEqual:@"HEAD"]) {
        transport.HTTPBodyStream=[NSInputStream inputStreamWithFileAtPath:_bodyFile.path];
        // Without a length NSURLConnection sends a stream with chunked encoding.
        if(![transport valueForHTTPHeaderField:@"Content-Length"]) [transport setValue:[NSString stringWithFormat:@"%lld",_countOfBytesExpectedToSend] forHTTPHeaderField:@"Content-Length"];
    }
    _connection=[[NSURLConnection alloc] initWithRequest:transport delegate:self startImmediately:NO];
    if(!_connection) { [self finish:FBPURLError(NSURLErrorUnsupportedURL, @"unsupported URL", request.URL)]; return; }
    NSURLConnection *connection=_connection;
    FBPOnNetworkThread(^{ [connection scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:NSRunLoopCommonModes]; [connection start]; });
}
// The request's own HTTPShouldHandleCookies is NO afterwards: the persistent store must not take part.
- (void)addEphemeralCookies:(NSMutableURLRequest *)request {
    NSString *cookies=[_cookieJar headerForURL:request.URL];
    if(cookies && ![request valueForHTTPHeaderField:@"Cookie"]) [request setValue:cookies forHTTPHeaderField:@"Cookie"];
    request.HTTPShouldHandleCookies=NO;
}
// Runs a transport event now, or after the task's holds are released. A hold is taken while the task is
// suspended and while the delegate decides about a response or a redirect.
- (void)deliver:(NSURLConnection *)connection event:(void (^)(void))event { @synchronized(self) {
    if(_terminal || connection!=_connection) return;
    if(!_holdCount) { event(); return; }
    if(!_heldEvents) _heldEvents=[NSMutableArray array];
    [_heldEvents addObject:[event copy]];
} }
- (void)releaseHold { @synchronized(self) {
    if(_terminal) return;
    --_holdCount;
    while(!_holdCount && !_terminal && _heldEvents.count) {
        void (^event)(void)=[_heldEvents objectAtIndex:0];
        [_heldEvents removeObjectAtIndex:0];
        event();
    }
} }
// NSURLConnection behaves differently merely because its delegate implements these, so they are only
// visible when this task has a use for them.
- (BOOL)respondsToSelector:(SEL)selector {
    if(selector==@selector(connection:willSendRequestForAuthenticationChallenge:))
        return [self.session.delegate respondsToSelector:@selector(URLSession:didReceiveChallenge:completionHandler:)]
            || [self delegateFor:@selector(URLSession:task:didReceiveChallenge:completionHandler:)];
    if(selector==@selector(connectionShouldUseCredentialStorage:)) return self.ephemeral;
    if(selector==@selector(connection:needNewBodyStream:)) return self.bodyFile!=nil;
    return [super respondsToSelector:selector];
}
- (BOOL)connectionShouldUseCredentialStorage:(NSURLConnection *)connection { return NO; }
- (NSInputStream *)connection:(NSURLConnection *)connection needNewBodyStream:(NSURLRequest *)request { return [NSInputStream inputStreamWithFileAtPath:self.bodyFile.path]; }
- (NSURLRequest *)connection:(NSURLConnection *)connection willSendRequest:(NSURLRequest *)request redirectResponse:(NSURLResponse *)response { @synchronized(self) {
    if(_terminal) return nil;
    if(!response) { _currentRequest=[request copy]; return request; }
    if(connection!=_connection) return nil; // A connection that the delegate's own redirect replaced.
    if(_ephemeral) {
        [_cookieJar storeCookiesFromResponse:response];
        NSMutableURLRequest *next=[request mutableCopy];
        [next setValue:nil forHTTPHeaderField:@"Cookie"]; // Belongs to the previous URL.
        [self addEphemeralCookies:next]; request=next;
    }
    if(![self delegateFor:@selector(URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:)]) { _currentRequest=[request copy]; return request; }
    // The answer may come at any time, and blocking here would stall every other connection. Refuse the
    // redirect for now, which makes the connection deliver the redirect response itself, and hold that
    // back until the delegate either accepts it as the result or supplies a request to load instead.
    ++_holdCount;
    [self performRedirect:request response:(NSHTTPURLResponse *)response completion:^(NSURLRequest *next) { @synchronized(self) {
        if(_terminal) return;
        if(next) {
            FBPOnNetworkThread(^{ [connection cancel]; });
            [_heldEvents removeAllObjects];
            if(++_redirectCount>20) { [self finish:FBPURLError(NSURLErrorHTTPTooManyRedirects, @"too many HTTP redirects", next.URL)]; return; }
            _currentRequest=[next copy];
            [self startWithRequest:next];
        } else _response=response;
        [self releaseHold];
    } }];
    return nil;
} }
- (void)connection:(NSURLConnection *)connection willSendRequestForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    id sender=challenge.sender;
    BOOL asked=[self performChallenge:challenge completion:^(FBPAuthDisposition disposition, NSURLCredential *credential) {
        FBPOnNetworkThread(^{
            @synchronized(self) { if(_terminal || connection!=_connection) return; }
            switch(disposition) {
            case FBPAuthUseCredential:
                if(credential) [sender useCredential:credential forAuthenticationChallenge:challenge];
                else [sender continueWithoutCredentialForAuthenticationChallenge:challenge];
                break;
            case FBPAuthCancel: [self cancel]; break;
            case FBPAuthRejectProtectionSpace: [sender rejectProtectionSpaceAndContinueWithChallenge:challenge]; break;
            case FBPAuthDefaultHandling: default: [sender performDefaultHandlingForAuthenticationChallenge:challenge]; break;
            }
        });
    }];
    if(!asked) [sender performDefaultHandlingForAuthenticationChallenge:challenge];
}
- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response { [self deliver:connection event:^{
    [_cookieJar storeCookiesFromResponse:response];
    _response=response; _countOfBytesExpectedToReceive=response.expectedContentLength; _countOfBytesReceived=0;
    [_data setLength:0];
    if(_fileStream) { [_fileStream close]; _fileStream=[NSOutputStream outputStreamToFileAtPath:_fileURL.path append:NO]; [_fileStream open]; }
    ++_holdCount;
    if(![self performResponse:response completion:^(BOOL allow) { if(allow) [self releaseHold]; else [self cancel]; }]) --_holdCount;
}]; }
- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data { [self deliver:connection event:^{
    if(_download) {
        const uint8_t *p=data.bytes; NSUInteger left=data.length;
        while(left) {
            NSInteger n=[_fileStream write:p maxLength:left];
            if(n<=0) { [self abortWithError:_fileStream.streamError ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil]]; return; }
            left-=n; p+=n;
        }
    } else [_data appendData:data];
    _countOfBytesReceived+=data.length;
    if(_download) [self performWrittenBytes:data.length total:_countOfBytesReceived expected:_countOfBytesExpectedToReceive];
    else [self performData:data];
}]; }
- (void)connection:(NSURLConnection *)connection didSendBodyData:(NSInteger)bytes totalBytesWritten:(NSInteger)total totalBytesExpectedToWrite:(NSInteger)expected { [self deliver:connection event:^{
    _countOfBytesSent=total; if(expected>0) _countOfBytesExpectedToSend=expected;
    [self performSentBytes:bytes total:total expected:_countOfBytesExpectedToSend];
}]; }
- (void)connectionDidFinishLoading:(NSURLConnection *)connection { [self deliver:connection event:^{ [self finish:nil]; }]; }
- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error { [self deliver:connection event:^{ [self finish:error]; }]; }
- (NSCachedURLResponse *)connection:(NSURLConnection *)connection willCacheResponse:(NSCachedURLResponse *)cached {
    if(self.ephemeral) return nil; // Ephemeral: nothing goes to the persistent cache.
    NSURLRequest *request=self.currentRequest;
    // Asynchronous answer: store the delegate's version here instead of making the connection wait.
    BOOL asked=[self performCaching:cached completion:^(NSCachedURLResponse *chosen) { if(chosen) [[NSURLCache sharedURLCache] storeCachedResponse:chosen forRequest:request]; }];
    return asked ? nil : cached;
}
@end
@implementation FBPURLSessionDataTask @end
@implementation FBPURLSessionUploadTask @end
@implementation FBPURLSessionDownloadTask @end

// Maps native sessions and tasks back to their FBP wrappers. Where no delegate has an opinion, each
// decision method gives the answer native Foundation uses when the method is not implemented.
@implementation FBPNativeSessionDelegate
- (FBPURLSessionTask *)wrapper:(id)native { return [self.owner wrapperForNative:native]; }
// The session-level challenge method has no neutral answer: implementing it keeps the task-level one
// from being asked. So it is only visible when the client's delegate implements it. The answer is fixed at
// creation: native code may ask on its internal queue while a thread that holds the owner's monitor waits
// for that queue in a task factory, so this must not take the monitor.
- (id)initWithOwner:(FBPURLSession *)owner {
    if((self=[super init])) { _owner=owner; _handlesSessionChallenges=[owner.delegate respondsToSelector:@selector(URLSession:didReceiveChallenge:completionHandler:)]; }
    return self;
}
- (BOOL)respondsToSelector:(SEL)selector {
    if(selector==@selector(URLSession:didReceiveChallenge:completionHandler:)) return _handlesSessionChallenges;
    return [super respondsToSelector:selector];
}
- (void)URLSession:(id)s didBecomeInvalidWithError:(NSError *)error { FBPURLSession *owner=self.owner; [owner nativeInvalidated:error]; }
- (void)URLSession:(id)s didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(FBPAuthCompletion)completion {
    FBPURLSession *owner=self.owner; id d=owner.delegate;
    if(!d) { completion(FBPAuthDefaultHandling,nil); return; }
    [owner enqueue:^{ [d URLSession:(id)owner didReceiveChallenge:challenge completionHandler:(id)completion]; }];
}
- (void)URLSession:(id)s task:(id)native didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(FBPAuthCompletion)completion {
    if(![[self wrapper:native] performChallenge:challenge completion:completion]) completion(FBPAuthDefaultHandling,nil);
}
- (void)URLSession:(id)s task:(id)native willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    FBPURLSessionTask *t=[self wrapper:native];
    if(t) [t performRedirect:request response:response completion:completion]; else completion(request);
}
- (void)URLSession:(id)s dataTask:(id)native didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(FBPResponseDisposition))completion {
    if(![[self wrapper:native] performResponse:response completion:^(BOOL allow) { completion(allow ? FBPResponseAllow : FBPResponseCancel); }]) completion(FBPResponseAllow);
}
- (void)URLSession:(id)s dataTask:(id)native willCacheResponse:(NSCachedURLResponse *)proposed completionHandler:(void (^)(NSCachedURLResponse *))completion {
    if(![[self wrapper:native] performCaching:proposed completion:completion]) completion(proposed);
}
- (void)URLSession:(id)s dataTask:(id)native didReceiveData:(NSData *)data { [[self wrapper:native] performData:data]; }
- (void)URLSession:(id)s task:(id)native didSendBodyData:(int64_t)bytes totalBytesSent:(int64_t)total totalBytesExpectedToSend:(int64_t)expected { [[self wrapper:native] performSentBytes:bytes total:total expected:expected]; }
- (void)URLSession:(id)s downloadTask:(id)native didWriteData:(int64_t)bytes totalBytesWritten:(int64_t)total totalBytesExpectedToWrite:(int64_t)expected { [[self wrapper:native] performWrittenBytes:bytes total:total expected:expected]; }
- (void)URLSession:(id)s downloadTask:(id)native didFinishDownloadingToURL:(NSURL *)location { [[self wrapper:native] nativeDownloaded:location]; }
- (void)URLSession:(id)s task:(id)native didCompleteWithError:(NSError *)error { [[self wrapper:native] nativeFinishedWithData:nil location:nil response:[native response] error:error]; }
@end
