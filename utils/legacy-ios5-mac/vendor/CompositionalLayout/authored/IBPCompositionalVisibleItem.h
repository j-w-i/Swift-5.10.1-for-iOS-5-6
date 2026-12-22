// Authored for the legacy iOS 5 toolchain; not part of the upstream backport.
#import <UIKit/UIKit.h>
#import "IBPNSCollectionLayoutVisibleItem.h"

NS_ASSUME_NONNULL_BEGIN

/// The view of an element that visibleItemsInvalidationHandler gets. Changes go
/// straight to the attributes about to be displayed.
@interface IBPCompositionalVisibleItem : NSObject <IBPNSCollectionLayoutVisibleItem>

- (instancetype)initWithAttributes:(UICollectionViewLayoutAttributes *)attributes name:(nullable NSString *)name;

@end

NS_ASSUME_NONNULL_END
