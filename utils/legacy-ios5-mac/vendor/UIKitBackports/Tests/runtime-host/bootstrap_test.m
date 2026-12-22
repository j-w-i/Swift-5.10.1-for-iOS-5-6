// The first message to a method the Auto Layout engine adds must install the engine and then be delivered.
#import "UIKitBackports.h"
#import <objc/runtime.h>
#import "check.h"

void UICInstallAutoLayoutBootstrap(void);
@interface UIView (Engine)
- (CGSize)intrinsicContentSize; - (void)invalidateIntrinsicContentSize;
- (void)setContentHuggingPriority:(float)priority forAxis:(NSInteger)axis;
- (void)notAnEngineMethod;
@end

static int installs, invalidations; static float hugging; static NSInteger huggingAxis;
static CGSize Intrinsic(id self, SEL _cmd) { return CGSizeMake(-1, 7); }
static void Invalidate(id self, SEL _cmd) { invalidations++; }
static void Hug(id self, SEL _cmd, float priority, NSInteger axis) { hugging = priority; huggingAxis = axis; }
void UICLegacyInitializeAutoLayout(void) {      // stands in for the Swift engine
    installs++;
    class_addMethod([UIView class], @selector(intrinsicContentSize), (IMP)Intrinsic, "{CGSize=dd}@:");
    class_addMethod([UIView class], @selector(invalidateIntrinsicContentSize), (IMP)Invalidate, "v@:");
    class_addMethod([UIView class], @selector(setContentHuggingPriority:forAxis:), (IMP)Hug, "v@:fq");
}
@interface Badge : UIView @end
@implementation Badge
- (CGSize)intrinsicContentSize { CGSize size = [super intrinsicContentSize]; size.width = 5; return size; }
@end

int main(int argc, char **argv) { @autoreleasepool {
    UICInstallAutoLayoutBootstrap();
    UIView *view = [UIView new];
    @try { [view notAnEngineMethod]; CHECK(NO); } @catch (NSException *e) { }
    CHECK(![view respondsToSelector:@selector(invalidateIntrinsicContentSize)] && installs == 0, "asking must not install the engine");
    if (argc > 1) {     // a call to super arrives first
        CGSize size = [[Badge new] intrinsicContentSize];
        CHECK(installs == 1 && size.width == 5 && size.height == 7, "%g %g", size.width, size.height);
    } else {
        [view setContentHuggingPriority:750 forAxis:1];
        CHECK(installs == 1 && hugging == 750 && huggingAxis == 1, "%g %ld", hugging, (long)huggingAxis);
    }
    [view invalidateIntrinsicContentSize];
    CHECK(installs == 1 && invalidations == 1);
    @try { [view notAnEngineMethod]; CHECK(NO); } @catch (NSException *e) { }
    FINISH("engine bootstrap");
} }
