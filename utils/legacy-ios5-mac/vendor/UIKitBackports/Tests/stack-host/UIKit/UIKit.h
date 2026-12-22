// Minimal UIKit stand-in: enough to run the OAStackView sources on a Linux host (GNUstep Foundation). It keeps the
// view hierarchy and the installed constraints, and HostLayout() solves them with the vendored CassowaryC.
// It is not UIKit: expected values in the tests come from UIStackView's documentation, never from this file.
#pragma once
#import <Foundation/Foundation.h>
#include <float.h>
#include <math.h>

#define IBInspectable
#define NS_ENUM_AVAILABLE_IOS(version)
#define NS_DESIGNATED_INITIALIZER
#ifndef NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_END
#endif

static inline CGSize CGSizeMake(CGFloat w, CGFloat h) { return (CGSize){ w, h }; }
static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return (CGRect){ { x, y }, { w, h } }; }
static inline CGFloat CGRectGetWidth(CGRect r) { return r.size.width; }
static inline CGFloat CGRectGetHeight(CGRect r) { return r.size.height; }
static inline BOOL CGSizeEqualToSize(CGSize a, CGSize b) { return a.width == b.width && a.height == b.height; }
static inline BOOL CGRectEqualToRect(CGRect a, CGRect b) {
  return a.origin.x == b.origin.x && a.origin.y == b.origin.y && CGSizeEqualToSize(a.size, b.size);
}
static const CGSize CGSizeZero = { 0, 0 };
static const CGRect CGRectZero = { { 0, 0 }, { 0, 0 } };

typedef struct { CGFloat top, left, bottom, right; } UIEdgeInsets;
static const UIEdgeInsets UIEdgeInsetsZero = { 0, 0, 0, 0 };
static inline UIEdgeInsets UIEdgeInsetsMake(CGFloat t, CGFloat l, CGFloat b, CGFloat r) { return (UIEdgeInsets){ t, l, b, r }; }

typedef float UILayoutPriority;
typedef NS_ENUM(NSInteger, UILayoutConstraintAxis) { UILayoutConstraintAxisHorizontal = 0, UILayoutConstraintAxisVertical = 1 };
typedef NS_ENUM(NSInteger, UIUserInterfaceLayoutDirection) {
  UIUserInterfaceLayoutDirectionLeftToRight, UIUserInterfaceLayoutDirectionRightToLeft
};
typedef NS_ENUM(NSInteger, NSLayoutRelation) {
  NSLayoutRelationLessThanOrEqual = -1, NSLayoutRelationEqual = 0, NSLayoutRelationGreaterThanOrEqual = 1
};
typedef NS_ENUM(NSInteger, NSLayoutAttribute) {
  NSLayoutAttributeNotAnAttribute = 0, NSLayoutAttributeLeft, NSLayoutAttributeRight, NSLayoutAttributeTop,
  NSLayoutAttributeBottom, NSLayoutAttributeLeading, NSLayoutAttributeTrailing, NSLayoutAttributeWidth,
  NSLayoutAttributeHeight, NSLayoutAttributeCenterX, NSLayoutAttributeCenterY, NSLayoutAttributeLastBaseline,
  NSLayoutAttributeBaseline = NSLayoutAttributeLastBaseline, NSLayoutAttributeFirstBaseline
};

@class UIColor, UITraitCollection;
@interface CATransformLayer : NSObject
- (void)setOpaque:(BOOL)opaque;
@end

@interface NSLayoutConstraint : NSObject
+ (instancetype)constraintWithItem:(id)first attribute:(NSLayoutAttribute)a relatedBy:(NSLayoutRelation)relation toItem:(id)second
                         attribute:(NSLayoutAttribute)b multiplier:(CGFloat)multiplier constant:(CGFloat)constant;
+ (NSArray *)constraintsWithVisualFormat:(NSString *)format options:(NSUInteger)options metrics:(NSDictionary *)metrics
                                   views:(NSDictionary *)views;
