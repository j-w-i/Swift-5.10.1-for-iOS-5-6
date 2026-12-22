// The compositional layout on the vendored PSTCollectionView: what is on screen has to match
// the layout after scrolling, updates and size changes, and nothing may outlive its view.
#import "HostTest.h"
#import "IBPNSCollectionLayoutForwardCompatibility.h"

static int liveObjects;
@interface Cell : UICollectionViewCell
@property (nonatomic, copy) NSString *text;
@end
@implementation Cell
- (id)initWithFrame:(CGRect)frame { if ((self = [super initWithFrame:frame])) liveObjects++; return self; }
- (void)dealloc { liveObjects--; }
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(MIN(size.width, 320), 30 + self.text.integerValue % 7 * 15); }
@end

@interface Source : NSObject <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic) NSMutableArray<NSMutableArray<NSString *> *> *sections; // each item is a unique number
@property (nonatomic) NSCountedSet *requests;
@property (nonatomic) NSInteger nextItem;
@end
@implementation Source
- (id)init {
    if ((self = [super init])) { _sections = [NSMutableArray array]; _requests = [NSCountedSet set]; liveObjects++; }
    return self;
}
- (void)dealloc { liveObjects--; }
- (NSString *)newItem { return [NSString stringWithFormat:@"%ld", (long)self.nextItem++]; }
- (void)addSectionWithItems:(NSInteger)count {
    [self.sections addObject:[NSMutableArray array]];
    while (count-- > 0) [self.sections.lastObject addObject:[self newItem]];
}
- (NSString *)itemAt:(NSIndexPath *)path { return [[self.sections objectAtIndex:path.section] objectAtIndex:path.item]; }
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)view { return self.sections.count; }
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return [[self.sections objectAtIndex:section] count]; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    Cell *cell = [view dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:path];
    cell.text = [self itemAt:path];
    [self.requests addObject:cell.text];
    return cell;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)view viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    return [view dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"view" forIndexPath:path];
}
@end

static NSCollectionLayoutSize *Size(NSCollectionLayoutDimension *width, NSCollectionLayoutDimension *height) { return [NSCollectionLayoutSize sizeWithWidthDimension:width heightDimension:height]; }
static NSCollectionLayoutDimension *Full(void) { return [NSCollectionLayoutDimension fractionalWidthDimension:1]; }
static NSCollectionLayoutDimension *Points(CGFloat v) { return [NSCollectionLayoutDimension absoluteDimension:v]; }
static NSCollectionLayoutDimension *About(CGFloat v) { return [NSCollectionLayoutDimension estimatedDimension:v]; }
static NSCollectionLayoutSection *Section(NSCollectionLayoutDimension *width, NSCollectionLayoutDimension *height) { // one item per group
    return [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:Size(width, height)
                                                                                                    subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:Size(Full(), height)]]]];
}
static NSCollectionLayoutSection *Carousel(NSCollectionLayoutDimension *height) {
    NSCollectionLayoutSection *section = Section(Points(100), height);
    section.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
    return section;
}
static NSCollectionLayoutBoundarySupplementaryItem *Boundary(NSString *kind, NSRectAlignment alignment, BOOL pinned) {
    NSCollectionLayoutBoundarySupplementaryItem *item = [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:Size(Full(), Points(20)) elementKind:kind alignment:alignment];
    item.pinToVisibleBounds = pinned;
    return item;
}
static UICollectionViewCompositionalLayout *Layout(NSCollectionLayoutSection *section) {
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSection:section];
    [layout registerClass:[UICollectionReusableView class] forDecorationViewOfKind:@"background"];
    return layout;
}
static UICollectionView *Show(UICollectionViewLayout *layout, Source *source) {
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[Cell class] forCellWithReuseIdentifier:@"cell"];
    for (NSString *kind in @[@"top", @"header", @"footer"]) [view registerClass:[UICollectionReusableView class] forSupplementaryViewOfKind:kind withReuseIdentifier:@"view"];
    view.dataSource = source;
    view.delegate = source;
    [view layoutIfNeeded];
    return view;
}
static UICollectionView *Scroller(UICollectionView *view) {
    UICollectionView *found = nil;
    for (UIView *subview in view.subviews) {
        if (![subview isKindOfClass:[UICollectionView class]]) continue;
        CHECK(!found, @"more than one embedded scroll view");
        found = (UICollectionView *)subview;
    }
    return found;
}
static void ScrollTo(UICollectionView *view, CGFloat y) { view.contentOffset = CGPointMake(0, y); [view layoutIfNeeded]; }

