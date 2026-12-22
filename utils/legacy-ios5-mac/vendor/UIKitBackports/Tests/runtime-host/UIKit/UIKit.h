// The part of iOS 5's UIKit that the backport runtime touches, for running it off device. Implemented in
// ../UIKitStandIn.m. Newer API is deliberately absent, so the runtime installs its own versions.
#pragma once
#import <Foundation/Foundation.h>

typedef const void *CFTypeRef, *CGColorRef, *CGContextRef;
typedef long CFIndex;
typedef const void *CFUUIDRef;
CFTypeRef CFRetain(CFTypeRef object); void CFRelease(CFTypeRef object);
static inline CFTypeRef CFBridgingRetain(id object) { return (__bridge_retained CFTypeRef)object; }
static inline CFUUIDRef CFUUIDCreate(const void *a) { return CFBridgingRetain([NSObject new]); }
static inline CFTypeRef CFUUIDCreateString(const void *a, CFUUIDRef u) { return CFBridgingRetain([[NSProcessInfo processInfo] globallyUniqueString]); }
typedef struct UIEdgeInsets { CGFloat top, left, bottom, right; } UIEdgeInsets;
static inline UIEdgeInsets UIEdgeInsetsMake(CGFloat t, CGFloat l, CGFloat b, CGFloat r) { return (UIEdgeInsets){t, l, b, r}; }

static inline CGPoint CGPointMake(CGFloat x, CGFloat y) { return (CGPoint){x, y}; }
static inline CGSize CGSizeMake(CGFloat w, CGFloat h) { return (CGSize){w, h}; }
static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return (CGRect){{x, y}, {w, h}}; }
#define CGPointZero CGPointMake(0, 0)
#define CGSizeZero CGSizeMake(0, 0)
#define CGRectZero CGRectMake(0, 0, 0, 0)
#define CGRectGetWidth(r) ((r).size.width)
#define CGRectGetHeight(r) ((r).size.height)
#define CGRectGetMinX(r) ((r).origin.x)
#define CGRectGetMinY(r) ((r).origin.y)
#define CGRectGetMidX(r) ((r).origin.x + (r).size.width / 2)
#define CGPointEqualToPoint(a, b) NSEqualPoints(a, b)
#define CGRectEqualToRect(a, b) NSEqualRects(a, b)

static inline BOOL UIEdgeInsetsEqualToEdgeInsets(UIEdgeInsets a, UIEdgeInsets b) {
    return a.top == b.top && a.left == b.left && a.bottom == b.bottom && a.right == b.right;
}
static inline CGRect UIEdgeInsetsInsetRect(CGRect r, UIEdgeInsets i) {
    return CGRectMake(r.origin.x + i.left, r.origin.y + i.top, r.size.width - i.left - i.right, r.size.height - i.top - i.bottom);
}
extern const double kCFCoreFoundationVersionNumber;

typedef NS_ENUM(NSInteger, NSTextAlignment) { NSTextAlignmentLeft, NSTextAlignmentCenter, NSTextAlignmentRight };
typedef NS_ENUM(NSInteger, NSLineBreakMode) { NSLineBreakByWordWrapping, NSLineBreakByCharWrapping, NSLineBreakByClipping,
    NSLineBreakByTruncatingHead, NSLineBreakByTruncatingTail, NSLineBreakByTruncatingMiddle };
typedef NS_ENUM(NSInteger, UIInterfaceOrientation) { UIInterfaceOrientationPortrait = 1, UIInterfaceOrientationPortraitUpsideDown,
    UIInterfaceOrientationLandscapeRight, UIInterfaceOrientationLandscapeLeft };
#define UIInterfaceOrientationIsLandscape(o) ((o) == UIInterfaceOrientationLandscapeLeft || (o) == UIInterfaceOrientationLandscapeRight)
typedef NS_ENUM(NSInteger, UIUserInterfaceIdiom) { UIUserInterfaceIdiomPhone, UIUserInterfaceIdiomPad };
#define UI_USER_INTERFACE_IDIOM() UIUserInterfaceIdiomPhone
typedef NS_ENUM(NSInteger, UIUserInterfaceLayoutDirection) { UIUserInterfaceLayoutDirectionLeftToRight, UIUserInterfaceLayoutDirectionRightToLeft };
typedef NS_ENUM(NSInteger, UIApplicationState) { UIApplicationStateActive, UIApplicationStateInactive, UIApplicationStateBackground };
typedef NS_ENUM(NSInteger, UIStatusBarStyle) { UIStatusBarStyleDefault };
enum { UIViewAutoresizingFlexibleWidth = 2, UIViewAutoresizingFlexibleHeight = 16 };
enum { UIViewAnimationOptionAllowUserInteraction = 2, UIViewAnimationOptionBeginFromCurrentState = 4 };
enum { UIControlEventValueChanged = 1 << 12 };
enum { UIActivityIndicatorViewStyleGray = 2 };
enum { UIModalPresentationFullScreen = 0 };

