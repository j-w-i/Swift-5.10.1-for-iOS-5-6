// Host test of OAStackView's constraint implementation and arranged-subview bookkeeping (run-stack-constraints-tests.sh).
// The expected values follow UIStackView's header comments and class documentation; the native comparison is
// direct_stack_test.m, which needs a simulator.
#import <UIKit/UIKit.h>
#import "OAStackView.h"
#include <sys/wait.h>
#include <unistd.h>

@interface OAStackView (TestPrivate)
@property(nonatomic, getter=isBaselineRelativeArrangement) BOOL baselineRelativeArrangement;
- (BOOL)uic_directLayoutEligible;
- (BOOL)uic_hasExternalArrangedConstraints;
@end
// Stand-ins for the engine's bridge that the direct layout measures with.
@interface UIView (TestFitting) @end
@implementation UIView (TestFitting)
- (CGSize)uic_legacyStackFittingSize:(CGSize)proposal { return HostFittingSize(self); }
@end

@interface Box : UIView
@property(nonatomic) CGSize natural;
@property(nonatomic) CGFloat baselineOffsetFromBottom;
@end
@implementation Box
- (CGSize)intrinsicContentSize { return self.natural; }
@end
static Box *box(CGFloat width, CGFloat height) {
  Box *view = [[Box alloc] initWithFrame:CGRectZero];
  view.natural = CGSizeMake(width, height);
  return view;
}

static int failures;
static const char *currentTest;
static void check(BOOL condition, NSString *message) {
  if (condition) return;
  failures++;
  printf("FAIL %s: %s\n", currentTest, message.UTF8String);
}
static void near(CGFloat actual, CGFloat expected, NSString *what) {
  check(fabs(actual - expected) < 0.01, [NSString stringWithFormat:@"%@ is %g, expected %g", what, actual, expected]);
}
static void frame(UIView *view, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
  CGRect f = view.frame;
  check(fabs(f.origin.x - x) < 0.01 && fabs(f.origin.y - y) < 0.01 && fabs(f.size.width - width) < 0.01 && fabs(f.size.height - height) < 0.01,
        [NSString stringWithFormat:@"frame is {%g, %g, %g, %g}, expected {%g, %g, %g, %g}", f.origin.x, f.origin.y, f.size.width, f.size.height, x, y, width, height]);
}
static OAStackView *stackOf(NSArray *views, CGFloat width, CGFloat height) {
  OAStackView *stack = [[OAStackView alloc] initWithArrangedSubviews:views];
  stack.frame = CGRectMake(0, 0, width, height);
  return stack;
}
static void layout(OAStackView *stack) { check(HostLayout(stack), @"required constraints contradict each other"); }

static void testDefaults(void) {
  OAStackView *stack = [[OAStackView alloc] initWithFrame:CGRectMake(0, 0, 100, 50)];
  check(stack.axis == UILayoutConstraintAxisHorizontal && stack.distribution == OAStackViewDistributionFill &&
        stack.alignment == OAStackViewAlignmentFill && stack.spacing == 0 && !stack.layoutMarginsRelativeArrangement, @"defaults");
  check(CGRectEqualToRect(stack.frame, CGRectMake(0, 0, 100, 50)), @"initWithFrame: keeps the frame");
  check(CGSizeEqualToSize(stack.intrinsicContentSize, CGSizeZero), @"an empty stack has no size");
}

static void testAlignments(void) {
  for (NSInteger vertical = 0; vertical < 2; vertical++) {
    // Along the axis the stack fits its 40 + 10 + 60; across it has 100 points for views of 20 and 50.
    Box *a = vertical ? box(20, 40) : box(40, 20), *b = vertical ? box(50, 60) : box(60, 50);
    OAStackView *stack = vertical ? stackOf(@[a, b], 100, 110) : stackOf(@[a, b], 110, 100);
    stack.axis = vertical; stack.spacing = 10;
    struct { OAStackViewAlignment alignment; CGFloat position[2], size[2]; } cases[] = {
      { OAStackViewAlignmentFill, { 0, 0 }, { 100, 100 } }, { OAStackViewAlignmentLeading, { 0, 0 }, { 20, 50 } },
      { OAStackViewAlignmentCenter, { 40, 25 }, { 20, 50 } }, { OAStackViewAlignmentTrailing, { 80, 50 }, { 20, 50 } } };
    for (int i = 0; i < 4; i++) {
      stack.alignment = cases[i].alignment;
      layout(stack);
      CGFloat *p = cases[i].position, *s = cases[i].size;
      if (vertical) { frame(a, p[0], 0, s[0], 40); frame(b, p[1], 50, s[1], 60); }
      else { frame(a, 0, p[0], 40, s[0]); frame(b, 50, p[1], 60, s[1]); }
    }
  }
}

