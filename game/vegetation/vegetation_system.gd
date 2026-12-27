class_name VegetationSystem
extends Node3D
## Renders per-chunk vegetation instances (protocol VEGETATION section) with
## MultiMeshes on the RenderingServer and gives trees near the viewer simple
## trunk collision (static capsules on the PhysicsServer3D). No nodes per
## instance or per chunk.
##
## Instance data per chunk (see [method decode_section]):
##   species: PackedInt32Array, state: PackedByteArray (0 alive, 1 destroyed),
##   positions: PackedVector3Array (chunk-local), yaw: PackedFloat32Array (rad),
##   scale: PackedFloat32Array. Index = stable per-chunk vegetation index.
##
## LOD: chunks near the viewer are split into 32 m cells with LOD0 / LOD1
## multimeshes and visibility ranges; every chunk has a chunk-wide impostor
## multimesh for distance. Ranges come from Settings (veg_lod0/1/far).
## Species that share generated meshes (core species mapped onto one form)
## share one MultiMesh per cell and tier (grouped by VegetationSpecies.group;
## the per-species size factor is in the instance transform).
##
## Shape variants: every tree / shrub form has several variants
## (VegetationMeshGen.VARIANTS); each instance gets one from its stable hash
## (for spruce-like forms: open-grown variants unless the tree has >= 3 tree
## neighbours within 4.5 m in its chunk, then the closed-forest ones with a
## raised crown base; deterministic from the chunk's instance list).
## INSTANCE_CUSTOM.w = variant + 1. LOD0 and LOD1 draw one MultiMesh per
## variant (per group and cell); the near shadows cast every tree of a cell
## from variant 0's LOD1 mesh (one MultiMesh), the crown hull is one per
## species (built from all variants) and impostors pick the variant's baked
## cell in one atlas shared by every species (one impostor MultiMesh per
## chunk).
##
## Shadows: the drawn LOD0 / LOD1 instances cast none. Trees within the LOD0
## range cast their shadow from the LOD1 mesh (a second, shadows-only instance
## of the LOD1 MultiMesh: same crown, dappled, ~1/5 of the triangles and
## alpha-tested area), trees in the LOD1 range from the opaque crown hull
## (VegetationSpecies.shadow_mesh, shadows-only, no alpha test). Impostors cast
## none (as before).
##
## Threading: grouping the instances and filling the MultiMesh buffers (the
## per-instance GDScript work, ~10-25 ms for a forest chunk) runs on a worker
## from copies of the chunk arrays; the main thread only creates the
## RenderingServer objects when a job is done. Builds are requested, never
## waited for: a chunk marked dirty gets a job (at most [member max_jobs] at
## once, nearest first); a result that is out of date when it arrives is
## dropped and the chunk rebuilt. A chunk keeps drawing its previous
## multimeshes until the new ones replace them. Trunk collision stays
## synchronous (only near the viewer).

signal instance_destroyed(cx: int, cz: int, index: int)

const CELL: float = 32.0
## Render tiers of a chunk's MultiMesh instances (profiling and tests).
enum { TIER_IMPOSTOR, TIER_GRASS, TIER_LOD0, TIER_LOD1, TIER_SHADOW_NEAR, TIER_SHADOW_PROXY }
## Near trees cast their shadow from the LOD1 mesh (see above); false: LOD0
## casts its own (diagnosis / A-B).
var lod0_shadow_from_lod1: bool = true
## Diagnosis / A-B: draw LOD1 (and the near shadows) from one mesh holding
## every shape variant (the shader collapses the other variants' vertices)
## instead of one MultiMesh per variant. Measured more expensive (the GPU
## still transforms the collapsed vertices: 4x the LOD1 primitives), so off.
var lod1_merged_variants: bool = false

var species: Dictionary = {}   # int -> VegetationSpecies
var _groups: Dictionary = {}    # group id -> VegetationSpecies (meshes / materials of the group)
var lod0_range: float = 60.0
var lod1_range: float = 200.0
var far_range: float = 1000.0
var density: float = 1.0       # 0..1 fraction of instances shown (quality)
var crown_keep: float = 1.0    # 0..1 fraction of LOD0 crown cards drawn (quality)
var collision_radius: float = 48.0
var collision_layer: int = 2
var origin: Vector3 = Vector3.ZERO
var viewer: Vector3 = Vector3.ZERO
## Distance within which a chunk gets per-cell LOD0/LOD1 multimeshes.
var near_tier_radius: float = 260.0

