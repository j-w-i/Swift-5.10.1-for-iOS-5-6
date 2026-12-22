#import <UIKit/UIKit.h>

NSString *NSStringFromCGSize(CGSize s) { return [NSString stringWithFormat:@"{%g, %g}", s.width, s.height]; }
NSString *NSStringFromCGPoint(CGPoint p) { return [NSString stringWithFormat:@"{%g, %g}", p.x, p.y]; }
NSString *NSStringFromUIEdgeInsets(UIEdgeInsets i) { return [NSString stringWithFormat:@"{%g, %g, %g, %g}", i.top, i.left, i.bottom, i.right]; }
NSString *NSStringFromDirectionalEdgeInsets(NSDirectionalEdgeInsets i) { return NSStringFromUIEdgeInsets(UIEdgeInsetsMake(i.top, i.leading, i.bottom, i.trailing)); }
UIEdgeInsets UIEdgeInsetsFromString(NSString *string) {
    double t = 0, l = 0, b = 0, r = 0;
    sscanf(string.UTF8String, "{%lf, %lf, %lf, %lf}", &t, &l, &b, &r);
    return UIEdgeInsetsMake(t, l, b, r);
}

@implementation NSIndexPath (UIKitStandIn)
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inSection:(NSInteger)section {
    NSUInteger indexes[] = {section, item};
    return [NSIndexPath indexPathWithIndexes:indexes length:2];
}
- (NSInteger)section { return [self indexAtPosition:0]; }
- (NSInteger)item { return [self indexAtPosition:1]; }
@end
@implementation NSValue (UIKitStandIn)
+ (NSValue *)valueWithCGPoint:(CGPoint)p { return [NSValue valueWithBytes:&p objCType:@encode(CGPoint)]; }
+ (NSValue *)valueWithCGSize:(CGSize)s { return [NSValue valueWithBytes:&s objCType:@encode(CGSize)]; }
- (CGPoint)CGPointValue { CGPoint p; [self getValue:&p]; return p; }
- (CGSize)CGSizeValue { CGSize s; [self getValue:&s]; return s; }
@end
@implementation NSCoder (UIKitStandIn)
- (void)encodeUIEdgeInsets:(UIEdgeInsets)insets forKey:(NSString *)key { [self encodeObject:NSStringFromUIEdgeInsets(insets) forKey:key]; }
- (UIEdgeInsets)decodeUIEdgeInsetsForKey:(NSString *)key { return UIEdgeInsetsFromString([self decodeObjectForKey:key]); }
@end

@implementation UIColor
+ (UIColor *)clearColor { static UIColor *color; if (!color) color = [UIColor new]; return color; }
@end
@implementation UINib @end
@implementation UITraitCollection @end
@implementation UIViewController @end

@implementation CALayer @end

@implementation UIView
- (void)bringSubviewToFront:(UIView *)view { [_subviews removeObject:view]; [_subviews addObject:view]; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super init])) { _subviews = [NSMutableArray new]; _layer = [CALayer new]; self.frame = frame; }
    return self;
}
- (instancetype)init { return [self initWithFrame:CGRectZero]; }
- (void)setFrame:(CGRect)frame { _frame = frame; _bounds.size = frame.size; }
- (void)addSubview:(UIView *)view { [view removeFromSuperview]; [_subviews addObject:view]; view.superview = self; }
- (void)removeFromSuperview { [self.superview.subviews removeObject:self]; self.superview = nil; }
- (void)setNeedsLayout {}
- (void)layoutIfNeeded {}
- (CGSize)sizeThatFits:(CGSize)size { return self.bounds.size; }
- (NSArray *)constraints { return @[]; }
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size { return CGSizeZero; }
@end
@implementation UIPanGestureRecognizer
- (CGPoint)translationInView:(UIView *)view { return self.standInTranslation; }
@end
@implementation UIScrollView
- (instancetype)initWithFrame:(CGRect)frame { if ((self = [super initWithFrame:frame])) _panGestureRecognizer = [UIPanGestureRecognizer new]; return self; }
- (UIEdgeInsets)adjustedContentInset { return self.contentInset; }
- (CGPoint)contentOffset { return self.bounds.origin; }
- (void)setContentOffset:(CGPoint)offset { CGRect bounds = self.bounds; bounds.origin = offset; self.bounds = bounds; }
@end

