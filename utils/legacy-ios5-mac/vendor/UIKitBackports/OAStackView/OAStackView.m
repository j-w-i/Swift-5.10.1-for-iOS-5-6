//
//  OAStackView.m
//  OAStackView
//
//  Created by Omar Abdelhafith on 14/06/2015.
//  Copyright © 2015 Omar Abdelhafith. All rights reserved.
//

#import "OAStackView.h"
#import "OAStackViewConstraintSet.h"
#import "_OALayoutGuide.h"
#import "OATransformLayer.h"
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>
#include <float.h>

// Private SDK bridge; uses UIKit's Objective-C CGSize ABI, not a hand-written Swift/C value ABI.
@interface UIView (UICStackFitting)
- (CGSize)uic_legacyStackFittingSize:(CGSize)proposal;
+ (BOOL)uic_beginApplyingLayoutFrames;
+ (void)uic_endApplyingLayoutFrames:(BOOL)previous;
- (void)uic_clearStackFittingCaches;
@end

static void *OAHiddenObservationContext = &OAHiddenObservationContext;

static BOOL OAViewHasLayoutMargins(void) {
  return [UIView instancesRespondToSelector:@selector(layoutMargins)];
}

@interface OAStackView ()
@property(nonatomic) BOOL uic_directLayoutActive;
@property(nonatomic) BOOL uic_directLayoutInProgress;
@property(nonatomic) NSInteger uic_directEligibilityGeneration;
@property(nonatomic) CGSize uic_directEligibilitySize;
- (BOOL)uic_directAllocationSupported;
- (CGFloat)uic_directStackNaturalWidth;
- (CGSize)uic_directStackSizeForWidth:(CGFloat)width apply:(BOOL)apply;

// Stored, archived and read back, but it does not change the layout.
@property(nonatomic,getter=isBaselineRelativeArrangement) BOOL baselineRelativeArrangement;

@end

@implementation OAStackView {
  NSMutableArray *_arranged;
  OAStackViewConstraintSet *_constraintSet;
  BOOL _constraintUpdatePending;
  NSUInteger _proportionRefreshes;   // consecutive layout passes that changed a proportion
  CGSize _proportionRefreshSize;
}

+ (Class)layerClass {
  return [OATransformLayer class];
}

#pragma mark - Initialization

- (instancetype)initWithFrame:(CGRect)frame {
  self = [super initWithFrame:frame];
  if (self) [self commonInit];
  return self;
}

// Goes through -initWithFrame: like UIKit's convenience initializer, so a subclass that overrides only the designated
// initializers is set up here too.
- (instancetype)initWithArrangedSubviews:(NSArray<__kindof UIView *> *)views {
  self = [self initWithFrame:CGRectZero];
  if (self) [self adoptArrangedSubviews:views];
  return self;
}

- (instancetype)initWithCoder:(NSCoder *)decoder {
  self = [super initWithCoder:decoder];
  if (self) {
    [self commonInit];
    // The keys of a compiled nib. An absent key decodes as zero, which is each property's default.
    _axis = [decoder decodeIntegerForKey:@"UIStackViewAxis"];
    _distribution = [decoder decodeIntegerForKey:@"UIStackViewDistribution"];
    _alignment = [decoder decodeIntegerForKey:@"UIStackViewAlignment"];
    _spacing = [decoder decodeDoubleForKey:@"UIStackViewSpacing"];
    _baselineRelativeArrangement = [decoder decodeBoolForKey:@"UIStackViewBaselineRelative"];
    _layoutMarginsRelativeArrangement = [decoder decodeBoolForKey:@"UIStackViewLayoutMarginsRelative"];

    for (UIView *view in [self.subviews copy]) {
      if ([view isKindOfClass:[_OALayoutGuide class]]) [view removeFromSuperview];   // archived gap views; recreated on demand
    }
    id arranged = [decoder decodeObjectForKey:@"UIStackViewArrangedSubviews"];
    [self adoptArrangedSubviews:[arranged isKindOfClass:[NSArray class]] ? arranged : [self.subviews copy]];
  }
  return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
  [super encodeWithCoder:coder];
  [coder encodeInteger:self.axis forKey:@"UIStackViewAxis"];
  [coder encodeInteger:self.distribution forKey:@"UIStackViewDistribution"];
  [coder encodeInteger:self.alignment forKey:@"UIStackViewAlignment"];
  [coder encodeDouble:self.spacing forKey:@"UIStackViewSpacing"];
  [coder encodeBool:self.baselineRelativeArrangement forKey:@"UIStackViewBaselineRelative"];
  [coder encodeBool:self.layoutMarginsRelativeArrangement forKey:@"UIStackViewLayoutMarginsRelative"];
  [coder encodeObject:self.arrangedSubviews forKey:@"UIStackViewArrangedSubviews"];
}

