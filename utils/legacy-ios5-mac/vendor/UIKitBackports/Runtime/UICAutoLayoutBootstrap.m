//
//  UICAutoLayoutBootstrap.m
//  UIKitBackports runtime
//
//  First-use installation of the Swift Auto Layout engine.
//
//  The Swift half of the bridge is deliberately NOT installed from a dyld image initializer and NOT from
//  anything UIKit runs during application startup. On the legacy runtime, Swift-level work (bridging, dynamic
//  casts, stdlib thunks) is only safe once the application is fully up. Installation is therefore triggered
//  by the first real Auto Layout use, which is app code by definition.
//
//  Most uses go through a Swift shim or a constraint factory that installs the engine. The UIView methods the
//  compiler imports directly do not: `label.setContentHuggingPriority(...)` or a custom view's
//  `invalidateIntrinsicContentSize()` may well be the app's first one, and on iOS 5 UIView has no such method
//  yet. Those messages reach the forwarding path below, which installs the engine and sends them again. It
//  costs nothing otherwise: forwarding only runs for a message that would have raised.
//
//  Loading a nib is deliberately not a trigger. UIKit loads the main storyboard before the application is up, and
//  every nib-based app would then carry the engine's layout hooks whether it uses constraints or not. A nib that
//  contains constraints therefore needs the engine to be in use already when it is loaded.
//

#import "UIKitBackports.h"
#import <objc/runtime.h>

void UICEnsureSwiftBridge(void) {
    static int installed;
    if (__sync_bool_compare_and_swap(&installed, 0, 1)) UICLegacyInitializeAutoLayout();
}

/// The iOS 6-8 UIView methods the engine adds on iOS 5.
static BOOL UICIsEngineSelector(SEL selector) {
    static const char *const names[] = {
        "intrinsicContentSize", "invalidateIntrinsicContentSize",
        "contentHuggingPriorityForAxis:", "setContentHuggingPriority:forAxis:",
        "contentCompressionResistancePriorityForAxis:", "setContentCompressionResistancePriority:forAxis:",
        "systemLayoutSizeFittingSize:", "systemLayoutSizeFittingSize:withHorizontalFittingPriority:verticalFittingPriority:",
        "translatesAutoresizingMaskIntoConstraints", "setTranslatesAutoresizingMaskIntoConstraints:",
        "constraints", "addConstraint:", "addConstraints:", "removeConstraint:", "removeConstraints:",
        "setNeedsUpdateConstraints", "updateConstraintsIfNeeded", "updateConstraints",
    };
    for (size_t i = 0; i < sizeof names / sizeof names[0]; i++)
        if (sel_isEqual(selector, sel_registerName(names[i]))) return YES;
    return NO;
}

static NSMethodSignature *(*UICOriginalMethodSignature)(id, SEL, SEL);
static void (*UICOriginalForwardInvocation)(id, SEL, NSInvocation *);

static NSMethodSignature *UICMethodSignatureForSelector(id self, SEL _cmd, SEL selector) {
    NSMethodSignature *signature = UICOriginalMethodSignature(self, _cmd, selector);
    if (signature || !UICIsEngineSelector(selector)) return signature;
    UICEnsureSwiftBridge();
    return UICOriginalMethodSignature(self, _cmd, selector);
}
static void UICForwardInvocation(id self, SEL _cmd, NSInvocation *invocation) {
    SEL selector = invocation.selector;
    if (UICIsEngineSelector(selector)) {
        // Not done yet when the message went to super: the subclass's own override supplied the signature.
        UICEnsureSwiftBridge();
        // Sending such a message again runs the override a second time; its call to super then finds UIView's
        // method. Without one there it would come back here for ever.
        if (class_getInstanceMethod([UIView class], selector)) { [invocation invokeWithTarget:self]; return; }
    }
    UICOriginalForwardInvocation(self, _cmd, invocation);
}

void UICInstallAutoLayoutBootstrap(void) {
    Class view = objc_getClass("UIView");
    if (class_getInstanceMethod(object_getClass(view), sel_registerName("requiresConstraintBasedLayout"))) return;  // iOS 6+
    Method signature = class_getInstanceMethod(view, @selector(methodSignatureForSelector:));
    Method forward = class_getInstanceMethod(view, @selector(forwardInvocation:));
    if (!signature || !forward) return;
    // Both are NSObject's methods: override them on UIView only, and set the originals before they can be called.
    UICOriginalMethodSignature = (void *)method_getImplementation(signature);
    UICOriginalForwardInvocation = (void *)method_getImplementation(forward);
    class_addMethod(view, @selector(methodSignatureForSelector:), (IMP)UICMethodSignatureForSelector, method_getTypeEncoding(signature));
    class_addMethod(view, @selector(forwardInvocation:), (IMP)UICForwardInvocation, method_getTypeEncoding(forward));
}