static void testBaselines(void) {
  Box *a = box(40, 20), *b = box(60, 50); a.baselineOffsetFromBottom = 4; b.baselineOffsetFromBottom = 10;
  OAStackView *stack = stackOf(@[a, b], 100, 50);
  stack.alignment = OAStackViewAlignmentLastBaseline;
  layout(stack);
  frame(b, 40, 0, 60, 50); frame(a, 0, 24, 40, 20);
  [UIDevice currentDevice].systemVersion = @"7.1";
  stack.alignment = OAStackViewAlignmentFirstBaseline;
  for (NSLayoutConstraint *constraint in stack.constraints)
    check(constraint.firstAttribute != NSLayoutAttributeFirstBaseline, @"iOS 7 has no first baseline attribute");
  layout(stack);
  frame(a, 0, 24, 40, 20);
  [UIDevice currentDevice].systemVersion = @"8.4";
  stack.axis = UILayoutConstraintAxisVertical; stack.frame = CGRectMake(0, 0, 100, 70);
  layout(stack);   // only valid for horizontal stacks: must at least not contradict the vertical arrangement
  near(b.frame.origin.y, 20, @"baseline alignment in a column");
}

static void testBaselineView(void) {
  Box *a = box(10, 20), *b = box(10, 50), *c = box(10, 30);
  OAStackView *row = [[OAStackView alloc] initWithArrangedSubviews:@[a, b, c]];
  if (![row respondsToSelector:@selector(viewForBaselineLayout)]) { check(NO, @"no baseline view"); return; }
  check([row valueForKey:@"viewForBaselineLayout"] == b, @"a row offers its tallest view");
  Box *top = box(10, 10);
  OAStackView *column = [[OAStackView alloc] initWithArrangedSubviews:@[top, row]];
  column.axis = UILayoutConstraintAxisVertical;
  check([column valueForKey:@"viewForFirstBaselineLayout"] == top, @"a column offers its first view");
  check([column valueForKey:@"viewForLastBaselineLayout"] == b, @"and the baseline view of a stack that comes last");
}

static void testFillDistributions(void) {
  Box *a = box(20, 10), *b = box(40, 10), *c = box(60, 10);
  [b setContentHuggingPriority:100 forAxis:UILayoutConstraintAxisHorizontal];
  OAStackView *stack = stackOf(@[a, b, c], 220, 10); stack.spacing = 5;
  layout(stack);
  frame(a, 0, 0, 20, 10); frame(b, 25, 0, 130, 10); frame(c, 160, 0, 60, 10);
  stack.distribution = OAStackViewDistributionFillEqually;
  layout(stack);
  frame(a, 0, 0, 70, 10); frame(b, 75, 0, 70, 10); frame(c, 150, 0, 70, 10);
  near(HostFittingSize(stack).width, 190, @"fill equally takes the largest view's size");
  stack.distribution = OAStackViewDistributionFillProportionally;
  layout(stack);
  frame(a, 0, 0, 35, 10); frame(b, 40, 0, 70, 10); frame(c, 115, 0, 105, 10);
}

static void testProportionsFollowContent(void) {
  Box *a = box(20, 10), *b = box(20, 10);
  OAStackView *stack = stackOf(@[a, b], 120, 10); stack.distribution = OAStackViewDistributionFillProportionally;
  layout(stack);
  frame(a, 0, 0, 60, 10);
  b.natural = CGSizeMake(40, 10);
  layout(stack);
  frame(a, 0, 0, 40, 10); frame(b, 40, 0, 80, 10);
  NSUInteger added = HostConstraintsAdded;
  layout(stack);
  check(HostConstraintsAdded == added, @"an unchanged proportion changes no constraint");
}

