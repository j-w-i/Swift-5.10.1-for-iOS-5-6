// Just enough of UIKit to run the compositional-layout sources on a host without it.
// Geometry and layout attributes behave like UIKit's; views only store their state.
// StandInCollectionView reproduces the parts of PSTCollectionView the layout talks to.
#pragma once
#import <Foundation/Foundation.h>
#include <float.h>
#include <math.h>

#ifndef NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_BEGIN _Pragma("clang assume_nonnull begin")
#define NS_ASSUME_NONNULL_END _Pragma("clang assume_nonnull end")
#endif
#ifndef NS_UNAVAILABLE
#define NS_UNAVAILABLE __attribute__((unavailable))
#endif
#ifndef NS_SWIFT_NAME
#define NS_SWIFT_NAME(x)
#endif
#define API_AVAILABLE(...)
#ifndef NS_OPTIONS
#define NS_OPTIONS(type, name) type name; enum : type
#endif
#define UIKIT_EXTERN extern
#define UIKIT_STATIC_INLINE static inline

#if !__APPLE__
// GNUstep Foundation declares CGFloat, CGPoint, CGSize, CGRect and CGAffineTransform.
// glibc uses __nonnull for something else.
#undef __nonnull
#define __nonnull _Nonnull
#define CGPointZero ((CGPoint){0, 0})
#define CGSizeZero ((CGSize){0, 0})
#define CGRectZero ((CGRect){{0, 0}, {0, 0}})
#define CGRectNull ((CGRect){{INFINITY, INFINITY}, {0, 0}})
static inline CGPoint CGPointMake(CGFloat x, CGFloat y) { return (CGPoint){x, y}; }
static inline CGSize CGSizeMake(CGFloat w, CGFloat h) { return (CGSize){w, h}; }
static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return (CGRect){{x, y}, {w, h}}; }
static inline CGFloat CGRectGetMinX(CGRect r) { return r.origin.x; }
static inline CGFloat CGRectGetMinY(CGRect r) { return r.origin.y; }
static inline CGFloat CGRectGetMaxX(CGRect r) { return r.origin.x + r.size.width; }
static inline CGFloat CGRectGetMaxY(CGRect r) { return r.origin.y + r.size.height; }
static inline CGFloat CGRectGetMidX(CGRect r) { return r.origin.x + r.size.width / 2; }
static inline CGFloat CGRectGetMidY(CGRect r) { return r.origin.y + r.size.height / 2; }
static inline CGFloat CGRectGetWidth(CGRect r) { return r.size.width; }
static inline CGFloat CGRectGetHeight(CGRect r) { return r.size.height; }
static inline bool CGRectIsEmpty(CGRect r) { return r.size.width <= 0 || r.size.height <= 0; }
static inline bool CGPointEqualToPoint(CGPoint a, CGPoint b) { return a.x == b.x && a.y == b.y; }
static inline bool CGSizeEqualToSize(CGSize a, CGSize b) { return a.width == b.width && a.height == b.height; }
static inline bool CGRectEqualToRect(CGRect a, CGRect b) { return CGPointEqualToPoint(a.origin, b.origin) && CGSizeEqualToSize(a.size, b.size); }
static inline CGRect CGRectOffset(CGRect r, CGFloat dx, CGFloat dy) { r.origin.x += dx; r.origin.y += dy; return r; }
static inline bool CGRectIntersectsRect(CGRect a, CGRect b) {
    return CGRectGetMinX(a) < CGRectGetMaxX(b) && CGRectGetMinX(b) < CGRectGetMaxX(a) && CGRectGetMinY(a) < CGRectGetMaxY(b) && CGRectGetMinY(b) < CGRectGetMaxY(a);
}
static inline bool CGRectContainsRect(CGRect a, CGRect b) {
    return CGRectGetMinX(a) <= CGRectGetMinX(b) && CGRectGetMinY(a) <= CGRectGetMinY(b) && CGRectGetMaxX(a) >= CGRectGetMaxX(b) && CGRectGetMaxY(a) >= CGRectGetMaxY(b);
}
static inline CGRect CGRectUnion(CGRect a, CGRect b) {
    CGFloat x = fmin(CGRectGetMinX(a), CGRectGetMinX(b)), y = fmin(CGRectGetMinY(a), CGRectGetMinY(b));
    return CGRectMake(x, y, fmax(CGRectGetMaxX(a), CGRectGetMaxX(b)) - x, fmax(CGRectGetMaxY(a), CGRectGetMaxY(b)) - y);
}
#define CGAffineTransformIdentity ((CGAffineTransform){1, 0, 0, 1, 0, 0})
static inline CGAffineTransform CGAffineTransformMakeScale(CGFloat x, CGFloat y) { return (CGAffineTransform){x, 0, 0, y, 0, 0}; }
#else
#import <CoreGraphics/CoreGraphics.h>
#endif
typedef struct { CGAffineTransform affine; } CATransform3D;

