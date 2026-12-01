//go:build race

package pop

// raceEnabled reports whether tests run under the race detector (~20x
// slower); heavy tests shrink their workload.
const raceEnabled = true
