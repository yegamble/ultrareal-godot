package wiring

import (
	"bytes"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

func engineWorkers(t *testing.T, workers int) *simtest.Client {
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: workers}, store.Options{})
	e := sim.New(opts)
	t.Cleanup(func() { e.Close() })
	return client(t, e)
}

// TestGenerationOrderIndependence: the same world generated with 1 worker
// along a straight approach and with 5 workers along a winding one (other
// chunk order, other region-cache history) yields byte-identical chunks,
// including BUILDINGS (with interiors), PROPS, MESH, POINTS and graded
// terrain; another seed yields other buildings.
func TestGenerationOrderIndependence(t *testing.T) {
	cfg := suburbCfg(world.PersistPersistent)
	a := engineWorkers(t, 1)
	in := parseInfo(t, a.MustOpen(proto.OpenCreate, "", cfg))
	v := view{x: in.Spawn[0], z: in.Spawn[2], r: 192, detail: 160}
	v.apply(a)

	b := engineWorkers(t, 5)
	b.MustOpen(proto.OpenCreate, "", cfg)
	for _, p := range [][2]float64{{-400, 400}, {300, 300}, {300, -300}, {-200, -100}} {
		b.View(p[0], p[1], 192, 160, 1000)
	}
	b.Drops = 0
	v.apply(b)
	b.Settle()

	sections, skipped := 0, 0
	for k, fa := range a.Chunks {
		fb, ok := b.Chunks[k]
		if !ok {
			t.Fatalf("chunk %v missing in the second engine", k)
		}
		da, db := a.Data[k], b.Data[k]
		if da.LOD != db.LOD || da.Detail != db.Detail {
			skipped++
			continue // LOD/detail hysteresis: the second viewer came from elsewhere
		}
		if !bytes.Equal(fa, fb) {
			t.Errorf("chunk %v differs between generation orders", k)
		}
		d := a.Data[k]
		if d.Buildings != nil && d.Props != nil && len(d.Meshes) > 0 {
			sections++
		}
	}
	t.Logf("%d chunks compared, %d skipped (different LOD/detail by hysteresis), %d with buildings+props+meshes", len(a.Chunks)-skipped, skipped, sections)
	if skipped > len(a.Chunks)/4 {
		t.Fatal("too few chunks compared")
	}
	if sections == 0 {
		t.Fatal("no chunk had buildings, props and meshes: comparison too weak")
	}

	other := engineWorkers(t, 3)
	other.MustOpen(proto.OpenCreate, "", `{"seed":"43","preset":"suburb"}`)
	v.apply(other)
	same := 0
	for k, fa := range a.Chunks {
		if a.Data[k].Buildings != nil && bytes.Equal(fa, other.Chunks[k]) {
			same++
		}
	}
	if same > 0 {
		t.Errorf("%d building chunks identical across seeds 42 and 43", same)
	}
}
