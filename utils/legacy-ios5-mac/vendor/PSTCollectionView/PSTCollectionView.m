//
//  PSTCollectionView.m
//  PSPDFKit
//
//  Copyright (c) 2012-2013 Peter Steinberger. All rights reserved.
//

#import "PSTCollectionView.h"
#import "PSTCollectionViewData.h"
#import "PSTCollectionViewLayout+Internals.h"
#import "PSTCollectionViewItemKey.h"
#import "PSTCollectionViewFlowLayout.h"
#import "PSTCollectionViewStats.h"
#import "PSTCollectionViewUpdate.h"

#import <objc/runtime.h>
#if TARGET_IPHONE_SIMULATOR
#import <dlfcn.h>
#endif
#import <tgmath.h>

@interface PSTCollectionViewLayout (Internal)
@property (nonatomic, unsafe_unretained) PSTCollectionView *collectionView;
@end

@interface PSTCollectionViewData (Internal)
- (void)prepareToLoadData;
@end

@interface PSTCollectionViewCell (Internal)
- (void)performSelectionSegue;
- (void)pstSetShowingMenu:(BOOL)showing;
@end

@interface PSTCollectionViewLayoutAttributes ()
@property (nonatomic, copy) NSString *elementKind;
@end

CGFloat PSTSimulatorAnimationDragCoefficient(void);

@class PSTCollectionViewExt;

@interface PSTCollectionView () <UIScrollViewDelegate> {
    // ivar layout needs to EQUAL to UICollectionView.
    PSTCollectionViewLayout *_layout;
    __unsafe_unretained id<PSTCollectionViewDataSource> _dataSource;
    UIView *_backgroundView;
    NSMutableSet *_indexPathsForSelectedItems;
    NSMutableDictionary *_cellReuseQueues;
    NSMutableDictionary *_supplementaryViewReuseQueues;
    NSMutableDictionary *_decorationViewReuseQueues;
    NSMutableSet *_indexPathsForHighlightedItems;
    int _reloadingSuspendedCount;
    PSTCollectionReusableView *_firstResponderView;
    UIView *_newContentView;
    int _firstResponderViewType;
    NSString *_firstResponderViewKind;
    NSIndexPath *_firstResponderIndexPath;
    NSMutableDictionary *_allVisibleViewsDict;
    NSIndexPath *_pendingSelectionIndexPath;
    NSMutableSet *_pendingDeselectionIndexPaths;
    PSTCollectionViewData *_collectionViewData;
    PSTCollectionViewUpdate *_update;           // the batch being applied, for the layout
    CGRect _visibleBoundRects;
    CGRect _preRotationBounds;
    CGPoint _rotationBoundsOffset;
    int _rotationAnimationCount;
    BOOL _pstMeasuringSelfSizing;
    // Prefetching (iOS 10): items already announced and not yet displayed, and where the last pass stood.
    NSMutableSet *_pstPrefetchedIndexPaths;
    CGPoint _pstPrefetchLastOrigin;
    BOOL _pstPrefetchHasOrigin;
    BOOL _pstPrefetchDisabled;
    __unsafe_unretained id<PSTCollectionViewDataSourcePrefetching> _prefetchDataSource;
    NSUInteger _batchDepth;                     // performBatchUpdates: blocks currently running
    NSMutableArray *_insertItems;
    NSMutableArray *_deleteItems;
    NSMutableArray *_reloadItems;
    NSMutableArray *_moveItems;
    UITouch *_currentTouch;

    NSMutableArray *_updateCompletionHandlers;  // one per performBatchUpdates: in the current batch

    NSMutableDictionary *_cellClassDict;
    NSMutableDictionary *_cellNibDict;
    NSMutableDictionary *_supplementaryViewClassDict;
    NSMutableDictionary *_supplementaryViewNibDict;
    NSMutableDictionary *_cellNibExternalObjectsTables;
    NSMutableDictionary *_supplementaryViewNibExternalObjectsTables;
    struct {
        unsigned int delegateShouldHighlightItemAtIndexPath : 1;
        unsigned int delegateDidHighlightItemAtIndexPath : 1;
        unsigned int delegateDidUnhighlightItemAtIndexPath : 1;
        unsigned int delegateShouldSelectItemAtIndexPath : 1;
        unsigned int delegateShouldDeselectItemAtIndexPath : 1;
        unsigned int delegateDidSelectItemAtIndexPath : 1;
        unsigned int delegateDidDeselectItemAtIndexPath : 1;
        unsigned int delegateSupportsMenus : 1;
        unsigned int delegateWillDisplayCell : 1;
        unsigned int delegateWillDisplaySupplementaryView : 1;
        unsigned int delegateDidEndDisplayingCell : 1;
        unsigned int delegateDidEndDisplayingSupplementaryView : 1;
        unsigned int dataSourceNumberOfSections : 1;
        unsigned int dataSourceViewForSupplementaryElement : 1;
        unsigned int reloadSkippedDuringSuspension : 1;
        unsigned int scheduledUpdateVisibleCells : 1;
        unsigned int scheduledUpdateVisibleCellLayoutAttributes : 1;
        unsigned int allowsSelection : 1;
        unsigned int allowsMultipleSelection : 1;
        unsigned int updating : 1;
        unsigned int fadeCellsForBoundsChange : 1;
        unsigned int updatingLayout : 1;
        unsigned int needsReload : 1;
        unsigned int reloading : 1;
        unsigned int skipLayoutDuringSnapshotting : 1;
        unsigned int layoutInvalidatedSinceLastCellUpdate : 1;
        unsigned int doneFirstLayout : 1;
    }_collectionViewFlags;
    CGPoint _lastLayoutOffset;
    // Scratch collections reused by updateVisibleCellsNow: one pass used to
    // allocate two NSSets, an NSArray and an NSMutableDictionary.
    NSMutableSet *_pstVisibleItemKeysScratch;
    NSMutableArray *_pstVisibleItemKeyListScratch;
    NSMutableArray *_pstRetiredViewsScratch;      // retired this pass, enqueued once arrivals exist
    NSMutableArray *_pstRetiredTypesScratch;
    NSMutableArray *_pstVisibleItemKeysToRemoveScratch;
    NSMutableArray *_pstFloatingViewsScratch;
    // Identity of the last completed visible-cell pass.  When the data cache
    // hands back the same attribute generation for the same bounds and no view
    // was added/removed since, repeating the pass can not change anything.
    NSUInteger _pstLastVisibleLayoutAttributesGeneration;
    CGRect _pstLastVisibleBounds;
    BOOL _pstVisibleViewsMatchAttributes;
    // Layout attributes currently being applied while a data-source creates a
    // cell; dequeueReusableCell... reuses them instead of deriving a second copy.
    PSTCollectionViewLayoutAttributes *_pstLayoutAttributesBeingApplied;
    // True while any visible reusable view has zIndex > 0.  addControlledSubview
    // only has to scan/reorder subviews when this is true; the common cell-only
    // grid must not copy and scan the whole subview array per inserted cell.
    BOOL _pstHasFloatingViews;
    BOOL _pstDeferWillDisplayForFitting;
    NSUInteger _pstDisplayDeferCount;
    // Views created in this pass whose willDisplay waits for the fitting transaction: UIKit announces a cell
    // only after its preferred attributes have been applied, and the fits happen inside that transaction.
    NSMutableSet *_pstPendingDisplayKeys;
    char filler[232]; // [HACK] Our class needs to be larger than Apple's class for the superclass change to work.
}
@property (nonatomic, strong) PSTCollectionViewData *collectionViewData;
@property (nonatomic, strong, readonly) PSTCollectionViewExt *extVars;
@property (nonatomic, readonly) PSTCollectionViewUpdate *currentUpdate;
@property (nonatomic, readonly) NSDictionary *visibleViewsDict;
@property (nonatomic, assign) CGRect visibleBoundRects;
@end

// Used by PSTCollectionView for external variables.
// (We need to keep the total class size equal to the UICollectionView variant)
@interface PSTCollectionViewExt : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, unsafe_unretained) id<PSTCollectionViewDelegate> collectionViewDelegate;
@property (nonatomic, strong) PSTCollectionViewLayout *nibLayout;
@property (nonatomic, strong) NSDictionary *nibCellsExternalObjects;
@property (nonatomic, strong) NSDictionary *supplementaryViewsExternalObjects;
@property (nonatomic, strong) NSIndexPath *touchingIndexPath;
@property (nonatomic, strong) NSIndexPath *currentIndexPath;
@property (nonatomic, strong) UILongPressGestureRecognizer *menuRecognizer;
@property (nonatomic, strong) NSIndexPath *menuIndexPath; // where menuRecognizer was allowed to begin
@property (nonatomic, strong) PSTCollectionViewCell *menuCell; // the cell the editing menu is shown for
@end

@interface PSTCollectionView (EditingMenu)
- (NSIndexPath *)pstMenuIndexPathForGesture:(UIGestureRecognizer *)recognizer;
@end

@implementation PSTCollectionViewExt

// A recognizer that begins keeps the scroll view's pan from starting, so without a menu to show it has to fail.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    self.menuIndexPath = [(PSTCollectionView *)recognizer.view pstMenuIndexPathForGesture:recognizer];
    return self.menuIndexPath != nil;
}

@end

const char kPSTColletionViewExt;

@implementation PSTCollectionView

@synthesize collectionViewLayout = _layout;
@synthesize currentUpdate = _update;
@synthesize visibleViewsDict = _allVisibleViewsDict;

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSObject

// YES when applying `attributes` to `view` would be a complete no-op: the view
// already stores an attribute set with the same visible geometry and every view
// property applyLayoutAttributes: writes already has those values.  This lets a
// scroll pass skip CoreAnimation property writes for the cells that stay put.
static BOOL PSTLayoutAttributesAppliedIgnoringViewHidden(PSTCollectionViewLayoutAttributes *attributes, PSTCollectionReusableView *view, BOOL ignoreViewHidden);
static BOOL PSTLayoutAttributesAlreadyApplied(PSTCollectionViewLayoutAttributes *attributes, PSTCollectionReusableView *view) {
    return PSTLayoutAttributesAppliedIgnoringViewHidden(attributes, view, NO);
}
// ignoreViewHidden: a view just configured by the data source may have been hidden by the app; UIKit applies a
// new cell's attributes once, at dequeue, and does not reset that afterwards.
static BOOL PSTLayoutAttributesAppliedIgnoringViewHidden(PSTCollectionViewLayoutAttributes *attributes, PSTCollectionReusableView *view, BOOL ignoreViewHidden) {
    PSTCollectionViewLayoutAttributes *current = view.layoutAttributes;
    if (!current) return NO;
    if (current == attributes) return YES;
    // Identity matters even when the frame is unchanged: cells can be re-indexed
    // by an insert/delete while keeping their geometry.
    if (![current.indexPath isEqual:attributes.indexPath]) return NO;
    if (current.representedElementCategory != attributes.representedElementCategory) return NO;
    if (current.elementKind != attributes.elementKind && ![current.elementKind isEqual:attributes.elementKind]) return NO;
    if (!CGRectEqualToRect(current.frame, attributes.frame)) return NO;
    if (current.hidden != attributes.hidden) return NO;
    if (current.alpha != attributes.alpha) return NO;
    if (current.zIndex != attributes.zIndex) return NO;
    if (!CATransform3DEqualToTransform(current.transform3D, attributes.transform3D)) return NO;
    // The view itself must still match as well; otherwise re-apply (and repair).
    if (!CGSizeEqualToSize(view.bounds.size, attributes.size)) return NO;
    if (!CGPointEqualToPoint(view.center, attributes.center)) return NO;
    if (!ignoreViewHidden && view.hidden != attributes.hidden) return NO;
    if (view.layer.opacity != attributes.alpha) return NO;
    if (view.layer.zPosition != attributes.zIndex) return NO;
    if (!CATransform3DEqualToTransform(view.layer.transform, attributes.transform3D)) return NO;
    return YES;
}

// The compatibility layer mapped a registered UIKit cell class onto the PST
// class; this only has to be resolved once per process, not per created cell.
static Class PSTNativeCollectionViewCellClass(void) {
    static Class cachedClass = Nil;
    static BOOL resolved = NO;
    if (!resolved) {
        cachedClass = NSClassFromString(@"UICollectionViewCell");
        resolved = YES;
    }
    return cachedClass;
}

/// The state a view fades in from or out to when nothing else is specified.
static PSTCollectionViewLayoutAttributes *PSTFadedLayoutAttributes(PSTCollectionViewLayoutAttributes *attributes) {
    PSTCollectionViewLayoutAttributes *faded = [attributes copy];
    faded.alpha = 0;
    return faded;
}

/// UIKit retires views in an unspecified hash order; this one is deterministic.
static NSComparator const PSTCompareItemKeys = ^NSComparisonResult(PSTCollectionViewItemKey *x, PSTCollectionViewItemKey *y) {
    if (x.type != y.type) return x.type < y.type ? NSOrderedAscending : NSOrderedDescending;
    return [x.indexPath compare:y.indexPath];
};

static Class PSTNativeCollectionReusableViewClass(void) {
    static Class cachedClass = Nil;
    static BOOL resolved = NO;
    if (!resolved) {
        cachedClass = NSClassFromString(@"UICollectionReusableView");
        resolved = YES;
    }
    return cachedClass;
}

static void PSTCollectionViewCommonSetup(PSTCollectionView *_self) {
    _self.allowsSelection = YES;
    _self->_indexPathsForSelectedItems = [NSMutableSet new];
    _self->_indexPathsForHighlightedItems = [NSMutableSet new];
    _self->_cellReuseQueues = [NSMutableDictionary new];
    _self->_supplementaryViewReuseQueues = [NSMutableDictionary new];
    _self->_decorationViewReuseQueues = [NSMutableDictionary new];
    _self->_allVisibleViewsDict = [NSMutableDictionary new];
    _self->_cellClassDict = [NSMutableDictionary new];
    _self->_cellNibDict = [NSMutableDictionary new];
    _self->_supplementaryViewClassDict = [NSMutableDictionary new];
    _self->_supplementaryViewNibDict = [NSMutableDictionary new];

    // add class that saves additional ivars
    objc_setAssociatedObject(_self, &kPSTColletionViewExt, [PSTCollectionViewExt new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (id)initWithFrame:(CGRect)frame {
    PSTCollectionViewLayout *layout = nil; // assigned later
    return [self initWithFrame:frame collectionViewLayout:layout];
}

- (id)initWithFrame:(CGRect)frame collectionViewLayout:(PSTCollectionViewLayout *)layout {
    if ((self = [super initWithFrame:frame])) {
        // Set self as the UIScrollView's delegate
        [super setDelegate:self];

        PSTCollectionViewCommonSetup(self);
        self.collectionViewLayout = layout;
        _collectionViewData = [[PSTCollectionViewData alloc] initWithCollectionView:self layout:layout];
    }
    return self;
}

- (id)initWithCoder:(NSCoder *)inCoder {
    if ((self = [super initWithCoder:inCoder])) {
        // Set self as the UIScrollView's delegate
        [super setDelegate:self];

        PSTCollectionViewCommonSetup(self);

        self.extVars.nibLayout = [inCoder decodeObjectForKey:@"UICollectionLayout"];

        NSDictionary *cellExternalObjects = [inCoder decodeObjectForKey:@"UICollectionViewCellPrototypeNibExternalObjects"];
        NSDictionary *cellNibs = [inCoder decodeObjectForKey:@"UICollectionViewCellNibDict"];

        for (NSString *identifier in cellNibs.allKeys) {
            [_cellNibDict setObject:[cellNibs objectForKey:identifier] forKey:identifier];
        }

        self.extVars.nibCellsExternalObjects = cellExternalObjects;

        NSDictionary *supplementaryViewExternalObjects = [inCoder decodeObjectForKey:@"UICollectionViewSupplementaryViewPrototypeNibExternalObjects"];
        NSDictionary *supplementaryViewNibs = [inCoder decodeObjectForKey:@"UICollectionViewSupplementaryViewNibDict"];

        for (NSString *identifier in supplementaryViewNibs.allKeys) {
            [_supplementaryViewNibDict setObject:[supplementaryViewNibs objectForKey:identifier] forKey:identifier];
        }

        self.extVars.supplementaryViewsExternalObjects = supplementaryViewExternalObjects;
    }
    return self;
}

- (void)awakeFromNib {
    [super awakeFromNib];

    PSTCollectionViewLayout *nibLayout = self.extVars.nibLayout;
    if (nibLayout) {
        self.collectionViewLayout = nibLayout;
        self.extVars.nibLayout = nil;
    }
}

- (void)dealloc {
    // The app may keep the layout; its unretained reference must not outlive this view.
    if (_layout.collectionView == self) _layout.collectionView = nil;
    if (self.extVars.menuCell) [[NSNotificationCenter defaultCenter] removeObserver:self];
    self.extVars.menuRecognizer.delegate = nil;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"%@ collection view layout: %@", [super description], self.collectionViewLayout];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - UIView

- (void)layoutSubviews {
    [super layoutSubviews];

    // Adding alpha animation to make the relayouting smooth
    if (_collectionViewFlags.fadeCellsForBoundsChange) {
        CATransition *transition = [CATransition animation];
        transition.duration = 0.25f * PSTSimulatorAnimationDragCoefficient();
        transition.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        transition.type = kCATransitionFade;
        [self.layer addAnimation:transition forKey:@"rotationAnimation"];
    }

    [_collectionViewData validateLayoutInRect:self.bounds];

    // update cells
    if (_collectionViewFlags.fadeCellsForBoundsChange) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
    }

    if (!_collectionViewFlags.updatingLayout)
        [self updateVisibleCellsNow:YES];

    if (_collectionViewFlags.fadeCellsForBoundsChange) {
        [CATransaction commit];
    }

    // do we need to update contentSize?
    CGSize contentSize = [_collectionViewData collectionViewContentRect].size;
    if (!CGSizeEqualToSize(self.contentSize, contentSize)) {
        CGPoint previousContentOffset = self.contentOffset;
        CGSize previousBoundsSize = self.bounds.size;
        self.contentSize = contentSize;

        // if contentSize is different, we need to re-evaluate layout, bounds (contentOffset) might changed.
        // Only run the (expensive) visible-cell pass when the scroll position or
        // size actually moved; a pure content-size change cannot alter which
        // attributes are visible.
        [_collectionViewData validateLayoutInRect:self.bounds];
        if (_collectionViewFlags.updatingLayout ||
            !CGPointEqualToPoint(previousContentOffset, self.contentOffset) ||
            !CGSizeEqualToSize(previousBoundsSize, self.bounds.size)) {
            [self updateVisibleCellsNow:YES];
        }
    }

    if (_backgroundView) {
        _backgroundView.frame = (CGRect){.origin=self.contentOffset, .size=self.bounds.size};
    }

    _collectionViewFlags.fadeCellsForBoundsChange = NO;
    _collectionViewFlags.doneFirstLayout = YES;
}

- (void)setFrame:(CGRect)frame {
    if (!CGRectEqualToRect(frame, self.frame)) {
        CGRect bounds = (CGRect){.origin=self.contentOffset, .size=frame.size};
        BOOL shouldInvalidate = [self.collectionViewLayout shouldInvalidateLayoutForBoundsChange:bounds];
        [super setFrame:frame];
        if (shouldInvalidate) {
            [self invalidateLayout];
            _collectionViewFlags.fadeCellsForBoundsChange = YES;
        }
    }
}

- (void)setBounds:(CGRect)bounds {
    if (!CGRectEqualToRect(bounds, self.bounds)) {
        BOOL shouldInvalidate = [self.collectionViewLayout shouldInvalidateLayoutForBoundsChange:bounds];
        [super setBounds:bounds];
        if (shouldInvalidate) {
            [self invalidateLayout];
            _collectionViewFlags.fadeCellsForBoundsChange = YES;
        }
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - UIScrollViewDelegate

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidScroll:)]) {
        [delegate scrollViewDidScroll:scrollView];
    }
}