- (void)commonInit {
  _arranged = [NSMutableArray array];
  _compatibilityLayoutMargins = UIEdgeInsetsMake(8, 8, 8, 8);
  _constraintSet = [[OAStackViewConstraintSet alloc] initWithStackView:self];
}

- (void)dealloc {
  for (UIView *view in _arranged) [self stopObservingView:view];
  // UIView's own dealloc takes the subviews out; there is nothing left to arrange by then.
  _arranged = nil;
  _constraintSet = nil;
}

#pragma mark - Properties

- (NSArray *)arrangedSubviews {
  return [_arranged copy];
}

- (void)setBackgroundColor:(UIColor *)backgroundColor {
  // Does not have any effect because `CATransformLayer` is not rendered.
}

- (void)setOpaque:(BOOL)opaque {
  // Does not have any effect because `CATransformLayer` is not rendered.
}

- (void)setClipsToBounds:(BOOL)clipsToBounds {
  // Does not have any effect because `CATransformLayer` is not rendered.
}

- (void)setSpacing:(CGFloat)spacing {
  if (_spacing == spacing) { return; }

  _spacing = spacing;
  if (self.uic_directLayoutActive) { [self uic_invalidateDirectLayout]; return; }

  [self updateArrangedConstraints];
}

- (void)setAxis:(UILayoutConstraintAxis)axis {
  if (_axis == axis) { return; }
  _axis = axis;
  [self layoutArrangedViews];
}

- (void)setAxisValue:(NSInteger)axisValue {
  _axisValue = axisValue;
  self.axis = self.axisValue;
}

- (void)setAlignment:(OAStackViewAlignment)alignment {
  if (_alignment == alignment) { return; }

  _alignment = alignment;
  [self layoutArrangedViews];
}

// Like UIKit, a stack with nothing to show has a zero natural size; otherwise its size comes from its
// constraints. Must not call super: the backport's UIView method forwards to this override.
- (CGSize)intrinsicContentSize {
  if (self.uic_directLayoutActive) {
    CGFloat naturalWidth = [self uic_directStackNaturalWidth];
    CGFloat width = CGRectGetWidth(self.bounds) > 0 ? CGRectGetWidth(self.bounds) : naturalWidth;
    CGSize fitted = [self uic_directStackSizeForWidth:width apply:NO];
    // Bounds are output, not the cross-axis content size. A centered stack with
    // no width equality must be able to grow from its initial zero bounds and
    // later remeasure when an arranged label changes.
    return CGSizeMake(naturalWidth, fitted.height);
  }
  for (UIView *view in self.arrangedSubviews) if (!view.hidden) return CGSizeMake(-1.0, -1.0) /* UIViewNoIntrinsicMetric; the extern symbol is absent on iOS 5 */;
  return CGSizeZero;
}

- (BOOL)uic_usesDirectStackLayout {
  return self.uic_directLayoutActive;
}

- (UIView *)uic_arrangedOwnerOfView:(UIView *)view {
  UIView *candidate = view;
  while (candidate && candidate.superview != self) candidate = candidate.superview;
  return [self.arrangedSubviews containsObject:candidate] ? candidate : nil;
}

