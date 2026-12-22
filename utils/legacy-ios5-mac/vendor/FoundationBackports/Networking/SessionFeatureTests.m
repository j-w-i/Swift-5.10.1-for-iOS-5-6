// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
// Behavior of the NSURLConnection transport that needs a scripted server: delegate decisions, ephemeral
// sessions, file uploads, suspension, resource timeout and the overlay's streaming entry point.
// Linux only, through run-host-tests.sh: the authentication test relies on GNUstep passing the connection
// to NSURLProtocol as its client.
#import "FBPURLSession.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned checks, failures;
#define CHECK(x) do { ++checks; if(!(x)) { ++failures; fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); } } while(0)
static BOOL Wait(dispatch_semaphore_t s, double seconds) { return dispatch_semaphore_wait(s,dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)))==0; }
static NSURL *URL(NSString *path) { return [NSURL URLWithString:[@"fbpfixture://fixture.test" stringByAppendingString:path]]; }
static NSString *Text(NSData *data) { return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil; }

#pragma mark Fixture
@interface Fixture : NSURLProtocol <NSURLAuthenticationChallengeSender> { BOOL _stopped; NSURLAuthenticationChallenge *_challenge; } @end
static NSUInteger loadCount;
@implementation Fixture
+ (BOOL)canInitWithRequest:(NSURLRequest *)r { return [r.URL.scheme isEqual:@"fbpfixture"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r { return r; }
- (NSHTTPURLResponse *)status:(NSInteger)status headers:(NSDictionary *)headers { return [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:headers]; }
- (void)respond:(NSHTTPURLResponse *)response { [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed]; }
- (void)send:(NSString *)text { if(!_stopped) [self.client URLProtocol:self didLoadData:[text dataUsingEncoding:NSUTF8StringEncoding]]; }
- (void)done { if(!_stopped) [self.client URLProtocolDidFinishLoading:self]; }
- (void)respondWithText:(NSString *)text headers:(NSDictionary *)headers { [self respond:[self status:200 headers:headers]]; [self send:text]; [self done]; }
- (void)stopLoading { _stopped=YES; }
- (void)startLoading {
    __attribute__((objc_precise_lifetime)) id keepAlive=self; (void)keepAlive; // The connection may drop this protocol while it is still loading.
    ++loadCount;
    NSString *path=self.request.URL.path;
    if([path hasPrefix:@"/redirect"]) {
        NSString *target=[path isEqual:@"/redirect-loop"] ? path : @"/echo-cookie";
        NSHTTPURLResponse *response=[self status:302 headers:@{@"Location":target,@"Set-Cookie":@"hop=1; Path=/"}];
        [self.client URLProtocol:self wasRedirectedToRequest:[NSURLRequest requestWithURL:URL(target)] redirectResponse:response];
        // Refused redirects continue with the redirect response, as NSURLConnection documents.
        if(!_stopped) { [self respond:response]; [self send:@"moved"]; [self done]; }
    } else if([path isEqual:@"/set-cookie"]) [self respondWithText:@"ok" headers:@{@"Set-Cookie":@"id=42; Path=/"}];
    else if([path isEqual:@"/echo-cookie"]) [self respondWithText:[self.request valueForHTTPHeaderField:@"Cookie"] ?: @"none" headers:nil];
    else if([path isEqual:@"/upload"]) {
        NSMutableData *body=[NSMutableData data]; NSInputStream *stream=self.request.HTTPBodyStream; uint8_t buffer[64]; NSInteger n;
        [stream open]; while((n=[stream read:buffer maxLength:sizeof buffer])>0) [body appendBytes:buffer length:n]; [stream close];
        [self respondWithText:[NSString stringWithFormat:@"%@|%@",[self.request valueForHTTPHeaderField:@"Content-Length"],Text(body)] headers:nil];
    } else if([path isEqual:@"/chunks"]) {
        [self respond:[self status:200 headers:nil]];
        NSUInteger i=0; for(NSString *chunk in @[@"one",@"two",@"three"]) [self performSelector:@selector(send:) withObject:chunk afterDelay:0.05*++i];
        [self performSelector:@selector(done) withObject:nil afterDelay:0.05*++i];
    } else if([path isEqual:@"/auth"]) {
        NSURLProtectionSpace *space=[[NSURLProtectionSpace alloc] initWithHost:@"fixture.test" port:80 protocol:@"http" realm:@"r" authenticationMethod:self.request.URL.query];
        _challenge=[[NSURLAuthenticationChallenge alloc] initWithProtectionSpace:space proposedCredential:nil previousFailureCount:0 failureResponse:nil error:nil sender:self];
        id connection=self.client, task=[connection delegate];
        if([task respondsToSelector:@selector(connection:willSendRequestForAuthenticationChallenge:)]) [task connection:connection willSendRequestForAuthenticationChallenge:_challenge];
        else [self answer:@"unasked"];
    } // "/hold" never answers.
}
- (void)answer:(NSString *)text { [self respondWithText:text headers:nil]; }
- (void)useCredential:(NSURLCredential *)c forAuthenticationChallenge:(NSURLAuthenticationChallenge *)ch { [self answer:c.user]; }
- (void)continueWithoutCredentialForAuthenticationChallenge:(NSURLAuthenticationChallenge *)ch { [self answer:@"none"]; }
- (void)cancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)ch { [self answer:@"cancel"]; }
- (void)performDefaultHandlingForAuthenticationChallenge:(NSURLAuthenticationChallenge *)ch { [self answer:@"default"]; }
- (void)rejectProtectionSpaceAndContinueWithChallenge:(NSURLAuthenticationChallenge *)ch { [self answer:@"reject"]; }
@end

#pragma mark Delegates
@interface BaseDelegate : NSObject { @public NSMutableArray *log; NSMutableString *body; dispatch_semaphore_t done; NSError *error; } @end
@implementation BaseDelegate
- (id)init { if((self=[super init])) { log=[NSMutableArray array]; body=[NSMutableString string]; done=dispatch_semaphore_create(0); } return self; }
- (void)URLSession:(id)s dataTask:(id)t didReceiveData:(NSData *)data { [log addObject:@"data"]; [body appendString:Text(data)]; }
- (void)URLSession:(id)s task:(id)t didCompleteWithError:(NSError *)e { [log addObject:@"complete"]; error=e; dispatch_semaphore_signal(done); }
@end
@interface RedirectDelegate : BaseDelegate { @public NSString *decision; } @end
@implementation RedirectDelegate
- (void)URLSession:(id)s task:(id)t willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    [log addObject:[NSString stringWithFormat:@"redirect %ld %@",(long)response.statusCode,request.URL.path]];
    NSURLRequest *next=[decision isEqual:@"refuse"] ? nil : [decision isEqual:@"replace"] ? [NSURLRequest requestWithURL:URL(@"/chunks")] : request;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,30*NSEC_PER_MSEC),dispatch_get_global_queue(0,0),^{ completion(next); completion(nil); });
}
@end
@interface ResponseDelegate : BaseDelegate { @public BOOL allow; } @end
@implementation ResponseDelegate
- (void)URLSession:(id)s dataTask:(id)t didReceiveResponse:(NSURLResponse *)r completionHandler:(void (^)(NSInteger))completion {
    [log addObject:@"response"]; BOOL ok=allow;
    // Late on purpose: the fixture's data arrives while the decision is still open.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,120*NSEC_PER_MSEC),dispatch_get_global_queue(0,0),^{ completion(ok ? 1 : 0); });
}
@end
@interface SessionAuthDelegate : BaseDelegate { @public NSInteger disposition; NSURLCredential *credential; } @end
@implementation SessionAuthDelegate
- (void)URLSession:(id)s didReceiveChallenge:(NSURLAuthenticationChallenge *)c completionHandler:(void (^)(NSInteger,NSURLCredential *))completion { [log addObject:@"session-auth"]; completion(disposition,credential); }
@end
@interface TaskAuthDelegate : SessionAuthDelegate @end
@implementation TaskAuthDelegate
- (void)URLSession:(id)s task:(id)t didReceiveChallenge:(NSURLAuthenticationChallenge *)c completionHandler:(void (^)(NSInteger,NSURLCredential *))completion { [log addObject:@"task-auth"]; completion(disposition,credential); }
@end
@interface TaskOnlyAuthDelegate : BaseDelegate @end
@implementation TaskOnlyAuthDelegate
- (void)URLSession:(id)s task:(id)t didReceiveChallenge:(NSURLAuthenticationChallenge *)c completionHandler:(void (^)(NSInteger,NSURLCredential *))completion { [log addObject:@"task-auth"]; completion(1,nil); }
@end
@interface CacheDelegate : BaseDelegate { @public BOOL store; } @end
@implementation CacheDelegate
- (void)URLSession:(id)s dataTask:(id)t willCacheResponse:(NSCachedURLResponse *)proposed completionHandler:(void (^)(NSCachedURLResponse *))completion {
    completion(store ? [[NSCachedURLResponse alloc] initWithResponse:proposed.response data:[@"chosen" dataUsingEncoding:NSUTF8StringEncoding]] : nil); dispatch_semaphore_signal(done);
}
@end

