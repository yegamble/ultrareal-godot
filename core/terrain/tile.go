package terrain

import (
	"context"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// MaxLOD is the coarsest terrain LOD (8 m cells).
const MaxLOD = 3

// Surface kinds (aux bits 0-1).
const (
	SurfaceNatural  uint8 = 0
	SurfaceAsphalt  uint8 = 1
	SurfaceConcrete uint8 = 2
	SurfaceLawn     uint8 = 3
	// AuxWet is aux bit 2: ground is wet (water's edge, stream bed).
	AuxWet uint8 = 4
)

// Grid describes a regular sample grid: sample (i, j) lies at world
// (X0 + i*Step, Z0 + j*Step), 0 <= i, j < N, row-major with j outer.
type Grid struct {
	X0, Z0, Step float64
	N            int
}

// Modifier adjusts generated terrain (e.g. settlements flattening lots and
// laying roads). It is called once per tile on the padded sample grid and
// may change heights and set surface kinds (0..3). It must be a pure
// function of world position so that shared chunk edges stay bit-identical.
type Modifier interface {
	ModifyTerrain(g Grid, heights []float64, surface []uint8)
}

// Tile is one chunk's terrain at one LOD. Reuse tiles (e.g. via sync.Pool):
// GenerateTile only allocates when a tile grows.
type Tile struct {
	Coord      world.ChunkCoord
	LOD        uint8
	N          int       // samples per side
	Heights    []float32 // N*N, row-major, z outer
	Normals    []int8    // N*N*3 snorm8
	Splat      []uint8   // N*N*4 grass, soil, rock, sand; sums to 255
	Aux        []uint8   // N*N
	WaterLevel float32   // NaN if no standing water
	// Water surface per sample (N*N; NaN = none) and its kind (proto
	// Water* values); both empty when no sample has a water surface.
	Water      []float32
	WaterKinds []uint8

	// padded scratch, (N+2)^2
	h       []float64
	ch      []float32
	lake    []float32
	moist   []float32
	aridity []float32 // Highland Crossing only
	surf    []uint8
	wl      []float32
	wk      []uint8
	sea     []bool

	water   []float32 // backing arrays of Water / WaterKinds
	waterKs []uint8
}

// WaterSection returns the tile's water surfaces as a wire WATER section
// (n = 0 when the chunk has none). The slices alias the tile's buffers:
// encode before reusing the tile.
func (t *Tile) WaterSection() *proto.Water {
	if len(t.Water) == 0 {
		return &proto.Water{Levels: proto.F32s{}, Kinds: proto.U8s{}}
	}
	return &proto.Water{N: uint16(t.N), Levels: t.Water, Kinds: t.WaterKinds}
}

// Section returns the tile as a wire TERRAIN section. The slices alias the
// tile's buffers: encode before reusing the tile.
func (t *Tile) Section() *proto.Terrain {
	return &proto.Terrain{N: uint16(t.N), Heights: t.Heights, Normals: t.Normals,
		Splat: t.Splat, Aux: t.Aux, WaterLevel: proto.F32(t.WaterLevel)}
}

func resize[T any](s []T, n int) []T {
	if cap(s) < n {
		return make([]T, n)
	}
	return s[:n]
}

// GenerateTile fills t with chunk c at lod (0..3). edits must contain every
// edit touching the chunk (see Edit.AppendChunks), in global application
// order; mod may be nil.
func (g *Generator) GenerateTile(ctx context.Context, c world.ChunkCoord, lod uint8, mod Modifier, edits []Edit, t *Tile) error {
	if lod > MaxLOD {
		return fmt.Errorf("terrain: lod %d > %d", lod, MaxLOD)
	}
	step := float64(int(1) << lod)
	n := int(world.ChunkSizeM/step) + 1
	np := n + 2
	ox, oz := c.Origin()
	x0, z0 := ox-step, oz-step // padded grid origin

	var rs regionSet
	if err := g.acquire(ctx, x0, z0, x0+float64(np-1)*step, z0+float64(np-1)*step, &rs); err != nil {
		return err
	}

	t.Coord, t.LOD, t.N = c, lod, n
	t.h = resize(t.h, np*np)
	t.ch = resize(t.ch, np*np)
	t.lake = resize(t.lake, np*np)
	t.moist = resize(t.moist, np*np)
	if g.p.crossing {
		t.aridity = resize(t.aridity, np*np)
	}
	t.surf = resize(t.surf, np*np)
	t.wl = resize(t.wl, np*np)
	t.wk = resize(t.wk, np*np)
	t.sea = resize(t.sea, np*np)
	clear(t.surf)

	for j := 0; j < np; j++ {
		if j&7 == 0 && ctx.Err() != nil {
			return ctx.Err()
		}
		z := z0 + float64(j)*step
		for i := 0; i < np; i++ {
			s := g.sampleWith(&rs, x0+float64(i)*step, z)
			k := j*np + i
			t.h[k] = s.Height
			t.ch[k] = float32(s.Channel)
			t.lake[k] = float32(s.Lake)
			t.moist[k] = float32(s.Moisture)
			if g.p.crossing {
				t.aridity[k] = s.Aridity
			}
			t.wl[k] = float32(s.Water)
			t.wk[k] = s.WaterKind
			t.sea[k] = s.Sea
		}
	}
	if mod != nil {
		mod.ModifyTerrain(Grid{X0: x0, Z0: z0, Step: step, N: np}, t.h, t.surf)
	}
	if len(edits) > 0 {
		for j := 0; j < np; j++ {
			z := z0 + float64(j)*step
			for i := 0; i < np; i++ {
				x := x0 + float64(i)*step
				sum := 0.0
				for e := range edits {
					sum += edits[e].At(x, z)
				}
				t.h[j*np+i] += sum
			}
		}
	}
	g.finishTile(t, np, step)
	return nil
}

// finishTile derives output arrays from the padded scratch buffers.
func (g *Generator) finishTile(t *Tile, np int, step float64) {
	p := &g.p
	n := t.N
	t.Heights = resize(t.Heights, n*n)
	t.Normals = resize(t.Normals, 3*n*n)
	t.Splat = resize(t.Splat, 4*n*n)
	t.Aux = resize(t.Aux, n*n)
	t.water = resize(t.water, n*n)
	t.waterKs = resize(t.waterKs, n*n)
	anyWater := false

	// Standing water: the sea (level 0) if any sample is below it, else the
	// highest lake surface that some sample lies below.
	seaHit, lakeMax := false, math.NaN()
	inv2 := 1 / (2 * step)
	for j := 0; j < n; j++ {
		for i := 0; i < n; i++ {
			k := (j+1)*np + i + 1
			o := j*n + i
			h := t.h[k]
			t.Heights[o] = float32(h)

			nx := (t.h[k-1] - t.h[k+1]) * inv2
			nz := (t.h[k-np] - t.h[k+np]) * inv2
			inv := 1 / math.Sqrt(nx*nx+1+nz*nz)
			nx, ny, nz := nx*inv, inv, nz*inv
			t.Normals[3*o] = snorm8(nx)
			t.Normals[3*o+1] = snorm8(ny)
			t.Normals[3*o+2] = snorm8(nz)

			lake := float64(t.lake[k])
			ch := float64(t.ch[k])
			wl, wk := t.wl[k], t.wk[k]
			wet := isWet(h, ch, wl)
			switch {
			case wk == waterSea && h < 0:
				seaHit = true
			case wk == waterLake && h < float64(wl) && !(lakeMax >= float64(wl)):
				lakeMax = float64(wl)
			}
			aux := t.surf[k] & 3
			if wet {
				aux |= AuxWet
			}
			t.Aux[o] = aux
			t.water[o], t.waterKs[o] = t.wl[k], t.wk[k]
			if t.wk[k] != 0 {
				anyWater = true
			}

			// Splat weights.
			slope := 1 - ny
			m := float64(t.moist[k])
			alpine := smoothstep(p.alpineStart, p.alpineStart+250, h)
			rock := 2*smoothstep(0.28, 0.5, slope) + 0.9*alpine
			soil := 0.12 + 0.55*(1-m) + 0.5*smoothstep(0.1, 0.3, slope)
			grass := 1.4 * m * (1 - smoothstep(0.18, 0.36, slope)) * (1 - alpine)
			sand := 1.6 * ch
			if p.crossing {
				// Bare stone above the tree line and along steep escarpments.
				// Wind-blown sand collects on gentler ground on the lee side.
				dry := float64(t.aridity[k])
				scarp := smoothstep(0.07, 0.24, slope)
				rock += 2.1*alpine + 2.6*dry*scarp
				grass *= 1 - dry
				sand += 3 * dry * (1 - scarp) * (1 - alpine)
			}
			if t.sea[k] {
				sand += 2.2 * (1 - smoothstep(0.4, 2.5, h))
			}
			if !math.IsNaN(lake) {
				sand += 1.5 * (1 - smoothstep(lake-0.5, lake+1, h))
			}
			if t.surf[k]&3 == SurfaceLawn {
				grass, soil, rock, sand = 3, 0.2, 0, 0
			}
			quantizeSplat(t.Splat[4*o:4*o+4:4*o+4], grass, soil, rock, sand)
		}
	}
	t.Water, t.WaterKinds = t.water[:0], t.waterKs[:0]
	if anyWater {
		t.Water, t.WaterKinds = t.water, t.waterKs
	}
	if seaHit {
		t.WaterLevel = 0
	} else {
		t.WaterLevel = float32(lakeMax)
	}
}

func snorm8(v float64) int8 {
	return int8(math.Round(clamp(v, -1, 1) * 127))
}

// quantizeSplat writes weights scaled to sum exactly 255 (largest remainder,
// ties broken by channel index).
func quantizeSplat(dst []uint8, w0, w1, w2, w3 float64) {
	w := [4]float64{max(w0, 0), max(w1, 0), max(w2, 0), max(w3, 0)}
	sum := w[0] + w[1] + w[2] + w[3]
	if sum <= 0 {
		dst[0], dst[1], dst[2], dst[3] = 0, 255, 0, 0
		return
	}
	var q [4]int
	var rem [4]float64
	total := 0
	for i := range w {
		v := w[i] / sum * 255
		q[i] = int(v)
		rem[i] = v - float64(q[i])
		total += q[i]
	}
	for total < 255 {
		bi := 0
		for i := 1; i < 4; i++ {
			if rem[i] > rem[bi] {
				bi = i
			}
		}
		q[bi]++
		rem[bi] = -1
		total++
	}
	for i := range q {
		dst[i] = uint8(q[i])
	}
}

// Spawn returns a dry, gently sloped ground position near (x, z), searching
// outward on a spiral up to maxDist meters (and within the world bounds).
// The returned Y is the generated ground height.
func (g *Generator) Spawn(ctx context.Context, x, z, maxDist float64) ([3]float64, error) {
	half := g.p.cfg.SizeM / 2
	inBounds := func(px, pz float64) bool {
		return half <= 0 || (math.Abs(px) < half-2 && math.Abs(pz) < half-2)
	}
	const step = 8.0
	best, bestScore := [3]float64{x, 0, z}, math.Inf(1)
	type cand struct{ x, z, d float64 }
	var cands []cand
	rings := int(maxDist / step)
	for r := 0; r <= rings; r++ {
		cands = cands[:0]
		if r == 0 {
			cands = append(cands, cand{x, z, 0})
		}
		for k := -r; k < r; k++ {
			// four sides of the ring, deterministic order
			cands = append(cands,
				cand{x + float64(k)*step, z - float64(r)*step, 0},
				cand{x + float64(r)*step, z + float64(k)*step, 0},
				cand{x - float64(k)*step, z + float64(r)*step, 0},
				cand{x - float64(r)*step, z - float64(k)*step, 0})
		}
		for i := range cands {
			cands[i].d = math.Hypot(cands[i].x-x, cands[i].z-z)
		}
		slices.SortStableFunc(cands, func(a, b cand) int {
			switch {
			case a.d < b.d:
				return -1
			case a.d > b.d:
				return 1
			}
			return 0
		})
		for _, c := range cands {
			if !inBounds(c.x, c.z) {
				continue
			}
			s, err := g.Sample(ctx, c.x, c.z)
			if err != nil {
				return best, err
			}
			if s.Height < s.Water+1.5 || s.Channel > 0.2 || (!math.IsNaN(s.Lake) && s.Height < s.Lake+1) {
				continue
			}
			hx, err := g.Height(ctx, c.x+2, c.z)
			if err != nil {
				return best, err
			}
			hz, err := g.Height(ctx, c.x, c.z+2)
			if err != nil {
				return best, err
			}
			slope := math.Hypot(hx-s.Height, hz-s.Height) / 2
			if slope < 0.2 {
				return [3]float64{c.x, s.Height, c.z}, nil
			}
			if slope < bestScore {
				bestScore = slope
				best = [3]float64{c.x, s.Height, c.z}
			}
		}
	}
	if math.IsInf(bestScore, 1) {
		// Nothing dry found: return the origin at ground level anyway.
		h, err := g.Height(ctx, x, z)
		return [3]float64{x, max(h, 0), z}, err
	}
	return best, nil
}
