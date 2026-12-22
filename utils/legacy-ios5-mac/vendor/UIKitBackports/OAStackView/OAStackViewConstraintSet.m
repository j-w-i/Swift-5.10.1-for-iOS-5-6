//
//  OAStackViewConstraintSet.m
//  OAStackView
//

#import "OAStackViewConstraintSet.h"
#import "_OALayoutGuide.h"
#include <math.h>
#include <stdlib.h>

// Below content hugging (250), so arranged views keep their natural size before centres are evened out.
static const float OAEqualCenteringPriority = 149;
// Only settles a size that nothing else decides. As low as possible because the iOS 5 solver adds up optional weights:
// just below UILayoutPriorityFittingSizeLevel (50), two stacks in one cell outweigh the cell's fitting target.
static const float OACanvasFitPriority = 1;
// Baseline-aligned views stay inside the stack unless that would compress them.
static const float OABaselineEdgePriority = 750;
static const float OARequiredPriority = 1000;

// The items are alive for as long as a spec exists: a view's specs are dropped when it leaves the stack.
typedef struct {
  __unsafe_unretained id firstItem;
  __unsafe_unretained id secondItem;
  __unsafe_unretained NSString *identifier;
  NSLayoutAttribute firstAttribute;
  NSLayoutAttribute secondAttribute;
  NSLayoutRelation relation;
  CGFloat multiplier;
  CGFloat constant;
  float priority;
} OAConstraintSpec;

typedef struct {
  OAConstraintSpec *items;
  NSUInteger count;
  NSUInteger capacity;
} OASpecList;

static void OASpecListAppend(OASpecList *list, OAConstraintSpec spec) {
  if (list->count == list->capacity) {
    list->capacity = list->capacity ? list->capacity * 2 : 32;
    list->items = (OAConstraintSpec *)realloc(list->items, list->capacity * sizeof(OAConstraintSpec));
    if (!list->items) abort();
  }
  list->items[list->count++] = spec;
}

/// Whether an installed constraint can serve `b`; its constant may still have to change. Proportions are compared
/// loosely, or a rounding difference in a measured size would replace constraints in every layout pass.
static BOOL OASpecsShareConstraint(OAConstraintSpec a, OAConstraintSpec b) {
  return a.firstItem == b.firstItem && a.secondItem == b.secondItem &&
    a.firstAttribute == b.firstAttribute && a.secondAttribute == b.secondAttribute &&
    a.relation == b.relation && fabs(a.multiplier - b.multiplier) <= 1e-4 * b.multiplier && a.priority == b.priority &&
    a.identifier == b.identifier;
}

/// The attributes of one axis, so horizontal and vertical stacks share the code below.
typedef struct {
  NSLayoutAttribute start, end, center, size;
} OAAxisAttributes;

static OAAxisAttributes OAAttributesForAxis(UILayoutConstraintAxis axis) {
  if (axis == UILayoutConstraintAxisHorizontal) {
    return (OAAxisAttributes){ NSLayoutAttributeLeading, NSLayoutAttributeTrailing, NSLayoutAttributeCenterX, NSLayoutAttributeWidth };
  }
  return (OAAxisAttributes){ NSLayoutAttributeTop, NSLayoutAttributeBottom, NSLayoutAttributeCenterY, NSLayoutAttributeHeight };
}

static NSLayoutAttribute OABaselineAttribute(OAStackViewAlignment alignment) {
  if (alignment == OAStackViewAlignmentLastBaseline) return NSLayoutAttributeLastBaseline;
  // UIKit's engine has no first baseline attribute on iOS 6 and 7. For one line of text both baselines are the same.
  float version = [[[UIDevice currentDevice] systemVersion] floatValue];
  return version >= 6 && version < 8 ? NSLayoutAttributeLastBaseline : NSLayoutAttributeFirstBaseline;
}

static BOOL OALeadingIsRight(void) {
  // The iOS 5 engine always lays out left to right.
  return [[[UIDevice currentDevice] systemVersion] floatValue] >= 6 &&
    [[UIApplication sharedApplication] userInterfaceLayoutDirection] == UIUserInterfaceLayoutDirectionRightToLeft;
}

