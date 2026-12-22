// Authored for the legacy iOS 5 toolchain; not part of the upstream backport.
#import "IBPCompositionalSectionRecord.h"
#import "IBPCollectionCompositionalLayoutSolver.h"
#import "IBPCollectionCompositionalLayoutSolverResult.h"
#import "IBPCollectionViewOrthogonalScrollerSectionController.h"
#import "IBPNSCollectionLayoutAnchor_Private.h"
#import "IBPNSCollectionLayoutContainer.h"
#import "IBPNSCollectionLayoutDimension.h"
#import "IBPNSCollectionLayoutGroup_Private.h"
#import "IBPNSCollectionLayoutItem_Private.h"
#import "IBPNSCollectionLayoutSection_Private.h"
#import "IBPNSCollectionLayoutSize_Private.h"
#import "IBPNSCollectionLayoutSupplementaryItem_Private.h"

@implementation IBPCompositionalSectionRecord {
    BOOL isVertical;
    NSInteger resultCount; // items per group

    // One group: its frame along the scroll axis, the space around it, and the largest
    // distances its elements reach before its start and past its end.
    CGFloat groupOrigin, groupExtent, groupLeading, groupTrailing;
    CGFloat reachBefore, reachAfter;

    NSMutableData *groupStarts;   // CGFloat per group, ascending
    NSMutableData *groupGrowths;  // CGFloat per group: measured minus estimated; nil without estimates
    CGFloat largestGrowth;
    NSMutableData *measuredSizes; // CGSize per item, width < 0 until measured; nil without estimates
    NSMutableDictionary<NSValue *, NSValue *> *measuredBoundarySizes; // by the boundary item's identity

    // Frames of the group resolved last; items of one group are asked for together.
    NSMutableData *resolvedFrames;
    NSInteger resolvedGroup;

    // Attributes of the items asked for so far.
    NSMutableDictionary<NSNumber *, UICollectionViewLayoutAttributes *> *itemAttributes;
    NSMutableDictionary<NSNumber *, NSArray<UICollectionViewLayoutAttributes *> *> *itemSupplementaries;
}

- (instancetype)initWithSectionIndex:(NSInteger)sectionIndex
                             section:(IBPNSCollectionLayoutSection *)section
                              solver:(IBPCollectionCompositionalLayoutSolver *)solver
                           itemCount:(NSInteger)itemCount
                            vertical:(BOOL)vertical {
    self = [super init];
    if (self) {
        _sectionIndex = sectionIndex;
        _section = section;
        _solver = solver;
        _itemCount = itemCount;
        _scrollsOrthogonally = section.scrollsOrthogonally;
        _boundaryAttributes = @[];
        _decorationAttributes = @[];
        _displayedAttributes = @[];
        _displayedBounds = CGRectNull;
        isVertical = vertical;
        resultCount = solver.results.count;
        groupStarts = [[NSMutableData alloc] init];
        itemAttributes = [[NSMutableDictionary alloc] init];
        itemSupplementaries = [[NSMutableDictionary alloc] init];
        resolvedGroup = -1;
        [self prepareGroup];
    }
    return self;
}

- (void)prepareGroup {
    CGRect frame = self.solver.layoutFrame;
    IBPNSDirectionalEdgeInsets outsets = self.solver.groupOutsets;
    groupOrigin = IBPRectStart(frame, isVertical);
    groupExtent = IBPRectEnd(frame, isVertical) - groupOrigin;
    groupLeading = isVertical ? outsets.top : outsets.leading;
    groupTrailing = isVertical ? outsets.bottom : outsets.trailing;

    CGFloat end = groupExtent, overhang = 0;
    for (IBPCollectionCompositionalLayoutSolverResult *result in self.solver.results) {
        IBPNSCollectionLayoutSize *size = result.layoutItem.layoutSize;
        if (size.widthDimension.isEstimated || size.heightDimension.isEstimated) _hasEstimatedItems = YES;
        reachBefore = MIN(reachBefore, IBPRectStart(result.frame, isVertical) - groupOrigin);
        end = MAX(end, IBPRectEnd(result.frame, isVertical) - groupOrigin);
        for (UICollectionViewLayoutAttributes *attributes in [self supplementaryAttributesForLayoutItem:result.layoutItem frame:result.frame indexPath:nil]) {
            reachBefore = MIN(reachBefore, IBPRectStart(attributes.frame, isVertical) - groupOrigin);
            overhang = MAX(overhang, IBPRectEnd(attributes.frame, isVertical) - IBPRectEnd(result.frame, isVertical));
        }
    }
    reachAfter = end + overhang;

    if (_hasEstimatedItems) {
        measuredSizes = [NSMutableData dataWithLength:self.itemCount * sizeof(CGSize)];
        CGSize *sizes = measuredSizes.mutableBytes;
        for (NSInteger item = 0; item < self.itemCount; item++) sizes[item].width = -1;
        groupGrowths = [NSMutableData dataWithLength:(self.itemCount / resultCount + 1) * sizeof(CGFloat)];
    }
}

