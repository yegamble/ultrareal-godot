package pop

import (
	"math"
	"testing"

	"ultrareal/core/settle"
)

// TestWalkwayEdgesWalkable checks every edge of the walkway graph at 0.2 m
// steps: sidewalk, lawn or paving (natural ground only in the narrow strip
// behind the sidewalk), never inside a building, carriageway only on
// crossing edges, and crossings only where roads meet.
func TestWalkwayEdgesWalkable(t *testing.T) {
	for _, s := range testSeeds {
		m := testModel(t, s)
		g := m.graph
		var n, crossings, onRoad int
		g.Edges(func(a, b int32, k EdgeKind) {
			n++
			ok, asphalt := segmentWalkable(m.plan, m.bix, g.pos[a], g.pos[b], k == EdgeCrossing)
			if !ok {
				pa, pb := g.pos[a], g.pos[b]
				d := pa.distXZ(pb)
				for x := 0.0; x <= d; x += 0.02 {
					p := pa.lerp(pb, x/d)
					t.Logf("  %.2f surf %d inside %v", x, m.plan.Surface(p[0], p[2]), m.bix.inside(p[0], p[2], footprintPad))
				}
				t.Fatalf("seed %d: edge %d-%d (kind %d, %.2f m) leaves walkable ground", s, a, b, k, d)
			}
			if k == EdgeCrossing {
				crossings++
				if asphalt {
					onRoad++
				}
				if !nearJunction(m.plan, g.pos[a]) {
					t.Errorf("seed %d: crossing at %v is not at a junction", s, g.pos[a])
				}
			}
		})
		if onRoad == 0 {
			t.Errorf("seed %d: no crossings", s)
		}
		t.Logf("seed %d: %d nodes, %d edges, %d crossing edges", s, g.NodeCount(), n, crossings)
	}
}

// TestWalkwaysFollowGround: positions are interpolated linearly between
// nodes; with edges of at most maxEdge they stay within 0.35 m of the
// graded ground (sampled at 10 points per edge).
func TestWalkwaysFollowGround(t *testing.T) {
	for _, s := range testSeeds {
		m := testModel(t, s)
		ground := groundOf(m, s)
		g := m.graph
		worst := 0.0
		g.Edges(func(a, b int32, k EdgeKind) {
			if d := g.pos[a].distXZ(g.pos[b]); d > maxEdge+1e-9 {
				t.Fatalf("edge %d-%d is %.2f m long", a, b, d)
			}
			for i := 0; i <= 10; i++ {
				p := g.pos[a].lerp(g.pos[b], float64(i)/10)
				worst = math.Max(worst, math.Abs(p[1]-ground(p[0], p[2])))
			}
		})
		if worst > 0.35 {
			t.Errorf("seed %d: walkway up to %.2f m off the ground", s, worst)
		}
		t.Logf("seed %d: walkway within %.3f m of the ground", s, worst)
	}
}

// nearJunction reports whether p is within 30 m of a junction or the
// portal crossing of the entry road.
func nearJunction(plan *settle.Plan, p vec3) bool {
	roads := plan.Roads()
	for _, r := range roads {
		for _, j := range [2]settle.Junction{r.Start, r.End} {
			if j.Road < 0 {
				continue
			}
			q, _, _ := roads[j.Road].At(j.S)
			if math.Hypot(q.X-p[0], q.Z-p[2]) < 30 {
				return true
			}
		}
	}
	// The portal crossing on the entry road.
	return portalCrossing(plan, p)
}

func portalCrossing(plan *settle.Plan, p vec3) bool {
	r := plan.Roads()[0]
	for _, q := range r.Pts {
		if math.Hypot(q.X-p[0], q.Z-p[2]) < r.HalfCorridor()+1 {
			return true
		}
	}
	return false
}

