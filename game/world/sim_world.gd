class_name SimWorld
extends Node3D
## The world runtime on the real core: consumes SimClient pushes and drives
## the presentation systems.
##   ChunkData TERRAIN    -> TerrainRenderer (budgeted worker builds, HeightMapShape3D)
##             MESH       -> RoadMeshes
##             BUILDINGS/DEBRIS -> BuildingSystem (+ DebrisSystem)
##             VEGETATION -> VegetationSystem (species from WorldInfo) + CanopyMap
##                           (canopy raster: forest floor, under-canopy light, far forest)
##             PROPS      -> PropSystem
##             POINTS     -> StreetFurniture
##   ChunkDrop -> every system drops the chunk
##   EnvState  -> EnvSystem (strike km -> EnvSystem.lightning_strike: flash + AudioSystem thunder); StructuralUpdate -> BuildingSystem
## AudioSystem (procedural ambience, thunder, footsteps, impacts) listens to
## the systems' signals.
## Non-terrain sections are applied from a queue within [member apply_budget_ms]
## per frame, nearest chunk first; a newer frame for a queued chunk merges into
## it (newer sections win, absent sections keep the older ones).
##
## Floating origin: world positions are float64 on the wire; Godot space is
## world minus [member origin], a chunk corner (multiples of 64 m, exact in
## float32 up to 1e9 m). When the viewer gets farther than
## [member rebase_distance] from the local origin, the origin moves by whole
## chunks and every system / body shifts back (signal origin_shifted).

signal origin_shifted(shift: Vector3)
signal chunk_applied(key: Vector2i)
signal env_received(state: EnvState)

var client: SimClient
## Node whose position drives SetViewer and rebasing (player or a camera).
var viewer: Node3D
var load_radius: float = 384.0
var detail_radius: float = 96.0
var rebase_distance: float = 1024.0
var apply_budget_ms: float = 2.0
var stats_interval_ms: int = 1000

var origin: Vector3 = Vector3.ZERO
var info: Dictionary = {}
var config: Dictionary = {}
var materials: Dictionary = {}     # id -> material properties
var spawn_world := PackedFloat64Array([0.0, 0.0, 0.0])
## WorldInfo `fidelity` (client budgets from physics_complexity /
## destruction_fidelity / env_complexity); {} for older cores.
var fidelity: Dictionary = {}

var env: EnvSystem
var terrain: TerrainRenderer
## Private to a regional world. Overview installs the pavement texture later.
var region_ground: ShaderMaterial
var vegetation: VegetationSystem
var grass: GrassField
var canopy: CanopyMap
var roads: RoadMeshes
var buildings: BuildingSystem
var debris: DebrisSystem
var props: PropSystem
var furniture: StreetFurniture
var traffic: VehicleTraffic
var water: WaterSystem
var audio: AudioSystem
## The viewer is under a building component (interior check, every 200 ms).
var viewer_inside: bool = false
var shelter: ShelterMap
var people: PeopleSystem

var last_env: EnvState
var core_stats_json: String = ""
var core_stats: Dictionary = {}
var stat_apply_ms: float = 0.0
var stat_apply_ms_max: float = 0.0
## Longest single apply per section kind (ms; profiling over-budget frames).
var stat_apply_section_max_ms: Dictionary = {}
## Queued chunks applied early to keep wire order with a StructuralUpdate.
var stat_applied_for_order: int = 0
var stat_chunks_applied: int = 0
var stat_drops: int = 0
var stat_rebases: int = 0