- (void)scrollViewDidZoom:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidZoom:)]) {
        [delegate scrollViewDidZoom:scrollView];
    }
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewWillBeginDragging:)]) {
        [delegate scrollViewWillBeginDragging:scrollView];
    }
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)targetContentOffset {
    // Let collectionViewLayout decide where to stop.
    *targetContentOffset = [[self collectionViewLayout] targetContentOffsetForProposedContentOffset:*targetContentOffset withScrollingVelocity:velocity];

    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:)]) {
        //if collectionViewDelegate implements this method, it may modify targetContentOffset as well
        [delegate scrollViewWillEndDragging:scrollView withVelocity:velocity targetContentOffset:targetContentOffset];
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidEndDragging:willDecelerate:)]) {
        [delegate scrollViewDidEndDragging:scrollView willDecelerate:decelerate];
    }

    // if we are in the middle of a cell touch event, perform the "touchEnded" simulation
    if (self.extVars.touchingIndexPath) {
        [self cellTouchCancelled];
    }
}

- (void)scrollViewWillBeginDecelerating:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewWillBeginDecelerating:)]) {
        [delegate scrollViewWillBeginDecelerating:scrollView];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidEndDecelerating:)]) {
        [delegate scrollViewDidEndDecelerating:scrollView];
    }
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidEndScrollingAnimation:)]) {
        [delegate scrollViewDidEndScrollingAnimation:scrollView];
    }
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(viewForZoomingInScrollView:)]) {
        return [delegate viewForZoomingInScrollView:scrollView];
    }
    return nil;
}

- (void)scrollViewWillBeginZooming:(UIScrollView *)scrollView withView:(UIView *)view {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewWillBeginZooming:withView:)]) {
        [delegate scrollViewWillBeginZooming:scrollView withView:view];
    }
}

- (void)scrollViewDidEndZooming:(UIScrollView *)scrollView withView:(UIView *)view atScale:(CGFloat)scale {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidEndZooming:withView:atScale:)]) {
        [delegate scrollViewDidEndZooming:scrollView withView:view atScale:scale];
    }
}

- (BOOL)scrollViewShouldScrollToTop:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewShouldScrollToTop:)]) {
        return [delegate scrollViewShouldScrollToTop:scrollView];
    }
    return YES;
}

- (void)scrollViewDidScrollToTop:(UIScrollView *)scrollView {
    id<PSTCollectionViewDelegate> delegate = self.extVars.collectionViewDelegate;
    if ((id)delegate != self && [delegate respondsToSelector:@selector(scrollViewDidScrollToTop:)]) {
        [delegate scrollViewDidScrollToTop:scrollView];
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Public

// The last registration for an identifier wins, whether it is a class or a nib; nil unregisters it.
- (void)registerClass:(Class)cellClass forCellWithReuseIdentifier:(NSString *)identifier {
    NSParameterAssert(identifier);
    [_cellNibDict removeObjectForKey:identifier];
    if (cellClass) [_cellClassDict setObject:cellClass forKey:identifier];
    else [_cellClassDict removeObjectForKey:identifier];
}

- (void)registerClass:(Class)viewClass forSupplementaryViewOfKind:(NSString *)elementKind withReuseIdentifier:(NSString *)identifier {
    NSParameterAssert(elementKind);
    NSParameterAssert(identifier);
    NSString *kindAndIdentifier = [NSString stringWithFormat:@"%@/%@", elementKind, identifier];
    [_supplementaryViewNibDict removeObjectForKey:kindAndIdentifier];
    if (viewClass) [_supplementaryViewClassDict setObject:viewClass forKey:kindAndIdentifier];
    else [_supplementaryViewClassDict removeObjectForKey:kindAndIdentifier];
}

- (void)registerNib:(UINib *)nib forCellWithReuseIdentifier:(NSString *)identifier {
    NSParameterAssert(identifier);
    [_cellClassDict removeObjectForKey:identifier];
    if (nib) [_cellNibDict setObject:nib forKey:identifier];
    else [_cellNibDict removeObjectForKey:identifier];
}

- (void)registerNib:(UINib *)nib forSupplementaryViewOfKind:(NSString *)kind withReuseIdentifier:(NSString *)identifier {
    NSParameterAssert(kind);
    NSParameterAssert(identifier);
    NSString *kindAndIdentifier = [NSString stringWithFormat:@"%@/%@", kind, identifier];
    [_supplementaryViewClassDict removeObjectForKey:kindAndIdentifier];
    if (nib) [_supplementaryViewNibDict setObject:nib forKey:kindAndIdentifier];
    else [_supplementaryViewNibDict removeObjectForKey:kindAndIdentifier];
}

/// Instantiates a registered nib. Like UIKit, a nib is only looked at when a view is needed from it.
- (id)viewFromNib:(UINib *)nib externalObjects:(NSDictionary *)externalObjects identifier:(NSString *)identifier {
    NSArray *objects = [nib instantiateWithOwner:self options:externalObjects ? @{UINibExternalObjects : externalObjects} : nil];
    if (objects.count != 1 || ![[objects objectAtIndex:0] isKindOfClass:PSTCollectionReusableView.class])
        [NSException raise:NSInternalInconsistencyException format:@"invalid nib registered for identifier (%@) - nib must contain exactly one top level object which must be a UICollectionReusableView instance", identifier];
    return [objects objectAtIndex:0];
}

static void PSTRaiseUnregistered(NSString *kind, NSString *identifier) {
    [NSException raise:NSInternalInconsistencyException format:@"could not dequeue a view of kind: %@ with identifier %@ - must register a nib or a class for the identifier or connect a prototype cell in a storyboard", kind, identifier];
}

- (id)dequeueReusableCellWithReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath {
    // de-queue cell (if available)
    NSMutableArray *reusableCells = [_cellReuseQueues objectForKey:identifier];
    PSTCollectionViewCell *cell = [reusableCells lastObject];
    PSTCollectionViewLayoutAttributes *attributes = nil;
    if (_pstLayoutAttributesBeingApplied &&
        _pstLayoutAttributesBeingApplied.isCell &&
        [_pstLayoutAttributesBeingApplied.indexPath isEqual:indexPath]) {
        // Cell creation from updateVisibleCellsNow: this pass already computed the
        // attributes, no need to derive them a second time.
        attributes = _pstLayoutAttributesBeingApplied;
        PSTCollectionViewStatsCountersStorage[PSTStatItemDerivationsCached]++;
    } else {
        attributes = [self.collectionViewLayout layoutAttributesForItemAtIndexPath:indexPath];
    }

    if (cell) {
        // Native UIKit prepares a queued view when it is requested again, not
        // when it stops displaying. Keep delegate-observable state until then.
        [cell prepareForReuse];
        [reusableCells removeObjectAtIndex:reusableCells.count - 1];
    }else {
        UINib *cellNib = [_cellNibDict objectForKey:identifier];
        if (cellNib) {
            cell = [self viewFromNib:cellNib externalObjects:[self.extVars.nibCellsExternalObjects objectForKey:identifier] identifier:identifier];
        }else {
            Class cellClass = [_cellClassDict objectForKey:identifier];
            // compatibility layer
            Class collectionViewCellClass = PSTNativeCollectionViewCellClass();
            if (collectionViewCellClass && [cellClass isEqual:collectionViewCellClass]) {
                cellClass = PSTCollectionViewCell.class;
            }
            if (cellClass == nil) PSTRaiseUnregistered(PSTCollectionElementKindCell, identifier);
            if (attributes) {
                cell = [[cellClass alloc] initWithFrame:attributes.frame];
            }else {
                cell = [cellClass new];
            }
        }
        cell.collectionView = self;
        cell.reuseIdentifier = identifier;
    }

    [cell pstSetLayoutAttributes:attributes];

    return cell;
}

- (id)dequeueReusableSupplementaryViewOfKind:(NSString *)elementKind withReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath {
    NSString *kindAndIdentifier = [NSString stringWithFormat:@"%@/%@", elementKind, identifier];
    NSMutableArray *reusableViews = [_supplementaryViewReuseQueues objectForKey:kindAndIdentifier];
    PSTCollectionReusableView *view = [reusableViews lastObject];
    if (view) {
        [view prepareForReuse];
        [reusableViews removeObjectAtIndex:reusableViews.count - 1];
    }else {
        UINib *supplementaryViewNib = [_supplementaryViewNibDict objectForKey:kindAndIdentifier];
        if (supplementaryViewNib) {
            view = [self viewFromNib:supplementaryViewNib externalObjects:[self.extVars.supplementaryViewsExternalObjects objectForKey:kindAndIdentifier] identifier:identifier];
        }else {
            Class viewClass = [_supplementaryViewClassDict objectForKey:kindAndIdentifier];
            Class reusableViewClass = PSTNativeCollectionReusableViewClass();
            if (reusableViewClass && [viewClass isEqual:reusableViewClass]) {
                viewClass = PSTCollectionReusableView.class;
            }
            if (viewClass == nil) PSTRaiseUnregistered(elementKind, identifier);
            PSTCollectionViewLayoutAttributes *attributes = nil;
            if (_pstLayoutAttributesBeingApplied &&
                !_pstLayoutAttributesBeingApplied.isCell &&
                [_pstLayoutAttributesBeingApplied.representedElementKind isEqual:elementKind] &&
                [_pstLayoutAttributesBeingApplied.indexPath isEqual:indexPath]) {
                attributes = _pstLayoutAttributesBeingApplied;
                PSTCollectionViewStatsCountersStorage[PSTStatItemDerivationsCached]++;
            } else {
                attributes = [self.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:elementKind atIndexPath:indexPath];
            }
            view = [[viewClass alloc] initWithFrame:attributes ? attributes.frame : CGRectZero];
        }
        view.collectionView = self;
        view.reuseIdentifier = identifier;
    }

    return view;
}

- (id)dequeueReusableOrCreateDecorationViewOfKind:(NSString *)elementKind forIndexPath:(NSIndexPath *)indexPath {
    NSMutableArray *reusableViews = [_decorationViewReuseQueues objectForKey:elementKind];
    PSTCollectionReusableView *view = [reusableViews lastObject];
    PSTCollectionViewLayout *collectionViewLayout = self.collectionViewLayout;
    PSTCollectionViewLayoutAttributes *attributes = [collectionViewLayout layoutAttributesForDecorationViewOfKind:elementKind atIndexPath:indexPath];

    if (view) {
        [view prepareForReuse];
        [reusableViews removeObjectAtIndex:reusableViews.count - 1];
    }else {
        UINib *decorationViewNib = [collectionViewLayout.decorationViewNibDict objectForKey:elementKind];
        if (decorationViewNib) {
            view = [self viewFromNib:decorationViewNib externalObjects:[collectionViewLayout.decorationViewExternalObjectsTables objectForKey:elementKind] identifier:elementKind];
        }else {
            NSDictionary *decorationViewClassDict = collectionViewLayout.decorationViewClassDict;
            Class viewClass = [decorationViewClassDict objectForKey:elementKind];
            Class reusableViewClass = PSTNativeCollectionReusableViewClass();
            if (reusableViewClass && [viewClass isEqual:reusableViewClass]) {
                viewClass = PSTCollectionReusableView.class;
            }
            if (viewClass == nil) {
                @throw [NSException exceptionWithName:NSInvalidArgumentException reason:[NSString stringWithFormat:@"Class not registered for identifier %@", elementKind] userInfo:nil];
            }
            if (attributes) {
                view = [[viewClass alloc] initWithFrame:attributes.frame];
            }else {
                view = [viewClass new];
            }
        }
        view.collectionView = self;
        view.reuseIdentifier = elementKind;
    }

    [view pstSetLayoutAttributes:attributes];

    return view;
}

- (NSArray *)allCells {
    NSMutableArray *cells = [NSMutableArray arrayWithCapacity:_allVisibleViewsDict.count];
    NSEnumerator *enumerator = [_allVisibleViewsDict objectEnumerator];
    id evaluatedObject = nil;
    while ((evaluatedObject = [enumerator nextObject]) != nil) {
        if ([evaluatedObject isKindOfClass:PSTCollectionViewCell.class]) {
            [cells addObject:evaluatedObject];
        }
    }
    return cells;
}

- (NSArray *)visibleCells {
    NSMutableArray *cells = [NSMutableArray arrayWithCapacity:_allVisibleViewsDict.count];
    NSEnumerator *enumerator = [_allVisibleViewsDict objectEnumerator];
    id evaluatedObject = nil;
    while ((evaluatedObject = [enumerator nextObject]) != nil) {
        if ([evaluatedObject isKindOfClass:PSTCollectionViewCell.class] && CGRectIntersectsRect(self.bounds, [evaluatedObject frame])) {
            [cells addObject:evaluatedObject];
        }
    }
    return cells;
}

- (void)reloadData {
    if (_reloadingSuspendedCount != 0) {
        _collectionViewFlags.reloadSkippedDuringSuspension = YES; // done by -resumeReloads
        return;
    }
    [_pstPrefetchedIndexPaths removeAllObjects];
    _pstPrefetchHasOrigin = NO;
    // Index paths identify new content after a reload; neither measured sizes nor
    // the stable-item set may survive into the next data generation.
    if ([_layout isKindOfClass:[PSTCollectionViewFlowLayout class]])
        [(PSTCollectionViewFlowLayout *)_layout pstResetMeasuredSizes];
    [self invalidateLayout];
    // Retire every visible view the way UIKit does: remove it, tell the delegate it stopped being
    // displayed, and return it to its reuse queue (so the next pass dequeues instead of allocating).
    // Detach the old dictionary before callbacks. Its entries are already the
    // retirement snapshot; copying them and then clearing the original doubles
    // the key/value retain-and-release work on every reload.
    NSDictionary *retiring = _allVisibleViewsDict;
    _allVisibleViewsDict = [NSMutableDictionary new];
    for (PSTCollectionViewItemKey *key in [[retiring allKeys] sortedArrayUsingComparator:PSTCompareItemKeys])
        [self pstRetireView:[retiring objectForKey:key] forKey:key];

    for (NSIndexPath *indexPath in _indexPathsForSelectedItems) {
        PSTCollectionViewCell *selectedCell = [self cellForItemAtIndexPath:indexPath];
        selectedCell.selected = NO;
        selectedCell.highlighted = NO;
    }
    [_indexPathsForSelectedItems removeAllObjects];
    [_indexPathsForHighlightedItems removeAllObjects];
    _pstVisibleViewsMatchAttributes = NO;
    _pstHasFloatingViews = NO;

    [self setNeedsLayout];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Query Grid

- (NSInteger)numberOfSections {
    return [_collectionViewData numberOfSections];
}

- (NSInteger)numberOfItemsInSection:(NSInteger)section {
    return [_collectionViewData numberOfItemsInSection:section];
}

- (PSTCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
    return [[self collectionViewLayout] layoutAttributesForItemAtIndexPath:indexPath];
}

- (PSTCollectionViewLayoutAttributes *)layoutAttributesForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath {
    return [[self collectionViewLayout] layoutAttributesForSupplementaryViewOfKind:kind atIndexPath:indexPath];
}

- (NSIndexPath *)indexPathForItemAtPoint:(CGPoint)point {
    // Only items count: a header, footer or decoration at the point is not one. The front-most item wins.
    PSTCollectionViewLayoutAttributes *found = nil;
    for (PSTCollectionViewLayoutAttributes *attributes in [self.collectionViewLayout layoutAttributesForElementsInRect:CGRectMake(point.x, point.y, 1, 1)]) {
        if (attributes.isCell && CGRectContainsPoint(attributes.frame, point) && (!found || attributes.zIndex >= found.zIndex)) found = attributes;
    }
    return found.indexPath;
}

- (NSIndexPath *)indexPathForCell:(PSTCollectionViewCell *)cell {
    __block NSIndexPath *indexPath = nil;
    [_allVisibleViewsDict enumerateKeysAndObjectsWithOptions:kNilOptions usingBlock:^(id key, id obj, BOOL *stop) {
        PSTCollectionViewItemKey *itemKey = (PSTCollectionViewItemKey *)key;
        if (itemKey.type == PSTCollectionViewItemTypeCell) {
            PSTCollectionViewCell *currentCell = (PSTCollectionViewCell *)obj;
            if (currentCell == cell) {
                indexPath = itemKey.indexPath;
                *stop = YES;
            }
        }
    }];
    return indexPath;
}

- (NSArray *)visibleSupplementaryViewsOfKind:(NSString *)elementKind {
    NSMutableArray *views = [NSMutableArray array];
    [_allVisibleViewsDict enumerateKeysAndObjectsUsingBlock:^(PSTCollectionViewItemKey *key, id view, BOOL *stop) {
        if (key.type != PSTCollectionViewItemTypeSupplementaryView) return;
        if (elementKind && ![key.identifier isEqualToString:elementKind]) return;
        [views addObject:view];
    }];
    return views;
}

- (NSArray *)indexPathsForVisibleSupplementaryElementsOfKind:(NSString *)elementKind {
    NSMutableArray *paths = [NSMutableArray array];
    [_allVisibleViewsDict enumerateKeysAndObjectsUsingBlock:^(PSTCollectionViewItemKey *key, id view, BOOL *stop) {
        if (key.type != PSTCollectionViewItemTypeSupplementaryView) return;
        if (elementKind && ![key.identifier isEqualToString:elementKind]) return;
        [paths addObject:key.indexPath];
    }];
    return paths;
}

- (PSTCollectionViewCell *)cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    return [_allVisibleViewsDict objectForKey:[PSTCollectionViewItemKey collectionItemKeyForCellWithIndexPath:indexPath]];
}

- (PSTCollectionReusableView *)supplementaryViewForElementKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)indexPath {
    PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey new];
    key.type = PSTCollectionViewItemTypeSupplementaryView;
    key.identifier = elementKind;
    key.indexPath = indexPath;
    return [_allVisibleViewsDict objectForKey:key];
}

