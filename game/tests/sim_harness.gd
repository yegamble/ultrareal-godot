class_name SimHarness
extends RefCounted
## Helpers for tests against the real core (both transports).

const TRANSPORTS: PackedStringArray = ["ipc", "native"]


## Returns "" when [param transport] can run here, else the reason.
static func unavailable(transport: String) -> String:
	if transport == "native":
		return "" if SimNativeTransport.available() else "native core library not built (tools/build_core.sh)"
	return "" if SimIpcTransport.available() else "ultrareal-sim not built (tools/build_core.sh)"


static func config_json(preset: String = "suburb", seed_dec: String = "7", persistence: int = 0) -> String:
	var c := WorldConfig.from_preset(preset, seed_dec)
	c.data["persistence"] = persistence
	return c.to_json()


## Connects a client over [param transport]; null (with a recorded failure)
## if it does not reach READY. With [param need_world], a core that cannot
## open worlds (the bridge's proof engine, before the core integration is
## built into the library) closes the client and marks the test skipped.
static func connect_client(tc: TestCase, transport: String, need_world: bool = true, ipc_args: PackedStringArray = PackedStringArray()) -> SimClient:
	var c := SimClient.new()
	c.ipc_extra_args = ipc_args
	c.name = "SimClient_" + transport
	tc.add(c)
	var ok: bool = await c.connect_core(transport)
	tc.check(ok, "%s: connected (%s)" % [transport, c.last_error])
	if not ok:
		return null
	tc.check_eq(c.transport_name, transport, "transport actually used")
	if need_world and str(c.hello.get("core_version", "")).begins_with("ultrareal-proof-engine"):
		await c.shutdown_and_close()
		tc.skip("%s core is the proof engine (no world support in this build)" % transport)
		return null
	return c


## OpenWorld and wait for WorldInfo; returns the parsed info ({} on failure).
static func open_world(tc: TestCase, c: SimClient, mode: int, save_dir: String, cfg_json: String) -> Dictionary:
	var req: int = c.open_world(mode, save_dir, cfg_json)
	var m: Dictionary = await c.wait_reply(req, 60000)
	if not tc.check(not m.is_empty(), "WorldInfo received"):
		return {}
	if not tc.check(bool(m.get("ok", false)), "OpenWorld ok: %s" % str(m.get("error", ""))):
		return {}
	var info: Variant = JSON.parse_string(str(m["info_json"]))
	tc.check(info is Dictionary, "info_json parses")
	return info if info is Dictionary else {}


## Pumps frames until [param pred] returns true or [param timeout_ms] passes.
static func wait_until(tc: TestCase, pred: Callable, timeout_ms: int) -> bool:
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	while not pred.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await tc.tree.process_frame
	return true


## Scratch directory of this test run: the runner points $ULTRAREAL_SAVE_ROOT
## at a fresh directory under the OS temp dir and removes it at the end; the
## player's user data (user://saves, ...) is never written by tests.
static func scratch_root() -> String:
	var env: String = OS.get_environment(WorldSaves.ENV_SAVE_ROOT)
	return env if env != "" else OS.get_temp_dir().path_join("ultrareal-tests-%d" % OS.get_process_id())


static func temp_dir(tag: String) -> String:
	var d: String = scratch_root().path_join("test_saves").path_join("%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(d)
	return d


static func remove_dir(path: String) -> void:
	if path == "" or not DirAccess.dir_exists_absolute(path):
		return
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub: String in d.get_directories():
		remove_dir(path.path_join(sub))
	for f: String in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


## Process liveness without reaping (OS.is_process_running errors on a pid
## the engine already reaped).
static func pid_alive(pid: int) -> bool:
	if OS.get_name() == "Windows":
		return OS.is_process_running(pid)
	return OS.execute("kill", PackedStringArray(["-0", str(pid)]), [], false) == 0
