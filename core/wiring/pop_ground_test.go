package wiring

import (
	"math"
	"testing"

	"ultrareal/core/pop"
	"ultrareal/core/proto"
	"ultrareal/core/store"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// terrainAt bilinearly samples the client's TERRAIN of the chunk holding
// (x, z); ok is false if that chunk is not loaded at LOD 0.
func terrainAt(d map[world.ChunkCoord]*proto.ChunkData, x, z float64) (float64, bool) {
	c := world.ChunkOf(x, z)
	cd := d[c]
	if cd == nil || cd.Terrain == nil || cd.LOD != 0 {
		return 0, false
	}
	t := cd.Terrain
	n := int(t.N)
	step := world.ChunkSizeM / float64(n-1)
	x0, z0 := c.Origin()
	fx, fz := (x-x0)/step, (z-z0)/step
	i, j := min(int(fx), n-2), min(int(fz), n-2)
	ax, az := fx-float64(i), fz-float64(j)
	h := func(i, j int) float64 { return float64(t.Heights[j*n+i]) }
	return (1-az)*((1-ax)*h(i, j)+ax*h(i+1, j)) + az*((1-ax)*h(i, j+1)+ax*h(i+1, j+1)), true
}

// TestNpcsFollowTerrainEdits: outdoor people walk on the edited ground. A
// broad TerrainEdit raises the ground around the spawn by up to 4 m; the
// walking and standing people outdoors there are then on the new surface
// (within the walkway tolerance), not on the ground of world open.
func TestNpcsFollowTerrainEdits(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	wi := c.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistDisabled))
	info := parseInfo(t, wi)
	sx, sz := info.Spawn[0], info.Spawn[2]
	c.View(sx, sz, 192, 160, 1000)
	known := map[uint64]*npcState{}
	tickUntil(t, c, 0.25, 2, known)

	edit := terrain.Edit{X: sx, Y: info.Spawn[1], Z: sz, Radius: 150, Delta: 4}
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvTerrainEdit, Pos: [3]float64{edit.X, edit.Y, edit.Z}, Radius: edit.Radius, Delta: edit.Delta}}})
	c.Settle() // re-issued chunks carry the edited terrain

	// Daytime walkers: advance to a busy hour if needed.
	checked := 0
	worst := 0.0
	for round := 0; round < 40 && checked < 10; round++ {
		people := tickUntil(t, c, 0.25, 2, known)
		for _, p := range people {
			n := p.npc
			outdoor := n.Flags&1 == 0
			if !outdoor || (pop.Activity(n.Activity) != pop.ActWalking && pop.Activity(n.Activity) != pop.ActIdle) {
				continue
			}
			off := edit.At(n.Pos[0], n.Pos[2])
			if off < 1 {
				continue // only where the edit is substantial
			}
			h, ok := terrainAt(c.Data, n.Pos[0], n.Pos[2])
			if !ok {
				continue
			}
			d := math.Abs(n.Pos[1] - h)
			worst = math.Max(worst, d)
			if d > 0.5 {
				t.Fatalf("person %d at %.1f,%.1f: y %.2f, edited ground %.2f (edit +%.2f m there)", n.ID, n.Pos[0], n.Pos[2], n.Pos[1], h, off)
			}
			checked++
		}
		if checked < 10 {
			c.Send(&proto.EnvControl{JSON: `{"time_scale":600}`})
			c.Send(&proto.Tick{DT: 1})
			c.Send(&proto.EnvControl{JSON: `{"time_scale":1}`})
		}
	}
	if checked == 0 {
		t.Fatal("no outdoor walker or stander inside the edit")
	}
	t.Logf("%d outdoor samples on the raised ground, largest |y - ground| %.3f m", checked, worst)
}