class ChunkVeg:
	var cx: int
	var cz: int
	var species: PackedInt32Array
	var state: PackedByteArray
	var positions: PackedVector3Array
	var yaw: PackedFloat32Array
	var scale: PackedFloat32Array
	var near: bool = false
	var rids: Array[RID] = []       # pairs [instance, multimesh] (multimesh RID() when shared)
	var tiers := PackedByteArray()  # per instance (rids[2 i]): TIER_*
	var casts := PackedByteArray()  # per instance: its RenderingServer.ShadowCastingSetting
	var counts := PackedInt32Array()  # per instance: MultiMesh instance count
	var mesh_of: Dictionary = {}    # owned MultiMesh RID -> the mesh RID it was built with (diagnosis swaps)
	var body: RID
	var shapes: Array[Shape3D] = []
	var body_index: PackedInt32Array # shape idx -> instance idx
	var want_gen: int = 0           # bumped by every change that needs a rebuild
	var task: int = -1
	var job_gen: int = -1           # want_gen the running job was started for
	var out: Array = []             # worker result: [[sid, count, all_buf, cell_counts, cell_bufs], ...]
	var built_instances: int = 0    # visible instances in the last committed build

var _chunks: Dictionary = {}       # Vector2i -> ChunkVeg
var _dirty: Dictionary = {}        # Vector2i -> true: needs a (re)build
var _orphans: PackedInt64Array = PackedInt64Array()   # tasks of dropped chunks, waited when done
var _running: Dictionary = {}      # Vector2i -> true: chunks with a worker build
## Worker builds running at once (they share the pool with decode, terrain and
## buildings).
var max_jobs: int = 3
var _body_lookup: Dictionary = {}  # RID -> Vector2i
var _last_viewer_chunk := Vector2i(1 << 30, 0)
var _settings: Node


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	if _settings != null:
		_settings.changed.connect(_apply_settings)
		_apply_settings()


func _exit_tree() -> void:
	for key: Vector2i in _chunks.keys():
		_free_chunk(_chunks[key])
	_chunks.clear()
	for t: int in _orphans:
		WorkerThreadPool.wait_for_task_completion(t)
	_orphans.clear()


## Chunks waiting for or running a worker build.
func pending_builds() -> int:
	var n: int = _dirty.size()
	for key: Vector2i in _running:
		if not _dirty.has(key):
			n += 1
	return n


## Builds everything pending now (tests, screenshots).
func flush() -> void:
	for i: int in 1000:
		_collect()
		_start_jobs(1 << 20)
		if pending_builds() == 0:
			return
		for key: Vector2i in _running.keys():
			var c: ChunkVeg = _chunks.get(key)
			_running.erase(key)
			if c != null and c.task >= 0:
				WorkerThreadPool.wait_for_task_completion(c.task)
				_finish(c)


## Settings keys this system reads; any other change (audio, FOV, ...) must not
## rebuild the vegetation.
const SETTINGS_KEYS: PackedStringArray = ["veg_lod0", "veg_lod1", "veg_far", "veg_density", "veg_crown"]
var _applied_settings: Array = []
## Rebuilds caused by a settings change (tests and diagnostics).
var settings_rebuilds: int = 0


func _apply_settings() -> void:
	var sig: Array = []
	for k: String in SETTINGS_KEYS:
		sig.append(_settings.get_value(k))
	if sig == _applied_settings:
		return
	_applied_settings = sig
	settings_rebuilds += 1
	lod0_range = _settings.get_f("veg_lod0")
	lod1_range = _settings.get_f("veg_lod1")
	far_range = _settings.get_f("veg_far")
	density = _settings.get_f("veg_density")
	crown_keep = _settings.get_f("veg_crown") if _settings.values.has("veg_crown") else 1.0
	for gid: int in _groups:
		_apply_crown((_groups[gid] as VegetationSpecies))
	near_tier_radius = lod1_range + 64.0
	rebuild_all()


func register_species(s: VegetationSpecies) -> void:
	species[s.id] = s
	if not _groups.has(s.group):
		_groups[s.group] = s
	_apply_crown(s)


## LOD0 crown density (Settings veg_crown): the fraction of LOD0 foliage cards
## drawn. Low to High omit the diagonal cluster cards from the index
## buffer. The shader handles the other thinning and custom values.
func _apply_crown(s: VegetationSpecies) -> void:
	if s.leaf_material != null and s.kind != VegetationMeshGen.KIND_GRASS:
		s.set_crown_keep(crown_keep)


# --- data in -------------------------------------------------------------------------

