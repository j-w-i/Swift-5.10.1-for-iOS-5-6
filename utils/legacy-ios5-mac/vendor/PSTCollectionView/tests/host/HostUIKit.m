// See include/UIKit/UIKit.h: a state-only UIKit stand-in for host tests.
#import <UIKit/UIKit.h>

const CGPoint CGPointZero = {0, 0};
const CGSize CGSizeZero = {0, 0};
const CGRect CGRectZero = {{0, 0}, {0, 0}};
const CGRect CGRectNull = {{INFINITY, INFINITY}, {0, 0}};
const UIEdgeInsets UIEdgeInsetsZero = {0, 0, 0, 0};
const CGAffineTransform CGAffineTransformIdentity = {1, 0, 0, 1, 0, 0};
const CATransform3D CATransform3DIdentity = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
NSString *const kCAMediaTimingFunctionEaseInEaseOut = @"easeInEaseOut", *const kCATransitionFade = @"fade";
NSString *const UINibExternalObjects = @"UINibExternalObjects";
NSString *const UIMenuControllerDidHideMenuNotification = @"UIMenuControllerDidHideMenuNotification";

BOOL CATransform3DEqualToTransform(CATransform3D a, CATransform3D b) { return memcmp(&a, &b, sizeof a) == 0; }
BOOL CATransform3DIsIdentity(CATransform3D t) { return CATransform3DEqualToTransform(t, CATransform3DIdentity); }
BOOL CATransform3DIsAffine(CATransform3D t) {
    return CATransform3DEqualToTransform(t, CATransform3DMakeAffineTransform(CATransform3DGetAffineTransform(t)));
}
CGAffineTransform CATransform3DGetAffineTransform(CATransform3D t) { return (CGAffineTransform){t.m11, t.m12, t.m21, t.m22, t.m41, t.m42}; }
CATransform3D CATransform3DMakeAffineTransform(CGAffineTransform t) {
    CATransform3D r = CATransform3DIdentity;
    r.m11 = t.a; r.m12 = t.b; r.m21 = t.c; r.m22 = t.d; r.m41 = t.tx; r.m42 = t.ty;
    return r;
}
CGRect CGRectApplyAffineTransform(CGRect r, CGAffineTransform t) {
    CGFloat minX = INFINITY, minY = INFINITY, maxX = -INFINITY, maxY = -INFINITY;
    for (int i = 0; i < 4; i++) {
        CGFloat x = (i & 1) ? CGRectGetMaxX(r) : r.origin.x, y = (i & 2) ? CGRectGetMaxY(r) : r.origin.y;
        CGFloat tx = t.a * x + t.c * y + t.tx, ty = t.b * x + t.d * y + t.ty;
        minX = fmin(minX, tx); maxX = fmax(maxX, tx); minY = fmin(minY, ty); maxY = fmax(maxY, ty);
    }
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}
NSString *NSStringFromCGRect(CGRect r) {
    return [NSString stringWithFormat:@"{{%g, %g}, {%g, %g}}", r.origin.x, r.origin.y, r.size.width, r.size.height];
}
NSString *NSStringFromCGSize(CGSize s) { return [NSString stringWithFormat:@"{%g, %g}", s.width, s.height]; }
NSString *NSStringFromUIEdgeInsets(UIEdgeInsets i) { return [NSString stringWithFormat:@"{%g, %g, %g, %g}", i.top, i.left, i.bottom, i.right]; }

@implementation NSValue (HostGeometry)
+ (NSValue *)valueWithCGRect:(CGRect)r { return [NSValue valueWithBytes:&r objCType:@encode(CGRect)]; }
+ (NSValue *)valueWithCGSize:(CGSize)s { return [NSValue valueWithBytes:&s objCType:@encode(CGSize)]; }
- (CGRect)CGRectValue { CGRect r; [self getValue:&r]; return r; }
- (CGSize)CGSizeValue { CGSize s; [self getValue:&s]; return s; }
@end
@implementation NSIndexPath (HostUIKit)
+ (NSIndexPath *)indexPathForRow:(NSInteger)row inSection:(NSInteger)section {
    NSUInteger indexes[2] = {(NSUInteger)section, (NSUInteger)row};
    return [self indexPathWithIndexes:indexes length:2];
}
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inSection:(NSInteger)section { return [self indexPathForRow:item inSection:section]; }
- (NSInteger)section { return (NSInteger)[self indexAtPosition:0]; }
- (NSInteger)row { return (NSInteger)[self indexAtPosition:1]; }
- (NSInteger)item { return self.row; }
@end
@implementation NSCoder (HostUIKit)
- (CGSize)decodeCGSizeForKey:(NSString *)key { return [[self decodeObjectForKey:key] CGSizeValue]; }
- (void)encodeCGSize:(CGSize)size forKey:(NSString *)key { [self encodeObject:[NSValue valueWithCGSize:size] forKey:key]; }
- (UIEdgeInsets)decodeUIEdgeInsetsForKey:(NSString *)key {
    UIEdgeInsets insets = UIEdgeInsetsZero; [[self decodeObjectForKey:key] getValue:&insets]; return insets;
}
- (void)encodeUIEdgeInsets:(UIEdgeInsets)insets forKey:(NSString *)key {
    [self encodeObject:[NSValue valueWithBytes:&insets objCType:@encode(UIEdgeInsets)] forKey:key];
}
@end
@implementation NSObject (HostUIKit)
- (void)awakeFromNib {}
@end
@implementation CAMediaTimingFunction + (instancetype)functionWithName:(NSString *)name { return [self new]; } @end
@implementation CATransition + (instancetype)animation { return [self new]; } @end
@implementation CATransaction + (void)begin {} + (void)commit {} + (void)setDisableActions:(BOOL)flag {} @end
@implementation CALayer
- (id)init { if ((self = [super init])) { _transform = CATransform3DIdentity; _opacity = 1; } return self; }
- (void)addAnimation:(id)animation forKey:(NSString *)key {}
@end
@implementation UIResponder
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {}
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {}
- (BOOL)canBecomeFirstResponder { return NO; }
- (BOOL)becomeFirstResponder { return [self canBecomeFirstResponder]; }
- (BOOL)resignFirstResponder { return YES; }
- (BOOL)canPerformAction:(SEL)action withSender:(id)sender { return [self respondsToSelector:action]; }
@end

