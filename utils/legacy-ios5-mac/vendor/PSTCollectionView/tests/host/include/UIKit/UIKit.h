// Minimal UIKit/QuartzCore stand-in: enough to run PSTCollectionView's layout, reuse, selection and update logic
// on a Linux host. It models state (geometry, hierarchy, layout flags), not rendering, touches or timing:
// animation blocks run at once and completions are queued until HostRunAnimationCompletions().
#pragma once
#import <Foundation/Foundation.h>
#include <float.h>
#include <math.h>

#ifndef CGFLOAT_MAX
#define CGFLOAT_MAX DBL_MAX
#endif
#define IBOutlet
#define TARGET_IPHONE_SIMULATOR 0
#ifndef NS_OPTIONS
#define NS_OPTIONS(type, name) enum name : type name; enum name : type
#endif

static inline CGPoint CGPointMake(CGFloat x, CGFloat y) { return (CGPoint){x, y}; }
static inline CGSize CGSizeMake(CGFloat w, CGFloat h) { return (CGSize){w, h}; }
static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return (CGRect){{x, y}, {w, h}}; }
extern const CGPoint CGPointZero;
extern const CGSize CGSizeZero;
extern const CGRect CGRectZero, CGRectNull;
static inline CGFloat CGRectGetMinX(CGRect r) { return r.origin.x; }
static inline CGFloat CGRectGetMinY(CGRect r) { return r.origin.y; }
static inline CGFloat CGRectGetMidX(CGRect r) { return r.origin.x + r.size.width / 2; }
static inline CGFloat CGRectGetMidY(CGRect r) { return r.origin.y + r.size.height / 2; }
static inline CGFloat CGRectGetMaxX(CGRect r) { return r.origin.x + r.size.width; }
static inline CGFloat CGRectGetMaxY(CGRect r) { return r.origin.y + r.size.height; }
static inline CGFloat CGRectGetWidth(CGRect r) { return r.size.width; }
static inline CGFloat CGRectGetHeight(CGRect r) { return r.size.height; }
static inline BOOL CGPointEqualToPoint(CGPoint a, CGPoint b) { return a.x == b.x && a.y == b.y; }
static inline BOOL CGSizeEqualToSize(CGSize a, CGSize b) { return a.width == b.width && a.height == b.height; }
static inline BOOL CGRectEqualToRect(CGRect a, CGRect b) { return CGPointEqualToPoint(a.origin, b.origin) && CGSizeEqualToSize(a.size, b.size); }
static inline BOOL CGRectIsNull(CGRect r) { return isinf(r.origin.x) || isinf(r.origin.y); }
static inline BOOL CGRectIsEmpty(CGRect r) { return CGRectIsNull(r) || r.size.width == 0 || r.size.height == 0; }
static inline CGRect CGRectInset(CGRect r, CGFloat x, CGFloat y) { return CGRectMake(r.origin.x + x, r.origin.y + y, r.size.width - 2 * x, r.size.height - 2 * y); }
static inline CGRect CGRectUnion(CGRect a, CGRect b) {
    if (CGRectIsNull(a)) return b;
    if (CGRectIsNull(b)) return a;
    CGFloat x = fmin(a.origin.x, b.origin.x), y = fmin(a.origin.y, b.origin.y);
    return CGRectMake(x, y, fmax(CGRectGetMaxX(a), CGRectGetMaxX(b)) - x, fmax(CGRectGetMaxY(a), CGRectGetMaxY(b)) - y);
}
static inline CGRect CGRectIntegral(CGRect r) {
    CGFloat x = floor(r.origin.x), y = floor(r.origin.y);
    return CGRectMake(x, y, ceil(CGRectGetMaxX(r)) - x, ceil(CGRectGetMaxY(r)) - y);
}
static inline CGRect CGRectOffset(CGRect r, CGFloat x, CGFloat y) { r.origin.x += x; r.origin.y += y; return r; }
static inline BOOL CGRectContainsPoint(CGRect r, CGPoint p) {
    return !CGRectIsEmpty(r) && p.x >= r.origin.x && p.x < CGRectGetMaxX(r) && p.y >= r.origin.y && p.y < CGRectGetMaxY(r);
}
// Edges that merely touch do not intersect, but a rect with no extent on an axis does when it lies on the other's
// edge: CoreGraphics reports CGRectZero as intersecting a rect at the origin (COLLECTION-VIEW-LOG.md, batch inserts).
static inline BOOL HostSpansIntersect(CGFloat a, CGFloat aLength, CGFloat b, CGFloat bLength) {
    if (aLength == 0 || bLength == 0) return a <= b + bLength && b <= a + aLength;
    return a < b + bLength && b < a + aLength;
}
static inline BOOL CGRectIntersectsRect(CGRect a, CGRect b) {
    return !CGRectIsNull(a) && !CGRectIsNull(b) &&
        HostSpansIntersect(a.origin.x, a.size.width, b.origin.x, b.size.width) &&
        HostSpansIntersect(a.origin.y, a.size.height, b.origin.y, b.size.height);
}

