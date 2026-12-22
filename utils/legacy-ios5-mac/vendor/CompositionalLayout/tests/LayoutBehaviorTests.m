// Exact-geometry tests of the compositional layout, run on the host with UIKitStandIn.
// Expected values follow the iOS 13+ SDK header UICollectionViewCompositionalLayout.h;
// a test whose expectation the header does not settle says so.
#import <UIKit/UIKit.h>
#import "IBPNSCollectionLayoutForwardCompatibility.h"

static int failures, checks;
static NSString *currentTest;
static NSString *R(CGRect r) { return [NSString stringWithFormat:@"%.4g,%.4g %.4gx%.4g", r.origin.x, r.origin.y, r.size.width, r.size.height]; }
static void Equal(NSString *actual, NSString *expected, NSString *what) {
    checks++;
    if ([actual isEqualToString:expected]) return;
    failures++;
    printf("FAIL %s: %s\n    expected %s\n    actual   %s\n", currentTest.UTF8String, what.UTF8String, expected.UTF8String, actual.UTF8String);
}
static void True(BOOL condition, NSString *what) { Equal(condition ? @"yes" : @"no", @"yes", what); }

static BOOL cellsHaveConstraints = YES;
@interface SizedCell : UICollectionViewCell @property (nonatomic) CGSize fitting; @end
@implementation SizedCell
- (UIView *)contentView { return self; } // answers for its constraints as well
- (NSArray *)constraints { return cellsHaveConstraints ? @[@"constraint"] : @[]; }
- (CGSize)sizeThatFits:(CGSize)size { return self.fitting; }
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size { return cellsHaveConstraints ? self.fitting : CGSizeZero; }
@end
@interface TextView : UIView @end // 1000 points of text, 20 points a line
@implementation TextView
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size withHorizontalFittingPriority:(float)horizontal verticalFittingPriority:(float)vertical {
    return horizontal == 1000 ? CGSizeMake(size.width, ceil(1000 / size.width) * 20) : CGSizeMake(1000, 20);
}
@end
@interface TextCell : UICollectionViewCell @end
@implementation TextCell
- (UIView *)contentView { return [[TextView alloc] initWithFrame:self.bounds]; }
@end
@interface PreferringCell : UICollectionViewCell @end
@implementation PreferringCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)a {
    a = [a copy]; a.size = CGSizeMake(a.size.width, 70); return a;
}
@end

@interface Source : NSObject <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic) NSArray<NSNumber *> *counts;
@property (nonatomic) NSDictionary<NSNumber *, NSValue *> *fittingSizes; // by item, any section
@property (nonatomic) NSInteger cellRequests, scrolls, selections;
@end
@implementation Source
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)v { return self.counts.count; }
- (NSInteger)collectionView:(UICollectionView *)v numberOfItemsInSection:(NSInteger)s { return [[self.counts objectAtIndex:s] integerValue]; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)v cellForItemAtIndexPath:(NSIndexPath *)p {
    self.cellRequests++;
    UICollectionViewCell *cell = [v dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:p];
    if ([cell isKindOfClass:[SizedCell class]]) [(SizedCell *)cell setFitting:[[self.fittingSizes objectForKey:@(p.item)] CGSizeValue]];
    return cell;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)v viewForSupplementaryElementOfKind:(NSString *)k atIndexPath:(NSIndexPath *)p {
    return [v dequeueReusableSupplementaryViewOfKind:k withReuseIdentifier:@"view" forIndexPath:p];
}
- (void)scrollViewDidScroll:(id)scrollView { self.scrolls++; }
- (void)collectionView:(UICollectionView *)v didSelectItemAtIndexPath:(NSIndexPath *)p { self.selections++; }
@end

static NSCollectionLayoutDimension *W(CGFloat v) { return [NSCollectionLayoutDimension fractionalWidthDimension:v]; }
static NSCollectionLayoutDimension *H(CGFloat v) { return [NSCollectionLayoutDimension fractionalHeightDimension:v]; }
static NSCollectionLayoutDimension *A(CGFloat v) { return [NSCollectionLayoutDimension absoluteDimension:v]; }
static NSCollectionLayoutDimension *E(CGFloat v) { return [NSCollectionLayoutDimension estimatedDimension:v]; }
static NSCollectionLayoutSize *S(NSCollectionLayoutDimension *w, NSCollectionLayoutDimension *h) { return [NSCollectionLayoutSize sizeWithWidthDimension:w heightDimension:h]; }
static NSCollectionLayoutItem *Item(NSCollectionLayoutDimension *w, NSCollectionLayoutDimension *h) { return [NSCollectionLayoutItem itemWithLayoutSize:S(w, h)]; }
static NSCollectionLayoutSpacing *Fixed(CGFloat v) { return [NSCollectionLayoutSpacing fixedSpacing:v]; }
static NSCollectionLayoutSpacing *Flexible(CGFloat v) { return [NSCollectionLayoutSpacing flexibleSpacing:v]; }
static NSCollectionLayoutBoundarySupplementaryItem *Boundary(NSString *kind, CGFloat height, NSRectAlignment alignment) {
    return [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:S(W(1), A(height)) elementKind:kind alignment:alignment];
}
static NSCollectionLayoutSection *Rows(CGFloat height) { // full-width rows
    return [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(height)) subitems:@[Item(W(1), H(1))]]];
}

