# Tool selection for the host suites; source it, do not run it.
#   host_prepare DIR      call once with an existing work directory before host_swiftc
#   host_swiftc ARGS...   swiftc for this machine (xcrun on macOS, $SWIFTC or PATH elsewhere)
#   host_clang ARGS...    $HOST_CLANG, or clang from PATH
#   host_run DIR PROG...  run PROG with the shared libraries in DIR visible to the loader
#   HOST_DYLIB            shared library suffix
#   HOST_TMP              parent of the suites' work directories
if [ "$(uname -s)" = Darwin ]; then
  HOST_DYLIB=dylib
  HOST_TMP=/tmp
  host_prepare() { :; }
  host_swiftc() { /usr/bin/xcrun swiftc "$@"; }
  host_clang() { "${HOST_CLANG:-clang}" "$@"; }
  host_run() { local libraries=$1; shift; DYLD_LIBRARY_PATH="$libraries" "$@"; }
else
  HOST_DYLIB=so
  HOST_TMP=${TMPDIR:-/tmp}
  # There is no CoreGraphics here; corelibs Foundation declares its geometry types.
  host_prepare() {
    HOST_MODULES=$1/host-modules
    mkdir -p "$HOST_MODULES"
    echo '@_exported import Foundation' > "$HOST_MODULES/CoreGraphics.swift"
    "${SWIFTC:-swiftc}" -emit-module -parse-as-library -module-name CoreGraphics "$HOST_MODULES/CoreGraphics.swift" \
      -emit-module-path "$HOST_MODULES/CoreGraphics.swiftmodule"
  }
  host_swiftc() { "${SWIFTC:-swiftc}" -I "$HOST_MODULES" "$@"; }
  host_clang() { "${HOST_CLANG:-clang}" -fPIC "$@"; }   # objects are linked into a shared library
  host_run() { local libraries=$1; shift; LD_LIBRARY_PATH="$libraries${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$@"; }
fi