- (IBPNSCollectionLayoutItem *)layoutItemForItem:(NSInteger)item {
    if (item < 0 || resultCount == 0) return nil;
    return [[self.solver.results objectAtIndex:item % resultCount] layoutItem];
}

#pragma mark - Groups

- (CGFloat)layoutGroups {
    groupStarts.length = 0;
    CGFloat position = self.contentStart;
    if (resultCount == 0) return position;

    IBPNSCollectionLayoutGroup *group = self.section.group;
    IBPNSCollectionLayoutDimension *dimension = isVertical ? group.layoutSize.heightDimension : group.layoutSize.widthDimension;
    const CGFloat *growths = dimension.isEstimated ? groupGrowths.bytes : NULL;
    // A group laid out along the scroll axis is only as long as the items it has.
    BOOL stacksAlongScrollAxis = isVertical ? group.isVerticalGroup : group.isHorizontalGroup;
    for (NSInteger first = 0, index = 0; first < self.itemCount; first += resultCount, index++) {
        if (index > 0) position += self.section.interGroupSpacing;
        [groupStarts appendBytes:&position length:sizeof(position)];
        if (first + resultCount > self.itemCount && stacksAlongScrollAxis) {
            position = [self endOfPartialGroup:index];
        } else {
            position += groupLeading + groupExtent + (growths ? growths[index] : 0) + groupTrailing;
        }
    }
    return position;
}

- (CGFloat)endOfPartialGroup:(NSInteger)group {
    CGFloat end = [self startOfGroup:group];
    for (NSInteger item = group * resultCount; item < self.itemCount; item++) {
        IBPNSCollectionLayoutItem *layoutItem = [self layoutItemForItem:item];
        CGFloat trailingInset = 0; // ignored on an estimated axis
        if (isVertical && !layoutItem.layoutSize.heightDimension.isEstimated) trailingInset = layoutItem.contentInsets.bottom;
        if (!isVertical && !layoutItem.layoutSize.widthDimension.isEstimated) trailingInset = layoutItem.contentInsets.trailing;
        end = MAX(end, IBPRectEnd([self frameOfItem:item], isVertical) + trailingInset);
    }
    return end;
}

- (NSInteger)groupCount {
    return groupStarts.length / sizeof(CGFloat);
}

- (CGFloat)startOfGroup:(NSInteger)group {
    return ((const CGFloat *)groupStarts.bytes)[group];
}

/// First group starting at or after position; groupCount if there is none.
- (NSInteger)firstGroupStartingAt:(CGFloat)position {
    NSInteger low = 0, high = self.groupCount;
    while (low < high) {
        NSInteger middle = low + (high - low) / 2;
        if ([self startOfGroup:middle] < position) low = middle + 1; else high = middle;
    }
    return low;
}

- (NSInteger)indexOfGroupNearestTo:(CGFloat)position {
    NSInteger next = [self firstGroupStartingAt:position];
    if (next == 0) return 0;
    if (next == self.groupCount) return next - 1;
    return [self startOfGroup:next] - position < position - [self startOfGroup:next - 1] ? next : next - 1;
}

#pragma mark - Measured sizes

- (const CGSize *)measuredSizeOfItem:(NSInteger)item {
    if (!measuredSizes) return NULL;
    const CGSize *size = (const CGSize *)measuredSizes.bytes + item;
    return size->width < 0 ? NULL : size;
}

- (void)setMeasuredSize:(CGSize)size ofItem:(NSInteger)item {
    ((CGSize *)measuredSizes.mutableBytes)[item] = size;
    NSInteger group = item / resultCount;
    resolvedGroup = -1;
    CGFloat growth = [self resolveFramesOfGroup:group];
    ((CGFloat *)groupGrowths.mutableBytes)[group] = growth;
    largestGrowth = MAX(largestGrowth, growth);
}

- (NSValue *)measuredSizeOfBoundaryItem:(IBPNSCollectionLayoutBoundarySupplementaryItem *)boundaryItem {
    return [measuredBoundarySizes objectForKey:[NSValue valueWithNonretainedObject:boundaryItem]];
}

