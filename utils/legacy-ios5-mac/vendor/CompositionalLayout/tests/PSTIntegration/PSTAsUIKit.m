#import "PSTAsUIKit.h"

NSString *NSStringFromCGPoint(CGPoint p) { return [NSString stringWithFormat:@"{%g, %g}", p.x, p.y]; }
NSString *NSStringFromDirectionalEdgeInsets(NSDirectionalEdgeInsets i) { return NSStringFromUIEdgeInsets(UIEdgeInsetsMake(i.top, i.leading, i.bottom, i.trailing)); }

@implementation UIColor
+ (UIColor *)clearColor { static UIColor *color; if (!color) color = [self new]; return color; }
@end
@implementation UITraitCollection @end
@implementation UIPanGestureRecognizer
- (CGPoint)translationInView:(UIView *)view { return CGPointZero; }
@end

// The tests do not look at these values.
#define IGNORED(type, getter, setter, value) - (type)getter { return value; } - (void)setter:(type)ignored {}
@implementation UIView (PSTIntegration)
IGNORED(UIColor *, backgroundColor, setBackgroundColor, nil)
IGNORED(BOOL, clipsToBounds, setClipsToBounds, NO)
- (UITraitCollection *)traitCollection { return nil; }
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsZero; }
- (NSArray *)constraints { return @[]; }
- (CGSize)sizeThatFits:(CGSize)size { return self.bounds.size; }
@end
@implementation UIScrollView (PSTIntegration)
IGNORED(BOOL, pagingEnabled, setPagingEnabled, NO)
IGNORED(BOOL, directionalLockEnabled, setDirectionalLockEnabled, NO)
IGNORED(BOOL, showsHorizontalScrollIndicator, setShowsHorizontalScrollIndicator, NO)
IGNORED(BOOL, showsVerticalScrollIndicator, setShowsVerticalScrollIndicator, NO)
IGNORED(CGFloat, decelerationRate, setDecelerationRate, 0)
IGNORED(NSInteger, contentInsetAdjustmentBehavior, setContentInsetAdjustmentBehavior, 0)
- (UIEdgeInsets)adjustedContentInset { return self.contentInset; }
- (UIPanGestureRecognizer *)panGestureRecognizer { return nil; }
@end
@implementation NSValue (PSTIntegration)
+ (NSValue *)valueWithCGPoint:(CGPoint)p { return [NSValue valueWithBytes:&p objCType:@encode(CGPoint)]; }
- (CGPoint)CGPointValue { CGPoint p; [self getValue:&p]; return p; }
@end
