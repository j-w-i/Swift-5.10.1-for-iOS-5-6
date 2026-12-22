// UIScene runtime: weak properties, session coding, delegate routing, and scenes configured by the app delegate alone.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "check.h"

void UICInstallSceneLifecycle(void); void UICInstallTraitCollection(void);
@interface NSObject (Scene)
- (id)initWithName:(NSString *)name sessionRole:(NSString *)role; - (void)setDelegateClass:(Class)c; - (void)setStoryboard:(id)s;
- (id)initWithActivityType:(NSString *)type; - (id)delegate; - (void)setDelegate:(id)d;
- (id)_initWithUICRole:(NSString *)r configuration:(id)c identifier:(NSString *)i;
- (NSDictionary *)userInfo; - (void)setUserInfo:(NSDictionary *)u; - (NSString *)persistentIdentifier;
- (id)initWithWindowScene:(id)scene; - (id)windowScene; - (NSSet *)connectedScenes;
- (BOOL)application:(id)a openURL:(id)u sourceApplication:(id)s annotation:(id)x;
@end

static UIStoryboard *Storyboard; static int connected, launchedURLs;
@interface SceneDelegate : UIResponder @property(nonatomic, strong) UIWindow *window; @end
@implementation SceneDelegate
- (void)scene:(id)scene willConnectToSession:(id)session options:(id)options { connected++; CHECK(self.window.rootViewController == Storyboard.initial, "the configuration's storyboard is loaded"); }
@end
@interface AppDelegate : UIResponder @end
@implementation AppDelegate
- (BOOL)application:(id)a openURL:(id)u sourceApplication:(id)s annotation:(id)x { launchedURLs++; return YES; }
- (id)application:(id)a configurationForConnectingSceneSession:(id)session options:(id)options {
    id configuration = [[NSClassFromString(@"UISceneConfiguration") alloc] initWithName:@"Main" sessionRole:@"UIWindowSceneSessionRoleApplication"];
    [configuration setDelegateClass:[SceneDelegate class]]; [configuration setStoryboard:Storyboard];
    return configuration;
}
@end
@interface SubAppDelegate : AppDelegate @end @implementation SubAppDelegate @end

static id Manifest(id self, SEL _cmd, NSString *key) {      // no UISceneConfigurations
    return [key isEqualToString:@"UIApplicationSceneManifest"] ? [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:NO] forKey:@"UIApplicationSupportsMultipleScenes"] : nil;
}
int main(void) { @autoreleasepool {
    class_replaceMethod([NSBundle class], @selector(objectForInfoDictionaryKey:), (IMP)Manifest, "@@:@");
    IMP viewResponder = class_getMethodImplementation([UIView class], @selector(nextResponder));
    UICInstallTraitCollection(); UICInstallSceneLifecycle();
    CHECK(class_getMethodImplementation([UIView class], @selector(nextResponder)) == viewResponder, "only UIWindow's responder chain changes");

    // The implementation class by its own name: the Foundation this links may have an NSUserActivity.
    id activity = [[NSClassFromString(@"UICUserActivityT") alloc] initWithActivityType:@"t"];
    @autoreleasepool { id delegate = [NSObject new]; [activity setDelegate:delegate]; CHECK([activity delegate] == delegate); }
    CHECK([activity delegate] == nil, "weak");

    Class S = NSClassFromString(@"UISceneSession");
    id session = [[S alloc] _initWithUICRole:@"r" configuration:nil identifier:@"id"];
    [session setUserInfo:[NSDictionary dictionaryWithObject:@"v" forKey:@"k"]];
    id decoded = [NSKeyedUnarchiver unarchiveObjectWithData:[NSKeyedArchiver archivedDataWithRootObject:session]];
    CHECK([decoded isEqual:session] && [[[decoded userInfo] objectForKey:@"k"] isEqual:@"v"], "%@", [decoded userInfo]);

    // Replacing the delegate by an instance of a subclass.
    UIApplication *app = [UIApplication sharedApplication];
    AppDelegate *first = [AppDelegate new]; SubAppDelegate *second = [SubAppDelegate new];
    app.delegate = first; app.delegate = second;
    CHECK([second application:app openURL:nil sourceApplication:nil annotation:nil] && launchedURLs == 1);

    Storyboard = [UIStoryboard new]; Storyboard.initial = [UIViewController new];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center postNotificationName:UIApplicationDidFinishLaunchingNotification object:app];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:app];
    CHECK(connected == 1 && [app connectedScenes].count == 1);
    id scene = [[app connectedScenes] anyObject];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    CHECK([window windowScene] == scene && [window nextResponder] == scene);
    FINISH("scene runtime");
} }
