//go:build regiontrial

package settlement_test

import (
	"context"
	"crypto/sha256"
	"fmt"
	"maps"
	"math"
	"os"
	"slices"
	"strings"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/wiring"
	"ultrareal/core/world"
)

// ULTRAREAL_REGION_STREAM=1 go test -tags regiontrial ./settlement -run TestRegionStreaming -count=1 -v
// Four cold production-erosion opens. Compress only the streaming rings so
// every view straddles several LODs without loading an entire kilometre.
func TestRegionStreaming(t *testing.T) {
	if os.Getenv("ULTRAREAL_REGION_STREAM") != "1" {
		t.Skip("set ULTRAREAL_REGION_STREAM=1 for production terrain")
	}
	for _, value := range []uint64{7, 42} {
		t.Run(fmt.Sprint(value), func(t *testing.T) {
			var reference map[stream.Key][sha256.Size]byte
			for _, workers := range []int{1, 4} {
				t.Run(fmt.Sprintf("workers%d", workers), func(t *testing.T) {
					regionStream(t, value, workers, &reference)
				})
			}
		})
	}
}

func regionStream(t *testing.T, value uint64, workers int, reference *map[stream.Key][sha256.Size]byte) {
	opts := wiring.Options(sim.Options{Workers: workers, OutboxChunks: 8,
		StreamOverride: stream.Config{LODDistances: [3]float64{32, 80, 104}, Hysteresis: 1}}, store.Options{})
	// Observe the actual planner and natural terrain used for this open.
	var g *terrain.Generator
	var p *settle.Plan
	factory := opts.Settlement
	opts.Settlement = func(ctx context.Context, w sim.WorldContext) (sim.Settlement, error) {
		layer, err := factory(ctx, w)
		if err == nil {
			g = w.Terrain
			p = layer.(interface{ Plan() *settle.Plan }).Plan()
		}
		return layer, err
	}
	e := sim.New(opts)
	defer e.Close()
	c := simtest.NewEngine(t, e)
	c.Send(&proto.Hello{ProtoVersion: proto.Version})
	if ack := simtest.Await[*proto.HelloAck](c); !strings.HasSuffix(ack.CoreVersion, " regiontrial") || ack.ProtoVersion != proto.Version {
		t.Fatalf("unexpected core %q", ack.CoreVersion)
	}
	cfg := fmt.Sprintf(`{"preset":"region","seed":"%d","size_m":4096,"terrain_elevation":0.25,"water_coverage":0.12,"persistence":0}`, value)
	info := c.MustOpen(proto.OpenCreate, "", cfg)
	if len(info.InfoJSON) >= 48<<10 || p == nil || p.Region() == nil || len(p.Buildings()) < 3 || len(p.Props()) == 0 {
		t.Fatalf("missing regional content or oversized world info (%d bytes)", len(info.InfoJSON))
	}
	whole := checkOverviews(t, c, p)
	views := regionViews(p, whole)
	counts := [2]edgeCounts{} // equal, mixed
	near, far := map[uint64]proto.Building{}, map[uint64]proto.Building{}
	for _, order := range []string{"forward", "reverse", "shuffled"} {
		switch order {
		case "reverse":
			slices.Reverse(views)
		case "shuffled":
			rng := seed.New(seed.Derive(value, seed.Regions, 2))
			for i := len(views) - 1; i > 0; i-- {
				k := rng.IntN(i + 1)
				views[i], views[k] = views[k], views[i]
			}
		}
		seen := make(map[stream.Key][sha256.Size]byte)
		drops := c.Drops
		for _, v := range views {
			c.Send(&proto.SetViewer{Pos: [3]float64{v.X, 0, v.Z}, LoadRadiusM: 132, DetailRadius: 16})
			c.Settle()
			want := simtest.Wanted(v.X, v.Z, 132, 4096)
			if len(c.Data) != len(want) {
				t.Fatalf("%s view %v: %d chunks, want %d", order, v, len(c.Data), len(want))
			}
			for _, pos := range want {
				d := c.Data[pos]
				if d == nil || d.Detail > 1 || d.LOD > terrain.MaxLOD || d.Terrain == nil ||
					d.Water == nil || d.Vegetation == nil || len(c.Chunks[pos]) > 2<<20 {
					t.Fatalf("%s view %v: missing or invalid chunk %v (%d bytes)", order, v, pos, len(c.Chunks[pos]))
				}
				if (d.Detail == 1) != (simtest.DistToChunk(pos, v.X, v.Z) <= 16) {
					t.Fatalf("%s view %v: wrong detail level %d at %v", order, v, d.Detail, pos)
				}
				key := stream.Key{Coord: pos, LOD: d.LOD, Detail: d.Detail == 1}
				hash := sha256.Sum256(c.Chunks[pos])
				old, repeat := seen[key]
				if (repeat && old != hash) || (*reference != nil && (*reference)[key] != hash) {
					t.Fatalf("%s: changed frame %+v, sha256 %x", order, key, hash)
				}
				seen[key] = hash
				if order == "forward" {
					if !repeat {
						checkTile(t, d, g, p, whole)
						checkOwners(t, d, p, near, far)
					}
					for _, axis := range []world.ChunkCoord{{X: 1}, {Z: 1}} {
						if other := c.Data[world.ChunkCoord{X: pos.X + axis.X, Z: pos.Z + axis.Z}]; other != nil {
							checkEdge(t, d, other, &counts)
						}
					}
				}
			}
		}
		if *reference == nil {
			*reference = seen
		}
		if c.Drops <= drops || !maps.Equal(seen, *reference) {
			t.Fatalf("%s: drops %d, matched %d of %d keys", order, c.Drops-drops, len(seen), len(*reference))
		}
		t.Logf("%s: %d views, %d distinct frames, %d drops", order, len(views), len(seen), c.Drops-drops)
	}
	for _, b := range p.Buildings() {
		head, all := far[uint64(b.ID)], near[uint64(b.ID)]
		n := len(b.Components)
		if n == 0 || n >= len(all.Components) || !slices.Equal(head.Components, all.Components[:n]) {
			t.Fatalf("building %d detail prefix differs or missing (%d/%d)", b.ID, len(head.Components), len(all.Components))
		}
	}
	c.Send(&proto.GetStats{})
	stats := simtest.Await[*proto.Stats](c)
	s := e.Stats()
	if len(stats.JSON) >= 48<<10 || s.Workers != workers || s.Failed != 0 || s.FramesInvalid != 0 || s.OutboxBulk != 0 || s.Tracked != len(c.Data) {
		t.Fatalf("streaming counters: %s", stats.JSON)
	}
	t.Logf("samples on equal/mixed edges %+v, homes %d, props %d", counts, len(near), len(p.Props()))
	for _, samples := range counts {
		if samples.road == 0 || samples.water == 0 {
			t.Fatal("seam test missed roads or water")
		}
	}
}

