package wiring

import (
	"encoding/json"
	"math"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
)

// stats returns the decoded Stats JSON of a GetStats round trip.
func statsOf(t *testing.T, c *simtest.Client) map[string]any {
	t.Helper()
	c.Send(&proto.GetStats{})
	s := simtest.Await[*proto.Stats](c)
	var m map[string]any
	if err := json.Unmarshal([]byte(s.JSON), &m); err != nil {
		t.Fatal(err)
	}
	return m
}

// TestGetRouteOnSuburb: through the engine, a route from the spawn (the
// sidewalk the client starts on) to a building's front and back follows
// the walkway network; errors are replies, not failures.
func TestGetRouteOnSuburb(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	c.Send(&proto.GetRoute{From: [2]float64{0, 0}, To: [2]float64{1, 1}})
	if r := simtest.Await[*proto.Route](c); r.OK || r.Error != "no world open" {
		t.Fatalf("no world: %+v", r)
	}
	info := parseInfo(t, c.MustOpen(proto.OpenCreate, "", suburbCfg(0)))
	if info.Settlement == nil {
		t.Fatal("suburb without settlement")
	}
	sp := info.Spawn
	c.View(sp[0], sp[2], 400, 0, 1000)
	var far [2]float64 // the farthest house from the spawn
	best := 0.0
	for _, d := range c.Data {
		if d.Buildings == nil {
			continue
		}
		for _, b := range d.Buildings.Buildings {
			if dd := math.Hypot(b.Origin[0]-sp[0], b.Origin[2]-sp[2]); dd > best {
				best, far = dd, [2]float64{b.Origin[0], b.Origin[2]}
			}
		}
	}
	if best < 100 {
		t.Fatalf("no house farther than %.0f m from the spawn", best)
	}
	c.Send(&proto.GetRoute{From: [2]float64{sp[0], sp[2]}, To: far, Mode: proto.RouteWalk})
	r := simtest.Await[*proto.Route](c)
	if !r.OK {
		t.Fatalf("route: %s", r.Error)
	}
	if n := len(r.Points); n < 3 || r.Points[0].Pos[0] != sp[0] || r.Points[n-1].Pos[0] != far[0] {
		t.Fatalf("route endpoints: %d points, %+v ... %+v", n, r.Points[0], r.Points[n-1])
	}
	if straight := math.Hypot(far[0]-sp[0], far[1]-sp[2]); float64(r.LengthM) < straight {
		t.Fatalf("route %.1f m shorter than %.1f m", r.LengthM, straight)
	}
	sidewalk := 0
	for _, p := range r.Points {
		if p.Kind == proto.RouteSidewalk {
			sidewalk++
		}
		if math.IsNaN(p.Pos[1]) || math.Abs(p.Pos[1]-sp[1]) > 60 {
			t.Fatalf("implausible route height %v", p.Pos)
		}
	}
	if sidewalk == 0 {
		t.Fatal("route uses no sidewalk")
	}
	t.Logf("route %.1f m, %d points, %d sidewalk legs", r.LengthM, len(r.Points), sidewalk)
	c.Send(&proto.GetRoute{From: [2]float64{sp[0], sp[2]}, To: [2]float64{1e5, 0}})
	if r := simtest.Await[*proto.Route](c); r.OK || r.Error == "" {
		t.Fatalf("far destination: %+v", r)
	}
	c.Send(&proto.GetRoute{From: [2]float64{math.NaN(), 0}, To: far})
	if r := simtest.Await[*proto.Route](c); r.OK {
		t.Fatal("NaN endpoint accepted")
	}
	c.Send(&proto.GetRoute{From: [2]float64{sp[0], sp[2]}, To: far, Mode: 7})
	if r := simtest.Await[*proto.Route](c); r.OK {
		t.Fatal("unknown mode accepted")
	}
}

// TestObstaclesReachThePopulation: valid obstacles are passed to the
// population (Stats npc_obstacles), invalid entries are dropped and
// counted, an empty list clears them, and a world switch forgets them.
func TestObstaclesReachThePopulation(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	info := parseInfo(t, c.MustOpen(proto.OpenCreate, "", suburbCfg(0)))
	sp := info.Spawn
	c.Send(&proto.SetViewer{Pos: sp, LoadRadiusM: 64, DetailRadius: 64})
	obs := []proto.Obstacle{
		{Kind: proto.ObstaclePlayer, Pos: sp, RadiusM: 0.35, HeightM: 1.8},
		{Kind: proto.ObstacleBody, Pos: [3]float64{sp[0] + 3, sp[1], sp[2]}, RadiusM: 1, HeightM: 1.5},
		{Kind: proto.ObstacleBody, Pos: [3]float64{math.Inf(1), 0, 0}, RadiusM: 1, HeightM: 1},
		{Kind: proto.ObstacleBody, Pos: sp, RadiusM: 0, HeightM: 1},
		{Kind: proto.ObstacleBody, Pos: sp, RadiusM: 50, HeightM: 1},
	}
	c.Send(&proto.Obstacles{Obstacles: obs})
	c.Send(&proto.Tick{DT: 0.05})
	st := statsOf(t, c)
	if st["npc_obstacles"] != 2.0 || st["obstacles_invalid"] != 3.0 {
		t.Fatalf("npc_obstacles %v obstacles_invalid %v, want 2 and 3", st["npc_obstacles"], st["obstacles_invalid"])
	}
	c.Send(&proto.Obstacles{})
	c.Send(&proto.Tick{DT: 0.05})
	if st := statsOf(t, c); st["npc_obstacles"] != 0.0 {
		t.Fatalf("cleared set still has %v obstacles", st["npc_obstacles"])
	}
	c.Send(&proto.Obstacles{Obstacles: obs[:1]})
	c.MustOpen(proto.OpenCreate, "", suburbCfg(0))
	c.Send(&proto.SetViewer{Pos: sp, LoadRadiusM: 64, DetailRadius: 64})
	c.Send(&proto.Tick{DT: 0.05})
	if st := statsOf(t, c); st["npc_obstacles"] != 0.0 {
		t.Fatalf("obstacles survived a world switch: %v", st["npc_obstacles"])
	}
}