typedef struct UIEdgeInsets { CGFloat top, left, bottom, right; } UIEdgeInsets;
#define UIEdgeInsetsZero ((UIEdgeInsets){0, 0, 0, 0})
static inline UIEdgeInsets UIEdgeInsetsMake(CGFloat t, CGFloat l, CGFloat b, CGFloat r) { return (UIEdgeInsets){t, l, b, r}; }
static inline CGRect UIEdgeInsetsInsetRect(CGRect r, UIEdgeInsets i) {
    return CGRectMake(r.origin.x + i.left, r.origin.y + i.top, r.size.width - i.left - i.right, r.size.height - i.top - i.bottom);
}
typedef struct NSDirectionalEdgeInsets { CGFloat top, leading, bottom, trailing; } NSDirectionalEdgeInsets;
static inline NSDirectionalEdgeInsets NSDirectionalEdgeInsetsMake(CGFloat t, CGFloat l, CGFloat b, CGFloat r) { return (NSDirectionalEdgeInsets){t, l, b, r}; }

typedef NS_ENUM(NSInteger, UICollectionViewScrollDirection) { UICollectionViewScrollDirectionVertical, UICollectionViewScrollDirectionHorizontal };
typedef NS_ENUM(NSUInteger, UICollectionElementCategory) { UICollectionElementCategoryCell, UICollectionElementCategorySupplementaryView, UICollectionElementCategoryDecorationView };
enum { UIScrollViewContentInsetAdjustmentNever = 2 };
#define UIScrollViewDecelerationRateFast 0.99
#define UILayoutFittingCompressedSize CGSizeZero
enum { UILayoutPriorityRequired = 1000, UILayoutPriorityFittingSizeLevel = 50 };

NS_ASSUME_NONNULL_BEGIN
NSString *NSStringFromCGSize(CGSize size);
NSString *NSStringFromCGPoint(CGPoint point);
NSString *NSStringFromUIEdgeInsets(UIEdgeInsets insets);
NSString *NSStringFromDirectionalEdgeInsets(NSDirectionalEdgeInsets insets);
UIEdgeInsets UIEdgeInsetsFromString(NSString *string);

@interface NSIndexPath (UIKitStandIn)
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inSection:(NSInteger)section;
@property (nonatomic, readonly) NSInteger item, section;
@end
@interface NSValue (UIKitStandIn)
+ (NSValue *)valueWithCGPoint:(CGPoint)point;
+ (NSValue *)valueWithCGSize:(CGSize)size;
- (CGPoint)CGPointValue;
- (CGSize)CGSizeValue;
- (NSDirectionalEdgeInsets)directionalEdgeInsetsValue;
+ (NSValue *)valueWithDirectionalEdgeInsets:(NSDirectionalEdgeInsets)insets;
@end
@interface NSCoder (UIKitStandIn)
- (void)encodeUIEdgeInsets:(UIEdgeInsets)insets forKey:(NSString *)key;
- (UIEdgeInsets)decodeUIEdgeInsetsForKey:(NSString *)key;
- (void)encodeDirectionalEdgeInsets:(NSDirectionalEdgeInsets)insets forKey:(NSString *)key;
- (NSDirectionalEdgeInsets)decodeDirectionalEdgeInsetsForKey:(NSString *)key;
@end

@interface UIColor : NSObject
@property (class, nonatomic, readonly) UIColor *clearColor;
@end
@interface UINib : NSObject
@end
@interface UITraitCollection : NSObject
@end
@protocol UIDynamicItem <NSObject>
@property (nonatomic, readonly) CGRect bounds;
@end
@interface UIViewController : NSObject
@end

@interface CALayer : NSObject
@property (nonatomic) CGFloat zPosition;
@end

@interface UIView : NSObject
@property (nonatomic, readonly) CALayer *layer;
- (void)bringSubviewToFront:(UIView *)view;
- (instancetype)initWithFrame:(CGRect)frame;
@property (nonatomic) CGRect frame, bounds;
@property (nonatomic, weak, nullable) UIView *superview;
@property (nonatomic, readonly) NSMutableArray<UIView *> *subviews;
@property (nonatomic, nullable) UIColor *backgroundColor;
@property (nonatomic) BOOL clipsToBounds;
@property (nonatomic) UITraitCollection *traitCollection;
@property (nonatomic, readonly) UIEdgeInsets safeAreaInsets;
- (void)addSubview:(UIView *)view;
- (void)removeFromSuperview;
- (void)setNeedsLayout;
- (void)layoutIfNeeded;
- (CGSize)sizeThatFits:(CGSize)size;
- (NSArray *)constraints;
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size;
/// Declared only: views respond to it on iOS 8 and with the backports runtime.
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size withHorizontalFittingPriority:(float)horizontal verticalFittingPriority:(float)vertical;
@end
@interface UIPanGestureRecognizer : NSObject
@property (nonatomic) CGPoint standInTranslation;
- (CGPoint)translationInView:(nullable UIView *)view;
@end
@protocol UIScrollViewDelegate <NSObject>
@optional
- (void)scrollViewDidScroll:(id)scrollView;
@end
@interface UIScrollView : UIView
@property (nonatomic, weak, nullable) id<UIScrollViewDelegate> delegate;
@property (nonatomic) CGPoint contentOffset;
@property (nonatomic) CGSize contentSize;
@property (nonatomic) UIEdgeInsets contentInset;
@property (nonatomic, readonly) UIEdgeInsets adjustedContentInset;
@property (nonatomic) BOOL pagingEnabled, directionalLockEnabled, showsHorizontalScrollIndicator, showsVerticalScrollIndicator;
@property (nonatomic) CGFloat decelerationRate;
@property (nonatomic) NSInteger contentInsetAdjustmentBehavior;
@property (nonatomic, readonly) UIPanGestureRecognizer *panGestureRecognizer;
@end

