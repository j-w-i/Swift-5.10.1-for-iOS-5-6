//
//  UICRefreshControl.m
//  UIKitBackports runtime
//
//  UIRefreshControl (iOS 6), UIScrollView.refreshControl (iOS 10) and UITableViewController.refreshControl
//  (iOS 6). As with UIKit's control, any route into a scroll view works: either property, or the
//  -addSubview: idiom apps used before iOS 10. The control therefore attaches from its superview callbacks.
//

#import "UICRefreshControl.h"
#import <objc/runtime.h>

UIC_CHECKED_AVAILABILITY_BEGIN  // NSTextAlignmentCenter is compiled in; UILabel.attributedText is backported alongside

static char UICRefreshOffsetContext, UICRefreshControlKey;
static const CGFloat UICRefreshHeight = 60;

@interface UICRefreshControl ()
@property(nonatomic, readwrite, getter=isRefreshing) BOOL refreshing;
@end

@implementation UICRefreshControl {
    UIActivityIndicatorView *_spinner;
    UILabel *_title;
    __weak UIScrollView *_scroll;
    CGFloat _insetTop;      // contentInset.top as this control left it
    BOOL _observing, _insetApplied;
    BOOL _armed;            // one ValueChanged per pull: cleared by a pull, set again at rest
}

// A binary built for iOS 5 names this class statically. Where UIKit has the real control, hand that out:
// UIScrollView's own iOS 10 property only works with it. An app subclass keeps the backport.
+ (instancetype)allocWithZone:(NSZone *)zone {
    if (self == [UICRefreshControl class]) {
        Class native = NSClassFromString(@"UIRefreshControl");
        if (native && native != self) return [native allocWithZone:zone];
    }
    return [super allocWithZone:zone];
}
- (instancetype)init { return [self initWithFrame:CGRectMake(0, -UICRefreshHeight, 320, UICRefreshHeight)]; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _armed = YES;
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _spinner.hidesWhenStopped = YES;
        [self addSubview:_spinner];
        _title = [UILabel new];
        _title.textAlignment = NSTextAlignmentCenter;
        _title.backgroundColor = [UIColor clearColor];
        [self addSubview:_title];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _spinner.center = CGPointMake(CGRectGetMidX(self.bounds), 18);
    _title.frame = CGRectMake(0, 30, CGRectGetWidth(self.bounds), 25);
}
- (void)setAttributedTitle:(NSAttributedString *)value {
    _attributedTitle = value;
    _title.attributedText = value;
}
- (void)setTintColor:(UIColor *)value {
    _tintColor = value;
    _spinner.color = value;
    _title.textColor = value;                   // recolours the whole title, the title's own colours included
    _title.attributedText = _attributedTitle;
}

#pragma mark Scroll view attachment

- (void)willMoveToSuperview:(UIView *)superview {
    [super willMoveToSuperview:superview];
    if (!_observing) return;
    // The observer has to go before the scroll view does: iOS 5-10 leave a stale observer behind (or raise)
    // when an observed object is deallocated. During that deallocation the weak reference already reads nil
    // while -superview is still valid, and the insets no longer matter.
    [self.superview removeObserver:self forKeyPath:@"contentOffset" context:&UICRefreshOffsetContext];
    _observing = NO;
    [self restoreInsetAnimated:NO];
    _scroll = nil;
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    UIScrollView *scroll = (UIScrollView *)self.superview;
    if (_observing || ![scroll isKindOfClass:[UIScrollView class]]) return;
    _scroll = scroll;
    self.frame = CGRectMake(0, -UICRefreshHeight, CGRectGetWidth(scroll.bounds), UICRefreshHeight);
    [scroll addObserver:self forKeyPath:@"contentOffset" options:0 context:&UICRefreshOffsetContext];
    _observing = YES;
    if (self.refreshing) [self applyInsetAnimated:NO];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &UICRefreshOffsetContext) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    UIScrollView *scroll = _scroll;
    if (self.refreshing) {
        // The refresh starts under the finger. Room for the control is made once the finger lifts, because
        // moving the inset during a drag makes the content jump.
        if (!_insetApplied && !scroll.dragging) [self applyInsetAnimated:YES];
        return;
    }
    CGFloat pull = -(scroll.contentOffset.y + scroll.contentInset.top);
    if (pull <= 0) _armed = YES;
    else if (_armed && scroll.dragging && pull > UICRefreshHeight) {
        _armed = NO;
        self.refreshing = YES;
        [_spinner startAnimating];
        [self sendActionsForControlEvents:UIControlEventValueChanged];
    }
}