@implementation UICollectionViewLayoutAttributes
+ (instancetype)make:(UICollectionElementCategory)category kind:(NSString *)kind path:(NSIndexPath *)path {
    UICollectionViewLayoutAttributes *a = [self new];
    a->_representedElementCategory = category; a->_representedElementKind = kind; a->_indexPath = path;
    a->_alpha = 1; a->_transform = CGAffineTransformIdentity;
    return a;
}
+ (instancetype)layoutAttributesForCellWithIndexPath:(NSIndexPath *)p { return [self make:UICollectionElementCategoryCell kind:nil path:p]; }
+ (instancetype)layoutAttributesForSupplementaryViewOfKind:(NSString *)k withIndexPath:(NSIndexPath *)p { return [self make:UICollectionElementCategorySupplementaryView kind:k path:p]; }
+ (instancetype)layoutAttributesForDecorationViewOfKind:(NSString *)k withIndexPath:(NSIndexPath *)p { return [self make:UICollectionElementCategoryDecorationView kind:k path:p]; }
- (void)setFrame:(CGRect)f { _frame = f; _size = f.size; _center = CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f)); }
- (void)setCenter:(CGPoint)c { _center = c; _frame.origin = CGPointMake(c.x - _size.width / 2, c.y - _size.height / 2); }
- (id)copyWithZone:(NSZone *)zone {
    UICollectionViewLayoutAttributes *a = [[self class] make:_representedElementCategory kind:_representedElementKind path:_indexPath];
    a.frame = _frame; a.alpha = _alpha; a.zIndex = _zIndex; a.hidden = _hidden; a.transform = _transform; a.transform3D = _transform3D;
    return a;
}
@end

@implementation UICollectionReusableView
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)a { return a; }
@end
@implementation UICollectionViewCell
- (instancetype)initWithFrame:(CGRect)frame { if ((self = [super initWithFrame:frame])) _contentView = [[UIView alloc] initWithFrame:frame]; return self; }
@end

@implementation UICollectionViewLayout
- (void)setCollectionView:(UICollectionView *)collectionView { _collectionView = collectionView; }
- (void)prepareLayout {}
- (void)invalidateLayout { [(id)_collectionView performSelector:@selector(standInInvalidate)]; }
- (CGSize)collectionViewContentSize { return CGSizeZero; }
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect { return nil; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)p { return nil; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)k atIndexPath:(NSIndexPath *)p { return nil; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForDecorationViewOfKind:(NSString *)k atIndexPath:(NSIndexPath *)p { return nil; }
- (CGPoint)targetContentOffsetForProposedContentOffset:(CGPoint)offset withScrollingVelocity:(CGPoint)velocity { return offset; }
- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)bounds { return NO; }
@end

