#import <UIKit/UIKit.h>
#include "CassowaryC.h"
#include <stdarg.h>

NSUInteger HostConstraintsAdded, HostConstraintsRemoved;

@implementation CATransformLayer
- (void)setOpaque:(BOOL)opaque {}
@end

@implementation UIDevice
+ (UIDevice *)currentDevice { static UIDevice *device; if (!device) { device = [UIDevice new]; device.systemVersion = @"8.4"; } return device; }
@end
@implementation UIApplication
+ (UIApplication *)sharedApplication { static UIApplication *application; if (!application) application = [UIApplication new]; return application; }
@end

NSDictionary *HostVariableBindings(NSString *names, id first, ...) {
  NSMutableDictionary *result = [NSMutableDictionary dictionary];
  va_list arguments; va_start(arguments, first);
  id value = first;
  for (NSString *name in [names componentsSeparatedByString:@","]) {
    [result setObject:value forKey:[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
    value = va_arg(arguments, id);
  }
  va_end(arguments);
  return result;
}

@implementation NSLayoutConstraint
+ (instancetype)constraintWithItem:(id)first attribute:(NSLayoutAttribute)a relatedBy:(NSLayoutRelation)relation toItem:(id)second
                         attribute:(NSLayoutAttribute)b multiplier:(CGFloat)multiplier constant:(CGFloat)constant {
  if (!first || a == NSLayoutAttributeNotAnAttribute || !isfinite(multiplier) || !isfinite(constant) ||
      (!second && a != NSLayoutAttributeWidth && a != NSLayoutAttributeHeight)) {
    [NSException raise:NSInvalidArgumentException format:@"invalid constraint"];
  }
  NSLayoutConstraint *result = [self new];
  result->_firstItem = first; result->_firstAttribute = a; result->_relation = relation;
  result->_secondItem = second; result->_secondAttribute = second ? b : NSLayoutAttributeNotAnAttribute;
  result->_multiplier = multiplier; result->_constant = constant; result->_priority = 1000;
  return result;
}

// The format subset the earlier OAStackView sources used: [H|V]:|-(c)-[view]-(c)-|, c = [==|>=]number|metric[@priority].
+ (NSArray *)constraintsWithVisualFormat:(NSString *)format options:(NSUInteger)options metrics:(NSDictionary *)metrics
                                   views:(NSDictionary *)views {
  BOOL horizontal = [format hasPrefix:@"H"];
  NSLayoutAttribute start = horizontal ? NSLayoutAttributeLeading : NSLayoutAttributeTop;
  NSLayoutAttribute end = horizontal ? NSLayoutAttributeTrailing : NSLayoutAttributeBottom;
  NSScanner *scanner = [NSScanner scannerWithString:[format substringFromIndex:2]];
  UIView *super_ = [[[views allValues] objectAtIndex:0] superview], *previous = nil;
  BOOL previousIsSuper = NO, haveGap = NO;
  NSLayoutRelation relation = NSLayoutRelationEqual; double gap = 0, priority = 1000;
  NSMutableArray *result = [NSMutableArray array];
  while (![scanner isAtEnd]) {
    UIView *item = nil; BOOL isSuper = NO; NSString *token = nil;
    if ([scanner scanString:@"|" intoString:NULL]) { item = super_; isSuper = YES; }
    else if ([scanner scanString:@"[" intoString:NULL]) {
      [scanner scanUpToString:@"]" intoString:&token]; [scanner scanString:@"]" intoString:NULL];
      item = [views objectForKey:token];
    } else if ([scanner scanString:@"-(" intoString:NULL]) {
      relation = NSLayoutRelationEqual; priority = 1000; haveGap = YES;
      if ([scanner scanString:@">=" intoString:NULL]) relation = NSLayoutRelationGreaterThanOrEqual; else [scanner scanString:@"==" intoString:NULL];
      [scanner scanUpToString:@")-" intoString:&token]; [scanner scanString:@")-" intoString:NULL];
      NSArray *parts = [token componentsSeparatedByString:@"@"];
      NSString *value = [parts objectAtIndex:0];
      gap = [metrics objectForKey:value] ? [[metrics objectForKey:value] doubleValue] : [value doubleValue];
      if (parts.count > 1) priority = [[parts objectAtIndex:1] doubleValue];
      continue;
    } else abort();
    if (previous && haveGap) {
      NSLayoutConstraint *constraint = isSuper
        ? [self constraintWithItem:item attribute:end relatedBy:relation toItem:previous attribute:end multiplier:1 constant:gap]
        : [self constraintWithItem:item attribute:start relatedBy:relation toItem:previous attribute:previousIsSuper ? start : end multiplier:1 constant:gap];
      constraint.priority = priority;
      [result addObject:constraint];
    }
    previous = item; previousIsSuper = isSuper;
  }
  return result;
}
@end

@implementation UIView {
  NSMutableArray *_children, *_installed;
  __unsafe_unretained UIView *_parent;
  float _hugging[2], _compression[2];
}
- (void)hostInit {
  _children = [NSMutableArray array]; _installed = [NSMutableArray array];
  _translatesAutoresizingMaskIntoConstraints = YES; _userInteractionEnabled = YES;
  _hugging[0] = _hugging[1] = 250; _compression[0] = _compression[1] = 750;
  _layoutMargins = UIEdgeInsetsMake(8, 8, 8, 8);
}
- (instancetype)init { return [self initWithFrame:CGRectZero]; }
- (instancetype)initWithFrame:(CGRect)frame { self = [super init]; if (self) { [self hostInit]; _frame = frame; } return self; }
- (instancetype)initWithCoder:(NSCoder *)coder {
  self = [super init];
  if (self) {
    [self hostInit];
    self.hidden = [coder decodeBoolForKey:@"UIHidden"];
    for (UIView *view in [coder decodeObjectForKey:@"UISubviews"]) [self addSubview:view];
  }
  return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
  [coder encodeBool:_hidden forKey:@"UIHidden"];
  [coder encodeObject:self.subviews forKey:@"UISubviews"];
}
- (void)dealloc {
  // UIKit announces the subviews of a view that goes away, which observers of those subviews rely on.
  for (UIView *view in _children) { [self willRemoveSubview:view]; view->_parent = nil; }
}
- (CGRect)bounds { return CGRectMake(0, 0, _frame.size.width, _frame.size.height); }
- (void)setBounds:(CGRect)bounds { _frame.size = bounds.size; }
- (UIView *)superview { return _parent; }
- (NSArray *)subviews { return [_children copy]; }
- (NSArray *)constraints { return [_installed copy]; }
- (void)insertSubview:(UIView *)view atIndex:(NSInteger)index {
  if (!view) return;
  if (view->_parent == self) [_children removeObjectIdenticalTo:view]; else [view removeFromSuperview];
  [_children insertObject:view atIndex:MIN((NSUInteger)index, _children.count)];
  view->_parent = self;
  [self didAddSubview:view];
}
- (void)addSubview:(UIView *)view { [self insertSubview:view atIndex:NSIntegerMax]; }
- (void)bringSubviewToFront:(UIView *)view { UIView *kept = view; [_children removeObjectIdenticalTo:view]; [_children addObject:kept]; }
- (void)removeFromSuperview {
  UIView *kept = self, *parent = _parent;
  if (!parent) return;
  [parent willRemoveSubview:self];
  // UIKit drops the ancestors' constraints that reference a view when it leaves the hierarchy.
  for (UIView *ancestor = parent; ancestor; ancestor = ancestor->_parent)
    for (NSLayoutConstraint *constraint in ancestor.constraints)
      if ([self hostContains:constraint.firstItem] || [self hostContains:constraint.secondItem]) [ancestor->_installed removeObjectIdenticalTo:constraint];
  [parent->_children removeObjectIdenticalTo:self];
  kept->_parent = nil;
}
- (BOOL)hostContains:(UIView *)view { for (; view; view = view->_parent) if (view == self) return YES; return NO; }
- (void)didAddSubview:(UIView *)view {}
- (void)willRemoveSubview:(UIView *)view {}
- (void)addConstraints:(NSArray *)constraints { for (NSLayoutConstraint *constraint in constraints) [self addConstraint:constraint]; }
- (void)removeConstraints:(NSArray *)constraints { for (NSLayoutConstraint *constraint in [constraints copy]) [self removeConstraint:constraint]; }
- (void)addConstraint:(NSLayoutConstraint *)constraint {
  if (![self hostContains:constraint.firstItem] || (constraint.secondItem && ![self hostContains:constraint.secondItem]))
    [NSException raise:NSInvalidArgumentException format:@"The view hierarchy is not prepared for the constraint"];
  [_installed addObject:constraint]; HostConstraintsAdded++;
}
- (void)removeConstraint:(NSLayoutConstraint *)constraint { [_installed removeObjectIdenticalTo:constraint]; HostConstraintsRemoved++; }
- (void)updateConstraints {}
- (CGSize)intrinsicContentSize { return CGSizeMake(-1, -1); }
- (void)invalidateIntrinsicContentSize {}
- (float)contentHuggingPriorityForAxis:(UILayoutConstraintAxis)axis { return _hugging[axis]; }
- (float)contentCompressionResistancePriorityForAxis:(UILayoutConstraintAxis)axis { return _compression[axis]; }
- (void)setContentHuggingPriority:(float)priority forAxis:(UILayoutConstraintAxis)axis { _hugging[axis] = priority; }
- (void)setContentCompressionResistancePriority:(float)priority forAxis:(UILayoutConstraintAxis)axis { _compression[axis] = priority; }
- (CGSize)sizeThatFits:(CGSize)size { return size; }
- (void)setNeedsLayout {}
- (void)layoutIfNeeded {}
- (void)layoutSubviews {}
- (void)setLayoutMargins:(UIEdgeInsets)margins { _layoutMargins = margins; [self layoutMarginsDidChange]; }
- (void)layoutMarginsDidChange {}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {}
@end

#pragma mark - Solving

typedef struct { int vars[4]; double coefs[4]; int count; double constant; } Row;   // coefs * vars + constant
typedef struct { CSolver *solver; NSMutableArray *views; BOOL satisfiable; } Problem;

static double StrengthForPriority(float priority) { return priority >= 1000 ? 1001001000.0 : priority * 1000.0; }   // RRLayoutPriorityMapping

static void AddRow(Problem *problem, Row row, NSLayoutRelation relation, float priority) {
  int error = 0;
  int op = relation == NSLayoutRelationEqual ? CS_OP_EQ : relation == NSLayoutRelationLessThanOrEqual ? CS_OP_LE : CS_OP_GE;
  if (cs_add_constraint(problem->solver, row.vars, row.coefs, row.count, row.constant, op, StrengthForPriority(priority), priority >= 1000, &error) < 0 && error)
    problem->satisfiable = NO;
}

static void AddTerm(Row *row, int variable, double coefficient) {
  for (int i = 0; i < row->count; i++) if (row->vars[i] == variable) { row->coefs[i] += coefficient; return; }
  row->vars[row->count] = variable; row->coefs[row->count++] = coefficient;
}

/// Four variables per view: x, y (both relative to the root), width, height.
static void AddAttribute(Problem *problem, Row *row, UIView *view, NSLayoutAttribute attribute, double scale) {
  int base = 4 * (int)[problem->views indexOfObjectIdenticalTo:view] + 1;
  BOOL rightToLeft = [UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
  double edge = 0;   // how much of the width or height the attribute's position includes
  switch (attribute) {
    case NSLayoutAttributeWidth: AddTerm(row, base + 2, scale); return;
    case NSLayoutAttributeHeight: AddTerm(row, base + 3, scale); return;
    case NSLayoutAttributeLeading: edge = rightToLeft ? 1 : 0; break;
    case NSLayoutAttributeTrailing: edge = rightToLeft ? 0 : 1; break;
    case NSLayoutAttributeRight: case NSLayoutAttributeBottom: case NSLayoutAttributeLastBaseline: edge = 1; break;
    case NSLayoutAttributeCenterX: case NSLayoutAttributeCenterY: edge = 0.5; break;
    default: break;
  }
  BOOL horizontal = attribute == NSLayoutAttributeLeft || attribute == NSLayoutAttributeRight || attribute == NSLayoutAttributeLeading ||
    attribute == NSLayoutAttributeTrailing || attribute == NSLayoutAttributeCenterX;
  AddTerm(row, base + (horizontal ? 0 : 1), scale);
  if (edge) AddTerm(row, base + (horizontal ? 2 : 3), scale * edge);
  if (attribute == NSLayoutAttributeLastBaseline && [view respondsToSelector:@selector(baselineOffsetFromBottom)])
    row->constant -= scale * [[view valueForKey:@"baselineOffsetFromBottom"] doubleValue];
}

static void CollectViews(UIView *view, NSMutableArray *views) {
  [views addObject:view];
  for (UIView *child in view.subviews) CollectViews(child, views);
}

static Problem MakeProblem(UIView *root, BOOL fitting, CGSize target) {
  Problem problem = { cs_create(), [NSMutableArray array], YES };
  CollectViews(root, problem.views);
  CGRect frame = root.frame;
  for (int i = 0; i < 4; i++) {
    CGSize size = fitting ? target : frame.size;
    double value = i == 2 ? size.width : i == 3 ? size.height : 0;
    AddRow(&problem, (Row){ { i + 1 }, { 1 }, 1, -value }, NSLayoutRelationEqual, fitting && i >= 2 ? 50 : 1000);
  }
  BOOL rightToLeft = [UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
  for (NSUInteger index = 0; index < problem.views.count; index++) {
    UIView *view = [problem.views objectAtIndex:index];
    int base = 4 * (int)index + 1;
    CGSize size = view.intrinsicContentSize;
    for (int axis = 0; axis < 2; axis++) {
      double natural = axis ? size.height : size.width;
      AddRow(&problem, (Row){ { base + 2 + axis }, { 1 }, 1, 0 }, NSLayoutRelationGreaterThanOrEqual, 1000);
      if (natural < 0) continue;
      AddRow(&problem, (Row){ { base + 2 + axis }, { 1 }, 1, -natural }, NSLayoutRelationLessThanOrEqual, [view contentHuggingPriorityForAxis:axis]);
      AddRow(&problem, (Row){ { base + 2 + axis }, { 1 }, 1, -natural }, NSLayoutRelationGreaterThanOrEqual, [view contentCompressionResistancePriorityForAxis:axis]);
    }
    for (NSLayoutConstraint *constraint in view.constraints) {
      Row row = { { 0 }, { 0 }, 0, 0 };
      AddAttribute(&problem, &row, constraint.firstItem, constraint.firstAttribute, 1);
      if (constraint.secondItem) AddAttribute(&problem, &row, constraint.secondItem, constraint.secondAttribute, -constraint.multiplier);
      NSLayoutAttribute a = constraint.firstAttribute;
      BOOL mirrored = rightToLeft && (a == NSLayoutAttributeLeading || a == NSLayoutAttributeTrailing);
      row.constant -= mirrored ? -constraint.constant : constraint.constant;
      AddRow(&problem, row, mirrored ? -constraint.relation : constraint.relation, constraint.priority);
    }
  }
  // Like the iOS 5 engine, keep the current geometry where nothing else decides (its weakest strength, 1).
  for (NSUInteger index = 1; index < problem.views.count && !fitting; index++) {
    UIView *view = [problem.views objectAtIndex:index];
    int base = 4 * (int)index + 1, parent = 4 * (int)[problem.views indexOfObjectIdenticalTo:view.superview] + 1;
    CGRect current = view.frame;
    AddRow(&problem, (Row){ { base, parent }, { 1, -1 }, 2, -current.origin.x }, NSLayoutRelationEqual, 0.001);
    AddRow(&problem, (Row){ { base + 1, parent + 1 }, { 1, -1 }, 2, -current.origin.y }, NSLayoutRelationEqual, 0.001);
    AddRow(&problem, (Row){ { base + 2 }, { 1 }, 1, -current.size.width }, NSLayoutRelationEqual, 0.001);
    AddRow(&problem, (Row){ { base + 3 }, { 1 }, 1, -current.size.height }, NSLayoutRelationEqual, 0.001);
  }
  cs_update_variables(problem.solver);
  return problem;
}

static void RunLayoutSubviews(UIView *view) { [view layoutSubviews]; for (UIView *child in view.subviews) RunLayoutSubviews(child); }

BOOL HostLayout(UIView *root) {
  RunLayoutSubviews(root);
  Problem problem = MakeProblem(root, NO, CGSizeZero);
  for (NSUInteger index = 1; index < problem.views.count; index++) {
    UIView *view = [problem.views objectAtIndex:index];
    int base = 4 * (int)index + 1, parent = 4 * (int)[problem.views indexOfObjectIdenticalTo:view.superview] + 1;
    view.frame = CGRectMake(cs_value(problem.solver, base) - cs_value(problem.solver, parent), cs_value(problem.solver, base + 1) - cs_value(problem.solver, parent + 1),
                            cs_value(problem.solver, base + 2), cs_value(problem.solver, base + 3));
  }
  cs_destroy(problem.solver);
  return problem.satisfiable;
}

CGSize HostFittingSize(UIView *root) { return HostFittingSizeForTarget(root, CGSizeZero); }

CGSize HostFittingSizeForTarget(UIView *root, CGSize target) {
  Problem problem = MakeProblem(root, YES, target);
  CGSize size = CGSizeMake(cs_value(problem.solver, 3), cs_value(problem.solver, 4));
  cs_destroy(problem.solver);
  return size;
}
