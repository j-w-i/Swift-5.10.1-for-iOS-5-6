// Authored for the legacy iOS 5 toolchain; not part of the upstream backport.
#import "IBPCompositionalVisibleItem.h"

@implementation IBPCompositionalVisibleItem {
    UICollectionViewLayoutAttributes *_attributes;
    NSString *_name;
}

- (instancetype)initWithAttributes:(UICollectionViewLayoutAttributes *)attributes name:(NSString *)name {
    self = [super init];
    if (self) {
        _attributes = attributes;
        _name = [name copy] ?: @"";
    }
    return self;
}

- (CGFloat)alpha { return _attributes.alpha; }
- (void)setAlpha:(CGFloat)alpha { _attributes.alpha = alpha; }
- (NSInteger)zIndex { return _attributes.zIndex; }
- (void)setZIndex:(NSInteger)zIndex { _attributes.zIndex = zIndex; }
- (BOOL)isHidden { return _attributes.isHidden; }
- (void)setHidden:(BOOL)hidden { _attributes.hidden = hidden; }
- (CGPoint)center { return _attributes.center; }
- (void)setCenter:(CGPoint)center { _attributes.center = center; }
- (CGAffineTransform)transform { return _attributes.transform; }
- (void)setTransform:(CGAffineTransform)transform { _attributes.transform = transform; }
- (CATransform3D)transform3D { return _attributes.transform3D; }
- (void)setTransform3D:(CATransform3D)transform3D { _attributes.transform3D = transform3D; }

- (NSString *)name { return _name; }
- (NSIndexPath *)indexPath { return _attributes.indexPath; }
- (CGRect)frame { return _attributes.frame; }
- (CGRect)bounds { return (CGRect){CGPointZero, _attributes.size}; }
- (UICollectionElementCategory)representedElementCategory { return _attributes.representedElementCategory; }
- (NSString *)representedElementKind { return _attributes.representedElementKind; }

@end