@implementation OAStackViewConstraintSet {
  __unsafe_unretained OAStackView *_stackView;
  NSMutableArray *_constraints;   // parallel to _installed
  OASpecList _installed;
  NSMutableArray *_gapViews;
}

- (instancetype)initWithStackView:(OAStackView *)stackView {
  self = [super init];
  if (self) {
    _stackView = stackView;
    _constraints = [NSMutableArray array];
    _gapViews = [NSMutableArray array];
  }
  return self;
}

- (void)dealloc {
  free(_installed.items);
}

- (BOOL)containsConstraint:(NSLayoutConstraint *)constraint {
  return [_constraints indexOfObjectIdenticalTo:constraint] != NSNotFound;
}

- (void)removeAllConstraints {
  if (_constraints.count) [_stackView removeConstraints:_constraints];
  [_constraints removeAllObjects];
  _installed.count = 0;
}

- (BOOL)forgetGapView:(UIView *)view {
  NSUInteger index = [_gapViews indexOfObjectIdenticalTo:view];
  if (index == NSNotFound) return NO;
  [self removeAllConstraints];
  [_gapViews removeObjectAtIndex:index];
  return YES;
}

- (BOOL)refreshProportionsOfViews:(NSArray<UIView *> *)views {
  OASpecList wanted = { NULL, 0, 0 };
  [self appendSpecsForViews:views toList:&wanted];
  return [self installSpecs:wanted];
}

- (BOOL)updateWithVisibleViews:(NSArray<UIView *> *)views mayChangeSubviews:(BOOL)mayChangeSubviews {
  OAStackViewDistribution distribution = _stackView.distribution;
  BOOL usesGapViews = distribution == OAStackViewDistributionEqualSpacing || distribution == OAStackViewDistributionEqualCentering;
  NSUInteger gapCount = usesGapViews && views.count > 1 ? views.count - 1 : 0;
  while (mayChangeSubviews && _gapViews.count < gapCount) {
    _OALayoutGuide *gap = [_OALayoutGuide new];
    [_gapViews addObject:gap];
    [_stackView addSubview:gap];
  }
  if (_gapViews.count < gapCount) {
    [self removeAllConstraints];
    return NO;
  }

  OASpecList wanted = { NULL, 0, 0 };
  [self appendSpecsForViews:views toList:&wanted];
  [self installSpecs:wanted];

  while (mayChangeSubviews && _gapViews.count > gapCount) {
    UIView *gap = [_gapViews lastObject];
    [_gapViews removeLastObject];
    [gap removeFromSuperview];
  }
  return _gapViews.count == gapCount;
}

#pragma mark - Describing the layout