static void testProportionsWithoutSizes(void) {
  Box *zero = box(0, 0), *sized = box(30, 10); UIView *plain = [UIView new], *other = [UIView new];
  OAStackView *stack = stackOf(@[zero, sized, plain, other], 120, 10);
  stack.distribution = OAStackViewDistributionFillProportionally;
  layout(stack);
  for (NSLayoutConstraint *constraint in stack.constraints)
    check(isfinite(constraint.multiplier) && constraint.multiplier > 0, @"unusable multiplier");
  near(plain.frame.size.width, other.frame.size.width, @"views without a size match each other");
}

/// Like a wrapping label on iOS 8: its natural width depends on the width it was last given, and never settles.
@interface RestlessBox : Box
@property(nonatomic) int queries;
@end
@implementation RestlessBox
- (CGSize)intrinsicContentSize { return CGSizeMake(20 + 10 * (++self.queries % 5), 10); }
@end

static void testProportionsSettle(void) {
  RestlessBox *restless = [[RestlessBox alloc] initWithFrame:CGRectZero];
  OAStackView *stack = stackOf(@[box(20, 10), restless], 120, 10); stack.distribution = OAStackViewDistributionFillProportionally;
  for (int i = 0; i < 10; i++) [stack layoutSubviews];
  NSUInteger added = HostConstraintsAdded;
  for (int i = 0; i < 10; i++) [stack layoutSubviews];
  check(HostConstraintsAdded == added, @"a size that keeps changing must not keep the layout busy");
  stack.frame = CGRectMake(0, 0, 200, 10);
  for (int i = 0; i < 5; i++) [stack layoutSubviews];
  check(HostConstraintsAdded > added, @"a new size measures again");

  Box *a = box(20, 10), *b = box(30, 10);
  stack = stackOf(@[a, b], 120, 10); stack.distribution = OAStackViewDistributionFillProportionally;
  layout(stack);
  added = HostConstraintsAdded;
  b.natural = CGSizeMake(30.0001, 10);
  layout(stack);
  check(HostConstraintsAdded == added, @"a rounding difference replaces no constraint");
}

static void testEqualSpacing(void) {
  Box *a = box(20, 10), *b = box(40, 10), *c = box(60, 10);
  OAStackView *stack = stackOf(@[a, b, c], 200, 10);
  stack.spacing = 10; stack.distribution = OAStackViewDistributionEqualSpacing;
  layout(stack);
  frame(a, 0, 0, 20, 10); frame(b, 60, 0, 40, 10); frame(c, 140, 0, 60, 10);
  near(HostFittingSize(stack).width, 140, @"fitting width is the views plus the spacing");
  b.hidden = YES;
  layout(stack);
  frame(a, 0, 0, 20, 10); frame(c, 140, 0, 60, 10);
  check(stack.subviews.count == 4, @"one gap view for two visible views");
}

static void testEqualCentering(void) {
  Box *a = box(20, 10), *b = box(80, 10), *c = box(40, 10);
  OAStackView *stack = stackOf(@[a, b, c], 230, 10);
  stack.spacing = 5; stack.distribution = OAStackViewDistributionEqualCentering;
  layout(stack);
  // Centres at 10, 110 and 210; every view keeps its natural width.
  frame(a, 0, 0, 20, 10); frame(b, 70, 0, 80, 10); frame(c, 190, 0, 40, 10);
  stack.frame = CGRectMake(0, 0, 160, 10);
  layout(stack);
  // Centres at 10, 75 and 140 leave gaps of 15 and 5, which the spacing of 5 just allows.
  frame(b, 35, 0, 80, 10);
  stack.spacing = 10;
  layout(stack);
  frame(b, 30, 0, 80, 10); frame(c, 120, 0, 40, 10);   // a larger minimum wins over equal centres
}

static void testEqualCenteringKeepsSizes(void) {
  NSMutableArray *views = [NSMutableArray array];
  CGFloat widths[] = { 10, 70, 15, 60, 20, 50, 25, 40 };
  for (int i = 0; i < 8; i++) [views addObject:box(widths[i], 10)];
  OAStackView *stack = stackOf(views, 420, 10);
  stack.spacing = 4; stack.distribution = OAStackViewDistributionEqualCentering;
  layout(stack);
  for (int i = 0; i < 8; i++) near([[views objectAtIndex:i] frame].size.width, widths[i], @"natural width");
}

static void testFittingAcross(void) {
  OAStackView *stack = stackOf(@[box(40, 20), box(60, 50)], 0, 0);
  stack.alignment = OAStackViewAlignmentCenter;
  CGSize size = HostFittingSize(stack);
  near(size.width, 100, @"fitting width"); near(size.height, 50, @"fitting height is the tallest view's");
}