// The view refers to its source weakly, and embedded scroll views to the view; keep both alive.
static Source *source;
static UICollectionView *shownView;
static UICollectionView *Show(UICollectionViewCompositionalLayout *layout, NSArray *counts) {
    source = [Source new];
    source.counts = counts;
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[SizedCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    view.delegate = source;
    [view layoutIfNeeded];
    shownView = view;
    return view;
}
static UICollectionView *ShowSection(NSCollectionLayoutSection *section, NSInteger count) {
    return Show([[UICollectionViewCompositionalLayout alloc] initWithSection:section], @[@(count)]);
}
static UICollectionView *ShowGroup(NSCollectionLayoutGroup *group, NSInteger count) {
    return ShowSection([NSCollectionLayoutSection sectionWithGroup:group], count);
}
static NSString *Cells(UICollectionView *view, NSInteger section) {
    NSMutableArray *frames = [NSMutableArray array];
    for (NSInteger i = 0; i < [view numberOfItemsInSection:section]; i++) {
        [frames addObject:R([view.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:section]].frame)];
    }
    return [frames componentsJoinedByString:@" | "];
}
static NSString *Supplementary(UICollectionView *view, NSString *kind, NSInteger item, NSInteger section) {
    UICollectionViewLayoutAttributes *a = [view.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:kind atIndexPath:[NSIndexPath indexPathForItem:item inSection:section]];
    return a ? R(a.frame) : @"none";
}
static NSString *Displayed(UICollectionView *view, NSString *kind, NSInteger section) {
    for (UICollectionViewLayoutAttributes *a in view.displayedAttributes) {
        if ([a.representedElementKind isEqualToString:kind] && a.indexPath.section == section) return R(a.frame);
    }
    return @"none";
}
static NSString *Content(UICollectionView *view) { return [NSString stringWithFormat:@"%gx%g", view.contentSize.width, view.contentSize.height]; }
static UICollectionView *Scroller(UICollectionView *view) {
    for (UIView *subview in view.subviews) if ([subview isKindOfClass:[UICollectionView class]]) return (UICollectionView *)subview;
    return nil;
}
static void ScrollTo(UICollectionView *view, CGFloat x, CGFloat y) { view.contentOffset = CGPointMake(x, y); [view layoutIfNeeded]; }

#pragma mark - Groups

static void testFractionalGrid(void) {
    NSCollectionLayoutItem *item = Item(W(0.2), H(1));
    item.contentInsets = NSDirectionalEdgeInsetsMake(5, 5, 5, 5);
    UICollectionView *view = ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), W(0.2)) subitems:@[item]], 6);
    Equal(Cells(view, 0), @"5,5 54x54 | 69,5 54x54 | 133,5 54x54 | 197,5 54x54 | 261,5 54x54 | 5,69 54x54", @"grid");
    Equal(Content(view), @"320x128", @"content");
}
static void testCountWithSpacing(void) {
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(44)) subitem:Item(W(1), H(1)) count:2];
    group.interItemSpacing = Fixed(10);
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
    section.interGroupSpacing = 10;
    section.contentInsets = NSDirectionalEdgeInsetsMake(0, 10, 0, 10);
    UICollectionView *view = ShowSection(section, 4);
    Equal(Cells(view, 0), @"10,0 145x44 | 165,0 145x44 | 10,54 145x44 | 165,54 145x44", @"two columns");
    Equal(Content(view), @"320x98", @"content");
}
static void testCountInsideGroupInsets(void) {
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(100)) subitem:Item(W(1), H(1)) count:3];
    group.contentInsets = NSDirectionalEdgeInsetsMake(10, 10, 10, 10);
    Equal(Cells(ShowGroup(group, 3), 0), @"10,10 100x80 | 110,10 100x80 | 210,10 100x80", @"equal shares of the inset width");
}
static void testVerticalCountEdgeSpacing(void) {
    NSCollectionLayoutItem *item = Item(W(1), H(1));
    item.edgeSpacing = [NSCollectionLayoutEdgeSpacing spacingForLeading:nil top:Fixed(5) trailing:nil bottom:Fixed(5)];
    Equal(Cells(ShowGroup([NSCollectionLayoutGroup verticalGroupWithLayoutSize:S(W(1), A(200)) subitem:item count:2], 2), 0),
          @"0,5 320x90 | 0,105 320x90", @"items stay equal");
}
static void testRepeatStopsAtGroupInsets(void) {
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(A(100), A(50)) subitems:@[Item(A(30), H(1))]];
    group.contentInsets = NSDirectionalEdgeInsetsMake(0, 10, 0, 10);
    Equal(Cells(ShowGroup(group, 3), 0), @"10,0 30x50 | 40,0 30x50 | 10,50 30x50", @"two fit in 80 points");
}
static void testNestedGroups(void) {
    NSCollectionLayoutItem *leading = Item(W(0.7), H(1));
    NSCollectionLayoutGroup *trailing = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:S(W(0.3), H(1)) subitem:Item(W(1), H(0.3)) count:2];
    UICollectionView *view = ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(200)) subitems:@[leading, trailing]], 4);
    Equal(Cells(view, 0), @"0,0 224x200 | 224,0 96x100 | 224,100 96x100 | 0,200 224x200", @"leading and trailing pair");
}
static void testInterItemSpacingBetweenNestedGroups(void) {
    NSCollectionLayoutGroup *column = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:S(A(100), H(1)) subitem:Item(W(1), H(1)) count:2];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(80)) subitems:@[column]];
    group.interItemSpacing = Fixed(10);
    Equal(Cells(ShowGroup(group, 6), 0), @"0,0 100x40 | 0,40 100x40 | 110,0 100x40 | 110,40 100x40 | 220,0 100x40 | 220,40 100x40", @"spacing applies to groups too");
}
static void testEdgeSpacingDoesNotAccumulateAcross(void) {
    NSCollectionLayoutItem *item = Item(A(100), A(40));
    item.edgeSpacing = [NSCollectionLayoutEdgeSpacing spacingForLeading:Fixed(5) top:Fixed(10) trailing:nil bottom:nil];
    Equal(Cells(ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(60)) subitems:@[item]], 3), 0),
          @"5,10 100x40 | 110,10 100x40 | 215,10 100x40", @"one row");
}
static void testFlexibleGaps(void) {
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(50)) subitems:@[Item(A(80), H(1))]];
    group.interItemSpacing = Flexible(10);
    Equal(Cells(ShowGroup(group, 3), 0), @"0,0 80x50 | 120,0 80x50 | 240,0 80x50", @"three fit, 40 points per gap");
}
static void testFlexibleEdges(void) {
    NSCollectionLayoutItem *item = Item(A(100), H(1));
    item.edgeSpacing = [NSCollectionLayoutEdgeSpacing spacingForLeading:Flexible(0) top:nil trailing:Flexible(0) bottom:nil];
    Equal(Cells(ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(50)) subitems:@[item, item]], 2), 0),
          @"3,0 100x50 | 109,0 100x50", @"three slots per row, whole points");
}
static void testFlexibleEdgeAcrossGroup(void) {
    NSCollectionLayoutItem *item = Item(A(320), A(20));
    item.edgeSpacing = [NSCollectionLayoutEdgeSpacing spacingForLeading:nil top:Flexible(0) trailing:nil bottom:nil];
    Equal(Cells(ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(60)) subitems:@[item]], 1), 0), @"0,40 320x20", @"pushed to the bottom");
}
static void testGroupEdgeSpacing(void) {
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(A(200), A(50)) subitems:@[Item(W(1), H(1))]];
    group.edgeSpacing = [NSCollectionLayoutEdgeSpacing spacingForLeading:Flexible(0) top:Fixed(5) trailing:Flexible(0) bottom:Fixed(5)];
    UICollectionView *view = ShowGroup(group, 2);
    Equal(Cells(view, 0), @"60,5 200x50 | 60,65 200x50", @"centered groups with space around them");
    Equal(Content(view), @"320x120", @"content");
}
static void testCustomGroup(void) {
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup customGroupWithLayoutSize:S(W(1), A(100)) itemProvider:^(id<IBPNSCollectionLayoutEnvironment> environment) {
        CGFloat width = environment.container.effectiveContentSize.width;
        return @[[NSCollectionLayoutGroupCustomItem customItemWithFrame:CGRectMake(0, 0, width / 2, 100) zIndex:3],
                 [NSCollectionLayoutGroupCustomItem customItemWithFrame:CGRectMake(width / 2, 50, width / 2, 50)]];
    }];
    UICollectionView *view = ShowGroup(group, 4);
    Equal(Cells(view, 0), @"0,0 160x100 | 160,50 160x50 | 0,100 160x100 | 160,150 160x50", @"frames");
    Equal([NSString stringWithFormat:@"%ld", (long)[view.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:2 inSection:0]].zIndex], @"3", @"zIndex");
}
static void testItemLargerThanGroup(void) {
    UICollectionView *view = ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(50)) subitems:@[Item(A(400), H(1))]], 2);
    Equal(Cells(view, 0), @"0,0 400x50 | 0,50 400x50", @"still laid out"); // the header gives no rule; not crashing is the point
    Equal(Content(view), @"320x100", @"content is as wide as the view");
}
static void testZeroSizedItemTerminates(void) {
    Equal(Cells(ShowGroup([NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(50)) subitems:@[Item(A(0), H(1))]], 1), 0), @"0,0 0x50", @"no endless repeat");
}

