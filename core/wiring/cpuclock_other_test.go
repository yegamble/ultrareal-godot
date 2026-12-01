//go:build !unix

package wiring

import "time"

func processCPU() time.Duration { return 0 }
