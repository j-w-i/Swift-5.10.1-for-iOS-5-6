//
//  PSTCollectionViewLayout.m
//  PSPDFKit
//
//  Copyright (c) 2012-2013 Peter Steinberger. All rights reserved.
//

#import "PSTCollectionView.h"
#import "PSTCollectionViewItemKey.h"
#import "PSTCollectionViewData.h"
#import "PSTCollectionViewStats.h"
#import "PSTCollectionViewUpdate.h"

#import <objc/runtime.h>

@interface PSTCollectionView ()
- (PSTCollectionViewUpdate *)currentUpdate;
- (NSDictionary *)visibleViewsDict;
- (PSTCollectionViewData *)collectionViewData;
- (void)pstInvalidateData;
@end

@interface PSTCollectionReusableView ()
- (void)setIndexPath:(NSIndexPath *)indexPath;
@end

@interface PSTCollectionViewLayoutAttributes () {
    struct {
        unsigned int isCellKind:1;
        unsigned int isDecorationView:1;
        unsigned int isHidden:1;
    }_layoutFlags;
    char filler[20]; // [HACK] Our class needs to be larger than Apple's class for the superclass change to work.
}
@property (nonatomic) PSTCollectionViewItemType elementCategory;
@property (nonatomic, copy) NSString *elementKind;
@end

@implementation PSTCollectionViewLayoutAttributes
@synthesize frame = _frame;

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Static

+ (instancetype)layoutAttributesForCellWithIndexPath:(NSIndexPath *)indexPath {
    PSTCollectionViewStatsCountersStorage[PSTStatAttributesComputed]++;
    PSTCollectionViewLayoutAttributes *attributes = [self new];
    attributes.elementKind = PSTCollectionElementKindCell;
    attributes.elementCategory = PSTCollectionViewItemTypeCell;
    attributes.indexPath = indexPath;
    return attributes;
}

+ (instancetype)layoutAttributesForSupplementaryViewOfKind:(NSString *)elementKind withIndexPath:(NSIndexPath *)indexPath {
    PSTCollectionViewStatsCountersStorage[PSTStatAttributesComputed]++;
    PSTCollectionViewLayoutAttributes *attributes = [self new];
    attributes.elementCategory = PSTCollectionViewItemTypeSupplementaryView;
    attributes.elementKind = elementKind;
    attributes.indexPath = indexPath;
    return attributes;
}

