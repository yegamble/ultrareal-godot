package main

import (
	"encoding/binary"
	"fmt"
	"math"
	"math/rand/v2"

	"ultrareal/core/world"
)

// Record kinds (same numbering as core/store).
const (
	kTerrain    = 1
	kBuildings  = 2
	kProps      = 3
	kVegetation = 4
	kDebris     = 5
	kMisc       = 6
)

var kindNames = map[uint8]string{kTerrain: "terrain", kBuildings: "buildings", kProps: "props",
	kVegetation: "vegetation", kDebris: "debris", kMisc: "misc"}

type rec struct {
	kind uint8
	data []byte
}

// profile decides which records a modified chunk carries.
type profile struct {
	name string
	gen  func(rng *rand.Rand, c world.ChunkCoord) []rec
}

// chunkRNG derives a deterministic generator for (chunk, generation).
func chunkRNG(seed uint64, c world.ChunkCoord, gen int) *rand.Rand {
	k := uint64(uint32(c.X))<<32 | uint64(uint32(c.Z))
	return rand.New(rand.NewPCG(seed^(k*0x9E3779B97F4A7C15), uint64(gen)+1))
}

// fullProfile models a played-in world: each modified chunk holds a few of
// the six record kinds; most records are small (50 B .. a few KB), a few
// percent are large heightfield patches (~50 KB).
var fullProfile = profile{"full", func(rng *rand.Rand, c world.ChunkCoord) []rec {
	var out []rec
	if rng.Float64() < 0.6 {
		out = append(out, rec{kTerrain, terrainEdits(rng, c)})
	}
	if rng.Float64() < 0.3 {
		out = append(out, rec{kBuildings, buildingDamage(rng)})
	}
	if rng.Float64() < 0.4 {
		out = append(out, rec{kProps, movedProps(rng, c, 1+rng.IntN(40))})
	}
	if rng.Float64() < 0.5 {
		out = append(out, rec{kVegetation, vegetation(rng)})
	}
	if rng.Float64() < 0.15 {
		out = append(out, rec{kDebris, debris(rng, c)})
	}
	if rng.Float64() < 0.1 || len(out) == 0 {
		out = append(out, rec{kMisc, misc(rng)})
	}
	return out
}}

// smallProfile is used for the 10^6-chunk case so it fits the disk budget:
// one small record (a few moved props or destroyed plants) per chunk.
var smallProfile = profile{"small", func(rng *rand.Rand, c world.ChunkCoord) []rec {
	if rng.IntN(2) == 0 {
		return []rec{{kProps, movedProps(rng, c, 1+rng.IntN(3))}}
	}
	v := vegetation(rng)
	return []rec{{kVegetation, v[:min(len(v), 16+rng.IntN(48))]}}
}}

func f32(b []byte, v float32) []byte { return binary.LittleEndian.AppendUint32(b, math.Float32bits(v)) }
func f64(b []byte, v float64) []byte { return binary.LittleEndian.AppendUint64(b, math.Float64bits(v)) }

// terrainEdits: TerrainEdit events folded per chunk: f64 x,y,z, f32 radius,
// f32 delta (32 B each); 3% of chunks carry a 112x112 f32 heightfield delta
// patch quantized to 1 cm (~50 KB) instead.
func terrainEdits(rng *rand.Rand, c world.ChunkCoord) []byte {
	ox, oz := c.Origin()
	if rng.Float64() < 0.03 {
		const n = 112
		b := make([]byte, 0, 4+n*n*4)
		b = binary.LittleEndian.AppendUint32(b, n)
		cx, cz, amp := rng.Float64()*n, rng.Float64()*n, 0.5+rng.Float64()*3
		for z := range n {
			for x := range n {
				d := math.Hypot(float64(x)-cx, float64(z)-cz)
				v := -amp * math.Exp(-d*d/200)
				b = f32(b, float32(math.Round(v*100)/100))
			}
		}
		return b
	}
	n := 1 + int(rng.ExpFloat64()*8)
	b := make([]byte, 0, n*32)
	for range n {
		b = f64(b, ox+rng.Float64()*64)
		b = f64(b, 20+rng.Float64()*5)
		b = f64(b, oz+rng.Float64()*64)
		b = f32(b, []float32{0.5, 1, 2, 4}[rng.IntN(4)])
		b = f32(b, []float32{-0.25, -0.5, -1, 0.25}[rng.IntN(4)])
	}
	return b
}

