// REQUIRES: objc_interop
// REQUIRES: CODEGENERATOR=ARM
// RUN: %empty-directory(%t)
// RUN: split-file %s %t
//
// The legacy backports rename UIKit protocols with objc_runtime_name, so that
// mode imports a protocol under its runtime name. Everything else keeps the
// stock behaviour of using the protocol's declared name.
// RUN: %swift %t/client.swift -emit-ir -parse-stdlib -disable-legacy-type-info -sdk %t -I %t -target armv7-apple-ios7.0 -module-cache-path %t/cache -o - | %FileCheck %s --check-prefix=STOCK
// RUN: %swift %t/client.swift -emit-ir -parse-stdlib -disable-legacy-type-info -sdk %t -resource-dir %t/resource -I %t -target armv7-apple-ios7.0 -enable-legacy-ios5-runtime -module-cache-path %t/cache -o - | %FileCheck %s --check-prefix=LEGACY
// STOCK: c"Renamed\00"
// STOCK-NOT: c"RuntimeRenamed\00"
// LEGACY: c"RuntimeRenamed\00"
//
//--- client.swift
import Protocols
public class Conforming : Root, Renamed {}
//--- module.modulemap
module Protocols { header "Protocols.h" }
//--- Protocols.h
__attribute__((objc_root_class)) @interface Root @end
__attribute__((objc_runtime_name("RuntimeRenamed"))) @protocol Renamed @end
