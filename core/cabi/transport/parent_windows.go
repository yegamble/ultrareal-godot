//go:build windows

package transport

import (
	"context"
	"os"
	"time"
)

// watchParent calls gone once pid no longer exists and returns when ctx ends
// or after calling gone. On Windows it waits on the process handle instead of
// polling (os.Process.Wait works for non-child processes there); every is unused.
// If ctx ends first, the waiting goroutine stays parked until the parent exits;
// that is bounded by the lifetime of this (child) process, which is exiting anyway.
func watchParent(ctx context.Context, pid int, _ time.Duration, gone func()) {
	p, err := os.FindProcess(pid)
	if err != nil {
		gone()
		return
	}
	exited := make(chan struct{})
	go func() {
		_, _ = p.Wait()
		close(exited)
	}()
	select {
	case <-exited:
		gone()
	case <-ctx.Done():
	}
}
