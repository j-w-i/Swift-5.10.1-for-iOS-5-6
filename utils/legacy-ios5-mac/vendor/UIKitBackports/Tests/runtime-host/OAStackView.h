// The runtime files under test do not use the stack view; UIKitBackports.h only names it.
#import <UIKit/UIKit.h>
@interface OAStackView : UIView
- (instancetype)initWithArrangedSubviews:(NSArray *)views; - (instancetype)initWithCoder:(NSCoder *)coder;
@end