var _queue: Dictionary = {}        # Vector2i -> SimChunkData (pending non-terrain sections)
var _known: Dictionary = {}        # Vector2i -> latest {lod, detail, version}
var _phys: Dictionary = {}         # material id -> PhysicsMaterial
var _t_stats: int = 0
var _settings: Node
var _species_ready: bool = false
var distant_terrain: DistantTerrain
var _horizon: MeshInstance3D
var _horizon_ring: MeshInstance3D
var _horizon_mat: ShaderMaterial
var _horizon_ring_mat: ShaderMaterial
var _horizon_canopy_built: int = -1
var _crossing_landscape: CrossingLandscape
var _crossing_ground: ShaderMaterial
var _min_height: float = INF
var _interior_light: OmniLight3D
var _grass_seen: Dictionary = {}
var stat_terrain_skipped: int = 0
var _t_interior: int = 0


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	env = EnvSystem.new()
	env.name = "EnvSystem"
	env.strikes_from_state = true   # EnvState.lightning = km of a core strike
	add_child(env)
	terrain = TerrainRenderer.new()
	terrain.name = "TerrainRenderer"
	terrain.material = MaterialLibrary.terrain_material()
	# Water surfaces come from the WATER section (sea, lakes, rivers); the
	# terrain's flat per-chunk quad is not used on the core.
	terrain.water_material = null
	water = WaterSystem.new()
	water.name = "Water"
	water.material = MaterialLibrary.water_material()
	add_child(water)
	add_child(terrain)
	terrain.set_origin(origin)
	terrain.chunk_built.connect(_on_terrain_built)
	vegetation = VegetationSystem.new()
	vegetation.name = "VegetationSystem"
	add_child(vegetation)
	canopy = CanopyMap.new()
	canopy.name = "CanopyMap"
	add_child(canopy)
	vegetation.instance_destroyed.connect(canopy.destroy_instance)
	grass = GrassField.new()
	grass.name = "GrassField"
	grass.terrain = terrain
	grass.canopy = canopy
	add_child(grass)
	canopy.chunk_ready.connect(grass.invalidate_chunk)
	roads = RoadMeshes.new()
	roads.name = "RoadMeshes"
	add_child(roads)
	debris = DebrisSystem.new()
	debris.name = "Debris"
	debris.world = self
	add_child(debris)
	buildings = BuildingSystem.new()
	buildings.name = "Buildings"
	buildings.world = self
	buildings.debris = debris
	add_child(buildings)
	debris.settled.connect(buildings.on_debris_settled)
	debris.released_to_static.connect(buildings.on_debris_released)
	props = PropSystem.new()
	props.name = "Props"
	props.world = self
	add_child(props)
	shelter = ShelterMap.new()
	shelter.name = "ShelterMap"
	shelter.buildings = buildings
	add_child(shelter)
	furniture = StreetFurniture.new()
	furniture.name = "StreetFurniture"
	furniture.env = env
	add_child(furniture)
	traffic = VehicleTraffic.new()
	traffic.name = "VehicleTraffic"
	traffic.world = self
	add_child(traffic)
	terrain.chunk_built.connect(traffic.terrain_changed)
	people = PeopleSystem.new()
	people.name = "People"
	add_child(people)
	_interior_light = OmniLight3D.new()
	_interior_light.name = "InteriorBounce"
	_interior_light.omni_range = 7.0
	_interior_light.light_energy = 0.6
	_interior_light.light_color = Color(1.0, 0.93, 0.82)
	_interior_light.shadow_enabled = false
	_interior_light.visible = false
	add_child(_interior_light)
	audio = AudioSystem.new()
	audio.name = "Audio"
	audio.world = self
	add_child(audio)
	if _settings != null:
		_settings.changed.connect(_apply_settings)
	_apply_settings()


## Bounded worlds end at size_m: a far ground plane (canopy-coloured) keeps
## the horizon from showing the empty sky below it. Its height follows the
## lowest terrain seen so it never covers the world's own ground.
func _build_horizon() -> void:
	var size_m: float = float(config.get("size_m", info.get("size_m", 0.0)))
	if size_m <= 0.0 or _horizon != null:
		return
	_horizon = MeshInstance3D.new()
	_horizon.name = "HorizonGround"
	var pm := PlaneMesh.new()
	pm.size = Vector2(60000.0, 60000.0)
	_horizon.mesh = pm
	# Plane and ring share one look: canopy colour, lit as level ground (the
	# ring's normals face up too), fog does the aerial perspective.
	var m := ShaderMaterial.new()
	m.shader = preload("res://terrain/horizon.gdshader")
	_horizon_mat = m
	_horizon.material_override = m
	_horizon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_horizon)
	# A ring wall just inside the camera's far plane, from the horizon plane up
	# to eye height, follows the camera: with the plane it covers everything
	# below the horizon (the plane alone ends at the far plane, leaving a band
	# of lower sky from high viewpoints); fog blends both into the haze.
	_horizon_ring = MeshInstance3D.new()
	_horizon_ring.name = "HorizonRing"
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 48
	cm.rings = 1
	_horizon_ring.mesh = cm
	# The ring wall has no mottle (it would streak vertically).
	_horizon_ring_mat = m.duplicate()
	_horizon_ring_mat.set_shader_parameter("ring", true)
	_horizon_ring.material_override = _horizon_ring_mat
	_horizon_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_horizon_ring.extra_cull_margin = 1.0e6
	add_child(_horizon_ring)
	_place_horizon()