#pragma mark Refreshing

- (void)beginRefreshing {
    if (self.refreshing) return;
    self.refreshing = YES;
    [_spinner startAnimating];
    if (!_scroll.dragging) [self applyInsetAnimated:NO];
}
- (void)endRefreshing {
    if (!self.refreshing) return;
    self.refreshing = NO;
    [_spinner stopAnimating];
    _armed = !_scroll.dragging;     // lowering the inset lengthens a pull in progress; it must not fire again
    [self restoreInsetAnimated:YES];
}
/// Runs a contentInset/contentOffset change with the timing of a scroll view settling.
static void UICAnimateRefresh(void (^changes)(void)) {
    [UIView animateWithDuration:0.25 delay:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:changes completion:nil];
}
/// Sets the top inset. The offset stays the user's (UIScrollView may move content resting on the edge that
/// changes), except that content nobody is holding comes back to the new edge.
static void UICSetTopInset(UIScrollView *scroll, CGFloat top) {
    UIEdgeInsets inset = scroll.contentInset;
    CGPoint offset = scroll.contentOffset;
    inset.top = top;
    scroll.contentInset = inset;
    if (!scroll.dragging && offset.y < -top) offset.y = -top;
    if (!CGPointEqualToPoint(scroll.contentOffset, offset)) scroll.contentOffset = offset;
}
/// Makes room for the control, so that it stays on screen while it refreshes.
- (void)applyInsetAnimated:(BOOL)animated {
    UIScrollView *scroll = _scroll;
    if (!scroll || _insetApplied) return;
    CGFloat top = scroll.contentInset.top + UICRefreshHeight;
    _insetTop = top;
    _insetApplied = YES;
    if (animated) UICAnimateRefresh(^{ UICSetTopInset(scroll, top); });
    else UICSetTopInset(scroll, top);
}
- (void)restoreInsetAnimated:(BOOL)animated {
    if (!_insetApplied) return;
    _insetApplied = NO;
    UIScrollView *scroll = _scroll;
    if (!scroll || scroll.contentInset.top != _insetTop) return;   // the app has set its own inset since
    CGFloat top = _insetTop - UICRefreshHeight;
    if (animated) UICAnimateRefresh(^{ UICSetTopInset(scroll, top); });
    else UICSetTopInset(scroll, top);
}
@end

#pragma mark - refreshControl properties

@interface UICRefreshScrollAdditions : NSObject @end
@implementation UICRefreshScrollAdditions
- (id)refreshControl { return objc_getAssociatedObject(self, &UICRefreshControlKey); }
- (void)setRefreshControl:(UIView *)control {
    UIScrollView *scroll = (UIScrollView *)(id)self;
    UIView *old = objc_getAssociatedObject(scroll, &UICRefreshControlKey);
    if (old == control && control.superview == scroll) return;
    [old removeFromSuperview];
    objc_setAssociatedObject(scroll, &UICRefreshControlKey, control, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (control) [scroll addSubview:control];
}
@end

@interface UICRefreshTableControllerAdditions : NSObject @end
@implementation UICRefreshTableControllerAdditions
- (id)refreshControl {
    UITableViewController *controller = (UITableViewController *)(id)self;
    return [controller isViewLoaded] ? [(id)controller.tableView refreshControl] : nil;
}
- (void)setRefreshControl:(id)control {
    [(id)[(UITableViewController *)(id)self tableView] setRefreshControl:control];
}
@end

static void UICAddRefreshAccessors(Class target, Class template) {
    SEL selectors[] = { @selector(refreshControl), @selector(setRefreshControl:) };
    for (unsigned i = 0; i < 2; i++) {
        Method method = class_getInstanceMethod(template, selectors[i]);
        if (!class_getInstanceMethod(target, selectors[i]))
            class_addMethod(target, selectors[i], method_getImplementation(method), method_getTypeEncoding(method));
    }
}
void UICInstallRefreshControl(void) {
    // Runs from the image constructor: looked up by name, so that UIKit's +initialize does not run this early.
    UICAddRefreshAccessors(objc_getClass("UIScrollView"), [UICRefreshScrollAdditions class]);
    UICAddRefreshAccessors(objc_getClass("UITableViewController"), [UICRefreshTableControllerAdditions class]);
}

UIC_CHECKED_AVAILABILITY_END
