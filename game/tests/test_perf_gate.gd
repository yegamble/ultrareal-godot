extends TestCase
## tools/perf_gate.sh verdicts (game/bench/perf_gate.gd): a floor missed on
## uncontended runs fails, contended runs are never PASS, failed runs fail.

const Gate := preload("res://bench/perf_gate.gd")

const FLOORS: Dictionary = {
	"min_quiet_runs": 2,
	"floors": [
		{"scenario": "forest", "preset": "medium", "min_avg_fps": 60, "max_p95_ms": 20},
		{"scenario": "forest", "preset": "high", "min_avg_fps": 30},
	],
}


func _run(scen: String, preset: String, fps: float, p95: float, contended: bool = false, ok: bool = true) -> Dictionary:
	return {"ok": ok, "contended": contended, "scenario": scen, "preset": preset,
		"frame": {"avg_fps": fps, "p95_ms": p95}}


func _cell(v: Dictionary, preset: String) -> Dictionary:
	for c: Dictionary in v["cells"]:
		if c["preset"] == preset:
			return c
	return {}


func test_pass_when_every_cell_meets_its_floor() -> void:
	var runs: Array[Dictionary] = [
		_run("forest", "Medium", 64.0, 18.0), _run("forest", "Medium", 61.0, 19.5), _run("forest", "Medium", 70.0, 15.0),
		_run("forest", "High", 31.0, 40.0), _run("forest", "High", 33.0, 41.0),
	]
	var v: Dictionary = Gate.evaluate(runs, FLOORS)
	check_eq(v["status"], "PASS", "all floors met")
	check_near(float(_cell(v, "medium")["avg_fps"]), 64.0, 1e-6, "median of three runs")
	check_eq(Gate.exit_code("PASS"), 0, "PASS exits 0")


func test_fps_or_p95_miss_on_quiet_runs_fails() -> void:
	var slow: Array[Dictionary] = [_run("forest", "Medium", 55.0, 18.0), _run("forest", "Medium", 58.0, 18.0)]
	var v: Dictionary = Gate.evaluate(slow, FLOORS, ["medium"])
	check_eq(v["status"], "FAIL", "average below 60 FPS fails")
	var spiky: Array[Dictionary] = [_run("forest", "Medium", 65.0, 24.0), _run("forest", "Medium", 66.0, 22.0)]
	v = Gate.evaluate(spiky, FLOORS, ["medium"])
	check_eq(v["status"], "FAIL", "p95 over 20 ms fails")
	check(String(_cell(v, "medium")["misses"][0]).begins_with("p95"), "miss names the p95")
	check_eq(Gate.exit_code("FAIL"), 1, "FAIL exits 1")


func test_contended_runs_are_unverified_never_pass() -> void:
	var runs: Array[Dictionary] = [_run("forest", "Medium", 90.0, 10.0, true), _run("forest", "Medium", 90.0, 10.0, true),
		_run("forest", "Medium", 90.0, 10.0)]
	var v: Dictionary = Gate.evaluate(runs, FLOORS, ["medium"])
	check_eq(v["status"], "UNVERIFIED", "one uncontended run of two needed")
	check_eq(int(_cell(v, "medium")["contended_runs"]), 2, "contended runs counted")
	check_eq(Gate.exit_code("UNVERIFIED"), 3, "UNVERIFIED exits 3")
	v = Gate.evaluate([] as Array[Dictionary], FLOORS, ["medium"])
	check_eq(v["status"], "UNVERIFIED", "no runs at all is not a pass")
	v = Gate.evaluate(runs, FLOORS, ["ultra"])
	check_eq(v["status"], "UNVERIFIED", "no gated cell is not a pass")


func test_failed_run_fails_and_miss_beats_unverified() -> void:
	var runs: Array[Dictionary] = [_run("forest", "Medium", 0.0, 0.0, false, false),
		_run("forest", "Medium", 70.0, 10.0), _run("forest", "Medium", 70.0, 10.0)]
	check_eq(Gate.evaluate(runs, FLOORS, ["medium"])["status"], "FAIL", "a crashed run fails the gate")
	var mixed: Array[Dictionary] = [_run("forest", "Medium", 40.0, 30.0), _run("forest", "Medium", 41.0, 30.0),
		_run("forest", "High", 50.0, 20.0, true)]
	check_eq(Gate.evaluate(mixed, FLOORS)["status"], "FAIL", "a real miss outranks an unverified cell")


func test_render_reports_every_cell_and_the_verdict() -> void:
	var runs: Array[Dictionary] = [_run("forest", "Medium", 55.0, 18.0), _run("forest", "Medium", 58.0, 18.0)]
	var text: String = Gate.render(Gate.evaluate(runs, FLOORS, ["medium"]))
	check(text.contains("PERF_GATE FAIL"), "cell line carries its status")
	check(text.ends_with("PERF_GATE: FAIL"), "last line is the verdict")
