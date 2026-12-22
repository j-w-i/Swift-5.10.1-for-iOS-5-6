// Lets the compositional-layout sources run on the vendored PSTCollectionView: the collection
// names map to PST as the runtime overlay does for the device build, and the UIKit stand-in of
// PSTCollectionView's own host tests gets the few members only this layout uses.
#pragma once
#import <UIKit/UIKit.h>

#define API_AVAILABLE(...)
#define UIKIT_EXTERN extern
#define UIKIT_STATIC_INLINE static inline
#ifndef NS_UNAVAILABLE
#define NS_UNAVAILABLE __attribute__((unavailable))
#endif
#ifndef NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_BEGIN _Pragma("clang assume_nonnull begin")
#define NS_ASSUME_NONNULL_END _Pragma("clang assume_nonnull end")
#endif
#ifndef NS_SWIFT_NAME
#define NS_SWIFT_NAME(x)
#endif
#undef __nonnull // glibc uses it for something else
#define __nonnull _Nonnull

#define UICollectionView PSTCollectionView
#define UICollectionViewCell PSTCollectionViewCell
#define UICollectionReusableView PSTCollectionReusableView
#define UICollectionViewLayout PSTCollectionViewLayout
#define UICollectionViewLayoutAttributes PSTCollectionViewLayoutAttributes
#define UICollectionViewDataSource PSTCollectionViewDataSource
#define UICollectionViewDelegate PSTCollectionViewDelegate
#define UICollectionViewScrollDirection PSTCollectionViewScrollDirection
#define UICollectionViewScrollDirectionVertical PSTCollectionViewScrollDirectionVertical
#define UICollectionViewScrollDirectionHorizontal PSTCollectionViewScrollDirectionHorizontal
#define UICollectionElementCategory PSTCollectionViewItemType
#define UICollectionElementCategoryCell PSTCollectionViewItemTypeCell
#define UICollectionElementCategorySupplementaryView PSTCollectionViewItemTypeSupplementaryView
#define UICollectionElementCategoryDecorationView PSTCollectionViewItemTypeDecorationView
#define UIScrollViewDecelerationRateFast 0.99
enum { UIScrollViewContentInsetAdjustmentNever = 2 };
enum { UILayoutPriorityRequired = 1000, UILayoutPriorityFittingSizeLevel = 50 };

typedef struct NSDirectionalEdgeInsets { CGFloat top, leading, bottom, trailing; } NSDirectionalEdgeInsets;
static inline NSDirectionalEdgeInsets NSDirectionalEdgeInsetsMake(CGFloat t, CGFloat l, CGFloat b, CGFloat r) { return (NSDirectionalEdgeInsets){t, l, b, r}; }
static inline BOOL CGRectContainsRect(CGRect a, CGRect b) {
    return CGRectGetMinX(a) <= CGRectGetMinX(b) && CGRectGetMinY(a) <= CGRectGetMinY(b) && CGRectGetMaxX(a) >= CGRectGetMaxX(b) && CGRectGetMaxY(a) >= CGRectGetMaxY(b);
}
NSString *NSStringFromCGPoint(CGPoint point);
NSString *NSStringFromDirectionalEdgeInsets(NSDirectionalEdgeInsets insets);

@interface UIColor : NSObject
@property (class, nonatomic, readonly) UIColor *clearColor;
@end
@interface UITraitCollection : NSObject
@end
@protocol UIDynamicItem <NSObject>
@property (nonatomic, readonly) CGRect bounds;
@end
@interface UIPanGestureRecognizer : NSObject
- (CGPoint)translationInView:(UIView *)view;
@end
@interface UIView (PSTIntegration)
@property (nonatomic) UIColor *backgroundColor;
@property (nonatomic) BOOL clipsToBounds;
@property (nonatomic, readonly) UITraitCollection *traitCollection;
@property (nonatomic, readonly) UIEdgeInsets safeAreaInsets;
@property (nonatomic, readonly) NSArray *constraints;
- (CGSize)sizeThatFits:(CGSize)size;
/// Declared only, as in UIKitStandIn.
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size;
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size withHorizontalFittingPriority:(float)horizontal verticalFittingPriority:(float)vertical;
@end
@interface UIScrollView (PSTIntegration)
@property (nonatomic) BOOL pagingEnabled, directionalLockEnabled, showsHorizontalScrollIndicator, showsVerticalScrollIndicator;
@property (nonatomic) CGFloat decelerationRate;
@property (nonatomic) NSInteger contentInsetAdjustmentBehavior;
@property (nonatomic, readonly) UIEdgeInsets adjustedContentInset;
@property (nonatomic, readonly) UIPanGestureRecognizer *panGestureRecognizer;
@end
@interface NSValue (PSTIntegration)
+ (NSValue *)valueWithCGPoint:(CGPoint)point;
- (CGPoint)CGPointValue;
@end

#import "PSTCollectionView.h"