## Install the optional overview mesh once. Keep the horizon ground and
## ring for the outer world boundary and worlds without an overview.
func set_crossing_landscape(built: Dictionary) -> void:
	if _crossing_landscape != null or _horizon == null or built.is_empty():
		return
	_crossing_landscape = CrossingLandscape.new()
	_crossing_landscape.name = "CrossingLandscape"
	var density: float = clampf(float(config.get("vegetation_density", 0.0)), 0.0, 1.0)
	_crossing_landscape.setup(built, terrain, density)
	if _crossing_ground != null:
		_crossing_ground.set_shader_parameter("crossing_tree_density", density)
	add_child(_crossing_landscape)
	if _crossing_ground != null and built.has("road"):
		var profile: PackedByteArray = built["road"]
		if not profile.is_empty():
			var img := Image.create_from_data(CrossingLandscape.ROAD_SAMPLES, 1, false, Image.FORMAT_RGBAH, profile)
			_crossing_ground.set_shader_parameter("road_profile", ImageTexture.create_from_image(img))
			_crossing_ground.set_shader_parameter("road_span", 2.0 * CrossingLandscape.HALF)
	_min_height = minf(_min_height, float(built["min_height"]))
	_place_horizon()


## Start the background landscape independently of the map. Only bounded
## worlds have a horizon plane to extend into the distance.
func start_distant_terrain() -> void:
	# Highland Crossing builds its own overview with terrain and roads.
	if _horizon == null or distant_terrain != null or CrossingLandscape.enabled(config):
		return
	distant_terrain = DistantTerrain.new()
	distant_terrain.name = "DistantTerrain"
	add_child(distant_terrain)
	distant_terrain.height_range_changed.connect(_on_distant_height)
	distant_terrain.setup(client, terrain, _horizon_mat)


func _on_distant_height(low: float) -> void:
	_min_height = minf(_min_height, low)
	_place_horizon()


## Horizon land colour (linear) for a mean tree cover: the terrain's far
## meadow colour and far forest-carpet colour (terrain.gdshader) mixed.
static func horizon_land_color(cover: float) -> Color:
	var meadow: Color = GroundCover.card_mean_linear()
	var carpet: Color = Color(0.15, 0.22, 0.095).srgb_to_linear()
	return meadow.lerp(carpet, clampf(cover * 1.2, 0.0, 1.0))


func _update_horizon_ring() -> void:
	if _horizon_mat != null and canopy.stat_built != _horizon_canopy_built:
		_horizon_canopy_built = canopy.stat_built
		var c: Color = horizon_land_color(canopy.mean_cover())
		_horizon_mat.set_shader_parameter("land_color", Vector3(c.r, c.g, c.b))
		var mottle: float = clampf(canopy.mean_cover() * 1.5, 0.0, 1.0)
		_horizon_mat.set_shader_parameter("mottle", mottle)
		if distant_terrain != null:
			distant_terrain.set_land_color(c, mottle)
		if _horizon_ring_mat != null:
			_horizon_ring_mat.set_shader_parameter("land_color", Vector3(c.r, c.g, c.b))
			_horizon_ring_mat.set_shader_parameter("mottle", mottle)
	if _horizon_ring == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		_horizon_ring.visible = false
		return
	var h0: float = _horizon.position.y
	var top: float = cam.global_position.y
	var r: float = minf(cam.far * 0.92, 25000.0)
	_horizon_ring.visible = top > h0 + 1.0
	if _horizon_ring.visible:
		_horizon_ring.global_transform = Transform3D(Basis.from_scale(Vector3(r, top - h0, r)), Vector3(cam.global_position.x, (h0 + top) * 0.5, cam.global_position.z))


## Horizon ring placement (tests): [radius, bottom y, top y] or [] when hidden.
func horizon_ring_extent() -> Array:
	if _horizon_ring == null or not _horizon_ring.visible:
		return []
	var xf: Transform3D = _horizon_ring.global_transform
	var s: Vector3 = xf.basis.get_scale()
	return [s.x, xf.origin.y - s.y * 0.5, xf.origin.y + s.y * 0.5]


func _place_horizon() -> void:
	if _horizon == null:
		return
	var h: float = (_min_height - 3.0) if _min_height < INF else float(spawn_world[1]) - 30.0
	_horizon.position = Vector3(-origin.x, h, -origin.z)
	if CrossingLandscape.enabled(config):
		var offset := Vector2(origin.x, 1.0)
		_horizon_mat.set_shader_parameter("crossing_origin", offset)
		_horizon_ring_mat.set_shader_parameter("crossing_origin", offset)
		if _crossing_ground != null:
			_crossing_ground.set_shader_parameter("road_origin", Vector2(origin.x, origin.z))
	if _crossing_landscape != null:
		_crossing_landscape.position = -origin
		_crossing_landscape.reset_physics_interpolation()
	if distant_terrain != null:
		distant_terrain.set_floor_height(h)