typedef struct { CGFloat m11, m12, m13, m14, m21, m22, m23, m24, m31, m32, m33, m34, m41, m42, m43, m44; } CATransform3D;
extern const CGAffineTransform CGAffineTransformIdentity;
extern const CATransform3D CATransform3DIdentity;
BOOL CATransform3DIsIdentity(CATransform3D t);
BOOL CATransform3DEqualToTransform(CATransform3D a, CATransform3D b);
BOOL CATransform3DIsAffine(CATransform3D t);
CGAffineTransform CATransform3DGetAffineTransform(CATransform3D t);
CATransform3D CATransform3DMakeAffineTransform(CGAffineTransform t);
CGRect CGRectApplyAffineTransform(CGRect r, CGAffineTransform t);
static inline CGAffineTransform CGAffineTransformMakeScale(CGFloat x, CGFloat y) { return (CGAffineTransform){x, 0, 0, y, 0, 0}; }
static inline CGAffineTransform CGAffineTransformMakeTranslation(CGFloat x, CGFloat y) { return (CGAffineTransform){1, 0, 0, 1, x, y}; }
static inline CGAffineTransform CGAffineTransformMakeRotation(CGFloat a) { return (CGAffineTransform){cos(a), sin(a), -sin(a), cos(a), 0, 0}; }
static inline CATransform3D CATransform3DMakeScale(CGFloat x, CGFloat y, CGFloat z) { CATransform3D t = CATransform3DIdentity; t.m11 = x; t.m22 = y; t.m33 = z; return t; }
static inline CATransform3D CATransform3DMakeTranslation(CGFloat x, CGFloat y, CGFloat z) { CATransform3D t = CATransform3DIdentity; t.m41 = x; t.m42 = y; t.m43 = z; return t; }
static inline CATransform3D CATransform3DMakeRotation(CGFloat a, CGFloat x, CGFloat y, CGFloat z) { return CATransform3DMakeAffineTransform(CGAffineTransformMakeRotation(a)); } // about z only

typedef struct { CGFloat top, left, bottom, right; } UIEdgeInsets;
extern const UIEdgeInsets UIEdgeInsetsZero;
static inline UIEdgeInsets UIEdgeInsetsMake(CGFloat t, CGFloat l, CGFloat b, CGFloat r) { return (UIEdgeInsets){t, l, b, r}; }
static inline BOOL UIEdgeInsetsEqualToEdgeInsets(UIEdgeInsets a, UIEdgeInsets b) { return a.top == b.top && a.left == b.left && a.bottom == b.bottom && a.right == b.right; }
NSString *NSStringFromCGRect(CGRect r);
NSString *NSStringFromCGSize(CGSize s);
NSString *NSStringFromUIEdgeInsets(UIEdgeInsets i);

@interface NSValue (HostGeometry)
+ (NSValue *)valueWithCGRect:(CGRect)r;
+ (NSValue *)valueWithCGSize:(CGSize)s;
- (CGRect)CGRectValue;
- (CGSize)CGSizeValue;
@end
@interface NSIndexPath (HostUIKit)
+ (NSIndexPath *)indexPathForRow:(NSInteger)row inSection:(NSInteger)section;
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inSection:(NSInteger)section;
@property (nonatomic, readonly) NSInteger section, row, item;
@end
@interface NSCoder (HostUIKit)
- (CGSize)decodeCGSizeForKey:(NSString *)key;
- (UIEdgeInsets)decodeUIEdgeInsetsForKey:(NSString *)key;
- (void)encodeCGSize:(CGSize)size forKey:(NSString *)key;
- (void)encodeUIEdgeInsets:(UIEdgeInsets)insets forKey:(NSString *)key;
@end
@interface NSObject (HostUIKit)
- (void)awakeFromNib;
@end