/// The views on screen are exactly the elements the layout has there, each in its place.
static void CheckScreen(UICollectionView *view, Source *source, NSString *context) {
    NSUInteger expected = 0, shown = 0;
    for (UICollectionViewLayoutAttributes *attributes in [view.collectionViewLayout layoutAttributesForElementsInRect:view.bounds]) {
        expected++;
        UICollectionReusableView *element = nil;
        if (attributes.representedElementCategory == UICollectionElementCategoryCell) {
            element = [view cellForItemAtIndexPath:attributes.indexPath];
            CHECK([[(Cell *)element text] isEqualToString:[source itemAt:attributes.indexPath]], @"%@: wrong cell for %@", context, attributes);
        } else if (attributes.representedElementCategory == UICollectionElementCategorySupplementaryView) {
            element = [view supplementaryViewForElementKind:attributes.representedElementKind atIndexPath:attributes.indexPath];
        } else {
            continue; // decoration views cannot be looked up
        }
        CHECK(CGRectEqualToRect(element.frame, attributes.frame), @"%@: %@ is at %@", context, attributes, NSStringFromCGRect(element.frame));
    }
    for (UIView *subview in view.subviews) if ([subview isKindOfClass:[UICollectionReusableView class]] && !subview.hidden) shown++;
    CHECK(shown == expected, @"%@: %d views for %d elements", context, (int)shown, (int)expected);
    CHECK(CGSizeEqualToSize(view.contentSize, [view.collectionViewLayout collectionViewContentSize]), @"%@: content size %@", context, NSStringFromCGSize(view.contentSize));
}

static void RandomChanges(unsigned seed) {
    srandom(seed);
    Source *source = [Source new];
    for (int i = 0; i < 4; i++) [source addSectionWithItems:random() % 12];
    UICollectionViewCompositionalLayoutConfiguration *configuration = [UICollectionViewCompositionalLayoutConfiguration new];
    configuration.interSectionSpacing = 7;
    configuration.boundarySupplementaryItems = @[Boundary(@"top", NSRectAlignmentTop, seed % 2)];
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index, id<IBPNSCollectionLayoutEnvironment> environment) {
        NSCollectionLayoutSection *section = Section(Full(), index % 2 ? About(44) : Points(50));
        section.boundarySupplementaryItems = @[Boundary(@"header", NSRectAlignmentTop, YES), Boundary(@"footer", NSRectAlignmentBottom, seed % 4 == 0)];
        section.decorationItems = @[[NSCollectionLayoutDecorationItem backgroundDecorationItemWithElementKind:@"background"]];
        if (seed % 3 == 0) section.visibleItemsInvalidationHandler = ^(NSArray *items, CGPoint offset, id<IBPNSCollectionLayoutEnvironment> e) {
            for (id<IBPNSCollectionLayoutVisibleItem> item in items) item.alpha = 0.9;
        };
        return section;
    } configuration:configuration];
    [layout registerClass:[UICollectionReusableView class] forDecorationViewOfKind:@"background"];
    UICollectionView *view = Show(layout, source);
    for (int step = 0; step < 25; step++) {
        NSInteger s = random() % source.sections.count, action = random() % 6;
        NSMutableArray *items = [source.sections objectAtIndex:s];
        if (action == 0) {
            NSInteger at = random() % (items.count + 1);
            [items insertObject:[source newItem] atIndex:at];
            [view insertItemsAtIndexPaths:@[Path(s, at)]];
        } else if (action == 1 && items.count > 0) {
            NSInteger at = random() % items.count;
            [items removeObjectAtIndex:at];
            [view deleteItemsAtIndexPaths:@[Path(s, at)]];
        } else if (action == 2) {
            [source.sections insertObject:[@[[source newItem], [source newItem]] mutableCopy] atIndex:s];
            [view insertSections:[NSIndexSet indexSetWithIndex:s]];
        } else if (action == 3 && source.sections.count > 1) {
            [source.sections removeObjectAtIndex:s];
            [view deleteSections:[NSIndexSet indexSetWithIndex:s]];
        } else if (action == 4) {
            view.frame = CGRectMake(0, 0, random() % 2 ? 320 : 480, 480);
        } else {
            [view reloadData];
        }
        [view layoutIfNeeded];
        HostRunAnimationCompletions();
        ScrollTo(view, random() % (NSInteger)MAX(1, view.contentSize.height - view.bounds.size.height + 1));
        CheckScreen(view, source, [NSString stringWithFormat:@"seed %u, step %d, action %d", seed, step, (int)action]);
    }
}