// Each 128 m block centre sees its four chunks in full detail. Include an
// adjacent view of every home to force an exterior-only observation too.
func regionViews(p *settle.Plan, ov *proto.Overview) []settle.Vec2 {
	var out []settle.Vec2
	add := func(x, z float64) {
		v := settle.Vec2{X: math.Round(x/128) * 128, Z: math.Round(z/128) * 128}
		if !slices.Contains(out, v) {
			out = append(out, v)
		}
	}
	for _, r := range p.Roads() {
		for _, q := range r.Pts {
			add(q.X, q.Z)
		}
	}
	for _, b := range p.Buildings() {
		x, z := b.Origin[0], b.Origin[2]
		add(x, z)
		add(x+128, z)
	}
	for _, prop := range p.Props() {
		add(prop.Pos[0], prop.Pos[2])
	}
	// Include a wet control even if the road network is far inland.
	for i, f := range ov.Flags {
		if f&terrain.AuxWet != 0 {
			add(ov.X0+float64(i%int(ov.N))*8, ov.Z0+float64(i/int(ov.N))*8)
			break
		}
	}
	return out
}

// Sample the whole world and four abutting closed squares at 8 m spacing.
func checkOverviews(t *testing.T, c *simtest.Client, p *settle.Plan) *proto.Overview {
	var whole *proto.Overview
	for _, window := range [][3]int{{-2048, -2048, 4096}, {-2048, -2048, 2048}, {0, -2048, 2048}, {-2048, 0, 2048}, {0, 0, 2048}} {
		x, z, width := float64(window[0]), float64(window[1]), float64(window[2])
		n := window[2]/8 + 1
		c.Send(&proto.GetOverview{X0: x, Z0: z, SizeM: float32(width), N: uint16(n)})
		o := simtest.Await[*proto.Overview](c)
		if !o.OK || o.CellM != 8 || o.X0 != x || o.Z0 != z || int(o.N) != n {
			t.Fatalf("overview %v: %q, n=%d cell=%g", window, o.Error, o.N, o.CellM)
		}
		if whole == nil {
			whole = o
		} else {
			for i, h := range o.Heights {
				k := ((window[1]+2048)/8+i/n)*int(whole.N) + (window[0]+2048)/8 + i%n
				if math.Float32bits(h) != math.Float32bits(whole.Heights[k]) || o.Flags[i] != whole.Flags[k] {
					t.Fatalf("overview %v sample %d differs from whole", window, i)
				}
			}
		}
		inside := func(px, pz float64) bool { return px >= x && px <= x+width && pz >= z && pz <= z+width }
		matched := 0
		for _, b := range p.Buildings() {
			if !inside(b.Origin[0], b.Origin[2]) {
				continue
			}
			expect := proto.OverviewBuilding{
				ID: uint64(b.ID), Yaw: float32(b.Yaw), Floors: b.Floors,
				Pos:  [2]float32{float32(b.Origin[0] - x), float32(b.Origin[2] - z)},
				Half: [2]float32{float32(b.HalfW), float32(b.HalfD)},
			}
			if !slices.Contains(o.Buildings, expect) {
				t.Fatalf("overview %v missing footprint %+v", window, expect)
			}
			matched++
		}
		if matched != len(o.Buildings) {
			t.Fatalf("overview %v unexpected footprints", window)
		}
		matched = 0
		for _, r := range p.Roads() {
			found := slices.ContainsFunc(o.Roads, func(or proto.OverviewRoad) bool {
				if len(or.Pts) != 2*len(r.Pts) || or.Class != uint8(r.Class) || or.WidthM != float32(r.CarriagewayWidth()) {
					return false
				}
				for i, q := range r.Pts {
					if or.Pts[2*i] != float32(q.X-x) || or.Pts[2*i+1] != float32(q.Z-z) {
						return false
					}
				}
				return true
			})
			if found {
				matched++
			} else if slices.ContainsFunc(r.Pts, func(q settle.Vec2) bool { return inside(q.X, q.Z) }) {
				t.Fatalf("overview %v missing road %d", window, r.ID)
			}
		}
		if matched != len(o.Roads) {
			t.Fatalf("overview %v unexpected roads", window)
		}
	}
	return whole
}