@interface CAMediaTimingFunction : NSObject
+ (instancetype)functionWithName:(NSString *)name;
@end
@interface CATransition : NSObject
+ (instancetype)animation;
@property (nonatomic) double duration;
@property (nonatomic, strong) CAMediaTimingFunction *timingFunction;
@property (nonatomic, copy) NSString *type;
@end
@interface CATransaction : NSObject
+ (void)begin;
+ (void)commit;
+ (void)setDisableActions:(BOOL)flag;
@end
extern NSString *const kCAMediaTimingFunctionEaseInEaseOut, *const kCATransitionFade;

@class UIView, UINib, UIEvent, UIGestureRecognizer;
@interface CALayer : NSObject
@property (nonatomic) CGRect bounds;
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic) CATransform3D transform;
@property (nonatomic) CGFloat zPosition;
@property (nonatomic) float opacity;
- (void)addAnimation:(id)animation forKey:(NSString *)key;
@end

typedef NS_OPTIONS(NSUInteger, UIViewAutoresizing) {
    UIViewAutoresizingFlexibleWidth = 1 << 1, UIViewAutoresizingFlexibleHeight = 1 << 4
};
typedef NS_OPTIONS(NSUInteger, UIViewAnimationOptions) {
    UIViewAnimationOptionAllowUserInteraction = 1 << 1, UIViewAnimationOptionBeginFromCurrentState = 1 << 2
};
enum { UIAccessibilityTraitNone = 0, UIAccessibilityTraitSelected = 1 };

@interface UIResponder : NSObject
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event;
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event;
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event;
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event;
- (BOOL)canBecomeFirstResponder;
- (BOOL)becomeFirstResponder;
- (BOOL)resignFirstResponder;
- (BOOL)canPerformAction:(SEL)action withSender:(id)sender;
@end
@interface NSObject (HostEditActions)
- (void)cut:(id)sender;
- (void)copy:(id)sender;
- (void)paste:(id)sender;
@end
@interface UIView : UIResponder <NSCoding>
- (id)initWithFrame:(CGRect)frame;
@property (nonatomic) CGRect frame, bounds;
@property (nonatomic) CGPoint center;
@property (nonatomic) CGFloat alpha;
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic) BOOL autoresizesSubviews, isAccessibilityElement;
@property (nonatomic) NSInteger tag;
@property (nonatomic, getter=isUserInteractionEnabled) BOOL userInteractionEnabled;
@property (nonatomic) NSUInteger autoresizingMask, accessibilityTraits;
@property (nonatomic, readonly) CALayer *layer;
@property (nonatomic, readonly, unsafe_unretained) UIView *superview;
@property (nonatomic, readonly) NSArray *subviews;
- (void)addSubview:(UIView *)view;
- (void)insertSubview:(UIView *)view atIndex:(NSInteger)index;
- (void)insertSubview:(UIView *)view aboveSubview:(UIView *)sibling;
- (void)removeFromSuperview;
- (void)bringSubviewToFront:(UIView *)view;
- (void)sendSubviewToBack:(UIView *)view;
@property (nonatomic, copy) NSArray *gestureRecognizers;
- (void)addGestureRecognizer:(UIGestureRecognizer *)recognizer;
- (void)setNeedsLayout;
- (void)setNeedsDisplay;
- (void)layoutIfNeeded;
- (void)layoutSubviews;
- (void)layoutSublayersOfLayer:(CALayer *)layer;
+ (BOOL)areAnimationsEnabled;
+ (void)setAnimationsEnabled:(BOOL)enabled;
+ (void)performWithoutAnimation:(void (^)(void))actions;
+ (void)animateWithDuration:(NSTimeInterval)duration animations:(void (^)(void))animations completion:(void (^)(BOOL finished))completion;
+ (void)animateWithDuration:(NSTimeInterval)duration delay:(NSTimeInterval)delay options:(UIViewAnimationOptions)options animations:(void (^)(void))animations completion:(void (^)(BOOL finished))completion;
@end
/// Runs the completions of finished animation blocks, in order.
void HostRunAnimationCompletions(void);