- (BOOL)uic_hasExternalArrangedConstraints {
  UIView *root = self;
  while (root.superview) root = root.superview;
  NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
  while (pending.count) {
    UIView *owner = [pending lastObject];
    [pending removeLastObject];
    [pending addObjectsFromArray:owner.subviews];
    for (NSLayoutConstraint *constraint in owner.constraints) {
      // What a stack generates describes its content, not an outside preference. For another stack only its size
      // constraint could be mistaken for one; the rest need no lookup.
      if ((owner == self || (!constraint.secondItem && [owner isKindOfClass:[OAStackView class]])) &&
          [((OAStackView *)owner)->_constraintSet containsConstraint:constraint]) continue;
      UIView *a = [constraint.firstItem isKindOfClass:[UIView class]] ? constraint.firstItem : nil;
      UIView *b = [constraint.secondItem isKindOfClass:[UIView class]] ? constraint.secondItem : nil;
      UIView *aa = a ? [self uic_arrangedOwnerOfView:a] : nil;
      UIView *bb = b ? [self uic_arrangedOwnerOfView:b] : nil;
      if ((aa || bb) && a && b && aa != bb) return YES;
      // Explicit dimension preferences (including optional ones) need the
      // constraint implementation; the direct allocator does not model their
      // competition with alignment, hugging and compression rows.
      if (constraint.priority > 0 &&
          ((aa == a && (constraint.firstAttribute == NSLayoutAttributeHeight || constraint.firstAttribute == NSLayoutAttributeWidth)) ||
           (bb == b && b && (constraint.secondAttribute == NSLayoutAttributeHeight || constraint.secondAttribute == NSLayoutAttributeWidth)))) return YES;
    }
  }
  return NO;
}

// The constraint-system generation, or -1 when the legacy engine is not linked (the check then always re-derives).
- (NSInteger)uic_constraintGeneration {
  Class cls = NSClassFromString(@"UICLegacyConstraintGeneration");
  if (!cls || ![cls respondsToSelector:@selector(current)]) return -1;
  NSInteger (*f)(id, SEL) = (NSInteger (*)(id, SEL))[cls methodForSelector:@selector(current)];
  return f(cls, @selector(current));
}

- (BOOL)uic_directAllocationSupported {
  if (CGRectGetHeight(self.bounds) <= 0) return YES; // no allocation yet
  BOOL hasUnmodeledMetric = NO;
  for (UIView *view in self.arrangedSubviews) {
    if (view.hidden) continue;
    CGFloat height = view.intrinsicContentSize.height;
    if (!isfinite(height) || height < 0) { hasUnmodeledMetric = YES; break; }
  }
  if (!hasUnmodeledMetric) return YES;
  // Content-hugging priorities constrain only axes with an intrinsic metric.
  // A UITextView/scroll view has none; a nested stack derives preferences from
  // its children. Treating either as a normal 250/750 row assigns spare height
  // to a label and can collapse the log view. Keep tight-fitting fast layouts,
  // but let the constraint engine resolve slack/compression in these cases.
  CGFloat natural = [self uic_directStackSizeForWidth:CGRectGetWidth(self.bounds) apply:NO].height;
  return fabs(CGRectGetHeight(self.bounds) - natural) <= 0.0001;
}

- (BOOL)uic_directLayoutEligible {
  // On by default below iOS 6 (where every stack otherwise becomes hundreds of rows in the legacy solver and long chats stop
  // loading); LEGACY_AUTOLAYOUT_DIRECT_STACK=0 switches it off. Only the simple vertical fill/fill case qualifies and any
  // constraint from outside onto an arranged view keeps the stack on the constraint implementation.
  const char *flag = getenv("LEGACY_AUTOLAYOUT_DIRECT_STACK");
  return !(flag && strcmp(flag, "0") == 0) &&
    [[[UIDevice currentDevice] systemVersion] floatValue] < 6.0 &&
    self.axis == UILayoutConstraintAxisVertical &&
    self.distribution == OAStackViewDistributionFill &&
    self.alignment == OAStackViewAlignmentFill && !self.baselineRelativeArrangement &&
    ![self uic_hasExternalArrangedConstraints] && [self uic_directAllocationSupported];
}