static void pin(UIView *container, UIView *first, NSLayoutAttribute a, UIView *second, NSLayoutAttribute b) {
  [container addConstraint:[NSLayoutConstraint constraintWithItem:first attribute:a relatedBy:NSLayoutRelationEqual toItem:second attribute:b multiplier:1 constant:0]];
}

static void testRowAboveFlexibleView(void) {
  // A toolbar row over a scroll view: only the row's own size rule decides where one ends and the other begins.
  for (NSNumber *alignment in @[@(OAStackViewAlignmentTop), @(OAStackViewAlignmentCenter), @(OAStackViewAlignmentBottom)]) {
    for (int rowFirst = 0; rowFirst < 2; rowFirst++) {
      Box *tall = box(60, 50);
      OAStackView *row = [[OAStackView alloc] initWithArrangedSubviews:@[box(40, 20), tall]];
      row.alignment = alignment.integerValue;
      UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 300)], *content = [UIView new];
      [container addSubview:rowFirst ? row : content]; [container addSubview:rowFirst ? content : row];
      for (UIView *view in @[row, content]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        pin(container, view, NSLayoutAttributeLeading, container, NSLayoutAttributeLeading);
        pin(container, view, NSLayoutAttributeTrailing, container, NSLayoutAttributeTrailing);
      }
      pin(container, row, NSLayoutAttributeTop, container, NSLayoutAttributeTop);
      pin(container, content, NSLayoutAttributeTop, row, NSLayoutAttributeBottom);
      pin(container, content, NSLayoutAttributeBottom, container, NSLayoutAttributeBottom);
      check(HostLayout(container), @"container");
      near(row.frame.size.height, 50, [NSString stringWithFormat:@"row height (alignment %@, row %@)", alignment, rowFirst ? @"first" : @"second"]);
      tall.hidden = YES;
      check(HostLayout(container), @"container");
      near(row.frame.size.height, 20, @"the row shrinks when its tallest view is hidden");
    }
  }
}

static void testStacksYieldToFittingTarget(void) {
  // A cell with several leading-aligned columns, measured at the fitting level: optional weights add up on iOS 5.
  UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 10)], *previous = nil;
  for (int i = 0; i < 3; i++) {
    OAStackView *column = [[OAStackView alloc] initWithArrangedSubviews:@[box(80, 20)]];
    column.axis = UILayoutConstraintAxisVertical; column.alignment = OAStackViewAlignmentLeading;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [cell addSubview:column];
    pin(cell, column, NSLayoutAttributeLeading, cell, NSLayoutAttributeLeading);
    pin(cell, column, NSLayoutAttributeTrailing, cell, NSLayoutAttributeTrailing);
    pin(cell, column, NSLayoutAttributeTop, previous ?: cell, previous ? NSLayoutAttributeBottom : NSLayoutAttributeTop);
    previous = column;
  }
  pin(cell, cell, NSLayoutAttributeBottom, previous, NSLayoutAttributeBottom);
  CGSize size = HostFittingSizeForTarget(cell, CGSizeMake(320, 0));
  near(size.width, 320, @"fitting width"); near(size.height, 60, @"fitting height");
}

static NSArray *describe(OAStackView *stack) {
  NSMutableArray *names = [NSMutableArray array];
  NSArray *arranged = stack.arrangedSubviews;
  NSString *(^name)(id) = ^(id item) {
    if (!item || item == stack) return item ? @"stack" : @"-";
    NSUInteger index = [arranged indexOfObjectIdenticalTo:item];
    return index == NSNotFound ? @"gap" : [NSString stringWithFormat:@"%lu", (unsigned long)index];
  };
  for (NSLayoutConstraint *c in stack.constraints)
    [names addObject:[NSString stringWithFormat:@"%@.%d %d %@.%d *%g +%g @%g", name(c.firstItem), (int)c.firstAttribute, (int)c.relation,
                      name(c.secondItem), (int)c.secondAttribute, c.multiplier, c.constant, c.priority]];
  return [names sortedArrayUsingSelector:@selector(compare:)];
}