static BOOL animationsEnabled = YES;
static NSMutableArray *pendingCompletions;
void HostRunAnimationCompletions(void) {
    while (pendingCompletions.count) {
        void (^completion)(BOOL) = [pendingCompletions objectAtIndex:0];
        [pendingCompletions removeObjectAtIndex:0];
        completion(YES);
    }
}
@implementation UIView { NSMutableArray *_children; BOOL _needsLayout; }
- (id)initWithFrame:(CGRect)frame {
    if ((self = [super init])) {
        _layer = [CALayer new]; _children = [NSMutableArray array];
        _autoresizesSubviews = _userInteractionEnabled = _needsLayout = YES;
        _layer.bounds = (CGRect){CGPointZero, frame.size};
        _center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    }
    return self;
}
- (id)init { return [self initWithFrame:CGRectZero]; }
- (void)dealloc { for (UIView *child in _children) child->_superview = nil; }
- (id)initWithCoder:(NSCoder *)coder { return [self initWithFrame:CGRectZero]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (CGRect)bounds { return _layer.bounds; }
- (void)setBounds:(CGRect)bounds {
    CGSize old = _layer.bounds.size;
    if (!CGRectEqualToRect(bounds, _layer.bounds)) [self setNeedsLayout];
    _layer.bounds = bounds;
    if (!_autoresizesSubviews || CGSizeEqualToSize(old, bounds.size)) return;
    for (UIView *child in _children) { // flexible width/height is all the sources under test use
        CGRect f = child.frame;
        if (child.autoresizingMask & UIViewAutoresizingFlexibleWidth) f.size.width += bounds.size.width - old.width;
        if (child.autoresizingMask & UIViewAutoresizingFlexibleHeight) f.size.height += bounds.size.height - old.height;
        child.frame = f;
    }
}
- (CGRect)frame { CGSize s = _layer.bounds.size; return CGRectMake(_center.x - s.width / 2, _center.y - s.height / 2, s.width, s.height); }
- (void)setFrame:(CGRect)frame {
    _center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    self.bounds = (CGRect){_layer.bounds.origin, frame.size};
}
- (BOOL)isHidden { return _layer.hidden; }
- (void)setHidden:(BOOL)hidden { _layer.hidden = hidden; }
- (CGFloat)alpha { return _layer.opacity; }
- (void)setAlpha:(CGFloat)alpha { _layer.opacity = alpha; }
- (NSArray *)subviews { return [_children copy]; }
- (void)insertSubview:(UIView *)view atIndex:(NSInteger)index {
    if (!view) return;
    [view removeFromSuperview];
    view->_superview = self;
    [_children insertObject:view atIndex:MIN((NSUInteger)index, _children.count)];
    [self setNeedsLayout];
}
- (void)addSubview:(UIView *)view { [self insertSubview:view atIndex:(NSInteger)_children.count]; }
- (void)insertSubview:(UIView *)view aboveSubview:(UIView *)sibling { [self insertSubview:view atIndex:(NSInteger)[_children indexOfObjectIdenticalTo:sibling] + 1]; }
- (void)removeFromSuperview { UIView *parent = _superview; _superview = nil; if (parent) [parent->_children removeObjectIdenticalTo:self]; }
- (void)bringSubviewToFront:(UIView *)view { if ([_children containsObject:view]) { [_children removeObjectIdenticalTo:view]; [_children addObject:view]; } }
- (void)sendSubviewToBack:(UIView *)view { if ([_children containsObject:view]) { [_children removeObjectIdenticalTo:view]; [_children insertObject:view atIndex:0]; } }
- (void)setNeedsLayout { _needsLayout = YES; }
- (void)setNeedsDisplay {}
- (void)addGestureRecognizer:(UIGestureRecognizer *)recognizer { recognizer.view = self; self.gestureRecognizers = [_gestureRecognizers ?: @[] arrayByAddingObject:recognizer]; }
- (void)layoutSublayersOfLayer:(CALayer *)layer { [self layoutSubviews]; }
- (void)layoutSubviews {}
- (void)layoutIfNeeded {
    for (int pass = 0; _needsLayout && pass < 50; pass++) { _needsLayout = NO; [self layoutSublayersOfLayer:_layer]; }
    for (UIView *child in self.subviews) [child layoutIfNeeded];
}
+ (BOOL)areAnimationsEnabled { return animationsEnabled; }
+ (void)setAnimationsEnabled:(BOOL)enabled { animationsEnabled = enabled; }
+ (void)performWithoutAnimation:(void (^)(void))actions { BOOL enabled = animationsEnabled; animationsEnabled = NO; actions(); animationsEnabled = enabled; }
+ (void)animateWithDuration:(NSTimeInterval)duration animations:(void (^)(void))animations completion:(void (^)(BOOL))completion {
    if (animations) animations();
    if (!completion) return;
    if (!pendingCompletions) pendingCompletions = [NSMutableArray array];
    [pendingCompletions addObject:[completion copy]];
}
+ (void)animateWithDuration:(NSTimeInterval)duration delay:(NSTimeInterval)delay options:(UIViewAnimationOptions)options animations:(void (^)(void))animations completion:(void (^)(BOOL))completion {
    [self animateWithDuration:duration animations:animations completion:completion];
}
@end
@implementation UIControl @end
@implementation UITouch - (CGPoint)locationInView:(UIView *)view { return _location; } @end
@implementation UIEvent @end
@implementation UIGestureRecognizer { __unsafe_unretained id _target; SEL _action; }
- (id)initWithTarget:(id)target action:(SEL)action { if ((self = [super init])) { _target = target; _action = action; _enabled = YES; } return self; }
- (CGPoint)locationInView:(UIView *)view { return _location; }
- (BOOL)fire {
    if ([_delegate respondsToSelector:@selector(gestureRecognizerShouldBegin:)] && ![_delegate gestureRecognizerShouldBegin:self]) return NO;
    ((void (*)(id, SEL, id))[_target methodForSelector:_action])(_target, _action, self);
    return YES;
}
@end
@implementation UIMenuController
+ (UIMenuController *)sharedMenuController { static UIMenuController *menu; if (!menu) menu = [self new]; return menu; }
- (void)setMenuVisible:(BOOL)visible animated:(BOOL)animated {
    _menuVisible = visible;
    if (!visible) [[NSNotificationCenter defaultCenter] postNotificationName:UIMenuControllerDidHideMenuNotification object:self];
}
- (void)setTargetRect:(CGRect)rect inView:(UIView *)view {}
@end
@implementation UILongPressGestureRecognizer @end

@implementation UIScrollView
- (CGPoint)contentOffset { return self.bounds.origin; }
- (void)setContentOffset:(CGPoint)offset {
    if (CGPointEqualToPoint(offset, self.contentOffset)) return;
    self.bounds = (CGRect){offset, self.bounds.size};
    if ([_delegate respondsToSelector:@selector(scrollViewDidScroll:)]) [_delegate scrollViewDidScroll:self];
}
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated { self.contentOffset = offset; }
- (void)scrollRectToVisible:(CGRect)rect animated:(BOOL)animated {
    CGRect b = self.bounds; CGPoint o = b.origin;
    if (CGRectGetMaxY(rect) > CGRectGetMaxY(b)) o.y = CGRectGetMaxY(rect) - b.size.height;
    if (rect.origin.y < o.y) o.y = rect.origin.y;
    if (CGRectGetMaxX(rect) > CGRectGetMaxX(b)) o.x = CGRectGetMaxX(rect) - b.size.width;
    if (rect.origin.x < o.x) o.x = rect.origin.x;
    self.contentOffset = o;
}
@end
@implementation UIApplication
+ (UIApplication *)sharedApplication { static UIApplication *application; if (!application) application = [self new]; return application; }
@end
@implementation UIScreen
+ (UIScreen *)mainScreen { static UIScreen *screen; if (!screen) screen = [self new]; return screen; }
- (CGRect)bounds { return CGRectMake(0, 0, 320, 480); }
- (CGFloat)scale { return 1; }
@end
@implementation UINib - (NSArray *)instantiateWithOwner:(id)owner options:(NSDictionary *)options { return nil; } @end
@implementation UIViewController
- (id)initWithNibName:(NSString *)name bundle:(NSBundle *)bundle { return [super init]; }
- (id)init { return [self initWithNibName:nil bundle:nil]; }
- (id)initWithCoder:(NSCoder *)coder { return [self init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (BOOL)isViewLoaded { return _view != nil; }
- (UIView *)view { if (!_view) { [self loadView]; [self viewDidLoad]; } return _view; }
- (void)loadView { _view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)]; }
- (void)viewDidLoad {}
- (void)viewWillAppear:(BOOL)animated {}
@end
