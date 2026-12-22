// UIActivityViewController: instance layout, completion handlers and excluded types.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "check.h"

@interface NSObject (Activity)
- (id)initWithActivityItems:(NSArray *)items applicationActivities:(NSArray *)activities;
- (void)setCompletionHandler:(id)block; - (id)completionHandler;
- (void)setCompletionWithItemsHandler:(id)block; - (void)setExcludedActivityTypes:(NSArray *)types;
- (void)actionSheet:(id)sheet clickedButtonAtIndex:(NSInteger)index;
@end
int main(void) { @autoreleasepool {
    Class C = NSClassFromString(@"UIActivityViewController");
    Class implementation = class_getSuperclass(C) == [UIViewController class] ? NSClassFromString(@"UICLegacyActivityViewController") : C;
    CHECK(class_getInstanceSize(C) >= class_getInstanceSize(implementation), "instances are too small for the implementation's variables: %zu < %zu",
          class_getInstanceSize(C), class_getInstanceSize(implementation));
    if (failures) FINISH("activity controller");
    UIViewController *c = [[C alloc] initWithActivityItems:[NSArray arrayWithObject:@"hi"] applicationActivities:nil];
    __block NSString *type = @"none"; __block int done = -1;
    [c setCompletionHandler:^(NSString *t, BOOL completed) { type = t; done = completed; }];
    [c viewDidAppear:NO];
    CHECK([UICHostShownSheet.titles isEqual:([NSArray arrayWithObjects:@"Cancel", @"Copy", nil])]);
    [c actionSheet:UICHostShownSheet clickedButtonAtIndex:1];
    CHECK(done == 1 && [type isEqualToString:@"com.apple.UIKit.activity.CopyToPasteboard"] && [c completionHandler] == nil);
    CHECK([[UIPasteboard generalPasteboard].string isEqualToString:@"hi"]);

    c = [[C alloc] initWithActivityItems:[NSArray arrayWithObjects:@"hi", [UIImage new], nil] applicationActivities:nil];
    [c setExcludedActivityTypes:[NSArray arrayWithObject:@"com.apple.UIKit.activity.CopyToPasteboard"]];
    [c setCompletionWithItemsHandler:^(NSString *t, BOOL completed, NSArray *items, NSError *error) { type = t; done = completed; }];
    [c viewDidAppear:NO];
    CHECK([UICHostShownSheet.titles isEqual:([NSArray arrayWithObjects:@"Cancel", @"Save Image", nil])]);
    [c actionSheet:UICHostShownSheet clickedButtonAtIndex:0];
    CHECK(done == 0 && type == nil);
    FINISH("activity controller");
} }