// TestDoorToDoorPathsValid walks every route a resident uses (home to the
// portal, to every park bench, to their friends' guest spots, and between
// their indoor spots) at 0.25 m steps and checks every sample: outdoors on
// walkable ground (carriageway only on crossing edges), never inside a
// building; indoors inside a room of the building or in a door opening /
// on the stair between the rooms the route connects.
func TestDoorToDoorPathsValid(t *testing.T) {
	for _, s := range testSeeds {
		m := testModel(t, s)
		g := m.graph
		ground := groundOf(m, s)
		legs := 0
		for hi := range m.census.households {
			h := &m.census.households[hi]
			in := m.rooms.get(int(h.Building))
			if in == nil {
				t.Fatalf("seed %d: household %d has no interior", s, hi)
			}
			ms := in.members[0]
			home := anchor{kind: anSpot, bld: h.Building, idx: int32(ms.kitchen)}
			dsts := []anchor{{kind: anAway}, {kind: anSpot, bld: h.Building, idx: int32(ms.bed)}, {kind: anSpot, bld: h.Building, idx: int32(ms.living)}}
			for pi := range g.parks {
				dsts = append(dsts, anchor{kind: anPark, idx: int32(pi)})
			}
			for _, f := range h.Friends {
				if f < 0 {
					continue
				}
				fin := m.rooms.get(int(m.census.households[f].Building))
				if fin != nil && len(fin.guests) > 0 {
					dsts = append(dsts, anchor{kind: anSpot, bld: m.census.households[f].Building, idx: int32(fin.guests[0])})
				}
			}
			for _, d := range dsts {
				for _, pair := range [2][2]anchor{{home, d}, {d, home}} {
					lg, err := m.makeLeg(pair[0], pair[1])
					if err != nil {
						t.Fatalf("seed %d: %v", s, err)
					}
					legs++
					checkLeg(t, m, ground, &lg)
				}
			}
		}
		// Every household walked home <-> portal, own bed, own sofa and
		// every park bench (both directions), plus its friends' homes.
		nh := len(m.census.households)
		if nh == 0 {
			t.Fatalf("seed %d: no households", s)
		}
		if minLegs := 2 * (3 + len(g.parks)) * nh; legs < minLegs {
			t.Fatalf("seed %d: %d legs checked, want >= %d (%d households, %d parks)", s, legs, minLegs, nh, len(g.parks))
		}
		t.Logf("seed %d: %d legs checked (%d households, %d parks)", s, legs, nh, len(g.parks))
	}
}

func checkLeg(t *testing.T, m *Model, ground func(x, z float64) float64, lg *leg) {
	t.Helper()
	g := m.graph
	// Outdoor part: every path edge with its own kind.
	if lg.p != nil {
		for i := 1; i < len(lg.p.nodes); i++ {
			a, b := lg.p.nodes[i-1], lg.p.nodes[i]
			k := EdgeSidewalk
			for e := g.start[a]; e < g.start[a+1]; e++ {
				if g.to[e] == b {
					k = g.ekind[e]
				}
			}
			if ok, _ := segmentWalkable(m.plan, m.bix, g.pos[a], g.pos[b], k == EdgeCrossing); !ok {
				t.Fatalf("path edge %d-%d (kind %d) not walkable", a, b, k)
			}
		}
	}
	// Every sample of the leg is a valid position.
	for s := 0.0; s <= lg.total; s += 0.25 {
		pos, _, _, bld, room := m.legAt(lg, s)
		st := State{Activity: ActWalking, Building: bld, Room: room, Pos: pos}
		if err := checkPosition(m, ground, st); err != nil {
			t.Fatalf("leg %+v -> %+v at %.2f/%.2f m: %v", lg.a, lg.b, s, lg.total, err)
		}
	}
	// Indoor polylines never cut through a wall: consecutive points in
	// different rooms are joined by a door (crossed inside its opening) or
	// by the stair.
	for _, r := range []*route{lg.ra, lg.rb} {
		if r != nil {
			checkRoute(t, m, lg, r)
		}
	}
	if lg.inside {
		checkRoute(t, m, lg, lg.inLeg.a)
		checkRoute(t, m, lg, lg.inLeg.b)
	}
}

