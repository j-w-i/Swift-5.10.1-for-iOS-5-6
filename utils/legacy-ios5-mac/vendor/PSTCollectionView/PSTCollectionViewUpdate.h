//
//  PSTCollectionViewUpdate.h
//
//  Not part of the public importer surface.
//

#import <Foundation/Foundation.h>

@class PSTCollectionViewData;

/// The correspondence between the items (and sections) before and after one batch of updates.
///
/// As UIKit documents for performBatchUpdates:completion:, deletes, reloads and the source of a move are index
/// paths before the update; inserts and the destination of a move are index paths after it. Everything else keeps
/// its relative order.
@interface PSTCollectionViewUpdate : NSObject

@property (nonatomic, strong, readonly) PSTCollectionViewData *modelBefore;
@property (nonatomic, strong, readonly) PSTCollectionViewData *modelAfter;

/// Raises NSInternalInconsistencyException when the operations do not account for the difference between the two
/// models. The update items are PSTCollectionViewUpdateItems; reloaded ones receive their index path after the update.
- (id)initWithModelBefore:(PSTCollectionViewData *)before
               modelAfter:(PSTCollectionViewData *)after
                  deletes:(NSArray *)deletes
                  inserts:(NSArray *)inserts
                    moves:(NSArray *)moves
                  reloads:(NSArray *)reloads;

/// Where an item from before the update is now, or nil when it was deleted or reloaded.
- (NSIndexPath *)indexPathAfterUpdateForItemAtIndexPath:(NSIndexPath *)indexPath;

/// Where an item was before the update, or nil when it was inserted or reloaded.
- (NSIndexPath *)indexPathBeforeUpdateForItemAtIndexPath:(NSIndexPath *)indexPath;

/// Where a section is now, or NSNotFound when it was deleted or reloaded.
- (NSInteger)sectionAfterUpdateForSection:(NSInteger)section;

@end
