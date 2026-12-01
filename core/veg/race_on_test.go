//go:build race

package veg

// raceEnabled reports whether tests run under the race detector, which
// slows numeric code ~50x; heavy tests shrink their workload accordingly.
const raceEnabled = true