@implementation UICollectionView {
    @public
    NSMutableDictionary *_cellClassDict, *_cellNibDict, *_supplementaryViewClassDict, *_supplementaryViewNibDict;
    NSMutableDictionary *_reuseQueues;
    BOOL _prepared;
    CGSize _cachedContentSize;
}
@synthesize delegate = _collectionDelegate;
- (instancetype)initWithFrame:(CGRect)frame collectionViewLayout:(UICollectionViewLayout *)layout {
    if ((self = [super initWithFrame:frame])) {
        _cellClassDict = [NSMutableDictionary new]; _cellNibDict = [NSMutableDictionary new];
        _supplementaryViewClassDict = [NSMutableDictionary new]; _supplementaryViewNibDict = [NSMutableDictionary new];
        _reuseQueues = [NSMutableDictionary new];
        self.collectionViewLayout = layout;
    }
    return self;
}
- (void)dealloc { [_collectionViewLayout setCollectionView:nil]; }
- (void)setCollectionViewLayout:(UICollectionViewLayout *)layout {
    [_collectionViewLayout setCollectionView:nil];
    _collectionViewLayout = layout;
    [layout setCollectionView:self];
    _prepared = NO;
}
- (void)standInInvalidate { _prepared = NO; }
- (void)setFrame:(CGRect)frame {
    CGRect bounds = {self.bounds.origin, frame.size};
    if (!CGRectEqualToRect(bounds, self.bounds) && [_collectionViewLayout shouldInvalidateLayoutForBoundsChange:bounds]) _prepared = NO;
    [super setFrame:frame];
}
- (void)setBounds:(CGRect)bounds {
    if (!CGRectEqualToRect(bounds, self.bounds) && [_collectionViewLayout shouldInvalidateLayoutForBoundsChange:bounds]) _prepared = NO;
    [super setBounds:bounds];
}
// The data object of PSTCollectionView; here the view plays both parts.
- (id)collectionViewData { return self; }
- (void)invalidateLayoutAttributes { _cachedContentSize = [_collectionViewLayout collectionViewContentSize]; }
- (void)layoutIfNeeded {
    if (!_prepared) {
        _preparations++;
        [_collectionViewLayout prepareLayout];
        _cachedContentSize = [_collectionViewLayout collectionViewContentSize];
        _prepared = YES;
    }
    _displayedAttributes = [_collectionViewLayout layoutAttributesForElementsInRect:self.bounds];
    self.contentSize = _cachedContentSize;
    for (UIView *view in [self.subviews copy]) if ([view isKindOfClass:[UICollectionView class]]) [view layoutIfNeeded];
}
- (NSInteger)numberOfSections {
    return [_dataSource respondsToSelector:@selector(numberOfSectionsInCollectionView:)] ? [_dataSource numberOfSectionsInCollectionView:self] : 1;
}
- (NSInteger)numberOfItemsInSection:(NSInteger)section { return [_dataSource collectionView:self numberOfItemsInSection:section]; }
- (NSString *)keyForKind:(NSString *)kind identifier:(NSString *)identifier { return [NSString stringWithFormat:@"%@/%@", kind, identifier]; }
- (void)registerClass:(Class)c forCellWithReuseIdentifier:(NSString *)i { [_cellClassDict setObject:c forKey:i]; }
- (void)registerNib:(UINib *)n forCellWithReuseIdentifier:(NSString *)i { _nibRegistrations++; [_cellNibDict setObject:n forKey:i]; }
- (void)registerClass:(Class)c forSupplementaryViewOfKind:(NSString *)k withReuseIdentifier:(NSString *)i { [_supplementaryViewClassDict setObject:c forKey:[self keyForKind:k identifier:i]]; }
- (void)registerNib:(UINib *)n forSupplementaryViewOfKind:(NSString *)k withReuseIdentifier:(NSString *)i { _nibRegistrations++; [_supplementaryViewNibDict setObject:n forKey:[self keyForKind:k identifier:i]]; }
- (id)dequeueReusableCellWithReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath {
    NSMutableArray *queue = [_reuseQueues objectForKey:identifier];
    UICollectionViewCell *cell = queue.lastObject;
    if (cell) { [queue removeLastObject]; return cell; }
    Class cellClass = [_cellClassDict objectForKey:identifier];
    if (!cellClass) [NSException raise:NSInvalidArgumentException format:@"Class not registered for identifier %@", identifier];
    _cellsCreated++;
    cell = [[cellClass alloc] initWithFrame:[_collectionViewLayout layoutAttributesForItemAtIndexPath:indexPath].frame];
    cell.reuseIdentifier = identifier;
    return cell;
}
- (void)reuseCell:(UICollectionViewCell *)cell {
    if (![_reuseQueues objectForKey:cell.reuseIdentifier]) [_reuseQueues setObject:[NSMutableArray new] forKey:cell.reuseIdentifier];
    [[_reuseQueues objectForKey:cell.reuseIdentifier] addObject:cell];
}
- (id)dequeueReusableSupplementaryViewOfKind:(NSString *)kind withReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath {
    Class viewClass = [_supplementaryViewClassDict objectForKey:[self keyForKind:kind identifier:identifier]];
    if (!viewClass) [NSException raise:NSInvalidArgumentException format:@"Class not registered for kind/identifier %@/%@", kind, identifier];
    return [viewClass new];
}
@end