// buildingDamage: per damaged building u64 id, u32 n, n x (u32 component,
// u8 state, f32 health).
func buildingDamage(rng *rand.Rand) []byte {
	var b []byte
	for range 1 + rng.IntN(3) {
		b = binary.LittleEndian.AppendUint64(b, rng.Uint64()>>8)
		n := 2 + rng.IntN(120)
		b = binary.LittleEndian.AppendUint32(b, uint32(n))
		comp := uint32(rng.IntN(40))
		for range n {
			comp += 1 + uint32(rng.IntN(3))
			b = binary.LittleEndian.AppendUint32(b, comp)
			b = append(b, byte(1+rng.IntN(2)))
			b = f32(b, float32(rng.IntN(100))/100)
		}
	}
	return b
}

// movedProps: u64 id, f64 x,y,z, f32 quaternion, u8 sleeping (49 B each).
func movedProps(rng *rand.Rand, c world.ChunkCoord, n int) []byte {
	ox, oz := c.Origin()
	b := make([]byte, 0, n*49)
	id := rng.Uint64() >> 4
	for range n {
		id += uint64(1 + rng.IntN(5))
		b = binary.LittleEndian.AppendUint64(b, id)
		b = f64(b, ox+rng.Float64()*64)
		b = f64(b, 20+rng.Float64()*3)
		b = f64(b, oz+rng.Float64()*64)
		yaw := rng.Float64() * math.Pi
		b = f32(b, 0)
		b = f32(b, float32(math.Sin(yaw/2)))
		b = f32(b, 0)
		b = f32(b, float32(math.Cos(yaw/2)))
		b = append(b, 1)
	}
	return b
}

// vegetation: bitset of destroyed instances among up to 4096 per chunk.
func vegetation(rng *rand.Rand) []byte {
	n := 256 + rng.IntN(3840)
	b := make([]byte, 4+(n+7)/8)
	binary.LittleEndian.PutUint32(b, uint32(n))
	start, run := rng.IntN(n), 1+rng.IntN(200)
	for i := start; i < min(n, start+run); i++ {
		if rng.IntN(3) > 0 {
			b[4+i/8] |= 1 << (i % 8)
		}
	}
	return b
}

// debris: u64 building, u32 component, f64 x,y,z, f32 quaternion (52 B each).
func debris(rng *rand.Rand, c world.ChunkCoord) []byte {
	ox, oz := c.Origin()
	n := 1 + rng.IntN(60)
	b := make([]byte, 0, n*52)
	bid := rng.Uint64() >> 8
	for i := range n {
		b = binary.LittleEndian.AppendUint64(b, bid)
		b = binary.LittleEndian.AppendUint32(b, uint32(i*3+rng.IntN(3)))
		b = f64(b, ox+rng.Float64()*64)
		b = f64(b, 20+rng.Float64())
		b = f64(b, oz+rng.Float64()*64)
		for range 4 {
			b = f32(b, rng.Float32()*2-1)
		}
	}
	return b
}

func misc(rng *rand.Rand) []byte {
	return fmt.Appendf(nil, `{"flags":%d,"owner":"npc-%d","note":"door %d unlocked","t":%.2f}`,
		rng.IntN(16), rng.IntN(5000), rng.IntN(40), rng.Float64()*1e5)
}

// chunkAt maps a chunk index to a coordinate on a square spiral-ish grid
// around the origin, so coordinates are spatially clustered like a real save.
func chunkAt(i, n int) world.ChunkCoord {
	side := int(math.Ceil(math.Sqrt(float64(n))))
	return world.ChunkCoord{X: int32(i%side - side/2), Z: int32(i/side - side/2)}
}