#pragma mark - Sections

static UICollectionViewCompositionalLayout *Layout(NSCollectionLayoutSection *section, void (^configure)(UICollectionViewCompositionalLayoutConfiguration *)) {
    UICollectionViewCompositionalLayoutConfiguration *configuration = [UICollectionViewCompositionalLayoutConfiguration new];
    if (configure) configure(configuration);
    return [[UICollectionViewCompositionalLayout alloc] initWithSection:section configuration:configuration];
}
static void testInterSectionSpacing(void) {
    UICollectionView *view = Show(Layout(Rows(50), ^(UICollectionViewCompositionalLayoutConfiguration *c) { c.interSectionSpacing = 20; }), @[@1, @1]);
    Equal(Cells(view, 1), @"0,70 320x50", @"second section");
    Equal(Content(view), @"320x120", @"between sections only");
}
static void testSectionInsetsWithHeaderAndFooter(void) {
    NSCollectionLayoutSection *section = Rows(50);
    section.contentInsets = NSDirectionalEdgeInsetsMake(10, 20, 10, 20);
    section.boundarySupplementaryItems = @[Boundary(@"header", 30, NSRectAlignmentTop), Boundary(@"footer", 40, NSRectAlignmentBottom)];
    UICollectionView *view = Show(Layout(section, nil), @[@2, @1]);
    Equal(Cells(view, 0), @"20,40 280x50 | 20,90 280x50", @"items");
    Equal(Supplementary(view, @"header", 0, 0), @"20,0 280x30", @"header follows the insets");
    Equal(Supplementary(view, @"footer", 0, 0), @"20,150 280x40", @"footer after the bottom inset");
    Equal(Supplementary(view, @"header", 0, 1), @"20,190 280x30", @"next section starts at the footer's end");
    Equal(Content(view), @"320x330", @"content");
}
static void testBoundaryOffsetAndOverlay(void) {
    NSCollectionLayoutSection *section = Rows(50);
    section.supplementariesFollowContentInsets = NO;
    section.contentInsets = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
    NSCollectionLayoutBoundarySupplementaryItem *badge = [NSCollectionLayoutBoundarySupplementaryItem
        boundarySupplementaryItemWithLayoutSize:S(A(40), A(20)) elementKind:@"badge" alignment:NSRectAlignmentTopTrailing absoluteOffset:CGPointMake(-5, 5)];
    badge.extendsBoundary = NO;
    section.boundarySupplementaryItems = @[badge];
    UICollectionView *view = ShowSection(section, 1);
    Equal(Supplementary(view, @"badge", 0, 0), @"275,5 40x20", @"offset from the section's corner");
    Equal(Cells(view, 0), @"20,0 280x50", @"items do not move");
}
static void testGlobalBoundaryItems(void) {
    UICollectionView *view = Show(Layout(Rows(50), ^(UICollectionViewCompositionalLayoutConfiguration *c) {
        c.boundarySupplementaryItems = @[Boundary(@"global-header", 30, NSRectAlignmentTop), Boundary(@"global-footer", 40, NSRectAlignmentBottom)];
    }), @[@1, @1]);
    Equal(Displayed(view, @"global-header", 0), @"0,0 320x30", @"header");
    Equal(Cells(view, 0), @"0,30 320x50", @"sections start below it");
    Equal(Displayed(view, @"global-footer", 0), @"0,130 320x40", @"footer");
    Equal(Content(view), @"320x170", @"content");
}
static void testDecorationItems(void) {
    NSCollectionLayoutSection *section = Rows(50);
    section.contentInsets = NSDirectionalEdgeInsetsMake(10, 10, 10, 10);
    NSCollectionLayoutDecorationItem *background = [NSCollectionLayoutDecorationItem backgroundDecorationItemWithElementKind:@"background"];
    background.contentInsets = NSDirectionalEdgeInsetsMake(4, 5, 6, 7);
    section.decorationItems = @[background, [NSCollectionLayoutDecorationItem backgroundDecorationItemWithElementKind:@"border"]];
    UICollectionView *view = Show(Layout(section, nil), @[@1, @1]);
    UICollectionViewLayout *layout = view.collectionViewLayout;
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:1];
    Equal(R([layout layoutAttributesForDecorationViewOfKind:@"background" atIndexPath:path].frame), @"5,74 308x60", @"lookup by kind");
    Equal(R([layout layoutAttributesForDecorationViewOfKind:@"border" atIndexPath:path].frame), @"0,70 320x70", @"a second decoration");
    Equal(Displayed(view, @"border", 1), @"0,70 320x70", @"both are displayed");
    True([layout layoutAttributesForItemAtIndexPath:path].zIndex == 1, @"items are promoted above the background");
    True([[layout layoutAttributesForElementsInRect:CGRectMake(100, 90, 1, 1)] count] == 3, @"cell, background and border at a point");
}
static void testItemBadges(void) {
    NSCollectionLayoutAnchor *corner = [NSCollectionLayoutAnchor layoutAnchorWithEdges:NSDirectionalRectEdgeTop | NSDirectionalRectEdgeTrailing fractionalOffset:CGPointMake(0.5, -0.5)];
    NSCollectionLayoutAnchor *container = [NSCollectionLayoutAnchor layoutAnchorWithEdges:NSDirectionalRectEdgeTop | NSDirectionalRectEdgeTrailing absoluteOffset:CGPointMake(10, -10)];
    NSCollectionLayoutAnchor *own = [NSCollectionLayoutAnchor layoutAnchorWithEdges:NSDirectionalRectEdgeBottom | NSDirectionalRectEdgeLeading];
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:S(A(100), H(1)) supplementaryItems:@[
        [NSCollectionLayoutSupplementaryItem supplementaryItemWithLayoutSize:S(A(20), A(20)) elementKind:@"badge" containerAnchor:corner],
        [NSCollectionLayoutSupplementaryItem supplementaryItemWithLayoutSize:S(A(20), A(20)) elementKind:@"tag" containerAnchor:container itemAnchor:own]]];
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), A(100)) subitems:@[item]]];
    section.contentInsets = NSDirectionalEdgeInsetsMake(50, 0, 0, 0);
    section.boundarySupplementaryItems = @[Boundary(@"header", 30, NSRectAlignmentTop)];
    UICollectionView *view = ShowSection(section, 2);
    Equal(Supplementary(view, @"badge", 1, 0), @"190,70 20x20", @"centered on the corner, below the header");
    Equal(Supplementary(view, @"tag", 0, 0), @"110,50 20x20", @"item anchor on container anchor plus offset");
}
static void testHorizontalScrollDirection(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup verticalGroupWithLayoutSize:S(A(100), H(1)) subitem:Item(W(1), H(1)) count:2]];
    section.contentInsets = NSDirectionalEdgeInsetsMake(0, 10, 0, 10);
    section.interGroupSpacing = 5;
    section.boundarySupplementaryItems = @[[NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:S(A(30), H(1)) elementKind:@"header" alignment:NSRectAlignmentLeading]];
    UICollectionView *view = Show(Layout(section, ^(UICollectionViewCompositionalLayoutConfiguration *c) { c.scrollDirection = UICollectionViewScrollDirectionHorizontal; }), @[@4]);
    Equal(Cells(view, 0), @"40,0 100x240 | 40,240 100x240 | 145,0 100x240 | 145,240 100x240", @"items after the leading header");
    Equal(Supplementary(view, @"header", 0, 0), @"0,0 30x480", @"header");
    Equal(Content(view), @"255x480", @"content");
}
static void testSectionProvider(void) {
    __block NSInteger withTraits = 0;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index, id<IBPNSCollectionLayoutEnvironment> environment) {
        if ([(id)environment.traitCollection isKindOfClass:[UITraitCollection class]]) withTraits++;
        return index == 1 ? nil : Rows(50 + index);
    }];
    source = [Source new];
    source.counts = @[@1, @1, @1];
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    view.traitCollection = [UITraitCollection new];
    view.dataSource = source;
    [view layoutIfNeeded];
    Equal(Cells(view, 2), @"0,50 320x52", @"a nil section takes no space"); // not settled by the header
    Equal([NSString stringWithFormat:@"%ld", (long)withTraits], @"3", @"the environment carries the view's trait collection");
}
static void testConfigurationIsCopied(void) {
    UICollectionViewCompositionalLayoutConfiguration *configuration = [UICollectionViewCompositionalLayoutConfiguration new];
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSection:Rows(50) configuration:configuration];
    configuration.interSectionSpacing = 99;
    Equal(Cells(Show(layout, @[@1, @1]), 1), @"0,50 320x50", @"changing the original has no effect");
}

