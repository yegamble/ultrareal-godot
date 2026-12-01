class_name SandboxWorld
extends Node3D
## PRESENTATION TEST WORLD (no Go core): wires the presentation systems to
## local stand-in data sources exactly the way the sim client will wire them
## to core frames:
##   EnvDriver --EnvState--> EnvSystem
##   LocalChunkStreamer --TerrainChunkData--> TerrainRenderer (+ GrassField)
##                      --VEGETATION dict--> VegetationSystem
## and adds a physics test area (rigid bodies of real densities) on the plateau.

signal ready_for_play

@export var world_seed: int = 1
@export var spawn_props: bool = true

var env: EnvSystem
var env_driver: EnvDriver
var terrain: TerrainRenderer
var streamer: LocalChunkStreamer
var heightfield: LocalHeightfield
var vegetation: VegetationSystem
var grass: GrassField
var props_root: Node3D
var _settings: Node
var _species_ready: bool = false


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	env = EnvSystem.new()
	env.name = "EnvSystem"
	add_child(env)
	env_driver = EnvDriver.new()
	env_driver.name = "EnvDriver"
	add_child(env_driver)
	env_driver.state_changed.connect(env.apply_state)
	env.snap_state(env_driver.state)

	terrain = TerrainRenderer.new()
	terrain.name = "TerrainRenderer"
	terrain.material = MaterialLibrary.terrain_material()
	terrain.water_material = MaterialLibrary.water_material()
	add_child(terrain)
	terrain.set_origin(Vector3.ZERO)

	vegetation = VegetationSystem.new()
	vegetation.name = "VegetationSystem"
	add_child(vegetation)
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	for s: VegetationSpecies in lib:
		vegetation.register_species(s)

	grass = GrassField.new()
	grass.name = "GrassField"
	grass.terrain = terrain
	grass.tuft = vegetation.species[VegetationLibrary.GRASS_TUFT]
	add_child(grass)
	terrain.chunk_built.connect(_on_chunk_built)

	heightfield = LocalHeightfield.new(world_seed)
	streamer = LocalChunkStreamer.new()
	streamer.name = "LocalChunkStreamer"
	streamer.source = heightfield
	streamer.renderer = terrain
	streamer.vegetation_sink = vegetation.set_chunk
	streamer.vegetation_drop = vegetation.drop_chunk
	var seed_copy: int = world_seed
	streamer.vegetation_generator = func(d: TerrainChunkData) -> Dictionary:
		return VegetationLibrary.scatter_local(d, seed_copy)
	add_child(streamer)

	props_root = Node3D.new()
	props_root.name = "Props"
	add_child(props_root)

	if _settings != null:
		_settings.changed.connect(_apply_settings)
	_apply_settings()
	if spawn_props:
		spawn_default_props()
	_bake_impostors.call_deferred()


func spawn_default_props() -> void:
	for c: Node in props_root.get_children():
		c.queue_free()
	var hf: LocalHeightfield = heightfield
	var nz: Array[FastNoiseLite] = hf._noises()
	SandboxProps.spawn_test_area(props_root, Vector3(0.0, 0.0, 12.0), func(x: float, z: float) -> float: return hf.height_at(x, z, nz))


func _apply_settings() -> void:
	if _settings == null:
		return
	terrain.budget_ms = _settings.get_f("mesh_budget_ms")
	streamer.load_radius = _settings.get_f("terrain_radius")
	var leaf: ShaderMaterial = (vegetation.species[VegetationLibrary.GRASS_TUFT] as VegetationSpecies).leaf_material
	leaf.set_shader_parameter("fade_start", _settings.get_f("grass_radius") * 0.6)
	leaf.set_shader_parameter("fade_end", _settings.get_f("grass_radius"))


func _bake_impostors() -> void:
	for id: int in vegetation.species:
		await (vegetation.species[id] as VegetationSpecies).bake_impostor(get_tree())
	_species_ready = true
	vegetation.rebuild_all()


func _process(_delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		streamer.viewer = cam.global_position + terrain.origin
		terrain.focus = cam.global_position


## True once the terrain around the viewer is generated and built.
func is_streaming_idle() -> bool:
	return streamer.is_idle() and terrain.pending_count() == 0


func spawn_position() -> Vector3:
	var h: float = heightfield.height_at(0.0, 24.0, heightfield._noises())
	return Vector3(0.0, h + 0.2, 24.0) # facing -Z (yaw 0) looks at the test area


# --- WorldInteraction for the player tools (local implementation) -------------------

func apply_terrain_edit(pos: Vector3, radius: float, delta: float) -> void:
	var wpos: Vector3 = pos + terrain.origin
	heightfield.add_edit(wpos, radius, delta)
	streamer.mark_dirty(LocalHeightfield.chunks_in_radius(wpos, radius))


func _on_chunk_built(key: Vector2i) -> void:
	var d: TerrainChunkData = terrain.get_chunk_data(key.x, key.y)
	if d != null and d.version > 1 and is_instance_valid(grass):
		var c := Vector3((key.x + 0.5) * TerrainChunkData.CHUNK_SIZE_M, 0.0, (key.y + 0.5) * TerrainChunkData.CHUNK_SIZE_M) - terrain.origin
		grass.invalidate_around(c, TerrainChunkData.CHUNK_SIZE_M * 0.75)