- (void)uic_invalidateDirectLayout {
  [self invalidateIntrinsicContentSize];
  // The content this stack and its ancestors fit to just changed. Drop their cached fitting sizes
  // before the next local layout pass, or it reuses the pre-change height (a new bubble stays 1pt
  // tall until an unrelated ancestor pass happens to re-measure).
  if ([self respondsToSelector:@selector(uic_clearStackFittingCaches)]) [self uic_clearStackFittingCaches];
  [self setNeedsLayout];
}

- (CGFloat)uic_directStackNaturalWidth {
  UIEdgeInsets margins = self.layoutMarginsRelativeArrangement ? self.layoutMargins : UIEdgeInsetsZero;
  CGFloat width = 0;
  for (UIView *view in self.arrangedSubviews) {
    if (view.hidden) continue;
    CGSize fit = [view uic_legacyStackFittingSize:CGSizeMake(-1, -1)];
    if (isfinite(fit.width)) width = MAX(width, MAX(0, fit.width));
  }
  return width + margins.left + margins.right;
}

- (CGSize)uic_directStackSizeForWidth:(CGFloat)width apply:(BOOL)apply {
  UIEdgeInsets margins = self.layoutMarginsRelativeArrangement ? self.layoutMargins : UIEdgeInsetsZero;
  CGFloat innerWidth = MAX(0, width - margins.left - margins.right);
  NSMutableArray *visible = [NSMutableArray array];
  NSMutableArray *heights = [NSMutableArray array];
  CGFloat natural = margins.top + margins.bottom;
  for (UIView *view in self.arrangedSubviews) {
    if (view.hidden) continue;
    CGSize fit = [view uic_legacyStackFittingSize:CGSizeMake(innerWidth, -1)];
    CGFloat height = isfinite(fit.height) ? MAX(0, fit.height) : 0;
    [visible addObject:view]; [heights addObject:@(height)];
    natural += height;
  }
  if (visible.count > 1) natural += self.spacing * (visible.count - 1);
  if (apply && visible.count) {
    CGFloat delta = CGRectGetHeight(self.bounds) - natural;
    // Fill distributes slack to the least hugging child, and compresses the least resistant first.
    // The independent fitting pass above supplies natural sizes; the parent owns the stack's actual size.
    NSMutableIndexSet *remaining = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, visible.count)];
    while (fabs(delta) > 0.0001 && remaining.count) {
      NSUInteger selected = NSNotFound; float priority = FLT_MAX;
      for (NSUInteger i = remaining.firstIndex; i != NSNotFound; i = [remaining indexGreaterThanIndex:i]) {
        UIView *view = [visible objectAtIndex:i];
        float p = delta > 0 ? [view contentHuggingPriorityForAxis:UILayoutConstraintAxisVertical]
                            : [view contentCompressionResistancePriorityForAxis:UILayoutConstraintAxisVertical];
        if (p < priority) { priority = p; selected = i; }
      }
      CGFloat height = [[heights objectAtIndex:selected] doubleValue];
      CGFloat adjustment = delta > 0 ? delta : MAX(delta, -height);
      [heights replaceObjectAtIndex:selected withObject:@(height + adjustment)];
      delta -= adjustment;
      [remaining removeIndex:selected];
    }
  }
  CGFloat y = margins.top;
  for (NSUInteger i = 0; i < visible.count; i++) {
    UIView *view = [visible objectAtIndex:i]; CGFloat height = [[heights objectAtIndex:i] doubleValue];
    if (apply) {
      CGRect frame = CGRectMake(margins.left, y, innerWidth, height);
      if (!CGRectEqualToRect(view.frame, frame)) {
        // Layout output, not an outside change: it must not invalidate the cached fitting size of this very view.
        BOOL canMark = [UIView respondsToSelector:@selector(uic_beginApplyingLayoutFrames)];   // absent when the engine is not linked
        BOOL previousApplying = canMark ? [UIView uic_beginApplyingLayoutFrames] : NO;
        view.frame = frame;
        if (canMark) [UIView uic_endApplyingLayoutFrames:previousApplying];
      }
      [view layoutIfNeeded];
    }
    y += height + (i + 1 < visible.count ? self.spacing : 0);
  }
  return CGSizeMake(width, MAX(0, natural));
}