int main(void) {
    HostScenario("scrolling estimated rows", ^{
        Source *source = [Source new];
        [source addSectionWithItems:40]; [source addSectionWithItems:40];
        UICollectionView *view = Show(Layout(Section(Full(), About(44))), source);
        for (CGFloat y = 0; y < 3000; y += 37) { ScrollTo(view, y); CheckScreen(view, source, [NSString stringWithFormat:@"y %g", y]); }
        for (NSString *item in source.requests) CHECK([source.requests countForObject:item] <= 2, @"%@ requested more than to measure and to show it", item);
    });
    HostScenario("random updates, size changes and scrolling", ^{
        for (unsigned seed = 1; seed <= 60; seed++) @autoreleasepool { RandomChanges(seed); }
    });
    HostScenario("carousel growing with its cells", ^{
        Source *source = [Source new];
        [source addSectionWithItems:20]; [source addSectionWithItems:5];
        UICollectionView *view = Show([[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index, id<IBPNSCollectionLayoutEnvironment> environment) {
            return index ? Section(Full(), Points(50)) : Carousel(About(120)); // cells are 30 to 120 tall
        }], source);
        UICollectionView *scroller = Scroller(view);
        for (CGFloat x = 0; x < 1700; x += 60) {
            scroller.contentOffset = CGPointMake(x, 0);
            for (int pass = 0; pass < 2; pass++) [view layoutIfNeeded]; // the outer view follows in the next pass
            for (UIView *cell in scroller.visibleCells) CHECK(CGRectGetMaxY(cell.frame) <= scroller.frame.size.height, @"x %g: a cell is taller than its section", x);
            CHECK([view cellForItemAtIndexPath:Path(1, 0)].frame.origin.y == CGRectGetMaxY(scroller.frame), @"x %g: the next section follows", x);
        }
        scroller.contentOffset = CGPointZero;
        [view.collectionViewLayout invalidateLayout];
        for (int pass = 0; pass < 2; pass++) [view layoutIfNeeded];
        scroller = Scroller(view);
        CHECK(scroller.frame.size.height == 75, @"measured again: %g", scroller.frame.size.height);
        // The embedded view is laid out while the outer one still waits for its own preparation.
        [view.collectionViewLayout invalidateLayout];
        [source.sections removeLastObject];
        scroller.contentOffset = CGPointMake(300, 0);
        [scroller layoutIfNeeded];
        for (int pass = 0; pass < 2; pass++) [view layoutIfNeeded];
        CHECK(view.contentSize.height == 120, @"stale content size %@", NSStringFromCGSize(view.contentSize));
    });
    HostScenario("ownership", ^{
        UICollectionViewCompositionalLayout *kept = Layout(Carousel(Points(60)));
        __weak id weakLayout, weakScroller;
        @autoreleasepool {
            Source *source = [Source new];
            [source addSectionWithItems:10];
            NSCollectionLayoutSection *section = Carousel(About(60));
            section.decorationItems = @[[NSCollectionLayoutDecorationItem backgroundDecorationItemWithElementKind:@"background"]];
            section.visibleItemsInvalidationHandler = ^(NSArray *items, CGPoint offset, id<IBPNSCollectionLayoutEnvironment> environment) {};
            UICollectionViewCompositionalLayout *layout = Layout(section);
            UICollectionView *view = Show(layout, source);
            weakLayout = layout; weakScroller = Scroller(view);
            CHECK(weakScroller, @"the section scrolls by itself");
            [view setCollectionViewLayout:kept animated:NO];
            [view layoutIfNeeded];
            CHECK([Scroller(view).visibleCells count] == 4, @"the new layout has its own scroll view");
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
        HostRunAnimationCompletions();
        CHECK(!weakLayout && !weakScroller, @"the replaced layout and its scroll view are gone");
        CHECK(!kept.collectionView && liveObjects == 0, @"a kept layout does not keep the view, its cells or its source: %d left", liveObjects);
    });
    return HostFinish();
}
