//
//  PSTCollectionViewCell.m
//  PSPDFKit
//
//  Copyright (c) 2012-2013 Peter Steinberger. All rights reserved.
//

#import "PSTCollectionView.h"
#import <objc/message.h>

@interface PSTCollectionView (EditingMenu)
- (BOOL)pstCanPerformAction:(SEL)action forCell:(PSTCollectionViewCell *)cell sender:(id)sender;
- (void)pstPerformAction:(SEL)action forCell:(PSTCollectionViewCell *)cell sender:(id)sender;
@end

@interface PSTCollectionReusableView () {
    PSTCollectionViewLayoutAttributes *_layoutAttributes;
    NSString *_reuseIdentifier;
    __unsafe_unretained PSTCollectionView *_collectionView;
    struct {
        unsigned int inUpdateAnimation : 1;
        unsigned int hiddenForReuse : 1;
        unsigned int hiddenBeforeReuse : 1;
        unsigned int layoutDeferredForReuse : 1;
    }_reusableViewFlags;
    char filler[50]; // [HACK] Our class needs to be larger than Apple's class for the superclass change to work.
}
@property (nonatomic, copy) NSString *reuseIdentifier;
@property (nonatomic, unsafe_unretained) PSTCollectionView *collectionView;
@property (nonatomic, strong) PSTCollectionViewLayoutAttributes *layoutAttributes;
@end

@implementation PSTCollectionReusableView

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSObject

