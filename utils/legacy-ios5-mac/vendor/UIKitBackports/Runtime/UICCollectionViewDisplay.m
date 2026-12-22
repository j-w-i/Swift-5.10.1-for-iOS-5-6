//
//  UICCollectionViewDisplay.m
//  UIKitBackports runtime
//
//  Collection-view API that Apple's own UICollectionView lacks before the OS that introduced it,
//  added to Apple's class so apps on iOS 6 and 7 see the same behaviour as the kit's PSTCollectionView
//  (iOS 5) and as UIKit on iOS 8+:
//
//    * collectionView:willDisplayCell:forItemAtIndexPath:                       (iOS 8)
//    * collectionView:willDisplaySupplementaryView:forElementKind:atIndexPath:  (iOS 8)
//    * -setCollectionViewLayout:animated:completion:, the attributes' bounds and transform, and
//      -[UICollectionViewController collectionViewLayout]                      (iOS 7)
//    * -supplementaryViewForElementKind:atIndexPath:, -visibleSupplementaryViewsOfKind: and
//      -indexPathsForVisibleSupplementaryElementsOfKind:                       (iOS 9)
//
//  Strictly additive: nothing is installed when UIKit already provides the API, and Apple's
//  implementation always runs first. Observed against the iOS 27 simulator (call order: cell is created
//  and configured, added to the collection view, then willDisplay is delivered) and against UIKit 6.1
//  on hardware, whose update pass creates a view and then calls the private
//  -_addControlledSubview:atZIndex: — the point this file observes.
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// iOS 8.0 reports CoreFoundation 1140.10; every earlier release is below it.
#define UIC_CF_IOS_8 1140.0

static IMP UICOriginalAddControlledSubview;
static void UICInstallSelfSizing(Class collectionView);
static void UICInstallPrefetching(Class collectionView);

/// The layout attributes UIKit stored on a reusable view (private accessor present on iOS 6 and 7).
static UICollectionViewLayoutAttributes *UICAttributesForView(UIView *view) {
    SEL accessor = sel_registerName("_layoutAttributes");
    if (![view respondsToSelector:accessor]) accessor = sel_registerName("layoutAttributes");
    if (![view respondsToSelector:accessor]) return nil;
    id attributes = ((id (*)(id, SEL))objc_msgSend)(view, accessor);
    return [attributes isKindOfClass:[UICollectionViewLayoutAttributes class]] ? attributes : nil;
}

static void UICAddControlledSubview(id self, SEL _cmd, UIView *subview, int zIndex) {
    ((void (*)(id, SEL, id, int))UICOriginalAddControlledSubview)(self, _cmd, subview, zIndex);
    id delegate = [(UICollectionView *)self delegate];
    if (!delegate) return;
    UICollectionViewLayoutAttributes *attributes = UICAttributesForView(subview);
    if (!attributes) return;
    NSIndexPath *indexPath = attributes.indexPath;
    if ([subview isKindOfClass:[UICollectionViewCell class]]) {
        SEL selector = sel_registerName("collectionView:willDisplayCell:forItemAtIndexPath:");
        if ([delegate respondsToSelector:selector])
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(delegate, selector, self, subview, indexPath);
    } else if ([attributes representedElementCategory] == UICollectionElementCategorySupplementaryView) {
        SEL selector = sel_registerName("collectionView:willDisplaySupplementaryView:forElementKind:atIndexPath:");
        if ([delegate respondsToSelector:selector])
            ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(delegate, selector, self, subview,
                                                               [attributes representedElementKind], indexPath);
    }
}

#pragma mark - visibleSupplementaryViews

static NSArray *UICVisibleSupplementaryViews(UICollectionView *self, SEL _cmd, NSString *kind) {
    NSMutableArray *result = [NSMutableArray array];
    for (UIView *subview in [self subviews]) {
        if (![subview isKindOfClass:[UICollectionReusableView class]] ||
            [subview isKindOfClass:[UICollectionViewCell class]]) continue;
        UICollectionViewLayoutAttributes *attributes = UICAttributesForView(subview);
        if ([attributes representedElementCategory] != UICollectionElementCategorySupplementaryView) continue;
        if (kind && ![[attributes representedElementKind] isEqualToString:kind]) continue;
        [result addObject:subview];
    }
    return result;
}

static NSArray *UICIndexPathsForVisibleSupplementaryElements(UICollectionView *self, SEL _cmd, NSString *kind) {
    NSMutableArray *result = [NSMutableArray array];
    for (UIView *view in UICVisibleSupplementaryViews(self, _cmd, kind)) {
        NSIndexPath *indexPath = UICAttributesForView(view).indexPath;
        if (indexPath) [result addObject:indexPath];
    }
    return result;
}

static UICollectionReusableView *UICSupplementaryView(UICollectionView *self, SEL _cmd, NSString *kind, NSIndexPath *indexPath) {
    for (UICollectionReusableView *view in UICVisibleSupplementaryViews(self, _cmd, kind))
        if ([UICAttributesForView(view).indexPath isEqual:indexPath]) return view;
    return nil;
}

#pragma mark - iOS 7 conveniences

static void UICSetLayoutWithCompletion(UICollectionView *self, SEL _cmd, UICollectionViewLayout *layout, BOOL animated, void (^completion)(BOOL)) {
    // The transaction completes when the animations iOS 6 adds inside it have, or at once when there are none.
    [CATransaction begin];
    if (completion) [CATransaction setCompletionBlock:^{ completion(YES); }];
    [self setCollectionViewLayout:layout animated:animated];
    [CATransaction commit];
}

static UICollectionViewLayout *UICControllerLayout(UICollectionViewController *self, SEL _cmd) {
    return [[self collectionView] collectionViewLayout];
}

static CGRect UICAttributesBounds(UICollectionViewLayoutAttributes *self, SEL _cmd) {
    return (CGRect){CGPointZero, [self size]};
}
static void UICSetAttributesBounds(UICollectionViewLayoutAttributes *self, SEL _cmd, CGRect bounds) {
    [self setSize:bounds.size];
}

// iOS 7 affine convenience property; keep the underlying native 3D state.
static CGAffineTransform UICAttributesTransform(UICollectionViewLayoutAttributes *self, SEL selector) {
    CATransform3D transform = [self transform3D];
    return CATransform3DIsAffine(transform) ? CATransform3DGetAffineTransform(transform) : CGAffineTransformIdentity;
}
static void UICSetAttributesTransform(UICollectionViewLayoutAttributes *self, SEL selector, CGAffineTransform transform) {
    [self setTransform3D:CATransform3DMakeAffineTransform(transform)];
}
/// Adds a method unless the class already has (or inherits) one.
static void UICAddIfAbsent(Class cls, const char *name, IMP implementation, const char *types) {
    SEL selector = sel_registerName(name);
    if (cls && !class_getInstanceMethod(cls, selector)) class_addMethod(cls, selector, implementation, types);
}