#pragma mark - Scrolling

static void testPinnedHeaderAndFooter(void) {
    NSCollectionLayoutSection *section = Rows(100);
    NSCollectionLayoutBoundarySupplementaryItem *header = Boundary(@"header", 30, NSRectAlignmentTop), *footer = Boundary(@"footer", 20, NSRectAlignmentBottom);
    header.pinToVisibleBounds = footer.pinToVisibleBounds = YES;
    section.boundarySupplementaryItems = @[header, footer];
    UICollectionView *view = Show(Layout(section, nil), @[@20, @20]); // each section is 30 + 2000 + 20
    Equal(Displayed(view, @"header", 0), @"0,0 320x30", @"at rest");
    Equal(Displayed(view, @"footer", 0), @"0,460 320x20", @"footer pinned to the bottom");
    ScrollTo(view, 0, 1000);
    Equal(Displayed(view, @"header", 0), @"0,1000 320x30", @"pinned far from its own place");
    ScrollTo(view, 0, 2010);
    Equal(Displayed(view, @"header", 0), @"0,2000 320x30", @"pushed out by its section's end");
    Equal(Displayed(view, @"header", 1), @"0,2050 320x30", @"next header");
    ScrollTo(view, 0, 100);
    Equal(Displayed(view, @"header", 0), @"0,100 320x30", @"follows back up");
    True(view.preparations == 1, @"scrolling does not prepare the layout again");
}
static void testPinnedBelowContentInset(void) {
    NSCollectionLayoutSection *section = Rows(100);
    NSCollectionLayoutBoundarySupplementaryItem *header = Boundary(@"header", 30, NSRectAlignmentTop);
    header.pinToVisibleBounds = YES;
    section.boundarySupplementaryItems = @[header];
    UICollectionView *view = ShowSection(section, 20);
    view.contentInset = UIEdgeInsetsMake(64, 0, 0, 0);
    ScrollTo(view, 0, 500);
    Equal(Displayed(view, @"header", 0), @"0,564 320x30", @"below a navigation bar inset");
}
static void testVisibleItemsHandler(void) {
    __block NSInteger calls = 0, count = 0;
    __block CGFloat offset = -1, width = 0;
    NSCollectionLayoutSection *section = Rows(100);
    section.visibleItemsInvalidationHandler = ^(NSArray *items, CGPoint contentOffset, id<IBPNSCollectionLayoutEnvironment> environment) {
        calls++;
        count = items.count;
        offset = contentOffset.y;
        width = environment.container.contentSize.width;
        for (id<IBPNSCollectionLayoutVisibleItem> item in items) if (item.indexPath.item == 3) item.alpha = 0.5;
    };
    UICollectionView *view = ShowSection(section, 20);
    True(calls == 1 && count == 5 && offset == 0 && width == 320, @"called for the first layout pass with the visible items");
    ScrollTo(view, 0, 150);
    True(calls == 2 && count == 6 && offset == 150, @"called again when scrolled");
    CGFloat alpha = 0;
    for (UICollectionViewLayoutAttributes *a in view.displayedAttributes) if (a.indexPath.item == 3) alpha = a.alpha;
    True(alpha == 0.5, @"changes are displayed");
    [view.collectionViewLayout layoutAttributesForElementsInRect:CGRectMake(10, 200, 1, 1)];
    True(calls == 2, @"a point lookup is not a layout pass");
    [view.collectionViewLayout layoutAttributesForElementsInRect:CGRectMake(0, 150, 320, 840)];
    True(calls == 2, @"neither is the prefetching query, which reaches further than the bounds");
    True([view.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:3 inSection:0]].alpha == 1, @"the layout's own attributes are untouched");
}
static void testLargeSectionQuery(void) {
    UICollectionView *view = ShowSection(Rows(100), 5000);
    ScrollTo(view, 0, 250050);
    NSMutableArray *found = [NSMutableArray array];
    for (UICollectionViewLayoutAttributes *a in view.displayedAttributes) [found addObject:@(a.indexPath.item)];
    Equal([found componentsJoinedByString:@","], @"2500,2501,2502,2503,2504,2505", @"exactly the visible items, in order");
}

