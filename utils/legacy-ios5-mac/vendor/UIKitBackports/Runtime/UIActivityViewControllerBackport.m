//
//  UIActivityViewControllerBackport.m
//  UIKitBackports runtime
//
//  Genuine `UIActivityViewController` (UIKit 6) for the legacy runtime. iOS 5 has
//  no activity-service framework, so the controller presents the sharing actions
//  that iOS 5 itself provides — save an image to the photo library, copy items to
//  the pasteboard, and open a URL in Safari. It is the same class name and the
//  same public initializer; it is not Apple's iOS 6+ sheet, which has no iOS 5
//  implementation (no extensions, no AirDrop, no activity services).
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

typedef void (^UICActivityCompletion)(NSString *activityType, BOOL completed);
typedef void (^UICActivityItemsCompletion)(NSString *activityType, BOOL completed, NSArray *returnedItems, NSError *error);

// UIActivityTypeSaveToCameraRoll and UIActivityTypeCopyToPasteboard; the symbols are iOS 6.
static NSString *const UICActivitySaveImage = @"com.apple.UIKit.activity.SaveToCameraRoll";
static NSString *const UICActivityCopy = @"com.apple.UIKit.activity.CopyToPasteboard";

@interface UICLegacyActivityViewController : UIViewController <UIActionSheetDelegate>
@property(nonatomic, copy) UICActivityCompletion completionHandler;
@property(nonatomic, copy) UICActivityItemsCompletion completionWithItemsHandler;
@property(nonatomic, copy) NSArray *excludedActivityTypes;
- (instancetype)initWithActivityItems:(NSArray *)activityItems applicationActivities:(NSArray *)activities;
@end

@implementation UICLegacyActivityViewController {
    NSArray *_items;
    UIActionSheet *_sheet;
}

- (instancetype)initWithActivityItems:(NSArray *)activityItems applicationActivities:(NSArray *)activities {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        // Custom application activities belong to the iOS 6 activity framework;
        // they cannot be run here, so the sheet only offers system actions.
        _items = [activityItems copy] ?: @[];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_sheet) return;
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:nil
                                                     delegate:self
                                            cancelButtonTitle:@"Cancel"
                                       destructiveButtonTitle:nil
                                            otherButtonTitles:nil];
    BOOL hasImage = NO, hasURL = NO, hasText = NO;
    for (id item in _items) {
        if ([item isKindOfClass:[UIImage class]]) hasImage = YES;
        else if ([item isKindOfClass:[NSURL class]]) hasURL = YES;
        else if ([item isKindOfClass:[NSString class]]) hasText = YES;
    }
    if (hasImage && ![_excludedActivityTypes containsObject:UICActivitySaveImage]) [sheet addButtonWithTitle:@"Save Image"];
    if ((hasImage || hasText || hasURL) && ![_excludedActivityTypes containsObject:UICActivityCopy]) [sheet addButtonWithTitle:@"Copy"];
    if (hasURL) [sheet addButtonWithTitle:@"Open in Safari"];
    if (sheet.numberOfButtons <= 1) {
        // Nothing this system can do with the items; dismiss immediately.
        [self finishWithActivity:nil completed:NO];
        return;
    }
    _sheet = sheet;
    [sheet showInView:self.view];
}

- (void)finishWithActivity:(NSString *)activityType completed:(BOOL)completed {
    _sheet = nil;
    UICActivityCompletion handler = _completionHandler;
    UICActivityItemsCompletion itemsHandler = _completionWithItemsHandler;
    // UIKit clears both once the controller is done.
    _completionHandler = nil;
    _completionWithItemsHandler = nil;
    [self dismissViewControllerAnimated:YES completion:^{
        if (itemsHandler) itemsHandler(activityType, completed, nil, nil);
        else if (handler) handler(activityType, completed);
    }];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)index {
    NSString *title = [sheet buttonTitleAtIndex:index], *activityType = nil;
    BOOL completed = YES;
    if ([title isEqualToString:@"Save Image"]) {
        activityType = UICActivitySaveImage;
        for (id item in _items)
            if ([item isKindOfClass:[UIImage class]])
                UIImageWriteToSavedPhotosAlbum(item, nil, NULL, NULL);
    } else if ([title isEqualToString:@"Copy"]) {
        activityType = UICActivityCopy;
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        NSMutableArray *copied = [NSMutableArray array];
        for (id item in _items) {
            if ([item isKindOfClass:[UIImage class]]) pasteboard.image = item;
            else if ([item isKindOfClass:[NSURL class]]) [copied addObject:[(NSURL *)item absoluteString]];
            else if ([item isKindOfClass:[NSString class]]) [copied addObject:item];
        }
        if (copied.count) pasteboard.string = [copied componentsJoinedByString:@"\n"];
    } else if ([title isEqualToString:@"Open in Safari"]) {
        // No activity type of UIKit's stands for this one, so none is reported.
        for (id item in _items)
            if ([item isKindOfClass:[NSURL class]]) { [[UIApplication sharedApplication] openURL:item]; break; }
    } else {
        completed = NO;     // Cancel
    }
    [self finishWithActivity:activityType completed:completed];
}

- (void)actionSheetCancel:(UIActionSheet *)sheet {
    [self finishWithActivity:nil completed:NO];
}

@end

__attribute__((constructor)) static void UICInstallActivityViewController(void) {
    @autoreleasepool {
        // Real UIKit always wins: register only when the class is absent. The public class is a subclass of the
        // implementation, so it has that class's instance variables; copied methods alone would write past the
        // end of its instances.
        if (objc_getClass("UIActivityViewController")) return;
        Class created = objc_allocateClassPair([UICLegacyActivityViewController class], "UIActivityViewController", 0);
        if (created) objc_registerClassPair(created);
    }
}