- (void)setMeasuredSize:(CGSize)size ofBoundaryItem:(IBPNSCollectionLayoutBoundarySupplementaryItem *)boundaryItem {
    if (!measuredBoundarySizes) measuredBoundarySizes = [[NSMutableDictionary alloc] init];
    [measuredBoundarySizes setObject:[NSValue valueWithCGSize:size] forKey:[NSValue valueWithNonretainedObject:boundaryItem]];
}

/// Fills resolvedFrames with the solved frames of a group adjusted to the measured sizes
/// of its items: an item that grew pushes the items after it that share its row or column.
/// Returns how much longer the group became along the scroll axis.
- (CGFloat)resolveFramesOfGroup:(NSInteger)group {
    if (group == resolvedGroup) return ((const CGFloat *)groupGrowths.bytes)[group];
    NSArray<IBPCollectionCompositionalLayoutSolverResult *> *results = self.solver.results;
    NSInteger firstItem = group * resultCount;
    NSInteger count = MIN(resultCount, self.itemCount - firstItem);
    resolvedFrames = [NSMutableData dataWithLength:count * sizeof(CGRect)];
    resolvedGroup = group;
    CGRect *frames = resolvedFrames.mutableBytes;

    CGFloat oldEnd = -CGFLOAT_MAX, newEnd = -CGFLOAT_MAX;
    for (NSInteger i = 0; i < count; i++) {
        CGRect solved = [[results objectAtIndex:i] frame];
        CGRect frame = solved;
        BOOL pushedDown = NO, pushedAside = NO;
        CGFloat dx = 0, dy = 0;
        for (NSInteger j = 0; j < i; j++) {
            CGRect previous = [[results objectAtIndex:j] frame];
            BOOL sharesColumn = CGRectGetMinX(previous) < CGRectGetMaxX(solved) && CGRectGetMinX(solved) < CGRectGetMaxX(previous);
            BOOL sharesRow = CGRectGetMinY(previous) < CGRectGetMaxY(solved) && CGRectGetMinY(solved) < CGRectGetMaxY(previous);
            if (sharesColumn && CGRectGetMinY(solved) >= CGRectGetMaxY(previous) - 0.01) {
                CGFloat push = CGRectGetMaxY(frames[j]) - CGRectGetMaxY(previous);
                dy = pushedDown ? MAX(dy, push) : push;
                pushedDown = YES;
            }
            if (sharesRow && CGRectGetMinX(solved) >= CGRectGetMaxX(previous) - 0.01) {
                CGFloat push = CGRectGetMaxX(frames[j]) - CGRectGetMaxX(previous);
                dx = pushedAside ? MAX(dx, push) : push;
                pushedAside = YES;
            }
        }
        frame = CGRectOffset(frame, dx, dy);
        const CGSize *size = [self measuredSizeOfItem:firstItem + i];
        if (size) frame.size = *size;
        frames[i] = frame;
        oldEnd = MAX(oldEnd, IBPRectEnd(solved, isVertical));
        newEnd = MAX(newEnd, IBPRectEnd(frame, isVertical));
    }
    return newEnd - oldEnd;
}

#pragma mark - Items

- (CGRect)frameOfItem:(NSInteger)item {
    NSInteger group = item / resultCount;
    CGRect frame;
    if (measuredSizes) {
        [self resolveFramesOfGroup:group];
        frame = ((const CGRect *)resolvedFrames.bytes)[item % resultCount];
    } else {
        frame = [[self.solver.results objectAtIndex:item % resultCount] frame];
    }
    CGFloat distance = [self startOfGroup:group] + groupLeading - groupOrigin;
    return isVertical ? CGRectOffset(frame, 0, distance) : CGRectOffset(frame, distance, 0);
}