## Parses a VEGETATION section body: u32 n, n x (u16 species, u8 state, u8 pad, f32 x,y,z, f32 yaw, f32 scale).
static func decode_section(bytes: PackedByteArray) -> Dictionary:
	var n: int = bytes.decode_u32(0)
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	var yw := PackedFloat32Array()
	var sc := PackedFloat32Array()
	sp.resize(n); st.resize(n); pos.resize(n); yw.resize(n); sc.resize(n)
	var o: int = 4
	for i: int in n:
		sp[i] = bytes.decode_u16(o)
		st[i] = bytes[o + 2]
		pos[i] = Vector3(bytes.decode_float(o + 4), bytes.decode_float(o + 8), bytes.decode_float(o + 12))
		yw[i] = bytes.decode_float(o + 16)
		sc[i] = bytes.decode_float(o + 20)
		o += 24
	return {"species": sp, "state": st, "positions": pos, "yaw": yw, "scale": sc}


static func encode_section(inst: Dictionary) -> PackedByteArray:
	var sp: PackedInt32Array = inst["species"]
	var n: int = sp.size()
	var b := PackedByteArray()
	b.resize(4 + n * 24)
	b.encode_u32(0, n)
	var o: int = 4
	for i: int in n:
		b.encode_u16(o, sp[i])
		b[o + 2] = (inst["state"] as PackedByteArray)[i]
		b[o + 3] = 0
		var p: Vector3 = (inst["positions"] as PackedVector3Array)[i]
		b.encode_float(o + 4, p.x); b.encode_float(o + 8, p.y); b.encode_float(o + 12, p.z)
		b.encode_float(o + 16, (inst["yaw"] as PackedFloat32Array)[i])
		b.encode_float(o + 20, (inst["scale"] as PackedFloat32Array)[i])
		o += 24
	return b


func set_chunk(cx: int, cz: int, inst: Dictionary) -> void:
	var key := Vector2i(cx, cz)
	var c: ChunkVeg = _chunks.get(key)
	if c == null:
		c = ChunkVeg.new()
		c.cx = cx
		c.cz = cz
		_chunks[key] = c
	else:
		_clear_collision(c)   # rebuilt below from the new instances
	c.species = inst["species"]
	c.state = inst["state"]
	c.positions = inst["positions"]
	c.yaw = inst["yaw"]
	c.scale = inst["scale"]
	var distance := _chunk_distance(c)
	c.near = distance < near_tier_radius
	_build_chunk(c)
	_update_collision(c, distance)


func drop_chunk(cx: int, cz: int) -> void:
	var key := Vector2i(cx, cz)
	if _chunks.has(key):
		_free_chunk(_chunks[key])
		_chunks.erase(key)
	_dirty.erase(key)
	_running.erase(key)


## Marks an instance destroyed (VegetationDestroyed) and rebuilds its chunk.
func destroy_instance(cx: int, cz: int, index: int) -> void:
	var c: ChunkVeg = _chunks.get(Vector2i(cx, cz))
	if c == null or index < 0 or index >= c.state.size():
		return
	c.state[index] = 1
	_clear_collision(c)
	_build_chunk(c)
	_update_collision(c, _chunk_distance(c))
	instance_destroyed.emit(cx, cz, index)


## Resolves a physics body hit (from a raycast) to {cx, cz, index}, or {}.
func lookup_hit(body_rid: RID, shape_index: int) -> Dictionary:
	if not _body_lookup.has(body_rid):
		return {}
	var key: Vector2i = _body_lookup[body_rid]
	var c: ChunkVeg = _chunks.get(key)
	if c == null or shape_index < 0 or shape_index >= c.body_index.size():
		return {}
	return {"cx": key.x, "cz": key.y, "index": c.body_index[shape_index]}


func instance_count() -> int:
	var n: int = 0
	for key: Vector2i in _chunks:
		n += (_chunks[key] as ChunkVeg).species.size()
	return n


## Floating-origin rebase: moves the chunk instances and trunk bodies
## (instance buffers are chunk-local, nothing is rebuilt).
func set_origin(o: Vector3) -> void:
	origin = o
	for key: Vector2i in _chunks:
		var c: ChunkVeg = _chunks[key]
		var xf := Transform3D(Basis.IDENTITY, _chunk_origin(c))
		for i: int in range(0, c.rids.size(), 2):
			RenderingServer.instance_set_transform(c.rids[i], xf)
		if c.body.is_valid():
			PhysicsServer3D.body_set_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	_last_viewer_chunk = Vector2i(1 << 30, 0)


