//go:build unix

package wiring

import (
	"syscall"
	"time"
)

// processCPU returns user+system CPU time consumed by this process (all
// threads), so a benchmark sees the cost of goroutines it wakes.
func processCPU() time.Duration {
	var ru syscall.Rusage
	if err := syscall.Getrusage(syscall.RUSAGE_SELF, &ru); err != nil {
		return 0
	}
	return time.Duration(ru.Utime.Nano() + ru.Stime.Nano())
}
