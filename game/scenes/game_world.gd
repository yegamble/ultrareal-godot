class_name GameWorldScene
extends Node3D
## THE GAME SCENE on the real Go core: starts the core (native or IPC),
## creates or loads the world (OpenWorld), streams it into SimWorld, spawns
## the player at WorldInfo `spawn` (or the saved viewer of a loaded world) and
## runs the in-game UI. Crashes of the core are shown, not waited on; quitting
## commits through Shutdown/Bye.
##
## Entered from the main menu via GameSession.pending_config / pending_name
## (create) or pending_save (load). Command line (after `--`):
##   --world=<name>              load user://saves/<name>
##   --new-world=<preset>:<seed> create (name "<preset>-<seed>", persistence from the preset)
##   --persistence=<0..3>        override for --new-world

signal world_ready
signal failed(reason: String)

var client: SimClient
var world: SimWorld
var player: PlayerController
var ui: GameUI
var session: SimSession
var interaction: SimInteraction
var env_controller: SimEnvController
var map_feed: SimMapFeed
var obstacle_feed: SimObstacleFeed
var config: WorldConfig
var world_name: String = ""
var loading: bool = true
var error_text: String = ""
var _overlay: Control
var _overlay_label: Label
var _overlay_button: Button
var _quitting: bool = false


func _ready() -> void:
	InputSetup.register()
	get_tree().auto_accept_quit = false
	_build_overlay()
	_start.call_deferred()


func _start() -> void:
	var load_name: String = GameSession.pending_save
	config = GameSession.pending_config
	world_name = GameSession.pending_name
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--world="):
			load_name = a.get_slice("=", 1)
		elif a.begins_with("--new-world="):
			var spec: String = a.get_slice("=", 1)
			config = WorldConfig.from_preset(spec.get_slice(":", 0), spec.get_slice(":", 1) if spec.contains(":") else "1")
			world_name = "%s-%s" % [config.data["preset"], config.data["seed"]]
		elif a.begins_with("--persistence=") and config != null:
			config.data["persistence"] = int(a.get_slice("=", 1))
	GameSession.pending_save = ""
	if load_name == "" and config == null:
		config = WorldConfig.from_preset("suburb", "7")
		world_name = "suburb-7"
	if load_name != "":
		world_name = load_name
	_status("Starting the simulation core...")
	client = SimClient.new()
	client.name = "SimClient"
	add_child(client)
	client.core_failed.connect(_on_core_failed)
	var ok: bool = await client.connect_core()
	if not ok:
		_fail("Could not start the simulation core:\n%s" % client.last_error)
		return
	var mode: int = SimProto.MODE_LOAD
	var dir: String = ""
	var cfg_json: String = ""
	if load_name != "":
		dir = WorldSaves.dir_of(load_name)
	else:
		config.data["gen_version"] = int(client.hello.get("gen_version", WorldConfig.GEN_VERSION))
		cfg_json = config.to_json()
		mode = SimProto.MODE_CREATE
		if int(config.data["persistence"]) > 0:
			dir = WorldSaves.dir_of(world_name)
			if WorldSaves.exists(world_name):
				_fail("A saved world named '%s' already exists. Choose another name or load it." % world_name)
				return
	_status("%s world '%s' (%s)..." % ["Loading" if mode == SimProto.MODE_LOAD else "Generating", world_name, client.transport_name])
	var msg: Dictionary = await client.wait_reply(client.open_world(mode, dir, cfg_json), 180000)
	if msg.is_empty():
		if client.state == SimClient.State.READY:
			_fail("The core did not answer OpenWorld.")
		return
	if not bool(msg.get("ok", false)):
		var finfo: Variant = JSON.parse_string(str(msg.get("info_json", "")))
		var legacy: Variant = (finfo as Dictionary).get("legacy_generation") if finfo is Dictionary else null
		if legacy is Dictionary:
			if load_name != "":
				WorldSaves.mark_legacy(load_name, legacy)
			_fail("Cannot load '%s'.\n%s" % [world_name, WorldSaves.legacy_text(legacy)])
			return
		_fail("Could not open '%s':\n%s" % [world_name, msg.get("error", "")])
		return
	var info: Dictionary = JSON.parse_string(str(msg["info_json"])) if JSON.parse_string(str(msg["info_json"])) is Dictionary else {}
	var cfg_d: Dictionary = JSON.parse_string(str(msg["config_json"])) if JSON.parse_string(str(msg["config_json"])) is Dictionary else {}
	if config == null:
		config = WorldConfig.from_json(str(msg["config_json"]))
	if dir != "":
		WorldSaves.write_meta(world_name, str(msg["config_json"]))
	_setup_world(info, cfg_d)
	var notes: PackedStringArray = _world_notes(info)
	_status("Streaming the world...")
	await _wait_ground()
	loading = false
	_overlay.visible = false
	player.set_physics_process(true)
	if not notes.is_empty():
		ui.notify("\n".join(notes), 8.0)
	world_ready.emit()