func rebuild_all() -> void:
	for key: Vector2i in _chunks:
		var c: ChunkVeg = _chunks[key]
		_clear_collision(c)
		var distance := _chunk_distance(c)
		c.near = distance < near_tier_radius
		_build_chunk(c)
		_update_collision(c, distance)


## Call every frame (or when the viewer moves) with the viewer's local position.
func update_viewer(pos: Vector3) -> void:
	viewer = pos
	var vc := Vector2i(floori((pos.x + origin.x) / CELL), floori((pos.z + origin.z) / CELL))
	if vc == _last_viewer_chunk:
		return
	_last_viewer_chunk = vc
	for key: Vector2i in _chunks:
		var c: ChunkVeg = _chunks[key]
		var distance := _chunk_distance(c)
		var want_near: bool = distance < near_tier_radius
		if want_near != c.near:
			c.near = want_near
			_build_chunk(c)
		_update_collision(c, distance)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"vegetation_system.proc", t0)


func _process_body(_delta: float) -> void:
	var start := FrameProbe.begin()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		update_viewer(cam.global_position)
	# Keep substeps out of the frame total, which already includes
	# vegetation_system.proc. An empty queue needs no key snapshot.
	if start > 0:
		FrameProbe.count(&"vegetation_viewer_us", Time.get_ticks_usec() - start)
	if not (_running.is_empty() and _dirty.is_empty() and _orphans.is_empty()):
		var collect_start := FrameProbe.begin()
		_collect()
		if collect_start > 0:
			FrameProbe.count(&"vegetation_collect_us", Time.get_ticks_usec() - collect_start)


## Commits finished worker builds and starts new ones (main thread).
func _collect() -> void:
	for key: Vector2i in _running.keys():
		var c: ChunkVeg = _chunks.get(key)
		if c == null or c.task < 0:
			_running.erase(key)
			continue
		if WorkerThreadPool.is_task_completed(c.task):
			WorkerThreadPool.wait_for_task_completion(c.task)
			_running.erase(key)
			_finish(c)
	for i: int in range(_orphans.size() - 1, -1, -1):
		if WorkerThreadPool.is_task_completed(_orphans[i]):
			WorkerThreadPool.wait_for_task_completion(_orphans[i])
			_orphans.remove_at(i)
	_start_jobs(max_jobs)


## A waited job: commit when it is still current, else rebuild.
func _finish(c: ChunkVeg) -> void:
	c.task = -1
	if c.job_gen == c.want_gen:
		_commit(c)
	else:
		_dirty[Vector2i(c.cx, c.cz)] = true
	c.out = []
	c.job_gen = -1


## Starts builds for the nearest dirty chunks while fewer than [param limit]
## run (one linear pass per started job: no sort of the whole dirty set).
func _start_jobs(limit: int) -> void:
	var free_slots: int = limit - _running.size()
	if _dirty.is_empty() or free_slots <= 0:
		return
	# One pass: the free_slots nearest dirty chunks (no sort of the whole set).
	var picks: Array = []   # [distance, key], ascending, at most free_slots
	for key: Vector2i in _dirty.keys():
		var cand: ChunkVeg = _chunks.get(key)
		if cand == null:
			_dirty.erase(key)
			continue
		if cand.task >= 0:
			continue   # restarted when the running (outdated) job ends
		var vx: float = (cand.cx * TerrainChunkData.CHUNK_SIZE_M + 32.0 - origin.x) - viewer.x
		var vz: float = (cand.cz * TerrainChunkData.CHUNK_SIZE_M + 32.0 - origin.z) - viewer.z
		var d: float = vx * vx + vz * vz
		if picks.size() < free_slots or d < float(picks[picks.size() - 1][0]):
			var at: int = picks.size()
			while at > 0 and float(picks[at - 1][0]) > d:
				at -= 1
			picks.insert(at, [d, key])
			if picks.size() > free_slots:
				picks.pop_back()
	for pk: Array in picks:
		var best: Vector2i = pk[1]
		var c: ChunkVeg = _chunks[best]
		_dirty.erase(best)
		var sizes: Dictionary = {}   # species id -> [group, size factor]
		for sid: int in species:
			var sp: VegetationSpecies = species[sid]
			var base_w: float = sp.impostor_custom_w(0) if sp.impostor_slot >= 0 and sp.impostor != null else 0.0
			sizes[sid] = [sp.group, sp.size_factor, sp.variant_lods.size(), sp.crowd_variants, sp.collides and sp.kind != VegetationMeshGen.KIND_GRASS,
				base_w, sp.impostor_size.x, sp.impostor_size.y, sp.impostor_cy]
		c.out = []
		c.job_gen = c.want_gen
		c.task = ThreadGuard.task(VegetationSystem._build_job.bind(c.out, c.cx, c.cz, c.species, c.state.duplicate(), c.positions, c.yaw, c.scale, density, sizes), "vegetation chunk")
		_running[best] = true