static FBPURLSession *Session(id delegate) { return [FBPURLSession sessionWithConfiguration:[FBPURLSessionConfiguration defaultSessionConfiguration] delegate:delegate delegateQueue:nil]; }
// Loads through a completion handler; returns the body, or nil with *error set.
static NSString *Load(FBPURLSession *session, NSURLRequest *request, NSURLResponse **response, NSError **error) {
    dispatch_semaphore_t done=dispatch_semaphore_create(0); __block NSString *text=nil; __block NSURLResponse *r=nil; __block NSError *e=nil;
    [[session dataTaskWithRequest:request completionHandler:^(NSData *d,NSURLResponse *rr,NSError *ee) { text=Text(d); r=rr; e=ee; dispatch_semaphore_signal(done); }] resume];
    CHECK(Wait(done,5)); if(response) *response=r; if(error) *error=e; return text;
}
static NSString *Get(FBPURLSession *session, NSString *path) { return Load(session,[NSURLRequest requestWithURL:URL(path)],NULL,NULL); }

#pragma mark Tests
static void TestRedirects(void) {
    RedirectDelegate *d=[RedirectDelegate new]; FBPURLSession *s=Session(d); d->decision=@"follow";
    FBPURLSessionTask *t=[s dataTaskWithURL:URL(@"/redirect")]; [t resume]; CHECK(Wait(d->done,5));
    CHECK(([d->log isEqual:@[@"redirect 302 /echo-cookie",@"data",@"complete"]])); CHECK(!d->error);
    CHECK([t.originalRequest.URL.path isEqual:@"/redirect"] && [t.currentRequest.URL.path isEqual:@"/echo-cookie"]);

    d=[RedirectDelegate new]; s=Session(d); d->decision=@"replace"; t=[s dataTaskWithURL:URL(@"/redirect")]; [t resume]; CHECK(Wait(d->done,5));
    CHECK([d->body isEqual:@"onetwothree"] && [t.currentRequest.URL.path isEqual:@"/chunks"]);

    d=[RedirectDelegate new]; s=Session(d); d->decision=@"refuse"; t=[s dataTaskWithURL:URL(@"/redirect")]; [t resume]; CHECK(Wait(d->done,5));
    CHECK([d->body isEqual:@"moved"] && [(NSHTTPURLResponse *)t.response statusCode]==302 && !d->error);

    // Completion handlers bypass response and data delivery, not redirects.
    d=[RedirectDelegate new]; s=Session(d); d->decision=@"refuse"; NSURLResponse *r=nil;
    CHECK([Load(s,[NSURLRequest requestWithURL:URL(@"/redirect")],&r,NULL) isEqual:@"moved"] && [(NSHTTPURLResponse *)r statusCode]==302 && d->log.count==1);
    // An endless chain that the delegate keeps accepting must end with an error.
    d=[RedirectDelegate new]; s=Session(d); d->decision=@"follow"; NSError *e=nil;
    CHECK(!Load(s,[NSURLRequest requestWithURL:URL(@"/redirect-loop")],NULL,&e) && e.code==NSURLErrorHTTPTooManyRedirects);
}
static void TestResponseDisposition(void) {
    ResponseDelegate *d=[ResponseDelegate new]; d->allow=YES; [[Session(d) dataTaskWithURL:URL(@"/chunks")] resume]; CHECK(Wait(d->done,5));
    CHECK(([d->log isEqual:@[@"response",@"data",@"data",@"data",@"complete"]]) && [d->body isEqual:@"onetwothree"]);
    d=[ResponseDelegate new]; d->allow=NO; [[Session(d) dataTaskWithURL:URL(@"/chunks")] resume]; CHECK(Wait(d->done,5));
    CHECK(([d->log isEqual:@[@"response",@"complete"]]) && d->error.code==NSURLErrorCancelled);
}
static NSString *Authenticate(BaseDelegate *d, NSString *method) { return Get(Session(d),[@"/auth?" stringByAppendingString:method]); }
static void TestAuthentication(void) {
    NSString *trust=NSURLAuthenticationMethodServerTrust, *basic=NSURLAuthenticationMethodHTTPBasic;
    CHECK([Authenticate([BaseDelegate new],trust) isEqual:@"unasked"]);
    SessionAuthDelegate *s=[SessionAuthDelegate new]; s->disposition=0; s->credential=[NSURLCredential credentialWithUser:@"me" password:@"x" persistence:NSURLCredentialPersistenceNone];
    CHECK([Authenticate(s,trust) isEqual:@"me"] && [s->log isEqual:@[@"session-auth"]]);
    CHECK([Authenticate(s,basic) isEqual:@"default"] && s->log.count==1); // Not a connection-level challenge.
    s->credential=nil; CHECK([Authenticate(s,trust) isEqual:@"none"]);
    s->disposition=1; CHECK([Authenticate(s,trust) isEqual:@"default"]);
    s->disposition=3; CHECK([Authenticate(s,trust) isEqual:@"reject"]);
    s->disposition=2; NSError *e=nil; CHECK(!Load(Session(s),[NSURLRequest requestWithURL:URL([@"/auth?" stringByAppendingString:trust])],NULL,&e) && e.code==NSURLErrorCancelled);
    TaskAuthDelegate *both=[TaskAuthDelegate new]; both->disposition=1;
    CHECK([Authenticate(both,trust) isEqual:@"default"] && [Authenticate(both,basic) isEqual:@"default"] && ([both->log isEqual:@[@"session-auth",@"task-auth"]]));
    TaskOnlyAuthDelegate *task=[TaskOnlyAuthDelegate new]; // Gets connection-level challenges too.
    CHECK([Authenticate(task,trust) isEqual:@"default"] && [task->log isEqual:@[@"task-auth"]]);
}
static void TestEphemeral(void) {
    FBPURLSessionConfiguration *c=[FBPURLSessionConfiguration ephemeralSessionConfiguration];
    FBPURLSession *s=[FBPURLSession sessionWithConfiguration:c];
    CHECK([Get(s,@"/echo-cookie") isEqual:@"none"]); CHECK([Get(s,@"/set-cookie") isEqual:@"ok"]); CHECK([Get(s,@"/echo-cookie") isEqual:@"id=42"]);
    CHECK([Get([FBPURLSession sessionWithConfiguration:c],@"/echo-cookie") isEqual:@"id=42"]); // The store belongs to the configuration.
    CHECK([Get([FBPURLSession sessionWithConfiguration:[FBPURLSessionConfiguration ephemeralSessionConfiguration]],@"/echo-cookie") isEqual:@"none"]);
    CHECK([[NSHTTPCookieStorage sharedHTTPCookieStorage] cookiesForURL:URL(@"/")].count==0);
    NSString *afterRedirect=Get(s,@"/redirect"); CHECK([afterRedirect rangeOfString:@"hop=1"].length && [afterRedirect rangeOfString:@"id=42"].length);
    FBPURLSessionConfiguration *off=[FBPURLSessionConfiguration ephemeralSessionConfiguration]; off.HTTPShouldSetCookies=NO; s=[FBPURLSession sessionWithConfiguration:off];
    Get(s,@"/set-cookie"); CHECK([Get(s,@"/echo-cookie") isEqual:@"none"]);
    s=[FBPURLSession sessionWithConfiguration:[FBPURLSessionConfiguration ephemeralSessionConfiguration]]; Get(s,@"/set-cookie");
    NSMutableURLRequest *plain=[NSMutableURLRequest requestWithURL:URL(@"/echo-cookie")]; plain.HTTPShouldHandleCookies=NO; CHECK([Load(s,plain,NULL,NULL) isEqual:@"none"]);
    NSError *e=nil; NSMutableURLRequest *cached=[NSMutableURLRequest requestWithURL:URL(@"/echo-cookie")]; cached.cachePolicy=NSURLRequestReturnCacheDataDontLoad; NSUInteger before=loadCount;
    CHECK(!Load(s,cached,NULL,&e) && e.code==NSURLErrorResourceUnavailable && loadCount==before);
}
// The fixture has no cache, so this calls what NSURLConnection would call.
static void TestCaching(void) {
    NSURLResponse *response=[[NSURLResponse alloc] initWithURL:URL(@"/cached") MIMEType:@"text/plain" expectedContentLength:4 textEncodingName:nil];
    NSCachedURLResponse *proposed=[[NSCachedURLResponse alloc] initWithResponse:response data:[@"body" dataUsingEncoding:NSUTF8StringEncoding]];
    NSURLRequest *request=[NSURLRequest requestWithURL:URL(@"/cached")]; NSURLCache *cache=[NSURLCache sharedURLCache];
    CHECK([[Session(nil) dataTaskWithRequest:request] connection:nil willCacheResponse:proposed]==proposed);
    CHECK(![[[FBPURLSession sessionWithConfiguration:[FBPURLSessionConfiguration ephemeralSessionConfiguration]] dataTaskWithRequest:request] connection:nil willCacheResponse:proposed]);
    CacheDelegate *d=[CacheDelegate new]; CHECK(![[Session(d) dataTaskWithRequest:request] connection:nil willCacheResponse:proposed]); CHECK(Wait(d->done,5)); CHECK(![cache cachedResponseForRequest:request]);
    d->store=YES; CHECK(![[Session(d) dataTaskWithRequest:request] connection:nil willCacheResponse:proposed]); CHECK(Wait(d->done,5)); CHECK([Text([cache cachedResponseForRequest:request].data) isEqual:@"chosen"]);
}
static void TestFileUpload(void) {
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    [@"file body" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:URL(@"/upload")]; r.HTTPMethod=@"POST";
    dispatch_semaphore_t done=dispatch_semaphore_create(0); __block NSString *text=nil; __block NSError *error=nil;
    void (^finish)(NSData *,NSURLResponse *,NSError *)=^(NSData *d,NSURLResponse *rr,NSError *e) { text=Text(d); error=e; dispatch_semaphore_signal(done); };
    FBPURLSessionUploadTask *t=[Session(nil) uploadTaskWithRequest:r fromFile:[NSURL fileURLWithPath:path] completionHandler:finish];
    CHECK(t.countOfBytesExpectedToSend==9); [t resume]; CHECK(Wait(done,5)); CHECK([text isEqual:@"9|file body"] && !error);
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    [[Session(nil) uploadTaskWithRequest:r fromFile:[NSURL fileURLWithPath:path] completionHandler:finish] resume]; CHECK(Wait(done,5)); CHECK(!text && error.code==NSURLErrorFileDoesNotExist);
}
static void TestLifecycle(void) {
    BaseDelegate *d=[BaseDelegate new]; FBPURLSession *s=Session(d); FBPURLSessionTask *t=[s dataTaskWithURL:URL(@"/chunks")];
    dispatch_semaphore_t listed=dispatch_semaphore_create(0); __block NSArray *all=nil;
    [s getAllTasksWithCompletionHandler:^(NSArray *tasks) { all=tasks; dispatch_semaphore_signal(listed); }]; CHECK(Wait(listed,5)); CHECK([all isEqual:@[t]]);
    [t resume]; [t suspend]; CHECK(t.state==FBPTaskSuspended); CHECK(!Wait(d->done,0.4)); CHECK(d->log.count==0); // Everything arrived, nothing was delivered.
    [t resume]; CHECK(t.state==FBPTaskRunning || t.state==FBPTaskCompleted); CHECK(Wait(d->done,5)); CHECK([d->body isEqual:@"onetwothree"]);

    // cancel is asynchronous: the state stays "canceling" until the completion callback.
    NSOperationQueue *queue=[NSOperationQueue new]; [queue setSuspended:YES]; d=[BaseDelegate new];
    s=[FBPURLSession sessionWithConfiguration:[FBPURLSessionConfiguration defaultSessionConfiguration] delegate:d delegateQueue:queue];
    t=[s dataTaskWithURL:URL(@"/hold")]; [t resume]; [t cancel]; CHECK(t.state==FBPTaskCanceling); [queue setSuspended:NO]; CHECK(Wait(d->done,5)); CHECK(t.state==FBPTaskCompleted);
    CHECK([d->error.localizedDescription isEqual:@"cancelled"] && [[d->error.userInfo objectForKey:NSURLErrorFailingURLErrorKey] isEqual:URL(@"/hold")]);

    FBPURLSessionConfiguration *c=[FBPURLSessionConfiguration defaultSessionConfiguration]; CHECK(c.timeoutIntervalForResource==604800);
    c.timeoutIntervalForResource=0.2; NSError *e=nil; NSDate *start=[NSDate date];
    CHECK(!Load([FBPURLSession sessionWithConfiguration:c],[NSURLRequest requestWithURL:URL(@"/hold")],NULL,&e) && e.code==NSURLErrorTimedOut && -[start timeIntervalSinceNow]<3);
}
static void TestStreaming(void) {
    BaseDelegate *d=[BaseDelegate new]; FBPURLSession *s=Session(d); NSMutableArray *events=[NSMutableArray array]; dispatch_semaphore_t done=dispatch_semaphore_create(0);
    FBPURLSessionDataTask *t=[s fbp_streamTaskWithRequest:[NSURLRequest requestWithURL:URL(@"/chunks")]
        onResponse:^(NSURLResponse *r) { [events addObject:[NSString stringWithFormat:@"%ld",(long)[(NSHTTPURLResponse *)r statusCode]]]; }
        onData:^(NSData *data) { [events addObject:Text(data)]; } onFinish:^(NSError *e) { [events addObject:e ? @"error" : @"end"]; dispatch_semaphore_signal(done); }];
    [t resume]; CHECK(Wait(done,5)); CHECK(([events isEqual:@[@"200",@"one",@"two",@"three",@"end"]])); [NSThread sleepForTimeInterval:0.1]; CHECK(d->log.count==0);
    // A task delegate is preferred to the session's.
    RedirectDelegate *sessionDelegate=[RedirectDelegate new], *own=[RedirectDelegate new]; sessionDelegate->decision=@"follow"; own->decision=@"refuse"; s=Session(sessionDelegate);
    __block NSString *text=nil; t=[s dataTaskWithURL:URL(@"/redirect") completionHandler:^(NSData *data,NSURLResponse *r,NSError *e) { text=Text(data); dispatch_semaphore_signal(done); }];
    [t fbp_setTaskDelegate:own]; [t resume]; CHECK(Wait(done,5)); CHECK([text isEqual:@"moved"] && own->log.count==1 && sessionDelegate->log.count==0);
}
@interface NSObject (NativeBridge) - (id)initWithOwner:(id)owner; @end
// Native NSURLSession may ask its delegate this on an internal queue that a task factory, holding the session's
// monitor, is waiting for.
static void TestNativeBridge(void) {
    SEL challenge=@selector(URLSession:didReceiveChallenge:completionHandler:); Class bridge=NSClassFromString(@"FBPNativeSessionDelegate");
    CHECK(![[[bridge alloc] initWithOwner:Session([BaseDelegate new])] respondsToSelector:challenge]);
    FBPURLSession *s=Session([SessionAuthDelegate new]); id b=[[bridge alloc] initWithOwner:s]; dispatch_semaphore_t done=dispatch_semaphore_create(0); __block BOOL responds=NO;
    @synchronized(s) {
        dispatch_async(dispatch_get_global_queue(0,0),^{ responds=[b respondsToSelector:challenge]; dispatch_semaphore_signal(done); });
        CHECK(Wait(done,2));
    }
    CHECK(responds);
}

int main(int argc, char **argv) { @autoreleasepool {
    setvbuf(stdout,NULL,_IOLBF,0);
    [NSURLProtocol registerClass:[Fixture class]];
    struct { const char *name; void (*run)(void); } tests[]={{"redirects",TestRedirects},{"response",TestResponseDisposition},{"auth",TestAuthentication},{"ephemeral",TestEphemeral},{"caching",TestCaching},{"upload",TestFileUpload},{"lifecycle",TestLifecycle},{"streaming",TestStreaming},{"native bridge",TestNativeBridge}};
    for(size_t i=0;i<sizeof tests/sizeof *tests;i++) {
        if(argc>1 && strcmp(argv[1],tests[i].name)) continue;
        unsigned before=failures; @autoreleasepool { tests[i].run(); }
        printf("%s %s\n",failures==before ? "PASS" : "FAIL",tests[i].name);
    }
    printf("%u checks, %u failures\n",checks,failures);
    return failures!=0;
} }