- (CGSize)sizeThatFits:(CGSize)proposal {
  if (!self.uic_directLayoutActive) return [super sizeThatFits:proposal];
  CGFloat width = proposal.width;
  if (!isfinite(width) || width > 100000 || width <= 0) {
    width = CGRectGetWidth(self.bounds);
    if (width <= 0) width = [self uic_directStackNaturalWidth];
  }
  return [self uic_directStackSizeForWidth:MAX(0, width) apply:NO];
}

- (void)layoutSubviews {
  if (_constraintUpdatePending && !self.uic_directLayoutActive) [self updateArrangedConstraints];
  if (_distribution == OAStackViewDistributionFillProportionally) [self refreshProportions];
  [super layoutSubviews];
  // Eligibility walks every constraint in the window, so it is re-derived only when the constraint system changed since
  // the last check (any add/remove/constant/priority change anywhere bumps the mutation generation). A layout pass that
  // changed no constraint cannot have changed eligibility.
  if (self.uic_directLayoutActive) {
    NSInteger generation = [self uic_constraintGeneration];
    if (generation < 0 || generation != self.uic_directEligibilityGeneration ||
        !CGSizeEqualToSize(self.uic_directEligibilitySize, self.bounds.size)) {
      self.uic_directEligibilityGeneration = generation;
      self.uic_directEligibilitySize = self.bounds.size;
      if (![self uic_directLayoutEligible]) { [self layoutArrangedViews]; return; }
    }
  }
  if (!self.uic_directLayoutActive || self.uic_directLayoutInProgress) return;
  self.uic_directLayoutInProgress = YES;
  [self uic_directStackSizeForWidth:CGRectGetWidth(self.bounds) apply:YES];
  self.uic_directLayoutInProgress = NO;
}

/// Proportions follow the arranged views' current intrinsic sizes. A wrapping label's intrinsic size depends on the
/// width it was given, so each refresh can cause another one: stop after a few until the content or size changes.
- (void)refreshProportions {
  if (!CGSizeEqualToSize(_proportionRefreshSize, self.bounds.size)) {
    _proportionRefreshSize = self.bounds.size;
    _proportionRefreshes = 0;
  }
  if (_proportionRefreshes >= 3) return;
  _proportionRefreshes = [_constraintSet refreshProportionsOfViews:[self visibleArrangedViews]] ? _proportionRefreshes + 1 : 0;
}

- (void)setAlignmentValue:(NSInteger)alignmentValue {
  _alignmentValue = alignmentValue;
  self.alignment = alignmentValue;
}

- (void)setDistribution:(OAStackViewDistribution)distribution {
  if (_distribution == distribution) { return; }

  _distribution = distribution;
  [self layoutArrangedViews];
}

- (void)setDistributionValue:(NSInteger)distributionValue {
  _distributionValue = distributionValue;
  self.distribution = distributionValue;
}

// UIView has margins from iOS 8, and below that once the toolchain's additions are installed. The fallback serves
// OAStackView on its own.
@synthesize layoutMargins = _compatibilityLayoutMargins;

- (UIEdgeInsets)layoutMargins {
  return OAViewHasLayoutMargins() ? super.layoutMargins : _compatibilityLayoutMargins;
}