func _chunk_origin(c: ChunkVeg) -> Vector3:
	return Vector3(c.cx * TerrainChunkData.CHUNK_SIZE_M, 0.0, c.cz * TerrainChunkData.CHUNK_SIZE_M) - origin


func _chunk_distance(c: ChunkVeg) -> float:
	var center: Vector3 = _chunk_origin(c) + Vector3(32.0, 0.0, 32.0)
	return maxf(Vector2(center.x - viewer.x, center.z - viewer.z).length() - 32.0, 0.0)


## Requests a rebuild of a chunk's multimeshes on a worker (the current ones
## stay drawn until the new ones are committed).
func _build_chunk(c: ChunkVeg) -> void:
	c.want_gen += 1
	_dirty[Vector2i(c.cx, c.cz)] = true


## Crowding radius and neighbour count for the closed-forest variants.
const CROWD_R: float = 4.5
const CROWD_N: int = 3


## Shape variant of each instance (see the class doc): from the instance hash,
## and for crowd-aware species from the tree neighbours in the chunk.
static func variants_for(cx: int, cz: int, sp: PackedInt32Array, st: PackedByteArray, pos: PackedVector3Array, sizes: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(sp.size())
	var grid: Dictionary = {}   # Vector2i -> PackedInt32Array of tree instances
	var need: bool = false
	for i: int in sp.size():
		var e: Array = sizes.get(sp[i], [])
		# Destroyed trees still count: a tree's variant never changes when a
		# neighbour falls (only the chunk's own, fixed instance list is used).
		if e.size() < 5:
			continue
		if bool(e[3]):
			need = true
		if bool(e[4]):
			var key := Vector2i(floori(pos[i].x / CROWD_R), floori(pos[i].z / CROWD_R))
			var arr: PackedInt32Array = grid.get(key, PackedInt32Array())
			arr.append(i)
			grid[key] = arr
	for i: int in sp.size():
		var e: Array = sizes.get(sp[i], [])
		var nv: int = int(e[2]) if e.size() >= 5 else 0
		if nv <= 1:
			continue
		var h: int = hash(Vector3i(cx, cz, i))
		if need and bool(e[3]) and nv >= 4:
			var n: int = 0
			var p: Vector3 = pos[i]
			var k0 := Vector2i(floori(p.x / CROWD_R), floori(p.z / CROWD_R))
			for dz: int in range(-1, 2):
				for dx: int in range(-1, 2):
					for j: int in grid.get(k0 + Vector2i(dx, dz), PackedInt32Array()):
						if j != i and Vector2(pos[j].x - p.x, pos[j].z - p.z).length_squared() < CROWD_R * CROWD_R:
							n += 1
			out[i] = (2 if n >= CROWD_N else 0) + ((h >> 16) & 1)
		else:
			out[i] = (h >> 16) % nv
	return out


## Worker: groups the visible instances by mesh group, 32 m cell and shape
## variant and fills their MultiMesh buffers. Plain data in, plain data out:
## [gid, count, all_buf, cell_counts, cell_bufs, cell_variant_counts,
## cell_variant_bufs] (a cell's buffer is its variants' buffers in order).
static func _build_job(out: Array, cx: int, cz: int, sp: PackedInt32Array, st: PackedByteArray, pos: PackedVector3Array, yaw: PackedFloat32Array, scale: PackedFloat32Array, dens: float, sizes: Dictionary) -> void:
	var var_of: PackedByteArray = variants_for(cx, cz, sp, st, pos, sizes)
	var groups: Dictionary = {}   # group -> [cell][variant] PackedInt32Array
	for i: int in sp.size():
		if st[i] != 0:
			continue
		# Deterministic thinning by quality: a stable subset per index.
		if dens < 0.999 and float(hash(Vector3i(cx, cz, i)) & 0xffff) / 65535.0 >= dens:
			continue
		var sid: int = sp[i]
		if not sizes.has(sid):
			continue
		var e: Array = sizes[sid]
		var gid: int = int(e[0])
		var nv: int = maxi(int(e[2]) if e.size() > 2 else 1, 1)
		var p: Vector3 = pos[i]
		var cell: int = (1 if p.x >= CELL else 0) + (2 if p.z >= CELL else 0)
		if not groups.has(gid):
			var cells: Array = []
			for k: int in 4:
				var vs: Array = []
				for v: int in nv:
					vs.append(PackedInt32Array())
				cells.append(vs)
			groups[gid] = cells
		var vlist: Array = (groups[gid] as Array)[cell]
		var v: int = mini(var_of[i], vlist.size() - 1)
		var arr: PackedInt32Array = vlist[v]
		arr.append(i)
		vlist[v] = arr
	# Impostors of every species in one buffer (one MultiMesh per chunk).
	var imp := PackedFloat32Array()
	for gid: int in groups:
		for cell_vs: Array in (groups[gid] as Array):
			for idx: PackedInt32Array in cell_vs:
				for i: int in idx:
					var e: Array = sizes[sp[i]]
					if e.size() < 9 or float(e[5]) <= 0.0:
						continue
					# Unit quad scaled to the crown, origin at the crown centre (the
					# shader turns it to the camera; no yaw).
					var sc: float = scale[i] * float(e[1])
					var b := Basis.IDENTITY.scaled(Vector3(sc * float(e[6]), sc * float(e[7]), sc * float(e[6])))
					var p: Vector3 = pos[i] + Vector3(0.0, sc * float(e[8]), 0.0)
					var h: int = hash(Vector3i(cx, cz, i))
					imp.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, p.x, b.x.y, b.y.y, b.z.y, p.y, b.x.z, b.y.z, b.z.z, p.z,
						float(h & 0xff) / 255.0, float((h >> 8) & 0xff) / 255.0, sc, float(e[5]) + float(var_of[i])]))
	if not imp.is_empty():
		out.append(["impostors", imp.size() / 16, imp])
	for gid: int in groups:
		var cells: Array = groups[gid]
		var bufs: Array = []
		var counts := PackedInt32Array()
		var vcounts: Array = []
		var vbufs: Array = []
		var sbufs: Array = []   # per cell: every instance as variant 0 (near shadows)
		var all_buf := PackedFloat32Array()
		for k: int in 4:
			var cb := PackedFloat32Array()
			var vc := PackedInt32Array()
			var vb: Array = []
			for idx: PackedInt32Array in (cells[k] as Array):
				var b: PackedFloat32Array = _fill(cx, cz, idx, sp, pos, yaw, scale, sizes, var_of)
				vb.append(b)
				vc.append(idx.size())
				cb.append_array(b)
			bufs.append(cb)
			counts.append(cb.size() / 16)
			var sb: PackedFloat32Array = cb.duplicate()
			for o: int in range(15, sb.size(), 16):
				if sb[o] > 0.0:
					sb[o] = 1.0
			sbufs.append(sb)
			vcounts.append(vc)
			vbufs.append(vb)
			all_buf.append_array(cb)
		out.append([gid, all_buf.size() / 16, all_buf, counts, bufs, vcounts, vbufs, sbufs])