#pragma mark - Estimated sizes

static void testEstimatedRows(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), E(44)) subitems:@[Item(W(1), E(44))]]];
    section.interGroupSpacing = 10;
    section.boundarySupplementaryItems = @[Boundary(@"header", 30, NSRectAlignmentTop)];
    section.decorationItems = @[[NSCollectionLayoutDecorationItem backgroundDecorationItemWithElementKind:@"background"]];
    UICollectionViewCompositionalLayout *layout = Layout(section, nil);
    source = [Source new];
    source.counts = @[@2, @1];
    source.fittingSizes = @{@0: [NSValue valueWithCGSize:CGSizeMake(320, 60)], @1: [NSValue valueWithCGSize:CGSizeMake(320, 20)]};
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[SizedCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    [view layoutIfNeeded];
    Equal(Cells(view, 0), @"0,30 320x60 | 0,100 320x20", @"measured rows");
    Equal(Displayed(view, @"background", 0), @"0,0 320x120", @"background fits the measured rows");
    Equal(Displayed(view, @"header", 1), @"0,120 320x30", @"later sections move");
    Equal(Cells(view, 1), @"0,150 320x60", @"their items too");
    Equal(Content(view), @"320x210", @"the scroll view gets the measured content size");
    True(source.cellRequests == 3 && view.cellsCreated == 1, @"each cell is measured once and handed back for reuse");
    [view layoutIfNeeded];
    True(source.cellRequests == 3, @"nothing is measured again");
}
@interface SizedHeader : UICollectionReusableView @end
@implementation SizedHeader
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, 25); }
@end
static void testEstimatedHeader(void) {
    NSCollectionLayoutSection *section = Rows(50);
    NSCollectionLayoutBoundarySupplementaryItem *header = [NSCollectionLayoutBoundarySupplementaryItem
        boundarySupplementaryItemWithLayoutSize:S(W(1), E(44)) elementKind:@"header" alignment:NSRectAlignmentTop];
    section.boundarySupplementaryItems = @[header];
    source = [Source new];
    source.counts = @[@1, @1];
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:Layout(section, nil)];
    [view registerClass:[SizedHeader class] forSupplementaryViewOfKind:@"header" withReuseIdentifier:@"view"];
    view.dataSource = source;
    [view layoutIfNeeded];
    Equal(Supplementary(view, @"header", 0, 1), @"0,75 320x25", @"measured header");
    Equal(Cells(view, 1), @"0,100 320x50", @"items follow it");
    Equal(Content(view), @"320x150", @"content");
}
static void testManySections(void) {
    NSMutableArray *counts = [NSMutableArray array];
    for (int i = 0; i < 1000; i++) [counts addObject:@1];
    UICollectionView *view = Show(Layout(Rows(100), nil), counts);
    ScrollTo(view, 0, 50050);
    Equal([NSString stringWithFormat:@"%lu", (unsigned long)view.displayedAttributes.count], @"6", @"the visible sections only");
    Equal([NSString stringWithFormat:@"%ld", (long)view.displayedAttributes.firstObject.indexPath.section], @"500", @"starting here");
}
static void testOnlyVisibleItemsAreMeasured(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), E(100)) subitems:@[Item(W(1), E(100))]]];
    UICollectionView *view = ShowSection(section, 50);
    True(source.cellRequests == 5, @"the visible items");
    [view.collectionViewLayout layoutAttributesForElementsInRect:CGRectMake(0, 0, 320, 2000)];
    True(source.cellRequests == 5, @"a query beyond the bounds creates no cells");
}
static void testCollapsedViewShowsNothing(void) {
    UICollectionView *view = ShowSection(Rows(100), 20);
    ScrollTo(view, 0, 50);
    view.frame = CGRectMake(0, 0, 320, 0);
    source.counts = @[@0];
    [view layoutIfNeeded];
    True(view.displayedAttributes.count == 0, @"no items of the data source's previous state");
    view.frame = CGRectMake(0, 0, 320, 480);
    source.counts = @[@2];
    [view layoutIfNeeded];
    Equal(Content(view), @"320x200", @"laid out again with an extent");
}
static void testEstimatedColumnsShareRowHeight(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), E(50)) subitems:@[Item(W(0.5), E(50))]]];
    UICollectionViewCompositionalLayout *layout = Layout(section, nil);
    source = [Source new];
    source.counts = @[@4];
    source.fittingSizes = @{@0: [NSValue valueWithCGSize:CGSizeMake(160, 80)], @1: [NSValue valueWithCGSize:CGSizeMake(160, 30)],
                            @2: [NSValue valueWithCGSize:CGSizeMake(160, 40)], @3: [NSValue valueWithCGSize:CGSizeMake(160, 50)]};
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[SizedCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    cellsHaveConstraints = NO; // sizeThatFits: answers instead
    [view layoutIfNeeded];
    cellsHaveConstraints = YES;
    Equal(Cells(view, 0), @"0,0 160x80 | 160,0 160x30 | 0,80 160x40 | 160,80 160x50", @"the next group starts below the tallest cell");
    Equal(Content(view), @"320x130", @"content");
}
static void testPreferredAttributesOverride(void) {
    UICollectionViewCompositionalLayout *layout = Layout([NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), E(44)) subitems:@[Item(W(1), E(44))]]], nil);
    source = [Source new];
    source.counts = @[@2];
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[PreferringCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    [view layoutIfNeeded];
    Equal(Cells(view, 0), @"0,0 320x70 | 0,70 320x70", @"the cell's preferred attributes decide");
}
static void testEstimatedHeightKeepsWidth(void) {
    UICollectionViewCompositionalLayout *layout = Layout([NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), E(44)) subitems:@[Item(W(0.5), E(44))]]], nil);
    source = [Source new];
    source.counts = @[@2];
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[TextCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    [view layoutIfNeeded];
    Equal(Cells(view, 0), @"0,0 160x140 | 160,0 160x140", @"text wraps to the given width");
}
static void testEstimatedAxisIgnoresInsets(void) {
    NSCollectionLayoutItem *item = Item(W(1), E(50));
    item.contentInsets = NSDirectionalEdgeInsetsMake(5, 5, 5, 5);
    UICollectionViewCompositionalLayout *layout = Layout([NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(1), E(50)) subitems:@[item]]], nil);
    source = [Source new];
    source.counts = @[@1];
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:layout];
    [view registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    [view layoutIfNeeded];
    Equal(Cells(view, 0), @"5,0 310x50", @"insets apply to the width only");
}