func _setup_world(info: Dictionary, cfg_d: Dictionary) -> void:
	world = SimWorld.new()
	world.name = "SimWorld"
	add_child(world)
	world.setup(client, info, cfg_d)
	player = PlayerController.new()
	player.name = "Player"
	interaction = SimInteraction.new(world)
	player.world = interaction
	add_child(player)
	# Config gravity for the player and for every Jolt body (props, debris).
	var g: float = float(cfg_d.get("gravity", WorldGravity.project_default()))
	WorldGravity.apply(get_world_3d(), g)
	player.gravity_vec = Vector3(0.0, -g, 0.0)
	world.viewer = player
	var st: PackedFloat64Array = world.start_position()
	player.teleport(world.world_to_local(st[0], st[1] + 0.05, st[2]), 0.0)
	player.set_physics_process(false)
	# The player's body as an obstacle for the core's residents (Obstacles 0x0E).
	obstacle_feed = SimObstacleFeed.new()
	obstacle_feed.name = "ObstacleFeed"
	obstacle_feed.client = client
	obstacle_feed.world = world
	obstacle_feed.player = player
	add_child(obstacle_feed)
	env_controller = SimEnvController.new(world)
	session = SimSession.new(client, world, player, world_name, int(cfg_d.get("persistence", 0)))
	session.reload_requested.connect(_reload_with)
	session.status_changed.connect(_on_session_status)
	ui = GameUI.new()
	ui.player = player
	ui.env_controller = env_controller
	ui.session = session
	ui.scene_label = ""
	ui.quit_to_menu.connect(func() -> void: _quit(false))
	ui.quit_to_desktop.connect(func() -> void: _quit(true))
	add_child(ui)
	ui.diagnostics.extra_lines = _diag_lines
	map_feed = SimMapFeed.new()
	map_feed.name = "MapFeed"
	map_feed.player = player
	add_child(map_feed)
	map_feed.setup(world, ui.map_view)
	ui.map_feed = map_feed
	map_feed.request_overview()
	world.start_distant_terrain()
	client.stats_received.connect(ui.diagnostics.set_core_stats)


## Notes about the opened save the player should know (corruption, repairs).
func _world_notes(info: Dictionary) -> PackedStringArray:
	var notes := PackedStringArray()
	var mig: Variant = info.get("migrated")
	if mig is Dictionary:
		notes.append("World upgraded from generator v%d to v%d (terrain edits kept)." % [int((mig as Dictionary).get("from", 0)), int((mig as Dictionary).get("to", WorldConfig.GEN_VERSION))])
	var uns: Variant = info.get("unsupported")
	if uns is Array:
		for u: Variant in uns:
			if u is Dictionary:
				notes.append("Not implemented: %s = %s (%s)" % [str(u.get("field", "")), str(u.get("value", "")), str(u.get("reason", ""))])
	var corrupt: Variant = info.get("corrupt")
	if corrupt is Array and not (corrupt as Array).is_empty():
		notes.append("Save damaged: %d chunk record(s) could not be read and show generated content." % (corrupt as Array).size())
	var rec: Variant = info.get("recovery")
	if rec != null and str(rec) != "" and str(rec) != "{}" and not (rec is Dictionary and (rec as Dictionary).is_empty()):
		notes.append("Save repaired on load: %s" % JSON.stringify(rec))
	return notes


func _wait_ground() -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
		if client.state != SimClient.State.READY:
			return
		var p: Vector3 = player.global_position
		if world.has_ground_collision(p) and world.buildings.pending_count() == 0:
			var h: float = world.terrain.height_at(p.x, p.z)
			if not is_nan(h) and p.y < h:
				player.teleport(Vector3(p.x, h + 0.05, p.z))
			return
		_overlay_label.text = "Streaming the world...  %d chunks" % world.terrain.loaded_keys().size()


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"game_world.proc", t0)


