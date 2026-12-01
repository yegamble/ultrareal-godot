package wiring

import (
	"math"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// TestSettlementStreamsThroughEngine: a suburb world streams graded
// terrain, buildings (interior tail only at detail 1, same indices), road
// meshes, street furniture and props; WorldInfo carries materials, prop
// kinds, the settlement summary and a spawn point on a sidewalk.
func TestSettlementStreamsThroughEngine(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	start := time.Now()
	wi := c.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistPersistent))
	t.Logf("open (plan) took %v", time.Since(start))
	in := parseInfo(t, wi)
	if in.Settlement == nil || in.Settlement.Buildings < 10 {
		t.Fatalf("settlement summary %+v", in.Settlement)
	}
	if len(in.Materials) != 16 || len(in.PropKinds) == 0 {
		t.Fatalf("materials %d prop kinds %d", len(in.Materials), len(in.PropKinds))
	}
	if in.Spawn != in.Settlement.Spawn {
		t.Fatalf("spawn %v is not the settlement's sidewalk spawn %v", in.Spawn, in.Settlement.Spawn)
	}
	sx, sz := in.Spawn[0], in.Spawn[2]
	c.View(sx, sz, 160, 96, 1000)

	// Spawn: on a sidewalk (aux surface 2) at terrain height.
	sc := world.ChunkOf(sx, sz)
	cd := c.Data[sc]
	if cd.LOD != 0 {
		t.Fatalf("spawn chunk LOD %d", cd.LOD)
	}
	ox, oz := sc.Origin()
	i, j := int(math.Round(sx-ox)), int(math.Round(sz-oz))
	n := int(cd.Terrain.N)
	if s := cd.Terrain.Aux[j*n+i] & 3; s != 2 {
		t.Errorf("spawn surface %d, want sidewalk (2)", s)
	}
	if h := float64(cd.Terrain.Heights[j*n+i]); math.Abs(h-in.Spawn[1]) > 0.3 {
		t.Errorf("spawn y %v, terrain %v", in.Spawn[1], h)
	}

	var nb, nint, nprops, npts, nmesh, asphalt int
	for _, d := range c.Data {
		if d.Buildings != nil {
			for _, b := range d.Buildings.Buildings {
				nb++
				for _, cp := range b.Components {
					if cp.Flags&2 != 0 {
						nint++
						if d.Detail == 0 {
							t.Fatalf("interior component sent at detail 0 (chunk %d,%d)", d.CX, d.CZ)
						}
					}
				}
			}
		}
		if d.Props != nil {
			nprops += len(d.Props.Props)
		}
		if d.Detail == 1 && d.Props == nil {
			t.Fatalf("detail chunk %d,%d without PROPS section", d.CX, d.CZ)
		}
		if d.Points != nil {
			npts += len(d.Points.Points)
		}
		nmesh += len(d.Meshes)
		for _, a := range d.Terrain.Aux {
			if a&3 == 1 {
				asphalt++
			}
		}
	}
	t.Logf("buildings %d (interior components %d), props %d, points %d, meshes %d, asphalt samples %d", nb, nint, nprops, npts, nmesh, asphalt)
	if nb == 0 || nint == 0 || nprops == 0 || npts == 0 || nmesh == 0 || asphalt == 0 {
		t.Fatal("settlement content missing")
	}

	// Same building at detail 0 vs 1: the exterior head is identical.
	bc, b1, _ := firstBuilding(c)
	if c.Data[bc].Detail != 1 {
		t.Fatalf("first building chunk %v not at detail 1", bc)
	}
	e2 := newEngine(t, store.Options{})
	c2 := client(t, e2)
	c2.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistPersistent))
	bx, bz := b1.Origin[0], b1.Origin[2]
	c2.View(bx+200, bz, 260, 10, 1000)
	d0 := c2.Data[bc]
	if d0 == nil || d0.Detail != 0 || d0.Buildings == nil {
		t.Fatalf("building chunk %v at detail 0: %+v", bc, d0)
	}
	var b0 *proto.Building
	for i := range d0.Buildings.Buildings {
		if d0.Buildings.Buildings[i].ID == b1.ID {
			b0 = &d0.Buildings.Buildings[i]
		}
	}
	if b0 == nil || len(b0.Components) >= len(b1.Components) {
		t.Fatalf("detail 0 building: %v", b0)
	}
	for k := range b0.Components {
		if b0.Components[k] != b1.Components[k] {
			t.Fatalf("component %d differs between detail 0 and 1", k)
		}
	}
	for _, l := range b0.Links {
		if int(l[0]) >= len(b0.Components) || int(l[1]) >= len(b0.Components) {
			t.Fatalf("detail 0 link %v references an unsent component", l)
		}
	}
}

// TestWorldWithoutSettlement: a forest world (no urban or building density)
// streams bare terrain, still accepts player-placed props and reports
// materials and prop kinds.
func TestWorldWithoutSettlement(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	wi := c.MustOpen(proto.OpenCreate, "", `{"seed":"9","preset":"forest"}`)
	in := parseInfo(t, wi)
	if in.Settlement != nil || len(in.Materials) == 0 || len(in.PropKinds) == 0 {
		t.Fatalf("info %s", wi.InfoJSON)
	}
	c.View(in.Spawn[0], in.Spawn[2], 100, 64, 2000)
	for _, d := range c.Data {
		if d.Buildings != nil || len(d.Meshes) > 0 || d.Points != nil {
			t.Fatalf("forest chunk %d,%d has settlement content", d.CX, d.CZ)
		}
	}
	sc := world.ChunkOf(in.Spawn[0], in.Spawn[2])
	v := c.Data[sc].Version
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvObjectSpawned, ObjKind: 1,
		Pos: [3]float64{in.Spawn[0], in.Spawn[1] + 0.3, in.Spawn[2]}, Rot: [4]float32{0, 0, 0, 1}}}})
	d := c.WaitVersion(sc, v+1)
	if d.Props == nil || len(d.Props.Props) != 1 || d.Props.Props[0].ID&uint64(world.RuntimeIDBit) == 0 || d.Props.Props[0].Flags != 2 {
		t.Fatalf("spawned prop: %+v", d.Props)
	}
}
