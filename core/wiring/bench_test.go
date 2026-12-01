package wiring

import (
	"context"
	"fmt"
	"io/fs"
	"path/filepath"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/veg"
	"ultrareal/core/world"
)

// benchWorld returns the suburb's generator, settlement layer and
// vegetation layer, built like the engine builds them.
func benchWorld(b *testing.B) (*terrain.Generator, *settlement.Layer, sim.Vegetation, world.ChunkCoord) {
	b.Helper()
	cfg := world.DefaultConfig("suburb", 42)
	g, err := terrain.New(cfg, testTerrain)
	if err != nil {
		b.Fatal(err)
	}
	s, err := settlement.New(context.Background(), sim.WorldContext{Config: cfg, Terrain: g})
	if err != nil {
		b.Fatal(err)
	}
	l := s.(*settlement.Layer)
	v, err := veg.Factory(veg.Options{})(context.Background(), sim.WorldContext{Config: cfg, Terrain: g, VegetationFactor: l.VegetationFactor})
	if err != nil {
		b.Fatal(err)
	}
	// The chunk with the most buildings.
	best, n := world.ChunkCoord{}, 0
	for _, bd := range l.Plan().Buildings() {
		c := world.ChunkOf(bd.Origin[0], bd.Origin[2])
		if k := len(l.Plan().BuildingsIn(c)); k > n {
			best, n = c, k
		}
	}
	return g, l, v, best
}

// BenchmarkChunkGenWithSettlement: one complete LOD-0 chunk as the engine
// generates it (terrain tile with graded settlement terrain, BUILDINGS,
// MESH, POINTS, PROPS at detail 1, VEGETATION, encode) on the most built-up
// chunk of the suburb.
func BenchmarkChunkGenWithSettlement(b *testing.B) {
	g, l, v, c := benchWorld(b)
	ctx := context.Background()
	for _, detail := range []bool{false, true} {
		b.Run(fmt.Sprintf("detail%d", map[bool]int{false: 0, true: 1}[detail]), func(b *testing.B) {
			var tile terrain.Tile
			buf := make([]byte, 0, 1<<20)
			key := stream.Key{Coord: c, LOD: 0, Detail: detail}
			b.ReportAllocs()
			var size int
			for b.Loop() {
				if err := g.GenerateTile(ctx, c, 0, l, nil, &tile); err != nil {
					b.Fatal(err)
				}
				cd := proto.ChunkData{CX: c.X, CZ: c.Z, Terrain: tile.Section()}
				if err := l.FillChunk(ctx, key, &cd); err != nil {
					b.Fatal(err)
				}
				if err := v.FillChunk(ctx, key, &cd); err != nil {
					b.Fatal(err)
				}
				buf = proto.AppendMessage(buf[:0], 0, &cd)
				size = len(buf)
			}
			b.ReportMetric(float64(size), "frame-B")
		})
	}
}

// BenchmarkEventApply: settlement event application (no engine overhead).
func BenchmarkEventApply(b *testing.B) {
	_, l, _, _ := benchWorld(b)
	p := l.Plan().Props()[0]
	bd := l.Plan().Buildings()[0]
	b.Run("ObjectMoved", func(b *testing.B) {
		ev := proto.Event{Kind: proto.EvObjectMoved, ID: uint64(p.ID), Pos: p.Pos, Rot: [4]float32{0, 0, 0, 1}}
		b.ReportAllocs()
		i := 0
		for b.Loop() {
			ev.Pos[0] = p.Pos[0] + float64(i%100)*0.01
			if _, err := l.ApplyEvent(&ev); err != nil {
				b.Fatal(err)
			}
			i++
		}
	})
	b.Run("ComponentDamaged", func(b *testing.B) {
		ev := proto.Event{Kind: proto.EvComponentDamaged, Building: uint64(bd.ID), Value: 1e-9}
		b.ReportAllocs()
		i := 0
		for b.Loop() {
			ev.Component = uint32(len(bd.Components)/2 + i%8)
			if _, err := l.ApplyEvent(&ev); err != nil {
				b.Fatal(err)
			}
			i++
		}
	})
}

// BenchmarkStructuralSolveThroughEngine: ComponentDestroyed of a foundation
// sent to the engine until the StructuralUpdate arrives (decode, building
// state, structure solve to a fixed point, update encode); the building
// chunk is reset between iterations (not timed).
func BenchmarkStructuralSolveThroughEngine(b *testing.B) {
	e := newEngine(b, store.Options{})
	c := client(b, e)
	in := parseInfo(b, c.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistPersistent)))
	c.View(in.Spawn[0], in.Spawn[2], 160, 160, 1000)
	bc, bd, ok := firstBuilding(c)
	if !ok {
		b.Fatal("no building")
	}
	found := -1
	for i, cp := range bd.Components {
		if cp.Kind == 0 {
			found = i
			break
		}
	}
	b.ReportAllocs()
	n := 0
	for b.Loop() {
		c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: bd.ID, Component: uint32(found)}}})
		su := simtest.Await[*proto.StructuralUpdate](c)
		n += len(su.Changes)
		b.StopTimer()
		c.Send(&proto.Reset{Scope: proto.ResetChunks, Chunks: [][2]int32{{bc.X, bc.Z}}})
		simtest.Await[*proto.ResetResult](c)
		c.Settle()
		c.Others = c.Others[:0]
		b.StartTimer()
	}
	b.ReportMetric(float64(n)/float64(b.N), "changes/op")
}