func _apply_settings() -> void:
	if _settings == null:
		return
	terrain.budget_ms = _settings.get_f("mesh_budget_ms")
	buildings.budget_ms = _settings.get_f("mesh_budget_ms")
	buildings.small_details = _settings.get_f("lod_threshold") <= 1.0
	buildings.spawn_budget_ms = _settings.get_f("mesh_budget_ms")
	apply_budget_ms = maxf(1.0, _settings.get_f("mesh_budget_ms"))
	load_radius = _settings.get_f("terrain_radius")
	var vd: float = _settings.get_f("view_distance")
	buildings.exterior_range = vd
	roads.view_distance = minf(vd, 900.0)
	var cap: int = int(_settings.get_value("debris_cap", 64))
	debris.max_active = cap
	debris.max_bodies = cap * 4
	apply_fidelity()
	if client != null:
		client.drain_budget_ms = maxf(1.0, _settings.get_f("mesh_budget_ms"))


## Sizes the local simulation by the world's fidelity levels (WorldInfo
## `fidelity`): physics tick rate, simulated body budget (never above the
## quality setting `debris_cap`), CCD for debris; destruction: debris bodies
## or vanishing pieces, fragments per destroyed component, fragment lifetime.
func apply_fidelity() -> void:
	var ph: Dictionary = fidelity.get("physics", {}) if fidelity.get("physics") is Dictionary else {}
	var de: Dictionary = fidelity.get("destruction", {}) if fidelity.get("destruction") is Dictionary else {}
	if ph.has("tick_hz") and is_inside_tree():
		Engine.physics_ticks_per_second = clampi(int(ph["tick_hz"]), 10, 480)
		Engine.max_physics_steps_per_frame = maxi(8, Engine.physics_ticks_per_second / 15)
	if ph.has("max_active_bodies"):
		debris.max_active = mini(debris.max_active, maxi(int(ph["max_active_bodies"]), 1))
		debris.max_bodies = maxi(debris.max_bodies, debris.max_active)
	debris.ccd_debris = bool(ph.get("ccd_debris", false))
	if de.has("debris_bodies"):
		buildings.debris_bodies = bool(de["debris_bodies"])
	if de.has("damaged_visuals"):
		buildings.damaged_visuals = bool(de["damaged_visuals"])
	if de.has("fragments_per_component"):
		debris.fragments_per_component = maxi(int(de["fragments_per_component"]), 0)
	if de.has("fragment_lifetime_s"):
		var ms: int = int(float(de["fragment_lifetime_s"]) * 1000.0)
		debris.fragment_rest_ms = ms
		debris.fragment_max_ms = maxi(ms * 2, 2000)


func _exit_tree() -> void:
	# The world's physics tick leaves with it.
	if not fidelity.is_empty() and _settings != null:
		Engine.physics_ticks_per_second = _settings.get_i("physics_hz")
		Engine.max_physics_steps_per_frame = maxi(8, Engine.physics_ticks_per_second / 15)


## Called once WorldInfo arrived (ok). Connects the client signals.
func setup(p_client: SimClient, world_info_json: Dictionary, config_json: Dictionary) -> void:
	client = p_client
	info = world_info_json
	config = config_json
	env.highland_crossing = CrossingLandscape.enabled(config)
	grass.crossing_stones = env.highland_crossing
	grass.stone_seed = int(config.get("seed", 7))
	if env.highland_crossing:
		# Chunks share the material within this world, never with another
		# save or a new seed opened later in the same process.
		_crossing_ground = terrain.material.duplicate() as ShaderMaterial
		terrain.material = _crossing_ground
		shelter.garden_terrain = terrain
		terrain.chunk_built.connect(shelter.terrain_changed)
		terrain.chunk_dropped.connect(shelter.terrain_changed)
	# Chunk surfaces keep the material RID from their first upload, so
	# isolate the regional uniforms before streaming begins.
	if info.get("region", {}).get("version") == 1:
		region_ground = MaterialLibrary.terrain_material().duplicate() as ShaderMaterial
		terrain.material = region_ground
	for m: Dictionary in info.get("materials", []):
		materials[int(m.get("id", 0))] = m
	var fid: Variant = info.get("fidelity")
	fidelity = fid if fid is Dictionary else {}
	props.kinds = info.get("prop_kinds", [])
	var sp: Array = info.get("spawn", [0.0, 0.0, 0.0])
	spawn_world = PackedFloat64Array([float(sp[0]), float(sp[1]), float(sp[2])])
	_register_species(info.get("species", []))
	_build_horizon()
	# Start near the spawn (or the saved viewer) so float32 stays small.
	var start: PackedFloat64Array = start_position()
	set_origin_world(start[0], start[2])
	client.chunk_data.connect(_on_chunk)
	client.vehicle_batch.connect(traffic.receive)
	client.chunk_drop.connect(_on_drop)
	client.env_state.connect(_on_env)
	client.structural_update.connect(_on_structural)
	client.stats_received.connect(_on_stats)
	# Before every commit (Save, snapshot clone, quit, the core's autosave
	# request) the client reports the debris still moving.
	client.before_commit.connect(debris.report_in_flight)
	people.setup(self, client)
	_apply_settings()
	if _settings == null:
		apply_fidelity()


