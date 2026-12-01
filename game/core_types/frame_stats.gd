class_name FrameStats
extends RefCounted
## Frame-time statistics shared by the diagnostics overlay and the benchmark.


## [param ms] = frame times in milliseconds.
static func summarize(ms: PackedFloat32Array) -> Dictionary:
	if ms.is_empty():
		return {"frames": 0}
	var sorted: PackedFloat32Array = ms.duplicate()
	sorted.sort()
	var total: float = 0.0
	for v: float in ms:
		total += v
	var avg: float = total / ms.size()
	return {
		"frames": ms.size(),
		"avg_ms": avg,
		"avg_fps": 1000.0 / maxf(avg, 1e-6),
		"p50_ms": percentile(sorted, 0.5),
		"p95_ms": percentile(sorted, 0.95),
		"p99_ms": percentile(sorted, 0.99),
		"max_ms": sorted[sorted.size() - 1],
		"min_fps": 1000.0 / maxf(sorted[sorted.size() - 1], 1e-6),
		"fps_1pct_low": 1000.0 / maxf(percentile(sorted, 0.99), 1e-6),
	}


## Nearest-rank percentile of an ascending-sorted array.
static func percentile(sorted: PackedFloat32Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx: int = clampi(ceili(p * sorted.size()) - 1, 0, sorted.size() - 1)
	return sorted[idx]