@class UIView, UIWindow, UIViewController, UIStoryboard;
@interface UIResponder : NSObject
- (UIResponder *)nextResponder;
@end
@interface UIColor : NSObject
+ (UIColor *)clearColor; + (UIColor *)blackColor; + (UIColor *)redColor; + (UIColor *)whiteColor;
+ (UIColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
- (CGColorRef)CGColor;
@end
@interface UIFont : NSObject
@property(nonatomic, readonly) NSString *fontName;
@property(nonatomic, readonly) CGFloat pointSize;
+ (UIFont *)fontWithName:(NSString *)name size:(CGFloat)size; + (UIFont *)systemFontOfSize:(CGFloat)size;
@end
@interface UIImage : NSObject @end
@interface UIView : UIResponder
@property(nonatomic) CGRect frame, bounds;
@property(nonatomic) CGPoint center;
@property(nonatomic) NSUInteger autoresizingMask;
@property(nonatomic) BOOL hidden, userInteractionEnabled;
@property(nonatomic, strong) UIColor *backgroundColor;
@property(nonatomic, readonly) UIView *superview;
@property(nonatomic, readonly) NSArray *subviews;
@property(nonatomic, readonly) UIWindow *window;
@property(nonatomic, readonly) NSUInteger displayRequests;      // -setNeedsDisplay count
- (instancetype)initWithFrame:(CGRect)frame;
- (void)addSubview:(UIView *)view; - (void)removeFromSuperview;
- (void)willMoveToSuperview:(UIView *)view; - (void)didMoveToSuperview;
- (void)layoutSubviews; - (void)layoutIfNeeded; - (void)setNeedsLayout; - (void)setNeedsDisplay;
- (CGPoint)convertPoint:(CGPoint)p toView:(UIView *)v; - (CGPoint)convertPoint:(CGPoint)p fromView:(UIView *)v;
- (CGRect)convertRect:(CGRect)r toView:(UIView *)v; - (CGRect)convertRect:(CGRect)r fromView:(UIView *)v;
+ (void)animateWithDuration:(NSTimeInterval)d delay:(NSTimeInterval)w options:(NSUInteger)o
                 animations:(void (^)(void))a completion:(void (^)(BOOL))c;
@end
@interface UIControl : UIView
- (void)addTarget:(id)target action:(SEL)action forControlEvents:(NSUInteger)events;
- (void)sendActionsForControlEvents:(NSUInteger)events;
@end
@interface UIScrollView : UIView
@property(nonatomic) CGPoint contentOffset;
@property(nonatomic) UIEdgeInsets contentInset;
@property(nonatomic) BOOL dragging;
@end
@interface UITableView : UIScrollView @end
@interface UIActivityIndicatorView : UIView
@property(nonatomic) BOOL hidesWhenStopped, animating;
@property(nonatomic, strong) UIColor *color;
@property(nonatomic) NSInteger activityIndicatorViewStyle;
- (instancetype)initWithActivityIndicatorStyle:(NSInteger)style;
- (void)startAnimating; - (void)stopAnimating;
@end
@interface UILabel : UIView
@property(nonatomic, copy) NSString *text;
@property(nonatomic, strong) UIFont *font;
@property(nonatomic, strong) UIColor *textColor, *shadowColor;
@property(nonatomic) NSTextAlignment textAlignment;
@property(nonatomic) NSLineBreakMode lineBreakMode;
@property(nonatomic) NSInteger numberOfLines;
@property(nonatomic) BOOL adjustsFontSizeToFitWidth, highlighted, enabled;
- (void)drawTextInRect:(CGRect)rect;
- (CGSize)sizeThatFits:(CGSize)size;
- (CGRect)textRectForBounds:(CGRect)bounds limitedToNumberOfLines:(NSInteger)lines;
@end
@interface UILabel (Backported)
@property(nonatomic, copy) NSAttributedString *attributedText;
@end
@interface UIScreen : NSObject
@property(nonatomic, readonly) CGRect bounds;
@property(nonatomic, readonly) CGFloat scale;
+ (UIScreen *)mainScreen;
@end
@interface UIViewController : UIResponder
@property(nonatomic, strong) UIView *view;
@property(nonatomic, readonly) BOOL isViewLoaded;
@property(nonatomic) NSInteger modalPresentationStyle;
@property(nonatomic, weak) UIViewController *parentViewController, *presentingViewController;
@property(nonatomic, strong) UIViewController *presentedViewController;
@property(nonatomic, strong) NSArray *childViewControllers;
- (instancetype)initWithNibName:(NSString *)name bundle:(NSBundle *)bundle;
- (void)viewDidAppear:(BOOL)animated;
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion;
@end
@interface UITableViewController : UIViewController
@property(nonatomic, strong) UITableView *tableView;
@end
@interface UIWindow : UIView
@property(nonatomic, strong) UIViewController *rootViewController;
- (void)makeKeyAndVisible;
@end
@interface UIStoryboard : NSObject
@property(nonatomic, strong) UIViewController *initial;
+ (UIStoryboard *)storyboardWithName:(NSString *)name bundle:(NSBundle *)bundle;
- (id)instantiateInitialViewController;
@end
@interface UIApplication : UIResponder
@property(nonatomic, strong) id delegate;
@property(nonatomic) UIInterfaceOrientation statusBarOrientation;
@property(nonatomic) UIApplicationState applicationState;
@property(nonatomic) BOOL statusBarHidden;
@property(nonatomic) UIStatusBarStyle statusBarStyle;
@property(nonatomic) CGRect statusBarFrame;
@property(nonatomic, strong) NSArray *windows;
@property(nonatomic, readonly) UIWindow *keyWindow;
+ (UIApplication *)sharedApplication;
- (UIUserInterfaceLayoutDirection)userInterfaceLayoutDirection;
- (BOOL)openURL:(NSURL *)url;
@end
@protocol UIActionSheetDelegate <NSObject> @end
@interface UIActionSheet : UIView
@property(nonatomic, strong) NSMutableArray *titles;
@property(nonatomic, readonly) NSInteger numberOfButtons;
- (id)initWithTitle:(NSString *)t delegate:(id)d cancelButtonTitle:(NSString *)c destructiveButtonTitle:(NSString *)x otherButtonTitles:(NSString *)o, ...;
- (NSInteger)addButtonWithTitle:(NSString *)title; - (NSString *)buttonTitleAtIndex:(NSInteger)index;
- (void)showInView:(UIView *)view;
@end
extern UIActionSheet *UICHostShownSheet;
@interface UIPasteboard : NSObject
@property(nonatomic, strong) UIImage *image;
@property(nonatomic, copy) NSString *string;
+ (UIPasteboard *)generalPasteboard;
@end
void UIImageWriteToSavedPhotosAlbum(UIImage *image, id target, SEL action, void *context);

// Newer selectors the runtime sends after installing them. Declared for the compiler; the stand-in does not implement them.
@protocol UICHostNewerSelectors
- (id)traitCollection; - (id)overrideTraitCollectionForChildViewController:(UIViewController *)child;
- (void)setWindow:(UIWindow *)window;
@end
// iOS 6's constraint API, which the runtime only uses after checking for it; core_test.m implements it for one run.
enum { NSLayoutAttributeWidth = 7, NSLayoutAttributeHeight = 8, NSLayoutAttributeNotAnAttribute = 0, NSLayoutRelationEqual = 0 };
@interface NSLayoutConstraint : NSObject
@property(nonatomic) float priority;
@property(nonatomic) CGFloat constant;
+ (instancetype)constraintWithItem:(id)a attribute:(NSInteger)b relatedBy:(NSInteger)r toItem:(id)c attribute:(NSInteger)d multiplier:(CGFloat)m constant:(CGFloat)k;
@end
@interface UIView (Constraints)
- (void)addConstraints:(NSArray *)c; - (void)removeConstraints:(NSArray *)c; - (CGSize)systemLayoutSizeFittingSize:(CGSize)size;
@end
// Missing from the Linux Foundation this is built against.
@interface NSAttributedString (Enumeration)
- (void)enumerateAttributesInRange:(NSRange)range options:(NSUInteger)options usingBlock:(void (^)(NSDictionary *, NSRange, BOOL *))block;
@end
@interface NSValue (UIKitGeometry)
+ (NSValue *)valueWithCGSize:(CGSize)size; - (CGSize)CGSizeValue;
+ (NSValue *)valueWithUIEdgeInsets:(UIEdgeInsets)insets; - (UIEdgeInsets)UIEdgeInsetsValue;
@end
extern NSString *const UIApplicationDidFinishLaunchingNotification, *const UIApplicationDidBecomeActiveNotification,
    *const UIApplicationWillResignActiveNotification, *const UIApplicationDidEnterBackgroundNotification,
    *const UIApplicationWillEnterForegroundNotification, *const UIApplicationWillTerminateNotification,
    *const UIApplicationDidChangeStatusBarOrientationNotification, *const UIDeviceOrientationDidChangeNotification,
    *const UIWindowDidBecomeVisibleNotification, *const UIApplicationLaunchOptionsURLKey,
    *const UIApplicationLaunchOptionsSourceApplicationKey, *const UIApplicationLaunchOptionsAnnotationKey;
CGContextRef UIGraphicsGetCurrentContext(void);
