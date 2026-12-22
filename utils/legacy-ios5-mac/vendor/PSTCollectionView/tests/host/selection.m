// Selection: UIKit's documented rules for user taps and for the programmatic calls, which never notify the delegate.
#import "HostTest.h"

static NSString *Events(HostSource *source) {
    NSMutableArray *events = [NSMutableArray array];
    for (NSString *event in source.log)
        if (![event hasPrefix:@"willDisplay"] && ![event hasPrefix:@"didEndDisplaying"]) [events addObject:event];
    [source.log removeAllObjects];
    return [events componentsJoinedByString:@", "];
}
static BOOL Selected(PSTCollectionView *view, NSInteger item) { return [view cellForItemAtIndexPath:Path(0, item)].selected; }

/// Adds the editing-menu delegate methods, for item 1 only and without paste.
@interface MenuSource : HostSource @end
@implementation MenuSource
- (BOOL)collectionView:(PSTCollectionView *)view shouldShowMenuForItemAtIndexPath:(NSIndexPath *)path { return path.row == 1; }
- (BOOL)collectionView:(PSTCollectionView *)view canPerformAction:(SEL)action forItemAtIndexPath:(NSIndexPath *)path withSender:(id)sender { return action != @selector(paste:); }
- (void)collectionView:(PSTCollectionView *)view performAction:(SEL)action forItemAtIndexPath:(NSIndexPath *)path withSender:(id)sender {
    [self.log addObject:[NSString stringWithFormat:@"%@%d", NSStringFromSelector(action), (int)path.row]];
}
@end