@property(nonatomic, readonly, weak) id firstItem, secondItem;
@property(nonatomic, readonly) NSLayoutAttribute firstAttribute, secondAttribute;
@property(nonatomic, readonly) NSLayoutRelation relation;
@property(nonatomic, readonly) CGFloat multiplier;
@property(nonatomic) CGFloat constant;
@property(nonatomic) UILayoutPriority priority;
@property(nonatomic, copy) NSString *identifier;
@end
NSDictionary *HostVariableBindings(NSString *names, id first, ...);
#define NSDictionaryOfVariableBindings(...) HostVariableBindings(@"" #__VA_ARGS__, __VA_ARGS__, nil)

@interface UIView : NSObject <NSCoding>
- (instancetype)initWithFrame:(CGRect)frame;
- (instancetype)initWithCoder:(NSCoder *)coder;
@property(nonatomic) CGRect frame;
@property(nonatomic) CGRect bounds;
@property(nonatomic, getter=isHidden) BOOL hidden;
@property(nonatomic, getter=isOpaque) BOOL opaque;
@property(nonatomic) BOOL userInteractionEnabled, clipsToBounds, translatesAutoresizingMaskIntoConstraints;
@property(nonatomic, strong) UIColor *backgroundColor;
@property(nonatomic, readonly) UIView *superview;
@property(nonatomic, readonly, copy) NSArray *subviews;
@property(nonatomic, readonly) NSArray *constraints;
@property(nonatomic) UIEdgeInsets layoutMargins;
- (void)addSubview:(UIView *)view;
- (void)insertSubview:(UIView *)view atIndex:(NSInteger)index;
- (void)bringSubviewToFront:(UIView *)view;
- (void)removeFromSuperview;
- (void)didAddSubview:(UIView *)view;
- (void)willRemoveSubview:(UIView *)view;
- (void)addConstraint:(NSLayoutConstraint *)constraint;
- (void)addConstraints:(NSArray *)constraints;
- (void)removeConstraint:(NSLayoutConstraint *)constraint;
- (void)removeConstraints:(NSArray *)constraints;
- (void)updateConstraints;
- (CGSize)intrinsicContentSize;
- (void)invalidateIntrinsicContentSize;
- (float)contentHuggingPriorityForAxis:(UILayoutConstraintAxis)axis;
- (float)contentCompressionResistancePriorityForAxis:(UILayoutConstraintAxis)axis;
- (void)setContentHuggingPriority:(float)priority forAxis:(UILayoutConstraintAxis)axis;
- (void)setContentCompressionResistancePriority:(float)priority forAxis:(UILayoutConstraintAxis)axis;
- (CGSize)sizeThatFits:(CGSize)size;
- (void)setNeedsLayout;
- (void)layoutIfNeeded;
- (void)layoutSubviews;
- (void)layoutMarginsDidChange;
- (void)traitCollectionDidChange:(UITraitCollection *)previous;
@end

@interface UIDevice : NSObject
+ (UIDevice *)currentDevice;
@property(nonatomic, copy) NSString *systemVersion;
@end
@interface UIApplication : NSObject
+ (UIApplication *)sharedApplication;
@property(nonatomic) UIUserInterfaceLayoutDirection userInterfaceLayoutDirection;
@end

/// Counts addConstraint(s): and removeConstraint(s): work since the start of the process.
extern NSUInteger HostConstraintsAdded, HostConstraintsRemoved;
/// Runs layoutSubviews over the tree, then solves it with `root` at its current frame and writes every frame.
/// Returns NO if two required constraints contradict each other.
BOOL HostLayout(UIView *root);
/// The smallest size the constraints allow, like systemLayoutSizeFittingSize:UILayoutFittingCompressedSize.
CGSize HostFittingSize(UIView *root);
CGSize HostFittingSizeForTarget(UIView *root, CGSize target);   // the target pulls at the fitting level (50)
