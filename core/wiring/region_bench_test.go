//go:build regiontrial

package wiring

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"runtime"
	"slices"
	"strings"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/store"
	"ultrareal/core/veg"
	"ultrareal/core/world"
)

// BenchmarkRegionTrial measures one fresh in-memory engine per operation.
// From core/, collect five independent series for each production seed:
//
//	go test -tags=regiontrial ./wiring -run '^$' -bench '^BenchmarkRegionTrial$' -benchtime=1x -count=5 -timeout=30m -v
//
// Compare the raw samples with docs/region/review.md on an isolated host.
// Durations include engine dispatch, scheduling, generation, encoding and
// delivery to Next, excluding final reply decode. Allocation counts include
// both sides and the harness. This measures neither IPC nor Godot rendering.
func BenchmarkRegionTrial(b *testing.B) {
	for _, seed := range []int{7, 42} {
		b.Run(fmt.Sprintf("seed=%d", seed), func(b *testing.B) {
			b.ReportAllocs()
			for b.Loop() {
				measureRegion(b, seed)
			}
		})
	}
}

type regionProbe struct {
	b   *testing.B
	ctx context.Context
	e   *sim.Engine
	req uint32
	buf []byte
}

// exchange accepts exactly one reply per request. Moving the viewer may
// additionally drop the preceding chunk before pushing the new one.
func (p *regionProbe) exchange(in, out proto.Message) (time.Duration, int) {
	p.req++
	p.buf = proto.AppendMessage(p.buf[:0], p.req, in)
	req := p.req
	if out.MsgType() == proto.TypeChunkData {
		req = 0
	}
	start := time.Now()
	p.e.Handle(p.buf)
	for {
		raw, err := p.e.Next(p.ctx)
		elapsed := time.Since(start)
		if err != nil {
			p.b.Fatalf("awaiting %s: %v", out.MsgType(), err)
		}
		f, n, err := proto.ParseFrame(raw)
		if err != nil || n != len(raw) || f.Flags != 0 || f.Req != req {
			p.b.Fatalf("invalid %s frame (flags=%d req=%d want %d): %v", f.Type, f.Flags, f.Req, req, err)
		}
		if req == 0 && f.Type == proto.TypeChunkDrop {
			if err := new(proto.ChunkDrop).DecodePayload(f.Payload); err != nil {
				p.b.Fatal(err)
			}
			p.e.Recycle(raw)
			continue
		}
		if f.Type != out.MsgType() {
			p.b.Fatalf("got %s, want %s", f.Type, out.MsgType())
		}
		if err := out.DecodePayload(f.Payload); err != nil {
			p.b.Fatalf("decode %s: %v", f.Type, err)
		}
		p.e.Recycle(raw)
		return elapsed, n
	}
}

func measureRegion(b *testing.B, seed int) {
	opts := Options(sim.Options{CoreVersion: "bench"}, store.Options{})
	// Observe the real placement cache without substituting the generator.
	var plants *veg.Generator
	factory := opts.Vegetation
	opts.Vegetation = func(ctx context.Context, w sim.WorldContext) (sim.Vegetation, error) {
		v, err := factory(ctx, w)
		if err == nil {
			plants = v.(*veg.Component).Generator()
		}
		return v, err
	}
	ctx, cancel := context.WithTimeout(b.Context(), 3*time.Minute)
	defer cancel()
	p := &regionProbe{b: b, ctx: ctx, e: sim.New(opts)}
	defer p.e.Close()
	var hello proto.HelloAck
	p.exchange(&proto.Hello{ProtoVersion: proto.Version}, &hello)
	if !strings.HasSuffix(hello.CoreVersion, " regiontrial") || hello.ProtoVersion != proto.Version {
		b.Fatalf("expected tagged regiontrial engine, got %+v", hello)
	}

	cfg := fmt.Sprintf(`{"preset":"region","seed":"%d","size_m":4096,"terrain_elevation":0.25,"water_coverage":0.12,"persistence":0}`, seed)
	var wi proto.WorldInfo
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	open, _ := p.exchange(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: cfg}, &wi)
	runtime.ReadMemStats(&after)
	b.Logf("seed=%d go=%s procs=%d open_ns=%d info_B=%d alloc_B=%d mallocs=%d erosion=%+v", seed, runtime.Version(), runtime.GOMAXPROCS(0), open, len(wi.InfoJSON),
		after.TotalAlloc-before.TotalAlloc, after.Mallocs-before.Mallocs, p.e.Stats().Regions)
	if !wi.OK {
		b.Fatal(wi.Error)
	}
	var info struct {
		Region struct {
			Version int
			Sites   []struct {
				Walk [2]float64 `json:"walk_xz_m"`
			}
		}
	}
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil || info.Region.Version != 1 || len(info.Region.Sites) != 3 {
		b.Fatalf("missing region sites: %v", err)
	}
	var anchors [3][2]float64
	for i, s := range info.Region.Sites {
		anchors[i] = s.Walk
	}
	p.walks(anchors)
	p.chunks(plants)

	var stats proto.Stats
	p.exchange(&proto.GetStats{}, &stats)
	var report sim.StatsReport
	if err := json.Unmarshal([]byte(stats.JSON), &report); err != nil || !report.WorldOpen || report.FramesInvalid != 0 || report.Failed != 0 {
		b.Fatalf("invalid stream: %v %s", err, stats.JSON)
	}
	b.Logf("stats_B=%d stats=%s", len(stats.JSON), stats.JSON)
	if len(wi.InfoJSON) >= 48<<10 || len(stats.JSON) >= 48<<10 {
		b.Fatal("regional JSON exceeds the <48 KiB budget")
	}
}