## The RenderingServer side of a finished build.
func _commit(c: ChunkVeg) -> void:
	var scenario: RID = get_world_3d().scenario
	var base: Vector3 = _chunk_origin(c)
	var previous: Array[RID] = c.rids
	c.rids = []
	c.tiers = PackedByteArray()
	c.casts = PackedByteArray()
	c.counts = PackedInt32Array()
	c.mesh_of = {}
	c.built_instances = 0
	var off: int = RenderingServer.SHADOW_CASTING_SETTING_OFF
	var only: int = RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for g: Array in c.out:
		if g[0] is String:
			# Impostor tier: every species of the chunk in one MultiMesh.
			var far_begin: float = lod1_range if c.near else 0.0
			_add_mm(c, VegetationSpecies.impostor_unit_mesh(), g[2], int(g[1]), base, scenario, far_begin, far_range, off, TIER_IMPOSTOR)
			continue
		var s: VegetationSpecies = _groups.get(int(g[0]))
		if s == null:
			continue
		var n: int = g[1]
		c.built_instances += n
		var all_buf: PackedFloat32Array = g[2]
		if s.kind == VegetationMeshGen.KIND_GRASS:
			# Grass instances: single LOD, short range.
			_add_mm(c, s.lods[0], all_buf, n, base, scenario, 0.0, lod0_range, off, TIER_GRASS)
			continue
		if not c.near:
			continue
		for k: int in 4:
			var cnt: int = (g[3] as PackedInt32Array)[k]
			if cnt == 0:
				continue
			var buf: PackedFloat32Array = (g[4] as Array)[k]
			var near_cast: int = off if lod0_shadow_from_lod1 else RenderingServer.SHADOW_CASTING_SETTING_ON
			if s.variant_lods.is_empty():
				_add_mm(c, s.lods[0], buf, cnt, base, scenario, 0.0, lod0_range, near_cast, TIER_LOD0)
				_add_lod1(c, s.lods[1], buf, cnt, base, scenario, off, only)
			else:
				# One MultiMesh per variant for LOD0 and LOD1 (+ its near-shadow
				# instance); or, merged (diagnosis), LOD1 of every variant in one mesh.
				var vc: PackedInt32Array = (g[5] as Array)[k]
				for v: int in vc.size():
					if vc[v] > 0:
						var vb: PackedFloat32Array = ((g[6] as Array)[k] as Array)[v]
						_add_mm(c, (s.variant_lods[v] as Array)[0], vb, vc[v], base, scenario, 0.0, lod0_range, near_cast, TIER_LOD0)
						if not lod1_merged_variants:
							_add_lod1(c, (s.variant_lods[v] as Array)[1], vb, vc[v], base, scenario, off, only, false)
				if lod1_merged_variants:
					_add_lod1(c, s.lod1_merged(), buf, cnt, base, scenario, off, only)
				elif lod0_shadow_from_lod1:
					# Near shadows: every tree of the cell casts from variant 0's
					# shadow caster (LOD1 with half its cards; one shadows-only
					# MultiMesh instead of one per variant: the shadow passes are the
					# bulk of the draws; a dappled shadow does not show the variant).
					var smesh: Mesh = s.shadow_near_mesh if s.shadow_near_mesh != null else (s.variant_lods[0] as Array)[1]
					_add_mm(c, smesh, (g[7] as Array)[k], cnt, base, scenario, 0.0, lod0_range, only, TIER_SHADOW_NEAR)
			if s.shadow_mesh != null:
				_add_mm(c, s.shadow_mesh, buf, cnt, base, scenario, lod0_range, lod1_range, only, TIER_SHADOW_PROXY)
	for i: int in range(0, previous.size(), 2):
		RenderingServer.free_rid(previous[i])
	for i: int in range(1, previous.size(), 2):
		if previous[i].is_valid():
			RenderingServer.free_rid(previous[i])