+ (instancetype)layoutAttributesForDecorationViewOfKind:(NSString *)elementKind withIndexPath:(NSIndexPath *)indexPath {
    PSTCollectionViewStatsCountersStorage[PSTStatAttributesComputed]++;
    PSTCollectionViewLayoutAttributes *attributes = [self new];
    attributes.elementCategory = PSTCollectionViewItemTypeDecorationView;
    attributes.elementKind = elementKind;
    attributes.indexPath = indexPath;
    return attributes;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSObject

- (id)init {
    if ((self = [super init])) {
        _alpha = 1.f;
        _transform3D = CATransform3DIdentity;
    }
    return self;
}

- (NSUInteger)hash {
    return ([_elementKind hash] * 31) + [_indexPath hash];
}

- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if ([other isKindOfClass:self.class]) {
        PSTCollectionViewLayoutAttributes *otherLayoutAttributes = (PSTCollectionViewLayoutAttributes *)other;
        if (_elementCategory == otherLayoutAttributes.elementCategory && [_elementKind isEqual:otherLayoutAttributes.elementKind] && [_indexPath isEqual:otherLayoutAttributes.indexPath]) {
            return CGSizeEqualToSize(_size, otherLayoutAttributes.size) &&
                CGPointEqualToPoint(_center, otherLayoutAttributes.center) &&
                CATransform3DEqualToTransform(_transform3D, otherLayoutAttributes.transform3D) &&
                _alpha == otherLayoutAttributes.alpha && _zIndex == otherLayoutAttributes.zIndex &&
                self.isHidden == otherLayoutAttributes.isHidden;
        }
    }
    return NO;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p frame:%@ indexPath:%@ elementKind:%@>", NSStringFromClass(self.class), self, NSStringFromCGRect(self.frame), self.indexPath, self.elementKind];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Public

- (PSTCollectionViewItemType)representedElementCategory {
    return _elementCategory;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Private

- (NSString *)representedElementKind {
    return self.isCell ? nil : self.elementKind;
}

- (BOOL)isDecorationView {
    return self.representedElementCategory == PSTCollectionViewItemTypeDecorationView;
}

- (BOOL)isSupplementaryView {
    return self.representedElementCategory == PSTCollectionViewItemTypeSupplementaryView;
}

- (BOOL)isCell {
    return self.representedElementCategory == PSTCollectionViewItemTypeCell;
}

- (void) updateFrame {
    _frame = (CGRect){{_center.x - _size.width / 2, _center.y - _size.height / 2}, _size};
}

- (void)setSize:(CGSize)size {
    _size = size;
    [self updateFrame];
}

- (CGRect)bounds {
    return (CGRect){CGPointZero, _size};
}

- (void)setBounds:(CGRect)bounds {
    self.size = bounds.size;
}

- (void)setCenter:(CGPoint)center {
    _center = center;
    [self updateFrame];
}

- (CGAffineTransform)transform {
    return CATransform3DIsAffine(_transform3D) ? CATransform3DGetAffineTransform(_transform3D) : CGAffineTransformIdentity;
}

- (void)setTransform:(CGAffineTransform)transform {
    self.transform3D = CATransform3DMakeAffineTransform(transform);
}

- (CGRect)frame {
    if (CATransform3DIsIdentity(_transform3D)) return _frame;
    // UIKit stores size/center independently of the transform; frame is the
    // transformed bounding box. Restrict this path to affine transforms until
    // perspective projection semantics have been independently verified.
    if (CATransform3DIsAffine(_transform3D)) {
        CGRect local = CGRectMake(-_size.width / 2, -_size.height / 2, _size.width, _size.height);
        CGRect transformed = CGRectApplyAffineTransform(local, CATransform3DGetAffineTransform(_transform3D));
        return CGRectOffset(transformed, _center.x, _center.y);
    }
    return _frame;
}

- (void)setFrame:(CGRect)frame {
    _frame = frame;
    _size = _frame.size;
    _center = (CGPoint){CGRectGetMidX(_frame), CGRectGetMidY(_frame)};
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSCopying

- (id)copyWithZone:(NSZone *)zone {
    PSTCollectionViewLayoutAttributes *layoutAttributes = [self.class new];
    // Copy stored base state once: setter chains recompute frame three times
    // and transformed frame is derived, not the geometry we need to preserve.
    // Allocate the dynamic class so subclass copyWithZone: overrides can extend it.
    layoutAttributes->_indexPath = [_indexPath copy];
    layoutAttributes->_elementKind = [_elementKind copy];
    layoutAttributes->_elementCategory = _elementCategory;
    layoutAttributes->_frame = _frame;
    layoutAttributes->_center = _center;
    layoutAttributes->_size = _size;
    layoutAttributes->_transform3D = _transform3D;
    layoutAttributes->_alpha = _alpha;
    layoutAttributes->_zIndex = _zIndex;
    layoutAttributes->_layoutFlags = _layoutFlags;
    layoutAttributes->_hidden = _hidden;
    return layoutAttributes;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - PSTCollection/UICollection interoperability

- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    NSMethodSignature *signature = [super methodSignatureForSelector:selector];
    if (!signature) {
        NSString *selString = NSStringFromSelector(selector);
        if ([selString hasPrefix:@"_"]) {
            SEL cleanedSelector = NSSelectorFromString([selString substringFromIndex:1]);
            signature = [super methodSignatureForSelector:cleanedSelector];
        }
    }
    return signature;
}

- (void)forwardInvocation:(NSInvocation *)invocation {
    NSString *selString = NSStringFromSelector([invocation selector]);
    if ([selString hasPrefix:@"_"]) {
        SEL cleanedSelector = NSSelectorFromString([selString substringFromIndex:1]);
        if ([self respondsToSelector:cleanedSelector]) {
            invocation.selector = cleanedSelector;
            [invocation invokeWithTarget:self];
        }
    }else {
        [super forwardInvocation:invocation];
    }
}

@end


@interface PSTCollectionViewLayout () {
    __unsafe_unretained PSTCollectionView *_collectionView;
    CGSize _collectionViewBoundsSize;
    NSMutableDictionary *_initialAnimationLayoutAttributesDict;
    NSMutableDictionary *_finalAnimationLayoutAttributesDict;
    NSMutableDictionary *_decorationViewClassDict;
    NSMutableDictionary *_decorationViewNibDict;
    NSMutableDictionary *_decorationViewExternalObjectsTables;
    char filler[200]; // [HACK] Our class needs to be larger than Apple's class for the superclass change to work.
}
@property (nonatomic, unsafe_unretained) PSTCollectionView *collectionView;
@property (nonatomic, copy, readonly) NSDictionary *decorationViewClassDict;
@property (nonatomic, copy, readonly) NSDictionary *decorationViewNibDict;
@property (nonatomic, copy, readonly) NSDictionary *decorationViewExternalObjectsTables;
@end

@implementation PSTCollectionViewLayout
///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSObject

- (id)init {
    if ((self = [super init])) {
        _decorationViewClassDict = [NSMutableDictionary new];
        _decorationViewNibDict = [NSMutableDictionary new];
        _decorationViewExternalObjectsTables = [NSMutableDictionary new];
        _initialAnimationLayoutAttributesDict = [NSMutableDictionary new];
        _finalAnimationLayoutAttributesDict = [NSMutableDictionary new];
    }
    return self;
}

- (void)awakeFromNib {
    [super awakeFromNib];
}

- (void)setCollectionView:(PSTCollectionView *)collectionView {
    if (collectionView != _collectionView) {
        _collectionView = collectionView;
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Invalidating the Layout

- (void)invalidateLayout {
    [_collectionView pstInvalidateData];
    [_collectionView setNeedsLayout];
}

- (void)invalidateLayoutWithContext:(PSTCollectionViewLayoutInvalidationContext *)context {
    NSParameterAssert(context);
    if (context.invalidateEverything || context.invalidateDataSourceCounts) {
        [_collectionView pstInvalidateData];
    } else if (context.invalidatedItemIndexPaths.count || context.invalidatedSupplementaryIndexPaths.count || context.invalidatedDecorationIndexPaths.count) {
        [[_collectionView collectionViewData] invalidateItemAttributesPreservingContentSize];
    } else {
        [[_collectionView collectionViewData] invalidateLayoutPreservingItemCounts];
    }
    // UIKit applies explicit deltas synchronously; the next preparation supplies the authoritative content size.
    CGSize sizeDelta = context.contentSizeAdjustment;
    if (!CGSizeEqualToSize(sizeDelta, CGSizeZero)) {
        CGSize size = _collectionView.contentSize;
        _collectionView.contentSize = CGSizeMake(size.width + sizeDelta.width, size.height + sizeDelta.height);
    }
    CGPoint offsetDelta = context.contentOffsetAdjustment;
    if (!CGPointEqualToPoint(offsetDelta, CGPointZero)) {
        CGPoint offset = _collectionView.contentOffset;
        _collectionView.contentOffset = CGPointMake(offset.x + offsetDelta.x, offset.y + offsetDelta.y);
    }
    [_collectionView setNeedsLayout];
}

+ (Class)invalidationContextClass { return [PSTCollectionViewLayoutInvalidationContext class]; }

- (PSTCollectionViewLayoutInvalidationContext *)invalidationContextForPreferredLayoutAttributes:(PSTCollectionViewLayoutAttributes *)preferredAttributes withOriginalAttributes:(PSTCollectionViewLayoutAttributes *)originalAttributes {
    return [[[[self class] invalidationContextClass] alloc] init];
}

- (BOOL)shouldInvalidateLayoutForPreferredLayoutAttributes:(PSTCollectionViewLayoutAttributes *)preferredAttributes withOriginalAttributes:(PSTCollectionViewLayoutAttributes *)originalAttributes {
    return NO;
}

- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)newBounds {
    // not sure about his..
    if ((self.collectionView.bounds.size.width != newBounds.size.width) || (self.collectionView.bounds.size.height != newBounds.size.height)) {
        return YES;
    }
    return NO;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Providing Layout Attributes

+ (Class)layoutAttributesClass {
    return PSTCollectionViewLayoutAttributes.class;
}

- (void)prepareLayout {
}

- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect {
    return nil;
}

- (PSTCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
    return nil;
}

- (PSTCollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath {
    return nil;
}

- (PSTCollectionViewLayoutAttributes *)layoutAttributesForDecorationViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath {
    return nil;
}

// return a point at which to rest after scrolling - for layouts that want snap-to-point scrolling behavior
- (CGPoint)targetContentOffsetForProposedContentOffset:(CGPoint)proposedContentOffset withScrollingVelocity:(CGPoint)velocity {
    return proposedContentOffset;
}

- (CGPoint)targetContentOffsetForProposedContentOffset:(CGPoint)proposedContentOffset {
    return proposedContentOffset;
}

- (CGSize)collectionViewContentSize {
    return CGSizeZero;
}

- (UIUserInterfaceLayoutDirection)developmentLayoutDirection {
    NSString *language = [[NSBundle mainBundle] developmentLocalization];
    return language && [NSLocale characterDirectionForLanguage:language] == NSLocaleLanguageDirectionRightToLeft ?
        UIUserInterfaceLayoutDirectionRightToLeft : UIUserInterfaceLayoutDirectionLeftToRight;
}

- (BOOL)flipsHorizontallyInOppositeLayoutDirection {
    return NO;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Responding to Collection View Updates

- (void)prepareForCollectionViewUpdates:(NSArray *)updateItems {
    PSTCollectionViewUpdate *update = [_collectionView currentUpdate];

    // Views that stay start from where they are now, under their new index path; the others fade out in place.
    for (PSTCollectionReusableView *view in [[_collectionView visibleViewsDict] objectEnumerator]) {
        PSTCollectionViewLayoutAttributes *attributes = [view.layoutAttributes copy];
        if (!attributes) continue;
        NSIndexPath *indexPath = attributes.indexPath, *newIndexPath = indexPath;
        if (attributes.isCell) {
            newIndexPath = [update indexPathAfterUpdateForItemAtIndexPath:indexPath];
        } else if (attributes.isSupplementaryView && indexPath.section < update.modelBefore.numberOfSections) {
            NSInteger section = [update sectionAfterUpdateForSection:indexPath.section];
            if (section == NSNotFound) newIndexPath = nil;
            else if (section != indexPath.section) newIndexPath = [NSIndexPath indexPathForRow:indexPath.row inSection:section];
        }
        if (newIndexPath) {
            attributes.indexPath = newIndexPath;
            [_initialAnimationLayoutAttributesDict setObject:attributes forKey:[PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:attributes]];
        } else {
            attributes.alpha = 0;
            [_finalAnimationLayoutAttributesDict setObject:attributes forKey:[PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:attributes]];
        }
    }
}

- (void)finalizeCollectionViewUpdates {
    [_initialAnimationLayoutAttributesDict removeAllObjects];
    [_finalAnimationLayoutAttributesDict removeAllObjects];
}

static PSTCollectionViewItemKey *PSTElementKey(PSTCollectionViewItemType type, NSString *kind, NSIndexPath *indexPath) {
    PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey new];
    key.type = type;
    key.identifier = kind;
    key.indexPath = indexPath;
    return key;
}

- (PSTCollectionViewLayoutAttributes *)initialLayoutAttributesForAppearingItemAtIndexPath:(NSIndexPath *)itemIndexPath {
    PSTCollectionViewLayoutAttributes *attributes = [_initialAnimationLayoutAttributesDict objectForKey:[PSTCollectionViewItemKey collectionItemKeyForCellWithIndexPath:itemIndexPath]];
    if (attributes) return attributes;
    // Inserted items fade in where they will be. Subclasses adjust what super returns, so it must not be nil here.
    PSTCollectionViewUpdate *update = [_collectionView currentUpdate];
    if (update && ![update indexPathBeforeUpdateForItemAtIndexPath:itemIndexPath]) {
        attributes = [[self layoutAttributesForItemAtIndexPath:itemIndexPath] copy];
        attributes.alpha = 0;
    }
    return attributes;
}

- (PSTCollectionViewLayoutAttributes *)finalLayoutAttributesForDisappearingItemAtIndexPath:(NSIndexPath *)itemIndexPath {
    return [_finalAnimationLayoutAttributesDict objectForKey:[PSTCollectionViewItemKey collectionItemKeyForCellWithIndexPath:itemIndexPath]];
}

- (PSTCollectionViewLayoutAttributes *)initialLayoutAttributesForAppearingSupplementaryElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)elementIndexPath {
    return [_initialAnimationLayoutAttributesDict objectForKey:PSTElementKey(PSTCollectionViewItemTypeSupplementaryView, elementKind, elementIndexPath)];
}

- (PSTCollectionViewLayoutAttributes *)finalLayoutAttributesForDisappearingSupplementaryElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)elementIndexPath {
    return [_finalAnimationLayoutAttributesDict objectForKey:PSTElementKey(PSTCollectionViewItemTypeSupplementaryView, elementKind, elementIndexPath)];
}

- (PSTCollectionViewLayoutAttributes *)initialLayoutAttributesForAppearingDecorationElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)decorationIndexPath {
    return [_initialAnimationLayoutAttributesDict objectForKey:PSTElementKey(PSTCollectionViewItemTypeDecorationView, elementKind, decorationIndexPath)];
}

- (PSTCollectionViewLayoutAttributes *)finalLayoutAttributesForDisappearingDecorationElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)decorationIndexPath {
    return [_finalAnimationLayoutAttributesDict objectForKey:PSTElementKey(PSTCollectionViewItemTypeDecorationView, elementKind, decorationIndexPath)];
}

// Pre-release names of the two methods above; kept for layouts written against the original PSTCollectionView.
- (PSTCollectionViewLayoutAttributes *)initialLayoutAttributesForInsertedSupplementaryElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)elementIndexPath {
    return [self initialLayoutAttributesForAppearingSupplementaryElementOfKind:elementKind atIndexPath:elementIndexPath];
}

- (PSTCollectionViewLayoutAttributes *)finalLayoutAttributesForDeletedSupplementaryElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)elementIndexPath {
    return [self finalLayoutAttributesForDisappearingSupplementaryElementOfKind:elementKind atIndexPath:elementIndexPath];
}

