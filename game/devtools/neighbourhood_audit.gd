extends SceneTree
## Recount distinct house designs and the actual submitted chunk geometry.
## Godot --headless --path game -s res://devtools/neighbourhood_audit.gd -- [seed]
## The 256 m harness radius holds streaming constant across detail settings.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var world_seed: String = args[0] if not args.is_empty() else "7"
	var tc := TestCase.new()
	tc.tree = self
	var h := SimWorldHarness.new(tc)
	var ok: bool = await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", world_seed))
	if ok:
		ok = await h.settle(90000)
	if ok:
		var bs: BuildingSystem = h.world.buildings
		bs.small_details = false
		bs.flush()
		print("suburb ", world_seed, " ", JSON.stringify(_count(bs)))
	else:
		printerr("Could not stream suburb ", world_seed, " ", tc.failures, " ", tc.skipped)
	await h.stop()
	tc.cleanup()
	# Let the mixer release its looping ambience streams after queue_free.
	await process_frame
	await create_timer(0.1).timeout
	quit(0 if ok else 1)


## Use the emitted shape, which accounts for the door type and orientation.
func _garage(b: SimBuilding, wall: float) -> int:
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_DOOR:
			var parts: Array = BuildingSystem.render_parts(b, i, Transform3D.IDENTITY, false, wall)
			var shape: int = int(parts[0][0]) % 1024
			if shape == DetailMeshes.GARAGE_DOOR or shape == BuildingArchitecture.CARRIAGE:
				return shape
	return -1


func _count(bs: BuildingSystem) -> Dictionary:
	var outlines := {}
	var facades := {}
	var homes: int = 0
	var groups: int = 0
	var instances: int = 0
	var triangles: int = 0
	for c: BuildingSystem.BChunk in bs._chunks.values():
		for b: SimBuilding in c.buildings:
			var role: String = bs.building_role(b.id)
			if role not in ["", "rental"]:
				continue
			homes += 1
			# Compare full designs at the door, independently of the camera.
			var wall: float = BuildingSystem.WALL_T[b.style & 0xff]
			var d := BuildingArchitecture.plan(b, wall, role)
			var gable: bool = not d.gables.is_empty()
			var outline: Array = [b.style >> 8, b.floors, d.canopy, d.bay >= 0, d.dormers.size(), gable]
			outlines[outline] = true
			var details: Array = [d.gable_shape if gable else 0, not d.shutters.is_empty(), not d.awnings.is_empty(), _garage(b, wall)]
			facades[outline + details] = true
		# The mesh budget, in contrast, uses actual detail at the camera.
		groups += c.group_keys.size()
		for g: int in c.group_keys.size():
			var mesh: Mesh = BuildingShapes.mesh(c.group_keys[g] % 1024)
			var count: int = c.group_data[g].keys.size()
			var indices: int = mesh.surface_get_array_index_len(0)
			instances += count
			triangles += count * (indices if indices > 0 else mesh.surface_get_array_len(0)) / 3
	return {"homes": homes, "outlines": outlines.size(), "facades": facades.size(),
			"buildings": bs.building_count(), "chunks": bs.chunk_count(),
			"groups": groups, "instances": instances, "triangles": triangles}