## Where the player starts: the saved viewer of a loaded world, else the spawn.
func start_position() -> PackedFloat64Array:
	var v: Variant = info.get("viewer")
	if v is Dictionary and (v as Dictionary).has("pos"):
		var p: Array = v["pos"]
		if p.size() == 3 and (float(p[0]) != 0.0 or float(p[2]) != 0.0 or float(p[1]) != 0.0):
			return PackedFloat64Array([float(p[0]), float(p[1]), float(p[2])])
	return spawn_world


func _register_species(core_species: Array) -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var mapped: Array[VegetationSpecies] = VegetationLibrary.from_core_species(core_species, lib) if not core_species.is_empty() else lib
	for s: VegetationSpecies in mapped:
		# The core's ground plants (grass / fern / reed) draw the same scanned
		# ground-cover cards as the grass field.
		if s.kind == VegetationMeshGen.KIND_GRASS:
			s.lods = [GroundCover.mesh()]
		vegetation.register_species(s)
	canopy.set_species(vegetation.species)
	_bake_impostors.call_deferred()


## Wall time of the impostor bake at load (ms; it renders over a few frames).
var stat_impostor_bake_ms: float = 0.0
var impostor_from_cache: bool = false


func _bake_impostors() -> void:
	var t0: int = Time.get_ticks_msec()
	# Baked atlases from the cache when they match (no bake renders).
	impostor_from_cache = DisplayServer.get_name() != "headless" and VegetationLibrary.load_impostor_cache()
	if not impostor_from_cache:
		for id: int in vegetation.species.keys():
			if not is_inside_tree():
				return
			await (vegetation.species[id] as VegetationSpecies).bake_impostor(get_tree())
		if VegetationSpecies.impostor_all_baked(VegetationLibrary.SPECS.size()):
			VegetationLibrary.store_impostor_cache()
	stat_impostor_bake_ms = Time.get_ticks_msec() - t0
	_species_ready = true
	if is_inside_tree():
		vegetation.rebuild_all()


# --- coordinates ---------------------------------------------------------------------

func world_to_local(x: float, y: float, z: float) -> Vector3:
	return Vector3(float(x - origin.x), float(y - origin.y), float(z - origin.z))


