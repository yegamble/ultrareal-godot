package wiring

import (
	"bytes"
	"math"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

func overview(t *testing.T, c *simtest.Client, m *proto.GetOverview) *proto.Overview {
	t.Helper()
	req := c.Send(m)
	start := len(c.Others)
	var got *proto.Overview
	c.Pump("overview", func() bool {
		for _, x := range c.Others[start:] {
			if ov, ok := x.(*proto.Overview); ok {
				got = ov
				return true
			}
		}
		return false
	})
	_ = req
	return got
}

// TestOverviewMatchesChunks: the overview of the bounded world is the
// graded generated terrain - its samples equal the LOD 0 TERRAIN heights and
// aux bits (surface + water) of the streamed chunks at the same positions -
// and it lists every building and the roads; a repeated request is served
// from the cache with identical content; bad requests get an error reply.
func TestOverviewMatchesChunks(t *testing.T) {
	c, _, in, closeE := openAt(t, store.Options{}, proto.OpenCreate, "", world.PersistPersistent)
	defer closeE()
	// 16 m cells aligned with the chunk grid: x0 = -512, 1024 m, 65 samples.
	ov := overview(t, c, &proto.GetOverview{X0: -512, Z0: -512, SizeM: 1024, N: 65})
	if !ov.OK || ov.N != 65 || ov.CellM != 16 || len(ov.Heights) != 65*65 || len(ov.Flags) != 65*65 {
		t.Fatalf("overview: ok=%v err=%q n=%d cell=%v", ov.OK, ov.Error, ov.N, ov.CellM)
	}
	compared, wet, road := 0, 0, 0
	for k, d := range c.Data {
		if d.LOD != 0 || d.Terrain == nil {
			continue
		}
		ox, oz := k.Origin()
		for lz := 0; lz <= 64; lz += 16 {
			for lx := 0; lx <= 64; lx += 16 {
				i, j := int((ox+float64(lx)+512)/16), int((oz+float64(lz)+512)/16)
				if i < 0 || j < 0 || i > 64 || j > 64 {
					continue
				}
				th := d.Terrain.Heights[lz*65+lx]
				ta := d.Terrain.Aux[lz*65+lx] & 7
				if oh, of := ov.Heights[j*65+i], ov.Flags[j*65+i]; oh != th || of != ta {
					t.Fatalf("chunk %v sample (%d,%d): overview %v/%d, terrain %v/%d", k, lx, lz, oh, of, th, ta)
				}
				compared++
				if ta&4 != 0 {
					wet++
				}
				if ta&3 == 1 {
					road++
				}
			}
		}
	}
	if compared < 100 || road == 0 {
		t.Fatalf("compared %d samples (%d road, %d wet)", compared, road, wet)
	}
	if in.Settlement == nil || len(ov.Buildings) != in.Settlement.Buildings || len(ov.Roads) == 0 {
		t.Fatalf("overview lists %d buildings / %d roads; settlement %+v", len(ov.Buildings), len(ov.Roads), in.Settlement)
	}
	for _, r := range ov.Roads {
		if len(r.Pts) < 4 || len(r.Pts)%2 != 0 || !(r.WidthM > 4) {
			t.Fatalf("road %+v", r)
		}
	}
	for _, b := range ov.Buildings {
		if b.Pos[0] < 0 || b.Pos[0] > 1024 || b.Pos[1] < 0 || b.Pos[1] > 1024 || !(b.Half[0] > 2) || !(b.Half[1] > 2) {
			t.Fatalf("building %+v", b)
		}
	}
	t.Logf("compared %d samples (%d road, %d wet); %d roads, %d buildings", compared, road, wet, len(ov.Roads), len(ov.Buildings))

	again := overview(t, c, &proto.GetOverview{X0: -512, Z0: -512, SizeM: 1024, N: 65})
	if !bytes.Equal(proto.AppendMessage(nil, 0, again), proto.AppendMessage(nil, 0, ov)) {
		t.Fatal("cached overview differs")
	}
	// Defaults: the whole bounded world at 256 samples.
	whole := overview(t, c, &proto.GetOverview{})
	if !whole.OK || whole.N != proto.OverviewDefaultN || whole.X0 != -500 || whole.Z0 != -500 ||
		math.Abs(float64(whole.CellM)*float64(whole.N-1)-1000) > 1e-3 {
		t.Fatalf("whole world: ok=%v x0=%v n=%d cell=%v", whole.OK, whole.X0, whole.N, whole.CellM)
	}
	if bad := overview(t, c, &proto.GetOverview{SizeM: -5}); bad.OK || bad.Error == "" {
		t.Fatalf("negative size accepted: %+v", bad.Error)
	}
	if big := overview(t, c, &proto.GetOverview{N: 60000, SizeM: 256}); !big.OK || big.N != proto.OverviewMaxN {
		t.Fatalf("n not clamped: %d", big.N)
	}
}

// A single open world has to serve the entire journey. Match the coarse
// map to live ground samples even after dropping the previous district.
func TestHighlandCrossingJourney(t *testing.T) {
	c := client(t, newEngine(t, store.Options{}))
	info := parseInfo(t, c.MustOpen(proto.OpenCreate, "", `{"seed":"7","preset":"highland_crossing","persistence":0}`))
	if math.Abs(info.Spawn[0]+600) > 20 || math.Abs(info.Spawn[2]) > 25 {
		t.Fatalf("spawn outside suburb: %v", info.Spawn)
	}
	ov := overview(t, c, &proto.GetOverview{N: 129}) // 64 m spacing
	if !ov.OK || ov.CellM != 64 || ov.X0 != -4096 || ov.Z0 != -4096 || len(ov.Roads) == 0 {
		t.Fatalf("crossing map: %s, spacing %g, %d roads", ov.Error, ov.CellM, len(ov.Roads))
	}
	for _, x := range []int{-2624, -1536, -576, 256, 1088, 1920, 3200} {
		c.View(float64(x), 0, 68, 68, world.CrossingSizeM)
		cc := world.ChunkOf(float64(x), 0)
		d := c.Data[cc]
		if d == nil || d.Terrain == nil || d.LOD != 0 {
			t.Fatalf("missing detailed ground at %d", x)
		}
		i := 64*129 + 64 + x/64
		if d.Terrain.Heights[0] != ov.Heights[i] || d.Terrain.Aux[0]&7 != ov.Flags[i]&7 {
			t.Fatalf("ground and map disagree at %d", x)
		}
		dry := ov.Flags[i] >> 3
		if x < 1200 && dry != 0 || x == 1920 && (dry == 0 || dry == 31) || x == 3200 && dry != 31 {
			t.Fatalf("aridity %d/31 at %d", dry, x)
		}
		if x == 256 {
			midrise := false
			for _, chunk := range c.Data {
				if chunk.Buildings == nil {
					continue
				}
				for _, b := range chunk.Buildings.Buildings {
					midrise = midrise || b.Style>>8 == 8 && b.Floors >= 3
				}
			}
			if !midrise {
				t.Fatal("city streamed without any mid-rise blocks")
			}
		}
	}
}

// TestOverviewOffHotPath: while a large overview is generated the engine
// keeps answering other requests.
func TestOverviewOffHotPath(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	c.MustOpen(proto.OpenCreate, "", `{"seed":"7","preset":"small"}`)
	start := len(c.Others)
	c.Send(&proto.GetOverview{N: 1024})
	c.Send(&proto.GetStats{})
	order := []string{}
	c.Pump("both replies", func() bool {
		order = order[:0]
		for _, x := range c.Others[start:] {
			switch x.(type) {
			case *proto.Overview:
				order = append(order, "overview")
			case *proto.Stats:
				order = append(order, "stats")
			}
		}
		return len(order) == 2
	})
	if order[0] != "stats" {
		t.Fatalf("replies in order %v: the overview blocked the engine", order)
	}
}

// BenchmarkOverview: a 256 x 256 overview of the 1 km suburb (graded
// terrain, water, roads, buildings) generated on the background job; the
// region shifts by a millimetre per iteration so the cache never hits.
func BenchmarkOverview(b *testing.B) {
	e := newEngine(b, store.Options{})
	c := client(b, e)
	c.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistDisabled))
	b.ReportAllocs()
	for i := 0; b.Loop(); i++ {
		start := len(c.Others)
		c.Send(&proto.GetOverview{X0: -500 + float64(i)*1e-3, Z0: -500, SizeM: 1000, N: 256})
		c.Pump("overview", func() bool {
			for _, x := range c.Others[start:] {
				if ov, ok := x.(*proto.Overview); ok {
					if !ov.OK {
						b.Fatal(ov.Error)
					}
					return true
				}
			}
			return false
		})
	}
}
