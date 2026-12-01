// Command cabi is built with -buildmode=c-archive (or c-shared) and exports
// the native C ABI of docs/PROTOCOL.md ("Native ABI (C)") for the GDExtension
// bridge in bridge/. The stable C declarations live in
// bridge/include/ultrareal_core.h; the cgo-generated header is not used.
//
// Ownership: every buffer passed in is owned by the caller and copied before
// ur_send returns; ur_poll writes into the caller's buffer. No Go pointer is
// ever handed to C and no C pointer is retained by Go.
package main

/*
#include <stdint.h>
*/
import "C"

import (
	"unsafe"

	"ultrareal/core/cabi/transport"
)

// native is the one process-wide transport instance behind the C ABI.
var native host

//export ur_init
func ur_init() C.int32_t { return C.int32_t(native.init()) }

//export ur_send
func ur_send(frame *C.uint8_t, n C.uint32_t) {
	if frame == nil || n < transport.HeaderSize || n > transport.MaxFrame {
		native.badFrames.Add(1)
		return
	}
	// No copy here: the engine copies the frame into a pooled buffer before
	// send returns, so caller memory is never retained (and the steady state
	// does not allocate).
	native.send(unsafe.Slice((*byte)(unsafe.Pointer(frame)), int(n)))
}

//export ur_poll
func ur_poll(dst *C.uint8_t, capacity C.uint32_t) C.uint32_t {
	if dst == nil || capacity == 0 {
		return 0
	}
	return C.uint32_t(native.poll(unsafe.Slice((*byte)(unsafe.Pointer(dst)), int(capacity))))
}

//export ur_pending
func ur_pending() C.uint32_t { return C.uint32_t(native.pending()) }

//export ur_shutdown
func ur_shutdown() { native.shutdown() }