func checkRoute(t *testing.T, m *Model, lg *leg, r *route) {
	t.Helper()
	bi := lg.a.bld
	if r == lg.rb {
		bi = lg.b.bld
	}
	b := m.plan.Buildings()[bi]
	for i := 1; i < len(r.pl.pts); i++ {
		ra, rb := r.room[i-1], r.room[i]
		if ra == rb || rb < 0 || ra < 0 {
			continue
		}
		pa, pb := r.pl.pts[i-1], r.pl.pts[i]
		if math.Abs(pa[1]-pb[1]) > 0.5 {
			continue // stair flight (checked by sampling: over the stair)
		}
		ok := false
		for _, d := range b.Doors {
			if !(d.RoomA == int(ra) && d.RoomB == int(rb) || d.RoomA == int(rb) && d.RoomB == int(ra)) {
				continue
			}
			ax, az := worldToLocal(b.Origin, b.Yaw, pa[0], pa[2])
			bx, bz := worldToLocal(b.Origin, b.Yaw, pb[0], pb[2])
			// Where does the segment cross the door's wall line?
			a0, a1, c0, c1 := ax, bx, az, bz // along, across
			if d.Axis == 1 {
				a0, a1, c0, c1 = az, bz, ax, bx
			}
			if (c0-d.Line)*(c1-d.Line) > 0 || c0 == c1 {
				continue
			}
			u := (d.Line - c0) / (c1 - c0)
			along := a0 + (a1-a0)*u
			if along >= d.A && along <= d.B {
				ok = true
			}
		}
		if !ok {
			t.Fatalf("building %d: route crosses from room %d to %d outside a door", bi, ra, rb)
		}
	}
}

func TestStepOffFurniture(t *testing.T) {
	m := testModel(t, 42)
	for bi, b := range m.census.blds {
		in := m.rooms.get(bi)
		if in == nil {
			continue
		}
		for si, s := range in.spots {
			if s.kind == spotStand {
				continue
			}
			p := in.routes[si].pl.pts[1]
			if s.pos.distXZ(p) > 0.451 || math.Abs(p[1]-b.Origin[1]-b.Rooms[s.room].Floor) > 0.001 {
				t.Fatalf("building %d, spot %d, first step from %v to %v", bi, si, s.pos, p)
			}
		}
	}
}

// Check that the extra door actually shortens the walk without making
// someone cut through a wall or enter the hallway on the return trip.
func TestAdjoiningRooms(t *testing.T) {
	count := 0
	var metres float64
	for _, seed := range testSeeds {
		cfg := testConfig(seed)
		cfg.ConnectedRooms = true
		base := hills(seed)
		plan := settle.NewPlan(cfg, base)
		m := NewModel(cfg, plan, func(x, z float64) float64 { return plan.Height(x, z, base(x, z)) }, testSky)
		for bi, b := range m.census.blds {
			in := m.rooms.get(bi)
			if in == nil || in.adjacent == nil {
				continue
			}
			for i, a := range in.spots {
				for j, z := range in.spots {
					direct := in.leg(int16(i), int16(j))
					if direct.a == &in.routes[i] {
						continue
					}
					base := *in
					base.adjacent = nil
					old := base.leg(int16(i), int16(j))
					back := in.leg(int16(j), int16(i))
					if direct.length() >= old.length() || math.Abs(back.length()-direct.length()) > 1e-6 {
						t.Fatal("unexpected detour between adjoining rooms")
					}
					metres += old.length() - direct.length()
					count++
					p, q := direct.a.pl.pts[direct.iA], direct.b.pl.pts[direct.iB]
					r := newRoute([]vec3{p, q}, []int16{a.room, z.room})
					parent := &leg{a: anchor{bld: int32(bi)}}
					checkRoute(t, m, parent, &r)
					for d := 0.0; d < direct.length(); d += 0.12 {
						pt, _, _, room := direct.at(d)
						other, _, _, _ := back.at(back.length() - d)
						if pt.dist(other) > 0.001 || (room != a.room && room != z.room) {
							t.Fatalf("invalid shortcut through building %d", b.ID)
						}
					}
				}
			}
		}
	}
	if count == 0 {
		t.Fatal("no direct connections")
	}
	t.Logf("%d directed connections save %.2f m on average", count, metres/float64(count))
}
