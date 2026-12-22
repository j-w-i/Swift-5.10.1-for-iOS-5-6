// Authored for the legacy iOS 5 toolchain; not part of the upstream backport.
#import <UIKit/UIKit.h>

@class IBPCollectionCompositionalLayoutSolver;
@class IBPCollectionViewOrthogonalScrollerSectionController;
@class IBPNSCollectionLayoutBoundarySupplementaryItem;
@class IBPNSCollectionLayoutItem;
@class IBPNSCollectionLayoutSection;

NS_ASSUME_NONNULL_BEGIN

static inline CGFloat IBPRectStart(CGRect rect, BOOL vertical) {
    return vertical ? CGRectGetMinY(rect) : CGRectGetMinX(rect);
}
static inline CGFloat IBPRectEnd(CGRect rect, BOOL vertical) {
    return vertical ? CGRectGetMaxY(rect) : CGRectGetMaxX(rect);
}

/// Everything the compositional layout computed for one section. Positions are along
/// the layout's scroll axis, in content coordinates.
@interface IBPCompositionalSectionRecord : NSObject

@property (nonatomic, readonly) NSInteger sectionIndex;
@property (nonatomic, readonly, nullable) IBPNSCollectionLayoutSection *section; // nil: the provider returned none
@property (nonatomic, readonly, nullable) IBPCollectionCompositionalLayoutSolver *solver;
@property (nonatomic, readonly) NSInteger itemCount;
@property (nonatomic, readonly) BOOL scrollsOrthogonally;
@property (nonatomic, readonly) BOOL hasEstimatedItems;

@property (nonatomic) CGFloat start;
@property (nonatomic) CGFloat contentStart;
@property (nonatomic) CGFloat contentEnd;
@property (nonatomic) CGFloat end;

@property (nonatomic, copy, nullable) NSArray<IBPNSCollectionLayoutBoundarySupplementaryItem *> *boundaryItems;
@property (nonatomic, copy) NSArray<UICollectionViewLayoutAttributes *> *boundaryAttributes; // parallel to boundaryItems
@property (nonatomic, copy) NSArray<UICollectionViewLayoutAttributes *> *decorationAttributes;

@property (nonatomic, nullable) IBPCollectionViewOrthogonalScrollerSectionController *scroller;
@property (nonatomic) BOOL showsBackground; // a decoration item was in the last queried rect
@property (nonatomic) CGFloat measuredScrollerExtent; // 0 until the embedded cells were measured

/// What visibleItemsInvalidationHandler left behind in the last layout pass.
@property (nonatomic, copy) NSArray<UICollectionViewLayoutAttributes *> *displayedAttributes;
@property (nonatomic) CGRect displayedBounds; // the bounds of that pass; null after a new layout

- (instancetype)initWithSectionIndex:(NSInteger)sectionIndex
                             section:(nullable IBPNSCollectionLayoutSection *)section
                              solver:(nullable IBPCollectionCompositionalLayoutSolver *)solver
                           itemCount:(NSInteger)itemCount
                            vertical:(BOOL)vertical;

/// Positions the section's groups from contentStart on; returns where the last one ends.
/// Item attributes follow from the group's position when they are asked for.
- (CGFloat)layoutGroups;
@property (nonatomic, readonly) NSInteger groupCount;
- (CGFloat)startOfGroup:(NSInteger)group;
- (NSInteger)indexOfGroupNearestTo:(CGFloat)position;

- (nullable IBPNSCollectionLayoutItem *)layoutItemForItem:(NSInteger)item;
- (nullable UICollectionViewLayoutAttributes *)attributesForItem:(NSInteger)item;
- (nullable NSArray<UICollectionViewLayoutAttributes *> *)supplementaryAttributesForItem:(NSInteger)item;
- (NSArray<UICollectionViewLayoutAttributes *> *)itemAttributesInRect:(CGRect)rect;
- (NSArray<UICollectionViewLayoutAttributes *> *)supplementaryAttributesInRect:(CGRect)rect;

/// Real sizes of elements with estimated dimensions; NULL or nil until measured. They
/// take effect with the next layoutGroups.
- (nullable const CGSize *)measuredSizeOfItem:(NSInteger)item;
- (void)setMeasuredSize:(CGSize)size ofItem:(NSInteger)item;
- (nullable NSValue *)measuredSizeOfBoundaryItem:(IBPNSCollectionLayoutBoundarySupplementaryItem *)boundaryItem;
- (void)setMeasuredSize:(CGSize)size ofBoundaryItem:(IBPNSCollectionLayoutBoundarySupplementaryItem *)boundaryItem;

/// Replaces each element by its counterpart in displayedAttributes, if it has one.
- (NSArray<UICollectionViewLayoutAttributes *> *)displayedElementsForElements:(NSArray<UICollectionViewLayoutAttributes *> *)elements;

@end

NS_ASSUME_NONNULL_END