#pragma mark - Orthogonal sections

static NSCollectionLayoutSection *Carousel(CGFloat width, IBPUICollectionLayoutSectionOrthogonalScrollingBehavior behavior) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(A(width), A(100)) subitems:@[Item(W(1), H(1))]]];
    section.orthogonalScrollingBehavior = behavior;
    return section;
}
static CGFloat Target(UICollectionView *scroller, CGFloat from, CGFloat to, CGFloat proposed, CGFloat velocity) {
    ScrollTo(scroller, to, 0);
    scroller.panGestureRecognizer.standInTranslation = CGPointMake(from - to, 0);
    return [scroller.collectionViewLayout targetContentOffsetForProposedContentOffset:CGPointMake(proposed, 0) withScrollingVelocity:CGPointMake(velocity, 0)].x;
}
static void testOrthogonalGeometry(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(W(0.5), A(100)) subitems:@[Item(W(1), H(1))]]];
    section.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
    section.contentInsets = NSDirectionalEdgeInsetsMake(10, 20, 10, 20);
    section.interGroupSpacing = 8;
    section.boundarySupplementaryItems = @[Boundary(@"header", 30, NSRectAlignmentTop), Boundary(@"footer", 30, NSRectAlignmentBottom)];
    UICollectionView *view = Show(Layout(section, nil), @[@5, @5]);
    UICollectionView *scroller = Scroller(view);
    Equal(R(scroller.frame), @"0,40 320x100", @"scroll view between header and footer");
    Equal(Cells(scroller, 0), @"20,0 140x100 | 168,0 140x100 | 316,0 140x100 | 464,0 140x100 | 612,0 140x100", @"fractions refer to the inset width");
    Equal(Content(scroller), @"772x100", @"both insets are part of the scrolled content");
    Equal(Supplementary(view, @"footer", 0, 0), @"20,150 280x30", @"footer");
    Equal(Content(view), @"320x360", @"content");
    Equal(R([view.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]].frame), @"168,40 140x100", @"the outer layout knows the item");
}
static void testGroupPaging(void) {
    NSCollectionLayoutSection *section = Carousel(300, UICollectionLayoutSectionOrthogonalScrollingBehaviorGroupPaging);
    section.interGroupSpacing = 20;
    UICollectionView *scroller = Scroller(ShowSection(section, 12));
    True(Target(scroller, 0, 60, 200, 1) == 320, @"one group forward");
    True(Target(scroller, 960, 1020, 1200, 1) == 1280, @"spacing does not add up to an error");
    True(Target(scroller, 2560, 2500, 2300, -1) == 2240, @"one group back");
    True(Target(scroller, 320, 380, 380, 0) == 320, @"a short slow drag returns");
    True(Target(scroller, 320, 520, 520, 0) == 640, @"a long slow drag advances");
    True(Target(scroller, 3200, 3400, 3700, 2) == 3500, @"stops at the end of the content");
}
static void testGroupPagingCentered(void) {
    NSCollectionLayoutSection *section = Carousel(200, UICollectionLayoutSectionOrthogonalScrollingBehaviorGroupPagingCentered);
    section.interGroupSpacing = 10;
    UICollectionView *scroller = Scroller(ShowSection(section, 3));
    True(scroller.contentInset.left == 60 && scroller.contentInset.right == 60, @"insets on both sides");
    True(scroller.contentOffset.x == -60, @"starts centered");
    True(Target(scroller, -60, 0, 100, 1) == 150, @"second group centered");
    True(Target(scroller, 150, 220, 300, 1) == 360, @"last group centered");
}
static void testGroupLeadingBoundary(void) {
    NSCollectionLayoutSection *section = Carousel(100, UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuousGroupLeadingBoundary);
    section.interGroupSpacing = 10;
    UICollectionView *scroller = Scroller(ShowSection(section, 40));
    True(Target(scroller, 0, 100, 1700, 2) == 1760, @"next boundary ahead");
    True(Target(scroller, 3000, 2900, 1700, -2) == 1650, @"next boundary behind");
}
static void testOrthogonalKeepsItsPosition(void) {
    UICollectionView *view = Show(Layout(Carousel(200, UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous), nil), @[@10, @50]);
    ScrollTo(Scroller(view), 400, 0);
    [view.collectionViewLayout invalidateLayout];
    [view layoutIfNeeded];
    True(Scroller(view).contentOffset.x == 400, @"after an invalidation");
    view.collectionViewLayout = Layout(Rows(50), nil);
    True(Scroller(view) == nil, @"scroll views leave with their layout");
}
static void testOrthogonalAboveBackground(void) {
    NSCollectionLayoutSection *section = Carousel(200, UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous);
    section.decorationItems = @[[NSCollectionLayoutDecorationItem backgroundDecorationItemWithElementKind:@"background"]];
    UICollectionView *view = ShowSection(section, 10);
    UICollectionView *scroller = Scroller(view);
    [view addSubview:[UIView new]]; // the collection view adds the background after the layout pass
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    True(view.subviews.lastObject == scroller, @"the background does not take the section's touches");
    True(scroller.layer.zPosition > 0 && scroller.layer.zPosition < 1, @"drawn between background and header");
    True([scroller.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]].zIndex == 1, @"items are promoted there too");
}
static void testOrthogonalDelegateAndHandler(void) {
    __block CGFloat offset = -1, midX = 0;
    __block NSInteger count = 0;
    NSCollectionLayoutSection *section = Carousel(200, UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous);
    section.visibleItemsInvalidationHandler = ^(NSArray *items, CGPoint contentOffset, id<IBPNSCollectionLayoutEnvironment> environment) {
        offset = contentOffset.x;
        count = items.count;
        midX = CGRectGetMidX([items.firstObject frame]);
    };
    UICollectionView *view = ShowSection(section, 10);
    True(view.delegate == source, @"the app's delegate is left in place");
    UICollectionView *scroller = Scroller(view);
    ScrollTo(scroller, 300, 0);
    True(offset == 300 && count == 3 && midX == 300, @"handler sees the section's own scrolling");
    id<UICollectionViewDelegate> delegate = scroller.delegate;
    True(![delegate respondsToSelector:@selector(scrollViewDidScroll:)], @"the app is not told about embedded scrolling");
    True([delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)], @"but about selection");
    [delegate collectionView:scroller didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]];
    True(source.selections == 1, @"forwarded");
}
static void testOrthogonalRegistrations(void) {
    UICollectionView *view = ShowSection(Carousel(200, UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous), 10);
    [view registerNib:[UINib new] forCellWithReuseIdentifier:@"other"];
    [view registerClass:[UICollectionReusableView class] forSupplementaryViewOfKind:@"badge" withReuseIdentifier:@"view"];
    [view registerClass:[UICollectionReusableView class] forSupplementaryViewOfKind:@"tag" withReuseIdentifier:@"view"];
    UICollectionView *scroller = Scroller(view);
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    for (int i = 0; i < 5; i++) [scroller.dataSource collectionView:scroller cellForItemAtIndexPath:path];
    True(scroller.nibRegistrations == 1, @"a nib is registered once, not once per cell");
    BOOL raised = NO;
    @try {
        [scroller.dataSource collectionView:scroller viewForSupplementaryElementOfKind:@"badge" atIndexPath:path];
        [scroller.dataSource collectionView:scroller viewForSupplementaryElementOfKind:@"tag" atIndexPath:path];
    } @catch (NSException *exception) { raised = YES; }
    True(!raised, @"supplementary views can be dequeued by kind and identifier");
}
static void testOrthogonalEstimatedHeight(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(E(100), E(50)) subitems:@[Item(E(100), E(50))]]];
    section.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
    source = [Source new];
    source.counts = @[@3, @1];
    source.fittingSizes = @{@0: [NSValue valueWithCGSize:CGSizeMake(60, 40)], @1: [NSValue valueWithCGSize:CGSizeMake(80, 70)], @2: [NSValue valueWithCGSize:CGSizeMake(50, 30)]};
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:Layout(section, nil)];
    [view registerClass:[SizedCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    for (int i = 0; i < 4; i++) [view layoutIfNeeded];
    Equal(Cells(Scroller(view), 0), @"0,0 60x40 | 60,0 80x70 | 140,0 50x30", @"cells take their own size");
    Equal(R(Scroller(view).frame), @"0,0 320x70", @"the section is as tall as its tallest cell");
    Equal(Content(view), @"320x110", @"and the next one follows it");
}
static void testOrthogonalHeightFollowsItemAsTallAsEstimated(void) {
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:S(A(320), E(60)) subitems:@[Item(W(1), E(60))]]];
    section.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
    source = [Source new];
    source.counts = @[@2];
    source.fittingSizes = @{@0: [NSValue valueWithCGSize:CGSizeMake(320, 40)], @1: [NSValue valueWithCGSize:CGSizeMake(320, 60)]};
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:Layout(section, nil)];
    [view registerClass:[SizedCell class] forCellWithReuseIdentifier:@"cell"];
    view.dataSource = source;
    for (int i = 0; i < 2; i++) [view layoutIfNeeded];
    Equal(R(Scroller(view).frame), @"0,0 320x40", @"the first item is shorter than estimated");
    ScrollTo(Scroller(view), 320, 0);
    [view layoutIfNeeded];
    Equal(R(Scroller(view).frame), @"0,0 320x60", @"the second one is exactly as tall");
}

