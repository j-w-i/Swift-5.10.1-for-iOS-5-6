// REQUIRES: objc_interop
// REQUIRES: CODEGENERATOR=ARM
// RUN: %empty-directory(%t)
// RUN: split-file %s %t
// RUN: mkdir -p %t/resource/legacy-collection/Headers
// RUN: touch %t/resource/legacy-collection/Headers/UIKitLegacyCollection.h
//
// The backports lower NSTextContainer and NSTextAlignment to iOS 5. Members
// that the SDK annotates only through the type, and that the backports do not
// implement, keep the iOS version they need.
// RUN: %swift %t/allowed.swift -typecheck -parse-stdlib -sdk %t/sdk -resource-dir %t/resource -target armv7-apple-ios5.0 -enable-legacy-ios5-runtime -module-cache-path %t/cache
// RUN: not %swift %t/newer.swift -typecheck -parse-stdlib -sdk %t/sdk -resource-dir %t/resource -target armv7-apple-ios5.0 -enable-legacy-ios5-runtime -module-cache-path %t/cache 2>&1 | %FileCheck %s
// RUN: %swift %t/newer.swift -typecheck -parse-stdlib -sdk %t/sdk -resource-dir %t/resource -target armv7-apple-ios7.0 -enable-legacy-ios5-runtime -module-cache-path %t/cache
// CHECK-DAG: 'lineFragmentPadding' is only available in iOS 7.0 or newer
// CHECK-DAG: 'layoutManager' is only available in iOS 7.0 or newer
//
//--- allowed.swift
import UIKit
func size(_ container: NSTextContainer) -> SDKObject { container.size }
@available(iOS 7.0, *)
func padding(_ container: NSTextContainer) -> SDKObject { container.lineFragmentPadding }
//--- newer.swift
import UIKit
func padding(_ container: NSTextContainer) -> SDKObject { container.lineFragmentPadding }
func manager(_ container: NSTextContainer) -> SDKObject { container.layoutManager }
//--- sdk/System/Library/Frameworks/UIKit.framework/Modules/module.modulemap
framework module UIKit { umbrella header "UIKit.h" export * }
//--- sdk/System/Library/Frameworks/UIKit.framework/Headers/UIKit.h
#define AV(v) __attribute__((availability(ios,introduced=v)))
__attribute__((objc_root_class)) @interface SDKObject @end
AV(7.0) @interface NSTextContainer : SDKObject
@property (nonatomic, readonly) SDKObject * _Nonnull size AV(7.0);
@property (nonatomic, readonly) SDKObject * _Nonnull lineFragmentPadding;
@property (nonatomic, readonly) SDKObject * _Nonnull layoutManager;
@end