## LOD1 MultiMesh and, for the LOD0 range, its shadows-only instance.
func _add_lod1(c: ChunkVeg, mesh: Mesh, buf: PackedFloat32Array, cnt: int, base: Vector3, scenario: RID, off: int, only: int, near_shadow: bool = true) -> void:
	var mm1: RID = _add_mm(c, mesh, buf, cnt, base, scenario, lod0_range, lod1_range, off, TIER_LOD1)
	if near_shadow and lod0_shadow_from_lod1 and mm1.is_valid():
		_add_instance(c, mm1, cnt, base, scenario, 0.0, lod0_range, only, TIER_SHADOW_NEAR)


## MultiMesh buffer: 12 floats transform (row-major 3x4) + 4 floats custom
## (phase, tint, scale, variant + 1 or 0 without variants).
## [param sizes]: species id -> [group, size factor, variants, crowd, tree,
## impostor custom w of variant 0, impostor width, height, crown centre].
static func _fill(cx: int, cz: int, idx: PackedInt32Array, sp: PackedInt32Array, pos: PackedVector3Array, yaw: PackedFloat32Array, scale: PackedFloat32Array, sizes: Dictionary, var_of: PackedByteArray = PackedByteArray()) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(idx.size() * 16)
	var o: int = 0
	for i: int in idx:
		var s: float = scale[i] * float((sizes[sp[i]] as Array)[1])
		var b := Basis(Vector3.UP, yaw[i]).scaled(Vector3(s, s, s))
		var p: Vector3 = pos[i]
		buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = p.x
		buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = p.y
		buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = p.z
		var h: int = hash(Vector3i(cx, cz, i))
		buf[o + 12] = float(h & 0xff) / 255.0
		buf[o + 13] = float((h >> 8) & 0xff) / 255.0
		buf[o + 14] = s
		var e: Array = sizes[sp[i]]
		buf[o + 15] = float(var_of[i] + 1) if e.size() > 2 and int(e[2]) > 0 and i < var_of.size() else 0.0
		o += 16
	return buf


