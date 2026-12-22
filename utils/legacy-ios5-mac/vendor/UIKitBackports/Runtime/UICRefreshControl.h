// UIRefreshControl (iOS 6) for the legacy runtime. The compiler binds the public class name to this one
// while the deployment target is below iOS 6.
#pragma once
#import <UIKit/UIKit.h>

@interface UICRefreshControl : UIControl
@property(nonatomic, readonly, getter=isRefreshing) BOOL refreshing;
@property(nonatomic, strong) NSAttributedString *attributedTitle;
@property(nonatomic, strong) UIColor *tintColor;
- (void)beginRefreshing;
- (void)endRefreshing;
@end

/// Adds -refreshControl to UIScrollView (native from iOS 10) and UITableViewController (iOS 6) where absent.
void UICInstallRefreshControl(void);