func local_to_world(p: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([float(p.x) + origin.x, float(p.y) + origin.y, float(p.z) + origin.z])


func chunk_of_local(p: Vector3) -> Vector2i:
	return Vector2i(floori((float(p.x) + origin.x) / 64.0), floori((float(p.z) + origin.z) / 64.0))


## Moves the floating origin to the chunk corner nearest (x, z) (world).
func set_origin_world(x: float, z: float) -> void:
	var o := Vector3(roundf(x / 64.0) * 64.0, 0.0, roundf(z / 64.0) * 64.0)
	_shift_origin(o - origin)


func _shift_origin(shift: Vector3) -> void:
	if shift == Vector3.ZERO:
		return
	origin += shift
	terrain.set_origin(origin)
	if distant_terrain != null:
		distant_terrain.rebase()
	if region_ground != null:
		region_ground.set_shader_parameter("region_origin", Vector2(origin.x, origin.z))
	vegetation.set_origin(origin)
	grass.clear()
	roads.set_origin(origin)
	buildings.set_origin(origin)
	furniture.set_origin(origin)
	traffic.rebase(shift)
	water.set_origin(origin)
	shelter.rebase()
	debris.rebase(shift)
	props.rebase(shift)
	people.rebase(shift)
	_place_horizon()
	if viewer != null:
		if viewer.has_method("rebase"):
			viewer.call("rebase", shift)
		else:
			viewer.global_position -= shift
			viewer.reset_physics_interpolation()
	stat_rebases += 1
	origin_shifted.emit(shift)


func _check_rebase() -> void:
	if viewer == null:
		return
	var p: Vector3 = viewer.global_position
	if absf(p.x) > rebase_distance or absf(p.z) > rebase_distance:
		var shift := Vector3(roundf(p.x / 64.0) * 64.0, 0.0, roundf(p.z / 64.0) * 64.0)
		_shift_origin(shift)


func has_ground_collision(local_p: Vector3) -> bool:
	var k: Vector2i = chunk_of_local(local_p)
	return terrain.get_body(k.x, k.y).is_valid()


func material_props(id: int) -> Dictionary:
	return materials.get(id, {})


func phys_material(id: int) -> PhysicsMaterial:
	var pm: PhysicsMaterial = _phys.get(id)
	if pm == null:
		pm = PhysicsMaterial.new()
		var m: Dictionary = material_props(id)
		pm.friction = float(m.get("friction", 0.6))
		pm.bounce = float(m.get("restitution", 0.1))
		_phys[id] = pm
	return pm


# --- frame loop ----------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta, t0)
	FrameProbe.end(&"sim_world.proc", t0)


func _process_body(_delta: float, start: int = 0) -> void:
	if client == null:
		return
	_check_rebase()
	var trace := start > 0
	var rebased := Time.get_ticks_usec() if trace else 0
	shelter.viewer = viewer
	var sent := false
	if viewer != null:
		# Add as float64 scalars, as in local_to_world. Adding the Vector3s
		# would lose sub-metre movement at a distant floating origin.
		var p := viewer.global_position
		sent = client.set_viewer(float(p.x) + origin.x, float(p.y) + origin.y, float(p.z) + origin.z, load_radius, detail_radius)
		terrain.focus = p
	var viewed := Time.get_ticks_usec() if trace else 0
	var queued := _queue.size() if trace else 0
	var chunks := stat_chunks_applied
	_apply_pending(apply_budget_ms, trace)
	var applied := Time.get_ticks_usec() if trace else 0
	_update_horizon_ring()
	var horizon := Time.get_ticks_usec() if trace else 0
	var now: int = Time.get_ticks_msec()
	if viewer != null and now - _t_interior > 200:
		_t_interior = now
		_update_interior_light()
	var interior := Time.get_ticks_usec() if trace else 0
	var request_start := 0
	if now - _t_stats >= stats_interval_ms and client.is_ready():
		_t_stats = now
		if trace:
			request_start = Time.get_ticks_usec()
		client.get_stats()
	if trace:
		# Counts are nested inside sim_world.proc, never more frame time.
		var done := Time.get_ticks_usec()
		FrameProbe.count(&"world_start_us", start)
		FrameProbe.count(&"world_rebase_us", rebased - start)
		FrameProbe.count(&"world_viewer_us", viewed - rebased)
		FrameProbe.count(&"world_pending_us", applied - viewed)
		FrameProbe.count(&"world_horizon_us", horizon - applied)
		FrameProbe.count(&"world_interior_us", interior - horizon)
		FrameProbe.count(&"world_stats_us", done - interior)
		# The check runs every frame. Only time a real get_stats call,
		# including one that finishes in the same microsecond.
		if request_start > 0:
			FrameProbe.count(&"world_stats_request_us", done - request_start)
		FrameProbe.count(&"world_viewer_sent", int(sent))
		FrameProbe.count(&"world_queue_before", queued)
		FrameProbe.count(&"world_queue_after", _queue.size())
		FrameProbe.count(&"world_applied", stat_chunks_applied - chunks)


func _on_chunk(ch: SimChunkData) -> void:
	if not ThreadGuard.main("SimWorld._on_chunk"):
		return
	var key: Vector2i = ch.key()
	_known[key] = {"lod": ch.lod, "detail": ch.detail, "version": ch.version}
	if ch.has_terrain and not _terrain_unchanged(ch.terrain):
		terrain.submit_chunk(ch.terrain)
		var lo: float = INF
		var hs: PackedFloat32Array = ch.terrain.heights
		for hi: int in range(0, hs.size(), 13):
			lo = minf(lo, hs[hi])
		if lo < _min_height:
			_min_height = lo
			_place_horizon()
	var old: SimChunkData = _queue.get(key)
	if old != null:
		_merge_older(ch, old)
	_queue[key] = ch


## StructuralUpdate, in wire order with the queued chunk data: ChunkData
## sections wait in the budgeted queue while updates arrive at once, so a
## chunk received before this update (older content) is applied first; it
## would otherwise overwrite the newer states when the queue reaches it.
## That is also the case of a building whose first chunk is still queued
## (the update used to be dropped as "unknown building").
func _on_structural(building: int, comps: PackedInt32Array, states: PackedByteArray) -> void:
	var known: Variant = buildings.chunk_key_of(building)
	var key: Variant = null
	if known != null:
		if _queue.has(known) and (_queue[known] as SimChunkData).has_buildings:
			key = known
	else:
		for k: Vector2i in _queue:
			var q: SimChunkData = _queue[k]
			if q.has_buildings:
				for b: SimBuilding in q.buildings:
					if b.id == building:
						key = k
						break
			if key != null:
				break
	if key != null:
		var ch: SimChunkData = _queue[key]
		_queue.erase(key)
		_apply(ch)
		stat_applied_for_order += 1
	buildings.apply_structural(building, comps, states)


## A re-issued chunk (version bump for a building / prop change) often carries
## identical terrain: keep the built mesh and collision instead of rebuilding.
func _terrain_unchanged(t: TerrainChunkData) -> bool:
	var cur: TerrainChunkData = terrain.get_chunk_data(t.cx, t.cz)
	if cur == null or cur.lod != t.lod or cur.n != t.n:
		return false
	if cur.heights == t.heights and cur.splat == t.splat and cur.aux == t.aux and cur.normals == t.normals and (cur.water_level == t.water_level or (is_nan(cur.water_level) and is_nan(t.water_level))):
		cur.version = t.version
		stat_terrain_skipped += 1
		return true
	return false


static func _merge_older(ch: SimChunkData, old: SimChunkData) -> void:
	if not ch.has_meshes and old.has_meshes:
		ch.has_meshes = true
		ch.meshes = old.meshes
	if not ch.has_buildings and old.has_buildings:
		ch.has_buildings = true
		ch.buildings = old.buildings
		if not ch.has_debris and old.has_debris:
			ch.has_debris = true
			ch.debris_building = old.debris_building
			ch.debris_component = old.debris_component
			ch.debris_pos = old.debris_pos
			ch.debris_rot = old.debris_rot
		if not ch.has_moving and old.has_moving:
			ch.has_moving = true
			ch.moving_building = old.moving_building
			ch.moving_component = old.moving_component
			ch.moving_pos = old.moving_pos
			ch.moving_rot = old.moving_rot
			ch.moving_lin = old.moving_lin
			ch.moving_ang = old.moving_ang
			ch.moving_flags = old.moving_flags
	if not ch.has_vegetation and old.has_vegetation:
		ch.has_vegetation = true
		ch.vegetation = old.vegetation
	if not ch.has_props and old.has_props:
		ch.has_props = true
		ch.prop_ids = old.prop_ids
		ch.prop_kinds = old.prop_kinds
		ch.prop_flags = old.prop_flags
		ch.prop_pos = old.prop_pos
		ch.prop_rot = old.prop_rot
	if not ch.has_water and old.has_water:
		ch.has_water = true
		ch.water_n = old.water_n
		ch.water_levels = old.water_levels
		ch.water_kinds = old.water_kinds
	if not ch.has_points and old.has_points:
		ch.has_points = true
		ch.point_kinds = old.point_kinds
		ch.point_pos = old.point_pos
		ch.point_yaw = old.point_yaw


func _apply_pending(budget: float, trace: bool = false) -> void:
	if _queue.is_empty():
		stat_apply_ms = 0.0
		return
	var t0: int = Time.get_ticks_usec()
	var keys: Array = _queue.keys()
	if keys.size() > 1:
		var vc: Vector2i = chunk_of_local(viewer.global_position) if viewer != null else Vector2i.ZERO
		keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a - vc).length_squared() < (b - vc).length_squared())
	for key: Vector2i in keys:
		var ch: SimChunkData = _queue[key]
		_queue.erase(key)
		_apply(ch, trace)
		if float(Time.get_ticks_usec() - t0) * 0.001 >= budget:
			break
	stat_apply_ms = float(Time.get_ticks_usec() - t0) * 0.001
	stat_apply_ms_max = maxf(stat_apply_ms_max, stat_apply_ms)