- (NSArray *)indexPathsForVisibleItems {
    NSArray *visibleCells = self.visibleCells;
    NSMutableArray *indexPaths = [NSMutableArray arrayWithCapacity:visibleCells.count];

    [visibleCells enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
        PSTCollectionViewCell *cell = (PSTCollectionViewCell *)obj;
        [indexPaths addObject:cell.layoutAttributes.indexPath];
    }];

    return indexPaths;
}

// returns nil or an array of selected index paths
- (NSArray *)indexPathsForSelectedItems {
    return [_indexPathsForSelectedItems allObjects];
}

// Interacting with the collection view.
- (void)scrollToItemAtIndexPath:(NSIndexPath *)indexPath atScrollPosition:(PSTCollectionViewScrollPosition)scrollPosition animated:(BOOL)animated {
    // Ensure grid is laid out; else we can't scroll.
    [self layoutSubviews];

    PSTCollectionViewLayoutAttributes *layoutAttributes = [self.collectionViewLayout layoutAttributesForItemAtIndexPath:indexPath];
    if (layoutAttributes) {
        CGRect targetRect = [self makeRect:layoutAttributes.frame toScrollPosition:scrollPosition];
        [self pstScrollItemFrame:layoutAttributes.frame targetRect:targetRect position:scrollPosition animated:animated];
        if (!animated && [_layout isKindOfClass:[PSTCollectionViewFlowLayout class]] &&
            [(PSTCollectionViewFlowLayout *)_layout pstUsesSelfSizing]) {
            // The first offset uses estimates. Measuring the newly visible cells can
            // shift the requested item's frame past that viewport; settle and retarget
            // the same item, without requiring the caller to issue another scroll.
            for (NSUInteger attempt = 0; attempt < 6; attempt++) {
                [self layoutSubviews];
                PSTCollectionViewLayoutAttributes *resolved = [_layout layoutAttributesForItemAtIndexPath:indexPath];
                if (!resolved) break;
                CGRect resolvedRect = [self makeRect:resolved.frame toScrollPosition:scrollPosition];
                CGPoint previousOffset = self.contentOffset;
                [self pstScrollItemFrame:resolved.frame targetRect:resolvedRect position:scrollPosition animated:NO];
                if (CGPointEqualToPoint(previousOffset, self.contentOffset)) break;
            }
        }
    }
}

- (void)pstScrollItemFrame:(CGRect)itemFrame targetRect:(CGRect)targetRect position:(PSTCollectionViewScrollPosition)position animated:(BOOL)animated {
    NSUInteger vertical = position & 0x07;
    NSUInteger horizontal = position & 0x38;
    if (!vertical && !horizontal) {
        [self scrollRectToVisible:targetRect animated:animated];
        return;
    }
    // Explicit vertical alignment uses the inset-adjusted viewport. Asking
    // scrollRectToVisible to show a full-bounds rect chooses its own edge when
    // that rect is larger than the usable viewport, losing top/center alignment.
    UIEdgeInsets inset = self.contentInset;
    CGPoint offset = self.contentOffset;
    if (vertical) {
        CGFloat available = MAX(0, self.bounds.size.height - inset.top - inset.bottom);
        CGFloat y = CGRectGetMinY(itemFrame) - inset.top;
        if (vertical == PSTCollectionViewScrollPositionCenteredVertically)
            y = CGRectGetMidY(itemFrame) - inset.top - available / 2;
        else if (vertical == PSTCollectionViewScrollPositionBottom)
            y = CGRectGetMaxY(itemFrame) - self.bounds.size.height + inset.bottom;
        CGFloat maximum = MAX(-inset.top, self.contentSize.height - self.bounds.size.height + inset.bottom);
        offset.y = MIN(maximum, MAX(-inset.top, y));
    }
    if (horizontal) {
        CGFloat available = MAX(0, self.bounds.size.width - inset.left - inset.right);
        CGFloat x = CGRectGetMinX(itemFrame) - inset.left;
        if (horizontal == PSTCollectionViewScrollPositionCenteredHorizontally)
            x = CGRectGetMidX(itemFrame) - inset.left - available / 2;
        else if (horizontal == PSTCollectionViewScrollPositionRight)
            x = CGRectGetMaxX(itemFrame) - self.bounds.size.width + inset.right;
        CGFloat maximum = MAX(-inset.left, self.contentSize.width - self.bounds.size.width + inset.right);
        offset.x = MIN(maximum, MAX(-inset.left, x));
    }
    [self setContentOffset:offset animated:animated];
}

- (CGRect)makeRect:(CGRect)targetRect toScrollPosition:(PSTCollectionViewScrollPosition)scrollPosition {
    // split parameters
    NSUInteger verticalPosition = scrollPosition&0x07; // 0000 0111
    NSUInteger horizontalPosition = scrollPosition&0x38; // 0011 1000

    if (verticalPosition != PSTCollectionViewScrollPositionNone
            && verticalPosition != PSTCollectionViewScrollPositionTop
            && verticalPosition != PSTCollectionViewScrollPositionCenteredVertically
            && verticalPosition != PSTCollectionViewScrollPositionBottom) {
        @throw [NSException exceptionWithName:NSInvalidArgumentException reason:@"PSTCollectionViewScrollPosition: attempt to use a scroll position with multiple vertical positioning styles" userInfo:nil];
    }

    if (horizontalPosition != PSTCollectionViewScrollPositionNone
            && horizontalPosition != PSTCollectionViewScrollPositionLeft
            && horizontalPosition != PSTCollectionViewScrollPositionCenteredHorizontally
            && horizontalPosition != PSTCollectionViewScrollPositionRight) {
        @throw [NSException exceptionWithName:NSInvalidArgumentException reason:@"PSTCollectionViewScrollPosition: attempt to use a scroll position with multiple horizontal positioning styles" userInfo:nil];
    }

    CGRect frame = self.layer.bounds;
    CGFloat calculateX;
    CGFloat calculateY;

    switch (verticalPosition) {
        case PSTCollectionViewScrollPositionCenteredVertically:
            calculateY = fmax(targetRect.origin.y - ((frame.size.height / 2) - (targetRect.size.height / 2)), -self.contentInset.top);
            targetRect = CGRectMake(targetRect.origin.x, calculateY, targetRect.size.width, frame.size.height);
            break;
        case PSTCollectionViewScrollPositionTop:
            targetRect = CGRectMake(targetRect.origin.x, targetRect.origin.y, targetRect.size.width, frame.size.height);
            break;

        case PSTCollectionViewScrollPositionBottom:
            calculateY = fmax(targetRect.origin.y - (frame.size.height - targetRect.size.height), -self.contentInset.top);
            targetRect = CGRectMake(targetRect.origin.x, calculateY, targetRect.size.width, frame.size.height);
            break;
    }

    switch (horizontalPosition) {
        case PSTCollectionViewScrollPositionCenteredHorizontally:
            calculateX = targetRect.origin.x - ((frame.size.width / 2) - (targetRect.size.width / 2));
            targetRect = CGRectMake(calculateX, targetRect.origin.y, frame.size.width, targetRect.size.height);
            break;

        case PSTCollectionViewScrollPositionLeft:
            targetRect = CGRectMake(targetRect.origin.x, targetRect.origin.y, frame.size.width, targetRect.size.height);
            break;

        case PSTCollectionViewScrollPositionRight:
            calculateX = targetRect.origin.x - (frame.size.width - targetRect.size.width);
            targetRect = CGRectMake(calculateX, targetRect.origin.y, frame.size.width, targetRect.size.height);
            break;
    }

    return targetRect;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Touch Handling

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];

    // reset touching state vars
    self.extVars.touchingIndexPath = nil;
    self.extVars.currentIndexPath = nil;

    CGPoint touchPoint = [[touches anyObject] locationInView:self];
    NSIndexPath *indexPath = [self indexPathForItemAtPoint:touchPoint];
    if (indexPath && self.allowsSelection) {
        if (![self highlightItemAtIndexPath:indexPath animated:YES scrollPosition:PSTCollectionViewScrollPositionNone notifyDelegate:YES])
            return;

        self.extVars.touchingIndexPath = indexPath;
        self.extVars.currentIndexPath = indexPath;

        if (!self.allowsMultipleSelection) {
            // temporally unhighlight background on touchesBegan (keeps selected by _indexPathsForSelectedItems)
            // single-select only mode only though
            NSIndexPath *tempDeselectIndexPath = _indexPathsForSelectedItems.anyObject;
            if (tempDeselectIndexPath && ![tempDeselectIndexPath isEqual:self.extVars.touchingIndexPath]) {
                // iOS6 UICollectionView deselects cell without notification
                PSTCollectionViewCell *selectedCell = [self cellForItemAtIndexPath:tempDeselectIndexPath];
                selectedCell.selected = NO;
            }
        }
    }
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];

    // allows moving between highlight and unhighlight state only if setHighlighted is not overwritten
    if (self.extVars.touchingIndexPath) {
        CGPoint touchPoint = [[touches anyObject] locationInView:self];
        NSIndexPath *indexPath = [self indexPathForItemAtPoint:touchPoint];

        // moving out of bounds
        if ([self.extVars.currentIndexPath isEqual:self.extVars.touchingIndexPath] &&
                ![indexPath isEqual:self.extVars.touchingIndexPath] &&
                [self unhighlightItemAtIndexPath:self.extVars.touchingIndexPath animated:YES notifyDelegate:YES shouldCheckHighlight:YES]) {
            self.extVars.currentIndexPath = indexPath;
            // moving back into the original touching cell
        }else if (![self.extVars.currentIndexPath isEqual:self.extVars.touchingIndexPath] &&
                [indexPath isEqual:self.extVars.touchingIndexPath]) {
            [self highlightItemAtIndexPath:self.extVars.touchingIndexPath animated:YES scrollPosition:PSTCollectionViewScrollPositionNone notifyDelegate:YES];
            self.extVars.currentIndexPath = self.extVars.touchingIndexPath;
        }
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];

    if (self.extVars.touchingIndexPath) {
        // first unhighlight the touch operation
        [self unhighlightItemAtIndexPath:self.extVars.touchingIndexPath animated:YES notifyDelegate:YES];

        CGPoint touchPoint = [[touches anyObject] locationInView:self];
        NSIndexPath *indexPath = [self indexPathForItemAtPoint:touchPoint];
        if ([indexPath isEqual:self.extVars.touchingIndexPath]) {
            [self userSelectedItemAtIndexPath:indexPath];
        }
        else if (!self.allowsMultipleSelection) {
            NSIndexPath *tempDeselectIndexPath = _indexPathsForSelectedItems.anyObject;
            if (tempDeselectIndexPath && ![tempDeselectIndexPath isEqual:self.extVars.touchingIndexPath]) {
                [self cellTouchCancelled];
            }
        }

        // for pedantic reasons only - always set to nil on touchesBegan
        self.extVars.touchingIndexPath = nil;
        self.extVars.currentIndexPath = nil;
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];

    // do not mark touchingIndexPath as nil because whoever cancelled this touch will need to signal a touch up event later
    if (self.extVars.touchingIndexPath) {
        // first unhighlight the touch operation
        [self unhighlightItemAtIndexPath:self.extVars.touchingIndexPath animated:YES notifyDelegate:YES];
    }
}

- (void)cellTouchCancelled {
    // turn on ALL the *should be selected* cells (iOS6 UICollectionView does no state keeping or other fancy optimizations)
    // there should be no notifications as this is a silent "turn everything back on"
    for (NSIndexPath *tempDeselectedIndexPath in [_indexPathsForSelectedItems copy]) {
        PSTCollectionViewCell *selectedCell = [self cellForItemAtIndexPath:tempDeselectedIndexPath];
        selectedCell.selected = YES;
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Editing Menu

/// The item under the touch when the delegate allows a menu for it.
- (NSIndexPath *)pstMenuIndexPathForGesture:(UIGestureRecognizer *)recognizer {
    NSIndexPath *indexPath = [self indexPathForItemAtPoint:[recognizer locationInView:self]];
    if (!indexPath || ![self cellForItemAtIndexPath:indexPath] || !_collectionViewFlags.delegateSupportsMenus) return nil;
    return [self.delegate collectionView:self shouldShowMenuForItemAtIndexPath:indexPath] ? indexPath : nil;
}

- (void)pstHandleMenuGesture:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *indexPath = self.extVars.menuIndexPath;
    PSTCollectionViewCell *cell = indexPath ? [self cellForItemAtIndexPath:indexPath] : nil;
    if (!cell) return;

    // The touch belongs to the menu now: it must not select the item when it ends.
    if (self.extVars.touchingIndexPath) {
        [self unhighlightItemAtIndexPath:self.extVars.touchingIndexPath animated:YES notifyDelegate:YES];
        self.extVars.touchingIndexPath = nil;
        self.extVars.currentIndexPath = nil;
        [self cellTouchCancelled];
    }

    [self pstMenuDidHide:nil];
    self.extVars.menuCell = cell;
    [cell pstSetShowingMenu:YES];
    if (![cell becomeFirstResponder]) {
        [self pstMenuDidHide:nil];
        return;
    }
    // The menu asks the first responder which of its items apply, and does not appear when none does.
    UIMenuController *menu = [UIMenuController sharedMenuController];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pstMenuDidHide:) name:UIMenuControllerDidHideMenuNotification object:nil];
    [menu setTargetRect:cell.bounds inView:cell];
    [menu setMenuVisible:YES animated:YES];
}

