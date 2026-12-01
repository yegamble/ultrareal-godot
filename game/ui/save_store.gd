class_name SaveStore
extends RefCounted
## SANDBOX-ONLY local saves (user://sandbox_saves/<name>/): config.json (the core
## Config JSON) + state.json (presentation state: player, env, prop poses,
## terrain edits). Written to a temp file and renamed (atomic replace).
## Real worlds are persisted by the core store (core/store); this exists so the
## presentation test scene's save/load/reset UI is functional and testable.

const ROOT: String = "user://sandbox_saves"   # user://saves belongs to core worlds (WorldSaves)
static var root_override: String = ""


static func root() -> String:
	if root_override != "":
		return root_override
	var env: String = OS.get_environment(WorldSaves.ENV_SAVE_ROOT)
	return env.path_join("sandbox_saves") if env != "" else ROOT


static func _dir(name: String) -> String:
	return root().path_join(name.validate_filename())


static func save(name: String, config_json: String, state: Dictionary) -> Error:
	if name.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	var dir: String = _dir(name)
	var err: Error = DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		return err
	err = _write_atomic(dir.path_join("config.json"), config_json)
	if err != OK:
		return err
	return _write_atomic(dir.path_join("state.json"), JSON.stringify(state, "  "))


static func _write_atomic(path: String, text: String) -> Error:
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return DirAccess.rename_absolute(tmp, path)


## Returns {"config": WorldConfig, "state": Dictionary} or {} if missing/corrupt.
static func load_save(name: String) -> Dictionary:
	var dir: String = _dir(name)
	var cfg_text: String = FileAccess.get_file_as_string(dir.path_join("config.json"))
	var cfg: WorldConfig = WorldConfig.from_json(cfg_text)
	if cfg == null:
		return {}
	var st: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("state.json")))
	return {"config": cfg, "state": st if st is Dictionary else {}}


static func list_saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := DirAccess.open(root())
	if d == null:
		return out
	for n: String in d.get_directories():
		var cfg_path: String = root().path_join(n).path_join("config.json")
		if not FileAccess.file_exists(cfg_path):
			continue
		var t: int = FileAccess.get_modified_time(cfg_path)
		out.append({"name": n, "time": t, "modified": Time.get_datetime_string_from_unix_time(t, true)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["time"]) > int(b["time"]))
	return out


static func delete_save(name: String) -> Error:
	var dir: String = _dir(name)
	for f: String in ["config.json", "state.json"]:
		if FileAccess.file_exists(dir.path_join(f)):
			DirAccess.remove_absolute(dir.path_join(f))
	return DirAccess.remove_absolute(dir)
