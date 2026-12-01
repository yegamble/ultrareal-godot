//go:build !unix

package veg

import "time"

func processCPU() time.Duration { return 0 }