- (void)pstMenuDidHide:(NSNotification *)notification {
    PSTCollectionViewCell *cell = self.extVars.menuCell;
    if (!cell) return;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:UIMenuControllerDidHideMenuNotification object:nil];
    self.extVars.menuCell = nil;
    [cell pstSetShowingMenu:NO];
    [cell resignFirstResponder];
}

- (BOOL)pstCanPerformAction:(SEL)action forCell:(PSTCollectionViewCell *)cell sender:(id)sender {
    NSIndexPath *indexPath = [self indexPathForCell:cell];
    id<PSTCollectionViewDelegate> delegate = self.delegate;
    return indexPath && [delegate respondsToSelector:@selector(collectionView:canPerformAction:forItemAtIndexPath:withSender:)] &&
        [delegate collectionView:self canPerformAction:action forItemAtIndexPath:indexPath withSender:sender];
}

- (void)pstPerformAction:(SEL)action forCell:(PSTCollectionViewCell *)cell sender:(id)sender {
    NSIndexPath *indexPath = [self indexPathForCell:cell];
    id<PSTCollectionViewDelegate> delegate = self.delegate;
    if (indexPath && [delegate respondsToSelector:@selector(collectionView:performAction:forItemAtIndexPath:withSender:)])
        [delegate collectionView:self performAction:action forItemAtIndexPath:indexPath withSender:sender];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Selection

- (void)userSelectedItemAtIndexPath:(NSIndexPath *)indexPath {
    if (self.allowsMultipleSelection && [_indexPathsForSelectedItems containsObject:indexPath]) {
        [self deselectItemAtIndexPath:indexPath animated:YES notifyDelegate:YES];
    }
    else if (self.allowsSelection) {
        if (_collectionViewFlags.delegateShouldSelectItemAtIndexPath && ![self.delegate collectionView:self shouldSelectItemAtIndexPath:indexPath]) {
            [self cellTouchCancelled]; // the previous selection stays, so show it again
            return;
        }
        [self selectItemAtIndexPath:indexPath animated:YES scrollPosition:PSTCollectionViewScrollPositionNone notifyDelegate:YES];
    }
}

// The delegate and storyboard segues only hear of selections the user makes.
- (void)selectItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated scrollPosition:(PSTCollectionViewScrollPosition)scrollPosition notifyDelegate:(BOOL)notifyDelegate {
    if (!self.allowsMultipleSelection) {
        for (NSIndexPath *selectedIndexPath in [_indexPathsForSelectedItems allObjects])
            if (![selectedIndexPath isEqual:indexPath]) [self deselectItemAtIndexPath:selectedIndexPath animated:animated notifyDelegate:notifyDelegate];
    }

    PSTCollectionViewCell *selectedCell = [self cellForItemAtIndexPath:indexPath];
    selectedCell.selected = YES;
    [_indexPathsForSelectedItems addObject:indexPath];
    if (notifyDelegate) [selectedCell performSelectionSegue];

    if (scrollPosition != PSTCollectionViewScrollPositionNone)
        [self scrollToItemAtIndexPath:indexPath atScrollPosition:scrollPosition animated:animated];

    if (notifyDelegate && _collectionViewFlags.delegateDidSelectItemAtIndexPath)
        [self.delegate collectionView:self didSelectItemAtIndexPath:indexPath];
}

- (void)selectItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated scrollPosition:(PSTCollectionViewScrollPosition)scrollPosition {
    if (!self.allowsSelection) return;
    if (!indexPath) { // documented as clearing the selection
        for (NSIndexPath *selectedIndexPath in [_indexPathsForSelectedItems allObjects])
            [self deselectItemAtIndexPath:selectedIndexPath animated:animated notifyDelegate:NO];
        return;
    }
    [self selectItemAtIndexPath:indexPath animated:animated scrollPosition:scrollPosition notifyDelegate:NO];
}

- (void)deselectItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated {
    [self deselectItemAtIndexPath:indexPath animated:animated notifyDelegate:NO];
}

- (void)deselectItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated notifyDelegate:(BOOL)notifyDelegate {
    BOOL shouldDeselect = YES;
    // deselect only relevant during multi mode
    if (self.allowsMultipleSelection && notifyDelegate && _collectionViewFlags.delegateShouldDeselectItemAtIndexPath) {
        shouldDeselect = [self.delegate collectionView:self shouldDeselectItemAtIndexPath:indexPath];
    }

    if (shouldDeselect && [_indexPathsForSelectedItems containsObject:indexPath]) {
        PSTCollectionViewCell *selectedCell = [self cellForItemAtIndexPath:indexPath];
        if (selectedCell) {
            if (selectedCell.selected) {
                selectedCell.selected = NO;
            }
        }
        [_indexPathsForSelectedItems removeObject:indexPath];

        if (notifyDelegate && _collectionViewFlags.delegateDidDeselectItemAtIndexPath) {
            [self.delegate collectionView:self didDeselectItemAtIndexPath:indexPath];
        }
    }
}

- (BOOL)highlightItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated scrollPosition:(PSTCollectionViewScrollPosition)scrollPosition notifyDelegate:(BOOL)notifyDelegate {
    BOOL shouldHighlight = YES;
    if (notifyDelegate && _collectionViewFlags.delegateShouldHighlightItemAtIndexPath) {
        shouldHighlight = [self.delegate collectionView:self shouldHighlightItemAtIndexPath:indexPath];
    }

    if (shouldHighlight) {
        PSTCollectionViewCell *highlightedCell = [self cellForItemAtIndexPath:indexPath];
        highlightedCell.highlighted = YES;
        [_indexPathsForHighlightedItems addObject:indexPath];

        if (scrollPosition != PSTCollectionViewScrollPositionNone) {
            [self scrollToItemAtIndexPath:indexPath atScrollPosition:scrollPosition animated:animated];
        }

        if (notifyDelegate && _collectionViewFlags.delegateDidHighlightItemAtIndexPath) {
            [self.delegate collectionView:self didHighlightItemAtIndexPath:indexPath];
        }
    }
    return shouldHighlight;
}

- (BOOL)unhighlightItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated notifyDelegate:(BOOL)notifyDelegate {
    return [self unhighlightItemAtIndexPath:indexPath animated:animated notifyDelegate:notifyDelegate shouldCheckHighlight:NO];
}

- (BOOL)unhighlightItemAtIndexPath:(NSIndexPath *)indexPath animated:(BOOL)animated notifyDelegate:(BOOL)notifyDelegate shouldCheckHighlight:(BOOL)check {
    if ([_indexPathsForHighlightedItems containsObject:indexPath]) {
        PSTCollectionViewCell *highlightedCell = [self cellForItemAtIndexPath:indexPath];
        // iOS6 does not notify any delegate if the cell was never highlighted (setHighlighted overwritten) during touchMoved
        if (check && !highlightedCell.highlighted) {
            return NO;
        }

        highlightedCell.highlighted = NO;

        [_indexPathsForHighlightedItems removeObject:indexPath];

        if (notifyDelegate && _collectionViewFlags.delegateDidUnhighlightItemAtIndexPath) {
            [self.delegate collectionView:self didUnhighlightItemAtIndexPath:indexPath];
        }

        return YES;
    }
    return NO;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Update Grid

- (void)insertSections:(NSIndexSet *)sections {
    [self updateSections:sections updateAction:PSTCollectionUpdateActionInsert];
}

- (void)deleteSections:(NSIndexSet *)sections {
    [self updateSections:sections updateAction:PSTCollectionUpdateActionDelete];
}

- (void)reloadSections:(NSIndexSet *)sections {
    [self updateSections:sections updateAction:PSTCollectionUpdateActionReload];
}

- (void)moveSection:(NSInteger)section toSection:(NSInteger)newSection {
    [self addUpdateItems:@[[[PSTCollectionViewUpdateItem alloc] initWithOldIndexPath:[NSIndexPath indexPathForRow:NSNotFound inSection:section]
            newIndexPath:[NSIndexPath indexPathForRow:NSNotFound inSection:newSection]]] updateAction:PSTCollectionUpdateActionMove];
}

- (void)insertItemsAtIndexPaths:(NSArray *)indexPaths {
    [self updateRowsAtIndexPaths:indexPaths updateAction:PSTCollectionUpdateActionInsert];
}

- (void)deleteItemsAtIndexPaths:(NSArray *)indexPaths {
    [self updateRowsAtIndexPaths:indexPaths updateAction:PSTCollectionUpdateActionDelete];
}

- (void)reloadItemsAtIndexPaths:(NSArray *)indexPaths {
    [self updateRowsAtIndexPaths:indexPaths updateAction:PSTCollectionUpdateActionReload];
}

- (void)moveItemAtIndexPath:(NSIndexPath *)indexPath toIndexPath:(NSIndexPath *)newIndexPath {
    [self addUpdateItems:@[[[PSTCollectionViewUpdateItem alloc] initWithOldIndexPath:indexPath newIndexPath:newIndexPath]]
            updateAction:PSTCollectionUpdateActionMove];
}

- (void)performBatchUpdates:(void (^)(void))updates completion:(void (^)(BOOL finished))completion {
    // Nestable: an inner batch only contributes its operations and completion to the outermost one.
    const BOOL outermost = _batchDepth == 0;
    if (outermost) [self setupCellAnimations];

    _batchDepth++;
    if (updates) updates();
    _batchDepth--;

    if (completion) {
        if (!_updateCompletionHandlers) _updateCompletionHandlers = [NSMutableArray array];
        [_updateCompletionHandlers addObject:[completion copy]];
    }
    if (outermost) [self endItemAnimations];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Properties

- (void)setBackgroundView:(UIView *)backgroundView {
    if (backgroundView != _backgroundView) {
        [_backgroundView removeFromSuperview];
        _backgroundView = backgroundView;
        backgroundView.frame = (CGRect){.origin=self.contentOffset, .size=self.bounds.size};
        backgroundView.autoresizingMask = UIViewAutoresizingFlexibleHeight|UIViewAutoresizingFlexibleWidth;
        [self addSubview:backgroundView];
        [self sendSubviewToBack:backgroundView];
    }
}

- (void)setCollectionViewLayout:(PSTCollectionViewLayout *)layout {
    [self setCollectionViewLayout:layout animated:NO completion:nil];
}

- (void)setCollectionViewLayout:(PSTCollectionViewLayout *)layout animated:(BOOL)animated {
    [self setCollectionViewLayout:layout animated:animated completion:nil];
}

- (void)setCollectionViewLayout:(PSTCollectionViewLayout *)layout animated:(BOOL)animated completion:(void (^)(BOOL finished))completion {
    if (layout == _layout) {
        if (completion) completion(YES);
        return;
    }
    _pstVisibleViewsMatchAttributes = NO;

    // Nothing is on screen yet (or can be): the next layout pass starts from the new layout.
    if (CGRectIsEmpty(self.bounds) || !_collectionViewFlags.doneFirstLayout) {
        _layout.collectionView = nil;
        _layout = layout;
        layout.collectionView = self;
        _collectionViewData = [[PSTCollectionViewData alloc] initWithCollectionView:self layout:layout];
        [self setNeedsLayout];
        if (completion) completion(YES);
        return;
    }

    PSTCollectionViewLayout *oldLayout = _layout;
    PSTCollectionViewData *oldData = _collectionViewData;
    [oldLayout prepareForTransitionToLayout:layout];
    layout.collectionView = self;
    _layout = layout;
    [layout prepareForTransitionFromLayout:oldLayout];
    _collectionViewData = [[PSTCollectionViewData alloc] initWithCollectionView:self layout:layout];
    [_collectionViewData prepareToLoadData];

    // A selected item stays in front of the others while they cross.
    for (NSIndexPath *indexPath in _indexPathsForSelectedItems) {
        UIView *selectedCell = [self cellForItemAtIndexPath:indexPath];
        if (selectedCell) [self bringSubviewToFront:selectedCell];
    }

    const CGSize contentSize = [_collectionViewData collectionViewContentRect].size;
    const CGPoint targetOffset = [self targetContentOffsetForLayout:layout contentSize:contentSize];
    const CGRect targetBounds = {targetOffset, self.bounds.size};
    NSMutableDictionary *newAttributesByKey = [NSMutableDictionary dictionary]; // for every view involved
    NSMutableSet *remainingKeys = [NSMutableSet set];

    // Views that come on screen start where the old layout had them.
    for (PSTCollectionViewLayoutAttributes *attributes in [_collectionViewData layoutAttributesForElementsInRect:targetBounds]) {
        if (attributes.isHidden) continue;
        PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:attributes];
        [remainingKeys addObject:key];
        [newAttributesByKey setObject:attributes forKey:key];
        PSTCollectionViewStatsCountersStorage[PSTStatItemDerivationsCached]++;
        if ([_allVisibleViewsDict objectForKey:key]) continue;

        PSTCollectionViewLayoutAttributes *start = nil;
        if (animated) {
            start = [self layoutAttributesForKey:key inLayout:oldLayout data:oldData];
            if (!start) start = PSTFadedLayoutAttributes(attributes);
        } else start = attributes;
        PSTCollectionReusableView *view = nil;
        if (key.type == PSTCollectionViewItemTypeCell) {
            view = [self createPreparedCellForItemAtIndexPath:key.indexPath withLayoutAttributes:start];
        } else if (key.type == PSTCollectionViewItemTypeSupplementaryView) {
            view = [self createPreparedSupplementaryViewForElementOfKind:key.identifier atIndexPath:key.indexPath withLayoutAttributes:start];
        } else {
            view = [self dequeueReusableOrCreateDecorationViewOfKind:key.identifier forIndexPath:key.indexPath];
        }
        if (!view) continue;
        [_allVisibleViewsDict setObject:view forKey:key];
        [self addControlledSubview:view];
        [self pstNotifyWillDisplayView:view forKey:key];
    }
    // Views that leave go where the new layout puts them, or fade out when it has no place for them.
    for (PSTCollectionViewItemKey *key in [_allVisibleViewsDict keyEnumerator]) {
        PSTCollectionViewStatsCountersStorage[PSTStatLayoutAttributeDiffs]++;
        if ([newAttributesByKey objectForKey:key]) continue;
        PSTCollectionReusableView *view = [_allVisibleViewsDict objectForKey:key];
        PSTCollectionViewLayoutAttributes *attributes = [self layoutAttributesForKey:key inLayout:layout data:_collectionViewData];
        if (!attributes && view.layoutAttributes) attributes = PSTFadedLayoutAttributes(view.layoutAttributes);
        if (attributes) [newAttributesByKey setObject:attributes forKey:key];
    }
    oldLayout.collectionView = nil;

    void (^applyNewLayout)(void) = ^{
        _collectionViewFlags.updatingLayout = YES;
        self.contentOffset = targetOffset;
        self.contentSize = contentSize;
        for (PSTCollectionViewItemKey *key in [newAttributesByKey keyEnumerator]) {
            PSTCollectionReusableView *view = [_allVisibleViewsDict objectForKey:key];
            [view willTransitionFromLayout:oldLayout toLayout:layout];
            [view pstSetLayoutAttributes:[newAttributesByKey objectForKey:key]];
            [view didTransitionFromLayout:oldLayout toLayout:layout];
        }
        [oldLayout finalizeLayoutTransition];
        [layout finalizeLayoutTransition];
    };
    void (^finish)(BOOL) = ^(BOOL finished) {
        if (_layout != layout) { // replaced while this animation ran: the later change owns the views now
            if (completion) completion(finished);
            return;
        }
        for (PSTCollectionViewItemKey *key in [[newAttributesByKey allKeys] sortedArrayUsingComparator:PSTCompareItemKeys]) {
            PSTCollectionReusableView *view = [_allVisibleViewsDict objectForKey:key];
            if (!view || [remainingKeys containsObject:key]) continue;
            [_allVisibleViewsDict removeObjectForKey:key];
            [self pstRetireView:view forKey:key];
        }
        _pstHasFloatingViews = [self pstVisibleViewsHaveFloatingViews];
        _pstVisibleViewsMatchAttributes = NO;
        _collectionViewFlags.updatingLayout = NO;
        [self setNeedsLayout];
        if (completion) completion(finished);
    };

    if (animated) {
        [UIView animateWithDuration:.3 animations:applyNewLayout completion:finish];
    } else {
        applyNewLayout();
        finish(YES);
    }
}

/// Attributes for a view another layout displays, or nil when `layout` (whose items are `data`) has no such element.
- (PSTCollectionViewLayoutAttributes *)layoutAttributesForKey:(PSTCollectionViewItemKey *)key inLayout:(PSTCollectionViewLayout *)layout data:(PSTCollectionViewData *)data {
    NSIndexPath *indexPath = key.indexPath;
    switch (key.type) {
        case PSTCollectionViewItemTypeCell:
            // Layouts may assume the item exists.
            if (indexPath.section >= [data numberOfSections] || indexPath.row >= [data numberOfItemsInSection:indexPath.section]) return nil;
            return [layout layoutAttributesForItemAtIndexPath:indexPath];
        case PSTCollectionViewItemTypeSupplementaryView: return [layout layoutAttributesForSupplementaryViewOfKind:key.identifier atIndexPath:indexPath];
        case PSTCollectionViewItemTypeDecorationView: return [layout layoutAttributesForDecorationViewOfKind:key.identifier atIndexPath:indexPath];
    }
    return nil;
}

/// Where to scroll for a new layout: the item now at the centre of the bounds stays near it. The layout, and
/// then the delegate, may choose another offset.
- (CGPoint)targetContentOffsetForLayout:(PSTCollectionViewLayout *)layout contentSize:(CGSize)contentSize {
    const CGRect bounds = self.bounds;
    CGPoint offset = self.contentOffset;
    CGRect centerRect = CGRectMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds), 1.f, 1.f);
    PSTCollectionViewLayoutAttributes *centerAttributes = [[layout layoutAttributesForElementsInRect:centerRect] lastObject];
    if (!centerAttributes) {
        NSArray *visibleItems = [self indexPathsForVisibleItems];
        if (visibleItems.count > 0) {
            PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey collectionItemKeyForCellWithIndexPath:[visibleItems objectAtIndex:visibleItems.count / 2]];
            centerAttributes = [self layoutAttributesForKey:key inLayout:layout data:_collectionViewData];
        }
    }
    if (centerAttributes) {
        CGRect target = [self makeRect:centerAttributes.frame toScrollPosition:PSTCollectionViewScrollPositionCenteredVertically | PSTCollectionViewScrollPositionCenteredHorizontally];
        const UIEdgeInsets inset = self.contentInset;
        offset.x = MAX(0, MIN(target.origin.x, contentSize.width + inset.right - bounds.size.width));
        offset.y = MAX(0, MIN(target.origin.y, contentSize.height + inset.bottom - bounds.size.height));
    }
    offset = [layout targetContentOffsetForProposedContentOffset:offset];
    id<PSTCollectionViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(collectionView:targetContentOffsetForProposedContentOffset:)])
        offset = [delegate collectionView:self targetContentOffsetForProposedContentOffset:offset];
    return offset;
}