- (void)setLayoutMargins:(UIEdgeInsets)layoutMargins {
  if (OAViewHasLayoutMargins()) {
    [super setLayoutMargins:layoutMargins];
  } else {
    _compatibilityLayoutMargins = layoutMargins;
    [self layoutArrangedViews];
  }
}

- (void)setLayoutMarginsRelativeArrangement:(BOOL)layoutMarginsRelativeArrangement {
  _layoutMarginsRelativeArrangement = layoutMarginsRelativeArrangement;
  [self layoutArrangedViews];
}

#pragma mark - Overridden methods

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
  [self layoutArrangedViews];
}

- (void)layoutMarginsDidChange {
  [super layoutMarginsDidChange];
  [self layoutArrangedViews];
}

// The view whose baseline stands for the stack's: the tallest one in a row, the last one in a column.
- (UIView *)viewForBaselineLayout {
  return [self arrangedViewForBaselineAtStart:NO];
}

- (UIView *)viewForFirstBaselineLayout {
  return [self arrangedViewForBaselineAtStart:YES];
}

- (UIView *)viewForLastBaselineLayout {
  return [self arrangedViewForBaselineAtStart:NO];
}

- (UIView *)arrangedViewForBaselineAtStart:(BOOL)first {
  NSArray *views = [self visibleArrangedViews];
  if (!views.count) return self;
  UIView *result = first ? views.firstObject : views.lastObject;
  if (self.axis == UILayoutConstraintAxisHorizontal) {
    CGFloat tallest = -1;
    for (UIView *view in views) {
      CGFloat height = MAX(view.intrinsicContentSize.height, CGRectGetHeight(view.bounds));
      if (height > tallest) { tallest = height; result = view; }
    }
  }
  return [result isKindOfClass:[OAStackView class]] ? [(OAStackView *)result arrangedViewForBaselineAtStart:first] : result;
}

#pragma mark - Adding and removing

- (void)addArrangedSubview:(UIView *)view {
  [self insertArrangedSubview:view atIndex:_arranged.count];
}

- (void)insertArrangedSubview:(UIView *)view atIndex:(NSUInteger)stackIndex {
  if (stackIndex > _arranged.count) {
    [NSException raise:NSInternalInconsistencyException
                format:@"index out of bounds for arranged subview: index = %lu expected to be less than or equal to %lu",
                       (unsigned long)stackIndex, (unsigned long)_arranged.count];
  }
  [self placeArrangedSubview:view atIndex:stackIndex];
  [self arrangedContentDidChange:YES];
}

/// Subview order (what is drawn on top) and arranged order are independent: a new view goes to the end of the
/// subviews, one that is already a subview keeps its place there.
- (void)placeArrangedSubview:(UIView *)view atIndex:(NSUInteger)stackIndex {
  view.translatesAutoresizingMaskIntoConstraints = NO;
  NSUInteger current = [_arranged indexOfObjectIdenticalTo:view];
  if (current != NSNotFound) {
    [_arranged removeObjectAtIndex:current];
  } else {
    if (view.superview != self) [self addSubview:view];
    [view addObserver:self forKeyPath:@"hidden" options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
              context:OAHiddenObservationContext];
  }
  [_arranged insertObject:view atIndex:MIN(stackIndex, _arranged.count)];
}

- (void)adoptArrangedSubviews:(NSArray *)views {
  for (UIView *view in views) [self placeArrangedSubview:view atIndex:_arranged.count];
  [self layoutArrangedViews];
}

- (void)removeArrangedSubview:(UIView *)view {
  [self forgetArrangedSubview:view mayChangeSubviews:YES];
}

- (void)forgetArrangedSubview:(UIView *)view mayChangeSubviews:(BOOL)mayChangeSubviews {
  if (!_arranged) return;
  NSUInteger index = [_arranged indexOfObjectIdenticalTo:view];
  if (index == NSNotFound) return;
  [self stopObservingView:view];
  [_arranged removeObjectAtIndex:index];
  [self arrangedContentDidChange:mayChangeSubviews];
}