#pragma mark - Model objects

static void testCopies(void) {
    NSCollectionLayoutItem *item = Item(W(1), H(1));
    item.contentInsets = NSDirectionalEdgeInsetsMake(1, 2, 3, 4);
    item.edgeSpacing = [NSCollectionLayoutEdgeSpacing spacingForLeading:Fixed(7) top:nil trailing:nil bottom:nil];
    NSCollectionLayoutItem *itemCopy = [item copy];
    True(itemCopy.contentInsets.trailing == 4 && itemCopy.edgeSpacing.leading.spacing == 7, @"item keeps insets and spacing");
    NSCollectionLayoutBoundarySupplementaryItem *header = Boundary(@"header", 30, NSRectAlignmentTop);
    header.pinToVisibleBounds = YES;
    header.extendsBoundary = NO;
    header.zIndex = 9;
    NSCollectionLayoutBoundarySupplementaryItem *copy = [header copy];
    True([copy isKindOfClass:[NSCollectionLayoutBoundarySupplementaryItem class]], @"boundary item keeps its class");
    if ([copy isKindOfClass:[NSCollectionLayoutBoundarySupplementaryItem class]]) {
        True([copy.elementKind isEqual:@"header"] && copy.pinToVisibleBounds && !copy.extendsBoundary && copy.zIndex == 9 && copy.alignment == NSRectAlignmentTop, @"and its properties");
    }
    NSCollectionLayoutAnchor *anchor = [NSCollectionLayoutAnchor layoutAnchorWithEdges:NSDirectionalRectEdgeTop];
    NSCollectionLayoutSupplementaryItem *badge = [NSCollectionLayoutSupplementaryItem supplementaryItemWithLayoutSize:S(A(1), A(1)) elementKind:@"badge" containerAnchor:anchor];
    True([[badge copy] isKindOfClass:[NSCollectionLayoutSupplementaryItem class]], @"supplementary item keeps its class");
    True(Rows(1).boundarySupplementaryItems != nil && Rows(1).decorationItems != nil, @"nonnull arrays are never nil");
}
#undef NSDirectionalEdgeInsets // the SDK struct, not the prefixed one
static void testDirectionalInsetsConversions(void) {
    NSDirectionalEdgeInsets insets = {1, 2.5, 3, 4};
    IBPNSDirectionalEdgeInsets parsed = IBPNSDirectionalEdgeInsetsFromString(IBPNSStringFromDirectionalEdgeInsets(IBPNSDirectionalEdgeInsetsMake(1, 2.5, 3, 4)));
    True(parsed.top == 1 && parsed.leading == 2.5 && parsed.bottom == 3 && parsed.trailing == 4, @"string round trip");
    NSDirectionalEdgeInsets value = [[NSValue valueWithDirectionalEdgeInsets:insets] directionalEdgeInsetsValue];
    True(value.top == 1 && value.leading == 2.5 && value.bottom == 3 && value.trailing == 4, @"NSValue round trip");
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:data];
    [archiver encodeDirectionalEdgeInsets:insets forKey:@"insets"];
    [archiver finishEncoding];
    NSDirectionalEdgeInsets decoded = [[[NSKeyedUnarchiver alloc] initForReadingWithData:data] decodeDirectionalEdgeInsetsForKey:@"insets"];
    True(decoded.top == 1 && decoded.leading == 2.5 && decoded.bottom == 3 && decoded.trailing == 4, @"NSCoder round trip");
}

