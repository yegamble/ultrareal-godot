class_name WorldSaves
extends RefCounted
## Worlds persisted by the core: one directory per world under
## user://saves/<name> (the core's store owns its content). A small sidecar
## user://saves/<name>.world.json (written by the client) keeps the config and
## timestamps for the load screen.
##
## $ULTRAREAL_SAVE_ROOT (an absolute directory) moves every save of this
## process (core worlds to <root>/saves, sandbox saves to <root>/sandbox_saves)
## out of the player's data: the test runner, benchmarks and the milestone
## script set it to a temporary directory so they never touch real saves.

const ROOT: String = "user://saves"
const ENV_SAVE_ROOT: String = "ULTRAREAL_SAVE_ROOT"
static var root_override: String = ""


static func root() -> String:
	if root_override != "":
		return root_override
	var env: String = OS.get_environment(ENV_SAVE_ROOT)
	return env.path_join("saves") if env != "" else ROOT


static func dir_of(world_name: String) -> String:
	return ProjectSettings.globalize_path(root().path_join(world_name.validate_filename()))


static func exists(world_name: String) -> bool:
	return DirAccess.dir_exists_absolute(dir_of(world_name).path_join("save"))


static func write_meta(world_name: String, config_json: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root()))
	var path: String = ProjectSettings.globalize_path(root().path_join(world_name.validate_filename() + ".world.json"))
	var prev: Dictionary = read_meta(world_name)
	var now: int = int(Time.get_unix_time_from_system())
	var d: Dictionary = {"name": world_name, "config": JSON.parse_string(config_json), "created": prev.get("created", now), "last_played": now}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "  "))


## Records that the core refused this save (WorldInfo `legacy_generation`).
static func mark_legacy(world_name: String, legacy: Dictionary) -> void:
	var path: String = ProjectSettings.globalize_path(root().path_join(world_name.validate_filename() + ".world.json"))
	var d: Dictionary = read_meta(world_name)
	d["legacy_generation"] = legacy
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "  "))


## Player-facing text for a refused older-generator save ("" if not refused).
static func legacy_text(legacy: Variant) -> String:
	if not legacy is Dictionary:
		return ""
	var l: Dictionary = legacy
	return "Made by world generator v%d; this game generates v%d. Its building, prop or plant changes cannot be rebuilt, so the core refuses to load it (%s)." % [
		int(l.get("gen_version", 0)), int(l.get("core_gen_version", WorldConfig.GEN_VERSION)), str(l.get("reason", l.get("status", "")))]


static func read_meta(world_name: String) -> Dictionary:
	var path: String = ProjectSettings.globalize_path(root().path_join(world_name.validate_filename() + ".world.json"))
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return v if v is Dictionary else {}


## [{name, time, modified, config (Dictionary or null)}], newest first.
static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var base: String = ProjectSettings.globalize_path(root())
	var d := DirAccess.open(base)
	if d == null:
		return out
	for n: String in d.get_directories():
		if not DirAccess.dir_exists_absolute(base.path_join(n).path_join("save")):
			continue
		var meta: Dictionary = read_meta(n)
		var t: int = int(meta.get("last_played", FileAccess.get_modified_time(base.path_join(n).path_join("save"))))
		out.append({"name": n, "time": t, "modified": Time.get_datetime_string_from_unix_time(t, true), "config": meta.get("config"), "legacy_generation": meta.get("legacy_generation")})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["time"]) > int(b["time"]))
	return out


static func delete(world_name: String) -> void:
	_rm(dir_of(world_name))
	var meta: String = ProjectSettings.globalize_path(root().path_join(world_name.validate_filename() + ".world.json"))
	if FileAccess.file_exists(meta):
		DirAccess.remove_absolute(meta)


static func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub: String in d.get_directories():
		_rm(path.path_join(sub))
	for f: String in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