- (void)willRemoveSubview:(UIView *)subview {
  [super willRemoveSubview:subview];
  if ([_constraintSet forgetGapView:subview]) {
    // The app is clearing `subviews`; adding a replacement in the middle of that is not safe.
    _constraintUpdatePending = YES;
    [self setNeedsLayout];
  }
  [self forgetArrangedSubview:subview mayChangeSubviews:NO];
}

#pragma mark - Hidden views

- (void)stopObservingView:(UIView *)view {
  [view removeObserver:self forKeyPath:@"hidden" context:OAHiddenObservationContext];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
  if (context != OAHiddenObservationContext) {
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    return;
  }
  BOOL isHidden = [[change objectForKey:NSKeyValueChangeNewKey] boolValue];
  BOOL wasHidden = [[change objectForKey:NSKeyValueChangeOldKey] boolValue];
  if (isHidden != wasHidden) [self arrangedContentDidChange:YES];
}

- (NSArray *)visibleArrangedViews {
  NSMutableArray *visible = [NSMutableArray arrayWithCapacity:_arranged.count];
  for (UIView *view in _arranged) if (!view.hidden) [visible addObject:view];
  return visible;
}

#pragma mark - Arranging

- (void)arrangedContentDidChange:(BOOL)mayChangeSubviews {
  if (self.uic_directLayoutActive) { [self uic_invalidateDirectLayout]; return; }
  [self updateArrangedConstraintsChangingSubviews:mayChangeSubviews];
  // intrinsicContentSize depends on whether any arranged view is visible (zero when empty). UIKit 6+ caches
  // content-size constraints from the last answer, so a stack that was empty keeps width/height pinned to 0
  // (at the stack's hugging/compression priorities) until told the answer changed. UIStackView does this itself.
  [self invalidateIntrinsicContentSize];
}

- (void)updateArrangedConstraints {
  [self updateArrangedConstraintsChangingSubviews:YES];
}

- (void)updateArrangedConstraintsChangingSubviews:(BOOL)mayChangeSubviews {
  if (!_constraintSet) return;   // a setter called from UIView's initializer
  _proportionRefreshes = 0;
  BOOL complete = [_constraintSet updateWithVisibleViews:[self visibleArrangedViews] mayChangeSubviews:mayChangeSubviews];
  _constraintUpdatePending = !complete;
  if (!complete) [self setNeedsLayout];
}

/// For changes that can also move the stack between the direct layout and the constraint implementation.
- (void)layoutArrangedViews {
  if (!_constraintSet) return;
  BOOL direct = [self uic_directLayoutEligible];
  self.uic_directEligibilityGeneration = [self uic_constraintGeneration];
  self.uic_directEligibilitySize = self.bounds.size;
  self.uic_directLayoutActive = direct;
  if (direct) {
    [_constraintSet removeAllConstraints];
    [self uic_invalidateDirectLayout];
  } else {
    [self updateArrangedConstraints];
  }
}

@end


#pragma mark - Runtime Injection

// Constructors are called after all classes have been loaded.
__attribute__((constructor)) static void OAStackViewPatchEntry(void) {

  if (objc_getClass("UIStackView")) {
    return;
  }

  if (objc_getClass("OAStackViewDisableForwardToUIStackViewSentinel")) {
    return;
  }

  // The toolchain facade installs the lazy iOS 5 Auto Layout bridge before
  // entering OAStackView's initializers. Registering the public class directly
  // under OAStackView bypassed that first-use bootstrap (the facade's allocator
  // redirects to UIStackView), so arranged subviews received missing UIView
  // layout selectors unless some unrelated constraint had initialized it first.
  // Standalone OAStackView users without the toolchain facade retain its base.
  Class base = objc_getClass("UICStackView") ?: OAStackView.class;
  Class class = objc_allocateClassPair(base, "UIStackView", 0);
  if (class) {
    objc_registerClassPair(class);
  }
}
