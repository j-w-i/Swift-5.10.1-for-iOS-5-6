// UIRefreshControl: attachment, observer lifetime, valueChanged timing and insets.
#import <UIKit/UIKit.h>
#import "UICRefreshControl.h"
#import "check.h"

@interface Target : NSObject
@property(nonatomic) int fired; @property(nonatomic) BOOL refreshingWhenFired, endAtOnce;
@end
@implementation Target
- (void)changed:(UICRefreshControl *)c { self.fired++; self.refreshingWhenFired = c.refreshing; if (self.endAtOnce) [c endRefreshing]; }
@end
@interface UIScrollView (Backported) @property(nonatomic, strong) id refreshControl; @end
@interface UITableViewController (Backported) @property(nonatomic, strong) id refreshControl; @end

static CGFloat Top(UIScrollView *s) { return s.contentInset.top; }
static void Pull(UIScrollView *s, CGFloat y) { s.dragging = YES; s.contentOffset = CGPointMake(0, y); }
static void Release(UIScrollView *s, CGFloat y) { s.dragging = NO; s.contentOffset = CGPointMake(0, y); }

int main(void) { @autoreleasepool {
    UICInstallRefreshControl();
    // The pre-iOS 10 idiom: a plain subview.
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 200, 400)];
    scroll.contentInset = UIEdgeInsetsMake(64, 0, 0, 0);
    scroll.contentOffset = CGPointMake(0, -64);
    UICRefreshControl *control = [UICRefreshControl new];
    Target *target = [Target new];
    [control addTarget:target action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:control];
    CHECK(NSEqualRects(control.frame, CGRectMake(0, -60, 200, 60)));

    Pull(scroll, -100);
    CHECK(target.fired == 0);
    Pull(scroll, -130);
    CHECK(target.fired == 1 && target.refreshingWhenFired, "fires while the finger is down");
    CHECK(Top(scroll) == 64, "no inset change under the finger: %g", Top(scroll));
    Pull(scroll, -140);
    CHECK(target.fired == 1);
    Release(scroll, -135);
    CHECK(Top(scroll) == 124 && scroll.contentOffset.y == -124, "control stays visible: %g %g", Top(scroll), scroll.contentOffset.y);
    [control endRefreshing];
    CHECK(!control.refreshing && Top(scroll) == 64 && scroll.contentOffset.y == -64);
    Pull(scroll, -130); Release(scroll, -64);
    CHECK(target.fired == 2);
    [control endRefreshing];
    [control endRefreshing];
    CHECK(Top(scroll) == 64);

    // Ending inside the action, finger still down: one event per pull, no inset left behind.
    target.endAtOnce = YES; target.fired = 0;
    Pull(scroll, -130); Pull(scroll, -140);
    CHECK(target.fired == 1 && Top(scroll) == 64);
    Release(scroll, -64); Pull(scroll, -130);
    CHECK(target.fired == 2);
    Release(scroll, -64); target.endAtOnce = NO;

    // Programmatic refresh: no event, no scrolling; an inset the app set meanwhile is kept.
    target.fired = 0;
    [control beginRefreshing];
    CHECK(control.refreshing && target.fired == 0 && Top(scroll) == 124 && scroll.contentOffset.y == -64);
    scroll.contentInset = UIEdgeInsetsMake(10, 0, 0, 0);
    [control endRefreshing];
    CHECK(Top(scroll) == 10);
    [control beginRefreshing];
    [control removeFromSuperview];
    CHECK(Top(scroll) == 10 && ![(id)scroll observationInfo], "removal takes the inset (%g) and the observer (%p) along", Top(scroll), [(id)scroll observationInfo]);

    // A refresh the app started ends while the user is pulling: that pull must not start the next one by itself.
    scroll.contentInset = UIEdgeInsetsMake(0, 0, 0, 0); Release(scroll, 0);
    target.fired = 0;
    [scroll addSubview:control];
    [control beginRefreshing];
    Pull(scroll, -90);
    [control endRefreshing];
    Pull(scroll, -91);
    CHECK(target.fired == 0 && !control.refreshing, "fired %d", target.fired);
    Release(scroll, 0); Pull(scroll, -90);
    CHECK(target.fired == 1);
    Release(scroll, 0); [control endRefreshing]; [control removeFromSuperview];

    // The property, on scroll views and table view controllers.
    UICRefreshControl *second = [UICRefreshControl new];
    scroll.refreshControl = control; scroll.refreshControl = second;
    CHECK(control.superview == nil && second.superview == scroll && scroll.refreshControl == second);
    scroll.refreshControl = nil;
    CHECK(second.superview == nil && ![(id)scroll observationInfo]);
    UITableViewController *table = [UITableViewController new];
    CHECK(table.refreshControl == nil);
    table.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    table.refreshControl = second;
    CHECK(table.refreshControl == second && second.superview == table.tableView);

    // A scroll view deallocated with its control must not leave an observer registered.
    void *leaked = NULL; __weak id gone = nil;
    @autoreleasepool {
        UIScrollView *shortLived = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 200, 400)];
        shortLived.refreshControl = [UICRefreshControl new];
        CHECK([(id)shortLived observationInfo] != NULL);
        [shortLived.refreshControl beginRefreshing];
        gone = shortLived; leaked = (__bridge void *)shortLived;
        shortLived = nil;
    }
    CHECK(gone == nil);
    extern void *UICHostObservationInfoAtDealloc; extern int UICHostScrollDeallocs;
    CHECK(UICHostScrollDeallocs == 1 && UICHostObservationInfoAtDealloc == NULL, "observer outlived its scroll view");
    FINISH("refresh control");
} }
