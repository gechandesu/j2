module j2

// Deep template recursion can exhaust the native stack before the
// recursion limit is reached (frames are large with unoptimized C
// compilers), so recursion points also check the remaining stack space.
const stack_guard_min_depth = 32
const stack_guard_reserve = u64(512 * 1024)

$if linux {
	#include "@DIR/stack_guard.h"
}

struct C.pthread_attr_t {}

fn C.pthread_getattr_np(thread uint, attr &C.pthread_attr_t) int
fn C.pthread_attr_getstack(attr &C.pthread_attr_t, addr &voidptr, size &uint) int
fn C.pthread_attr_destroy(attr &C.pthread_attr_t) int

fn C.__builtin_frame_address(level u32) voidptr

@[noinline]
fn current_stack_address() u64 {
	return u64(C.__builtin_frame_address(0))
}

fn (mut s State) stack_exhausted() bool {
	if s.depth < stack_guard_min_depth {
		return false
	}
	$if linux {
		if !s.stack_probed {
			s.stack_probed = true
			attr := C.pthread_attr_t{}
			if C.pthread_getattr_np(C.pthread_self(), &attr) == 0 {
				mut addr := unsafe { nil }
				mut size := uint(0)
				if C.pthread_attr_getstack(&attr, &addr, &size) == 0 {
					s.stack_low = u64(addr)
				}
				C.pthread_attr_destroy(&attr)
			}
		}
		if s.stack_low == 0 {
			return false
		}
		sp := current_stack_address()
		return sp < s.stack_low + stack_guard_reserve
	} $else {
		return false
	}
}
