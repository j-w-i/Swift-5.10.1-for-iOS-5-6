// Batch updates: after any combination of section and item operations the screen must show the new model.
#import "HostTest.h"

static void Update(NSArray *counts, NSString *name, void (^change)(HostSource *source, PSTCollectionView *view)) {
    HostScenario(name.UTF8String, ^{
        HostSource *source = [[HostSource alloc] initWithCounts:counts];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        HostCheckConsistent(view, source, @"before");
        __block int completions = 0;
        [view performBatchUpdates:^{ change(source, view); } completion:^(BOOL finished) { completions++; }];
        [view layoutIfNeeded];
        HostRunAnimationCompletions();
        [view layoutIfNeeded];
        CHECK(completions == 1, @"%d completions", completions);
        HostCheckConsistent(view, source, name);
    });
}
// One random batch mixing every operation, applied to a random model. `random()` is seeded, so failures repeat.
static int Pick(int bound) { return bound > 0 ? (int)(random() % bound) : 0; }
static BOOL Chance(int percent) { return Pick(100) < percent; }
/// Puts `placed` at random indexes among `kept` (whose order holds); returns where each placed object went.
static NSArray *Weave(NSMutableArray *kept, NSArray *placed) {
    int total = (int)(kept.count + placed.count);
    NSMutableIndexSet *slots = [NSMutableIndexSet indexSet];
    while (slots.count < placed.count) [slots addIndex:(NSUInteger)Pick(total)];
    NSMutableArray *indexes = [NSMutableArray array];
    [slots enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        [kept insertObject:[placed objectAtIndex:indexes.count] atIndex:index];
        [indexes addObject:@(index)];
    }];
    return indexes;
}
static void RandomBatch(int seed) {
    srandom((unsigned)seed);
    NSString *context = [NSString stringWithFormat:@"seed %d", seed];
    NSMutableArray *counts = [NSMutableArray array];
    for (int s = Pick(5); s >= 0; s--) [counts addObject:@(Pick(8))];
    HostSource *source = [[HostSource alloc] initWithCounts:counts];
    PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
    if (Chance(50)) layout.headerReferenceSize = CGSizeMake(320, 30);
    if (Chance(30)) layout.footerReferenceSize = CGSizeMake(320, 20);
    if (Chance(30)) { layout.itemSize = CGSizeMake(90, 40); layout.minimumLineSpacing = 4; }
    if (Chance(20)) layout.estimatedItemSize = CGSizeMake(80, 30);
    layout.sectionHeadersPinToVisibleBounds = Chance(30);
    PSTCollectionView *view = HostCollectionView(source, layout);
    view.allowsMultipleSelection = YES;
    if (Chance(50)) { view.contentOffset = CGPointMake(0, Pick(40) * 10); [view layoutIfNeeded]; }
    HostCheckConsistent(view, source, [context stringByAppendingString:@" before"]);

    NSMutableArray *deletes = [NSMutableArray array], *inserts = [NSMutableArray array], *reloads = [NSMutableArray array];
    NSMutableArray *moving = [NSMutableArray array], *movingFrom = [NSMutableArray array], *movingTo = [NSMutableArray array];
    NSMutableIndexSet *deletedSections = [NSMutableIndexSet indexSet], *reloadedSections = [NSMutableIndexSet indexSet];
    NSMutableArray *keptSections = [NSMutableArray array], *placedSections = [NSMutableArray array], *sectionOrigins = [NSMutableArray array];
    NSMutableSet *selectedTexts = [NSMutableSet set];
    NSMutableDictionary *titles = [NSMutableDictionary dictionary]; // section contents (by identity) -> title
    int serial = 0;
    for (NSUInteger s = 0; s < counts.count; s++) {
        NSMutableArray *old = [source.sections objectAtIndex:s], *kept = [NSMutableArray array];
        id title = [source.titles objectAtIndex:s];
        if (Chance(15)) { [deletedSections addIndex:s]; continue; }
        if (Chance(15)) {
            [reloadedSections addIndex:s];
            for (int i = Pick(8); i > 0; i--) [kept addObject:[NSString stringWithFormat:@"fresh %d", serial++]];
            title = [NSString stringWithFormat:@"retitled %d", serial++];
        } else {
            for (NSUInteger i = 0; i < old.count; i++) {
                NSString *text = [old objectAtIndex:i];
                NSIndexPath *path = Path((NSInteger)s, (NSInteger)i);
                BOOL select = Chance(20), survives = YES;
                if (select) [view selectItemAtIndexPath:path animated:NO scrollPosition:PSTCollectionViewScrollPositionNone];
                if (Chance(12)) { [deletes addObject:path]; survives = NO; }
                else if (Chance(12)) { [moving addObject:text]; [movingFrom addObject:path]; }
                else if (Chance(12)) { [reloads addObject:path]; [kept addObject:[NSString stringWithFormat:@"reloaded %d", serial++]]; survives = NO; }
                else [kept addObject:text];
                if (select && survives) [selectedTexts addObject:text];
            }
        }
        [titles setObject:title forKey:[NSValue valueWithNonretainedObject:kept]];
        if (![reloadedSections containsIndex:s] && Chance(15)) { [placedSections addObject:kept]; [sectionOrigins addObject:@(s)]; }
        else [keptSections addObject:kept];
    }
    for (int n = Chance(30) ? 1 + Pick(2) : 0; n > 0; n--) {
        NSMutableArray *items = [NSMutableArray array];
        for (int i = Pick(6); i > 0; i--) [items addObject:[NSString stringWithFormat:@"section item %d", serial++]];
        [titles setObject:[NSString stringWithFormat:@"inserted %d", serial++] forKey:[NSValue valueWithNonretainedObject:items]];
        [placedSections addObject:items]; [sectionOrigins addObject:NSNull.null];
    }
    NSMutableIndexSet *ordinary = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, keptSections.count)];
    for (NSUInteger i = 0; i < keptSections.count; i++)
        for (NSString *text in [keptSections objectAtIndex:i]) if ([text hasPrefix:@"fresh"]) [ordinary removeIndex:i];
    NSArray *sectionTargets = Weave(keptSections, placedSections);

    // Items that move or arrive go into sections that keep their items.
    NSMutableArray *receivers = [NSMutableArray array];
    for (NSUInteger s = 0; s < keptSections.count; s++) {
        NSUInteger slot = [sectionTargets indexOfObject:@(s)];
        id contents = [keptSections objectAtIndex:s];
        BOOL fresh = [[titles objectForKey:[NSValue valueWithNonretainedObject:contents]] hasPrefix:@"retitled"];
        if ((slot == NSNotFound || [sectionOrigins objectAtIndex:slot] != NSNull.null) && !fresh) [receivers addObject:@(s)];
    }
    if (!receivers.count && moving.count) return; // nowhere to move to: not a valid batch
    NSMutableDictionary *arrivals = [NSMutableDictionary dictionary];
    for (NSNumber *s in receivers) {
        NSMutableArray *texts = [NSMutableArray array];
        for (int i = Chance(40) ? 1 + Pick(3) : 0; i > 0; i--) [texts addObject:[NSString stringWithFormat:@"inserted %d", serial++]];
        [arrivals setObject:texts forKey:s];
    }
    for (NSString *text in moving) [[arrivals objectForKey:[receivers objectAtIndex:(NSUInteger)Pick((int)receivers.count)]] addObject:text];
    NSMutableDictionary *targetOf = [NSMutableDictionary dictionary];
    for (NSNumber *s in receivers) {
        NSArray *texts = [arrivals objectForKey:s], *indexes = Weave([keptSections objectAtIndex:s.unsignedIntegerValue], texts);
        for (NSUInteger i = 0; i < texts.count; i++) {
            NSIndexPath *path = Path(s.integerValue, [[indexes objectAtIndex:i] integerValue]);
            if ([moving containsObject:[texts objectAtIndex:i]]) [targetOf setObject:path forKey:[texts objectAtIndex:i]];
            else [inserts addObject:path];
        }
    }
    for (NSString *text in moving) [movingTo addObject:[targetOf objectForKey:text]];
    [view layoutIfNeeded];

    __block int completions = 0;
    [view performBatchUpdates:^{
        source.sections = keptSections;
        source.titles = [NSMutableArray array];
        for (id contents in keptSections) [source.titles addObject:[titles objectForKey:[NSValue valueWithNonretainedObject:contents]]];
        [view deleteSections:deletedSections];
        [view performBatchUpdates:^{ [view reloadSections:reloadedSections]; } completion:^(BOOL finished) { completions++; }];
        for (NSUInteger i = 0; i < placedSections.count; i++) {
            NSUInteger target = [[sectionTargets objectAtIndex:i] unsignedIntegerValue];
            if ([sectionOrigins objectAtIndex:i] == NSNull.null) [view insertSections:[NSIndexSet indexSetWithIndex:target]];
            else [view moveSection:[[sectionOrigins objectAtIndex:i] integerValue] toSection:(NSInteger)target];
        }
        [view insertItemsAtIndexPaths:inserts];
        [view deleteItemsAtIndexPaths:deletes];
        [view reloadItemsAtIndexPaths:reloads];
        for (NSUInteger i = 0; i < moving.count; i++) [view moveItemAtIndexPath:[movingFrom objectAtIndex:i] toIndexPath:[movingTo objectAtIndex:i]];
    } completion:^(BOOL finished) { completions++; }];
    if (Chance(50)) [view layoutIfNeeded]; // a layout pass in the middle of the animation
    HostRunAnimationCompletions();
    [view layoutIfNeeded];
    CHECK(completions == 2, @"%@: %d completions", context, completions);
    HostCheckConsistent(view, source, context);

    NSMutableSet *selected = [NSMutableSet set];
    for (NSIndexPath *path in [view indexPathsForSelectedItems]) [selected addObject:[[source.sections objectAtIndex:path.section] objectAtIndex:path.row]];
    CHECK([selected isEqual:selectedTexts], @"%@: selection %@, not %@", context, selected, selectedTexts);
    for (PSTCollectionViewCell *cell in view.visibleCells)
        CHECK(cell.selected == [selectedTexts containsObject:[(HostCell *)cell text]], @"%@: %@ drawn with selected=%d", context, [(HostCell *)cell text], cell.selected);
}
static NSIndexSet *Set(NSUInteger index) { return [NSIndexSet indexSetWithIndex:index]; }

