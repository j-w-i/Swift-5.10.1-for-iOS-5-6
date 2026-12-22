// RUN: %empty-directory(%t)
// RUN: split-file %s %t
// RUN: %target-swift-emit-silgen -module-name main -import-objc-header %t/header.h %t/main.swift | %FileCheck %s
// RUN: %target-swift-emit-ir -module-name main -import-objc-header %t/header.h %t/main.swift -o /dev/null
//
// A C function declared in a header and defined here with @_cdecl. A call through the imported declaration must
// reference the definition, also when its Swift types differ from the header's (as BOOL's do on arm64), and wherever
// the definition stands: stock Swift 5.10 crashes in SILGen or IRGen when the types differ, and also when they are
// the same but the call comes first.

// CHECK-LABEL: sil [ossa] @$s4main6calleryyF
// CHECK: [[DIFFERENT:%.*]] = function_ref @legacy_different : $@convention(c) (UInt32) -> UInt32
// CHECK: unchecked_bitwise_cast [[DIFFERENT]] : $@convention(c) (UInt32) -> UInt32 to $@convention(c) (Int32) -> Int32
// CHECK: [[SAME:%.*]] = function_ref @legacy_same : $@convention(c) (Int32) -> Int32
// CHECK-NOT: unchecked_bitwise_cast [[SAME]]
// CHECK: } // end sil function '$s4main6calleryyF'

//--- main.swift
public func caller() {
  _ = legacy_different(1)
  _ = legacy_same(1)
}
@_cdecl("legacy_different") public func different(_ x: UInt32) -> UInt32 { x }
@_cdecl("legacy_same") public func same(_ x: Int32) -> Int32 { x }
public func laterCaller() {
  _ = legacy_different(2)
  _ = legacy_same(2)
}
//--- header.h
int legacy_different(int x);
int legacy_same(int x);