- (id<PSTCollectionViewDelegate>)delegate {
    return self.extVars.collectionViewDelegate;
}

- (void)setDelegate:(id<PSTCollectionViewDelegate>)delegate {
    self.extVars.collectionViewDelegate = delegate;

    //  Managing the Selected Cells
    _collectionViewFlags.delegateShouldSelectItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:shouldSelectItemAtIndexPath:)];
    _collectionViewFlags.delegateDidSelectItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)];
    _collectionViewFlags.delegateShouldDeselectItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:shouldDeselectItemAtIndexPath:)];
    _collectionViewFlags.delegateDidDeselectItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:didDeselectItemAtIndexPath:)];

    //  Managing Cell Highlighting
    _collectionViewFlags.delegateShouldHighlightItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:shouldHighlightItemAtIndexPath:)];
    _collectionViewFlags.delegateDidHighlightItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:didHighlightItemAtIndexPath:)];
    _collectionViewFlags.delegateDidUnhighlightItemAtIndexPath = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:didUnhighlightItemAtIndexPath:)];

    //  Tracking the Removal of Views
    _collectionViewFlags.delegateWillDisplayCell = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:willDisplayCell:forItemAtIndexPath:)];
    _collectionViewFlags.delegateWillDisplaySupplementaryView = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:willDisplaySupplementaryView:forElementKind:atIndexPath:)];
    _collectionViewFlags.delegateDidEndDisplayingCell = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:didEndDisplayingCell:forItemAtIndexPath:)];
    _collectionViewFlags.delegateDidEndDisplayingSupplementaryView = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:didEndDisplayingSupplementaryView:forElementOfKind:atIndexPath:)];

    //  Managing Actions for Cells
    _collectionViewFlags.delegateSupportsMenus = (unsigned int)[self.delegate respondsToSelector:@selector(collectionView:shouldShowMenuForItemAtIndexPath:)];

    if (_collectionViewFlags.delegateSupportsMenus && !self.extVars.menuRecognizer) {
        self.extVars.menuRecognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pstHandleMenuGesture:)];
        self.extVars.menuRecognizer.delegate = self.extVars;
        self.extVars.menuRecognizer.cancelsTouchesInView = NO; // -pstHandleMenuGesture: ends the highlight itself
        [self addGestureRecognizer:self.extVars.menuRecognizer];
    }
    self.extVars.menuRecognizer.enabled = _collectionViewFlags.delegateSupportsMenus;
}

// Might be overkill since two are required and two are handled by PSTCollectionViewData leaving only one flag we actually need to check for
- (void)setDataSource:(id<PSTCollectionViewDataSource>)dataSource {
    if (dataSource != _dataSource) {
        _dataSource = dataSource;
        // An update is checked against the counts before it, which have to be this data source's.
        if (!_collectionViewFlags.updating) _collectionViewData.itemCountsAreValid = NO;

        //  Getting Item and Section Metrics
        _collectionViewFlags.dataSourceNumberOfSections = (unsigned int)[_dataSource respondsToSelector:@selector(numberOfSectionsInCollectionView:)];

        //  Getting Views for Items
        _collectionViewFlags.dataSourceViewForSupplementaryElement = (unsigned int)[_dataSource respondsToSelector:@selector(collectionView:viewForSupplementaryElementOfKind:atIndexPath:)];
    }
}

- (BOOL)allowsSelection {
    return _collectionViewFlags.allowsSelection;
}

- (void)setAllowsSelection:(BOOL)allowsSelection {
    _collectionViewFlags.allowsSelection = (unsigned int)allowsSelection;
}

- (BOOL)allowsMultipleSelection {
    return _collectionViewFlags.allowsMultipleSelection;
}

- (void)setAllowsMultipleSelection:(BOOL)allowsMultipleSelection {
    _collectionViewFlags.allowsMultipleSelection = (unsigned int)allowsMultipleSelection;

    // Deselect all objects if allows multiple selection is false
    if (!allowsMultipleSelection && _indexPathsForSelectedItems.count) {

        // Note: Apple's implementation leaves a mostly random item selected. Presumably they
        //       have a good reason for this, but I guess it's just skipping the last or first index.
        for (NSIndexPath *selectedIndexPath in [_indexPathsForSelectedItems copy]) {
            if (_indexPathsForSelectedItems.count == 1) continue;
            [self deselectItemAtIndexPath:selectedIndexPath animated:YES notifyDelegate:YES];
        }
    }
}

- (CGRect)visibleBoundRects {
    // in original UICollectionView implementation they
    // check for _visibleBounds and can union self.bounds
    // with this value. Don't know the meaning of _visibleBounds however.
    return self.bounds;
}
///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Private

- (PSTCollectionViewExt *)extVars {
    return objc_getAssociatedObject(self, &kPSTColletionViewExt);
}

// Recompute whether any currently visible reusable view floats (zIndex > 0).
// Used after bulk operations that apply attributes to many views at once.
- (BOOL)pstVisibleViewsHaveFloatingViews {
    NSEnumerator *enumerator = [_allVisibleViewsDict objectEnumerator];
    PSTCollectionReusableView *view = nil;
    while ((view = [enumerator nextObject]) != nil) {
        if (view.layoutAttributes.zIndex > 0) {
            return YES;
        }
    }
    return NO;
}

- (void)invalidateLayout {
    [self.collectionViewLayout invalidateLayout];
    [self pstInvalidateData]; // invalidate layout cache
}

/// Until a batch ends, the data is its state before the update: the data source may already have changed, so the
/// counts must not be asked for again.
- (void)pstInvalidateData {
    if (_collectionViewFlags.updating) [_collectionViewData invalidateLayoutPreservingItemCounts];
    else [_collectionViewData invalidate];
}

// update currently visible cells, fetches new cells if needed
// TODO: use now parameter.
- (void)pstAddVisibleViewForAttributes:(PSTCollectionViewLayoutAttributes *)layoutAttributes key:(PSTCollectionViewItemKey *)itemKey {

        // check if cell is in visible dict; add it if not.
        PSTCollectionReusableView *view = [_allVisibleViewsDict objectForKey:itemKey];
        if (!view) {
            if (itemKey.type == PSTCollectionViewItemTypeCell) {
                view = [self createPreparedCellForItemAtIndexPath:itemKey.indexPath withLayoutAttributes:layoutAttributes];

            }else if (itemKey.type == PSTCollectionViewItemTypeSupplementaryView) {
                view = [self createPreparedSupplementaryViewForElementOfKind:layoutAttributes.representedElementKind
                        atIndexPath:layoutAttributes.indexPath
                        withLayoutAttributes:layoutAttributes];
            }else if (itemKey.type == PSTCollectionViewItemTypeDecorationView) {
                view = [self dequeueReusableOrCreateDecorationViewOfKind:layoutAttributes.representedElementKind forIndexPath:layoutAttributes.indexPath];
            }

            // Supplementary views are optional
            if (view) {
                [_allVisibleViewsDict setObject:view forKey:itemKey];
                [self addControlledSubview:view];

                // Apply the attributes unless the view already shows them (#203: a view must never keep stale
                // attributes). The data source's own changes to a fresh view, such as hiding it, are kept.
                if (!PSTLayoutAttributesAppliedIgnoringViewHidden(layoutAttributes, view, YES)) {
                    PSTCollectionViewStatsCountersStorage[PSTStatVisibleAttributeApplications]++;
                    [view pstSetLayoutAttributes:layoutAttributes];
                }
                [self pstNotifyWillDisplayView:view forKey:itemKey];
            }
        }else {
            // just update cell - unless it already shows exactly these attributes
            if (!PSTLayoutAttributesAlreadyApplied(layoutAttributes, view)) {
                PSTCollectionViewStatsCountersStorage[PSTStatVisibleAttributeApplications]++;
                [view pstSetLayoutAttributes:layoutAttributes];
            }
        }
}

- (void)updateVisibleCellsNow:(BOOL)now {
    // Announce cells only once their preferred attributes are applied: the fitting transaction runs at the end of
    // this pass, so anything created here waits in _pstPendingDisplayKeys until then.
    if ([_layout isKindOfClass:[PSTCollectionViewFlowLayout class]] &&
        [(PSTCollectionViewFlowLayout *)_layout pstUsesSelfSizing]) _pstDeferWillDisplayForFitting = YES;
    PSTCollectionViewStatsCountersStorage[PSTStatPasses]++;
    uint64_t pstPassStart = PSTCollectionViewStatsNowNanoseconds();
#define PST_STATS_END_PASS() do { \
    PSTCollectionViewStatsCountersStorage[PSTStatLayoutPassNanoseconds] += PSTCollectionViewStatsNowNanoseconds() - pstPassStart; \
} while (0)
    NSArray *layoutAttributesArray = [_collectionViewData layoutAttributesForElementsInRect:self.bounds];

    // An empty attribute set is a valid layout result, not an unavailable layout.
    // Continue through the set difference below so previously visible views end
    // displaying and enter reuse even when there are no replacement attributes.
    // In particular, invalidating a custom layout must not leave stale cells on
    // screen merely because its data-source item count and bounds stayed fixed.

    // Steady state: the data cache already produced this exact attribute set for
    // this exact bounds and the visible views are known to be in sync with it.
    // Re-building the key set and re-applying every attribute can not change a
    // single view, so skip the whole pass.
    if (_pstVisibleViewsMatchAttributes &&
        _pstLastVisibleLayoutAttributesGeneration == [_collectionViewData layoutAttributesGeneration] &&
        CGRectEqualToRect(self.bounds, _pstLastVisibleBounds)) {
        PSTCollectionViewStatsCountersStorage[PSTStatPassesSkipped]++;
        PST_STATS_END_PASS();
        return;
    }

    if (!_pstVisibleItemKeysScratch) {
        _pstVisibleItemKeysScratch = [NSMutableSet setWithCapacity:layoutAttributesArray.count];
    } else {
        [_pstVisibleItemKeysScratch removeAllObjects];
    }

    // Collect the new visible key set first: UIKit retires views leaving the
    // rect (didEndDisplaying) before it displays arriving ones.
    // Each key is built once here and reused by the add loop below.
    if (!_pstVisibleItemKeyListScratch) _pstVisibleItemKeyListScratch = [NSMutableArray arrayWithCapacity:layoutAttributesArray.count];
    else [_pstVisibleItemKeyListScratch removeAllObjects];
    NSMutableArray *pstKeys = _pstVisibleItemKeyListScratch;
    for (PSTCollectionViewLayoutAttributes *layoutAttributes in layoutAttributesArray) {
        PSTCollectionViewItemKey *pstKey = [PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:layoutAttributes];
        [pstKeys addObject:pstKey];
        // UIKit creates no view for an item whose attributes are hidden, and retires one it
        // already had; leaving the key out of the visible set does both.
        if (!layoutAttributes.isHidden) [_pstVisibleItemKeysScratch addObject:pstKey];
    }

    // Detect what items should be removed and queued back.  The previous code
    // allocated two NSSets and two NSArrays per pass just to compute this set
    // difference; the scratch array keeps the collection order and allocation
    // out of the steady-state path.
    if (!_pstVisibleItemKeysToRemoveScratch) {
        _pstVisibleItemKeysToRemoveScratch = [NSMutableArray array];
    } else {
        [_pstVisibleItemKeysToRemoveScratch removeAllObjects];
    }
    NSEnumerator *visibleKeyEnumerator = [_allVisibleViewsDict keyEnumerator];
    PSTCollectionViewItemKey *candidateKey = nil;
    while ((candidateKey = [visibleKeyEnumerator nextObject]) != nil) {
        if (![_pstVisibleItemKeysScratch containsObject:candidateKey]) {
            [_pstVisibleItemKeysToRemoveScratch addObject:candidateKey];
        }
    }

    // Retire views that left the rect before adding arrivals. UIKit's own retire
    // order is an unspecified hash order, so sort for a deterministic one.
    if (_pstVisibleItemKeysToRemoveScratch.count > 1)
        [_pstVisibleItemKeysToRemoveScratch sortUsingComparator:PSTCompareItemKeys];
    if (!_pstRetiredViewsScratch) { _pstRetiredViewsScratch = [NSMutableArray array]; _pstRetiredTypesScratch = [NSMutableArray array]; }
    else { [_pstRetiredViewsScratch removeAllObjects]; [_pstRetiredTypesScratch removeAllObjects]; }
    for (PSTCollectionViewItemKey *itemKey in _pstVisibleItemKeysToRemoveScratch) {
        PSTCollectionReusableView *reusableView = [_allVisibleViewsDict objectForKey:itemKey];
        if (reusableView) {
            // The view stays in the hierarchy and is hidden when it is queued below, after
            // this pass has created its arrivals: UIKit does not recycle a view in the
            // pass that retired it.
            [_allVisibleViewsDict removeObjectForKey:itemKey];
            [reusableView pstSetHiddenForReuse:YES]; // delegates see the retiring view already hidden, as under UIKit
            [self pstNotifyDidEndDisplayingView:reusableView forKey:itemKey];
            [_pstRetiredViewsScratch addObject:reusableView];
            [_pstRetiredTypesScratch addObject:@(itemKey.type)];
        }
    }

    // Add new views. UIKit displays arriving cells before supplementary and
    // decoration views, whatever order the layout listed them in.
    // One pass: non-cell attributes are deferred to a scratch array, allocated
    // lazily, so a cells-only pass pays nothing extra.
    NSMutableArray *pstDeferred = nil, *pstDeferredKeys = nil;
    NSUInteger pstKeyIndex = 0;
    for (PSTCollectionViewLayoutAttributes *layoutAttributes in layoutAttributesArray) {
        PSTCollectionViewItemKey *pstKey = [pstKeys objectAtIndex:pstKeyIndex++];
        if (layoutAttributes.isHidden) continue;
        if (layoutAttributes.representedElementCategory != PSTCollectionViewItemTypeCell) {
            if (!pstDeferred) { pstDeferred = [NSMutableArray array]; pstDeferredKeys = [NSMutableArray array]; }
            [pstDeferred addObject:layoutAttributes]; [pstDeferredKeys addObject:pstKey];
            continue;
        }
        [self pstAddVisibleViewForAttributes:layoutAttributes key:pstKey];
    }
    for (NSUInteger i = 0; i < pstDeferred.count; i++)
        [self pstAddVisibleViewForAttributes:[pstDeferred objectAtIndex:i] key:[pstDeferredKeys objectAtIndex:i]];
    [pstKeys removeAllObjects];

    for (NSUInteger r = 0; r < _pstRetiredViewsScratch.count; r++) {
        PSTCollectionReusableView *view = [_pstRetiredViewsScratch objectAtIndex:r];
        PSTCollectionViewItemType type = (PSTCollectionViewItemType)[[_pstRetiredTypesScratch objectAtIndex:r] unsignedIntegerValue];
        if (type == PSTCollectionViewItemTypeCell) [self reuseCell:(PSTCollectionViewCell *)view];
        else if (type == PSTCollectionViewItemTypeSupplementaryView) [self reuseSupplementaryView:view];
        else [self reuseDecorationView:view];
    }
    [_pstRetiredViewsScratch removeAllObjects]; [_pstRetiredTypesScratch removeAllObjects];

    _pstHasFloatingViews = [self pstVisibleViewsHaveFloatingViews];
    _pstLastVisibleLayoutAttributesGeneration = [_collectionViewData layoutAttributesGeneration];
    _pstLastVisibleBounds = self.bounds;
    _pstVisibleViewsMatchAttributes = YES;
    PST_STATS_END_PASS();
    if ([_layout isKindOfClass:[PSTCollectionViewFlowLayout class]] &&
        [(PSTCollectionViewFlowLayout *)_layout pstUsesSelfSizing]) {
        _pstDeferWillDisplayForFitting = YES;
        [self pstMeasureSelfSizingCells];   // fits first, then announces (see -pstNotifyWillDisplayView:)
    }
    _pstDeferWillDisplayForFitting = NO;
    if (_pstPendingDisplayKeys.count) {   // views that never needed a fit are announced as usual
        NSMutableArray *rest = [NSMutableArray array];
        for (PSTCollectionViewItemKey *k in [_allVisibleViewsDict allKeys])
            if ([_pstPendingDisplayKeys containsObject:k]) [rest addObject:k];
        [rest sortUsingComparator:^NSComparisonResult(PSTCollectionViewItemKey *a, PSTCollectionViewItemKey *b) {
            return [a.indexPath compare:b.indexPath]; }];
        // Only announce cells whose fitting has actually settled: a cell created during the relayout that the
        // transaction has not reached yet waits for the next pass. Bounded so nothing is held forever.
        PSTCollectionViewFlowLayout *pstFlow = (PSTCollectionViewFlowLayout *)_layout;
        NSMutableSet *stillPending = [NSMutableSet set];
        for (PSTCollectionViewItemKey *k in rest) {
            PSTCollectionReusableView *v = [_allVisibleViewsDict objectForKey:k];
            BOOL settled = !pstFlow || ![pstFlow pstUsesSelfSizing] || !v ||
                [pstFlow pstHasStableMeasuredSizeForItemAtIndexPath:k.indexPath proposedFrame:v.layoutAttributes.frame];
            if (!settled && _pstDisplayDeferCount < 4) { [stillPending addObject:k]; continue; }
            [self pstNotifyWillDisplayView:v forKey:k];
        }
        [_pstPendingDisplayKeys removeAllObjects];
        [_pstPendingDisplayKeys unionSet:stillPending];
        _pstDisplayDeferCount = stillPending.count ? _pstDisplayDeferCount + 1 : 0;
    }

    [self pstPrefetchAfterPass];
}
#undef PST_STATS_END_PASS