# Section times belong to the budgeted queue only when called from _process.
# The ordering flush in _on_structural is part of client dispatch instead.
const APPLY_COUNTERS := {
	"vegetation": &"apply_vegetation_us", "meshes": &"apply_meshes_us", "buildings": &"apply_buildings_us",
	"points": &"apply_points_us", "water": &"apply_water_us", "props": &"apply_props_us",
}


func _apply(ch: SimChunkData, trace: bool = false) -> void:
	if not ThreadGuard.main("SimWorld._apply"):
		return
	var key: Vector2i = ch.key()
	var t: int = Time.get_ticks_usec()
	if ch.has_vegetation:
		vegetation.set_chunk(key.x, key.y, ch.vegetation)
		canopy.set_chunk(key.x, key.y, ch.vegetation)
		t = _section_time("vegetation", t, trace)
	if ch.has_meshes:
		roads.set_chunk(key, ch.meshes)
		t = _section_time("meshes", t, trace)
	if ch.has_buildings or ch.has_debris or ch.has_moving:
		buildings.set_chunk(ch)
		t = _section_time("buildings", t, trace)
	if ch.has_points:
		var ground: TerrainChunkData = ch.terrain if ch.has_terrain else terrain.get_chunk_data(key.x, key.y)
		furniture.set_chunk(key, ch.point_kinds, ch.point_pos, ch.point_yaw, ground)
		t = _section_time("points", t, trace)
	if ch.has_water:
		water.set_chunk(key, ch.water_n, ch.water_levels)
		t = _section_time("water", t, trace)
	if ch.has_props:
		props.set_chunk(key, ch)
		t = _section_time("props", t, trace)
	stat_chunks_applied += 1
	chunk_applied.emit(key)