@interface UICollectionViewLayoutAttributes : NSObject <NSCopying>
@property (nonatomic) CGRect frame;
@property (nonatomic) CGPoint center;
@property (nonatomic) CGSize size;
@property (nonatomic) CGFloat alpha;
@property (nonatomic) NSInteger zIndex;
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic) CGAffineTransform transform;
@property (nonatomic) CATransform3D transform3D;
@property (nonatomic) NSIndexPath *indexPath;
@property (nonatomic, readonly) UICollectionElementCategory representedElementCategory;
@property (nonatomic, readonly, nullable) NSString *representedElementKind;
+ (instancetype)layoutAttributesForCellWithIndexPath:(NSIndexPath *)indexPath;
+ (instancetype)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind withIndexPath:(NSIndexPath *)indexPath;
+ (instancetype)layoutAttributesForDecorationViewOfKind:(NSString *)kind withIndexPath:(NSIndexPath *)indexPath;
@end

@interface UICollectionReusableView : UIView
@property (nonatomic, copy, nullable) NSString *reuseIdentifier;
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes;
@end
@interface UICollectionViewCell : UICollectionReusableView
@property (nonatomic, readonly) UIView *contentView;
@end

@class UICollectionView;
@interface UICollectionViewLayout : NSObject
@property (nonatomic, assign, readonly, nullable) UICollectionView *collectionView;
- (void)setCollectionView:(nullable UICollectionView *)collectionView;
- (void)prepareLayout;
- (void)invalidateLayout;
- (CGSize)collectionViewContentSize;
- (nullable NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect;
- (nullable UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath;
- (nullable UICollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath;
- (nullable UICollectionViewLayoutAttributes *)layoutAttributesForDecorationViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath;
- (CGPoint)targetContentOffsetForProposedContentOffset:(CGPoint)offset withScrollingVelocity:(CGPoint)velocity;
- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)bounds;
@end

@protocol UICollectionViewDataSource <NSObject>
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section;
- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath;
@optional
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView;
- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath;
@end
@protocol UICollectionViewDelegate <UIScrollViewDelegate>
@optional
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath;
@end

/// Follows PSTCollectionView: the content size is read right after prepareLayout and
/// the attributes are asked for again whenever the bounds change.
@interface UICollectionView : UIScrollView
- (instancetype)initWithFrame:(CGRect)frame collectionViewLayout:(UICollectionViewLayout *)layout;
@property (nonatomic, nullable) UICollectionViewLayout *collectionViewLayout;
@property (nonatomic, weak, nullable) id<UICollectionViewDataSource> dataSource;
@property (nonatomic, weak, nullable) id<UICollectionViewDelegate> delegate;
@property (nonatomic, weak, nullable) id prefetchDataSource;
@property (nonatomic) BOOL prefetchingEnabled;
- (NSInteger)numberOfSections;
- (NSInteger)numberOfItemsInSection:(NSInteger)section;
- (void)registerClass:(Class)cellClass forCellWithReuseIdentifier:(NSString *)identifier;
- (void)registerNib:(UINib *)nib forCellWithReuseIdentifier:(NSString *)identifier;
- (void)registerClass:(Class)viewClass forSupplementaryViewOfKind:(NSString *)kind withReuseIdentifier:(NSString *)identifier;
- (void)registerNib:(UINib *)nib forSupplementaryViewOfKind:(NSString *)kind withReuseIdentifier:(NSString *)identifier;
- (id)dequeueReusableCellWithReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath;
- (id)dequeueReusableSupplementaryViewOfKind:(NSString *)kind withReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath;
/// Attributes displayed by the last layout pass.
@property (nonatomic, readonly) NSArray<UICollectionViewLayoutAttributes *> *displayedAttributes;
@property (nonatomic, readonly) NSInteger preparations, cellsCreated, nibRegistrations;
@end
NS_ASSUME_NONNULL_END

#ifndef MIN
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#endif
#ifndef MAX
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#endif