static void testEditsMatchFreshStack(void) {
  srand(1);
  OAStackView *stack = [[OAStackView alloc] initWithFrame:CGRectZero];
  for (int step = 0; step < 1500; step++) {
    NSUInteger count = stack.arrangedSubviews.count;
    Box *some = count ? [stack.arrangedSubviews objectAtIndex:rand() % count] : nil;
    switch (rand() % 10) {
      case 0: case 1: if (count < 12) [stack insertArrangedSubview:box(1 + rand() % 50, 1 + rand() % 50) atIndex:rand() % (count + 1)]; break;
      case 2: if (some) [stack insertArrangedSubview:some atIndex:rand() % (count + 1)]; break;
      case 3: if (some) [stack removeArrangedSubview:some]; break;
      case 4: [some removeFromSuperview]; break;
      case 5: some.hidden = !some.hidden; break;
      case 6: stack.spacing = rand() % 20; break;
      case 7: stack.distribution = rand() % 5; break;
      case 8: stack.alignment = rand() % 6; break;
      case 9: stack.axis = rand() % 2; stack.layoutMarginsRelativeArrangement = rand() % 2; break;
    }
    [stack layoutSubviews];
    NSMutableArray *twins = [NSMutableArray array];
    for (Box *view in stack.arrangedSubviews) {
      Box *twin = box(view.natural.width, view.natural.height); twin.hidden = view.hidden;
      [twins addObject:twin];
    }
    OAStackView *fresh = [[OAStackView alloc] initWithArrangedSubviews:twins];
    fresh.spacing = stack.spacing; fresh.distribution = stack.distribution; fresh.alignment = stack.alignment;
    fresh.axis = stack.axis; fresh.layoutMarginsRelativeArrangement = stack.layoutMarginsRelativeArrangement;
    if (![describe(stack) isEqual:describe(fresh)]) { check(NO, [NSString stringWithFormat:@"differs after step %d", step]); return; }
  }
}

static void testMargins(void) {
  Box *a = box(40, 20), *b = box(60, 30);
  OAStackView *stack = stackOf(@[a, b], 200, 100);
  stack.layoutMargins = UIEdgeInsetsMake(1, 2, 3, 4);
  layout(stack);
  near(a.frame.origin.x, 0, @"margins are ignored by default");
  stack.layoutMarginsRelativeArrangement = YES;
  [b setContentHuggingPriority:100 forAxis:UILayoutConstraintAxisHorizontal];
  layout(stack);
  frame(a, 2, 1, 40, 96); frame(b, 42, 1, 154, 96);
  stack.layoutMargins = UIEdgeInsetsMake(10, 20, 30, 40);
  layout(stack);
  frame(a, 20, 10, 40, 60);
  stack.alignment = OAStackViewAlignmentLastBaseline;
  CGSize size = HostFittingSize(stack);
  near(size.width, 160, @"fitting width with margins"); near(size.height, 70, @"baseline-aligned height with margins");
  [UIApplication sharedApplication].userInterfaceLayoutDirection = UIUserInterfaceLayoutDirectionRightToLeft;
  stack.alignment = OAStackViewAlignmentFill;
  layout(stack);
  frame(a, 120, 10, 40, 60); frame(b, 20, 10, 100, 60);   // left and right margins stay left and right
  [UIApplication sharedApplication].userInterfaceLayoutDirection = UIUserInterfaceLayoutDirectionLeftToRight;
}

static void testRemoveKeepsSubview(void) {
  Box *a = box(10, 10), *b = box(20, 10), *c = box(30, 10);
  OAStackView *stack = stackOf(@[a, b, c], 40, 10);
  [stack removeArrangedSubview:b];
  check(b.superview == stack, @"removeArrangedSubview: keeps the subview");
  check([stack.arrangedSubviews isEqual:(@[a, c])], @"arrangedSubviews");
  layout(stack);
  frame(c, 10, 0, 30, 10);
  [stack removeArrangedSubview:[UIView new]];
  check(stack.arrangedSubviews.count == 2, @"removing a view that is not arranged does nothing");
  [stack removeArrangedSubview:a]; [stack removeArrangedSubview:c];
  check(a.superview == stack && c.superview == stack, @"also for the last views");
  check(stack.constraints.count == 0, @"an empty stack has no constraints");
}

static void testRemoveFromSuperview(void) {
  Box *a = box(10, 10), *b = box(20, 10), *c = box(30, 10);
  OAStackView *stack = stackOf(@[a, b, c], 40, 10);
  [b removeFromSuperview];
  check([stack.arrangedSubviews isEqual:(@[a, c])], @"removeFromSuperview also removes the arranged subview");
  layout(stack);
  frame(c, 10, 0, 30, 10);
  OAStackView *other = [[OAStackView alloc] initWithArrangedSubviews:@[a]];
  check([stack.arrangedSubviews isEqual:@[c]] && [other.arrangedSubviews isEqual:@[a]], @"moving to another stack");
}

