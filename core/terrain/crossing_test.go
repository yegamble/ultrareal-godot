package terrain

import (
	"bytes"
	"context"
	"math"
	"testing"

	"ultrareal/core/world"
)

// Check the ungraded corridor. Road grading cannot safely recover from a
// spring, a lake, or a cliff embedded in the planned right of way.
func TestCrossingTransect(t *testing.T) {
	for _, seed := range []uint64{7, 42} {
		opt := Options{}
		if raceEnabled {
			opt.RegionCellM = 32
			opt.ErosionIterations = 2
		}
		g := newGen(t, "highland_crossing", seed, opt)
		sample := func(x, z float64) Sample {
			s, err := g.Sample(context.Background(), x, z)
			if err != nil {
				t.Fatal(err)
			}
			return s
		}
		var grade, peak, highX, highZ, gradeX, gradeZ float64
		for z := -32.; z <= 32; z += 8 {
			prev := sample(-2900, z)
			for x := -2900.; x <= 3200; x += 4 {
				s := sample(x, z)
				if g.Wet(s) {
					t.Fatalf("seed %d: wet road at %.0f,%.0f", seed, x, z)
				}
				if slope := math.Abs(s.Height-prev.Height) / 4; slope > grade {
					grade, gradeX, gradeZ = slope, x, z
				}
				prev = s
			}
		}
		for z := -900.; z <= 900; z += 32 {
			for x := 1400.; x <= 2400; x += 32 {
				if h := sample(x, z).Height; h > peak {
					peak, highX, highZ = h, x, z
				}
			}
		}
		valley, pass := sample(-600, 0), sample(1860, 0)
		t.Logf("seed %d: valley %.1f m, pass %.1f m, peak %.1f m at (%.0f, %.0f), max grade %.2f%% at (%.0f, %.0f)",
			seed, valley.Height, pass.Height, peak, highX, highZ, 100*grade, gradeX, gradeZ)
		if grade > 0.08 || pass.Height < valley.Height+12 || peak < pass.Height+220 {
			t.Errorf("seed %d: collector grade, saddle height or mountain relief out of range", seed)
		}
		c := world.ChunkOf(highX, highZ)
		// Examine curvature below 16 m spacing. Overall gradient alone
		// also passes for an almost planar ramp up the mountain.
		var relief float64
		for z := highZ - 64; z <= highZ+64; z += 4 {
			mid := sample(highX, z).Height
			ends := sample(highX-8, z).Height + sample(highX+8, z).Height
			relief = max(relief, math.Abs(mid-ends/2))
		}
		if relief < 1.25 {
			t.Errorf("summit lacks small-scale outcrops: %.2f m", relief)
		}
		summit := genTile(t, g, c, 0, nil)
		ox, oz := c.Origin()
		k := int(highZ-oz)*summit.N + int(highX-ox)
		if rock := summit.Splat[4*k+2]; rock < 140 {
			t.Errorf("seed %d: peak at %.1f m has only %d/255 rock", seed, peak, rock)
		}
		var forest, desert float64
		for z := -600.; z <= 600; z += 20 {
			wet, dry := sample(-3050, z), sample(3550, z)
			if wet.Aridity != 0 || dry.Aridity != 1 || g.Wet(dry) {
				t.Fatalf("seed %d: invalid moisture profile at %.1f", seed, z)
			}
			forest += wet.Moisture
			desert += dry.Moisture
		}
		t.Logf("seed %d: mean moisture on the western and eastern transects %.3f, %.3f",
			seed, forest/61, desert/61)
		if forest/61 < 0.35 || desert/61 > 0.1 {
			t.Errorf("seed %d: forest %.3f, desert %.3f", seed, forest/61, desert/61)
		}
	}
}

func TestCrossingDunes(t *testing.T) {
	g := sharedGen(t, "highland_crossing", 7)
	r := Rect{X0: 3480, Z0: 250, Step: 1, NX: 512, NZ: 1}
	samples, err := g.SampleRect(context.Background(), r, make([]Sample, r.Len()))
	if err != nil {
		t.Fatal(err)
	}
	// Wind-shaped ridges rise and fall repeatedly across the sand field.
	// Measure the relief above local lows so a single uphill slope cannot pass.
	extreme, crests, climbing := samples[0].Height, 0, true
	for i, s := range samples {
		if s.Aridity < 0.95 || g.Wet(s) {
			t.Fatalf("dune sample %d has aridity %.2f and water %v", i, s.Aridity, s.Water)
		}
		if climbing {
			extreme = min(extreme, s.Height)
			if s.Height-extreme > 3 {
				crests++
				extreme, climbing = s.Height, false
			}
		} else {
			extreme = max(extreme, s.Height)
			if extreme-s.Height > 3 {
				extreme, climbing = s.Height, true
			}
		}
	}
	if crests < 3 {
		t.Fatalf("only %d ridges with >3 m of relief along %.0f m of dunes", crests, r.Step*float64(r.NX-1))
	}
}

func TestCrossingSplatAndEdges(t *testing.T) {
	g := sharedGen(t, "highland_crossing", 7)
	for _, c := range []world.ChunkCoord{{X: 15, Z: 0}, {X: 29, Z: 9}, {X: 38, Z: -1}, {X: 55, Z: 2}} {
		fine := genTile(t, g, c, 0, nil)
		var sand int
		for i := 3; i < len(fine.Splat); i += 4 {
			sand += int(fine.Splat[i])
		}
		if c.X == 55 && sand < 150*len(fine.Heights) {
			t.Errorf("desert ground has only %.1f/255 sand", float64(sand)/float64(len(fine.Heights)))
		}
		for lod := uint8(0); lod <= MaxLOD; lod++ {
			a := genTile(t, g, c, lod, nil)
			east := genTile(t, g, world.ChunkCoord{X: c.X + 1, Z: c.Z}, lod, nil)
			north := genTile(t, g, world.ChunkCoord{X: c.X, Z: c.Z + 1}, lod, nil)
			checkSharedEdges(t, a, east, north)
			for k, h := range a.Heights {
				if h != fine.Heights[((k/a.N)*fine.N+k%a.N)<<lod] {
					t.Fatalf("%v lod %d: shifted sample %d", c, lod, k)
				}
			}
		}
	}
}

func TestCrossingOptIn(t *testing.T) {
	c := world.DefaultConfig("highland_crossing", 7)
	c.SizeM = 1000
	a, err := New(c, testOpts())
	if err != nil {
		t.Fatal(err)
	}
	c.Preset = "custom"
	b, err := New(c, testOpts())
	if err != nil {
		t.Fatal(err)
	}
	coord := world.ChunkCoord{X: 2, Z: -3}
	if !bytes.Equal(tileBytes(t, a, coord, 0, nil), tileBytes(t, b, coord, 0, nil)) {
		t.Fatal("changing the preset size must restore ordinary terrain")
	}
}

func BenchmarkCrossingTile(b *testing.B) {
	g := newGen(b, "highland_crossing", 7, Options{})
	for _, tc := range []struct {
		name string
		c    world.ChunkCoord
	}{
		{"valley", world.ChunkCoord{X: -9, Z: 1}},
		{"peak", world.ChunkCoord{X: 29, Z: 9}},
		{"dunes", world.ChunkCoord{X: 55, Z: 2}},
	} {
		b.Run(tc.name, func(b *testing.B) {
			tile := genTile(b, g, tc.c, 0, nil)
			b.ReportAllocs()
			for b.Loop() {
				if err := g.GenerateTile(context.Background(), tc.c, 0, nil, nil, tile); err != nil {
					b.Fatal(err)
				}
			}
		})
	}
}
