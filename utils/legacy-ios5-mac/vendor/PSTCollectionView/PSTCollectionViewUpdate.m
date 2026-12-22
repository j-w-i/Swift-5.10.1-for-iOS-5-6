//
//  PSTCollectionViewUpdate.m
//

#import "PSTCollectionViewUpdate.h"
#import "PSTCollectionViewData.h"
#import "PSTCollectionViewUpdateItem.h"

@interface PSTCollectionViewUpdateItem ()
- (BOOL)isSectionOperation;
- (void)setNewIndexPath:(NSIndexPath *)indexPath;
@end

static void PSTUpdateFail(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void PSTUpdateFail(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *reason = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    @throw [NSException exceptionWithName:NSInternalInconsistencyException reason:reason userInfo:nil];
}

static NSInteger *PSTCopyFilledArray(NSInteger count, NSInteger value) {
    NSInteger *array = malloc((size_t)MAX(count, 1) * sizeof(NSInteger));
    for (NSInteger i = 0; i < count; i++) array[i] = value;
    return array;
}

@implementation PSTCollectionViewUpdate {
    NSInteger *_sectionAfter;  // old section -> new section
    NSInteger *_itemAfter;     // old global index -> new global index
    NSInteger *_itemBefore;    // new global index -> old global index
    NSMutableIndexSet *_reloadedSections;
}

- (id)initWithModelBefore:(PSTCollectionViewData *)before modelAfter:(PSTCollectionViewData *)after deletes:(NSArray *)deletes inserts:(NSArray *)inserts moves:(NSArray *)moves reloads:(NSArray *)reloads {
    if ((self = [super init])) {
        _modelBefore = before;
        _modelAfter = after;
        _sectionAfter = PSTCopyFilledArray(before.numberOfSections, NSNotFound);
        _itemAfter = PSTCopyFilledArray(before.numberOfItems, NSNotFound);
        _itemBefore = PSTCopyFilledArray(after.numberOfItems, NSNotFound);
        _reloadedSections = [NSMutableIndexSet indexSet];
        [self mapSectionsWithDeletes:deletes inserts:inserts moves:moves reloads:reloads];
        [self mapItemsWithDeletes:deletes inserts:inserts moves:moves reloads:reloads];
    }
    return self;
}

- (void)dealloc {
    free(_sectionAfter);
    free(_itemAfter);
    free(_itemBefore);
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Queries

- (NSIndexPath *)indexPathAfterUpdateForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section >= _modelBefore.numberOfSections || indexPath.row >= [_modelBefore numberOfItemsInSection:indexPath.section]) return nil;
    NSInteger index = _itemAfter[[_modelBefore globalIndexForItemAtIndexPath:indexPath]];
    return index == NSNotFound ? nil : [_modelAfter indexPathForItemAtGlobalIndex:index];
}

- (NSIndexPath *)indexPathBeforeUpdateForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section >= _modelAfter.numberOfSections || indexPath.row >= [_modelAfter numberOfItemsInSection:indexPath.section]) return nil;
    NSInteger index = _itemBefore[[_modelAfter globalIndexForItemAtIndexPath:indexPath]];
    return index == NSNotFound ? nil : [_modelBefore indexPathForItemAtGlobalIndex:index];
}

