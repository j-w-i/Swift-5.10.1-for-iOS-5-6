// Authored for the legacy iOS 5 toolchain; not part of the upstream backport.
//
// The iOS 11 string, NSValue and NSCoder forms of NSDirectionalEdgeInsets. A
// directional inset has the same four numbers in the same order as UIEdgeInsets
// (top, leading/left, bottom, trailing/right), so the iOS 2 functions do the work.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "IBPNSDirectionalEdgeInsets.h"

IBPNSDirectionalEdgeInsets IBPNSDirectionalEdgeInsetsFromString(NSString *string) {
    UIEdgeInsets insets = UIEdgeInsetsFromString(string);
    return IBPNSDirectionalEdgeInsetsMake(insets.top, insets.left, insets.bottom, insets.right);
}

/// Holds the implementations; +load adds them where UIKit has none.
@interface IBPDirectionalEdgeInsetsMethods : NSObject
@end

@implementation IBPDirectionalEdgeInsetsMethods

// The SDK's struct, not the prefixed one: its name is part of the value's objCType.
+ (NSValue *)valueWithDirectionalEdgeInsets:(NSDirectionalEdgeInsets)insets {
    return [NSValue valueWithBytes:&insets objCType:@encode(NSDirectionalEdgeInsets)];
}

- (NSDirectionalEdgeInsets)directionalEdgeInsetsValue {
    NSDirectionalEdgeInsets insets = {0, 0, 0, 0};
    [(NSValue *)self getValue:&insets];
    return insets;
}

- (void)encodeDirectionalEdgeInsets:(NSDirectionalEdgeInsets)insets forKey:(NSString *)key {
    [(NSCoder *)self encodeUIEdgeInsets:UIEdgeInsetsMake(insets.top, insets.leading, insets.bottom, insets.trailing) forKey:key];
}

- (NSDirectionalEdgeInsets)decodeDirectionalEdgeInsetsForKey:(NSString *)key {
    UIEdgeInsets insets = [(NSCoder *)self decodeUIEdgeInsetsForKey:key];
    return (NSDirectionalEdgeInsets){insets.top, insets.left, insets.bottom, insets.right};
}

static void IBPAddMissingMethod(Class target, Class source, SEL selector) {
    if (class_getInstanceMethod(target, selector)) return;
    Method method = class_getInstanceMethod(source, selector);
    class_addMethod(target, selector, method_getImplementation(method), method_getTypeEncoding(method));
}

+ (void)load {
    IBPAddMissingMethod(object_getClass([NSValue class]), object_getClass(self), @selector(valueWithDirectionalEdgeInsets:));
    IBPAddMissingMethod([NSValue class], self, @selector(directionalEdgeInsetsValue));
    IBPAddMissingMethod([NSCoder class], self, @selector(encodeDirectionalEdgeInsets:forKey:));
    IBPAddMissingMethod([NSCoder class], self, @selector(decodeDirectionalEdgeInsetsForKey:));
}

@end