// Check ownership against the global plan without using its chunk index.
func checkOwners(t *testing.T, d *proto.ChunkData, p *settle.Plan, near, far map[uint64]proto.Building) {
	pos := world.ChunkCoord{X: d.CX, Z: d.CZ}
	owns := func(x [3]float64) bool { return world.ChunkOf(x[0], x[2]) == pos }
	var homes []proto.Building
	if d.Buildings != nil {
		homes = d.Buildings.Buildings
	}
	n := 0
	for _, b := range p.Buildings() {
		if !owns(b.Origin) {
			continue
		}
		n++
		i := slices.IndexFunc(homes, func(h proto.Building) bool { return h.ID == uint64(b.ID) })
		if i < 0 || homes[i].Origin != b.Origin || homes[i].Yaw != float32(b.Yaw) ||
			homes[i].Floors != b.Floors || homes[i].Style != b.Style || homes[i].Flags != b.Flags {
			t.Fatalf("chunk %v missing or mislocated building %d", pos, b.ID)
		}
		h := homes[i]
		for j, cp := range h.Components {
			if (cp.Flags&proto.CompInterior != 0) != (j >= len(b.Components)) {
				t.Fatalf("building %d component %d: invalid interior boundary", h.ID, j)
			}
		}
		for _, l := range h.Links {
			if int(max(l[0], l[1])) >= len(h.Components) {
				t.Fatalf("building %d references omitted component in %v", h.ID, l)
			}
		}
		if d.Detail == 1 {
			near[h.ID] = h
		} else {
			far[h.ID] = h
		}
	}
	if n != len(homes) || (d.Detail == 1) != (d.Props != nil) {
		t.Fatalf("chunk %v incorrect building count or props section", pos)
	}
	if d.Props == nil {
		return
	}
	n = 0
	for _, pr := range p.Props() {
		if !owns(pr.Pos) {
			continue
		}
		n++
		want := proto.Prop{ID: uint64(pr.ID), Kind: pr.Kind, Pos: pr.Pos}
		for i, v := range pr.Rot {
			want.Rot[i] = float32(v)
		}
		if !slices.Contains(d.Props.Props, want) {
			t.Fatalf("chunk %v missing prop %+v", pos, want)
		}
	}
	if n != len(d.Props.Props) {
		t.Fatalf("chunk %v has %d props, want %d", pos, len(d.Props.Props), n)
	}
}

// Normalize only the omitted arrays, retaining NaN bits at dry samples.
func waterBits(d *proto.ChunkData, i int) (uint8, uint32) {
	w := d.Water
	if w.N == 0 {
		return proto.WaterNone, math.Float32bits(float32(math.NaN()))
	}
	return w.Kinds[i], math.Float32bits(w.Levels[i])
}

