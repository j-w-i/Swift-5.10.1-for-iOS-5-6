// Test stand-in for Swift 5.1's DispatchOverlayShims.h, which the pipeline takes from a Swift 5.1.5 checkout.
// Only ../run-tests.sh and ../check-interface.sh use it.
#ifdef __APPLE__
#include <cdispatch/dispatch.h>
#else
#include <dispatch/dispatch.h>
#include <sys/syscall.h>
#include <unistd.h>
#endif
#include <stdint.h>
#define SHIM static inline __attribute__((__unused__))
#define NOESCAPE __attribute__((__noescape__))
#pragma clang assume_nonnull begin
SHIM dispatch_queue_attr_t _Nullable _swift_dispatch_queue_concurrent(void) { return DISPATCH_QUEUE_CONCURRENT; }
SHIM dispatch_queue_t _swift_dispatch_get_main_queue(void) { return dispatch_get_main_queue(); }
SHIM dispatch_data_t _swift_dispatch_data_empty(void) { return dispatch_data_empty; }
SHIM dispatch_block_t _swift_dispatch_data_destructor_default(void) { return DISPATCH_DATA_DESTRUCTOR_DEFAULT; }
SHIM dispatch_block_t _swift_dispatch_data_destructor_free(void) { return _dispatch_data_destructor_free; }
SHIM void _swift_dispatch_retain(dispatch_object_t object) { dispatch_retain(object); }
SHIM void _swift_dispatch_release(dispatch_object_t object) { dispatch_release(object); }
#define SOURCE_TYPE(t) SHIM dispatch_source_type_t _swift_dispatch_source_type_##t(void) { return DISPATCH_SOURCE_TYPE_##t; }
SOURCE_TYPE(DATA_ADD) SOURCE_TYPE(DATA_OR) SOURCE_TYPE(DATA_REPLACE)
SOURCE_TYPE(READ) SOURCE_TYPE(SIGNAL) SOURCE_TYPE(TIMER) SOURCE_TYPE(WRITE)
SHIM void _swift_dispatch_apply_current(size_t iterations, void NOESCAPE (^block)(intptr_t)) {
  dispatch_apply(iterations, (dispatch_queue_t _Nonnull)0, ^(size_t i) { block((intptr_t)i); });
}
#ifdef __APPLE__
SOURCE_TYPE(MACH_SEND) SOURCE_TYPE(MACH_RECV) SOURCE_TYPE(MEMORYPRESSURE) SOURCE_TYPE(PROC) SOURCE_TYPE(VNODE)
#else
// In overlays/Dispatch/CDispatch, but not in the toolchain's headers.
void dispatch_async_and_wait(dispatch_queue_t queue, dispatch_block_t NOESCAPE block);
SHIM int is_main_thread(void) { return getpid() == (pid_t)syscall(SYS_gettid); }
#endif
#pragma clang assume_nonnull end