- (void)appendSpecsForViews:(NSArray<UIView *> *)views toList:(OASpecList *)list {
  if (!views.count) return;
  OAStackView *stack = _stackView;
  BOOL horizontal = stack.axis == UILayoutConstraintAxisHorizontal;
  OAAxisAttributes along = OAAttributesForAxis(horizontal ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical);
  OAAxisAttributes across = OAAttributesForAxis(horizontal ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal);
  OAStackViewDistribution distribution = stack.distribution;
  OAStackViewAlignment alignment = stack.alignment;
  BOOL alignsBaselines = alignment == OAStackViewAlignmentFirstBaseline || alignment == OAStackViewAlignmentLastBaseline;
  if (alignsBaselines && !horizontal) {
    // Baselines are only valid for a horizontal axis; equal ones would contradict the vertical spacing.
    alignsBaselines = NO;
    alignment = OAStackViewAlignmentLeading;
  }
  BOOL hasFlexibleGaps = distribution == OAStackViewDistributionEqualSpacing || distribution == OAStackViewDistributionEqualCentering;

  UIEdgeInsets margins = stack.layoutMarginsRelativeArrangement ? stack.layoutMargins : UIEdgeInsetsZero;
  if (margins.left != margins.right && OALeadingIsRight()) {
    CGFloat left = margins.left;
    margins.left = margins.right;
    margins.right = left;
  }
  CGFloat alongStart = horizontal ? margins.left : margins.top, alongEnd = horizontal ? margins.right : margins.bottom;
  CGFloat acrossStart = horizontal ? margins.top : margins.left, acrossEnd = horizontal ? margins.bottom : margins.right;

  // Inequalities alone leave the stack's size open; it is as small as the arranged views allow.
  if (hasFlexibleGaps) {
    OASpecListAppend(list, (OAConstraintSpec){ stack, nil, @"UISV-canvas-fit", along.size, NSLayoutAttributeNotAnAttribute,
      NSLayoutRelationEqual, 1, 0, OACanvasFitPriority });
  }
  if (alignment != OAStackViewAlignmentFill) {
    OASpecListAppend(list, (OAConstraintSpec){ stack, nil, @"UISV-canvas-fit", across.size, NSLayoutAttributeNotAnAttribute,
      NSLayoutRelationEqual, 1, 0, OACanvasFitPriority });
  }

  BOOL pinsStart = !alignsBaselines && (alignment != OAStackViewAlignmentTrailing && alignment != OAStackViewAlignmentCenter);
  BOOL pinsEnd = !alignsBaselines && (alignment != OAStackViewAlignmentLeading && alignment != OAStackViewAlignmentCenter);
  float edgePriority = alignsBaselines ? OABaselineEdgePriority : OARequiredPriority;
  NSLayoutAttribute baseline = alignsBaselines ? OABaselineAttribute(alignment) : NSLayoutAttributeNotAnAttribute;
  // Views without a size of their own cannot be proportional to one that has it; they only match each other.
  UIView *lastMeasured = nil, *lastUnmeasured = nil;
  CGFloat lastMeasuredSize = 0;

  UIView *previous = nil;
  NSUInteger index = 0;
  for (UIView *view in views) {
    if (!previous) {
      OASpecListAppend(list, (OAConstraintSpec){ view, stack, @"UISV-canvas-connection", along.start, along.start,
        NSLayoutRelationEqual, 1, alongStart, OARequiredPriority });
    } else {
      OASpecListAppend(list, (OAConstraintSpec){ view, previous, @"UISV-spacing", along.start, along.end,
        hasFlexibleGaps ? NSLayoutRelationGreaterThanOrEqual : NSLayoutRelationEqual, 1, stack.spacing, OARequiredPriority });
    }

    if (previous && distribution == OAStackViewDistributionFillEqually) {
      OASpecListAppend(list, (OAConstraintSpec){ view, previous, @"UISV-fill-equally", along.size, along.size,
        NSLayoutRelationEqual, 1, 0, OARequiredPriority });
    } else if (distribution == OAStackViewDistributionFillProportionally) {
      CGSize intrinsic = view.intrinsicContentSize;
      CGFloat size = horizontal ? intrinsic.width : intrinsic.height;
      BOOL measured = isfinite(size) && size > 0;
      UIView *reference = measured ? lastMeasured : lastUnmeasured;
      if (reference) {
        OASpecListAppend(list, (OAConstraintSpec){ view, reference, @"UISV-fill-proportionally", along.size, along.size,
          NSLayoutRelationEqual, measured ? size / lastMeasuredSize : 1, 0, OARequiredPriority });
      }
      if (measured) { lastMeasured = view; lastMeasuredSize = size; } else { lastUnmeasured = view; }
    } else if (previous && hasFlexibleGaps) {
      UIView *gap = [_gapViews objectAtIndex:index - 1];
      BOOL centering = distribution == OAStackViewDistributionEqualCentering;
      OASpecListAppend(list, (OAConstraintSpec){ gap, previous, @"UISV-distributing-edge", along.start,
        centering ? along.center : along.end, NSLayoutRelationEqual, 1, 0, OARequiredPriority });
      OASpecListAppend(list, (OAConstraintSpec){ gap, view, @"UISV-distributing-edge", along.end,
        centering ? along.center : along.start, NSLayoutRelationEqual, 1, 0, OARequiredPriority });
      if (index > 1) {
        // Neighbour to neighbour: the iOS 5 solver adds up optional weights, so tying every gap to one of them would
        // let enough centres outweigh a view's content hugging.
        OASpecListAppend(list, (OAConstraintSpec){ gap, [_gapViews objectAtIndex:index - 2], @"UISV-distributing", along.size, along.size,
          NSLayoutRelationEqual, 1, 0, centering ? OAEqualCenteringPriority : OARequiredPriority });
      }
    }

    OASpecListAppend(list, (OAConstraintSpec){ view, stack, @"UISV-canvas-connection", across.start, across.start,
      pinsStart ? NSLayoutRelationEqual : NSLayoutRelationGreaterThanOrEqual, 1, acrossStart, edgePriority });
    OASpecListAppend(list, (OAConstraintSpec){ stack, view, @"UISV-canvas-connection", across.end, across.end,
      pinsEnd ? NSLayoutRelationEqual : NSLayoutRelationGreaterThanOrEqual, 1, acrossEnd, edgePriority });
    if (alignment == OAStackViewAlignmentCenter) {
      OASpecListAppend(list, (OAConstraintSpec){ view, stack, @"UISV-alignment", across.center, across.center,
        NSLayoutRelationEqual, 1, (acrossStart - acrossEnd) / 2, OARequiredPriority });
    } else if (previous && alignsBaselines) {
      OASpecListAppend(list, (OAConstraintSpec){ view, previous, @"UISV-alignment", baseline, baseline,
        NSLayoutRelationEqual, 1, 0, OARequiredPriority });
    }
    previous = view;
    index++;
  }
  OASpecListAppend(list, (OAConstraintSpec){ stack, previous, @"UISV-canvas-connection", along.end, along.end,
    NSLayoutRelationEqual, 1, alongEnd, OARequiredPriority });
}

