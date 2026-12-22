// Changing the layout, its metrics and its attributes; invalid updates; view controllers.
#import "HostTest.h"

@interface TrackedCell : HostCell
@property (nonatomic, strong) NSArray *transition;
@property (nonatomic) CGRect firstFrame;
@end
@implementation TrackedCell
- (void)willTransitionFromLayout:(PSTCollectionViewLayout *)old toLayout:(PSTCollectionViewLayout *)new {
    [super willTransitionFromLayout:old toLayout:new];
    self.transition = @[old, new];
    self.firstFrame = self.frame;
}
@end

@interface Backdrop : PSTCollectionReusableView @end
@implementation Backdrop @end

/// Rows with a decoration behind the first one; records what the collection view asks of it.
@interface HookedLayout : PSTCollectionViewFlowLayout
@property (nonatomic, strong) NSMutableArray *calls, *appearing;
@end
@implementation HookedLayout
- (id)init {
    if ((self = [super init])) {
        _calls = [NSMutableArray array]; _appearing = [NSMutableArray array];
        self.itemSize = CGSizeMake(320, 40); self.minimumLineSpacing = 0;
        [self registerClass:Backdrop.class forDecorationViewOfKind:@"backdrop"];
    }
    return self;
}
- (PSTCollectionViewLayoutAttributes *)layoutAttributesForDecorationViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    PSTCollectionViewLayoutAttributes *attributes = [PSTCollectionViewLayoutAttributes layoutAttributesForDecorationViewOfKind:kind withIndexPath:path];
    attributes.frame = CGRectMake(0, 0, 320, 40); attributes.zIndex = -1;
    return attributes;
}
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect {
    return [[super layoutAttributesForElementsInRect:rect] arrayByAddingObject:[self layoutAttributesForDecorationViewOfKind:@"backdrop" atIndexPath:Path(0, 0)]];
}
- (PSTCollectionViewLayoutAttributes *)initialLayoutAttributesForAppearingItemAtIndexPath:(NSIndexPath *)path {
    PSTCollectionViewLayoutAttributes *attributes = [super initialLayoutAttributesForAppearingItemAtIndexPath:path];
    [_appearing addObject:@[path, @(attributes.alpha), @(attributes.frame.origin.y)]];
    return attributes;
}
- (void)prepareForTransitionToLayout:(PSTCollectionViewLayout *)layout { [super prepareForTransitionToLayout:layout]; [_calls addObject:@"to"]; }
- (void)prepareForTransitionFromLayout:(PSTCollectionViewLayout *)layout { [super prepareForTransitionFromLayout:layout]; [_calls addObject:@"from"]; }
- (void)finalizeLayoutTransition { [super finalizeLayoutTransition]; [_calls addObject:@"done"]; }
@end

static NSUInteger Shown(PSTCollectionView *view, Class cls) {
    NSUInteger count = 0;
    for (UIView *subview in view.subviews) if ([subview isKindOfClass:cls] && !subview.hidden) count++;
    return count;
}

