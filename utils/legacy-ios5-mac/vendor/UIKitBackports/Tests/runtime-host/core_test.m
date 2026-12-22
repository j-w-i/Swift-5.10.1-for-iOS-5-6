// UIKitBackports.m as its constructor installs it, on "iOS 5" and, with IOS6, where UIView has constraints.
#import "UIKitBackports.h"
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import "check.h"

// Supplied by the Swift engine and by files outside this test.
static int engineInstalls;
void UICLegacyInitializeAutoLayout(void) { engineInstalls++; }
void UICInstallCollectionViewDisplay(void) {}
id UICLegacyGuideProxyView(id item) { return nil; }
NSArray *UICConstraintsWithVisualFormat(NSString *f, NSUInteger o, NSDictionary *m, NSDictionary *v) { return nil; }

@interface NSObject (Backported)
- (CGSize)sizeWithAttributes:(NSDictionary *)attributes; + (id)systemBackgroundColor;
- (UICLayoutGuide *)layoutMarginsGuide; - (void)setLayoutMargins:(UIEdgeInsets)m;
- (CGSize)systemLayoutSizeFittingSize:(CGSize)s withHorizontalFittingPriority:(float)h verticalFittingPriority:(float)v;
@end
#ifdef IOS6
static NSMutableArray *pinned; static NSUInteger measuredWith;
@implementation NSLayoutConstraint
+ (instancetype)constraintWithItem:(id)a attribute:(NSInteger)b relatedBy:(NSInteger)r toItem:(id)c attribute:(NSInteger)d multiplier:(CGFloat)m constant:(CGFloat)k {
    NSLayoutConstraint *pin = [self new]; pin.constant = k; return pin;
}
@end
@implementation UIView (Constraints)
- (void)addConstraints:(NSArray *)c { [pinned addObjectsFromArray:c]; } - (void)removeConstraints:(NSArray *)c { [pinned removeObjectsInArray:c]; }
- (CGSize)systemLayoutSizeFittingSize:(CGSize)s { measuredWith = pinned.count; return s; }
@end
#endif

// A view the engine has been installed for.
static int invalidations;
@interface EngineView : UIView @end
@implementation EngineView
- (void)invalidateIntrinsicContentSize { invalidations++; }
@end

int main(void) { @autoreleasepool {
    SEL fitting = @selector(systemLayoutSizeFittingSize:withHorizontalFittingPriority:verticalFittingPriority:);
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 50)];
#ifdef IOS6
    pinned = [NSMutableArray array];
    CGSize fitted = [view systemLayoutSizeFittingSize:CGSizeMake(80, 0) withHorizontalFittingPriority:1000 verticalFittingPriority:50];
    CHECK(measuredWith == 2 && pinned.count == 0 && fitted.width == 80);
#else
    // The engine adds its own version, and only where the class has none.
    CHECK(!class_getInstanceMethod([UIView class], fitting));
#endif
    CHECK(engineInstalls == 0, "start-up runs no Swift");

    [view setLayoutMargins:UIEdgeInsetsMake(1, 2, 3, 4)];
    CHECK(NSEqualRects([view layoutMarginsGuide].proxyView.frame, CGRectMake(2, 1, 94, 46)));
    EngineView *engineView = [EngineView new];
    [engineView setLayoutMargins:UIEdgeInsetsMake(8, 8, 8, 8)];
    CHECK(invalidations == 0, "the default assigned again is no change");
    [engineView setLayoutMargins:UIEdgeInsetsMake(1, 2, 3, 4)]; [engineView setLayoutMargins:UIEdgeInsetsMake(1, 2, 3, 4)];
    CHECK(invalidations == 1, "margin constraints need one new solve: %d", invalidations);
    CHECK([[UIColor class] systemBackgroundColor] == [UIColor whiteColor]);
    CHECK([[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:100].activityIndicatorViewStyle == 2);

    // UIFont, as every caller passes; and one line per newline.
    NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:[UIFont systemFontOfSize:12], @"NSFont", @"junk", @"NSParagraphStyle", nil];
    CHECK(NSEqualSizes([@"abc" sizeWithAttributes:attributes], CGSizeMake(30, 20)));
    CHECK(NSEqualSizes([@"abc\n\nabcde" sizeWithAttributes:attributes], CGSizeMake(50, 60)));
    CHECK(NSEqualSizes([@"abc" sizeWithAttributes:nil], CGSizeMake(30, 20)));
    FINISH("core runtime");
} }
