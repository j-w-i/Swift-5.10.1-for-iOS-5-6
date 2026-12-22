// See UIKit/UIKit.h. Only behaviour the runtime depends on is modelled:
//  * a deallocated view removes its subviews through -willMoveToSuperview:nil while -superview is still valid;
//  * UIScrollView reports contentOffset changes through KVO;
//  * animation blocks run at once.
#import <UIKit/UIKit.h>
#import "OAStackView.h"

const double kCFCoreFoundationVersionNumber = 690.1;      // iOS 5.1
@implementation OAStackView
- (instancetype)initWithArrangedSubviews:(NSArray *)views { return [super initWithFrame:CGRectZero]; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [super initWithFrame:CGRectZero]; }
@end
@implementation UIResponder - (UIResponder *)nextResponder { return nil; } @end
@implementation UIColor
+ (UIColor *)clearColor { static UIColor *c; return c ?: (c = [self new]); }
+ (UIColor *)blackColor { static UIColor *c; return c ?: (c = [self new]); }
+ (UIColor *)redColor { static UIColor *c; return c ?: (c = [self new]); }
+ (UIColor *)whiteColor { static UIColor *c; return c ?: (c = [self new]); }
+ (UIColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a { return [self new]; }
- (CGColorRef)CGColor { return (__bridge CGColorRef)self; }
@end
@implementation UIFont
+ (UIFont *)fontWithName:(NSString *)name size:(CGFloat)size { UIFont *f = [self new]; f->_fontName = name; f->_pointSize = size; return f; }
+ (UIFont *)systemFontOfSize:(CGFloat)size { return [self fontWithName:@"System" size:size]; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[UIFont class]] && [_fontName isEqual:[o fontName]] && _pointSize == [o pointSize]; }
- (NSUInteger)hash { return _fontName.hash; }
@end
@implementation UIImage @end
@implementation NSAttributedString (Enumeration)
- (void)enumerateAttributesInRange:(NSRange)range options:(NSUInteger)options usingBlock:(void (^)(NSDictionary *, NSRange, BOOL *))block {
    BOOL stop = NO;
    for (NSUInteger i = range.location; i < NSMaxRange(range) && !stop;) {
        NSRange run; NSDictionary *attributes = [self attributesAtIndex:i longestEffectiveRange:&run inRange:range];
        block(attributes ?: [NSDictionary dictionary], run, &stop);
        i = NSMaxRange(run);
    }
}
@end
@implementation NSValue (UIKitGeometry)
+ (NSValue *)valueWithCGSize:(CGSize)s { return [self valueWithSize:s]; } - (CGSize)CGSizeValue { return [self sizeValue]; }
+ (NSValue *)valueWithUIEdgeInsets:(UIEdgeInsets)i { return [self valueWithBytes:&i objCType:@encode(UIEdgeInsets)]; }
- (UIEdgeInsets)UIEdgeInsetsValue { UIEdgeInsets i; [self getValue:&i]; return i; }
@end

