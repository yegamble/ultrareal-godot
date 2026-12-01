/*
 * Ultrareal core native ABI (docs/PROTOCOL.md, "Native ABI (C)").
 *
 * Implemented by the Go core (core/cabi, built with -buildmode=c-archive) and
 * linked into the GDExtension bridge. Frames are the exact bytes of the wire
 * protocol, including the u32 length prefix.
 *
 * Ownership: the caller owns every buffer it passes; the core copies input
 * before ur_send returns, writes output only into the caller's buffer during
 * ur_poll, never retains caller memory and never hands out Go memory.
 * Threading: all functions are thread-safe; ur_send calls are serialized
 * internally. None of them blocks on the client (no deadlock when the thread
 * that sends is also the thread that polls).
 */
#ifndef ULTRAREAL_CORE_H
#define ULTRAREAL_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int32_t  ur_init(void);                               /* 0 = ok, 1 = already initialized */
void     ur_send(const uint8_t *frame, uint32_t len); /* one whole frame incl. u32 len prefix; copied */
uint32_t ur_poll(uint8_t *dst, uint32_t cap);         /* copies as many whole pending frames as fit; bytes written (0 = none) */
uint32_t ur_pending(void);                            /* size in bytes of the next pending frame, 0 if none */
void     ur_shutdown(void);                           /* stops the engine; ur_init may be called again */

#ifdef __cplusplus
}
#endif

#endif /* ULTRAREAL_CORE_H */