// Use scalar queries at the actual world coordinates rather than another
// batched ModifyTerrain pass over the same padded tile.
func checkTile(t *testing.T, d *proto.ChunkData, g *terrain.Generator, p *settle.Plan, whole *proto.Overview) {
	ox, oz := world.ChunkCoord{X: d.CX, Z: d.CZ}.Origin()
	n, h := int(d.Terrain.N), 1<<d.LOD
	if n != 64/h+1 || d.Water.N != 0 && d.Water.N != d.Terrain.N {
		t.Fatalf("bad dimensions at (%d,%d) LOD %d", d.CX, d.CZ, d.LOD)
	}
	for _, plant := range d.Vegetation.Plants {
		x, z := ox+float64(plant.Pos[0]), oz+float64(plant.Pos[2])
		if p.Cleared(x, z) {
			t.Fatalf("LOD %d: vegetation %d on cleared ground at (%g,%g)", d.LOD, plant.Species, x, z)
		}
	}
	for i, y := range d.Terrain.Heights {
		u, v := i%n, i/n
		x, z := int(ox)+u*h, int(oz)+v*h
		if x%8 == 0 && z%8 == 0 {
			k := (z+2048)/8*int(whole.N) + (x+2048)/8
			if math.Float32bits(y) != math.Float32bits(whole.Heights[k]) || d.Terrain.Aux[i] != whole.Flags[k] {
				t.Fatalf("LOD %d at (%d,%d): terrain %g/%d, overview %g/%d", d.LOD, x, z, y, d.Terrain.Aux[i], whole.Heights[k], whole.Flags[k])
			}
		}
		if u != 0 && v != 0 && u != n-1 && v != n-1 && d.Terrain.Aux[i]&3 != terrain.SurfaceAsphalt {
			continue
		}
		s, err := g.Sample(t.Context(), float64(x), float64(z))
		if err != nil {
			t.Fatal(err)
		}
		s.Height = p.Height(float64(x), float64(z), s.Height)
		s.Channel = float64(float32(s.Channel)) // tile scratch storage
		aux := uint8(p.Surface(float64(x), float64(z)))
		if g.Wet(s) {
			aux |= terrain.AuxWet
		}
		kind, level := waterBits(d, i)
		if math.Float32bits(y) != math.Float32bits(float32(s.Height)) || d.Terrain.Aux[i] != aux ||
			kind != s.WaterKind || level != math.Float32bits(float32(s.Water)) || aux == terrain.SurfaceAsphalt|terrain.AuxWet {
			t.Fatalf("LOD %d at (%d,%d): grade/aux/water %g/%d/%d/%g, expected %g/%d/%d/%g with dry asphalt",
				d.LOD, x, z, y, d.Terrain.Aux[i], kind, math.Float32frombits(level), s.Height, aux, s.WaterKind, s.Water)
		}
	}
}

type edgeCounts struct{ total, road, water int }

func checkEdge(t *testing.T, a, b *proto.ChunkData, counts *[2]edgeCounts) {
	equal := a.LOD == b.LOD
	idx := 0
	if !equal {
		idx = 1
	}
	for m := 0; m <= 64; m += 1 << max(a.LOD, b.LOD) {
		n, k := int(a.Terrain.N), int(b.Terrain.N)
		i, j := (m>>a.LOD)*n+n-1, (m>>b.LOD)*k
		if a.CZ != b.CZ {
			i, j = n*(n-1)+(m>>a.LOD), m>>b.LOD
		}
		s, r := a.Terrain, b.Terrain
		ak, aw := waterBits(a, i)
		bk, bw := waterBits(b, j)
		if math.Float32bits(s.Heights[i]) != math.Float32bits(r.Heights[j]) || s.Aux[i] != r.Aux[j] || ak != bk || aw != bw ||
			equal && (!slices.Equal(s.Normals[3*i:3*i+3], r.Normals[3*j:3*j+3]) || !slices.Equal(s.Splat[4*i:4*i+4], r.Splat[4*j:4*j+4])) {
			t.Fatalf("seam mismatch (%d,%d) LOD %d ↔ (%d,%d) LOD %d at %dm", a.CX, a.CZ, a.LOD, b.CX, b.CZ, b.LOD, m)
		}
		counts[idx].total++
		if s.Aux[i]&3 == terrain.SurfaceAsphalt {
			counts[idx].road++
		}
		if s.Aux[i]&terrain.AuxWet != 0 && ak != 0 {
			counts[idx].water++
		}
	}
}