int main(void) { @autoreleasepool {
    HostSource *source = [[HostSource alloc] initWithCounts:@[@30, @3]];
    PSTCollectionViewFlowLayout *layout = HostRowLayout(40);
    layout.headerReferenceSize = CGSizeMake(320, 40); // item n of section 0 spans y = 40(n + 1) ... 40(n + 2)
    PSTCollectionView *view = HostCollectionView(source, layout);
    CGPoint header = CGPointMake(100, 20), first = CGPointMake(100, 60), second = CGPointMake(100, 100);
    Events(source);

    HostScenario("indexPathForItemAtPoint finds items only", ^{
        CHECK([[view indexPathForItemAtPoint:first] isEqual:Path(0, 0)]);
        CHECK([[view indexPathForItemAtPoint:CGPointMake(100, 79.5)] isEqual:Path(0, 0)], @"the item under the point, not the next one");
        CHECK([view indexPathForItemAtPoint:header] == nil, @"a header is not an item");
        CHECK([view indexPathForItemAtPoint:CGPointMake(100, -20)] == nil);
    });
    HostScenario("tapping a header selects nothing", ^{
        HostTouch(view, header, header);
        CHECK([Events(source) isEqual:@""] && view.indexPathsForSelectedItems.count == 0);
    });
    HostScenario("single selection replaces the previous item", ^{
        HostTouch(view, first, first);
        NSString *events = Events(source);
        CHECK([events rangeOfString:@"shouldSelect 0.0, didSelect 0.0"].length, @"%@", events);
        HostTouch(view, second, second);
        events = Events(source);
        CHECK([events rangeOfString:@"shouldSelect 0.1, didDeselect 0.0, didSelect 0.1"].length, @"%@", events);
        CHECK([view.indexPathsForSelectedItems isEqual:@[Path(0, 1)]] && Selected(view, 1) && !Selected(view, 0));
    });
    HostScenario("a refused selection leaves the previous one", ^{
        source.refuseSelection = YES;
        HostTouch(view, first, first);
        source.refuseSelection = NO;
        CHECK([Events(source) rangeOfString:@"didDeselect"].length == 0);
        CHECK([view.indexPathsForSelectedItems isEqual:@[Path(0, 1)]] && Selected(view, 1) && !Selected(view, 0));
    });
    HostScenario("programmatic selection is silent", ^{
        [view selectItemAtIndexPath:Path(0, 2) animated:NO scrollPosition:PSTCollectionViewScrollPositionNone];
        CHECK([Events(source) isEqual:@""], @"delegate was notified");
        CHECK([view.indexPathsForSelectedItems isEqual:@[Path(0, 2)]] && Selected(view, 2) && !Selected(view, 1));
        view.allowsSelection = NO;
        [view selectItemAtIndexPath:Path(0, 3) animated:NO scrollPosition:PSTCollectionViewScrollPositionNone];
        view.allowsSelection = YES;
        CHECK([view.indexPathsForSelectedItems isEqual:@[Path(0, 2)]], @"no effect while selection is not allowed");
    });
    HostScenario("selecting a selected item keeps it; nil clears", ^{
        view.allowsMultipleSelection = YES;
        [view selectItemAtIndexPath:Path(0, 3) animated:NO scrollPosition:PSTCollectionViewScrollPositionNone];
        [view selectItemAtIndexPath:Path(0, 3) animated:NO scrollPosition:PSTCollectionViewScrollPositionNone];
        CHECK(view.indexPathsForSelectedItems.count == 2 && Selected(view, 2) && Selected(view, 3));
        [view selectItemAtIndexPath:nil animated:NO scrollPosition:PSTCollectionViewScrollPositionNone];
        CHECK(view.indexPathsForSelectedItems.count == 0 && !Selected(view, 2) && !Selected(view, 3));
        CHECK([Events(source) isEqual:@""]);
    });
    HostScenario("a tap toggles in multiple selection, if the delegate agrees", ^{
        HostTouch(view, first, first);
        Events(source);
        source.refuseDeselection = YES;
        HostTouch(view, first, first);
        source.refuseDeselection = NO;
        NSString *events = Events(source);
        CHECK([events rangeOfString:@"shouldDeselect 0.0"].length && ![events rangeOfString:@"didDeselect"].length, @"%@", events);
        CHECK(Selected(view, 0));
        HostTouch(view, first, first);
        events = Events(source);
        CHECK([events rangeOfString:@"shouldDeselect 0.0, didDeselect 0.0"].length, @"%@", events);
        CHECK(!Selected(view, 0) && view.indexPathsForSelectedItems.count == 0);
    });
    HostScenario("highlighting ends with the touch; a selected cell keeps the look", ^{
        PSTCollectionViewCell *cell = [view cellForItemAtIndexPath:Path(0, 4)];
        cell.selectedBackgroundView = [UIView new];
        CGPoint point = CGPointMake(100, 220);
        HostTouch(view, point, point);
        CHECK(cell.selected && !cell.highlighted && cell.selectedBackgroundView.alpha == 1);
        HostTouch(view, point, point);
        CHECK(!cell.selected && !cell.highlighted && cell.selectedBackgroundView.alpha == 0, @"selected=%d highlighted=%d alpha=%g", cell.selected, cell.highlighted, cell.selectedBackgroundView.alpha);
    });
    HostScenario("a long press offers the delegate's editing actions", ^{
        CHECK(view.gestureRecognizers.count == 0, @"no recogniser for a delegate without menus");
        MenuSource *menuSource = [[MenuSource alloc] initWithCounts:@[@5]];
        PSTCollectionView *menuView = HostCollectionView(menuSource, HostRowLayout(40));
        UIMenuController *menu = [UIMenuController sharedMenuController];
        UILongPressGestureRecognizer *press = [menuView.gestureRecognizers lastObject];
        PSTCollectionViewCell *cell = [menuView cellForItemAtIndexPath:Path(0, 1)];
        press.state = UIGestureRecognizerStateBegan;
        press.location = CGPointMake(10, 10);
        CHECK(![press fire], @"without a menu the press must fail, or the scroll view could not pan");
        CHECK(!menu.menuVisible, @"refused for item 0");
        void (^touchAndHold)(CGPoint) = ^(CGPoint point) {
            UITouch *touch = [UITouch new]; touch.location = press.location = point;
            [menuView touchesBegan:[NSSet setWithObject:touch] withEvent:nil];
            [press fire];
            [menuView touchesEnded:[NSSet setWithObject:touch] withEvent:nil];
        };
        touchAndHold(CGPointMake(10, 10));
        CHECK([menuView.indexPathsForSelectedItems isEqual:@[Path(0, 0)]], @"a long touch selects when there is no menu");
        CHECK(![cell canPerformAction:@selector(copy:) withSender:nil], @"no menu, no actions");
        touchAndHold(CGPointMake(10, 50));
        CHECK([menuView.indexPathsForSelectedItems isEqual:@[Path(0, 0)]] && Selected(menuView, 0) && !cell.highlighted, @"the menu's touch does not select");
        CHECK(menu.menuVisible);
        CHECK([cell canPerformAction:@selector(copy:) withSender:menu] && ![cell canPerformAction:@selector(paste:) withSender:menu]);
        [menuSource.log removeAllObjects];
        [cell copy:menu];
        CHECK([Events(menuSource) isEqual:@"copy:1"]);
        [menu setMenuVisible:NO animated:NO];
        CHECK(![cell canPerformAction:@selector(copy:) withSender:nil] && ![cell canBecomeFirstResponder]);
    });
    return HostFinish();
} }
