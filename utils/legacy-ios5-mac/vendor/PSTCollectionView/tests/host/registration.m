// Registering and dequeuing: replacement, unregistration, and UIKit's exceptions.
#import "HostTest.h"

@interface HostNib : UINib
@property (nonatomic, copy) NSArray *classes;
@property (nonatomic) int instantiations;
@end
@implementation HostNib
- (NSArray *)instantiateWithOwner:(id)owner options:(NSDictionary *)options {
    _instantiations++;
    NSMutableArray *objects = [NSMutableArray array];
    for (Class cls in _classes) [objects addObject:[cls new]];
    return objects;
}
@end
@interface OtherCell : PSTCollectionViewCell @end
@implementation OtherCell @end

int main(void) { @autoreleasepool {
    HostSource *source = [[HostSource alloc] initWithCounts:@[@2]];
    PSTCollectionView *view = HostCollectionView(source, HostRowLayout(40));
    HostNib *nib = [HostNib new];
    nib.classes = @[OtherCell.class];

    HostScenario("a nib is instantiated when a view is needed, not when registered", ^{
        [view registerNib:nib forCellWithReuseIdentifier:@"nib"];
        CHECK(nib.instantiations == 0, @"%d instantiations", nib.instantiations);
        CHECK([[view dequeueReusableCellWithReuseIdentifier:@"nib" forIndexPath:Path(0, 0)] isKindOfClass:OtherCell.class]);
        CHECK(nib.instantiations == 1);
    });
    HostScenario("the last registration wins", ^{
        [view registerClass:HostCell.class forCellWithReuseIdentifier:@"nib"];
        CHECK([[view dequeueReusableCellWithReuseIdentifier:@"nib" forIndexPath:Path(0, 0)] isKindOfClass:HostCell.class]);
        [view registerNib:nib forCellWithReuseIdentifier:@"nib"];
        CHECK([[view dequeueReusableCellWithReuseIdentifier:@"nib" forIndexPath:Path(0, 0)] isKindOfClass:OtherCell.class]);
    });
    HostScenario("nil unregisters", ^{
        [view registerNib:nil forCellWithReuseIdentifier:@"nib"];
        NSException *exception = HostExceptionFrom(^{ [view dequeueReusableCellWithReuseIdentifier:@"nib" forIndexPath:Path(0, 0)]; });
        CHECK([exception.name isEqual:NSInternalInconsistencyException], @"%@", exception);
        CHECK([exception.reason isEqual:@"could not dequeue a view of kind: UICollectionElementKindCell with identifier nib - must register a nib or a class for the identifier or connect a prototype cell in a storyboard"], @"%@", exception.reason);
        exception = HostExceptionFrom(^{ [view dequeueReusableSupplementaryViewOfKind:@"kind" withReuseIdentifier:@"x" forIndexPath:Path(0, 0)]; });
        CHECK([exception.reason hasPrefix:@"could not dequeue a view of kind: kind with identifier x - "], @"%@", exception.reason);
    });
    HostScenario("a nib must hold exactly one reusable view", ^{
        nib.classes = @[OtherCell.class, UIView.class];
        [view registerNib:nib forCellWithReuseIdentifier:@"bad"];
        NSException *exception = HostExceptionFrom(^{ [view dequeueReusableCellWithReuseIdentifier:@"bad" forIndexPath:Path(0, 0)]; });
        CHECK([exception.reason isEqual:@"invalid nib registered for identifier (bad) - nib must contain exactly one top level object which must be a UICollectionReusableView instance"], @"%@", exception.reason);
    });
    HostScenario("a supplementary view the layout does not place can still be dequeued", ^{
        [view registerClass:HostHeader.class forSupplementaryViewOfKind:@"unplaced" withReuseIdentifier:@"x"];
        CHECK([[view dequeueReusableSupplementaryViewOfKind:@"unplaced" withReuseIdentifier:@"x" forIndexPath:Path(0, 0)] isKindOfClass:HostHeader.class]);
    });
    return HostFinish();
} }