static void UICInstallAttributesConveniences(Class attributes) {
    char getter[128], setter[128];
    snprintf(getter, sizeof getter, "%s@:", @encode(CGAffineTransform));
    snprintf(setter, sizeof setter, "v@:%s", @encode(CGAffineTransform));
    UICAddIfAbsent(attributes, "transform", (IMP)UICAttributesTransform, getter);
    UICAddIfAbsent(attributes, "setTransform:", (IMP)UICSetAttributesTransform, setter);
    snprintf(getter, sizeof getter, "%s@:", @encode(CGRect));
    snprintf(setter, sizeof setter, "v@:%s", @encode(CGRect));
    UICAddIfAbsent(attributes, "bounds", (IMP)UICAttributesBounds, getter);
    UICAddIfAbsent(attributes, "setBounds:", (IMP)UICSetAttributesBounds, setter);
}

#pragma mark - Installation

void UICInstallCollectionViewDisplay(void) {
    UICInstallAttributesConveniences(objc_getClass("UICollectionViewLayoutAttributes"));
    Class collectionView = objc_getClass("UICollectionView");
    if (!collectionView) return;                           // iOS 5: PSTCollectionView carries this itself

    // willDisplay exists natively from iOS 8; below that, observe the point UIKit adds a view.
    if (kCFCoreFoundationVersionNumber < UIC_CF_IOS_8) {
        SEL add = sel_registerName("_addControlledSubview:atZIndex:");
        Method method = class_getInstanceMethod(collectionView, add);
        if (method && !UICOriginalAddControlledSubview)
            UICOriginalAddControlledSubview = method_setImplementation(method, (IMP)UICAddControlledSubview);
    }

    // iOS 8 self-sizing: below it, give Apple's flow layout the estimate and the cell the preferred-size method.
    if (kCFCoreFoundationVersionNumber < UIC_CF_IOS_8) UICInstallSelfSizing(collectionView);

    // iOS 10 prefetching, only where UIKit does not already have it.
    if (!class_getInstanceMethod(collectionView, sel_registerName("prefetchDataSource"))) UICInstallPrefetching(collectionView);

    char types[32];
    snprintf(types, sizeof types, "v@:@%s@?", @encode(BOOL));
    UICAddIfAbsent(collectionView, "setCollectionViewLayout:animated:completion:", (IMP)UICSetLayoutWithCompletion, types);
    UICAddIfAbsent(objc_getClass("UICollectionViewController"), "collectionViewLayout", (IMP)UICControllerLayout, "@@:");
    UICAddIfAbsent(collectionView, "supplementaryViewForElementKind:atIndexPath:", (IMP)UICSupplementaryView, "@@:@@");
    UICAddIfAbsent(collectionView, "visibleSupplementaryViewsOfKind:", (IMP)UICVisibleSupplementaryViews, "@@:@");
    UICAddIfAbsent(collectionView, "indexPathsForVisibleSupplementaryElementsOfKind:", (IMP)UICIndexPathsForVisibleSupplementaryElements, "@@:@");
}

#pragma mark - Self-sizing cells on Apple's UICollectionView (iOS 6, 7)

// iOS 8 added UICollectionViewFlowLayout.estimatedItemSize and the cell's preferredLayoutAttributesFitting.
// Apple's flow layout before that asks the collection view's delegate for every item size, so a layout with an
// estimate is given sizes through the delegate's class: each answer is the size the cell last reported, else the
// estimate (and the layout's itemSize when it is not self-sizing, so other collection views sharing the delegate
// class are unaffected). After each layout pass the visible cells are asked for their preferred size; when any
// differs the layout is invalidated and laid out again, bounded to a few rounds.

static char UICEstimateKey, UICMeasuredKey, UICStableKey, UICRoundsKey, UICRunsKey, UICChangedKey, UICPreservingKey;
// Sum/count of cell-reported sizes and the mean frozen for the current rebuild (see UICSizeForItem).
static char UICReportedKey, UICProposalKey;
static char UICSizeWrapperKey;
static IMP UICOriginalLayoutSubviews, UICOriginalPrepareLayout, UICOriginalReloadData;
static IMP UICOriginalInvalidateFlowLayout;

