// Author-owned source-build compatibility. See THIRD-PARTY-NOTICES.md.
#pragma once
#import <UIKit/UIKit.h>
NSDictionary *UICDictionaryOfVariableBindings(NSString *names, id firstValue, ...);
// UIKit's function backing this macro was introduced in iOS 6. Avoid an absent
// native C-symbol reference even though the equivalent dictionary is safe on 5.
#undef NSDictionaryOfVariableBindings
#define NSDictionaryOfVariableBindings(...) UICDictionaryOfVariableBindings(@"" # __VA_ARGS__, __VA_ARGS__, nil)
// Brackets code that uses an API newer than the deployment target in a way the compiler cannot check: an enum
// constant, which is compiled in, or a class or method that is known to exist there. Each use says which.
#define UIC_CHECKED_AVAILABILITY_BEGIN _Pragma("clang diagnostic push") \
    _Pragma("clang diagnostic ignored \"-Wunguarded-availability\"") \
    _Pragma("clang diagnostic ignored \"-Wunguarded-availability-new\"")
#define UIC_CHECKED_AVAILABILITY_END _Pragma("clang diagnostic pop")
