//go:build race

package terrain

// raceEnabled reports whether tests run under the race detector, which
// slows numeric code ~50x; heavy tests shrink their workload accordingly.
const raceEnabled = true