// Use 6 x 6 interior graph nodes near the two ends of each anchor route.
// Graph.path caches by unordered node pair, so changing direction alone
// would measure a hit. Exact X/Z with no off-network leg identifies the
// snapped position. No Tick is sent to initiate other path searches.
func (p *regionProbe) walks(anchors [3][2]float64) {
	var routes [3]proto.Route
	seen := make(map[proto.GetRoute]bool)
	for i := range routes {
		q := proto.GetRoute{From: anchors[i], To: anchors[(i+1)%3], Mode: proto.RouteWalk}
		p.exchange(&q, &routes[i])
		if !routes[i].OK || len(routes[i].Points) < 14 {
			p.b.Fatalf("anchor route %d: %d points, %s", i, len(routes[i].Points), routes[i].Error)
		}
		for _, pt := range routes[i].Points {
			if pt.Kind == proto.RouteOffNet {
				p.b.Fatalf("anchor route %d has off-network leg", i)
			}
		}
		seen[q] = true
	}
	xz := func(pt proto.RoutePoint) [2]float64 { return [2]float64{pt.Pos[0], pt.Pos[2]} }
	var queries []proto.GetRoute
	for n := range 36 {
		for i := range routes {
			pts := routes[i].Points
			from, to := xz(pts[1+n/6]), xz(pts[len(pts)-2-n%6])
			if n%2 != 0 {
				from, to = to, from
			}
			q := proto.GetRoute{From: from, To: to, Mode: proto.RouteWalk}
			if seen[q] || seen[proto.GetRoute{From: to, To: from, Mode: proto.RouteWalk}] {
				p.b.Fatalf("repeated path cache key: %v", q)
			}
			seen[q] = true
			queries = append(queries, q)
		}
	}
	var r proto.Route
	p.series("walk", len(queries), func(i int) (time.Duration, int) {
		d, size := p.exchange(&queries[i], &r)
		if !r.OK || len(r.Points) < 2 || !(r.LengthM > 0) {
			p.b.Fatalf("route %d: %s", i, r.Error)
		}
		for _, pt := range r.Points {
			if pt.Kind == proto.RouteOffNet {
				p.b.Fatalf("route %d has off-network leg", i)
			}
		}
		return d, size
	})
}

// A 1 m radius at a chunk centre selects just one LOD-0 detail job.
// Complete sorted laps force drops and regeneration. Warm each chunk once
// before measuring, then report distinct coordinates and repeated samples.
func (p *regionProbe) chunks(plants *veg.Generator) {
	var ov proto.Overview
	p.exchange(&proto.GetOverview{N: 65}, &ov)
	if !ov.OK || len(ov.Buildings) < 3 || len(ov.Roads) == 0 {
		p.b.Fatalf("missing occupied network: %s", ov.Error)
	}
	coords := make(map[world.ChunkCoord]bool)
	add := func(x, z float64) {
		c := world.ChunkOf(ov.X0+x, ov.Z0+z)
		if c.InBounds(4096) {
			coords[c] = true
		}
	}
	for _, b := range ov.Buildings {
		add(float64(b.Pos[0]), float64(b.Pos[1]))
	}
	for _, r := range ov.Roads {
		for i := 2; i < len(r.Pts); i += 2 {
			x, z := float64(r.Pts[i-2]), float64(r.Pts[i-1])
			dx, dz := float64(r.Pts[i])-x, float64(r.Pts[i+1])-z
			n := max(1, int(math.Ceil(math.Hypot(dx, dz))))
			for j := 0; j <= n; j++ {
				t := float64(j) / float64(n)
				add(x+dx*t, z+dz*t)
			}
		}
	}
	lap := sortedKeys(coords)
	if len(lap) < 3 {
		p.b.Fatal("too few distinct chunks for a lap")
	}
	sample := func(i int) (time.Duration, int) {
		c := lap[i%len(lap)]
		x, z := c.Origin()
		var cd proto.ChunkData
		d, size := p.exchange(&proto.SetViewer{Pos: [3]float64{x + 32, 0, z + 32}, LoadRadiusM: 1, DetailRadius: 1}, &cd)
		if cd.CX != c.X || cd.CZ != c.Z || cd.LOD != 0 || cd.Detail != 1 || cd.Terrain == nil || cd.Water == nil || cd.Vegetation == nil || cd.Props == nil {
			p.b.Fatalf("missing full detail frame at %v", c)
		}
		if size > 2<<20 {
			p.b.Fatalf("chunk %v is %d bytes, exceeds 2 MiB", c, size)
		}
		return d, size
	}
	for i := range lap {
		sample(i)
	}
	p.b.Logf("chunk lap (%d distinct)=%v", len(lap), lap)
	h, m := plants.CacheStats()
	const minimum = 200
	laps := (minimum + len(lap) - 1) / len(lap)
	p.series("chunk", laps*len(lap), sample)
	h2, m2 := plants.CacheStats()
	p.b.Logf("warm vegetation hits=%d misses=%d", h2-h, m2-m)
}

func (p *regionProbe) series(name string, n int, run func(int) (time.Duration, int)) {
	ns := make([]int64, n)
	sizes := make([]int, n)
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	for i := range n {
		d, size := run(i)
		ns[i], sizes[i] = d.Nanoseconds(), size
	}
	runtime.ReadMemStats(&after)
	p.b.Logf("%s raw_ns=%v frame_B=%v", name, ns, sizes)
	slices.Sort(ns)
	rank := func(q int) int64 { return ns[(q*n+99)/100-1] }
	p.b.Logf("%s n=%d p50_ns=%d p95_ns=%d p99_ns=%d max_ns=%d max_frame_B=%d alloc_B=%d mallocs=%d",
		name, n, rank(50), rank(95), rank(99), ns[n-1], slices.Max(sizes), after.TotalAlloc-before.TotalAlloc, after.Mallocs-before.Mallocs)
}