func _section_time(kind: String, t0: int, trace: bool) -> int:
	var now: int = Time.get_ticks_usec()
	if trace:
		FrameProbe.count(APPLY_COUNTERS[kind], now - t0)
	var ms: float = (now - t0) * 0.001
	if ms > float(stat_apply_section_max_ms.get(kind, 0.0)):
		stat_apply_section_max_ms[kind] = ms
	return now


## Applies everything queued now (tests, loading screen).
func flush() -> void:
	_apply_pending(1e9)
	terrain.flush()
	vegetation.flush()
	canopy.flush()
	water.flush()
	buildings.flush()


## Inside a building (a building component above the viewer) a soft light
## follows the viewer: interiors have no lamps and would otherwise only get
## blue sky ambient through the windows.
func _update_interior_light() -> void:
	var p: Vector3 = viewer.global_position
	var q := PhysicsRayQueryParameters3D.create(p, p + Vector3(0, 6.0, 0), 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	var inside: bool = not hit.is_empty() and hit.get("collider") == buildings
	viewer_inside = inside
	_interior_light.visible = inside
	if inside:
		_interior_light.global_position = (p + (hit["position"] as Vector3)) * 0.5


func _on_drop(cx: int, cz: int) -> void:
	var key := Vector2i(cx, cz)
	_queue.erase(key)
	_known.erase(key)
	_grass_seen.erase(key)
	terrain.drop_chunk(cx, cz)
	vegetation.drop_chunk(cx, cz)
	canopy.drop_chunk(cx, cz)
	roads.drop_chunk(key)
	buildings.drop_chunk(key)
	furniture.drop_chunk(key)
	traffic.terrain_changed(key)
	water.drop_chunk(key)
	props.drop_chunk(key)
	stat_drops += 1


## Forgets every chunk (snapshot restore, load in place): the core re-streams.
func drop_all() -> void:
	for key: Vector2i in terrain.loaded_keys():
		_on_drop(key.x, key.y)
	for key: Vector2i in _known.keys():
		_on_drop(key.x, key.y)
	_queue.clear()
	buildings.clear()
	props.clear()
	debris.release_all()


func _on_env(s: EnvState) -> void:
	var first: bool = last_env == null
	last_env = s
	if first:
		env.snap_state(s)
	else:
		env.apply_state(s)
	env_received.emit(s)


func _on_stats(json_text: String) -> void:
	core_stats_json = json_text
	var d: Variant = JSON.parse_string(json_text)
	if d is Dictionary:
		core_stats = d


func _on_terrain_built(key: Vector2i) -> void:
	var td: TerrainChunkData = terrain.get_chunk_data(key.x, key.y)
	if td != null:
		canopy.set_terrain(td)
		furniture.refresh_terrain(key, td)
	# An edited chunk replaced its collision: keep the player and props on top.
	if viewer is CharacterBody3D:
		var p: Vector3 = viewer.global_position
		if chunk_of_local(p) == key:
			var h: float = terrain.height_at(p.x, p.z)
			if not is_nan(h) and p.y < h - 0.05:
				viewer.global_position.y = h + 0.05
				(viewer as CharacterBody3D).velocity.y = maxf((viewer as CharacterBody3D).velocity.y, 0.0)
	props.lift_above_terrain(key)
	# First build: grass fills in by itself; later builds changed the surface
	# (identical re-issues are not rebuilt, see _terrain_unchanged).
	var first: bool = not _grass_seen.has(key)
	_grass_seen[key] = true
	if not first and is_instance_valid(grass):
		var c := Vector3((key.x + 0.5) * 64.0, 0.0, (key.y + 0.5) * 64.0) - origin
		grass.invalidate_around(c, 48.0)


## Loaded state summary (diagnostics overlay, tests).
func summary() -> String:
	return "chunks %d (build %d, queue %d)  buildings %d (%d inst, %d shapes, build %d)  props %d  debris %d/%d act  roads %d  points %d  veg %d  people %d (near %d, crowd %d, %.2f ms)  origin %.0f,%.0f" % [
		terrain.loaded_keys().size(), terrain.pending_count(), _queue.size(), buildings.building_count(), buildings.stat_instances,
		buildings.stat_shapes, buildings.pending_count(), props.count(), debris.debris_count(), debris.active_count(),
		roads.chunk_count(), furniture.item_count(), vegetation.instance_count(), people.count(), people.stat_near, people.stat_crowd, people.stat_update_ms, origin.x, origin.z]