- (id<PSTCollectionViewDataSourcePrefetching>)prefetchDataSource { return _prefetchDataSource; }
- (void)setPrefetchDataSource:(id<PSTCollectionViewDataSourcePrefetching>)source { _prefetchDataSource = source; }
- (BOOL)isPrefetchingEnabled { return !_pstPrefetchDisabled; }
- (void)setPrefetchingEnabled:(BOOL)enabled {
    _pstPrefetchDisabled = !enabled;
    if (!enabled) {
        NSArray *cancelled = [[_pstPrefetchedIndexPaths allObjects] sortedArrayUsingSelector:@selector(compare:)];
        // Clear before calling app code so reentrant disable does not cancel twice.
        [_pstPrefetchedIndexPaths removeAllObjects];
        id<PSTCollectionViewDataSourcePrefetching> source = _prefetchDataSource;
        if (cancelled.count && [source respondsToSelector:@selector(collectionView:cancelPrefetchingForItemsAtIndexPaths:)])
            [source collectionView:self cancelPrefetchingForItemsAtIndexPaths:cancelled];
    }
}

/// UICollectionViewDataSourcePrefetching. While the bounds are moving, the items just beyond the visible
/// rect in the scroll direction (about three quarters of a screen, nearest first) are announced once through
/// -collectionView:prefetchItemsAtIndexPaths:. An announced item that is then left behind without ever being
/// displayed is cancelled through -collectionView:cancelPrefetchingForItemsAtIndexPaths:. Nothing fires
/// while the bounds are still, so the initial layout and reloads never prefetch (matching iOS 27).
- (void)pstPrefetchAfterPass {
    id<PSTCollectionViewDataSourcePrefetching> source = _prefetchDataSource;
    CGPoint origin = self.bounds.origin;
    CGPoint previous = _pstPrefetchLastOrigin;
    BOOL hadOrigin = _pstPrefetchHasOrigin;
    _pstPrefetchLastOrigin = origin; _pstPrefetchHasOrigin = YES;
    if (!source || _pstPrefetchDisabled || !hadOrigin) return;
    CGFloat dx = origin.x - previous.x, dy = origin.y - previous.y;
    if (dx == 0 && dy == 0) return;
    BOOL vertical = fabs(dy) >= fabs(dx);
    CGRect visible = self.bounds;
    CGRect ahead = visible;
    CGFloat reach = 0.75 * (vertical ? visible.size.height : visible.size.width);
    if (vertical) { if (dy > 0) ahead.size.height += reach; else { ahead.origin.y -= reach; ahead.size.height += reach; } }
    else          { if (dx > 0) ahead.size.width  += reach; else { ahead.origin.x -= reach; ahead.size.width  += reach; } }
    BOOL forward = vertical ? dy > 0 : dx > 0;

    NSMutableArray *candidates = [NSMutableArray array];
    NSMutableSet *inAhead = [NSMutableSet set];
    for (PSTCollectionViewLayoutAttributes *attributes in [_collectionViewData layoutAttributesForElementsInRect:ahead]) {
        if (attributes.representedElementCategory != PSTCollectionViewItemTypeCell) continue;
        [inAhead addObject:attributes.indexPath];
        PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:attributes];
        if ([_allVisibleViewsDict objectForKey:key]) continue;
        if ([_pstPrefetchedIndexPaths containsObject:attributes.indexPath]) continue;
        [candidates addObject:attributes];
    }
    // Nearest to the visible edge first, ties in reading order.
    CGFloat edge = vertical ? (forward ? CGRectGetMaxY(visible) : CGRectGetMinY(visible))
                            : (forward ? CGRectGetMaxX(visible) : CGRectGetMinX(visible));
    [candidates sortUsingComparator:^NSComparisonResult(PSTCollectionViewLayoutAttributes *a, PSTCollectionViewLayoutAttributes *b) {
        CGFloat da = fabs((vertical ? (forward ? CGRectGetMinY(a.frame) : CGRectGetMaxY(a.frame))
                                    : (forward ? CGRectGetMinX(a.frame) : CGRectGetMaxX(a.frame))) - edge);
        CGFloat db = fabs((vertical ? (forward ? CGRectGetMinY(b.frame) : CGRectGetMaxY(b.frame))
                                    : (forward ? CGRectGetMinX(b.frame) : CGRectGetMaxX(b.frame))) - edge);
        if (da != db) return da < db ? NSOrderedAscending : NSOrderedDescending;
        return [a.indexPath compare:b.indexPath];
    }];

    // Items announced earlier that are now displayed are done; ones that left the window undisplayed are cancelled.
    if (!_pstPrefetchedIndexPaths) _pstPrefetchedIndexPaths = [NSMutableSet set];
    NSMutableArray *cancelled = [NSMutableArray array];
    for (NSIndexPath *indexPath in [_pstPrefetchedIndexPaths allObjects]) {
        PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey collectionItemKeyForCellWithIndexPath:indexPath];
        if ([_allVisibleViewsDict objectForKey:key]) [_pstPrefetchedIndexPaths removeObject:indexPath];
        else if (![inAhead containsObject:indexPath]) { [cancelled addObject:indexPath]; [_pstPrefetchedIndexPaths removeObject:indexPath]; }
    }
    if ([cancelled count] && [source respondsToSelector:@selector(collectionView:cancelPrefetchingForItemsAtIndexPaths:)]) {
        [cancelled sortUsingSelector:@selector(compare:)];
        [source collectionView:self cancelPrefetchingForItemsAtIndexPaths:cancelled];
    }
    if ([candidates count]) {
        NSMutableArray *paths = [NSMutableArray arrayWithCapacity:[candidates count]];
        for (PSTCollectionViewLayoutAttributes *attributes in candidates) { [paths addObject:attributes.indexPath]; [_pstPrefetchedIndexPaths addObject:attributes.indexPath]; }
        [source collectionView:self prefetchItemsAtIndexPaths:paths];
    }
}

/// Self-sizing cells (flow layout estimatedItemSize). Visible cells whose size is not yet confirmed for their
/// proposal are asked for their preferred attributes, and the layout is rebuilt with the answers.
///
/// UIKit does this in several small steps rather than one: it fits the cells nearest the visible origin first,
/// and about half of the cells it has not fitted yet per step, then relays out so the next step's proposals
/// already reflect the sizes just learned. The order and step size decide which proposals each cell sees and
/// so the final geometry; matching them reproduces UIKit's frames. Confirmations (a cell whose answer equals
/// its proposal) are cheap and are checked last, in index order.
///
/// Bounded: a cell is fitted at most PSTSelfSizingAttemptsPerCell times and a transaction runs at most
/// PSTSelfSizingMaxPasses passes, so a cell whose size depends on its own frame cannot loop forever.
enum { PSTSelfSizingAttemptsPerCell = 6, PSTSelfSizingMaxPasses = 256 };

- (void)pstMeasureSelfSizingCells {
    if (_pstMeasuringSelfSizing || ![_layout isKindOfClass:[PSTCollectionViewFlowLayout class]]) return;
    PSTCollectionViewFlowLayout *flow = (PSTCollectionViewFlowLayout *)_layout;
    if (![flow pstUsesSelfSizing]) return;
    _pstMeasuringSelfSizing = YES;   // a relayout inside this transaction must not start another
    NSMutableDictionary *attempts = [NSMutableDictionary dictionary];
    @try {
        for (NSUInteger pass = 0; pass < PSTSelfSizingMaxPasses; pass++) {
            NSMutableArray *fresh = [NSMutableArray array], *confirm = [NSMutableArray array];
            for (PSTCollectionViewItemKey *key in [_allVisibleViewsDict allKeys]) {
                if (key.type != PSTCollectionViewItemTypeCell) continue;
                PSTCollectionReusableView *cell = [_allVisibleViewsDict objectForKey:key];
                PSTCollectionViewLayoutAttributes *proposed = cell.layoutAttributes;
                if (!cell || !proposed) continue;
                if ([flow pstHasStableMeasuredSizeForItemAtIndexPath:key.indexPath proposedFrame:proposed.frame]) continue;
                NSUInteger tries = [[attempts objectForKey:key.indexPath] unsignedIntegerValue];
                if (tries >= PSTSelfSizingAttemptsPerCell) continue;
                [(tries ? confirm : fresh) addObject:key];
            }
            if (!fresh.count && !confirm.count) break;

            NSArray *chosen;
            if (fresh.count) {
                const CGPoint origin = self.bounds.origin;
                const BOOL horizontal = ((PSTCollectionViewFlowLayout *)_layout).scrollDirection == PSTCollectionViewScrollDirectionHorizontal;
                // One cell per row (or column): UIKit fits the cell that spans the visible origin first, then the
                // cells after it, then those before it nearest-first. With several cells per row it fits the cells
                // nearest the origin instead. Which applies is read from the frames, not from the layout.
                BOOL singleLine = YES; { CGFloat firstCross = NAN;
                    for (PSTCollectionViewItemKey *k in fresh) {
                        CGRect f = ((PSTCollectionReusableView *)[_allVisibleViewsDict objectForKey:k]).layoutAttributes.frame;
                        CGFloat cross = horizontal ? CGRectGetMinY(f) : CGRectGetMinX(f);
                        if (isnan(firstCross)) firstCross = cross; else if (cross != firstCross) { singleLine = NO; break; }
                    } }
                [fresh sortUsingComparator:^NSComparisonResult(PSTCollectionViewItemKey *a, PSTCollectionViewItemKey *b) {
                    CGRect x = ((PSTCollectionReusableView *)[_allVisibleViewsDict objectForKey:a]).layoutAttributes.frame;
                    CGRect y = ((PSTCollectionReusableView *)[_allVisibleViewsDict objectForKey:b]).layoutAttributes.frame;
                    if (singleLine) {
                        const CGFloat o = horizontal ? origin.x : origin.y;
                        CGFloat lo[2] = { horizontal ? CGRectGetMinX(x) : CGRectGetMinY(x), horizontal ? CGRectGetMinX(y) : CGRectGetMinY(y) };
                        CGFloat hi[2] = { horizontal ? CGRectGetMaxX(x) : CGRectGetMaxY(x), horizontal ? CGRectGetMaxX(y) : CGRectGetMaxY(y) };
                        int rank[2];
                        for (int k = 0; k < 2; k++) rank[k] = (lo[k] <= o && o < hi[k]) ? 0 : (lo[k] >= o ? 1 : 2);
                        if (rank[0] != rank[1]) return rank[0] < rank[1] ? NSOrderedAscending : NSOrderedDescending;
                        if (lo[0] != lo[1]) return (rank[0] == 2) == (lo[0] > lo[1]) ? NSOrderedAscending : NSOrderedDescending;
                        return [a.indexPath compare:b.indexPath];
                    }
                    CGFloat da = (x.origin.x - origin.x) * (x.origin.x - origin.x) + (x.origin.y - origin.y) * (x.origin.y - origin.y);
                    CGFloat db = (y.origin.x - origin.x) * (y.origin.x - origin.x) + (y.origin.y - origin.y) * (y.origin.y - origin.y);
                    if (da != db) return da < db ? NSOrderedAscending : NSOrderedDescending;
                    return [a.indexPath compare:b.indexPath];
                }];
                chosen = [fresh subarrayWithRange:NSMakeRange(0, MAX((NSUInteger)1, fresh.count / 2))];
            } else {
                [confirm sortUsingComparator:^NSComparisonResult(PSTCollectionViewItemKey *a, PSTCollectionViewItemKey *b) { return [a.indexPath compare:b.indexPath]; }];
                chosen = confirm;
            }

            BOOL changed = NO;
            for (PSTCollectionViewItemKey *key in chosen) {
                PSTCollectionReusableView *cell = [_allVisibleViewsDict objectForKey:key];
                PSTCollectionViewLayoutAttributes *proposed = cell.layoutAttributes;
                if (!cell || !proposed) continue;
                NSUInteger tries = [[attempts objectForKey:key.indexPath] unsignedIntegerValue];
                [attempts setObject:@(tries + 1) forKey:key.indexPath];
                PSTCollectionViewLayoutAttributes *preferred = [cell preferredLayoutAttributesFittingAttributes:proposed];
                CGSize size = preferred ? preferred.size : proposed.size;
                if ([flow pstRecordPreferredSize:size forItemAtIndexPath:key.indexPath proposedFrame:proposed.frame]) changed = YES;
                // Announced only now: the preferred attributes for this cell have just been applied.
                if (_pstPendingDisplayKeys.count && [_pstPendingDisplayKeys containsObject:key]) {
                    [_pstPendingDisplayKeys removeObject:key];
                    [self pstNotifyWillDisplayView:[_allVisibleViewsDict objectForKey:key] forKey:key];
                }
            }
            if (changed) {
                [flow pstInvalidateForPreferredSizeChanges];
                [_collectionViewData validateLayoutInRect:self.bounds];
                [self updateVisibleCellsNow:YES];
                CGSize contentSize = [_collectionViewData collectionViewContentRect].size;
                if (!CGSizeEqualToSize(self.contentSize, contentSize)) self.contentSize = contentSize;
            }
        }
    } @finally {
        _pstMeasuringSelfSizing = NO;
    }
}