- (UICollectionViewLayoutAttributes *)attributesForItem:(NSInteger)item {
    if (item < 0 || self.groupCount == 0 || item >= self.itemCount) return nil;
    CGRect frame = [self frameOfItem:item];
    UICollectionViewLayoutAttributes *attributes = [itemAttributes objectForKey:@(item)];
    if (!attributes) {
        NSIndexPath *indexPath = [NSIndexPath indexPathForItem:item inSection:self.sectionIndex];
        attributes = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:indexPath];
        // Items are promoted by one to stay above a background, whose default is 0.
        attributes.zIndex = [[self.solver.results objectAtIndex:item % resultCount] zIndex] + (self.section.hasBackgroundDecorationItem ? 1 : 0);
        [itemAttributes setObject:attributes forKey:@(item)];
    } else if (CGRectEqualToRect(attributes.frame, frame)) {
        return attributes;
    }
    // Views keep a copy of the attributes they show, so these can be moved in place.
    attributes.frame = frame;
    NSArray *supplementaries = [self supplementaryAttributesForLayoutItem:[self layoutItemForItem:item] frame:frame indexPath:attributes.indexPath];
    if (supplementaries) [itemSupplementaries setObject:supplementaries forKey:@(item)];
    return attributes;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)supplementaryAttributesForItem:(NSInteger)item {
    return [self attributesForItem:item] ? [itemSupplementaries objectForKey:@(item)] : nil;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)supplementaryAttributesForLayoutItem:(IBPNSCollectionLayoutItem *)layoutItem
                                                                                frame:(CGRect)frame
                                                                            indexPath:(NSIndexPath *)indexPath {
    if (layoutItem.supplementaryItems.count == 0) return nil;
    NSMutableArray<UICollectionViewLayoutAttributes *> *supplementaries = [[NSMutableArray alloc] init];
    IBPNSCollectionLayoutContainer *container = [[IBPNSCollectionLayoutContainer alloc] initWithContentSize:frame.size
                                                                                              contentInsets:IBPNSDirectionalEdgeInsetsZero];
    for (IBPNSCollectionLayoutSupplementaryItem *supplementary in layoutItem.supplementaryItems) {
        UICollectionViewLayoutAttributes *attributes =
            [UICollectionViewLayoutAttributes layoutAttributesForSupplementaryViewOfKind:supplementary.elementKind withIndexPath:indexPath];
        attributes.frame = [supplementary.containerAnchor itemFrameForContainerRect:frame
                                                                           itemSize:[supplementary.layoutSize effectiveSizeForContainer:container]
                                                                   itemLayoutAnchor:supplementary.itemAnchor];
        attributes.zIndex = supplementary.zIndex;
        [supplementaries addObject:attributes];
    }
    return supplementaries;
}

/// Items of the groups that can have an element between the two edges of rect.
- (NSRange)itemRangeForRect:(CGRect)rect {
    if (self.groupCount == 0) return NSMakeRange(0, 0);
    NSInteger first = [self firstGroupStartingAt:IBPRectStart(rect, isVertical) - groupLeading - reachAfter - largestGrowth];
    NSInteger last = [self firstGroupStartingAt:IBPRectEnd(rect, isVertical) - groupLeading - reachBefore];
    NSInteger start = MIN(first * resultCount, self.itemCount);
    NSInteger end = MIN(last * resultCount, self.itemCount);
    return NSMakeRange(start, MAX(0, end - start));
}

- (NSArray<UICollectionViewLayoutAttributes *> *)itemAttributesInRect:(CGRect)rect {
    NSMutableArray<UICollectionViewLayoutAttributes *> *found = [[NSMutableArray alloc] init];
    NSRange range = [self itemRangeForRect:rect];
    for (NSUInteger item = range.location; item < NSMaxRange(range); item++) {
        if (CGRectIntersectsRect([self frameOfItem:item], rect)) [found addObject:[self attributesForItem:item]];
    }
    return found;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)supplementaryAttributesInRect:(CGRect)rect {
    NSMutableArray<UICollectionViewLayoutAttributes *> *found = [[NSMutableArray alloc] init];
    NSRange range = [self itemRangeForRect:rect];
    for (NSUInteger item = range.location; item < NSMaxRange(range); item++) {
        if ([self layoutItemForItem:item].supplementaryItems.count == 0) continue;
        for (UICollectionViewLayoutAttributes *attributes in [self supplementaryAttributesForItem:item]) {
            if (CGRectIntersectsRect(attributes.frame, rect)) [found addObject:attributes];
        }
    }
    return found;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)displayedElementsForElements:(NSArray<UICollectionViewLayoutAttributes *> *)elements {
    NSMutableArray<UICollectionViewLayoutAttributes *> *result = [NSMutableArray arrayWithCapacity:elements.count];
    for (UICollectionViewLayoutAttributes *element in elements) {
        UICollectionViewLayoutAttributes *match = element;
        for (UICollectionViewLayoutAttributes *displayed in self.displayedAttributes) {
            if (displayed.representedElementCategory == element.representedElementCategory &&
                [displayed.indexPath isEqual:element.indexPath] &&
                (displayed.representedElementKind == element.representedElementKind ||
                 [displayed.representedElementKind isEqualToString:element.representedElementKind])) {
                match = displayed;
                break;
            }
        }
        [result addObject:match];
    }
    return result;
}

@end