@implementation UIView {
    NSMutableArray *_views;
    __unsafe_unretained UIView *_parent;
}
- (instancetype)init { return [self initWithFrame:CGRectZero]; }
- (instancetype)initWithFrame:(CGRect)frame { if ((self = [super init])) { _views = [NSMutableArray new]; self.frame = frame; } return self; }
- (void)dealloc { [self tearDownSubviews]; }
- (void)tearDownSubviews {
    for (UIView *view in _views) { [view willMoveToSuperview:nil]; view->_parent = nil; [view didMoveToSuperview]; }
    _views = nil;
}
- (void)setFrame:(CGRect)f { _frame = f; _bounds.size = f.size; }
- (UIView *)superview { return _parent; }
- (NSArray *)subviews { return [_views copy]; }
- (UIWindow *)window { UIView *v = self; while (v && ![v isKindOfClass:[UIWindow class]]) v = v.superview; return (UIWindow *)v; }
- (UIResponder *)nextResponder { return _parent; }
- (void)addSubview:(UIView *)view {
    if (view->_parent) [view removeFromSuperview];
    [view willMoveToSuperview:self]; [_views addObject:view]; view->_parent = self; [view didMoveToSuperview];
}
- (void)removeFromSuperview {
    UIView *parent = _parent; if (!parent) return;
    UIView *keep = self;
    [self willMoveToSuperview:nil]; _parent = nil; [parent->_views removeObjectIdenticalTo:self]; [keep didMoveToSuperview];
}
- (void)willMoveToSuperview:(UIView *)v {} - (void)didMoveToSuperview {}
- (void)layoutSubviews {} - (void)layoutIfNeeded {} - (void)setNeedsLayout {} - (void)setNeedsDisplay { _displayRequests++; }
- (CGPoint)convertPoint:(CGPoint)p toView:(UIView *)v { return p; } - (CGPoint)convertPoint:(CGPoint)p fromView:(UIView *)v { return p; }
- (CGRect)convertRect:(CGRect)r toView:(UIView *)v { return r; } - (CGRect)convertRect:(CGRect)r fromView:(UIView *)v { return r; }
+ (void)animateWithDuration:(NSTimeInterval)d delay:(NSTimeInterval)w options:(NSUInteger)o animations:(void (^)(void))a completion:(void (^)(BOOL))c { a(); if (c) c(YES); }
@end
@implementation UIControl { __weak id _target; SEL _action; }
- (void)addTarget:(id)t action:(SEL)a forControlEvents:(NSUInteger)e { _target = t; _action = a; }
- (void)sendActionsForControlEvents:(NSUInteger)e { id t = _target; if (t) ((void (*)(id, SEL, id))[t methodForSelector:_action])(t, _action, self); }
@end
int UICHostScrollDeallocs; void *UICHostObservationInfoAtDealloc;
@interface UIView (StandInDealloc) - (void)tearDownSubviews; @end
@implementation UIScrollView
- (void)dealloc { [self tearDownSubviews]; UICHostScrollDeallocs++; UICHostObservationInfoAtDealloc = [(id)self observationInfo]; }
@end
@implementation UITableView @end
@implementation UIActivityIndicatorView
- (instancetype)initWithActivityIndicatorStyle:(NSInteger)style { if ((self = [super initWithFrame:CGRectZero])) _activityIndicatorViewStyle = style; return self; }
- (void)startAnimating { self.animating = YES; } - (void)stopAnimating { self.animating = NO; }
@end
@implementation UILabel
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) { _font = [UIFont systemFontOfSize:17]; _textColor = [UIColor blackColor]; _enabled = YES; _numberOfLines = 1; _lineBreakMode = NSLineBreakByTruncatingTail; }
    return self;
}
- (void)setText:(NSString *)t { if (t == _text || [t isEqualToString:_text]) return; _text = [t copy]; [self setNeedsDisplay]; }
- (void)drawTextInRect:(CGRect)r {} - (CGSize)sizeThatFits:(CGSize)s { return CGSizeMake(self.text.length * 10, 20); }
- (CGRect)textRectForBounds:(CGRect)b limitedToNumberOfLines:(NSInteger)n { return b; }
@end
@implementation UIScreen
+ (UIScreen *)mainScreen { static UIScreen *s; return s ?: (s = [self new]); }
- (CGRect)bounds { return CGRectMake(0, 0, 320, 480); } - (CGFloat)scale { return 1; }
@end
@implementation UIViewController
- (instancetype)initWithNibName:(NSString *)n bundle:(NSBundle *)b { return [super init]; }
- (void)viewDidAppear:(BOOL)a {} - (BOOL)isViewLoaded { return self.view != nil; }
- (void)dismissViewControllerAnimated:(BOOL)a completion:(void (^)(void))c { if (c) c(); }
@end
@implementation UITableViewController
- (void)setTableView:(UITableView *)t { self.view = t; } - (UITableView *)tableView { return (UITableView *)self.view; }
@end
@implementation UIWindow - (void)makeKeyAndVisible {} @end
@implementation UIStoryboard
+ (UIStoryboard *)storyboardWithName:(NSString *)n bundle:(NSBundle *)b { [NSException raise:NSInvalidArgumentException format:@"no storyboard %@", n]; return nil; }
- (id)instantiateInitialViewController { return self.initial; }
@end
@implementation UIApplication
+ (UIApplication *)sharedApplication { static UIApplication *a; if (!a) { a = [self new]; a.statusBarOrientation = UIInterfaceOrientationPortrait; } return a; }
- (UIUserInterfaceLayoutDirection)userInterfaceLayoutDirection { return UIUserInterfaceLayoutDirectionLeftToRight; }
- (UIWindow *)keyWindow { return self.windows.count ? [self.windows objectAtIndex:0] : nil; } - (BOOL)openURL:(NSURL *)u { return YES; }
@end
UIActionSheet *UICHostShownSheet;
@implementation UIActionSheet
- (id)initWithTitle:(NSString *)t delegate:(id)d cancelButtonTitle:(NSString *)c destructiveButtonTitle:(NSString *)x otherButtonTitles:(NSString *)o, ... {
    if ((self = [super initWithFrame:CGRectZero])) _titles = [NSMutableArray arrayWithObject:c]; return self;
}
- (NSInteger)numberOfButtons { return self.titles.count; }
- (NSInteger)addButtonWithTitle:(NSString *)t { [self.titles addObject:t]; return self.titles.count - 1; }
- (NSString *)buttonTitleAtIndex:(NSInteger)i { return [self.titles objectAtIndex:i]; } - (void)showInView:(UIView *)v { UICHostShownSheet = self; }
@end
@implementation UIPasteboard + (UIPasteboard *)generalPasteboard { static UIPasteboard *p; return p ?: (p = [self new]); } @end
void UIImageWriteToSavedPhotosAlbum(UIImage *i, id t, SEL a, void *c) {}
#define NAME(n) NSString *const n = @#n
NAME(UIApplicationDidFinishLaunchingNotification); NAME(UIApplicationDidBecomeActiveNotification); NAME(UIApplicationWillResignActiveNotification);
NAME(UIApplicationDidEnterBackgroundNotification); NAME(UIApplicationWillEnterForegroundNotification); NAME(UIApplicationWillTerminateNotification);
NAME(UIApplicationDidChangeStatusBarOrientationNotification); NAME(UIDeviceOrientationDidChangeNotification); NAME(UIWindowDidBecomeVisibleNotification);
NAME(UIApplicationLaunchOptionsURLKey); NAME(UIApplicationLaunchOptionsSourceApplicationKey); NAME(UIApplicationLaunchOptionsAnnotationKey);
CGContextRef UIGraphicsGetCurrentContext(void) { static int c; return &c; }