func _process_body(_delta: float) -> void:
	if loading or player == null or world == null:
		return
	# Keep the walking player from falling before collision under them exists
	# (fast travel / far teleports).
	var walking: bool = player.mode <= PlayerController.CameraMode.THIRD_PERSON
	player.set_physics_process(not walking or world.has_ground_collision(player.global_position))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and player != null and interaction != null:
		interaction.interact(player.tools.ray_from_view(4.0))


func _diag_lines() -> String:
	if world == null:
		return ""
	return "%s\ncore: %s  pump %.2f ms (max %.1f)  apply %.2f ms  inbox %d  events %d" % [world.summary(), client.transport_name,
		client.stat_pump_ms, client.stat_pump_ms_max, world.stat_apply_ms, client.stat_inbox, client.stat_events_sent] + _resident_line()


## Residents around the player (core wave 3 Stats) and the core's idle wakeups.
func _resident_line() -> String:
	var cs: Dictionary = world.core_stats
	if cs.is_empty():
		return ""
	return "\nresidents: obstacles %s  avoiding %s  waiting %s  (invalid %s, sent %d)  core idle wakeups %s" % [
		_count(cs, "npc_obstacles"), _count(cs, "npc_avoiding"), _count(cs, "npc_waiting"),
		_count(cs, "obstacles_invalid"), obstacle_feed.stat_sent if obstacle_feed != null else 0, _count(cs, "worker_idle_wakeups")]


## A counter from the core's Stats JSON (numbers arrive as floats) as an integer, "-" when absent.
static func _count(cs: Dictionary, key: String) -> String:
	var v: Variant = cs.get(key)
	return str(int(v)) if v is float or v is int else "-"


func _on_session_status(t: String) -> void:
	if ui != null and (t.begins_with("Autosaved") or t.begins_with("Saved") or t.contains("failed")):
		ui.notify(t, 3.0)


func _on_core_failed(reason: String, details: String) -> void:
	var tail: String = details.right(600)
	_fail("The simulation core stopped unexpectedly:\n%s%s" % [reason, ("\n\nlast core output:\n" + tail) if tail != "" else ""])


func _fail(text: String) -> void:
	error_text = text
	loading = false
	push_warning("GameWorld: " + text)
	_overlay.visible = true
	_overlay_label.text = text
	_overlay_button.visible = true
	Unattended.set_pointer_captured(false)
	if player != null:
		player.set_physics_process(false)
	failed.emit(text)


func _status(t: String) -> void:
	_overlay_label.text = t


func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.03, 0.035, 0.045, 0.94)
	UIKit.full_rect(_overlay)
	_overlay.theme = UIKit.theme()
	layer.add_child(_overlay)
	var center := CenterContainer.new()
	UIKit.full_rect(center)
	_overlay.add_child(center)
	var v := UIKit.vbox(center, 14)
	_overlay_label = UIKit.label(v, "", 18, Color(0.92, 0.92, 0.9))
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.custom_minimum_size.x = 720
	_overlay_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overlay_button = UIKit.button(v, "Back to main menu", func() -> void: _quit(false), 260)
	_overlay_button.visible = false


func _reload_with(n: String) -> void:
	await _shutdown()
	GameSession.pending_save = n
	GameSession.pending_config = null
	get_tree().paused = false
	get_tree().reload_current_scene()


func _quit(to_desktop: bool) -> void:
	if _quitting:
		return
	_quitting = true
	await _shutdown()
	get_tree().paused = false
	if to_desktop:
		get_tree().quit()
	else:
		get_tree().change_scene_to_file("res://ui/main.tscn")


func _shutdown() -> void:
	if _overlay != null:
		_overlay.visible = true
		_overlay_button.visible = false
		_overlay_label.text = "Saving and stopping the core..."
	if session != null:
		await session.quit()
	elif client != null:
		await client.shutdown_and_close()
	# A pending Overview waiter checks the closed client on the next frame.
	if world != null and world.distant_terrain != null and world.distant_terrain._requesting:
		await get_tree().process_frame


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit(true)
	elif what == NOTIFICATION_EXIT_TREE and world != null:
		WorldGravity.reset(get_world_3d())