- (id)initWithCoder:(NSCoder *)aDecoder {
    if ((self = [super initWithCoder:aDecoder])) {
        self.reuseIdentifier = [aDecoder decodeObjectForKey:@"UIReuseIdentifier"];
    }
    return self;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Public

- (void)prepareForReuse {
    self.layoutAttributes = nil;
}

- (void)pstSetBoundsSize:(CGSize)size {
    CGRect bounds = (CGRect){.origin = self.bounds.origin, .size = size};
    self.bounds = bounds;
}

// UIKit 6.1's base -applyLayoutAttributes: is empty: the collection view applies geometry through the private
// -_setLayoutAttributes:, which then calls the public method. A subclass that overrides it without calling super
// is still positioned.
- (void)applyLayoutAttributes:(PSTCollectionViewLayoutAttributes *)layoutAttributes {
}

- (void)pstSetLayoutAttributes:(PSTCollectionViewLayoutAttributes *)layoutAttributes {
    if (layoutAttributes != _layoutAttributes) {
        // A layout may mutate/reuse its attributes object after application.
        // Keep an independent snapshot, as UIKit does, so equality checks and
        // disappearing-item animations still refer to the applied geometry.
        _layoutAttributes = [layoutAttributes copy];

        // Skip property writes whose value is already correct.  This matters for
        // freshly created cells (size/centre already match, everything else is a
        // default) and for every cell that stays visible across a scroll pass.
        if (!CGSizeEqualToSize(self.bounds.size, layoutAttributes.size)) {
            [self pstSetBoundsSize:layoutAttributes.size];
        }
        if (!CGPointEqualToPoint(self.center, layoutAttributes.center)) {
            self.center = layoutAttributes.center;
        }
        // Compare with the view's own hidden state, not the reuse hiding (see -pstSetHiddenForReuse:).
        BOOL hidden = _reusableViewFlags.hiddenForReuse ? _reusableViewFlags.hiddenBeforeReuse : self.hidden;
        if (hidden != layoutAttributes.hidden) {
            self.hidden = layoutAttributes.hidden;
        }
        CALayer *layer = self.layer;
        if (!CATransform3DEqualToTransform(layer.transform, layoutAttributes.transform3D)) {
            layer.transform = layoutAttributes.transform3D;
        }
        if (layer.zPosition != layoutAttributes.zIndex) {
            layer.zPosition = layoutAttributes.zIndex;
        }
        if (layer.opacity != layoutAttributes.alpha) {
            layer.opacity = layoutAttributes.alpha;
        }
        [self applyLayoutAttributes:layoutAttributes];
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Hidden for reuse (UIKit 6.1 -[UIView _setHiddenForReuse:])

// A view in a reuse queue stays in the hierarchy but is hidden at the layer, with a flag of its own:
//  * the app's own hidden state is kept separately and restored when the view is reused;
//  * -setHidden:NO while queued does not reveal it;
//  * its -layoutSubviews is held back while queued and replayed once (setNeedsLayout) when it is shown.
// UIKit shows it again when the collection view adds it to the visible set, after the data source configured it.
- (void)pstSetHiddenForReuse:(BOOL)hidden {
    if ((BOOL)_reusableViewFlags.hiddenForReuse == hidden) return;
    CALayer *layer = self.layer;
    if (hidden) {
        _reusableViewFlags.hiddenForReuse = 1;
        if (layer.hidden) _reusableViewFlags.hiddenBeforeReuse = 1;
        else layer.hidden = YES;
    } else {
        if (!_reusableViewFlags.hiddenBeforeReuse) layer.hidden = NO;
        _reusableViewFlags.hiddenBeforeReuse = 0;
        _reusableViewFlags.hiddenForReuse = 0;
        if (_reusableViewFlags.layoutDeferredForReuse) {
            _reusableViewFlags.layoutDeferredForReuse = 0;
            [self setNeedsLayout];
        }
    }
}

- (BOOL)pstIsHiddenForReuse {
    return _reusableViewFlags.hiddenForReuse;
}

- (void)setHidden:(BOOL)hidden {
    if (_reusableViewFlags.hiddenForReuse) {
        // Record the app's state; only hiding reaches the (already hidden) layer.
        if (hidden) [super setHidden:YES];
        _reusableViewFlags.hiddenBeforeReuse = hidden;
        return;
    }
    [super setHidden:hidden];
}

- (void)layoutSublayersOfLayer:(CALayer *)layer {
    if (_reusableViewFlags.hiddenForReuse) {
        _reusableViewFlags.layoutDeferredForReuse = 1;
        return;
    }
    [super layoutSublayersOfLayer:layer];
}

- (PSTCollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(PSTCollectionViewLayoutAttributes *)layoutAttributes {
    PSTCollectionViewLayoutAttributes *preferred = [layoutAttributes copy];
    UIView *measured = self;
    if ([self isKindOfClass:[PSTCollectionViewCell class]]) measured = [(PSTCollectionViewCell *)self contentView];
    SEL fitting = NSSelectorFromString(@"systemLayoutSizeFittingSize:");
    if (![measured respondsToSelector:fitting]) return preferred;
    // Both axes at UILayoutPriorityFittingSizeLevel, as UIKit's default does: the content decides.
    // Called through the IMP: an 8-byte CGSize is returned through a hidden pointer on 32-bit ARM, which
    // objc_msgSend (no _stret) would mistake for the receiver.
    CGSize (*measure)(id, SEL, CGSize) = (CGSize (*)(id, SEL, CGSize))[measured methodForSelector:fitting];
    CGSize size = measure(measured, fitting, layoutAttributes.size);
    if (size.width > 0 && size.height > 0) preferred.size = size;
    return preferred;
}

- (void)willTransitionFromLayout:(PSTCollectionViewLayout *)oldLayout toLayout:(PSTCollectionViewLayout *)newLayout {
    _reusableViewFlags.inUpdateAnimation = YES;
}

- (void)didTransitionFromLayout:(PSTCollectionViewLayout *)oldLayout toLayout:(PSTCollectionViewLayout *)newLayout {
    _reusableViewFlags.inUpdateAnimation = NO;
}

- (BOOL)isInUpdateAnimation {
    return _reusableViewFlags.inUpdateAnimation;
}

- (void)setInUpdateAnimation:(BOOL)inUpdateAnimation {
    _reusableViewFlags.inUpdateAnimation = (unsigned int)inUpdateAnimation;
}

@end


@implementation PSTCollectionViewCell {
    UIView *_contentView;
    UIView *_backgroundView;
    UIView *_selectedBackgroundView;
    id _selectionSegueTemplate;
    id _highlightingSupport;
    struct {
        unsigned int selected : 1;
        unsigned int highlighted : 1;
        unsigned int showingMenu : 1;
        unsigned int clearSelectionWhenMenuDisappears : 1;
        unsigned int waitingForSelectionAnimationHalfwayPoint : 1;
    }_collectionCellFlags;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - NSObject

- (id)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        // Like UIKit, a new cell has no backgroundView (it is nil until the app sets one) and a
        // single subview, the contentView. A default background view was one more view to
        // resize on every size change.
        _contentView = [[UIView alloc] initWithFrame:self.bounds];
        _contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [self addSubview:_contentView];
    }
    return self;
}

- (id)initWithCoder:(NSCoder *)aDecoder {
    if ((self = [super initWithCoder:aDecoder])) {
        if (self.subviews.count > 0) {
            _contentView = [self.subviews objectAtIndex:0];
        }else {
            _contentView = [[UIView alloc] initWithFrame:self.bounds];
            _contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
            [self addSubview:_contentView];
        }

    }
    return self;
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Public

/// UIKit autoresizes each subview on every bounds change, which dominates a size change for
/// the cell's own background and content views. When the cell holds only those (plus the
/// selected background) with the default masks, set their frames directly instead. Any extra
/// subview an app added to the cell, or a changed mask, falls back to ordinary autoresizing.
- (void)pstSetBoundsSize:(CGSize)size {
    const UIViewAutoresizing kDefaultMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    NSUInteger expected = 1 + (_backgroundView ? 1 : 0) + (_selectedBackgroundView ? 1 : 0);
    BOOL stock = self.autoresizesSubviews && self.subviews.count == expected &&
        _contentView.superview == self && _contentView.autoresizingMask == kDefaultMask &&
        CGRectEqualToRect(_contentView.frame, self.bounds) &&
        (!_backgroundView || (_backgroundView.superview == self && _backgroundView.autoresizingMask == kDefaultMask && CGRectEqualToRect(_backgroundView.frame, self.bounds))) &&
        (!_selectedBackgroundView || (_selectedBackgroundView.superview == self && _selectedBackgroundView.autoresizingMask == kDefaultMask && CGRectEqualToRect(_selectedBackgroundView.frame, self.bounds)));
    CGRect bounds = (CGRect){.origin = self.bounds.origin, .size = size};
    if (!stock) { self.bounds = bounds; return; }
    self.autoresizesSubviews = NO;
    self.bounds = bounds;
    self.autoresizesSubviews = YES;
    CGRect inner = (CGRect){.origin = bounds.origin, .size = size};
    if (_backgroundView) _backgroundView.frame = inner;
    _contentView.frame = inner;
    if (_selectedBackgroundView) _selectedBackgroundView.frame = inner;
}

- (void)prepareForReuse {
    self.layoutAttributes = nil;
    self.selected = NO;
    self.highlighted = NO;
    self.accessibilityTraits = UIAccessibilityTraitNone;
}

// Selection highlights underlying contents
- (void)setSelected:(BOOL)selected {
    _collectionCellFlags.selected = (unsigned int)selected;
    self.accessibilityTraits = selected ? UIAccessibilityTraitSelected : UIAccessibilityTraitNone;
    [self pstUpdateHighlightedAppearance];
}

// Cell highlighting only highlights the cell itself
- (void)setHighlighted:(BOOL)highlighted {
    _collectionCellFlags.highlighted = (unsigned int)highlighted;
    [self pstUpdateHighlightedAppearance];
}

// A cell looks highlighted while it is touched and while it is selected.
- (void)pstUpdateHighlightedAppearance {
    BOOL highlight = _collectionCellFlags.selected || _collectionCellFlags.highlighted;
    _selectedBackgroundView.alpha = highlight ? 1.0f : 0.0f;
    [self setHighlighted:highlight forViews:self.contentView.subviews];
}

- (void)setHighlighted:(BOOL)highlighted forViews:(id)subviews {
    for (id view in subviews) {
        // Ignore the events if view wants to
        if (!((UIView *)view).isUserInteractionEnabled &&
                [view respondsToSelector:@selector(setHighlighted:)] &&
                ![view isKindOfClass:UIControl.class]) {
            [view setHighlighted:highlighted];

            [self setHighlighted:highlighted forViews:[view subviews]];
        }
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - Editing menu

// The collection view shows the menu over a cell, which is its first responder; the delegate answers for it.
- (void)pstSetShowingMenu:(BOOL)showing {
    _collectionCellFlags.showingMenu = (unsigned int)showing;
}

- (BOOL)canBecomeFirstResponder {
    return _collectionCellFlags.showingMenu || [super canBecomeFirstResponder];
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (_collectionCellFlags.showingMenu)
        return [self respondsToSelector:action] && [self.collectionView pstCanPerformAction:action forCell:self sender:sender];
    // Without a menu the actions below do not exist, unless a subclass implements them itself.
    if ((action == @selector(cut:) || action == @selector(copy:) || action == @selector(paste:)) &&
        [self methodForSelector:action] == [PSTCollectionViewCell instanceMethodForSelector:action]) return NO;
    return [super canPerformAction:action withSender:sender];
}

- (void)cut:(id)sender { [self.collectionView pstPerformAction:_cmd forCell:self sender:sender]; }
- (void)copy:(id)sender { [self.collectionView pstPerformAction:_cmd forCell:self sender:sender]; }
- (void)paste:(id)sender { [self.collectionView pstPerformAction:_cmd forCell:self sender:sender]; }

- (void)setBackgroundView:(UIView *)backgroundView {
    if (_backgroundView != backgroundView) {
        [_backgroundView removeFromSuperview];
        _backgroundView = backgroundView;
        _backgroundView.frame = self.bounds;
        _backgroundView.autoresizingMask = UIViewAutoresizingFlexibleHeight|UIViewAutoresizingFlexibleWidth;
        [self insertSubview:_backgroundView atIndex:0];
    }
}

- (void)setSelectedBackgroundView:(UIView *)selectedBackgroundView {
    if (_selectedBackgroundView != selectedBackgroundView) {
        [_selectedBackgroundView removeFromSuperview];
        _selectedBackgroundView = selectedBackgroundView;
        _selectedBackgroundView.frame = self.bounds;
        _selectedBackgroundView.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        _selectedBackgroundView.alpha = self.selected || self.highlighted ? 1.0f : 0.0f;
        if (_backgroundView) {
            [self insertSubview:_selectedBackgroundView aboveSubview:_backgroundView];
        }
        else {
            [self insertSubview:_selectedBackgroundView atIndex:0];
        }
    }
}

- (BOOL)isSelected {
    return _collectionCellFlags.selected;
}

- (BOOL)isHighlighted {
    return _collectionCellFlags.highlighted;
}

- (void)performSelectionSegue {
    /*
        Currently there's no "official" way to trigger a storyboard segue
        using UIStoryboardSegueTemplate, so we're doing it in a semi-legal way.
     */
    SEL selector = NSSelectorFromString([NSString stringWithFormat:@"per%@", @"form:"]);
    if ([self->_selectionSegueTemplate respondsToSelector:selector]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        [self->_selectionSegueTemplate performSelector:selector withObject:self];
#pragma clang diagnostic pop
    }
}

///////////////////////////////////////////////////////////////////////////////////////////
#pragma mark - PSTCollection/UICollection interoperability

#ifdef kPSUIInteroperabilityEnabled
#import <objc/runtime.h>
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
            inv.selector = cleanedSelector;
            [inv invokeWithTarget:self];
        }
    }else {
        [super forwardInvocation:inv];
    }
}
#endif

@end