#pragma mark - Installing

/// Takes ownership of `wanted`; returns whether constraints were added or removed. Edits touch one place in the arrangement, so keeping the common head and tail of the two
/// lists and replacing what lies between is close to a minimal change at the cost of one linear comparison.
- (BOOL)installSpecs:(OASpecList)wanted {
  NSUInteger oldCount = _installed.count, shared = MIN(oldCount, wanted.count), head = 0, tail = 0;
  while (head < shared && OASpecsShareConstraint(_installed.items[head], wanted.items[head])) head++;
  while (tail < shared - head &&
         OASpecsShareConstraint(_installed.items[oldCount - 1 - tail], wanted.items[wanted.count - 1 - tail])) tail++;

  NSRange replaced = NSMakeRange(head, oldCount - head - tail);
  if (replaced.length) {
    [_stackView removeConstraints:[_constraints subarrayWithRange:replaced]];
    [_constraints removeObjectsInRange:replaced];
  }
  NSUInteger addedEnd = wanted.count - tail;
  NSMutableArray *added = [NSMutableArray array];
  for (NSUInteger i = head; i < addedEnd; i++) [added addObject:[self constraintForSpec:wanted.items[i]]];
  if (added.count) {
    [_constraints insertObjects:added atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(head, added.count)]];
    [_stackView addConstraints:added];
  }
  for (NSUInteger i = 0; i < wanted.count; i++) {
    if (i == head) i = addedEnd;
    if (i >= wanted.count) break;
    OAConstraintSpec previous = _installed.items[i < head ? i : i + oldCount - wanted.count];
    wanted.items[i].multiplier = previous.multiplier;
    if (wanted.items[i].constant != previous.constant) {
      NSLayoutConstraint *constraint = [_constraints objectAtIndex:i];
      constraint.constant = wanted.items[i].constant;
    }
  }
  free(_installed.items);
  _installed = wanted;
  return replaced.length || added.count;
}

- (NSLayoutConstraint *)constraintForSpec:(OAConstraintSpec)spec {
  NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem:spec.firstItem
                                                                attribute:spec.firstAttribute
                                                                relatedBy:spec.relation
                                                                   toItem:spec.secondItem
                                                                attribute:spec.secondAttribute
                                                               multiplier:spec.multiplier
                                                                 constant:spec.constant];
  if (spec.priority != OARequiredPriority) constraint.priority = spec.priority;
  // Identifiers match the ones in UIKit's own logs. The property is public from iOS 7.
  if ([constraint respondsToSelector:@selector(setIdentifier:)]) constraint.identifier = spec.identifier;
  return constraint;
}

@end
