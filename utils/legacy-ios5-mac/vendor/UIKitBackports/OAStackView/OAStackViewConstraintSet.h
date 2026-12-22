//
//  OAStackViewConstraintSet.h
//  OAStackView
//

#import <UIKit/UIKit.h>
#import "OAStackView.h"

/// The constraints a stack view generates for its visible arranged views.
///
/// Each update describes the wanted constraints and installs only the difference from the installed ones, so
/// appending, inserting, hiding or re-spacing a view leaves unrelated constraints (and the solver's rows) alone.
/// Constraints that the set did not create are never touched.
@interface OAStackViewConstraintSet : NSObject

/// `stackView` owns the set and must outlive it.
- (instancetype)initWithStackView:(OAStackView *)stackView;

/// Equal spacing and equal centering need one hidden gap view per pair of neighbours. When `mayChangeSubviews` is NO
/// (the stack is inside a subview removal) those are left alone; the result is NO if a later update has to fix them.
- (BOOL)updateWithVisibleViews:(NSArray<UIView *> *)views mayChangeSubviews:(BOOL)mayChangeSubviews;

/// Re-reads the intrinsic sizes that a proportional distribution depends on. Returns whether a proportion changed.
- (BOOL)refreshProportionsOfViews:(NSArray<UIView *> *)views;

- (void)removeAllConstraints;
- (BOOL)containsConstraint:(NSLayoutConstraint *)constraint;

/// Tells the set that `view` is leaving the stack. Returns YES if it was a gap view still in use, in which case every
/// constraint was removed and another update is needed.
- (BOOL)forgetGapView:(UIView *)view;

@end
