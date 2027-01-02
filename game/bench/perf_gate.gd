extends SceneTree
## Performance gate: checks scenario benchmark runs against per-preset floors.
## Usage: Godot --headless --path game -s res://bench/perf_gate.gd -- \
##          <runs_dir> <floors.json> [presets=low,medium,high] [out=<verdict.json>]
## Reads the run JSON written by bench/scenario_run.gd (tools/bench.sh) and the
## floors file (tools/perf_gate.json). Prints one line per gated cell and the
## verdict, then exits:
##   0 PASS        every cell has enough uncontended runs and meets its floor
##   1 FAIL        a cell misses its floor on uncontended runs, or a run failed
##   3 UNVERIFIED  no miss, but a cell has too few uncontended runs (a busy or
##                 covered machine); never reported as PASS
##   2 usage error
## A cell's value is the median over its uncontended runs (avg FPS, p95 ms).

const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2
const EXIT_UNVERIFIED: int = 3


func _initialize() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 2:
		printerr("usage: perf_gate.gd -- <runs_dir> <floors.json> [presets=a,b] [out=file]")
		quit(EXIT_USAGE)
		return
	var presets: PackedStringArray = []
	var out_path: String = ""
	for i: int in range(2, a.size()):
		if a[i].begins_with("presets="):
			presets = a[i].trim_prefix("presets=").split(",", false)
		elif a[i].begins_with("out="):
			out_path = a[i].trim_prefix("out=")
	var floors: Variant = JSON.parse_string(FileAccess.get_file_as_string(a[1]))
	if not floors is Dictionary:
		printerr("perf_gate: cannot read floors file ", a[1])
		quit(EXIT_USAGE)
		return
	var runs: Array[Dictionary] = load_runs(a[0])
	var verdict: Dictionary = evaluate(runs, floors, presets)
	print(render(verdict))
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(verdict, " "))
			f.close()
	quit(exit_code(String(verdict["status"])))


static func exit_code(status: String) -> int:
	match status:
		"PASS":
			return EXIT_PASS
		"UNVERIFIED":
			return EXIT_UNVERIFIED
	return EXIT_FAIL


static func load_runs(dir: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var names: PackedStringArray = DirAccess.get_files_at(dir)
	names.sort()
	for n: String in names:
		if not n.ends_with(".json"):
			continue
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(n)))
		if d is Dictionary:
			(d as Dictionary)["_file"] = n
			out.append(d)
	return out


## Checks [param runs] against [param floors] ({"min_quiet_runs": int,
## "floors": [{scenario, preset, min_avg_fps, max_p95_ms?}]}). [param presets]
## limits the gated cells (empty = all). Returns {status, cells: [...]}.
static func evaluate(runs: Array[Dictionary], floors: Dictionary, presets: PackedStringArray = []) -> Dictionary:
	var min_quiet: int = maxi(1, int(floors.get("min_quiet_runs", 2)))
	var wanted: PackedStringArray = []
	for p: String in presets:
		wanted.append(p.strip_edges().to_lower())
	var cells: Array[Dictionary] = []
	var any_fail: bool = false
	var any_unverified: bool = false
	for fl: Variant in floors.get("floors", []):
		var f: Dictionary = fl
		var scen: String = String(f.get("scenario", ""))
		var pres: String = String(f.get("preset", "")).to_lower()
		if not wanted.is_empty() and not wanted.has(pres):
			continue
		var cell: Dictionary = _cell(runs, f, scen, pres, min_quiet)
		cells.append(cell)
		any_fail = any_fail or cell["status"] == "FAIL"
		any_unverified = any_unverified or cell["status"] == "UNVERIFIED"
	var status: String = "PASS"
	if cells.is_empty():
		status = "UNVERIFIED"   # nothing gated is nothing proven
	elif any_fail:
		status = "FAIL"
	elif any_unverified:
		status = "UNVERIFIED"
	return {"status": status, "min_quiet_runs": min_quiet, "cells": cells}


static func _cell(runs: Array[Dictionary], f: Dictionary, scen: String, pres: String, min_quiet: int) -> Dictionary:
	var min_fps: float = float(f.get("min_avg_fps", 0.0))
	var max_p95: float = float(f.get("max_p95_ms", 0.0))   # 0 = not gated
	var fps := PackedFloat64Array()
	var p95 := PackedFloat64Array()
	var contended: int = 0
	var failed: PackedStringArray = []
	for r: Dictionary in runs:
		if String(r.get("scenario", "")) != scen or String(r.get("preset", "")).to_lower() != pres:
			continue
		if not bool(r.get("ok", false)):
			failed.append(String(r.get("_file", r.get("run", "?"))))
		elif bool(r.get("contended", false)):
			contended += 1
		else:
			var fr: Dictionary = r.get("frame", {})
			fps.append(float(fr.get("avg_fps", 0.0)))
			p95.append(float(fr.get("p95_ms", 0.0)))
	var cell: Dictionary = {
		"scenario": scen, "preset": pres, "min_avg_fps": min_fps, "max_p95_ms": max_p95,
		"quiet_runs": fps.size(), "contended_runs": contended, "failed_runs": failed,
		"avg_fps": median(fps) if fps.size() > 0 else -1.0,
		"p95_ms": median(p95) if p95.size() > 0 else -1.0,
	}
	var misses: PackedStringArray = []
	if not failed.is_empty():
		misses.append("%d run(s) failed" % failed.size())
	if fps.size() > 0:
		if float(cell["avg_fps"]) < min_fps:
			misses.append("avg %.1f FPS < %.1f" % [cell["avg_fps"], min_fps])
		if max_p95 > 0.0 and float(cell["p95_ms"]) > max_p95:
			misses.append("p95 %.1f ms > %.1f" % [cell["p95_ms"], max_p95])
	if not failed.is_empty() or (fps.size() >= min_quiet and not misses.is_empty()):
		cell["status"] = "FAIL"
	elif fps.size() < min_quiet:
		# Too few representative runs: whatever the numbers say, it is not proven.
		cell["status"] = "UNVERIFIED"
		misses.append("%d of %d uncontended runs needed (%d contended)" % [fps.size(), min_quiet, contended])
	else:
		cell["status"] = "PASS"
	cell["misses"] = misses
	return cell


static func median(v: PackedFloat64Array) -> float:
	if v.is_empty():
		return 0.0
	var s: PackedFloat64Array = v.duplicate()
	s.sort()
	var n: int = s.size()
	return s[n / 2] if n % 2 == 1 else 0.5 * (s[n / 2 - 1] + s[n / 2])


static func render(verdict: Dictionary) -> String:
	var s: String = ""
	for c: Dictionary in verdict["cells"]:
		var floor_txt: String = ">= %.0f FPS" % float(c["min_avg_fps"])
		if float(c["max_p95_ms"]) > 0.0:
			floor_txt += ", p95 <= %.0f ms" % float(c["max_p95_ms"])
		var got: String = "no uncontended run"
		if int(c["quiet_runs"]) > 0:
			got = "%.1f FPS, p95 %.1f ms" % [float(c["avg_fps"]), float(c["p95_ms"])]
		s += "PERF_GATE %-10s %-20s %-7s floor %-24s got %-26s n=%d contended=%d%s\n" % [
			c["status"], c["scenario"], c["preset"], floor_txt, got, int(c["quiet_runs"]), int(c["contended_runs"]),
			("  (" + "; ".join(c["misses"]) + ")") if not (c["misses"] as PackedStringArray).is_empty() else ""]
	s += "PERF_GATE: %s" % verdict["status"]
	return s