- (NSInteger)sectionAfterUpdateForSection:(NSInteger)section {
    if (section < 0 || section >= _modelBefore.numberOfSections || [_reloadedSections containsIndex:(NSUInteger)section]) return NSNotFound;
    return _sectionAfter[section];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Building the maps

- (void)mapSectionsWithDeletes:(NSArray *)deletes inserts:(NSArray *)inserts moves:(NSArray *)moves reloads:(NSArray *)reloads {
    const NSInteger countBefore = _modelBefore.numberOfSections, countAfter = _modelAfter.numberOfSections;
    // Sections that do not simply keep their relative order: gone from their old place, or placed explicitly.
    NSMutableIndexSet *gone = [NSMutableIndexSet indexSet], *placed = [NSMutableIndexSet indexSet];

    for (PSTCollectionViewUpdateItem *item in deletes) {
        if (!item.isSectionOperation) continue;
        NSInteger section = item.indexPathBeforeUpdate.section;
        if (section >= countBefore)
            PSTUpdateFail(@"attempt to delete section %ld, but there are only %ld sections before the update", (long)section, (long)countBefore);
        [gone addIndex:(NSUInteger)section];
    }
    const NSUInteger deletedCount = gone.count;
    for (PSTCollectionViewUpdateItem *item in inserts) {
        if (!item.isSectionOperation) continue;
        NSInteger section = item.indexPathAfterUpdate.section;
        if (section >= countAfter)
            PSTUpdateFail(@"attempt to insert section %ld but there are only %ld sections after the update", (long)section, (long)countAfter);
        [placed addIndex:(NSUInteger)section];
    }
    const NSUInteger insertedCount = placed.count;
    for (PSTCollectionViewUpdateItem *item in moves) {
        if (!item.isSectionOperation) continue;
        NSInteger from = item.indexPathBeforeUpdate.section, to = item.indexPathAfterUpdate.section;
        if (from >= countBefore)
            PSTUpdateFail(@"attempt to move section %ld, but there are only %ld sections before the update", (long)from, (long)countBefore);
        if (to >= countAfter)
            PSTUpdateFail(@"attempt to move a section to %ld but there are only %ld sections after the update", (long)to, (long)countAfter);
        if ([gone containsIndex:(NSUInteger)from])
            PSTUpdateFail(@"attempt to delete and move from the same section %ld", (long)from);
        if ([placed containsIndex:(NSUInteger)to])
            PSTUpdateFail(@"attempt to perform an insert and a move to the same section (%ld)", (long)to);
        [gone addIndex:(NSUInteger)from];
        [placed addIndex:(NSUInteger)to];
        _sectionAfter[from] = to;
    }
    if (countAfter != countBefore + (NSInteger)insertedCount - (NSInteger)deletedCount) {
        PSTUpdateFail(@"Invalid update: invalid number of sections.  The number of sections contained in the collection view after the update (%ld) must be equal to the number of sections contained in the collection view before the update (%ld), plus or minus the number of sections inserted or deleted (%lu inserted, %lu deleted).",
                (long)countAfter, (long)countBefore, (unsigned long)insertedCount, (unsigned long)deletedCount);
    }

    NSInteger next = 0;
    for (NSInteger section = 0; section < countBefore; section++) {
        if ([gone containsIndex:(NSUInteger)section]) continue;
        while ([placed containsIndex:(NSUInteger)next]) next++;
        _sectionAfter[section] = next++;
    }

    for (PSTCollectionViewUpdateItem *item in reloads) {
        if (!item.isSectionOperation) continue;
        NSInteger section = item.indexPathBeforeUpdate.section;
        if (section >= countBefore)
            PSTUpdateFail(@"attempt to reload section %ld, but there are only %ld sections before the update", (long)section, (long)countBefore);
        if (_sectionAfter[section] == NSNotFound)
            PSTUpdateFail(@"attempt to delete and reload the same section (%ld)", (long)section);
        [_reloadedSections addIndex:(NSUInteger)section];
        [item setNewIndexPath:[NSIndexPath indexPathForRow:NSNotFound inSection:_sectionAfter[section]]];
    }
}

/// The global index of an item an operation names, after checking that it exists before the update.
- (NSUInteger)indexOfItemBefore:(NSIndexPath *)path action:(NSString *)action {
    if (path.section >= _modelBefore.numberOfSections)
        PSTUpdateFail(@"attempt to %@ item %ld from section %ld, but there are only %ld sections before the update", action, (long)path.row, (long)path.section, (long)_modelBefore.numberOfSections);
    NSInteger count = [_modelBefore numberOfItemsInSection:path.section];
    if (path.row >= count)
        PSTUpdateFail(@"attempt to %@ item %ld from section %ld which only contains %ld items before the update", action, (long)path.row, (long)path.section, (long)count);
    return [_modelBefore globalIndexForItemAtIndexPath:path];
}

- (NSUInteger)indexOfItemAfter:(NSIndexPath *)path action:(NSString *)action {
    if (path.section >= _modelAfter.numberOfSections)
        PSTUpdateFail(@"attempt to %@ item %ld into section %ld, but there are only %ld sections after the update", action, (long)path.row, (long)path.section, (long)_modelAfter.numberOfSections);
    NSInteger count = [_modelAfter numberOfItemsInSection:path.section];
    if (path.row >= count)
        PSTUpdateFail(@"attempt to %@ item %ld into section %ld, but there are only %ld items in section %ld after the update", action, (long)path.row, (long)path.section, (long)count, (long)path.section);
    return [_modelAfter globalIndexForItemAtIndexPath:path];
}

- (void)mapItemsWithDeletes:(NSArray *)deletes inserts:(NSArray *)inserts moves:(NSArray *)moves reloads:(NSArray *)reloads {
    NSMutableIndexSet *deleted = [NSMutableIndexSet indexSet], *inserted = [NSMutableIndexSet indexSet];
    NSMutableIndexSet *movedOut = [NSMutableIndexSet indexSet], *movedIn = [NSMutableIndexSet indexSet];
    NSMutableDictionary *reloaded = [NSMutableDictionary dictionary]; // old global index -> update item
    // The same facts as flat arrays, for the loop over every item below: items that leave their old place or are
    // reloaded, and new places an operation fills.
    enum { ItemStays, ItemLeaves, ItemReloads };
    __attribute__((objc_precise_lifetime)) NSMutableData *fates = [NSMutableData dataWithLength:(NSUInteger)_modelBefore.numberOfItems + 1];
    __attribute__((objc_precise_lifetime)) NSMutableData *places = [NSMutableData dataWithLength:(NSUInteger)_modelAfter.numberOfItems + 1];
    unsigned char *fate = fates.mutableBytes, *filled = places.mutableBytes;

    for (PSTCollectionViewUpdateItem *item in deletes)
        if (!item.isSectionOperation) [deleted addIndex:[self indexOfItemBefore:item.indexPathBeforeUpdate action:@"delete"]];
    for (PSTCollectionViewUpdateItem *item in inserts)
        if (!item.isSectionOperation) [inserted addIndex:[self indexOfItemAfter:item.indexPathAfterUpdate action:@"insert"]];
    for (PSTCollectionViewUpdateItem *item in moves) {
        if (item.isSectionOperation) continue;
        NSUInteger from = [self indexOfItemBefore:item.indexPathBeforeUpdate action:@"move"];
        NSUInteger to = [self indexOfItemAfter:item.indexPathAfterUpdate action:@"move"];
        if ([deleted containsIndex:from])
            PSTUpdateFail(@"attempt to delete and move the same item (%@)", item.indexPathBeforeUpdate);
        if ([inserted containsIndex:to])
            PSTUpdateFail(@"attempt to perform an insert and a move to the same index path (%@)", item.indexPathAfterUpdate);
        [movedOut addIndex:from];
        [movedIn addIndex:to];
        _itemAfter[from] = (NSInteger)to;
        _itemBefore[to] = (NSInteger)from;
    }
    for (PSTCollectionViewUpdateItem *item in reloads) {
        if (item.isSectionOperation) continue;
        NSUInteger index = [self indexOfItemBefore:item.indexPathBeforeUpdate action:@"reload"];
        if ([deleted containsIndex:index])
            PSTUpdateFail(@"attempt to delete and reload the same index path (%@)", item.indexPathBeforeUpdate);
        [reloaded setObject:item forKey:@(index)];
        fate[index] = ItemReloads;
    }
    void (^markLeaving)(NSUInteger, BOOL *) = ^(NSUInteger index, BOOL *stop) { fate[index] = ItemLeaves; };
    void (^markFilled)(NSUInteger, BOOL *) = ^(NSUInteger index, BOOL *stop) { filled[index] = 1; };
    [deleted enumerateIndexesUsingBlock:markLeaving];
    [movedOut enumerateIndexesUsingBlock:markLeaving];
    [inserted enumerateIndexesUsingBlock:markFilled];
    [movedIn enumerateIndexesUsingBlock:markFilled];

    for (NSInteger section = 0; section < _modelBefore.numberOfSections; section++) {
        const NSInteger sectionAfter = [self sectionAfterUpdateForSection:section];
        if (sectionAfter == NSNotFound) continue; // a deleted or reloaded section keeps none of its items
        const NSInteger countBefore = [_modelBefore numberOfItemsInSection:section], countAfter = [_modelAfter numberOfItemsInSection:sectionAfter];
        const NSUInteger baseBefore = (NSUInteger)[_modelBefore numberOfItemsBeforeSection:section], baseAfter = (NSUInteger)[_modelAfter numberOfItemsBeforeSection:sectionAfter];
        const NSRange rangeBefore = NSMakeRange(baseBefore, (NSUInteger)countBefore), rangeAfter = NSMakeRange(baseAfter, (NSUInteger)countAfter);
        const NSInteger insertedCount = (NSInteger)[inserted countOfIndexesInRange:rangeAfter], deletedCount = (NSInteger)[deleted countOfIndexesInRange:rangeBefore];
        const NSInteger movedInCount = (NSInteger)[movedIn countOfIndexesInRange:rangeAfter], movedOutCount = (NSInteger)[movedOut countOfIndexesInRange:rangeBefore];
        if (countAfter != countBefore + insertedCount - deletedCount + movedInCount - movedOutCount) {
            PSTUpdateFail(@"Invalid update: invalid number of items in section %ld.  The number of items contained in an existing section after the update (%ld) must be equal to the number of items contained in that section before the update (%ld), plus or minus the number of items inserted or deleted from that section (%ld inserted, %ld deleted) and plus or minus the number of items moved into or out of that section (%ld moved in, %ld moved out).",
                    (long)sectionAfter, (long)countAfter, (long)countBefore, (long)insertedCount, (long)deletedCount, (long)movedInCount, (long)movedOutCount);
        }

        NSUInteger next = baseAfter;
        for (NSUInteger index = baseBefore; index < NSMaxRange(rangeBefore); index++) {
            if (fate[index] == ItemLeaves) continue;
            while (filled[next]) next++;
            if (fate[index] == ItemReloads) {
                [[reloaded objectForKey:@(index)] setNewIndexPath:[NSIndexPath indexPathForRow:(NSInteger)(next - baseAfter) inSection:sectionAfter]];
            } else {
                _itemAfter[index] = (NSInteger)next;
                _itemBefore[next] = (NSInteger)index;
            }
            next++;
        }
    }
}

@end