// BenchmarkSaveDirtyChunks: Save of N chunks each changed since the last
// save (a terrain edit and a moved-prop-sized settlement change are typical;
// here one terrain edit per chunk), durable commit on the real disk store.
func BenchmarkSaveDirtyChunks(b *testing.B) {
	for _, n := range []int{1, 20, 200} {
		b.Run(fmt.Sprintf("chunks=%d", n), func(b *testing.B) {
			e := newEngine(b, store.Options{})
			c := client(b, e)
			c.MustOpen(proto.OpenCreate, b.TempDir(), suburbCfg(world.PersistPersistent))
			var bytes uint64
			b.ReportAllocs()
			i := 0
			for b.Loop() {
				b.StopTimer()
				evs := make([]proto.Event, n)
				for k := range evs {
					x, z := -480+float64(k%15)*64+32, -480+float64(k/15)*64+32
					evs[k] = proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{x, 0, z}, Radius: 1, Delta: 0.001 * float32(i%7+1)}
				}
				c.Send(&proto.ReportEvents{Events: evs})
				c.Barrier()
				b.StartTimer()
				c.Send(&proto.Save{Kind: proto.SaveManual})
				r := simtest.Await[*proto.SaveResult](c)
				if !r.OK {
					b.Fatal(r.Error)
				}
				bytes += r.BytesWritten
				i++
			}
			b.ReportMetric(float64(bytes)/float64(b.N), "B-written/op")
		})
	}
}

// modifiedWorld creates a suburb save with the standard scenario plus a
// terrain edit and a moved prop in many chunks, and returns its directory,
// the number of modified chunks and the on-disk size of the save.
func modifiedWorld(b *testing.B) (string, int, int64) {
	b.Helper()
	dir := b.TempDir()
	e := newEngine(b, store.Options{})
	c := client(b, e)
	in := parseInfo(b, c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent)))
	c.View(in.Spawn[0], in.Spawn[2], 400, 400, 1000)
	var evs []proto.Event
	modified := map[world.ChunkCoord]bool{}
	for _, k := range sortedKeys(c.Data) {
		d := c.Data[k]
		ox, oz := k.Origin()
		evs = append(evs, proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{ox + 32, 0, oz + 32}, Radius: 3, Delta: -0.5})
		if d.Props != nil && len(d.Props.Props) > 0 {
			p := d.Props.Props[0]
			evs = append(evs, proto.Event{Kind: proto.EvObjectMoved, ID: p.ID, Pos: [3]float64{p.Pos[0] + 0.5, p.Pos[1], p.Pos[2] + 0.25}, Rot: [4]float32{0, 0.6, 0, 0.8}})
		}
		if d.Buildings != nil {
			for _, bd := range d.Buildings.Buildings {
				evs = append(evs, proto.Event{Kind: proto.EvComponentDamaged, Building: bd.ID, Component: 3, Value: 0.4},
					proto.Event{Kind: proto.EvComponentDamaged, Building: bd.ID, Component: 9, Value: 0.2})
			}
		}
		if d.Vegetation != nil && len(d.Vegetation.Plants) > 1 {
			evs = append(evs, proto.Event{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{k.X, k.Z}, Index: 1})
		}
		modified[k] = true
	}
	c.Send(&proto.ReportEvents{Events: evs})
	c.Settle()
	c.Send(&proto.Save{Kind: proto.SaveManual})
	if r := simtest.Await[*proto.SaveResult](c); !r.OK {
		b.Fatal(r.Error)
	}
	if err := e.Close(); err != nil {
		b.Fatal(err)
	}
	// Compact once (as the next load would), then measure the save.
	st, err := store.Open(dir, store.Options{})
	if err != nil {
		b.Fatal(err)
	}
	st.Compact()
	st.Close()
	var size int64
	filepath.WalkDir(filepath.Join(dir, "save"), func(_ string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() {
			if fi, err := d.Info(); err == nil {
				size += fi.Size()
			}
		}
		return nil
	})
	return dir, len(modified), size
}

// BenchmarkColdLoadModifiedWorld: OpenWorld(load) of a save with every chunk
// of a 800 m area modified (terrain edit, moved prop, building damage,
// destroyed plant): meta, settlement plan, all deltas, vegetation and
// environment state. Also reports the on-disk bytes per modified chunk.
func BenchmarkColdLoadModifiedWorld(b *testing.B) {
	dir, n, size := modifiedWorld(b)
	b.ReportMetric(float64(size)/float64(n), "disk-B/chunk")
	b.ReportMetric(float64(n), "chunks")
	b.ReportAllocs()
	for b.Loop() {
		e := sim.New(Options(sim.Options{TerrainOptions: testTerrain, Workers: 3}, store.Options{}))
		c := client(b, e)
		c.MustOpen(proto.OpenLoad, dir, "")
		e.Close()
	}
}