int main(int argc, char **argv) {
    struct { const char *name; void (*run)(void); } tests[] = {
#define T(name) {#name, name}
        T(testFractionalGrid), T(testCountWithSpacing), T(testCountInsideGroupInsets), T(testVerticalCountEdgeSpacing),
        T(testRepeatStopsAtGroupInsets), T(testNestedGroups), T(testInterItemSpacingBetweenNestedGroups),
        T(testEdgeSpacingDoesNotAccumulateAcross), T(testFlexibleGaps), T(testFlexibleEdges), T(testFlexibleEdgeAcrossGroup),
        T(testGroupEdgeSpacing), T(testCustomGroup), T(testItemLargerThanGroup), T(testZeroSizedItemTerminates),
        T(testInterSectionSpacing), T(testSectionInsetsWithHeaderAndFooter), T(testBoundaryOffsetAndOverlay), T(testGlobalBoundaryItems),
        T(testDecorationItems), T(testItemBadges), T(testHorizontalScrollDirection), T(testSectionProvider), T(testConfigurationIsCopied),
        T(testPinnedHeaderAndFooter), T(testPinnedBelowContentInset), T(testVisibleItemsHandler), T(testLargeSectionQuery),
        T(testEstimatedRows), T(testEstimatedHeader), T(testOnlyVisibleItemsAreMeasured), T(testCollapsedViewShowsNothing), T(testManySections), T(testEstimatedColumnsShareRowHeight), T(testPreferredAttributesOverride), T(testEstimatedHeightKeepsWidth), T(testEstimatedAxisIgnoresInsets),
        T(testOrthogonalGeometry), T(testGroupPaging), T(testGroupPagingCentered), T(testGroupLeadingBoundary),
        T(testOrthogonalKeepsItsPosition), T(testOrthogonalAboveBackground), T(testOrthogonalDelegateAndHandler), T(testOrthogonalRegistrations), T(testOrthogonalEstimatedHeight), T(testOrthogonalHeightFollowsItemAsTallAsEstimated),
        T(testCopies),
        T(testDirectionalInsetsConversions),
    };
    // With an argument, runs only the test of that name.
    int ran = 0;
    for (size_t i = 0; i < sizeof(tests) / sizeof(tests[0]); i++) {
        if (argc > 1 && strcmp(argv[1], tests[i].name) != 0) continue;
        @autoreleasepool {
            currentTest = [NSString stringWithUTF8String:tests[i].name];
            ran++;
            @try {
                tests[i].run();
            } @catch (NSException *exception) {
                failures++;
                printf("FAIL %s: raised %s: %s\n", tests[i].name, exception.name.UTF8String, exception.reason.UTF8String);
            }
        }
    }
    printf("%s: %d tests, %d checks, %d failures\n", failures || !ran ? "FAIL" : "PASS", ran, checks, failures);
    return failures || !ran;
}