int main(void) { @autoreleasepool {
    for (int animated = 0; animated < 2; animated++) HostScenario(animated ? "animated layout change" : "layout change", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@30]];
        HookedLayout *old = [HookedLayout new], *new = [HookedLayout new];
        new.itemSize = CGSizeMake(320, 80);
        PSTCollectionView *view = [[PSTCollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:old];
        [view registerClass:TrackedCell.class forCellWithReuseIdentifier:@"cell"];
        view.dataSource = source; view.delegate = source;
        [view layoutIfNeeded];
        TrackedCell *cell = (TrackedCell *)[view cellForItemAtIndexPath:Path(0, 1)];
        [source.log removeAllObjects];
        __block int completions = 0;
        [view setCollectionViewLayout:new animated:animated completion:^(BOOL finished) { completions += finished; }];
        CHECK(completions == (animated ? 0 : 1), @"completed before the animation");
        HostRunAnimationCompletions();
        [view layoutIfNeeded];
        CHECK(completions == 1, @"%d completions", completions);
        CHECK(view.collectionViewLayout == new && new.collectionView == view && old.collectionView == nil);
        HostCheckConsistent(view, source, @"after");
        CHECK(Shown(view, Backdrop.class) == 1, @"%d backdrops", (int)Shown(view, Backdrop.class));
        CHECK([cell.transition isEqual:(@[old, new])], @"%@", cell.transition);
        CHECK(cell.firstFrame.size.height == 40, @"the cell was already at its new frame when the change began");
        CHECK([old.calls isEqual:(@[@"to", @"done"])] && [new.calls isEqual:(@[@"from", @"done"])], @"%@ %@", old.calls, new.calls);
        CHECK([source.log containsObject:@"didEndDisplaying 0.11"], @"no didEndDisplaying for a cell the new layout hides");
    });
    HostScenario("a layout change during another one", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@30]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        NSMutableArray *order = [NSMutableArray array];
        [view setCollectionViewLayout:HostRowLayout(120) animated:YES completion:^(BOOL finished) { [order addObject:@1]; }];
        [view setCollectionViewLayout:HostRowLayout(40) animated:YES completion:^(BOOL finished) { [order addObject:@2]; }];
        [source.log removeAllObjects];
        HostRunAnimationCompletions();
        [view layoutIfNeeded];
        CHECK([order isEqual:(@[@1, @2])]);
        for (NSIndexPath *path in view.indexPathsForVisibleItems) {
            NSString *event = [NSString stringWithFormat:@"didEndDisplaying 0.%d", (int)path.row];
            CHECK(![source.log containsObject:event], @"the first change retired a cell the second one shows: %@", event);
        }
        HostCheckConsistent(view, source, @"after");
    });
    HostScenario("a layout change to shorter content scrolls into range", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@30]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(80));
        view.contentOffset = CGPointMake(0, 1900);
        [view layoutIfNeeded];
        [view setCollectionViewLayout:HostRowLayout(20) animated:NO];
        [view layoutIfNeeded];
        CHECK(view.contentOffset.y == 120, @"offset %g", view.contentOffset.y);
        HostCheckConsistent(view, source, @"after");
    });
    HostScenario("changing a flow metric relayouts by itself", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@30]];
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        PSTCollectionView *view = HostCollectionView(source, layout);
        layout.itemSize = CGSizeMake(320, 60);
        [view layoutIfNeeded];
        CHECK(view.contentSize.height == 1800); HostCheckConsistent(view, source, @"itemSize");
        layout.minimumLineSpacing = 10;
        [view layoutIfNeeded];
        CHECK(view.contentSize.height == 2090); HostCheckConsistent(view, source, @"minimumLineSpacing");
        layout.headerReferenceSize = CGSizeMake(320, 50); layout.footerReferenceSize = CGSizeMake(320, 20);
        [view layoutIfNeeded];
        CHECK(view.contentSize.height == 2160); HostCheckConsistent(view, source, @"header");
        layout.scrollDirection = PSTCollectionViewScrollDirectionHorizontal;
        [view layoutIfNeeded];
        CHECK(view.contentSize.height == 480 && view.contentSize.width > 320); HostCheckConsistent(view, source, @"direction");
    });
    HostScenario("updates keep decorations and ask for appearing items by their new path", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@5]];
        HookedLayout *layout = [HookedLayout new];
        PSTCollectionView *view = HostCollectionView(source, layout);
        [view performBatchUpdates:^{
            [[source.sections objectAtIndex:0] insertObject:@"new" atIndex:1];
            [view insertItemsAtIndexPaths:@[Path(0, 1)]];
        } completion:nil];
        HostRunAnimationCompletions();
        [view layoutIfNeeded];
        HostCheckConsistent(view, source, @"after");
        CHECK(Shown(view, Backdrop.class) == 1, @"%d backdrops", (int)Shown(view, Backdrop.class));
        CHECK([layout.appearing containsObject:(@[Path(0, 1), @0, @40])], @"the inserted item fades in where it belongs: %@", layout.appearing);
        CHECK([layout.appearing containsObject:(@[Path(0, 2), @1, @40])], @"a shifted item starts from where it was: %@", layout.appearing);
        CHECK(layout.appearing.count == 6, @"%@", layout.appearing);
    });
    HostScenario("deleted views are reported once, in order", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3, @2]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        [source.log removeAllObjects];
        [source.sections replaceObjectAtIndex:0 withObject:[@[@"x"] mutableCopy]];
        [view reloadSections:[NSIndexSet indexSetWithIndex:0]];
        [source.log removeObject:@"willDisplay 0.0"];
        CHECK(source.log.count == 0, @"%@", source.log);
        HostRunAnimationCompletions();
        CHECK([source.log isEqual:(@[@"didEndDisplaying 0.0", @"didEndDisplaying 0.1", @"didEndDisplaying 0.2"])], @"%@", source.log);
    });
    HostScenario("an update that does not add up raises UIKit's exception", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        NSException *exception = HostExceptionFrom(^{ [view insertItemsAtIndexPaths:@[Path(0, 0)]]; });
        CHECK([exception.name isEqual:NSInternalInconsistencyException]);
        CHECK([exception.reason isEqual:@"Invalid update: invalid number of items in section 0.  The number of items contained in an existing section after the update (3) must be equal to the number of items contained in that section before the update (3), plus or minus the number of items inserted or deleted from that section (1 inserted, 0 deleted) and plus or minus the number of items moved into or out of that section (0 moved in, 0 moved out)."], @"%@", exception.reason);
        view = HostCollectionView(source, HostRowLayout(40));
        exception = HostExceptionFrom(^{ [view insertSections:[NSIndexSet indexSetWithIndex:0]]; });
        CHECK([exception.reason hasPrefix:@"Invalid update: invalid number of sections.  The number of sections contained in the collection view after the update (1) must be equal"], @"%@", exception.reason);
        view = HostCollectionView(source, HostRowLayout(40));
        [[source.sections objectAtIndex:0] removeAllObjects]; // a section no operation mentions must not change either
        exception = HostExceptionFrom(^{ [view performBatchUpdates:nil completion:nil]; });
        CHECK([exception.reason hasPrefix:@"Invalid update: invalid number of items in section 0."], @"%@", exception.reason);
    });
    HostScenario("reloadData inside a batch is not lost", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        [view performBatchUpdates:^{
            [[source.sections objectAtIndex:0] replaceObjectAtIndex:0 withObject:@"changed"];
            [view reloadData];
        } completion:nil];
        HostRunAnimationCompletions();
        [view layoutIfNeeded];
        HostCheckConsistent(view, source, @"after");
    });
    HostScenario("pinned headers and footers", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@20, @20, @20]];
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        layout.headerReferenceSize = CGSizeMake(320, 30); layout.footerReferenceSize = CGSizeMake(320, 20);
        PSTCollectionView *view = HostCollectionView(source, layout); // each section is 850 high
        NSString *header = PSTCollectionElementKindSectionHeader, *footer = PSTCollectionElementKindSectionFooter;
        CGFloat (^top)(NSString *, NSInteger) = ^(NSString *kind, NSInteger section) { return CGRectGetMinY([view supplementaryViewForElementKind:kind atIndexPath:Path(section, 0)].frame); };
        view.contentOffset = CGPointMake(0, 100); [view layoutIfNeeded];
        CHECK(![view supplementaryViewForElementKind:header atIndexPath:Path(0, 0)], @"headers scroll away by default");
        layout.sectionHeadersPinToVisibleBounds = layout.sectionFootersPinToVisibleBounds = YES; [view layoutIfNeeded];
        CHECK(top(header, 0) == 100 && top(footer, 0) == 560, @"%g %g", top(header, 0), top(footer, 0));
        CHECK([view supplementaryViewForElementKind:header atIndexPath:Path(0, 0)].layer.zPosition > 0, @"pinned views float");
        view.contentOffset = CGPointMake(0, 835); [view layoutIfNeeded];
        CHECK(top(header, 0) == 820 && top(header, 1) == 850, @"the next header pushes: %g %g", top(header, 0), top(header, 1));
        CHECK(top(footer, 1) == 1295, @"%g", top(footer, 1));
        view.contentInset = UIEdgeInsetsMake(64, 0, 0, 0);
        view.contentOffset = CGPointMake(0, 900); [view layoutIfNeeded];
        CHECK(top(header, 1) == 964, @"below the inset: %g", top(header, 1));
        HostCheckConsistent(view, source, @"pinned");
        layout.sectionHeadersPinToVisibleBounds = NO; [view layoutIfNeeded];
        CHECK(![view supplementaryViewForElementKind:header atIndexPath:Path(1, 0)]);
    });
    HostScenario("hooks a subclass may call on super exist", ^{
        PSTCollectionViewLayout *layout = [PSTCollectionViewLayout new];
        CHECK(!layout.flipsHorizontallyInOppositeLayoutDirection && layout.developmentLayoutDirection == UIUserInterfaceLayoutDirectionLeftToRight);
        [layout prepareForAnimatedBoundsChange:CGRectZero];
        [layout finalizeAnimatedBoundsChange];
        CHECK([layout initialLayoutAttributesForAppearingSupplementaryElementOfKind:@"k" atIndexPath:Path(0, 0)] == nil);
        CHECK([layout finalLayoutAttributesForDisappearingSupplementaryElementOfKind:@"k" atIndexPath:Path(0, 0)] == nil);
        CHECK([layout initialLayoutAttributesForAppearingDecorationElementOfKind:@"k" atIndexPath:Path(0, 0)] == nil);
        CHECK([layout finalLayoutAttributesForDisappearingDecorationElementOfKind:@"k" atIndexPath:Path(0, 0)] == nil);
    });
    HostScenario("a layout outlives its collection view", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        @autoreleasepool { HostCollectionView(source, layout); }
        CHECK(layout.collectionView == nil);
        layout.itemSize = CGSizeMake(10, 10);
    });
    HostScenario("controller", ^{
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        PSTCollectionViewController *controller = [[PSTCollectionViewController alloc] initWithCollectionViewLayout:layout];
        CHECK(controller.collectionViewLayout == layout && controller.collectionView.collectionViewLayout == layout);
        CHECK(controller.clearsSelectionOnViewWillAppear);
        CHECK([[PSTCollectionViewController alloc] initWithNibName:nil bundle:nil].clearsSelectionOnViewWillAppear, @"defaults do not depend on the initialiser");
    });
    HostScenario("attributes", ^{
        PSTCollectionViewLayoutAttributes *attributes = [PSTCollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:Path(0, 0)];
        CHECK(attributes.representedElementKind == nil, @"nil for cells");
        attributes.frame = CGRectMake(10, 10, 20, 20);
        attributes.bounds = CGRectMake(0, 0, 40, 40);
        CHECK(CGRectEqualToRect(attributes.frame, CGRectMake(0, 0, 40, 40)) && CGRectEqualToRect(attributes.bounds, CGRectMake(0, 0, 40, 40)));
    });
    HostScenario("supplementaryViewForElementKind:atIndexPath:", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@1, @1]];
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        layout.headerReferenceSize = CGSizeMake(320, 30);
        PSTCollectionView *view = HostCollectionView(source, layout);
        CHECK([[(HostHeader *)[view supplementaryViewForElementKind:PSTCollectionElementKindSectionHeader atIndexPath:Path(1, 0)] text] isEqual:@"title 1"]);
        CHECK([view supplementaryViewForElementKind:PSTCollectionElementKindSectionFooter atIndexPath:Path(1, 0)] == nil);
    });
    return HostFinish();
} }
