// UITraitCollection: the iOS 13 current-collection and colour API, rotation delivery, and (NATIVE_TRAITS) the accessors
// added to Apple's own class where iOS 8 lacks them.
#import <UIKit/UIKit.h>
#import "check.h"

void UICInstallTraitCollection(void);
@interface Traits : NSObject
+ (id)traitCollectionWithUserInterfaceStyle:(NSInteger)v; + (id)traitCollectionWithDisplayScale:(CGFloat)v;
+ (id)traitCollectionWithDisplayGamut:(NSInteger)v; + (id)traitCollectionWithPreferredContentSizeCategory:(NSString *)v;
+ (id)currentTraitCollection; + (void)setCurrentTraitCollection:(id)c;
- (void)performAsCurrentTraitCollection:(void (^)(void))block;
- (BOOL)hasDifferentColorAppearanceComparedToTraitCollection:(id)other;
- (NSInteger)forceTouchCapability; - (NSInteger)layoutDirection; - (NSInteger)displayGamut; - (NSInteger)verticalSizeClass;
- (NSString *)preferredContentSizeCategory;
@end
#ifdef NATIVE_TRAITS
@interface UITraitCollection : NSObject @end        // iOS 8.0's
@implementation UITraitCollection - (NSInteger)userInterfaceIdiom { return -1; } @end
#endif
@interface UIScreen (Traits) - (id)traitCollection; @end
@interface Controller : UIViewController @property(nonatomic) int changes; @end
@implementation Controller
- (void)traitCollectionDidChange:(id)previous { self.changes++; CHECK([previous verticalSizeClass] == 2); }
@end

int main(void) { @autoreleasepool {
    UICInstallTraitCollection();
    Class T = NSClassFromString(@"UITraitCollection");
#ifdef NATIVE_TRAITS
    id empty = [T new];
    CHECK([empty forceTouchCapability] == 0 && [empty layoutDirection] == -1 && [empty displayGamut] == -1);
    CHECK([[empty preferredContentSizeCategory] isEqualToString:@"_UICTContentSizeCategoryUnspecified"]);
    CHECK([[T traitCollectionWithDisplayGamut:1] isKindOfClass:T] && [[T traitCollectionWithPreferredContentSizeCategory:@"x"] isKindOfClass:T]);
    CHECK(![empty hasDifferentColorAppearanceComparedToTraitCollection:[T new]]);
    __block id inside = nil;
    [empty performAsCurrentTraitCollection:^{ inside = [T currentTraitCollection]; }];
    CHECK(inside == empty);
#else
    id dark = [T traitCollectionWithUserInterfaceStyle:2], light = [T traitCollectionWithUserInterfaceStyle:1];
    CHECK([[T currentTraitCollection] isEqual:[[UIScreen mainScreen] traitCollection]]);
    [dark performAsCurrentTraitCollection:^{
        CHECK([T currentTraitCollection] == dark);
        [light performAsCurrentTraitCollection:^{ CHECK([T currentTraitCollection] == light); }];
        CHECK([T currentTraitCollection] == dark);
    }];
    @try { [dark performAsCurrentTraitCollection:^{ [NSException raise:@"X" format:@"x"]; }]; } @catch (NSException *e) { }
    CHECK([[T currentTraitCollection] isEqual:[[UIScreen mainScreen] traitCollection]], "restored");
    [T setCurrentTraitCollection:dark];
    __block BOOL shared = YES;
    dispatch_sync(dispatch_get_global_queue(0, 0), ^{ });
    NSThread *thread = [[NSThread alloc] initWithTarget:[NSBlockOperation blockOperationWithBlock:^{ shared = [T currentTraitCollection] == dark; }] selector:@selector(start) object:nil];
    [thread start]; while (!thread.isFinished) usleep(1000);
    CHECK([T currentTraitCollection] == dark && !shared, "per thread");

    CHECK([dark hasDifferentColorAppearanceComparedToTraitCollection:light] && ![dark hasDifferentColorAppearanceComparedToTraitCollection:dark]);
    CHECK(![[T traitCollectionWithDisplayScale:2] hasDifferentColorAppearanceComparedToTraitCollection:[T traitCollectionWithDisplayScale:1]], "scale has no colours");

    // Rotation reaches children and presented controllers, each once.
    UIApplication *app = [UIApplication sharedApplication];
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidFinishLaunchingNotification object:app];
    Controller *root = [Controller new], *child = [Controller new], *sheet = [Controller new];
    UIWindow *window = [UIWindow new];
    for (Controller *c in [NSArray arrayWithObjects:root, child, sheet, nil]) { c.view = [UIView new]; [window addSubview:c.view]; }
    root.childViewControllers = [NSArray arrayWithObject:child]; child.parentViewController = root;
    root.presentedViewController = child.presentedViewController = sheet;      // UIKit reports it from children too
    sheet.presentingViewController = root;
    window.rootViewController = root; app.windows = [NSArray arrayWithObject:window];
    app.statusBarOrientation = UIInterfaceOrientationLandscapeLeft;
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidChangeStatusBarOrientationNotification object:app];
    CHECK(root.changes == 1 && child.changes == 1 && sheet.changes == 1, "%d %d %d", root.changes, child.changes, sheet.changes);
#endif
    FINISH("traits");
} }