@interface UIControl : UIView @end
@interface UITouch : NSObject
@property (nonatomic) CGPoint location; // stand-in only: content coordinates
- (CGPoint)locationInView:(UIView *)view;
@end
@interface UIEvent : NSObject @end
typedef NS_ENUM(NSInteger, UIGestureRecognizerState) { UIGestureRecognizerStatePossible, UIGestureRecognizerStateBegan };
@protocol UIGestureRecognizerDelegate <NSObject>
@optional
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer;
@end
@interface UIGestureRecognizer : NSObject
@property (nonatomic, unsafe_unretained) id<UIGestureRecognizerDelegate> delegate;
@property (nonatomic, unsafe_unretained) UIView *view;
- (id)initWithTarget:(id)target action:(SEL)action;
@property (nonatomic) UIGestureRecognizerState state;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@property (nonatomic) BOOL cancelsTouchesInView;
@property (nonatomic) CGPoint location; // stand-in only
- (CGPoint)locationInView:(UIView *)view;
- (BOOL)fire;                           // stand-in only: sends the action unless the delegate refuses
@end
@interface UILongPressGestureRecognizer : UIGestureRecognizer @end

extern NSString *const UIMenuControllerDidHideMenuNotification;
@interface UIMenuController : NSObject
+ (UIMenuController *)sharedMenuController;
@property (nonatomic, getter=isMenuVisible) BOOL menuVisible;
- (void)setMenuVisible:(BOOL)visible animated:(BOOL)animated;
- (void)setTargetRect:(CGRect)rect inView:(UIView *)view;
@end

@class UIScrollView;
@protocol UIScrollViewDelegate <NSObject>
@optional
- (void)scrollViewDidScroll:(UIScrollView *)scrollView;
- (void)scrollViewDidZoom:(UIScrollView *)scrollView;
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView;
- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)target;
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate;
- (void)scrollViewWillBeginDecelerating:(UIScrollView *)scrollView;
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView;
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView;
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView;
- (void)scrollViewWillBeginZooming:(UIScrollView *)scrollView withView:(UIView *)view;
- (void)scrollViewDidEndZooming:(UIScrollView *)scrollView withView:(UIView *)view atScale:(CGFloat)scale;
- (BOOL)scrollViewShouldScrollToTop:(UIScrollView *)scrollView;
- (void)scrollViewDidScrollToTop:(UIScrollView *)scrollView;
@end
@interface UIScrollView : UIView
@property (nonatomic) CGPoint contentOffset;
@property (nonatomic) CGSize contentSize;
@property (nonatomic) UIEdgeInsets contentInset;
@property (nonatomic, readonly) BOOL dragging;
@property (nonatomic, unsafe_unretained) id<UIScrollViewDelegate> delegate;
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated;
- (void)scrollRectToVisible:(CGRect)rect animated:(BOOL)animated;
@end

typedef NS_ENUM(NSInteger, UIUserInterfaceLayoutDirection) { UIUserInterfaceLayoutDirectionLeftToRight, UIUserInterfaceLayoutDirectionRightToLeft };
@interface UIApplication : UIResponder
+ (UIApplication *)sharedApplication;
@end
@interface UIScreen : NSObject
+ (UIScreen *)mainScreen;
@property (nonatomic, readonly) CGRect bounds;
@property (nonatomic, readonly) CGFloat scale;
@end
extern NSString *const UINibExternalObjects;
@interface UINib : NSObject
- (NSArray *)instantiateWithOwner:(id)owner options:(NSDictionary *)options;
@end
@interface UIViewController : UIResponder <NSCoding>
@property (nonatomic, strong) UIView *view;
- (id)initWithNibName:(NSString *)name bundle:(NSBundle *)bundle;
- (BOOL)isViewLoaded;
- (void)loadView;
- (void)viewDidLoad;
- (void)viewWillAppear:(BOOL)animated;
@end