// fetches a cell from the dataSource and sets the layoutAttributes
- (PSTCollectionViewCell *)createPreparedCellForItemAtIndexPath:(NSIndexPath *)indexPath withLayoutAttributes:(PSTCollectionViewLayoutAttributes *)layoutAttributes {
    PSTCollectionViewStatsCountersStorage[PSTStatVisibleCellsCreated]++;
    // The data source will very likely dequeue a cell for exactly this index
    // path; hand it the attributes already computed for this pass instead of
    // letting it ask the layout for a second, identical attributes object.
    PSTCollectionViewLayoutAttributes *previousAttributes = _pstLayoutAttributesBeingApplied;
    _pstLayoutAttributesBeingApplied = layoutAttributes;
    PSTCollectionViewCell *cell = [self.dataSource collectionView:self cellForItemAtIndexPath:indexPath];
    _pstLayoutAttributesBeingApplied = previousAttributes;
    if ([_layout isKindOfClass:[PSTCollectionViewFlowLayout class]] && [(PSTCollectionViewFlowLayout *)_layout pstUsesSelfSizing]) {
        [(PSTCollectionViewFlowLayout *)_layout pstForgetStableMeasurementForItemAtIndexPath:indexPath];
    }

    // Apply attributes (dequeue normally already did, with these very values; the data source's own changes stay).
    if (!PSTLayoutAttributesAppliedIgnoringViewHidden(layoutAttributes, cell, YES)) [cell pstSetLayoutAttributes:layoutAttributes];

    // reset selected/highlight state
    // UIKit does not call the setters when nothing changes; a fresh or reused
    // cell is normally unselected and unhighlighted already.
    BOOL wantHighlighted = _indexPathsForHighlightedItems.count && [_indexPathsForHighlightedItems containsObject:indexPath];
    BOOL wantSelected = _indexPathsForSelectedItems.count && [_indexPathsForSelectedItems containsObject:indexPath];
    if (cell.isHighlighted != wantHighlighted) [cell setHighlighted:wantHighlighted];
    if (cell.isSelected != wantSelected) [cell setSelected:wantSelected];

    // voiceover support
    cell.isAccessibilityElement = YES;

    return cell;
}

- (PSTCollectionReusableView *)createPreparedSupplementaryViewForElementOfKind:(NSString *)kind
        atIndexPath:(NSIndexPath *)indexPath
        withLayoutAttributes:(PSTCollectionViewLayoutAttributes *)layoutAttributes {
    if (_collectionViewFlags.dataSourceViewForSupplementaryElement) {
        PSTCollectionViewLayoutAttributes *previousAttributes = _pstLayoutAttributesBeingApplied;
        _pstLayoutAttributesBeingApplied = layoutAttributes;
        PSTCollectionReusableView *view = [self.dataSource collectionView:self
                viewForSupplementaryElementOfKind:kind
                atIndexPath:indexPath];
        _pstLayoutAttributesBeingApplied = previousAttributes;
        [view pstSetLayoutAttributes:layoutAttributes];
        return view;
    }
    return nil;
}

// @steipete optimization
- (void)queueReusableView:(PSTCollectionReusableView *)reusableView inQueue:(NSMutableDictionary *)queue withIdentifier:(NSString *)identifier {
    NSParameterAssert(identifier.length > 0);

    // Dequeue owns prepareForReuse; a view may remain queued indefinitely.
    NSMutableArray *reuseableViews = [queue objectForKey:identifier];
    if (!reuseableViews) {
        reuseableViews = [NSMutableArray array];
        [queue setObject:reuseableViews forKey:identifier];
    }
    // UIKit keeps a retired view in the hierarchy, hidden, until it is reused: that
    // spares a remove and a re-insert on every scroll step. The queue is capped at about
    // half a screen's worth of such views; beyond that, or for a duplicate, detach it.
    if (reuseableViews.count < [self pstReuseQueueCapacityForView:reusableView] && ![reuseableViews containsObject:reusableView]) {
        [reuseableViews addObject:reusableView];
        [reusableView pstSetHiddenForReuse:YES];
    } else if (reusableView.superview) {
        [reusableView removeFromSuperview];
    }
}

- (NSUInteger)pstReuseQueueCapacityForView:(UIView *)view {
    CGSize screen = [UIScreen mainScreen].bounds.size;
    CGSize size = view.frame.size;
    CGFloat area = size.width * size.height;
    if (area < 1.0) area = 1.0;
    return (NSUInteger)ceil((screen.width * screen.height * 0.5) / area) + 1;
}

/// Hides a view that stopped being displayed, tells the delegate, and queues it for reuse.
- (void)pstRetireView:(PSTCollectionReusableView *)view forKey:(PSTCollectionViewItemKey *)key {
    [view pstSetHiddenForReuse:YES]; // stays attached until reused, as under UIKit
    [self pstNotifyDidEndDisplayingView:view forKey:key];
    if (key.type == PSTCollectionViewItemTypeCell) [self reuseCell:(PSTCollectionViewCell *)view];
    else if (key.type == PSTCollectionViewItemTypeSupplementaryView) [self reuseSupplementaryView:view];
    else [self reuseDecorationView:view];
}

/// UIKit routes retiring decorations through the reusable-view callback too; the kind identifies the decoration.
- (void)pstNotifyDidEndDisplayingView:(PSTCollectionReusableView *)view forKey:(PSTCollectionViewItemKey *)key {
    if (key.type == PSTCollectionViewItemTypeCell) {
        if (_collectionViewFlags.delegateDidEndDisplayingCell)
            [self.delegate collectionView:self didEndDisplayingCell:(PSTCollectionViewCell *)view forItemAtIndexPath:key.indexPath];
    } else if (_collectionViewFlags.delegateDidEndDisplayingSupplementaryView) {
        [self.delegate collectionView:self didEndDisplayingSupplementaryView:view forElementOfKind:key.identifier atIndexPath:key.indexPath];
    }
}

// enqueue cell for reuse
- (void)reuseCell:(PSTCollectionViewCell *)cell {
    [self queueReusableView:cell inQueue:_cellReuseQueues withIdentifier:cell.reuseIdentifier];
}

// enqueue supplementary view for reuse
- (void)reuseSupplementaryView:(PSTCollectionReusableView *)supplementaryView {
    NSString *kindAndIdentifier = [NSString stringWithFormat:@"%@/%@", supplementaryView.layoutAttributes.elementKind, supplementaryView.reuseIdentifier];
    [self queueReusableView:supplementaryView inQueue:_supplementaryViewReuseQueues withIdentifier:kindAndIdentifier];
}

// enqueue decoration view for reuse
- (void)reuseDecorationView:(PSTCollectionReusableView *)decorationView {
    [self queueReusableView:decorationView inQueue:_decorationViewReuseQueues withIdentifier:decorationView.reuseIdentifier];
}

/// Delivers collectionView:willDisplayCell: / willDisplaySupplementaryView: for a view that has just been
/// created, configured and added. Decoration views have no such callback in UIKit.
- (void)pstNotifyWillDisplayView:(PSTCollectionReusableView *)view forKey:(PSTCollectionViewItemKey *)key {
    if (!view || !key) return;
    if (_pstDeferWillDisplayForFitting) {
        if (!_pstPendingDisplayKeys) _pstPendingDisplayKeys = [NSMutableSet set];
        [_pstPendingDisplayKeys addObject:key];
        return;
    }
    if (key.type == PSTCollectionViewItemTypeCell) {
        if (_collectionViewFlags.delegateWillDisplayCell)
            [self.delegate collectionView:self willDisplayCell:(PSTCollectionViewCell *)view forItemAtIndexPath:key.indexPath];
    } else if (key.type == PSTCollectionViewItemTypeSupplementaryView) {
        if (_collectionViewFlags.delegateWillDisplaySupplementaryView)
            [self.delegate collectionView:self willDisplaySupplementaryView:view forElementKind:key.identifier atIndexPath:key.indexPath];
    }
}

- (void)addControlledSubview:(PSTCollectionReusableView *)subview {
    // avoids placing views above the scroll indicator
    // If the collection view is not displaying scrollIndicators then self.subviews.count can be 0.
    // We take the max to ensure we insert at a non negative index because a negative index will silently fail to insert the view
    // A recycled view is still attached, hidden for reuse; UIKit shows it here, once it is configured and joins
    // the visible set (-[UICollectionView _addControlledSubview:atZIndex:] -> _setHiddenForReuse:NO).
    [subview pstSetHiddenForReuse:NO];
    if (subview.superview != self) {
        NSInteger insertionIndex = MAX((NSInteger)(self.subviews.count - (self.dragging ? 1 : 0)), 0);
        [self insertSubview:subview atIndex:insertionIndex];
    }

    // z-index ordering only matters when a visible view floats above the normal
    // cell layer.  Keep that fact instead of copying and scanning the whole
    // subview array for every newly visible cell.
    if (subview.layoutAttributes.zIndex > 0) {
        _pstHasFloatingViews = YES;
    }
    if (!_pstHasFloatingViews) {
        return;
    }

    // One subviews snapshot for both the scroll-indicator and the z-index scan.
    NSArray *subviews = self.subviews;
    UIView *scrollIndicatorView = nil;
    if (self.dragging) {
        scrollIndicatorView = [subviews lastObject];
    }

    // This runs for every newly visible cell.  Layouts without floating
    // supplementary views (the common case) must not allocate and sort.
    if (!_pstFloatingViewsScratch) {
        _pstFloatingViewsScratch = [NSMutableArray array];
    } else {
        [_pstFloatingViewsScratch removeAllObjects];
    }
    NSMutableArray *floatingViews = _pstFloatingViewsScratch;
    for (UIView *uiView in subviews) {
        if ([uiView isKindOfClass:PSTCollectionReusableView.class] && [[(PSTCollectionReusableView *)uiView layoutAttributes] zIndex] > 0) {
            [floatingViews addObject:uiView];
        }
    }

    if (floatingViews.count > 1) {
        [floatingViews sortUsingComparator:^NSComparisonResult(PSTCollectionReusableView *obj1, PSTCollectionReusableView *obj2) {
            CGFloat z1 = [[obj1 layoutAttributes] zIndex];
            CGFloat z2 = [[obj2 layoutAttributes] zIndex];
            if (z1 > z2) {
                return (NSComparisonResult)NSOrderedDescending;
            }else if (z1 < z2) {
                return (NSComparisonResult)NSOrderedAscending;
            }else {
                return (NSComparisonResult)NSOrderedSame;
            }
        }];
    }

    for (PSTCollectionReusableView *uiView in floatingViews) {
        [self bringSubviewToFront:uiView];
    }

    if (floatingViews.count && scrollIndicatorView) {
        [self bringSubviewToFront:scrollIndicatorView];
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Updating grid internal functionality

- (void)suspendReloads {
    _reloadingSuspendedCount++;
}

- (void)resumeReloads {
    if (0 < _reloadingSuspendedCount) _reloadingSuspendedCount--;
    if (_reloadingSuspendedCount == 0 && _collectionViewFlags.reloadSkippedDuringSuspension) {
        _collectionViewFlags.reloadSkippedDuringSuspension = NO;
        [self reloadData];
    }
}

- (NSMutableArray *)arrayForUpdateAction:(PSTCollectionUpdateAction)updateAction {
    NSMutableArray *updateActions = nil;

    switch (updateAction) {
        case PSTCollectionUpdateActionInsert:
            if (!_insertItems) _insertItems = [NSMutableArray new];
            updateActions = _insertItems;
            break;
        case PSTCollectionUpdateActionDelete:
            if (!_deleteItems) _deleteItems = [NSMutableArray new];
            updateActions = _deleteItems;
            break;
        case PSTCollectionUpdateActionMove:
            if (!_moveItems) _moveItems = [NSMutableArray new];
            updateActions = _moveItems;
            break;
        case PSTCollectionUpdateActionReload:
            if (!_reloadItems) _reloadItems = [NSMutableArray new];
            updateActions = _reloadItems;
            break;
        default: break;
    }
    return updateActions;
}

- (NSMutableSet *)indexPathsAfterUpdate:(NSSet *)indexPaths {
    NSMutableSet *result = [NSMutableSet setWithCapacity:indexPaths.count];
    for (NSIndexPath *indexPath in indexPaths) {
        NSIndexPath *moved = [_update indexPathAfterUpdateForItemAtIndexPath:indexPath];
        if (moved) [result addObject:moved];
    }
    return result;
}

/// The key under which a visible view continues to be displayed after the current update, or nil when it goes away.
- (PSTCollectionViewItemKey *)keyAfterUpdate:(PSTCollectionViewItemKey *)key {
    NSIndexPath *indexPath = key.indexPath;
    if (key.type == PSTCollectionViewItemTypeCell) {
        indexPath = [_update indexPathAfterUpdateForItemAtIndexPath:indexPath];
    } else if (key.type == PSTCollectionViewItemTypeSupplementaryView && indexPath.section < _update.modelBefore.numberOfSections) {
        // A supplementary view goes with its section. Layouts may use other index paths too: those stay as they are.
        NSInteger section = [_update sectionAfterUpdateForSection:indexPath.section];
        if (section == NSNotFound) indexPath = nil;
        else if (section != indexPath.section) indexPath = [NSIndexPath indexPathForRow:indexPath.row inSection:section];
    }
    if (!indexPath || indexPath == key.indexPath) return indexPath ? key : nil;
    PSTCollectionViewItemKey *newKey = [key copy];
    newKey.indexPath = indexPath;
    return newKey;
}

- (PSTCollectionViewLayoutAttributes *)initialLayoutAttributesForAppearingKey:(PSTCollectionViewItemKey *)key {
    switch (key.type) {
        case PSTCollectionViewItemTypeCell: return [_layout initialLayoutAttributesForAppearingItemAtIndexPath:key.indexPath];
        case PSTCollectionViewItemTypeSupplementaryView: return [_layout initialLayoutAttributesForAppearingSupplementaryElementOfKind:key.identifier atIndexPath:key.indexPath];
        case PSTCollectionViewItemTypeDecorationView: return [_layout initialLayoutAttributesForAppearingDecorationElementOfKind:key.identifier atIndexPath:key.indexPath];
    }
    return nil;
}

- (PSTCollectionViewLayoutAttributes *)finalLayoutAttributesForDisappearingKey:(PSTCollectionViewItemKey *)key {
    switch (key.type) {
        case PSTCollectionViewItemTypeCell: return [_layout finalLayoutAttributesForDisappearingItemAtIndexPath:key.indexPath];
        case PSTCollectionViewItemTypeSupplementaryView: return [_layout finalLayoutAttributesForDisappearingSupplementaryElementOfKind:key.identifier atIndexPath:key.indexPath];
        case PSTCollectionViewItemTypeDecorationView: return [_layout finalLayoutAttributesForDisappearingDecorationElementOfKind:key.identifier atIndexPath:key.indexPath];
    }
    return nil;
}

/// Takes the visible views from the old model to the new one, for the operations in `updateItems`. Returns YES when
/// that finished without an animation to wait for: the caller then owes the completions, once the update is over.
- (BOOL)applyCurrentUpdateWithItems:(NSArray *)updateItems completions:(NSArray *)completions {
    [_layout prepareForCollectionViewUpdates:updateItems];

    // The selection belongs to the items, not to their index paths; deleted and reloaded items lose it.
    _indexPathsForSelectedItems = [self indexPathsAfterUpdate:_indexPathsForSelectedItems];
    _indexPathsForHighlightedItems = [self indexPathsAfterUpdate:_indexPathsForHighlightedItems];
    // So does a touch in progress, or its end would leave the item highlighted.
    NSIndexPath *touched = self.extVars.touchingIndexPath;
    if (touched) {
        const BOOL inside = [self.extVars.currentIndexPath isEqual:touched];
        touched = [_update indexPathAfterUpdateForItemAtIndexPath:touched];
        self.extVars.touchingIndexPath = touched;
        self.extVars.currentIndexPath = inside ? touched : nil;
        if (!touched) [self cellTouchCancelled];
    }

    // The update asks for the same attributes repeatedly; fetch everything visible once and reuse it.
    NSArray *visibleAttributes = [_layout layoutAttributesForElementsInRect:self.visibleBoundRects];
    NSMutableDictionary *visibleAttributesByKey = [NSMutableDictionary dictionaryWithCapacity:visibleAttributes.count];
    for (PSTCollectionViewLayoutAttributes *attributes in visibleAttributes)
        [visibleAttributesByKey setObject:attributes forKey:[PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:attributes]];

    NSMutableArray *animations = [NSMutableArray array];
    NSMutableDictionary *newVisibleViews = [NSMutableDictionary dictionary];
    NSMutableDictionary *disappearingViews = [NSMutableDictionary dictionary]; // old key -> view

    // Views that are on screen now: they move to their new place, or go away.
    for (PSTCollectionViewItemKey *key in [_allVisibleViewsDict keyEnumerator]) {
        PSTCollectionReusableView *view = [_allVisibleViewsDict objectForKey:key];
        PSTCollectionViewLayoutAttributes *start = view.layoutAttributes, *final = nil;
        PSTCollectionViewItemKey *newKey = [self keyAfterUpdate:key];
        if (newKey) {
            final = [visibleAttributesByKey objectForKey:newKey];
            if (final) PSTCollectionViewStatsCountersStorage[PSTStatItemDerivationsCached]++;
            else final = [self layoutAttributesForKey:newKey inLayout:_layout data:_collectionViewData];
        }
        if (final) {
            PSTCollectionViewLayoutAttributes *initial = [self initialLayoutAttributesForAppearingKey:newKey];
            if (initial) start = initial;
            [newVisibleViews setObject:view forKey:newKey];
        } else {
            final = [self finalLayoutAttributesForDisappearingKey:key];
            if (!final) final = PSTFadedLayoutAttributes(start);
            [disappearingViews setObject:view forKey:key];
        }
        if (start && final) [animations addObject:@{@"view" : view, @"previousLayoutInfos" : start, @"newLayoutInfos" : final}];
    }

    // Items that come on screen: cells first, then the other kinds, as in -updateVisibleCellsNow:.
    NSMutableSet *movedPaths = [NSMutableSet set];
    for (PSTCollectionViewUpdateItem *item in updateItems)
        if (item.updateAction == PSTCollectionUpdateActionMove) [movedPaths addObject:item.indexPathAfterUpdate];
    for (int cells = 1; cells >= 0; cells--) {
        for (PSTCollectionViewLayoutAttributes *final in visibleAttributes) {
            if (final.isCell != (BOOL)cells || final.isHidden) continue;
            PSTCollectionViewItemKey *key = [PSTCollectionViewItemKey collectionItemKeyForLayoutAttributes:final];
            if ([newVisibleViews objectForKey:key]) continue;

            PSTCollectionViewLayoutAttributes *start = [self initialLayoutAttributesForAppearingKey:key];
            if (!start) {
                // An item the update merely shifted into view is already in place; anything else fades in.
                BOOL shifted = cells && ![movedPaths containsObject:key.indexPath] && [_update indexPathBeforeUpdateForItemAtIndexPath:key.indexPath];
                start = shifted ? final : PSTFadedLayoutAttributes(final);
            }
            PSTCollectionReusableView *view = nil;
            if (cells) view = [self createPreparedCellForItemAtIndexPath:key.indexPath withLayoutAttributes:start];
            else if (final.isSupplementaryView) view = [self createPreparedSupplementaryViewForElementOfKind:key.identifier atIndexPath:key.indexPath withLayoutAttributes:start];
            else view = [self dequeueReusableOrCreateDecorationViewOfKind:key.identifier forIndexPath:key.indexPath];
            if (!view) continue;
            [self addControlledSubview:view];
            [self pstNotifyWillDisplayView:view forKey:key];
            [newVisibleViews setObject:view forKey:key];
            [animations addObject:@{@"view" : view, @"previousLayoutInfos" : start, @"newLayoutInfos" : final}];
        }
    }

    _allVisibleViewsDict = newVisibleViews;
    _pstVisibleViewsMatchAttributes = NO;

    // Starting state: applied without animation so every view begins exactly where the previous
    // layout (or the layout's initial/final appearing attributes) says it is.
    BOOL animationsWereEnabled = [UIView areAnimationsEnabled];
    [UIView setAnimationsEnabled:NO];
    for (NSDictionary *animation in animations)
        [(PSTCollectionReusableView *)[animation objectForKey:@"view"] pstSetLayoutAttributes:[animation objectForKey:@"previousLayoutInfos"]];
    [UIView setAnimationsEnabled:animationsWereEnabled];

    _collectionViewFlags.updatingLayout = YES;

    PSTCollectionViewLayout *layout = _layout;
    void (^applyFinalLayout)(void) = ^{
        for (NSDictionary *animation in animations)
            [(PSTCollectionReusableView *)[animation objectForKey:@"view"] pstSetLayoutAttributes:[animation objectForKey:@"newLayoutInfos"]];
        [layout finalizeCollectionViewUpdates]; // inside the animation block, for layouts that move views of their own
    };
    __block BOOL applying = YES, finishedWhileApplying = NO;
    void (^finishUpdate)(BOOL) = ^(BOOL finished) {
        // UIKit reports a removed view when its animation ends, already hidden, in ascending index-path order.
        NSArray *keys = [[disappearingViews allKeys] sortedArrayUsingComparator:PSTCompareItemKeys];
        for (PSTCollectionViewItemKey *key in keys) [self pstRetireView:[disappearingViews objectForKey:key] forKey:key];

        _collectionViewFlags.updatingLayout = NO;
        [self setNeedsLayout]; // views that ended outside the bounds retire in the next pass

        if (applying) finishedWhileApplying = YES;
        else for (void (^completion)(BOOL) in completions) completion(YES);
    };

    // UIKit's own collection view animates position/bounds/alpha/transform over 0.3 s (measured on
    // iOS 6.1.3 hardware). A view's backing layer only animates inside a UIView animation block, so a
    // bare CATransaction with duration 0 (the previous code) made every update snap.
    if (animations.count && animationsWereEnabled) {
        [UIView animateWithDuration:0.3 * PSTSimulatorAnimationDragCoefficient()
                              delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:applyFinalLayout
                         completion:finishUpdate];
    } else {
        applyFinalLayout();
        finishUpdate(YES);
    }
    _pstHasFloatingViews = [self pstVisibleViewsHaveFloatingViews];
    applying = NO;
    return finishedWhileApplying;
}

- (void)setupCellAnimations {
    [self updateVisibleCellsNow:YES];
    [self suspendReloads];
    _collectionViewFlags.updating = YES;
}

- (void)endItemAnimations {
    if (_collectionViewFlags.reloadSkippedDuringSuspension) {
        // The batch asked for a reload, which replaces everything its other operations describe.
        NSArray *completions = _updateCompletionHandlers;
        _deleteItems = _insertItems = _moveItems = _reloadItems = _updateCompletionHandlers = nil;
        _collectionViewFlags.updating = NO;
        [self resumeReloads];
        [self layoutIfNeeded];
        for (void (^completion)(BOOL) in completions) completion(YES);
        return;
    }

    PSTCollectionViewData *oldCollectionViewData = _collectionViewData;
    _collectionViewData = [[PSTCollectionViewData alloc] initWithCollectionView:self layout:_layout];

    [_layout invalidateLayout];
    [_collectionViewData prepareToLoadData];

    NSArray *deletes = [_deleteItems sortedArrayUsingSelector:@selector(inverseCompareIndexPaths:)];
    NSArray *inserts = [_insertItems sortedArrayUsingSelector:@selector(compareIndexPaths:)];
    NSArray *moves = _moveItems, *reloads = _reloadItems, *completions = _updateCompletionHandlers;
    _deleteItems = _insertItems = _moveItems = _reloadItems = _updateCompletionHandlers = nil;

    _update = [[PSTCollectionViewUpdate alloc] initWithModelBefore:oldCollectionViewData modelAfter:_collectionViewData
            deletes:deletes inserts:inserts moves:moves reloads:reloads];

    NSMutableArray *updateItems = [NSMutableArray array];
    if (deletes) [updateItems addObjectsFromArray:deletes];
    if (inserts) [updateItems addObjectsFromArray:inserts];
    if (reloads) [updateItems addObjectsFromArray:reloads];
    if (moves) [updateItems addObjectsFromArray:moves];
    const BOOL finished = [self applyCurrentUpdateWithItems:updateItems completions:completions];

    _update = nil;
    _collectionViewFlags.updating = NO;
    [self resumeReloads];
    // Only now, because a completion may start another update or reload.
    if (finished) for (void (^completion)(BOOL) in completions) completion(YES);
}

/// Records operations; outside a batch they are applied at once.
- (void)addUpdateItems:(NSArray *)items updateAction:(PSTCollectionUpdateAction)updateAction {
    BOOL updating = _collectionViewFlags.updating;
    if (!updating) [self setupCellAnimations];
    [[self arrayForUpdateAction:updateAction] addObjectsFromArray:items];
    if (!updating) [self endItemAnimations];
}

- (void)updateRowsAtIndexPaths:(NSArray *)indexPaths updateAction:(PSTCollectionUpdateAction)updateAction {
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:indexPaths.count];
    for (NSIndexPath *indexPath in indexPaths)
        [items addObject:[[PSTCollectionViewUpdateItem alloc] initWithAction:updateAction forIndexPath:indexPath]];
    [self addUpdateItems:items updateAction:updateAction];
}

- (void)updateSections:(NSIndexSet *)sections updateAction:(PSTCollectionUpdateAction)updateAction {
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:sections.count];
    [sections enumerateIndexesUsingBlock:^(NSUInteger section, BOOL *stop) {
        [items addObject:[[PSTCollectionViewUpdateItem alloc] initWithAction:updateAction forIndexPath:[NSIndexPath indexPathForRow:NSNotFound inSection:(NSInteger)section]]];
    }];
    [self addUpdateItems:items updateAction:updateAction];
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - PSTCollection/UICollection interoperability

#ifdef kPSUIInteroperabilityEnabled
#import <objc/message.h>
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    NSMethodSignature *sig = [super methodSignatureForSelector:selector];
    if(!sig) {
        NSString *selString = NSStringFromSelector(selector);
        if ([selString hasPrefix:@"_"]) {
            SEL cleanedSelector = NSSelectorFromString([selString substringFromIndex:1]);
            sig = [super methodSignatureForSelector:cleanedSelector];
        }
    }
    return sig;
}
- (void)forwardInvocation:(NSInvocation *)inv {
    NSString *selString = NSStringFromSelector([inv selector]);
    if ([selString hasPrefix:@"_"]) {
        SEL cleanedSelector = NSSelectorFromString([selString substringFromIndex:1]);
        if ([self respondsToSelector:cleanedSelector]) {
            // dynamically add method for faster resolving
            Method newMethod = class_getInstanceMethod(self.class, [inv selector]);
            IMP underscoreIMP = imp_implementationWithBlock(^(id _self) {
                return objc_msgSend(_self, cleanedSelector);
            });
            class_addMethod(self.class, [inv selector], underscoreIMP, method_getTypeEncoding(newMethod));
            // invoke now
            inv.selector = cleanedSelector;
            [inv invokeWithTarget:self];
        }
    }else {
        [super forwardInvocation:inv];
    }
}
#endif

