// What apps do around an update: change layout metrics or invalidate in the same turn, reload inside a batch, and
// start the next update from a completion handler.
#import "HostTest.h"

static NSMutableArray *Items(HostSource *source) { return [source.sections objectAtIndex:0]; }
static void Settle(PSTCollectionView *view) {
    [view layoutIfNeeded];
    HostRunAnimationCompletions();
    [view layoutIfNeeded];
}

/// Names a private helper of its own the way app code does.
@interface AppController : PSTCollectionViewController
@property (nonatomic) int setups;
@end
@implementation AppController
- (void)commonSetup { self.setups++; }
@end
@interface AppCell : PSTCollectionViewCell
@property (nonatomic) int updates;
@end
@implementation AppCell
- (void)updateHighlightedAppearance { self.updates++; }
@end

int main(void) { @autoreleasepool {
    HostScenario("a metric changed before an insert keeps the counts from before it", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        PSTCollectionView *view = HostCollectionView(source, layout);
        layout.itemSize = CGSizeMake(320, 60);
        [Items(source) addObject:@"new"];
        [view insertItemsAtIndexPaths:@[Path(0, 3)]];
        Settle(view);
        HostCheckConsistent(view, source, @"after");
    });
    HostScenario("a metric changed inside a batch", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
        PSTCollectionView *view = HostCollectionView(source, layout);
        [view performBatchUpdates:^{
            [Items(source) removeObjectAtIndex:0];
            layout.itemSize = CGSizeMake(320, 60);
            [view deleteItemsAtIndexPaths:@[Path(0, 0)]];
        } completion:nil];
        Settle(view);
        HostCheckConsistent(view, source, @"after");
    });
    HostScenario("the layout invalidated inside a batch", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3, @4]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        [view performBatchUpdates:^{
            [source.sections removeObjectAtIndex:1];
            [view.collectionViewLayout invalidateLayout];
            [view deleteSections:[NSIndexSet indexSetWithIndex:1]];
        } completion:nil];
        Settle(view);
        HostCheckConsistent(view, source, @"after");
    });
    for (int animated = 0; animated < 2; animated++) HostScenario(animated ? "reloadData in a batch that also changes counts" : "the same without animation", ^{
        [UIView setAnimationsEnabled:animated];
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        __block int completions = 0;
        [view performBatchUpdates:^{
            [Items(source) addObject:@"new"];
            [view reloadData];
        } completion:^(BOOL finished) { completions++; }];
        Settle(view);
        [UIView setAnimationsEnabled:YES];
        CHECK(completions == 1, @"%d completions", completions);
        HostCheckConsistent(view, source, @"after");
        // Nothing of the abandoned batch is left over for the next one.
        [Items(source) removeObjectAtIndex:0];
        [view deleteItemsAtIndexPaths:@[Path(0, 0)]];
        Settle(view);
        HostCheckConsistent(view, source, @"next update");
    });
    for (int animated = 0; animated < 2; animated++) HostScenario(animated ? "a completion starts the next update" : "the same without animation", ^{
        [UIView setAnimationsEnabled:animated];
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        [Items(source) addObject:@"first"];
        [view performBatchUpdates:^{ [view insertItemsAtIndexPaths:@[Path(0, 3)]]; } completion:^(BOOL finished) {
            [Items(source) addObject:@"second"];
            [view insertItemsAtIndexPaths:@[Path(0, 4)]];
        }];
        Settle(view);
        Settle(view);
        [UIView setAnimationsEnabled:YES];
        HostCheckConsistent(view, source, @"after");
        [Items(source) removeObjectAtIndex:0];
        [view deleteItemsAtIndexPaths:@[Path(0, 0)]];
        Settle(view);
        HostCheckConsistent(view, source, @"next update");
    });
    HostScenario("a new data source is not held to the counts of the old one", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@3]], *other = [[HostSource alloc] initWithCounts:@[@5]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        view.dataSource = other;
        [view performBatchUpdates:nil completion:nil];
        Settle(view);
        CHECK(view.visibleCells.count == 5, @"%d cells", (int)view.visibleCells.count);
    });
    HostScenario("an update while an item is touched", ^{
        HostSource *source = [[HostSource alloc] initWithCounts:@[@5]];
        PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
        UITouch *touch = [UITouch new]; touch.location = CGPointMake(10, 50); // item 1
        [view touchesBegan:[NSSet setWithObject:touch] withEvent:nil];
        CHECK([view cellForItemAtIndexPath:Path(0, 1)].highlighted);
        [Items(source) insertObject:@"new" atIndex:0];
        [view insertItemsAtIndexPaths:@[Path(0, 0)]];
        Settle(view);
        [view touchesEnded:[NSSet setWithObject:touch] withEvent:nil];
        for (PSTCollectionViewCell *cell in view.visibleCells) CHECK(!cell.highlighted, @"%@ stays highlighted", [(HostCell *)cell text]);
        [view reloadItemsAtIndexPaths:view.indexPathsForVisibleItems];
        Settle(view);
        for (PSTCollectionViewCell *cell in view.visibleCells) CHECK(!cell.highlighted, @"%@ is highlighted again", [(HostCell *)cell text]);
    });
    HostScenario("internal helpers do not collide with an app's own", ^{
        AppController *controller = [[AppController alloc] initWithCollectionViewLayout:HostRowLayout(40)];
        CHECK(controller.clearsSelectionOnViewWillAppear && controller.setups == 0, @"%d", controller.setups);
        AppCell *cell = [[AppCell alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
        cell.selectedBackgroundView = [UIView new];
        cell.selected = YES;
        CHECK(cell.selectedBackgroundView.alpha == 1 && cell.updates == 0, @"%d", cell.updates);
    });
    return HostFinish();
} }