int main(void) { @autoreleasepool {
    Update(@[@3, @4], @"delete the first of two sections", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections removeObjectAtIndex:0]; [v deleteSections:Set(0)];
    });
    Update(@[@3, @4], @"delete the last section", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections removeObjectAtIndex:1]; [v deleteSections:Set(1)];
    });
    Update(@[@3, @4, @2], @"delete the middle section", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections removeObjectAtIndex:1]; [v deleteSections:Set(1)];
    });
    Update(@[@3], @"insert a section in front", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections insertObject:[@[@"a", @"b"] mutableCopy] atIndex:0]; [v insertSections:Set(0)];
    });
    Update(@[@6], @"reload a section that shrinks", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections replaceObjectAtIndex:0 withObject:[@[@"x", @"y"] mutableCopy]]; [v reloadSections:Set(0)];
    });
    Update(@[@2, @3], @"reload a section that grows", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections replaceObjectAtIndex:0 withObject:[@[@"x", @"y", @"z", @"w"] mutableCopy]]; [v reloadSections:Set(0)];
    });
    Update(@[@2, @3, @1], @"move a section forward", ^(HostSource *s, PSTCollectionView *v) {
        id section = [s.sections objectAtIndex:0]; [s.sections removeObjectAtIndex:0]; [s.sections insertObject:section atIndex:2];
        [v moveSection:0 toSection:2];
    });
    Update(@[@4], @"reload an item below an insert", ^(HostSource *s, PSTCollectionView *v) {
        NSMutableArray *items = [s.sections objectAtIndex:0];
        [items replaceObjectAtIndex:2 withObject:@"reloaded"]; [items insertObject:@"new" atIndex:0];
        [v reloadItemsAtIndexPaths:@[Path(0, 2)]]; [v insertItemsAtIndexPaths:@[Path(0, 0)]];
    });
    Update(@[@5], @"move an item and delete one above its target", ^(HostSource *s, PSTCollectionView *v) {
        [s.sections replaceObjectAtIndex:0 withObject:[@[@"0.1", @"0.2", @"0.3", @"0.0"] mutableCopy]];
        [v deleteItemsAtIndexPaths:@[Path(0, 4)]]; [v moveItemAtIndexPath:Path(0, 0) toIndexPath:Path(0, 3)];
    });
    Update(@[@2, @2], @"insert a section and an item into a later one", ^(HostSource *s, PSTCollectionView *v) {
        [[s.sections objectAtIndex:1] insertObject:@"late" atIndex:1]; [s.sections insertObject:[@[@"a"] mutableCopy] atIndex:1];
        [v insertSections:Set(1)]; [v insertItemsAtIndexPaths:@[Path(2, 1)]];
    });
    Update(@[@20], @"delete items scrolled off below", ^(HostSource *s, PSTCollectionView *v) {
        [[s.sections objectAtIndex:0] removeObjectAtIndex:19]; [v deleteItemsAtIndexPaths:@[Path(0, 19)]];
    });
    HostScenario("3000 random batches", ^{ for (int seed = 1; seed <= 3000 && HostFailures < 10; seed++) @autoreleasepool { RandomBatch(seed); } });
    return HostFinish();
} }