@end

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Runtime Additions to create UICollectionView

@implementation PSUICollectionView_ @end
@implementation PSUICollectionViewCell_ @end
@implementation PSUICollectionReusableView_ @end
@implementation PSUICollectionViewLayout_ @end
@implementation PSUICollectionViewFlowLayout_ @end
@implementation PSUICollectionViewLayoutAttributes_ @end
@implementation PSUICollectionViewController_ @end

static void PSTRegisterClasses() {
    NSDictionary *map = @{
        @"UICollectionView": PSUICollectionView_.class,
        @"UICollectionViewCell": PSUICollectionViewCell_.class,
        @"UICollectionReusableView": PSUICollectionReusableView_.class,
        @"UICollectionViewLayout": PSUICollectionViewLayout_.class,
        @"UICollectionViewFlowLayout": PSUICollectionViewFlowLayout_.class,
        @"UICollectionViewLayoutAttributes": PSUICollectionViewLayoutAttributes_.class,
        @"UICollectionViewController": PSUICollectionViewController_.class
    };

    // Ensure that superclass replacement is all-or-nothing for the PSUI*_ types. Either use exclusively
    // UICollectionView*, or exclusively PSTCollectionView*.
    __block BOOL canOverwrite = YES;
    [map enumerateKeysAndObjectsUsingBlock:^(NSString* UIClassName, id PSTClass, BOOL *stop) {
        Class UIClass = NSClassFromString(UIClassName);
        if (UIClass) {
            // Class size need to be the same for class_setSuperclass to work.
            // If the UIKit class is smaller then our subclass, ivars won't clash, so there's no issue.
            long sizeDifference = (long)class_getInstanceSize(UIClass) - class_getInstanceSize(PSTClass);
            if (sizeDifference > 0) {
                canOverwrite = NO;
                NSLog(@"Warning! ivar size mismatch in %@ of %ld bytes - can't change the superclass.", PSTClass, sizeDifference);
            }
        } else {
            canOverwrite = NO;
            // We're most likely on iOS5, the requested UIKit class doesn't exist, so we create it dynamically.
            if ((UIClass = objc_allocateClassPair(PSTClass, UIClassName.UTF8String, 0))) {
                objc_registerClassPair(UIClass);
            }
        }
    }];

#if !defined(PST_TOOLCHAIN_RUNTIME)
    if (canOverwrite) {
        // All UICollectionView types were found and appropriately sized, so it is safe to replace the super-class.
        [map enumerateKeysAndObjectsUsingBlock:^(NSString* UIClassName, id PSTClass, BOOL *stop) {
            Class UIClass = NSClassFromString(UIClassName);
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            // class_setSuperclass is deprecated, but still exists and works on iOS6/7.
            class_setSuperclass(PSTClass, UIClass);
#pragma clang diagnostic pop
        }];
    }
#endif
}

// Create subclasses that pose as UICollectionView et al, if not available at runtime.
__attribute__((constructor)) static void PSTCreateUICollectionViewClasses(void) {
    if (objc_getClass("PSTCollectionViewDisableForwardToUICollectionViewSentinel")) return;
#if defined(PST_TOOLCHAIN_RUNTIME)
    // The importer selects PST at compile time for deployment targets below 6.
    // Never reparent compatibility classes or touch native UIKit on newer OSes.
    if (objc_getClass("UICollectionView")) return;
#endif

    @autoreleasepool {
        // Change superclass at runtime. This allows seamless switching from PST* to UI* at runtime.
        PSTRegisterClasses();

        // add PSUI classes at runtime to make Interface Builder sane
        // (IB doesn't allow adding the PSUICollectionView_ types but doesn't complain on unknown classes)
        // The class name may already be in use. This may happen if this code is running for the second time (first for an app bundle, then again for a unit test bundle).
        Class c;
        if ((c = objc_allocateClassPair(PSUICollectionView_.class, "PSUICollectionView", 0))) objc_registerClassPair(c);
        if ((c = objc_allocateClassPair(PSUICollectionViewCell_.class, "PSUICollectionViewCell", 0))) objc_registerClassPair(c);
        if ((c = objc_allocateClassPair(PSUICollectionReusableView_.class, "PSUICollectionReusableView", 0))) objc_registerClassPair(c);
        if ((c = objc_allocateClassPair(PSUICollectionViewLayout_.class, "PSUICollectionViewLayout", 0))) objc_registerClassPair(c);
        if ((c = objc_allocateClassPair(PSUICollectionViewFlowLayout_.class, "PSUICollectionViewFlowLayout", 0))) objc_registerClassPair(c);
        if ((c = objc_allocateClassPair(PSUICollectionViewLayoutAttributes_.class, "PSUICollectionViewLayoutAttributes", 0)))objc_registerClassPair(c);
        if ((c = objc_allocateClassPair(PSUICollectionViewController_.class, "PSUICollectionViewController", 0))) objc_registerClassPair(c);
    }
}

CGFloat PSTSimulatorAnimationDragCoefficient(void) {
    // UIKit's UIAnimationDragCoefficient returns a float. Declaring it as returning CGFloat
    // (a double on 64-bit) reads the wrong register on arm64 and yielded garbage.
    static float (*UIAnimationDragCoefficient)(void) = NULL;
#if TARGET_IPHONE_SIMULATOR
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIAnimationDragCoefficient = (CGFloat (*)(void))dlsym(RTLD_DEFAULT, "UIAnimationDragCoefficient");
    });
#endif
    return UIAnimationDragCoefficient ? (CGFloat)UIAnimationDragCoefficient() : 1.f;
}

// helper to check for ivar layout
#if 0
static void PSTPrintIvarsForClass(Class aClass) {
    unsigned int varCount;
    Ivar *vars = class_copyIvarList(aClass, &varCount);
    for (int i = 0; i < varCount; i++) {
        NSLog(@"%s %s", ivar_getTypeEncoding(vars[i]), ivar_getName(vars[i]));
    }
    free(vars);
}

__attribute__((constructor)) static void PSTCheckIfIVarLayoutIsEqualSize(void) {
    @autoreleasepool {
        NSLog(@"PSTCollectionView size = %zd, UICollectionView size = %zd", class_getInstanceSize(PSTCollectionView.class),class_getInstanceSize(UICollectionView.class));
        NSLog(@"PSTCollectionViewCell size = %zd, UICollectionViewCell size = %zd", class_getInstanceSize(PSTCollectionViewCell.class),class_getInstanceSize(UICollectionViewCell.class));
        NSLog(@"PSTCollectionViewController size = %zd, UICollectionViewController size = %zd", class_getInstanceSize(PSTCollectionViewController.class),class_getInstanceSize(UICollectionViewController.class));
        NSLog(@"PSTCollectionViewLayout size = %zd, UICollectionViewLayout size = %zd", class_getInstanceSize(PSTCollectionViewLayout.class),class_getInstanceSize(UICollectionViewLayout.class));
        NSLog(@"PSTCollectionViewFlowLayout size = %zd, UICollectionViewFlowLayout size = %zd", class_getInstanceSize(PSTCollectionViewFlowLayout.class),class_getInstanceSize(UICollectionViewFlowLayout.class));
        //PSTPrintIvarsForClass(PSTCollectionViewFlowLayout.class); NSLog(@"\n\n\n");PSTPrintIvarsForClass(UICollectionViewFlowLayout.class);
    }
}
#endif
