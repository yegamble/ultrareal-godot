extends TestCase
## Wire order between budgeted chunk application and StructuralUpdate
## (docs/reports/game-stability.md, item 4). ChunkData sections are applied
## from a budgeted queue, StructuralUpdate at once; a chunk received BEFORE an
## update but applied AFTER it used to overwrite the newer component states
## with older ones (seen in test_sim_e2e: "40: 0->1 after reload"; traced live:
## a queued chunk turned nine removed components back to detached).


static func _bld(id: int, n: int) -> SimBuilding:
	var b := SimBuilding.new()
	b.id = id
	b.ox = 10.0
	b.oz = 10.0
	var raw := PackedByteArray()
	raw.resize(SimProto.COMPONENT_BYTES * n)
	for i: int in n:
		var o: int = i * SimProto.COMPONENT_BYTES
		raw[o] = SimBuilding.KIND_WALL
		raw[o + 1] = 4
		raw[o + 2] = 0   # intact
		raw.encode_float(o + 4, float(i) * 3.0)   # px
		raw.encode_float(o + 8, 1.5)              # py
		raw.encode_float(o + 20, 2.0)
		raw.encode_float(o + 24, 2.6)
		raw.encode_float(o + 28, 0.3)
		raw.encode_float(o + 32, 1.0)
		raw.encode_float(o + 36, 900.0)
	b.set_components(raw)
	return b


static func _chunk(version: int, b: SimBuilding) -> SimChunkData:
	var ch := SimChunkData.new()
	ch.version = version
	ch.detail = 1
	ch.has_buildings = true
	ch.buildings = [b]
	return ch


## A chunk queued before the update must not undo it when applied after it.
func test_queued_chunk_does_not_undo_a_later_structural_update() -> void:
	var w := SimWorld.new()
	add(w)
	await frames(1)
	w._on_chunk(_chunk(1, _bld(5, 3)))
	w.flush()
	check_eq(w.buildings.get_building(5).states, PackedByteArray([0, 0, 0]), "first chunk applied")
	w._on_chunk(_chunk(2, _bld(5, 3)))   # older content, still queued (budgeted apply)
	check(w._queue.size() == 1, "second chunk queued, not applied yet")
	w._on_structural(5, PackedInt32Array([1]), PackedByteArray([1]))   # newer: component 1 damaged
	w._apply_pending(1e9)
	check_eq(w.buildings.get_building(5).states[1], 1, "the update survives the older queued chunk")
	check(w._queue.is_empty(), "queue drained")


## An update for a building whose first chunk is still queued is not lost.
func test_update_for_a_building_only_in_the_queue_is_kept() -> void:
	var w := SimWorld.new()
	add(w)
	await frames(1)
	w._on_chunk(_chunk(1, _bld(9, 2)))
	check(w.buildings.get_building(9) == null, "building not applied yet")
	w._on_structural(9, PackedInt32Array([0]), PackedByteArray([1]))
	w._apply_pending(1e9)
	var b: SimBuilding = w.buildings.get_building(9)
	check(b != null and b.states[0] == 1, "update applied after the chunk it follows: %s" % (str(b.states) if b != null else "missing"))


## A component this client destroyed stays destroyed when a chunk generated
## before the core applied the report (state still "detached") is applied;
## traced live: nine locally destroyed pieces flipped back to detached (and
## would fall again as new bodies) until the core's echo arrived.
func test_local_destruction_survives_an_older_chunk() -> void:
	var w := SimWorld.new()
	add(w)
	await frames(1)
	w._on_chunk(_chunk(1, _bld(6, 2)))
	w.flush()
	w._on_structural(6, PackedInt32Array([1]), PackedByteArray([2]))   # detached by the core
	var cur: SimBuilding = w.buildings.get_building(6)
	cur.states[1] = BuildingSystem.STATE_REMOVED                          # destroyed here, reported
	w.buildings._locally_destroyed[BuildingSystem.dkey(6, 1)] = true
	var older := _bld(6, 2)
	older.states[1] = BuildingSystem.STATE_DETACHED                       # generated before the report
	w._on_chunk(_chunk(2, older))
	w._apply_pending(1e9)
	check_eq(w.buildings.get_building(6).states[1], BuildingSystem.STATE_REMOVED, "stays destroyed")
	# A reset (state back to intact) is still taken from the core.
	w._on_chunk(_chunk(3, _bld(6, 2)))
	w._apply_pending(1e9)
	check_eq(w.buildings.get_building(6).states[1], 0, "reset restores the component")