- (void)prepareForTransitionToLayout:(PSTCollectionViewLayout *)newLayout {}

- (void)prepareForTransitionFromLayout:(PSTCollectionViewLayout *)oldLayout {}

- (void)finalizeLayoutTransition {}

- (void)prepareForAnimatedBoundsChange:(CGRect)oldBounds {}

- (void)finalizeAnimatedBoundsChange {}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Registering Decoration Views

- (void)registerClass:(Class)viewClass forDecorationViewOfKind:(NSString *)kind {
    [_decorationViewClassDict setObject:viewClass forKey:kind];
}

- (void)registerNib:(UINib *)nib forDecorationViewOfKind:(NSString *)kind {
    [_decorationViewNibDict setObject:nib forKey:kind];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Private

- (void)setCollectionViewBoundsSize:(CGSize)size {
    _collectionViewBoundsSize = size;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSCoding

- (id)initWithCoder:(NSCoder *)coder {
    if ((self = [self init])) {
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - PSTCollection/UICollection interoperability

#ifdef kPSUIInteroperabilityEnabled
#import <objc/runtime.h>
#import <objc/message.h>
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    NSMethodSignature *sig = [super methodSignatureForSelector:selector];
    if(!sig) {
        NSString *selString = NSStringFromSelector(selector);
        if ([selString hasPrefix:@"_"]) {
            SEL cleanedSelector = NSSelectorFromString([selString substringFromIndex:1]);
            sig = [super methodSignatureForSelector:cleanedSelector];
        }
    }
    return sig;
}

- (void)forwardInvocation:(NSInvocation *)inv {
    NSString *selString = NSStringFromSelector([inv selector]);
    if ([selString hasPrefix:@"_"]) {
        SEL cleanedSelector = NSSelectorFromString([selString substringFromIndex:1]);
        if ([self respondsToSelector:cleanedSelector]) {
            // dynamically add method for faster resolving
            Method newMethod = class_getInstanceMethod(self.class, [inv selector]);
            IMP underscoreIMP = imp_implementationWithBlock(^(id _self) {
                return objc_msgSend(_self, cleanedSelector);
            });
            class_addMethod(self.class, [inv selector], underscoreIMP, method_getTypeEncoding(newMethod));
            // invoke now
            inv.selector = cleanedSelector;
            [inv invokeWithTarget:self];
        }
    }else {
        [super forwardInvocation:inv];
    }
}
#endif

@end
