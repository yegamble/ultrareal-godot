package veg

import (
	"context"
	"encoding/binary"
	"fmt"
	"hash/fnv"
	"math"
	"runtime"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// outputCase is one (world, chunk set) whose complete vegetation output is
// fingerprinted at every LOD.
type outputCase struct {
	name   string
	cfg    world.Config
	factor func(x, z float64) float64
	chunks []world.ChunkCoord
}

func outputCases() []outputCase {
	ring := []world.ChunkCoord{{X: -2, Z: -2}, {X: -1, Z: 0}, {X: 0, Z: 0}, {X: 1, Z: -1}, {X: 3, Z: 2}, {X: -5, Z: 7}, {X: 31, Z: -31}}
	if raceEnabled {
		ring = ring[:3]
	}
	// A synthetic settlement factor: a cleared road band and a yard patch.
	factor := func(x, z float64) float64 {
		switch {
		case math.Abs(z-20) < 6:
			return 0
		case x > 0 && x < 60 && z > 40 && z < 100:
			return 0.3
		}
		return 1
	}
	cool := world.DefaultConfig("custom", 9)
	cool.Climate = 0.25
	wet := world.DefaultConfig("custom", 11)
	wet.WaterCoverage = 0.45
	return []outputCase{
		{"forest1", forestCfg(1), nil, ring},
		{"forest7", forestCfg(7), nil, ring},
		{"custom1", world.DefaultConfig("custom", 1), factor, ring},
		{"cool9", cool, nil, ring},
		{"wet11", wet, nil, ring},
		{"village3", world.DefaultConfig("village", 3), factor, ring},
	}
}

// outputHash fingerprints every field of every plant of the given chunks
// at LOD 0..3 (y interpolated from the habitat lattice, heights nil).
func outputHash(t testing.TB, g *Generator, chunks []world.ChunkCoord) (string, int) {
	t.Helper()
	h := fnv.New64a()
	var b []byte
	var dst []proto.Plant
	n := 0
	for _, c := range chunks {
		for lod := uint8(0); lod <= 3; lod++ {
			var err error
			dst, err = g.AppendChunk(context.Background(), c, lod, nil, nil, dst[:0])
			if err != nil {
				t.Fatal(err)
			}
			b = binary.LittleEndian.AppendUint32(b[:0], uint32(len(dst)))
			for _, p := range dst {
				b = binary.LittleEndian.AppendUint16(b, p.Species)
				b = append(b, p.State)
				for _, v := range p.Pos {
					b = binary.LittleEndian.AppendUint32(b, math.Float32bits(v))
				}
				b = binary.LittleEndian.AppendUint32(b, math.Float32bits(p.Yaw))
				b = binary.LittleEndian.AppendUint32(b, math.Float32bits(p.Scale))
			}
			h.Write(b)
			n += len(dst)
		}
	}
	return fmt.Sprintf("%016x", h.Sum64()), n
}

// goldenDarwinARM64 are the output fingerprints recorded with the original
// per-point terrain sampling (before the batched sampler), on darwin/arm64.
// Other architectures may differ in the last bits (fused multiply-adds),
// so they are only compared there; TestBatchedSamplingMatchesPointSampling
// proves bit-identity on every architecture within one build.
var goldenDarwinARM64 = map[string]string{
	"forest1":  "9e72347fe94bb2a5",
	"forest7":  "48a68ca8a7e77a9f",
	"custom1":  "482dc347bc6e95a9",
	"cool9":    "7f6af0c393593e34",
	"wet11":    "d2562b8d389f8dab",
	"village3": "0ea5a9bc6967ea3d",
}

// TestBatchedSamplingMatchesPointSampling compares the complete output
// (every field of every plant, every LOD, Count) of the batched terrain
// sampling against the original per-point sampling, in the same build.
func TestBatchedSamplingMatchesPointSampling(t *testing.T) {
	for _, tc := range outputCases() {
		// No placement cache: every LOD is placed by the sampling path under test.
		batched, _ := newGen(t, tc.cfg, Options{Factor: tc.factor, PlacementCache: -1})
		point, _ := newGen(t, tc.cfg, Options{Factor: tc.factor, PlacementCache: -1})
		point.pointSampling = true
		for _, c := range tc.chunks {
			for lod := uint8(0); lod <= 3; lod++ {
				a := chunkPlants(t, batched, c, lod)
				b := chunkPlants(t, point, c, lod)
				if len(a) != len(b) {
					t.Fatalf("%s %v lod %d: %d plants batched, %d per point", tc.name, c, lod, len(a), len(b))
				}
				for i := range a {
					if a[i] != b[i] {
						t.Fatalf("%s %v lod %d plant %d: batched %+v, per point %+v", tc.name, c, lod, i, a[i], b[i])
					}
				}
			}
			na, _ := batched.Count(context.Background(), c)
			nb, _ := point.Count(context.Background(), c)
			if na != nb {
				t.Fatalf("%s %v: Count %d vs %d", tc.name, c, na, nb)
			}
		}
		ha, n := outputHash(t, batched, tc.chunks)
		hb, _ := outputHash(t, point, tc.chunks)
		if ha != hb || n == 0 {
			t.Fatalf("%s: fingerprints %s vs %s (%d plants)", tc.name, ha, hb, n)
		}
	}
}

// TestOutputGolden: with the placement cache (LOD 1-3 served from the LOD 0
// placement) and without it (every LOD placed), the output equals the
// fingerprints recorded before the batched sampler, the lazy patch noise
// and the cache existed.
func TestOutputGolden(t *testing.T) {
	for _, tc := range outputCases() {
		for _, cache := range []int{0, -1} {
			g, _ := newGen(t, tc.cfg, Options{Factor: tc.factor, PlacementCache: cache})
			got, n := outputHash(t, g, tc.chunks)
			t.Logf("%s cache %d: %s (%d plants)", tc.name, cache, got, n)
			if raceEnabled || runtime.GOOS != "darwin" || runtime.GOARCH != "arm64" {
				continue
			}
			if want, ok := goldenDarwinARM64[tc.name]; ok && got != want {
				t.Errorf("%s cache %d: output fingerprint %s, recorded %s", tc.name, cache, got, want)
			}
		}
	}
}