static void testClearSubviews(void) {
  for (NSNumber *distribution in @[@0, @3, @4]) {
    OAStackView *stack = stackOf(@[box(10, 10), box(20, 10)], 100, 10);
    stack.distribution = distribution.integerValue;
    [stack addArrangedSubview:box(5, 5)]; [stack addArrangedSubview:box(5, 5)];
    for (UIView *view in stack.subviews) [view removeFromSuperview];
    check(stack.arrangedSubviews.count == 0 && stack.subviews.count == 0 && stack.constraints.count == 0, @"cleared");
    Box *a = box(10, 10), *b = box(20, 10);
    [stack addArrangedSubview:a]; [stack addArrangedSubview:b];
    layout(stack);
    near(b.frame.origin.x + b.frame.size.width, 100, @"reused after clearing");
  }
}

static void testInsert(void) {
  Box *a = box(10, 10), *b = box(20, 10), *c = box(30, 10);
  OAStackView *stack = stackOf(@[a, b], 60, 10);
  [stack insertArrangedSubview:c atIndex:0];
  check([stack.arrangedSubviews isEqual:(@[c, a, b])], @"arranged order");
  check([stack.subviews isEqual:(@[a, b, c])], @"a new view is appended to the subviews");
  layout(stack);
  frame(c, 0, 0, 30, 10); frame(a, 30, 0, 10, 10); frame(b, 40, 0, 20, 10);
  [stack insertArrangedSubview:c atIndex:1];
  check([stack.arrangedSubviews isEqual:(@[a, c, b])], @"inserting an arranged view moves it");
  check([stack.subviews isEqual:(@[a, b, c])], @"without changing the subview order");
  layout(stack);
  frame(c, 10, 0, 30, 10);
  Box *d = box(5, 10); [stack insertSubview:d atIndex:0];
  [stack addArrangedSubview:d];
  check([stack.subviews indexOfObjectIdenticalTo:d] == 0, @"an existing subview keeps its place among the subviews");
  check([stack.arrangedSubviews lastObject] == d, @"and is arranged last");
  NSString *raised = nil;
  @try { [stack insertArrangedSubview:box(1, 1) atIndex:9]; } @catch (NSException *exception) { raised = exception.name; }
  check([raised isEqual:NSInternalInconsistencyException], @"an index out of range raises");
  check(stack.arrangedSubviews.count == 4 && stack.subviews.count == 4, @"and changes nothing");
}

static void testOtherSubviews(void) {
  Box *a = box(10, 10), *b = box(20, 10); UIView *background = [UIView new];
  OAStackView *stack = stackOf(@[a, b], 30, 10);
  [stack insertSubview:background atIndex:0];
  background.translatesAutoresizingMaskIntoConstraints = NO;
  stack.alignment = OAStackViewAlignmentTop;   // rebuilds everything
  background.hidden = YES; background.hidden = NO;
  for (NSLayoutConstraint *constraint in stack.constraints)
    check(constraint.firstItem != background && constraint.secondItem != background, @"a plain subview is not arranged");
  check([stack.arrangedSubviews isEqual:(@[a, b])], @"arrangedSubviews");
  layout(stack);
  frame(a, 0, 0, 10, 10); frame(b, 10, 0, 20, 10);
  [stack bringSubviewToFront:a];
  stack.axis = UILayoutConstraintAxisVertical; stack.axis = UILayoutConstraintAxisHorizontal;
  layout(stack);
  frame(a, 0, 0, 10, 10);   // the subview order is not the arranged order
}

