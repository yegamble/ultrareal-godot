class_name TerrainMeshBuilder
extends RefCounted
## Converts a [TerrainChunkData] into mesh arrays and collision data.
##
## Pure functions over packed arrays: safe to run on WorkerThreadPool threads
## (no scene tree, no RenderingServer). The renderer turns the result into an
## RS mesh + instance and a PhysicsServer3D static body on the main thread.
##
## Mesh layout (chunk-local, origin at the chunk's min corner):
##   vertices 0 .. n*n-1      grid samples, row-major (z outer, x inner)
##   vertices n*n .. n*n+4n-1 skirt: north (z=0), south (z=max), west (x=0), east (x=max) edges,
##                            each n vertices dropped by skirt_depth
##   ARRAY_COLOR   = splat weights (grass, soil, rock, sand)
##   ARRAY_CUSTOM0 = RGBA8 one-hot surface kind (road, sidewalk, lawn) + wet bit
## Triangles split each cell along the (x+1,z)->(x,z+1) diagonal, the same
## split as Jolt's height field (verified by tests/test_terrain.gd) and
## [method TerrainChunkData.height_at_local], so render, collision and
## gameplay queries agree.

const CUSTOM0_FORMAT: int = Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT


static func vertex_count(n: int) -> int:
	return n * n + 4 * n


static func index_count(n: int) -> int:
	return (n - 1) * (n - 1) * 6 + 4 * (n - 1) * 6


## Default skirt depth grows with LOD cell size so LOD seams stay covered.
static func default_skirt_depth(data: TerrainChunkData) -> float:
	return 1.0 + data.cell_size() * 1.5


## Returns { "arrays": Array (Mesh.ARRAY_MAX), "aabb": AABB, "format": int }.
static func build_arrays(data: TerrainChunkData, skirt_depth: float = -1.0) -> Dictionary:
	if skirt_depth < 0.0:
		skirt_depth = default_skirt_depth(data)
	var n: int = data.n
	var c: float = data.cell_size()
	var vcount: int = vertex_count(n)
	var verts := PackedVector3Array()
	verts.resize(vcount)
	var nrms := PackedVector3Array()
	nrms.resize(vcount)
	var cols := PackedColorArray()
	cols.resize(vcount)
	var cust := PackedByteArray()
	cust.resize(vcount * 4)
	var hmin: float = INF
	var hmax: float = -INF
	var inv255: float = 1.0 / 255.0
	for iz: int in n:
		for ix: int in n:
			var i: int = iz * n + ix
			var h: float = data.heights[i]
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
			verts[i] = Vector3(ix * c, h, iz * c)
			nrms[i] = data.normal_at_index(ix, iz)
			var so: int = i * 4
			cols[i] = Color(data.splat[so] * inv255, data.splat[so + 1] * inv255, data.splat[so + 2] * inv255, data.splat[so + 3] * inv255)
			var a: int = data.aux[i]
			var kind: int = a & 3
			cust[so] = 255 if kind == TerrainChunkData.AUX_ROAD else 0
			cust[so + 1] = 255 if kind == TerrainChunkData.AUX_SIDEWALK else 0
			cust[so + 2] = 255 if kind == TerrainChunkData.AUX_LAWN else 0
			cust[so + 3] = 255 if (a & TerrainChunkData.AUX_WET_BIT) != 0 else 0
	# Skirt vertices: copies of the edge samples, dropped.
	var edges: Array[PackedInt32Array] = edge_indices(n)
	var base: int = n * n
	for e: int in 4:
		var ids: PackedInt32Array = edges[e]
		for k: int in n:
			var src: int = ids[k]
			var dst: int = base + e * n + k
			verts[dst] = verts[src] - Vector3(0.0, skirt_depth, 0.0)
			nrms[dst] = nrms[src]
			cols[dst] = cols[src]
			for ch: int in 4:
				cust[dst * 4 + ch] = cust[src * 4 + ch]
	var idx := PackedInt32Array()
	idx.resize(index_count(n))
	var w: int = 0
	for iz: int in n - 1:
		for ix: int in n - 1:
			var v00: int = iz * n + ix
			var v10: int = v00 + 1
			var v01: int = v00 + n
			var v11: int = v01 + 1
			# Clockwise front faces (Godot convention) seen from above, split
			# along the (x+1,z)-(x,z+1) diagonal like Jolt's height field.
			idx[w] = v00; idx[w + 1] = v10; idx[w + 2] = v01
			idx[w + 3] = v10; idx[w + 4] = v11; idx[w + 5] = v01
			w += 6
	var outward: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
	for e: int in 4:
		var ids: PackedInt32Array = edges[e]
		for k: int in n - 1:
			var a0: int = ids[k]
			var a1: int = ids[k + 1]
			var s0: int = base + e * n + k
			var s1: int = s0 + 1
			# Orient so the face normal points outward (front face = clockwise).
			var nrm: Vector3 = (verts[s1] - verts[a0]).cross(verts[a1] - verts[a0])
			if nrm.dot(outward[e]) >= 0.0:
				idx[w] = a0; idx[w + 1] = a1; idx[w + 2] = s1
				idx[w + 3] = a0; idx[w + 4] = s1; idx[w + 5] = s0
			else:
				idx[w] = a0; idx[w + 1] = s1; idx[w + 2] = a1
				idx[w + 3] = a0; idx[w + 4] = s0; idx[w + 5] = s1
			w += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_CUSTOM0] = cust
	arrays[Mesh.ARRAY_INDEX] = idx
	var size: float = TerrainChunkData.CHUNK_SIZE_M
	var aabb := AABB(Vector3(0.0, hmin - skirt_depth, 0.0), Vector3(size, maxf(hmax - hmin + skirt_depth, 0.01), size))
	return {"arrays": arrays, "aabb": aabb, "format": CUSTOM0_FORMAT}


## Sample indices along each edge in increasing x / z: north (z=0), south (z=n-1), west (x=0), east (x=n-1).
static func edge_indices(n: int) -> Array[PackedInt32Array]:
	var north := PackedInt32Array()
	var south := PackedInt32Array()
	var west := PackedInt32Array()
	var east := PackedInt32Array()
	for k: int in n:
		north.append(k)
		south.append((n - 1) * n + k)
		west.append(k * n)
		east.append(k * n + n - 1)
	return [north, south, west, east]


## Collision: a HeightMapShape3D plus the chunk-local transform to place it at.
## Godot height maps are centred on their origin with 1 unit spacing, so the
## shape is offset by half the chunk and scaled by the cell size in X/Z.
static func build_collision(data: TerrainChunkData) -> Dictionary:
	var shape := HeightMapShape3D.new()
	shape.map_width = data.n
	shape.map_depth = data.n
	shape.map_data = data.heights
	var c: float = data.cell_size()
	var half: float = TerrainChunkData.CHUNK_SIZE_M * 0.5
	var xf := Transform3D(Basis.from_scale(Vector3(c, 1.0, c)), Vector3(half, 0.0, half))
	return {"shape": shape, "transform": xf}
