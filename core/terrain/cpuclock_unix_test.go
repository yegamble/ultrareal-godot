//go:build unix

package terrain

import (
	"syscall"
	"time"
)

// processCPU returns user+system CPU time consumed by this process.
// Benchmarks report CPU time per op next to wall time because the shared dev
// machine is often heavily loaded, which inflates wall time but not CPU time.
func processCPU() time.Duration {
	var ru syscall.Rusage
	if err := syscall.Getrusage(syscall.RUSAGE_SELF, &ru); err != nil {
		return 0
	}
	return time.Duration(ru.Utime.Nano() + ru.Stime.Nano())
}