## Creates a MultiMesh of [param mesh] and one instance of it; returns the
## MultiMesh (RID() when nothing was created).
func _add_mm(c: ChunkVeg, mesh: Mesh, buf: PackedFloat32Array, count: int, base: Vector3, scenario: RID, vmin: float, vmax: float, cast: int, tier: int) -> RID:
	if count == 0 or mesh == null or vmax <= vmin:
		return RID()
	var mm: RID = RenderingServer.multimesh_create()
	RenderingServer.multimesh_set_mesh(mm, mesh.get_rid())
	RenderingServer.multimesh_allocate_data(mm, count, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true)
	RenderingServer.multimesh_set_buffer(mm, buf)
	c.mesh_of[mm] = mesh.get_rid()
	_add_instance(c, mm, count, base, scenario, vmin, vmax, cast, tier)
	c.rids[c.rids.size() - 1] = mm   # this pair owns the MultiMesh
	return mm


## An instance of an existing MultiMesh (the pair stores RID() for it: the
## owning pair frees the MultiMesh).
func _add_instance(c: ChunkVeg, mm: RID, count: int, base: Vector3, scenario: RID, vmin: float, vmax: float, cast: int, tier: int) -> void:
	var inst: RID = RenderingServer.instance_create2(mm, scenario)
	RenderingServer.instance_set_transform(inst, Transform3D(Basis.IDENTITY, base))
	var margin: float = maxf(vmax * 0.06, 4.0)
	var fade: int = RenderingServer.VISIBILITY_RANGE_FADE_DISABLED if cast == RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY else RenderingServer.VISIBILITY_RANGE_FADE_SELF
	RenderingServer.instance_geometry_set_visibility_range(inst, vmin, vmax, margin if vmin > 0.0 else 0.0, margin, fade)
	RenderingServer.instance_geometry_set_cast_shadows_setting(inst, cast)
	c.rids.append(inst)
	c.rids.append(RID())
	c.tiers.append(tier)
	c.casts.append(cast)
	c.counts.append(count)


func _free_chunk(c: ChunkVeg) -> void:
	if c.task >= 0:
		_orphans.append(c.task)   # waited once it is done; its result is dropped
		c.task = -1
	# Instances first, then the MultiMeshes they share.
	for i: int in range(0, c.rids.size(), 2):
		RenderingServer.free_rid(c.rids[i])
	for i: int in range(1, c.rids.size(), 2):
		if c.rids[i].is_valid():
			RenderingServer.free_rid(c.rids[i])
	c.rids.clear()
	c.casts = PackedByteArray()
	c.tiers = PackedByteArray()
	c.counts = PackedInt32Array()
	_clear_collision(c)


# --- collision -----------------------------------------------------------------------

func _clear_collision(c: ChunkVeg) -> void:
	if c.body.is_valid():
		_body_lookup.erase(c.body)
		PhysicsServer3D.free_rid(c.body)
		c.body = RID()
	c.shapes.clear()
	c.body_index = PackedInt32Array()


func _update_collision(c: ChunkVeg, distance: float) -> void:
	var want: bool = distance < collision_radius
	if not want:
		if c.body.is_valid():
			_clear_collision(c)
		return
	if c.body.is_valid():
		return
	c.body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(c.body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(c.body, collision_layer)
	PhysicsServer3D.body_set_collision_mask(c.body, 0)
	PhysicsServer3D.body_attach_object_instance_id(c.body, get_instance_id())
	var base: Vector3 = _chunk_origin(c)
	for i: int in c.species.size():
		if c.state[i] != 0 or not species.has(c.species[i]):
			continue
		var s: VegetationSpecies = species[c.species[i]]
		if not s.collides:
			continue
		var sc: float = c.scale[i] * s.size_factor
		var cap := CapsuleShape3D.new()
		cap.radius = s.trunk_radius * sc
		cap.height = maxf(s.trunk_height * sc, cap.radius * 2.0 + 0.1)
		var xf := Transform3D(Basis.IDENTITY, c.positions[i] + Vector3(0.0, cap.height * 0.5, 0.0))
		PhysicsServer3D.body_add_shape(c.body, cap.get_rid(), xf)
		c.shapes.append(cap)
		c.body_index.append(i)
	PhysicsServer3D.body_set_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, base))
	PhysicsServer3D.body_set_space(c.body, get_world_3d().space)
	_body_lookup[c.body] = Vector2i(c.cx, c.cz)


func collision_body_count() -> int:
	var n: int = 0
	for key: Vector2i in _chunks:
		if (_chunks[key] as ChunkVeg).body.is_valid():
			n += 1
	return n