static void UICInvalidateFlowLayout(id self, SEL _cmd) {
    // Keep measured estimates but permit another preferred-size query after invalidation.
    if (!objc_getAssociatedObject(self, &UICPreservingKey)) {
        [(NSMutableDictionary *)objc_getAssociatedObject(self, &UICStableKey) removeAllObjects];
        objc_setAssociatedObject(self, &UICRunsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &UICChangedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ((void (*)(id, SEL))UICOriginalInvalidateFlowLayout)(self, _cmd);
}

static BOOL UICLayoutIsSelfSizing(id layout) {
    NSValue *value = objc_getAssociatedObject(layout, &UICEstimateKey);
    if (!value) return NO;
    CGSize size = [value CGSizeValue];
    return size.width > 0 && size.height > 0;
}
typedef struct { NSInteger section, item; CGSize size; } UICRun;

// iOS 6-9's flow layout asks the size hook for every item on every rebuild, so what it reads must be cheap. The
// lookups it used to make per call (six associated objects and an NSIndexPath hash) are taken once per rebuild into
// this snapshot, and measured sizes are searched in a sorted C array instead of a dictionary.
// Diagnostic counters, read by tests through UICSelfSizingCounters(); one increment each, no effect on layout.
static unsigned long UICCountRebuilds, UICCountSizeCalls, UICCountSnapshotItems;
void UICSelfSizingCounters(unsigned long out[3]) { out[0] = UICCountRebuilds; out[1] = UICCountSizeCalls; out[2] = UICCountSnapshotItems; }
void UICResetSelfSizingCounters(void) { UICCountRebuilds = UICCountSizeCalls = UICCountSnapshotItems = 0; }
typedef struct { NSInteger section, item; CGSize size; } UICMeasuredEntry;
static struct {
    __unsafe_unretained id layout;   // the layout the snapshot belongs to (main thread only)
    BOOL valid, selfSizing, hasProposal;
    CGSize estimate, proposal;
    const UICRun *runs; NSUInteger runCount;
    const UICMeasuredEntry *measured; NSUInteger measuredCount;
    NSData *runsKeepAlive, *measuredKeepAlive;
} UICSnapshot;
static int UICCompareMeasured(const void *a, const void *b) {
    const UICMeasuredEntry *x = a, *y = b;
    if (x->section != y->section) return x->section < y->section ? -1 : 1;
    return x->item < y->item ? -1 : x->item > y->item;
}
static CGSize UICSizeForItemSlow(id layout, NSIndexPath *indexPath);
static CGSize UICSizeForItemFast(NSIndexPath *indexPath) {
    UICCountSizeCalls++;
    const NSInteger section = indexPath.section, item = indexPath.item;
    if (UICSnapshot.measuredCount) {
        NSUInteger lo = 0, hi = UICSnapshot.measuredCount;
        const UICMeasuredEntry *m = UICSnapshot.measured;
        while (lo < hi) { NSUInteger mid = lo + (hi - lo) / 2;
            if (m[mid].section < section || (m[mid].section == section && m[mid].item < item)) lo = mid + 1; else hi = mid; }
        if (lo < UICSnapshot.measuredCount && m[lo].section == section && m[lo].item == item) return m[lo].size;
    }
    if (!UICSnapshot.hasProposal) return UICSnapshot.estimate;
    if (!UICSnapshot.runCount) return UICSnapshot.proposal;
    const UICRun *r = UICSnapshot.runs; NSUInteger lo = 0, hi = UICSnapshot.runCount;
    while (lo < hi) { NSUInteger mid = lo + (hi - lo) / 2;
        if (r[mid].section < section || (r[mid].section == section && r[mid].item <= item)) lo = mid + 1; else hi = mid; }
    if (lo && r[lo - 1].section == section) return r[lo - 1].size;
    return UICSnapshot.estimate;
}
static CGSize UICSizeForItem(id layout, NSIndexPath *indexPath) {
    // Inside a rebuild the snapshot is current; anywhere else read the live state.
    if (UICSnapshot.valid && UICSnapshot.layout == layout) return UICSizeForItemFast(indexPath);
    return UICSizeForItemSlow(layout, indexPath);
}
static CGSize UICSizeForItemSlow(id layout, NSIndexPath *indexPath) {
    NSValue *measured = [objc_getAssociatedObject(layout, &UICMeasuredKey) objectForKey:indexPath];
    if (measured) return [measured CGSizeValue];
    CGSize estimate = [objc_getAssociatedObject(layout, &UICEstimateKey) CGSizeValue];
    // UIKit uses a 50x50 seed for automaticSize, even when itemSize was changed.
    // Never feed the CGFLOAT_MAX sentinel to the iOS 6/7 layout engine.
    if (CGSizeEqualToSize(estimate, CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX))) estimate = CGSizeMake(50, 50);
    // Once cells have reported sizes UIKit proposes their mean for unmeasured items; the
    // estimate only seeds the first layout. The mean is frozen per rebuild by UICFreezeProposal.
    NSData *runs = objc_getAssociatedObject(layout, &UICRunsKey);
    NSValue *proposal = objc_getAssociatedObject(layout, &UICProposalKey);
    if (!proposal) return estimate;
    if (!runs.length) return [proposal CGSizeValue];
    // A learned size applies only inside the section it was learned in, from its first item onward.
    const UICRun *r = runs.bytes; NSUInteger n = runs.length / sizeof(UICRun), lo = 0, hi = n;
    while (lo < hi) { NSUInteger mid = lo + (hi - lo) / 2;
        if (r[mid].section < indexPath.section || (r[mid].section == indexPath.section && r[mid].item <= indexPath.item)) lo = mid + 1; else hi = mid; }
    if (lo && r[lo - 1].section == indexPath.section) return r[lo - 1].size;
    return estimate;
}
/// Records a cell-reported size (replacing an earlier one for the same path) in the running sum.
static void UICAccumulateReported(id layout, CGSize size, const CGSize *old) {
    NSMutableArray *r = objc_getAssociatedObject(layout, &UICReportedKey); // @[sumW, sumH, count]
    if (!r) { r = [NSMutableArray arrayWithObjects:@0.0, @0.0, @0, nil]; objc_setAssociatedObject(layout, &UICReportedKey, r, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    double w = [[r objectAtIndex:0] doubleValue], h = [[r objectAtIndex:1] doubleValue]; NSUInteger n = [[r objectAtIndex:2] unsignedIntegerValue];
    if (old) { w -= old->width; h -= old->height; } else n++;
    [r replaceObjectAtIndex:0 withObject:@(w + size.width)];
    [r replaceObjectAtIndex:1 withObject:@(h + size.height)];
    [r replaceObjectAtIndex:2 withObject:@(n)];
}
/// Freezes the mean of the reported sizes as the proposal for the next layout rebuild.
static void UICFreezeProposal(id layout) {
    NSArray *r = objc_getAssociatedObject(layout, &UICReportedKey);
    NSUInteger n = [[r objectAtIndex:2] unsignedIntegerValue];
    if (!r || !n) return;
    CGSize mean = CGSizeMake([[r objectAtIndex:0] doubleValue] / (double)n, [[r objectAtIndex:1] doubleValue] / (double)n);
    objc_setAssociatedObject(layout, &UICProposalKey, [NSValue valueWithCGSize:mean], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void UICResetMeasured(id layout) {
    objc_setAssociatedObject(layout, &UICMeasuredKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(layout, &UICStableKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(layout, &UICReportedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(layout, &UICProposalKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(layout, &UICRunsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(layout, &UICChangedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/// The delegate hook: UIKit's flow layout calls this once the delegate responds to it.
static CGSize UICDelegateSizeForItem(id self, SEL _cmd, UICollectionView *collectionView,
                                     UICollectionViewFlowLayout *layout, NSIndexPath *indexPath) {
    if (UICSnapshot.valid && UICSnapshot.layout == layout) return UICSnapshot.selfSizing ? UICSizeForItemFast(indexPath) : [layout itemSize];
    if (UICLayoutIsSelfSizing(layout)) return UICSizeForItem(layout, indexPath);
    return [layout itemSize];
}

// Apple's flow layout only asks for item sizes when the collection view has a delegate that answers
// sizeForItem, but iOS 8 self-sizes with no delegate at all. For that case the layout is shown an internal
// delegate, and only while it prepares itself: UICDelegateGetter returns it just inside UICPrepareLayout,
// so application code, scroll-view callbacks and anything outside the layout never see it. It implements
// exactly one selector, so respondsToSelector: is NO for every other flow-layout delegate method.
@interface UICInternalSizeDelegate : NSObject
@end
@implementation UICInternalSizeDelegate
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewFlowLayout *)layout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    return UICLayoutIsSelfSizing(layout) ? UICSizeForItem(layout, indexPath) : [layout itemSize];
}
@end
static UICInternalSizeDelegate *UICInternalDelegate;
static __unsafe_unretained UICollectionView *UICPreparingView;   // main thread only
static NSUInteger UICPreparingDepth;
static IMP UICOriginalDelegateGetter;
static id UICDelegateGetter(UICollectionView *self, SEL _cmd) {
    id real = ((id (*)(id, SEL))UICOriginalDelegateGetter)(self, _cmd);
    if (real || !UICPreparingDepth || UICPreparingView != self) return real;
    return UICInternalDelegate;
}

/// Makes the layout's delegate answer sizeForItem. An app-provided answer seeds
/// estimated layouts; measured cell sizes then win. Without estimates the app
/// answer is unchanged. Returns YES when a hook/wrapper was newly installed.
static BOOL UICInstallSizeHook(UICollectionView *collectionView) {
    id delegate = [collectionView delegate];
    if (!delegate) return NO;
    SEL selector = sel_registerName("collectionView:layout:sizeForItemAtIndexPath:");
    Class delegateClass = object_getClass(delegate);
    Method existing = class_getInstanceMethod(delegateClass, selector);
    // The shim may already be inherited or have been installed for another collection view.
    // Each flow layout caches delegate capabilities independently: refresh this layout too.
    // An app-provided implementation remains authoritative and is never changed here.
    if (existing && method_getImplementation(existing) != (IMP)UICDelegateSizeForItem) {
        IMP current = method_getImplementation(existing);
        BOOL wrapped = NO;
        for (Class cls = delegateClass; cls; cls = class_getSuperclass(cls)) {
            if ([objc_getAssociatedObject(cls, &UICSizeWrapperKey) pointerValue] == current) { wrapped = YES; break; }
        }
        if (!wrapped) {
            CGSize (*original)(id, SEL, id, id, id) = (void *)current;
            IMP wrapper = imp_implementationWithBlock(^CGSize(id receiver, UICollectionView *cv, UICollectionViewFlowLayout *layout, NSIndexPath *path) {
                if (!UICLayoutIsSelfSizing(layout)) return original(receiver, selector, cv, layout, path);
                NSMutableDictionary *sizes = objc_getAssociatedObject(layout, &UICMeasuredKey);
                NSValue *measured = [sizes objectForKey:path];
                if (measured) return [measured CGSizeValue];
                CGSize seed = original(receiver, selector, cv, layout, path);
                if (!sizes) {
                    sizes = [NSMutableDictionary dictionary];
                    objc_setAssociatedObject(layout, &UICMeasuredKey, sizes, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                [sizes setObject:[NSValue valueWithCGSize:seed] forKey:path];
                return seed;
            });
            // Add an override when inherited; never replace the superclass's method.
            if (!class_addMethod(delegateClass, selector, wrapper, method_getTypeEncoding(existing)))
                class_replaceMethod(delegateClass, selector, wrapper, method_getTypeEncoding(existing));
            objc_setAssociatedObject(delegateClass, &UICSizeWrapperKey, [NSValue valueWithPointer:wrapper], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        id layout = [collectionView collectionViewLayout];
        SEL flags = sel_registerName("_updateDelegateFlags");
        if ([layout respondsToSelector:flags]) ((void (*)(id, SEL))objc_msgSend)(layout, flags);
        return !wrapped;
    }
    if (!existing && [delegate respondsToSelector:selector]) return NO; // forwarding/proxy delegate
    char types[64];
    snprintf(types, sizeof types, "%s@:@@@", @encode(CGSize));
    BOOL added = !existing && class_addMethod(delegateClass, selector, (IMP)UICDelegateSizeForItem, types);
    if (existing || added) {
        SEL flags = sel_registerName("_updateDelegateFlags");
        id layout = [collectionView collectionViewLayout];
        if ([layout respondsToSelector:flags]) ((void (*)(id, SEL))objc_msgSend)(layout, flags);
    }
    return added;
}

static CGSize UICEstimatedItemSizeGetter(id self, SEL _cmd) {
    return [objc_getAssociatedObject(self, &UICEstimateKey) CGSizeValue];
}
static void UICEstimatedItemSizeSetter(id self, SEL _cmd, CGSize size) {
    objc_setAssociatedObject(self, &UICEstimateKey, [NSValue valueWithCGSize:size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UICResetMeasured(self);
    UICollectionView *collectionView = [(UICollectionViewLayout *)self collectionView];
    if (collectionView) UICInstallSizeHook(collectionView);
    [(UICollectionViewLayout *)self invalidateLayout];
}

/// Captures what the size hook reads, once for the rebuild that is about to run.
static void UICTakeSnapshot(id layout) {
    UICSnapshot.layout = layout; UICSnapshot.selfSizing = UICLayoutIsSelfSizing(layout);
    CGSize estimate = [objc_getAssociatedObject(layout, &UICEstimateKey) CGSizeValue];
    if (CGSizeEqualToSize(estimate, CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX))) estimate = CGSizeMake(50, 50);
    UICSnapshot.estimate = estimate;
    NSValue *proposal = objc_getAssociatedObject(layout, &UICProposalKey);
    UICSnapshot.hasProposal = proposal != nil; UICSnapshot.proposal = proposal ? [proposal CGSizeValue] : CGSizeZero;
    NSData *runs = objc_getAssociatedObject(layout, &UICRunsKey);
    UICSnapshot.runsKeepAlive = runs; UICSnapshot.runs = runs.bytes; UICSnapshot.runCount = runs.length / sizeof(UICRun);
    NSDictionary *measured = objc_getAssociatedObject(layout, &UICMeasuredKey);
    NSMutableData *packed = [NSMutableData dataWithLength:measured.count * sizeof(UICMeasuredEntry)];
    UICMeasuredEntry *out = packed.mutableBytes; NSUInteger n = 0;
    for (NSIndexPath *path in measured) { out[n].section = path.section; out[n].item = path.item; out[n].size = [[measured objectForKey:path] CGSizeValue]; n++; }
    qsort(out, n, sizeof(UICMeasuredEntry), UICCompareMeasured);
    UICSnapshot.measuredKeepAlive = packed; UICSnapshot.measured = out; UICSnapshot.measuredCount = n;
    UICSnapshot.valid = YES; UICCountRebuilds++; UICCountSnapshotItems += n;
}
static void UICDropSnapshot(void) {
    UICSnapshot.valid = NO; UICSnapshot.layout = nil; UICSnapshot.runsKeepAlive = nil; UICSnapshot.measuredKeepAlive = nil;
    UICSnapshot.runs = NULL; UICSnapshot.measured = NULL; UICSnapshot.runCount = UICSnapshot.measuredCount = 0;
}

static void UICPrepareLayout(id self, SEL _cmd) {
    UICollectionView *collectionView = nil;
    BOOL internal = NO;
    if (UICLayoutIsSelfSizing(self)) {
        collectionView = [(UICollectionViewLayout *)self collectionView];
        if (collectionView) {
            UICInstallSizeHook(collectionView);
            // No application delegate: let the layout see the internal one for this pass only.
            internal = ((id (*)(id, SEL))UICOriginalDelegateGetter)(collectionView, sel_registerName("delegate")) == nil;
        }
    }
    const BOOL selfSizing = UICLayoutIsSelfSizing(self);
    if (selfSizing) UICTakeSnapshot(self);
    if (!internal) {
        @try { ((void (*)(id, SEL))UICOriginalPrepareLayout)(self, _cmd); } @finally { if (selfSizing) UICDropSnapshot(); }
        return;
    }
    UICollectionView *previousView = UICPreparingView;
    UICPreparingView = collectionView; UICPreparingDepth++;
    @try {
        SEL flags = sel_registerName("_updateDelegateFlags");
        if ([self respondsToSelector:flags]) ((void (*)(id, SEL))objc_msgSend)(self, flags);
        ((void (*)(id, SEL))UICOriginalPrepareLayout)(self, _cmd);
    } @finally {
        UICPreparingDepth--; UICPreparingView = previousView;
        if (selfSizing) UICDropSnapshot();
    }
}

/// iOS 8 default: measure the cell's contentView (or the view itself) with Auto Layout and return a copy of the
/// proposal carrying that size. Override in a subclass for a custom size.
static UICollectionViewLayoutAttributes *UICPreferredAttributes(UICollectionReusableView *self, SEL _cmd,
                                                                UICollectionViewLayoutAttributes *proposal) {
    UICollectionViewLayoutAttributes *preferred = [proposal copy];
    UIView *measured = [self isKindOfClass:[UICollectionViewCell class]] ? [(UICollectionViewCell *)self contentView] : self;
    if (![measured respondsToSelector:@selector(systemLayoutSizeFittingSize:)]) return preferred;
    CGSize size = [measured systemLayoutSizeFittingSize:proposal.size];
    if (size.width > 0 && size.height > 0) preferred.size = size;
    return preferred;
}

// Rows are not exposed by Apple's layout, so a row is recovered from item frames. Items in a row are centred on a
// shared line, so each one reaches past the near edge of the row built so far, while an item of the next row starts
// at or beyond the far edge of the previous one. Works for both scroll directions.
static NSInteger UICFirstItemOfRow(UICollectionViewFlowLayout *layout, NSInteger section, NSInteger item) {
    const BOOL horizontal = layout.scrollDirection == UICollectionViewScrollDirectionHorizontal;
    CGFloat nearEdge = CGFLOAT_MAX; NSInteger first = item;
    for (NSInteger k = item; k >= 0; k--) {
        CGRect f = [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:k inSection:section]].frame;
        CGFloat lo = horizontal ? CGRectGetMinX(f) : CGRectGetMinY(f), hi = horizontal ? CGRectGetMaxX(f) : CGRectGetMaxY(f);
        if (k != item && hi <= nearEdge) break;     // this item belongs to the previous row
        nearEdge = MIN(nearEdge, lo); first = k;
    }
    return first;
}

/// Once per preferred-size batch: apply the current mean from one row before the earliest changed item onward.
static void UICApplyProposalForChangedItems(id layout) {
    NSIndexPath *path = objc_getAssociatedObject(layout, &UICChangedKey);
    objc_setAssociatedObject(layout, &UICChangedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray *reported = objc_getAssociatedObject(layout, &UICReportedKey);
    NSUInteger count = [[reported objectAtIndex:2] unsignedIntegerValue];
    if (!path || !count) return;
    NSInteger rowStart = UICFirstItemOfRow(layout, path.section, path.item);
    NSInteger first = rowStart > 0 ? UICFirstItemOfRow(layout, path.section, rowStart - 1) : 0;
    NSMutableData *runs = objc_getAssociatedObject(layout, &UICRunsKey);
    if (!runs) { runs = [NSMutableData data]; objc_setAssociatedObject(layout, &UICRunsKey, runs, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSValue *frozen = objc_getAssociatedObject(layout, &UICProposalKey);
    if (!runs.length && frozen) { UICRun seed = {0, 0, [frozen CGSizeValue]}; [runs appendBytes:&seed length:sizeof seed]; }
    CGSize mean = CGSizeMake([[reported objectAtIndex:0] doubleValue] / (double)count, [[reported objectAtIndex:1] doubleValue] / (double)count);
    const UICRun *r = runs.bytes; NSUInteger n = runs.length / sizeof(UICRun), keep = 0;
    while (keep < n && (r[keep].section < path.section || (r[keep].section == path.section && r[keep].item < first))) keep++;
    BOOL coalesce = keep && CGSizeEqualToSize(r[keep - 1].size, mean);
    [runs setLength:keep * sizeof(UICRun)];
    if (!coalesce) { UICRun next = {path.section, first, mean}; [runs appendBytes:&next length:sizeof next]; }
}

enum { UICAttemptsPerCell = 6, UICMaxPasses = 256 };

/// Fits visible cells the way UIKit does: nearest the visible origin first, about half of the not-yet-fitted cells per
/// step, relaying out between steps, confirmations last. A first report equal to its proposal leaves the item an
/// estimate (only a differing report is kept and feeds the mean). Bounded per cell and per transaction.
static void UICMeasureSelfSizing(UICollectionView *collectionView, SEL layoutSubviews) {
    id layout = [collectionView collectionViewLayout];
    if (![layout isKindOfClass:[UICollectionViewFlowLayout class]] || !UICLayoutIsSelfSizing(layout)) return;
    NSMutableDictionary *measured = objc_getAssociatedObject(layout, &UICMeasuredKey);
    if (!measured) { measured = [NSMutableDictionary dictionary]; objc_setAssociatedObject(layout, &UICMeasuredKey, measured, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSMutableDictionary *stable = objc_getAssociatedObject(layout, &UICStableKey);   // path -> NSValue(CGRect) confirmed frame
    if (!stable) { stable = [NSMutableDictionary dictionary]; objc_setAssociatedObject(layout, &UICStableKey, stable, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSMutableDictionary *attempts = [NSMutableDictionary dictionary];
    for (NSUInteger pass = 0; pass < UICMaxPasses; pass++) {
        NSMutableArray *fresh = [NSMutableArray array], *confirm = [NSMutableArray array];
        NSMutableDictionary *frames = [NSMutableDictionary dictionary];
        for (UICollectionViewCell *cell in [[collectionView visibleCells] copy]) {
            NSIndexPath *path = [collectionView indexPathForCell:cell];
            if (!path) continue;
            CGRect proposed = [layout layoutAttributesForItemAtIndexPath:path].frame;
            NSValue *confirmed = [stable objectForKey:path];
            // An item that never differed from its estimate has no retained size to compare: its confirmation stands.
            if (confirmed && (![measured objectForKey:path] || CGRectEqualToRect([confirmed CGRectValue], proposed))) continue;
            NSUInteger tries = [[attempts objectForKey:path] unsignedIntegerValue];
            if (tries >= UICAttemptsPerCell) continue;
            [frames setObject:[NSValue valueWithCGRect:proposed] forKey:path];
            [(tries ? confirm : fresh) addObject:@[path, cell]];
        }
        if (!fresh.count && !confirm.count) break;
        NSArray *chosen;
        if (fresh.count) {
            const CGPoint origin = collectionView.bounds.origin;
            const BOOL horizontal = [(UICollectionViewFlowLayout *)layout scrollDirection] == UICollectionViewScrollDirectionHorizontal;
            // One cell per row (or column): the cell spanning the visible origin first, then those after it, then
            // those before it nearest-first. With several per row: the cells nearest the origin. Read from the frames.
            BOOL singleLine = YES; { CGFloat firstCross = NAN;
                for (NSArray *entry in fresh) {
                    CGRect f = [[frames objectForKey:[entry objectAtIndex:0]] CGRectValue];
                    CGFloat cross = horizontal ? CGRectGetMinY(f) : CGRectGetMinX(f);
                    if (isnan(firstCross)) firstCross = cross; else if (cross != firstCross) { singleLine = NO; break; }
                } }
            [fresh sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
                CGRect x = [[frames objectForKey:[a objectAtIndex:0]] CGRectValue], y = [[frames objectForKey:[b objectAtIndex:0]] CGRectValue];
                if (singleLine) {
                    const CGFloat o = horizontal ? origin.x : origin.y;
                    CGFloat lo[2] = { horizontal ? CGRectGetMinX(x) : CGRectGetMinY(x), horizontal ? CGRectGetMinX(y) : CGRectGetMinY(y) };
                    CGFloat hi[2] = { horizontal ? CGRectGetMaxX(x) : CGRectGetMaxY(x), horizontal ? CGRectGetMaxX(y) : CGRectGetMaxY(y) };
                    int rank[2];
                    for (int k = 0; k < 2; k++) rank[k] = (lo[k] <= o && o < hi[k]) ? 0 : (lo[k] >= o ? 1 : 2);
                    if (rank[0] != rank[1]) return rank[0] < rank[1] ? NSOrderedAscending : NSOrderedDescending;
                    if (lo[0] != lo[1]) return (rank[0] == 2) == (lo[0] > lo[1]) ? NSOrderedAscending : NSOrderedDescending;
                    return [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
                }
                CGFloat da = (x.origin.x - origin.x) * (x.origin.x - origin.x) + (x.origin.y - origin.y) * (x.origin.y - origin.y);
                CGFloat db = (y.origin.x - origin.x) * (y.origin.x - origin.x) + (y.origin.y - origin.y) * (y.origin.y - origin.y);
                if (da != db) return da < db ? NSOrderedAscending : NSOrderedDescending;
                return [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
            }];
            chosen = [fresh subarrayWithRange:NSMakeRange(0, MAX((NSUInteger)1, fresh.count / 2))];
        } else {
            [confirm sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [[a objectAtIndex:0] compare:[b objectAtIndex:0]]; }];
            chosen = confirm;
        }
        BOOL changed = NO;
        for (NSArray *entry in chosen) {
            NSIndexPath *path = [entry objectAtIndex:0]; UICollectionViewCell *cell = [entry objectAtIndex:1];
            [attempts setObject:@([[attempts objectForKey:path] unsignedIntegerValue] + 1) forKey:path];
            UICollectionViewLayoutAttributes *proposal = [layout layoutAttributesForItemAtIndexPath:path];
            if (!proposal) continue;
            UICollectionViewLayoutAttributes *preferred = [cell preferredLayoutAttributesFittingAttributes:[proposal copy]];
            CGSize size = preferred ? preferred.size : proposal.size, current = UICSizeForItem(layout, path);
            NSValue *previous = [measured objectForKey:path];
            CGSize previousSize = previous ? [previous CGSizeValue] : CGSizeZero;
            BOOL seededByDelegate = [[collectionView delegate] respondsToSelector:@selector(collectionView:layout:sizeForItemAtIndexPath:)];
            if (CGSizeEqualToSize(size, current)) {
                [stable setObject:[frames objectForKey:path] forKey:path];
                if (previous || seededByDelegate) {                       // equal-to-proposal first reports stay estimates
                    [measured setObject:[NSValue valueWithCGSize:size] forKey:path];
                    UICAccumulateReported(layout, size, previous ? &previousSize : NULL);
                }
            } else {
                [measured setObject:[NSValue valueWithCGSize:size] forKey:path];
                UICAccumulateReported(layout, size, previous ? &previousSize : NULL);
                [stable removeObjectForKey:path];
                NSIndexPath *earliest = objc_getAssociatedObject(layout, &UICChangedKey);
                if (!earliest || [path compare:earliest] == NSOrderedAscending)
                    objc_setAssociatedObject(layout, &UICChangedKey, path, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                changed = YES;
            }
        }
        if (changed) {
            UICApplyProposalForChangedItems(layout);
            UICFreezeProposal(layout);
            objc_setAssociatedObject(layout, &UICPreservingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [layout invalidateLayout];
            objc_setAssociatedObject(layout, &UICPreservingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((void (*)(id, SEL))UICOriginalLayoutSubviews)(collectionView, layoutSubviews);
        }
    }
}

static void UICLayoutSubviews(UICollectionView *self, SEL _cmd) {
    ((void (*)(id, SEL))UICOriginalLayoutSubviews)(self, _cmd);
    if (objc_getAssociatedObject(self, &UICRoundsKey)) return;   // already inside the measuring transaction
    objc_setAssociatedObject(self, &UICRoundsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try { UICMeasureSelfSizing(self, _cmd); }
    @finally { objc_setAssociatedObject(self, &UICRoundsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}

static void UICReloadData(UICollectionView *self, SEL _cmd) {
    id layout = [self collectionViewLayout];
    if (UICLayoutIsSelfSizing(layout)) UICResetMeasured(layout);
    ((void (*)(id, SEL))UICOriginalReloadData)(self, _cmd);
}

static void UICInstallSelfSizing(Class collectionView) {
    Class flow = objc_getClass("UICollectionViewFlowLayout");
    Class reusable = objc_getClass("UICollectionReusableView");
    if (!flow || !reusable) return;
    char getter[32], setter[32];
    snprintf(getter, sizeof getter, "%s@:", @encode(CGSize));
    snprintf(setter, sizeof setter, "v@:%s", @encode(CGSize));
    if (!UICInternalDelegate) UICInternalDelegate = [UICInternalSizeDelegate new];
    if (!UICOriginalDelegateGetter) {
        SEL delegateSel = sel_registerName("delegate");
        Method inherited = class_getInstanceMethod(collectionView, delegateSel);
        if (inherited) {
            UICOriginalDelegateGetter = method_getImplementation(inherited);
            // Override on UICollectionView itself; never touch UIScrollView's implementation.
            if (!class_addMethod(collectionView, delegateSel, (IMP)UICDelegateGetter, method_getTypeEncoding(inherited)))
                UICOriginalDelegateGetter = method_setImplementation(inherited, (IMP)UICDelegateGetter);
        }
    }
    class_addMethod(flow, sel_registerName("estimatedItemSize"), (IMP)UICEstimatedItemSizeGetter, getter);
    class_addMethod(flow, sel_registerName("setEstimatedItemSize:"), (IMP)UICEstimatedItemSizeSetter, setter);
    class_addMethod(reusable, sel_registerName("preferredLayoutAttributesFittingAttributes:"), (IMP)UICPreferredAttributes, "@@:@");

    // invalidateLayout may be inherited from UICollectionViewLayout. Add an override
    // on the flow class rather than replacing the superclass method globally.
    SEL invalidateSelector = sel_registerName("invalidateLayout");
    Method invalidate = class_getInstanceMethod(flow, invalidateSelector);
    if (invalidate && !UICOriginalInvalidateFlowLayout) {
        UICOriginalInvalidateFlowLayout = method_getImplementation(invalidate);
        if (!class_addMethod(flow, invalidateSelector, (IMP)UICInvalidateFlowLayout, method_getTypeEncoding(invalidate)))
            method_setImplementation(class_getInstanceMethod(flow, invalidateSelector), (IMP)UICInvalidateFlowLayout);
    }
    Method prepare = class_getInstanceMethod(flow, sel_registerName("prepareLayout"));
    if (prepare && !UICOriginalPrepareLayout) UICOriginalPrepareLayout = method_setImplementation(prepare, (IMP)UICPrepareLayout);
    Method layout = class_getInstanceMethod(collectionView, sel_registerName("layoutSubviews"));
    if (layout && !UICOriginalLayoutSubviews) UICOriginalLayoutSubviews = method_setImplementation(layout, (IMP)UICLayoutSubviews);
    Method reload = class_getInstanceMethod(collectionView, sel_registerName("reloadData"));
    if (reload && !UICOriginalReloadData) UICOriginalReloadData = method_setImplementation(reload, (IMP)UICReloadData);
}

#pragma mark - Prefetching on Apple's UICollectionView (iOS 6-9)

// iOS 10 UICollectionViewDataSourcePrefetching: while the bounds are moving, the items just beyond the visible
// rect in the scroll direction are announced once through collectionView:prefetchItemsAtIndexPaths:, and items
// announced but left behind undisplayed are cancelled. Nothing fires while the bounds are still. Same rule as the
// kit's PSTCollectionView, observed against UIKit on iOS 27.

static char UICPrefetchSourceKey, UICPrefetchDisabledKey, UICPrefetchSetKey, UICPrefetchOriginKey;
static IMP UICOriginalLayoutSubviewsForPrefetch, UICOriginalReloadDataForPrefetch;

static id UICPrefetchDataSource(id self, SEL _cmd) {
    return [objc_getAssociatedObject(self, &UICPrefetchSourceKey) nonretainedObjectValue];
}
static void UICSetPrefetchDataSource(id self, SEL _cmd, id source) {
    objc_setAssociatedObject(self, &UICPrefetchSourceKey, source ? [NSValue valueWithNonretainedObject:source] : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL UICIsPrefetchingEnabled(id self, SEL _cmd) {
    return ![objc_getAssociatedObject(self, &UICPrefetchDisabledKey) boolValue];
}
static void UICSetPrefetchingEnabled(id self, SEL _cmd, BOOL enabled) {
    objc_setAssociatedObject(self, &UICPrefetchDisabledKey, enabled ? nil : @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!enabled) {
        NSMutableSet *announced = objc_getAssociatedObject(self, &UICPrefetchSetKey);
        NSArray *cancelled = [[announced allObjects] sortedArrayUsingSelector:@selector(compare:)];
        [announced removeAllObjects];
        id source = UICPrefetchDataSource(self, NULL);
        SEL cancel = sel_registerName("collectionView:cancelPrefetchingForItemsAtIndexPaths:");
        if (cancelled.count && [source respondsToSelector:cancel])
            ((void (*)(id, SEL, id, id))objc_msgSend)(source, cancel, self, cancelled);
    }
}

static void UICPrefetchAfterPass(UICollectionView *self) {
    id source = UICPrefetchDataSource(self, NULL);
    CGPoint origin = self.bounds.origin;
    NSValue *previousValue = objc_getAssociatedObject(self, &UICPrefetchOriginKey);
    objc_setAssociatedObject(self, &UICPrefetchOriginKey, [NSValue valueWithCGPoint:origin], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!source || !UICIsPrefetchingEnabled(self, NULL) || !previousValue) return;
    CGPoint previous = [previousValue CGPointValue];
    CGFloat dx = origin.x - previous.x, dy = origin.y - previous.y;
    if (dx == 0 && dy == 0) return;
    SEL prefetchSel = sel_registerName("collectionView:prefetchItemsAtIndexPaths:");
    if (![source respondsToSelector:prefetchSel]) return;
    BOOL vertical = fabs(dy) >= fabs(dx), forward = vertical ? dy > 0 : dx > 0;
    CGRect visible = self.bounds, ahead = visible;
    CGFloat reach = 0.75 * (vertical ? visible.size.height : visible.size.width);
    if (vertical) { if (!forward) ahead.origin.y -= reach; ahead.size.height += reach; }
    else          { if (!forward) ahead.origin.x -= reach; ahead.size.width  += reach; }

    NSMutableSet *announced = objc_getAssociatedObject(self, &UICPrefetchSetKey);
    if (!announced) { announced = [NSMutableSet set]; objc_setAssociatedObject(self, &UICPrefetchSetKey, announced, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSMutableSet *displayed = [NSMutableSet set];
    for (UICollectionViewCell *cell in [self visibleCells]) { NSIndexPath *p = [self indexPathForCell:cell]; if (p) [displayed addObject:p]; }

    NSMutableArray *candidates = [NSMutableArray array];
    NSMutableSet *inAhead = [NSMutableSet set];
    for (UICollectionViewLayoutAttributes *attributes in [[self collectionViewLayout] layoutAttributesForElementsInRect:ahead]) {
        if ([attributes representedElementCategory] != UICollectionElementCategoryCell) continue;
        [inAhead addObject:attributes.indexPath];
        if ([displayed containsObject:attributes.indexPath] || [announced containsObject:attributes.indexPath]) continue;
        [candidates addObject:attributes];
    }
    CGFloat edge = vertical ? (forward ? CGRectGetMaxY(visible) : CGRectGetMinY(visible))
                            : (forward ? CGRectGetMaxX(visible) : CGRectGetMinX(visible));
    CGFloat (^distance)(UICollectionViewLayoutAttributes *) = ^CGFloat(UICollectionViewLayoutAttributes *a) {
        CGFloat position = vertical ? (forward ? CGRectGetMinY(a.frame) : CGRectGetMaxY(a.frame))
                                    : (forward ? CGRectGetMinX(a.frame) : CGRectGetMaxX(a.frame));
        return fabs(position - edge);
    };
    [candidates sortUsingComparator:^NSComparisonResult(UICollectionViewLayoutAttributes *a, UICollectionViewLayoutAttributes *b) {
        CGFloat da = distance(a), db = distance(b);
        if (da != db) return da < db ? NSOrderedAscending : NSOrderedDescending;
        return [a.indexPath compare:b.indexPath];
    }];

    NSMutableArray *cancelled = [NSMutableArray array];
    for (NSIndexPath *indexPath in [announced allObjects]) {
        if ([displayed containsObject:indexPath]) [announced removeObject:indexPath];
        else if (![inAhead containsObject:indexPath]) { [cancelled addObject:indexPath]; [announced removeObject:indexPath]; }
    }
    SEL cancelSel = sel_registerName("collectionView:cancelPrefetchingForItemsAtIndexPaths:");
    if ([cancelled count] && [source respondsToSelector:cancelSel]) {
        [cancelled sortUsingSelector:@selector(compare:)];
        ((void (*)(id, SEL, id, id))objc_msgSend)(source, cancelSel, self, cancelled);
    }
    if ([candidates count]) {
        NSMutableArray *paths = [NSMutableArray arrayWithCapacity:[candidates count]];
        for (UICollectionViewLayoutAttributes *attributes in candidates) { [paths addObject:attributes.indexPath]; [announced addObject:attributes.indexPath]; }
        ((void (*)(id, SEL, id, id))objc_msgSend)(source, prefetchSel, self, paths);
    }
}

static void UICLayoutSubviewsPrefetch(UICollectionView *self, SEL _cmd) {
    ((void (*)(id, SEL))UICOriginalLayoutSubviewsForPrefetch)(self, _cmd);
    UICPrefetchAfterPass(self);
}
static void UICReloadDataPrefetch(UICollectionView *self, SEL _cmd) {
    [(NSMutableSet *)objc_getAssociatedObject(self, &UICPrefetchSetKey) removeAllObjects];
    objc_setAssociatedObject(self, &UICPrefetchOriginKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void (*)(id, SEL))UICOriginalReloadDataForPrefetch)(self, _cmd);
}

static void UICInstallPrefetching(Class collectionView) {
    char getter[16], setter[16], boolGetter[16], boolSetter[16];
    snprintf(getter, sizeof getter, "@@:"); snprintf(setter, sizeof setter, "v@:@");
    snprintf(boolGetter, sizeof boolGetter, "%s@:", @encode(BOOL)); snprintf(boolSetter, sizeof boolSetter, "v@:%s", @encode(BOOL));
    class_addMethod(collectionView, sel_registerName("prefetchDataSource"), (IMP)UICPrefetchDataSource, getter);
    class_addMethod(collectionView, sel_registerName("setPrefetchDataSource:"), (IMP)UICSetPrefetchDataSource, setter);
    class_addMethod(collectionView, sel_registerName("isPrefetchingEnabled"), (IMP)UICIsPrefetchingEnabled, boolGetter);
    class_addMethod(collectionView, sel_registerName("setPrefetchingEnabled:"), (IMP)UICSetPrefetchingEnabled, boolSetter);
    // Wrap layoutSubviews / reloadData (the self-sizing installer may already have wrapped them; both chain).
    Method layout = class_getInstanceMethod(collectionView, sel_registerName("layoutSubviews"));
    if (layout && !UICOriginalLayoutSubviewsForPrefetch)
        UICOriginalLayoutSubviewsForPrefetch = method_setImplementation(layout, (IMP)UICLayoutSubviewsPrefetch);
    Method reload = class_getInstanceMethod(collectionView, sel_registerName("reloadData"));
    if (reload && !UICOriginalReloadDataForPrefetch)
        UICOriginalReloadDataForPrefetch = method_setImplementation(reload, (IMP)UICReloadDataPrefetch);
}

#pragma mark - UICollectionViewFlowLayoutAutomaticSize (iOS 10)

// Same value UIKit exports: the largest CGSize, which a flow layout reads as "size this item automatically".
const CGSize SwiftLegacyUICollectionViewFlowLayoutAutomaticSize = {CGFLOAT_MAX, CGFLOAT_MAX};
