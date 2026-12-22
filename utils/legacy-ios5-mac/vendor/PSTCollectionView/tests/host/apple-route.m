// The methods UICCollectionViewDisplay.m adds to Apple's collection view on iOS 6-9, installed on a stand-in for it
// that lacks them. This checks the installer and those methods, not UIKit.
#import "HostTest.h"

typedef NS_ENUM(NSUInteger, UICollectionElementCategory) { UICollectionElementCategoryCell, UICollectionElementCategorySupplementaryView };
typedef NS_ENUM(NSInteger, UICollectionViewScrollDirection) { UICollectionViewScrollDirectionVertical, UICollectionViewScrollDirectionHorizontal };
@class UICollectionView;
@interface UICollectionViewLayoutAttributes : NSObject <NSCopying>
@property (nonatomic) CGSize size;
@property (nonatomic) CGRect frame;
@property (nonatomic) CATransform3D transform3D;
@property (nonatomic, strong) NSIndexPath *indexPath;
@property (nonatomic) UICollectionElementCategory representedElementCategory;
@property (nonatomic, copy) NSString *representedElementKind;
@end
@interface UICollectionViewLayout : NSObject
@property (nonatomic, unsafe_unretained) UICollectionView *collectionView;
- (void)prepareLayout;
- (void)invalidateLayout;
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect;
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path;
@end
@interface UICollectionViewFlowLayout : UICollectionViewLayout
@property (nonatomic) CGSize itemSize;
@property (nonatomic) UICollectionViewScrollDirection scrollDirection;
@end
@interface UICollectionReusableView : UIView
@property (nonatomic, strong) UICollectionViewLayoutAttributes *layoutAttributes;
@end
@interface UICollectionViewCell : UICollectionReusableView
@property (nonatomic, strong) UIView *contentView;
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes; // installed
@end
@interface UICollectionView : UIScrollView
@property (nonatomic, strong) UICollectionViewLayout *collectionViewLayout;
- (void)setCollectionViewLayout:(UICollectionViewLayout *)layout animated:(BOOL)animated;
- (void)reloadData;
- (NSArray *)visibleCells;
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell;
- (void)_addControlledSubview:(UIView *)view atZIndex:(int)index;
@end
@interface UICollectionViewController : UIViewController
@property (nonatomic, strong) UICollectionView *collectionView;
@end
@interface UIView (HostFitting)
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size;
@end
@interface NSValue (HostPoint)
+ (NSValue *)valueWithCGPoint:(CGPoint)point;
- (CGPoint)CGPointValue;
@end
@interface CATransaction (HostCompletion)
+ (void)setCompletionBlock:(void (^)(void))block;
@end
static const double kCFCoreFoundationVersionNumber = 793.0; // iOS 6.0

@implementation UICollectionViewLayoutAttributes
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation UICollectionViewLayout
- (void)prepareLayout {}
- (void)invalidateLayout {}
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect { return @[]; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path { return nil; }
@end
@implementation UICollectionViewFlowLayout
- (void)prepareLayout { [super prepareLayout]; }
- (void)invalidateLayout { [super invalidateLayout]; }
@end
@implementation UICollectionReusableView @end
@implementation UICollectionViewCell @end
@implementation UICollectionViewController @end
@implementation UICollectionView
- (void)setCollectionViewLayout:(UICollectionViewLayout *)layout animated:(BOOL)animated { self.collectionViewLayout = layout; }
- (void)layoutSubviews { [super layoutSubviews]; }
- (id)delegate { return [super delegate]; }
- (void)reloadData {}
- (NSArray *)visibleCells { return @[]; }
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell { return nil; }
- (void)_addControlledSubview:(UIView *)view atZIndex:(int)index { [self addSubview:view]; }
@end
@implementation NSValue (HostPoint)
+ (NSValue *)valueWithCGPoint:(CGPoint)point { return [NSValue valueWithBytes:&point objCType:@encode(CGPoint)]; }
- (CGPoint)CGPointValue { CGPoint point; [self getValue:&point]; return point; }
@end
static NSMutableArray *transactionBlocks;
@implementation CATransaction (HostCompletion)
+ (void)setCompletionBlock:(void (^)(void))block {
    if (!transactionBlocks) transactionBlocks = [NSMutableArray array];
    [transactionBlocks addObject:[block copy]];
}
@end

#include "../../../UIKitBackports/Runtime/UICCollectionViewDisplay.m"

// The public declarations of what gets installed, as in Apple's headers.
@interface UICollectionView (Installed)
- (void)setCollectionViewLayout:(UICollectionViewLayout *)layout animated:(BOOL)animated completion:(void (^)(BOOL finished))completion;
- (UICollectionReusableView *)supplementaryViewForElementKind:(NSString *)kind atIndexPath:(NSIndexPath *)path;
- (NSArray *)indexPathsForVisibleSupplementaryElementsOfKind:(NSString *)kind;
@end
@interface UICollectionViewLayoutAttributes (Installed)
@property (nonatomic) CGRect bounds;
@end
@interface UICollectionViewController (Installed)
- (UICollectionViewLayout *)collectionViewLayout;
@end

int main(void) { @autoreleasepool {
    UICInstallCollectionViewDisplay();
    UICollectionView *view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];

    HostScenario("setCollectionViewLayout:animated:completion:", ^{
        UICollectionViewLayout *layout = [UICollectionViewLayout new];
        __block BOOL completed = NO;
        [view setCollectionViewLayout:layout animated:YES completion:^(BOOL finished) { completed = finished; }];
        CHECK(view.collectionViewLayout == layout && !completed, @"completed before the transaction");
        ((void (^)(void))[transactionBlocks lastObject])();
        CHECK(completed);
        [transactionBlocks removeAllObjects];
        [view setCollectionViewLayout:[UICollectionViewLayout new] animated:NO completion:nil];
        CHECK(transactionBlocks.count == 0);
    });
    HostScenario("supplementaryViewForElementKind:atIndexPath:", ^{
        NSMutableArray *headers = [NSMutableArray array];
        for (NSInteger section = 0; section < 2; section++) {
            UICollectionReusableView *header = [UICollectionReusableView new];
            header.layoutAttributes = [UICollectionViewLayoutAttributes new];
            header.layoutAttributes.representedElementCategory = UICollectionElementCategorySupplementaryView;
            header.layoutAttributes.representedElementKind = @"header";
            header.layoutAttributes.indexPath = Path(section, 0);
            [view addSubview:header];
            [headers addObject:header];
        }
        CHECK([view supplementaryViewForElementKind:@"header" atIndexPath:Path(1, 0)] == [headers objectAtIndex:1]);
        CHECK([view supplementaryViewForElementKind:@"header" atIndexPath:Path(2, 0)] == nil);
        CHECK([view supplementaryViewForElementKind:@"footer" atIndexPath:Path(1, 0)] == nil);
        CHECK([view indexPathsForVisibleSupplementaryElementsOfKind:@"header"].count == 2);
    });
    HostScenario("attributes' bounds and the controller's layout", ^{
        UICollectionViewLayoutAttributes *attributes = [UICollectionViewLayoutAttributes new];
        attributes.bounds = CGRectMake(0, 0, 30, 40);
        CHECK(CGSizeEqualToSize(attributes.size, CGSizeMake(30, 40)) && CGRectEqualToRect(attributes.bounds, CGRectMake(0, 0, 30, 40)));
        UICollectionViewController *controller = [UICollectionViewController new];
        controller.collectionView = view;
        CHECK([controller collectionViewLayout] == view.collectionViewLayout);
    });
    return HostFinish();
} }
