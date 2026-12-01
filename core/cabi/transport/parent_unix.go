//go:build unix

package transport

import (
	"context"
	"errors"
	"syscall"
	"time"
)

// watchParent calls gone once pid no longer exists, polling every interval,
// and returns when ctx ends or after calling gone.
func watchParent(ctx context.Context, pid int, every time.Duration, gone func()) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		// Signal 0 performs the existence check only. EPERM still means alive.
		if err := syscall.Kill(pid, 0); errors.Is(err, syscall.ESRCH) {
			gone()
			return
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}