static void testHidden(void) {
  Box *a = box(10, 10), *b = box(20, 10), *c = box(30, 10);
  OAStackView *stack = stackOf(@[a, b, c], 50, 10); stack.spacing = 10;
  NSLayoutConstraint *own = [NSLayoutConstraint constraintWithItem:b attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual
                                                            toItem:c attribute:NSLayoutAttributeWidth multiplier:0.5 constant:0];
  own.priority = 200;
  [stack addConstraint:own];
  b.hidden = YES;
  layout(stack);
  frame(a, 0, 0, 10, 10); frame(c, 20, 0, 30, 10);
  check([stack.constraints containsObject:own], @"hiding keeps the app's constraints");
  check(stack.arrangedSubviews.count == 3, @"a hidden view stays arranged");
  b.hidden = NO; stack.frame = CGRectMake(0, 0, 80, 10);
  layout(stack);
  frame(b, 20, 0, 20, 10); frame(c, 50, 0, 30, 10);
  a.hidden = c.hidden = YES; stack.frame = CGRectMake(0, 0, 20, 10);
  layout(stack);
  frame(b, 0, 0, 20, 10);
  b.hidden = YES;
  check(CGSizeEqualToSize(stack.intrinsicContentSize, CGSizeZero), @"nothing visible");
  c.hidden = NO; stack.frame = CGRectMake(0, 0, 30, 10);
  layout(stack);
  frame(c, 0, 0, 30, 10);
}

static void testSpacingLeavesOthersAlone(void) {
  Box *a = box(10, 10), *b = box(20, 10);
  OAStackView *stack = stackOf(@[a, b], 60, 10);
  NSLayoutConstraint *own = [NSLayoutConstraint constraintWithItem:b attribute:NSLayoutAttributeCenterY relatedBy:NSLayoutRelationEqual
                                                            toItem:a attribute:NSLayoutAttributeCenterY multiplier:1 constant:0];
  [stack addConstraint:own];
  NSUInteger added = HostConstraintsAdded, removed = HostConstraintsRemoved;
  stack.spacing = 30;
  check(own.constant == 0, @"spacing must not change the app's constraints");
  check(HostConstraintsAdded == added && HostConstraintsRemoved == removed, @"spacing only changes constants");
  layout(stack);
  frame(b, 40, 0, 20, 10);
}

static void testEditsAreLocal(void) {
  NSMutableArray *views = [NSMutableArray array];
  for (int i = 0; i < 50; i++) [views addObject:box(10, 10)];
  OAStackView *stack = stackOf(views, 500, 10);
  NSUInteger before = HostConstraintsAdded + HostConstraintsRemoved;
  [stack addArrangedSubview:box(10, 10)];
  [stack insertArrangedSubview:box(10, 10) atIndex:25];
  [[views objectAtIndex:10] setHidden:YES];
  NSUInteger work = HostConstraintsAdded + HostConstraintsRemoved - before;
  check(work <= 20, [NSString stringWithFormat:@"three edits touched %lu constraints", (unsigned long)work]);
}

@interface TaggedStack : OAStackView
@property(nonatomic) BOOL prepared;
@end
@implementation TaggedStack
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; if (self) self.prepared = YES; return self; }
@end
static void testSubclassInitializer(void) {
  Box *a = box(10, 10);
  TaggedStack *stack = [[TaggedStack alloc] initWithArrangedSubviews:@[a]];
  check(stack.prepared, @"initWithArrangedSubviews: goes through an overridden initWithFrame:");
  check([stack.arrangedSubviews isEqual:@[a]], @"arrangedSubviews");
}

static void testCoding(void) {
  UIView *background = [UIView new], *hiddenView = [UIView new]; hiddenView.hidden = YES;
  TaggedStack *stack = [[TaggedStack alloc] initWithFrame:CGRectZero];
  [stack addSubview:background];
  for (int i = 0; i < 3; i++) [stack addArrangedSubview:[UIView new]];
  [stack insertArrangedSubview:hiddenView atIndex:0];
  stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 12.5; stack.alignment = OAStackViewAlignmentCenter;
  stack.distribution = OAStackViewDistributionEqualSpacing; stack.layoutMarginsRelativeArrangement = YES; stack.baselineRelativeArrangement = YES;
  TaggedStack *copy = [NSKeyedUnarchiver unarchiveObjectWithData:[NSKeyedArchiver archivedDataWithRootObject:stack]];
  check(copy.axis == stack.axis && copy.spacing == 12.5 && copy.alignment == stack.alignment && copy.distribution == stack.distribution &&
        copy.layoutMarginsRelativeArrangement && copy.baselineRelativeArrangement, @"configuration survives archiving");
  check(copy.arrangedSubviews.count == 4 && [[copy.arrangedSubviews firstObject] isHidden], @"arranged views and their order survive");
  check(copy.subviews.count == stack.subviews.count, @"gap views are not duplicated");
}

