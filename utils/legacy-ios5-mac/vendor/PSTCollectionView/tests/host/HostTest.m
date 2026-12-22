#import "HostTest.h"

int HostFailures;
void HostScenario(const char *name, void (^body)(void)) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    int before = HostFailures;
    @autoreleasepool {
        NSException *exception = HostExceptionFrom(body);
        CHECK(!exception, @"unexpected %@: %@", exception.name, exception.reason);
    }
    printf("%s %s\n", HostFailures == before ? "ok  " : "FAIL", name);
}
NSException *HostExceptionFrom(void (^body)(void)) {
    @try { body(); } @catch (NSException *exception) { return exception; }
    return nil;
}
int HostFinish(void) {
    printf("%s: %d failed checks\n", HostFailures ? "FAIL" : "PASS", HostFailures);
    return HostFailures != 0;
}

@implementation HostCell @end
@implementation HostHeader @end

@implementation HostSource
- (id)initWithCounts:(NSArray *)counts {
    if ((self = [super init])) {
        _sections = [NSMutableArray array]; _titles = [NSMutableArray array]; _log = [NSMutableArray array];
        for (NSUInteger s = 0; s < counts.count; s++) {
            NSMutableArray *items = [NSMutableArray array];
            for (int i = 0; i < [[counts objectAtIndex:s] intValue]; i++) [items addObject:[NSString stringWithFormat:@"%lu.%d", (unsigned long)s, i]];
            [_sections addObject:items];
            [_titles addObject:[NSString stringWithFormat:@"title %lu", (unsigned long)s]];
        }
    }
    return self;
}
- (NSInteger)numberOfSectionsInCollectionView:(PSTCollectionView *)view { return (NSInteger)_sections.count; }
- (NSInteger)collectionView:(PSTCollectionView *)view numberOfItemsInSection:(NSInteger)section { return (NSInteger)[[_sections objectAtIndex:section] count]; }
- (PSTCollectionViewCell *)collectionView:(PSTCollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    HostCell *cell = (HostCell *)[view dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:path];
    cell.text = [[_sections objectAtIndex:path.section] objectAtIndex:path.row];
    return cell;
}
- (PSTCollectionReusableView *)collectionView:(PSTCollectionView *)view viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    HostHeader *header = [view dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"header" forIndexPath:path];
    header.text = [_titles objectAtIndex:path.section];
    return header;
}
- (void)note:(NSString *)event path:(NSIndexPath *)path { [_log addObject:[NSString stringWithFormat:@"%@ %d.%d", event, (int)path.section, (int)path.row]]; }
- (BOOL)collectionView:(PSTCollectionView *)view shouldHighlightItemAtIndexPath:(NSIndexPath *)path { [self note:@"shouldHighlight" path:path]; return YES; }
- (void)collectionView:(PSTCollectionView *)view didHighlightItemAtIndexPath:(NSIndexPath *)path { [self note:@"didHighlight" path:path]; }
- (void)collectionView:(PSTCollectionView *)view didUnhighlightItemAtIndexPath:(NSIndexPath *)path { [self note:@"didUnhighlight" path:path]; }
- (BOOL)collectionView:(PSTCollectionView *)view shouldSelectItemAtIndexPath:(NSIndexPath *)path { [self note:@"shouldSelect" path:path]; return !_refuseSelection; }
- (BOOL)collectionView:(PSTCollectionView *)view shouldDeselectItemAtIndexPath:(NSIndexPath *)path { [self note:@"shouldDeselect" path:path]; return !_refuseDeselection; }
- (void)collectionView:(PSTCollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path { [self note:@"didSelect" path:path]; }
- (void)collectionView:(PSTCollectionView *)view didDeselectItemAtIndexPath:(NSIndexPath *)path { [self note:@"didDeselect" path:path]; }
- (void)collectionView:(PSTCollectionView *)view willDisplayCell:(PSTCollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path { [self note:@"willDisplay" path:path]; }
- (void)collectionView:(PSTCollectionView *)view didEndDisplayingCell:(PSTCollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path { [self note:@"didEndDisplaying" path:path]; }
@end

PSTCollectionViewFlowLayout *HostRowLayout(CGFloat height) {
    PSTCollectionViewFlowLayout *layout = [PSTCollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(320, height); layout.minimumLineSpacing = 0; layout.minimumInteritemSpacing = 0;
    return layout;
}
PSTCollectionView *HostCollectionView(HostSource *source, PSTCollectionViewFlowLayout *layout) {
    PSTCollectionView *view = [[PSTCollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:HostCell.class forCellWithReuseIdentifier:@"cell"];
    [view registerClass:HostHeader.class forSupplementaryViewOfKind:PSTCollectionElementKindSectionHeader withReuseIdentifier:@"header"];
    [view registerClass:HostHeader.class forSupplementaryViewOfKind:PSTCollectionElementKindSectionFooter withReuseIdentifier:@"header"];
    view.dataSource = source; view.delegate = source;
    [view layoutIfNeeded];
    return view;
}

void HostCheckConsistent(PSTCollectionView *view, HostSource *source, NSString *context) {
    NSUInteger expected = 0;
    for (NSUInteger s = 0; s < source.sections.count; s++) {
        NSArray *items = [source.sections objectAtIndex:s];
        for (NSUInteger i = 0; i < items.count; i++) {
            NSIndexPath *path = Path((NSInteger)s, (NSInteger)i);
            CGRect frame = [view.collectionViewLayout layoutAttributesForItemAtIndexPath:path].frame;
            HostCell *cell = (HostCell *)[view cellForItemAtIndexPath:path];
            if (!CGRectIntersectsRect(frame, view.bounds)) { CHECK(!cell, @"%@: %@ is off screen but has a cell", context, path); continue; }
            expected++;
            CHECK(cell, @"%@: no cell at %d.%d", context, (int)s, (int)i);
            if (!cell) continue;
            CHECK([cell.text isEqualToString:[items objectAtIndex:i]], @"%@: cell %d.%d shows %@, not %@", context, (int)s, (int)i, cell.text, [items objectAtIndex:i]);
            CHECK(CGRectEqualToRect(cell.frame, frame), @"%@: cell %d.%d at %@, not %@", context, (int)s, (int)i, NSStringFromCGRect(cell.frame), NSStringFromCGRect(frame));
            CHECK(cell.alpha == 1, @"%@: cell %d.%d left at alpha %g", context, (int)s, (int)i, cell.alpha);
            CHECK([[view indexPathForCell:cell] isEqual:path], @"%@: indexPathForCell disagrees at %d.%d", context, (int)s, (int)i);
        }
    }
    NSUInteger expectedHeaders = 0; // and footers
    for (NSString *kind in @[PSTCollectionElementKindSectionHeader, PSTCollectionElementKindSectionFooter]) {
        for (NSInteger s = 0; s < (NSInteger)source.sections.count; s++) {
            PSTCollectionViewLayoutAttributes *attributes = [view layoutAttributesForSupplementaryElementOfKind:kind atIndexPath:Path(s, 0)];
            if (!attributes || !CGRectIntersectsRect(attributes.frame, view.bounds)) continue;
            expectedHeaders++;
            NSUInteger index = [[view indexPathsForVisibleSupplementaryElementsOfKind:kind] indexOfObject:Path(s, 0)];
            CHECK(index != NSNotFound, @"%@: no %@ %d", context, kind, (int)s);
            if (index == NSNotFound) continue;
            HostHeader *header = [[view visibleSupplementaryViewsOfKind:kind] objectAtIndex:index];
            CHECK([header.text isEqual:[source.titles objectAtIndex:s]], @"%@: %@ %d shows %@, not %@", context, kind, (int)s, header.text, [source.titles objectAtIndex:s]);
            CHECK(CGRectEqualToRect(header.frame, attributes.frame) && header.alpha == 1, @"%@: %@ %d at %@ alpha %g", context, kind, (int)s, NSStringFromCGRect(header.frame), header.alpha);
        }
    }
    NSUInteger shown = 0, shownHeaders = 0;
    for (UIView *subview in view.subviews) {
        if (subview.hidden) continue;
        if ([subview isKindOfClass:HostCell.class]) shown++;
        if ([subview isKindOfClass:HostHeader.class]) shownHeaders++;
    }
    CHECK(shown == expected, @"%@: %lu cells shown, %lu expected", context, (unsigned long)shown, (unsigned long)expected);
    CHECK(shownHeaders == expectedHeaders, @"%@: %lu headers and footers shown, %lu expected", context, (unsigned long)shownHeaders, (unsigned long)expectedHeaders);
}

void HostTouch(PSTCollectionView *view, CGPoint down, CGPoint up) {
    UITouch *touch = [UITouch new];
    touch.location = down;
    NSSet *touches = [NSSet setWithObject:touch];
    [view touchesBegan:touches withEvent:nil];
    if (!CGPointEqualToPoint(down, up)) { touch.location = up; [view touchesMoved:touches withEvent:nil]; }
    [view touchesEnded:touches withEvent:nil];
}