@interface DirectStack : OAStackView @end
@implementation DirectStack
- (BOOL)uic_directLayoutEligible {
  return self.axis == UILayoutConstraintAxisVertical && self.distribution == OAStackViewDistributionFill &&
    self.alignment == OAStackViewAlignmentFill && ![self uic_hasExternalArrangedConstraints];
}
@end
static void testDirectLayout(void) {
  Box *a = box(10, 10), *b = box(20, 20), *c = box(30, 30);
  OAStackView *row = [[OAStackView alloc] initWithArrangedSubviews:@[box(10, 10), box(10, 40)]];
  row.alignment = OAStackViewAlignmentCenter;
  DirectStack *stack = [[DirectStack alloc] initWithArrangedSubviews:@[a, b]];
  [stack addArrangedSubview:row];
  stack.axis = UILayoutConstraintAxisVertical;
  check(stack.constraints.count == 0, @"a nested row does not disqualify the direct layout");
  [stack insertArrangedSubview:c atIndex:0];
  stack.frame = CGRectMake(0, 0, 100, 100);
  [stack layoutSubviews];
  frame(c, 0, 0, 100, 30); frame(a, 0, 30, 100, 10); frame(b, 0, 40, 100, 20); frame(row, 0, 60, 100, 40);
  [a removeFromSuperview];
  stack.frame = CGRectMake(0, 0, 100, 90);
  [stack layoutSubviews];
  check(stack.arrangedSubviews.count == 3, @"removeFromSuperview in the direct layout");
  frame(b, 0, 30, 100, 20);
  NSString *raised = nil;
  @try { [stack insertArrangedSubview:box(1, 1) atIndex:9]; } @catch (NSException *exception) { raised = exception.name; }
  check([raised isEqual:NSInternalInconsistencyException], @"an index out of range raises in the direct layout");
}

static void testLifetime(void) {
  Box *a = box(10, 10); __weak OAStackView *gone;
  @autoreleasepool {
    OAStackView *stack = [[OAStackView alloc] initWithFrame:CGRectZero];
    stack.distribution = OAStackViewDistributionEqualSpacing;
    [stack addArrangedSubview:a]; [stack addArrangedSubview:box(10, 10)];
    gone = stack;
  }
  check(gone == nil, @"the stack is released");
  a.hidden = YES;   // must not message the released stack
}

int main(void) { @autoreleasepool {
  struct { const char *name; void (*run)(void); } tests[] = {
#define TEST(name) { #name, name }
    TEST(testDefaults), TEST(testAlignments), TEST(testBaselines), TEST(testBaselineView), TEST(testFillDistributions),
    TEST(testProportionsFollowContent), TEST(testProportionsSettle), TEST(testProportionsWithoutSizes), TEST(testEqualSpacing), TEST(testEqualCentering),
    TEST(testEqualCenteringKeepsSizes), TEST(testFittingAcross), TEST(testRowAboveFlexibleView), TEST(testStacksYieldToFittingTarget),
    TEST(testEditsMatchFreshStack), TEST(testMargins), TEST(testRemoveKeepsSubview),
    TEST(testRemoveFromSuperview), TEST(testClearSubviews), TEST(testInsert), TEST(testOtherSubviews), TEST(testHidden),
    TEST(testSpacingLeavesOthersAlone), TEST(testEditsAreLocal), TEST(testSubclassInitializer), TEST(testCoding),
    TEST(testDirectLayout), TEST(testLifetime) };
  int failedTests = 0, count = sizeof tests / sizeof *tests;
  for (int i = 0; i < count; i++) {
    fflush(stdout);
    pid_t child = fork();   // a crash fails one test instead of hiding the rest
    if (child == 0) {
      currentTest = tests[i].name;
      @autoreleasepool {
        @try { tests[i].run(); } @catch (NSException *exception) { check(NO, [NSString stringWithFormat:@"raised %@", exception]); }
      }
      fflush(stdout);
      _exit(failures != 0);
    }
    int status = 0;
    waitpid(child, &status, 0);
    if (WIFSIGNALED(status)) printf("FAIL %s: crashed with signal %d\n", tests[i].name, WTERMSIG(status));
    printf("%s %s\n", status ? "FAIL" : "ok  ", tests[i].name);
    failedTests += status != 0;
  }
  printf("stack constraints: %d of %d tests passed\n", count - failedTests, count);
  return failedTests != 0;
} }
